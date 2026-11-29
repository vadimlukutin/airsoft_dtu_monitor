import Cocoa
import CoreBluetooth
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var dtuBridge: DtuBridge?

  override func awakeFromNib() {
    let controller = FlutterViewController()
    let windowFrame = frame
    contentViewController = controller
    setFrame(windowFrame, display: true)

    let bridge = DtuBridge()
    let messenger = controller.engine.binaryMessenger
    FlutterMethodChannel(name: "dev.vadim.l.airsoft.dtu.monitor/ble", binaryMessenger: messenger)
      .setMethodCallHandler(bridge.handle)
    FlutterEventChannel(name: "dev.vadim.l.airsoft.dtu.monitor/notifications", binaryMessenger: messenger)
      .setStreamHandler(bridge)
    dtuBridge = bridge

    RegisterGeneratedPlugins(registry: controller)
    super.awakeFromNib()
  }
}

private final class DtuBridge: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, FlutterStreamHandler {
  private lazy var central = CBCentralManager(delegate: self, queue: nil)
  private var sink: FlutterEventSink?
  private var peripheral: CBPeripheral?
  private var receiver: CBCharacteristic?
  private var writer: CBCharacteristic?
  private var pendingConnect: FlutterResult?
  private var pendingWrite: FlutterResult?
  private var packets: [Data] = []
  private var lastIdentifier: UUID?
  private var reconnecting = false
  private var retryAvailable = false
  private var retryScan: DispatchWorkItem?
  private var deviceName = ""
  private var connectionTimeout: DispatchWorkItem?
  private var writeTimeout: DispatchWorkItem?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "connect", "reconnect":
      connect(reconnecting: call.method == "reconnect", result: result)
    case "disconnect":
      close(error: FlutterError(code: "cancelled", message: "Соединение закрыто.", details: nil))
      result(nil)
    case "read":
      write([250, 251, 252].map { packet([$0]) }, result: result)
    case "readDebugReport":
      write([249, 250, 251, 252].map { packet([$0]) }, result: result)
    case "readTrigger":
      write([packet([249])], result: result)
    case "readStats":
      write([15, 25, 26].map { packet([253, $0], unsigned: true) }, result: result)
    case "readSetting":
      if let id = call.arguments as? Int, (0...11).contains(id) || (13...14).contains(id) {
        write([packet([253, id], unsigned: true)], result: result)
      } else {
        result(FlutterError(code: "invalid", message: "Неизвестный параметр.", details: nil))
      }
    case "writeSetting":
      let bounds: [Int: ClosedRange<Int>] = [
        1: 0...3, 3: 0...5, 4: 0...5, 5: 0...255, 6: 0...6,
        7: 0...255, 8: 0...2, 9: 0...1, 10: 0...6, 11: 0...255,
        12: 0...1, 13: 170...255, 16: 0...255,
      ]
      if let values = call.arguments as? [Int], values.count == 2,
         bounds[values[0]]?.contains(values[1]) == true {
        write([packet(values)], result: result)
      } else {
        result(FlutterError(code: "invalid", message: "Параметр вне допустимого диапазона.", details: nil))
      }
    case "monitor":
      write([packet([14, call.arguments as? Bool == true ? 1 : 0], unsigned: true)], result: result)
    case "logPath":
      do {
        let folder = try FileManager.default.url(
          for: .applicationSupportDirectory, in: .userDomainMask,
          appropriateFor: nil, create: true
        ).appendingPathComponent("DTU Monitor", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        result(folder.appendingPathComponent("dtu-monitor.log").path)
      } catch {
        result(FlutterError(code: "log", message: error.localizedDescription, details: nil))
      }
    case "shareLog":
      let panel = NSSavePanel()
      panel.nameFieldStringValue = "dtu-monitor-\(Int(Date().timeIntervalSince1970)).txt"
      panel.begin { response in
        guard response == .OK, let url = panel.url else { result(nil); return }
        do {
          try (call.arguments as? String ?? "").write(to: url, atomically: true, encoding: .utf8)
          result(url.path)
        } catch {
          result(FlutterError(code: "export", message: error.localizedDescription, details: nil))
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func connect(reconnecting: Bool, result: @escaping FlutterResult) {
    guard pendingConnect == nil, peripheral == nil else {
      result(FlutterError(code: "busy", message: "Соединение уже открыто.", details: nil))
      return
    }
    guard !reconnecting || lastIdentifier != nil else {
      result(FlutterError(code: "no_device", message: "Нет сохранённой DTU.", details: nil))
      return
    }
    self.reconnecting = reconnecting
    pendingConnect = result
    retryAvailable = true
    setConnectionTimeout("DTU не обнаружена. Проверь питание и поднеси плату ближе к Mac.")
    if central.state == .poweredOn { startScan() }
    else if central.state != .unknown && central.state != .resetting { bluetoothUnavailable() }
  }

  private func setConnectionTimeout(_ message: String) {
    connectionTimeout?.cancel()
    let timeout = DispatchWorkItem { [weak self] in self?.fail(message) }
    connectionTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: timeout)
  }

  private func bluetoothUnavailable() {
    let message = central.state == .unauthorized
      ? "Разреши DTU Monitor доступ к Bluetooth в настройках macOS."
      : "Bluetooth недоступен. Проверь, включён ли он на Mac."
    fail(message)
  }

  private func startScan() {
    guard pendingConnect != nil, peripheral == nil, retryScan == nil, !central.isScanning else { return }
    central.scanForPeripherals(withServices: nil)
  }

  func centralManagerDidUpdateState(_ manager: CBCentralManager) {
    if manager.state == .poweredOn { startScan() }
    else if manager.state != .unknown && manager.state != .resetting {
      if pendingConnect != nil || peripheral != nil {
        bluetoothUnavailable()
      }
    }
  }

  func centralManager(_ manager: CBCentralManager, didDiscover device: CBPeripheral,
                      advertisementData: [String: Any], rssi: NSNumber) {
    guard pendingConnect != nil, peripheral == nil else { return }
    let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? device.name ?? ""
    guard ["T238DTU", "DTU_EXP_V2"].contains(name.uppercased()) else { return }
    guard !reconnecting || device.identifier == lastIdentifier else { return }
    manager.stopScan()
    setConnectionTimeout("DTU найдена, но подключение не завершилось. Поднеси плату ближе к Mac и отключи её от телефона.")
    peripheral = device
    deviceName = name
    device.delegate = self
    manager.connect(device)
  }

  func centralManager(_ manager: CBCentralManager, didConnect device: CBPeripheral) {
    guard device === peripheral else { return }
    device.discoverServices([CBUUID(string: "FFE0"), CBUUID(string: "FFE5")])
  }

  func centralManager(_ manager: CBCentralManager, didFailToConnect device: CBPeripheral, error: Error?) {
    if device === peripheral { handleLinkFailure(error) }
  }

  func centralManager(_ manager: CBCentralManager, didDisconnectPeripheral device: CBPeripheral, error: Error?) {
    if device === peripheral { handleLinkFailure(error) }
  }

  private func handleLinkFailure(_ error: Error?) {
    guard pendingConnect != nil else {
      fail(error?.localizedDescription ?? "Связь с DTU потеряна.")
      return
    }
    let message = "DTU найдена, но связь оборвалась при подключении. Поднеси плату ближе к Mac и отключи её от телефона."
    guard retryAvailable, central.state == .poweredOn else {
      fail(message)
      return
    }
    retryAvailable = false
    peripheral = nil
    receiver = nil
    writer = nil
    setConnectionTimeout(message)
    let retry = DispatchWorkItem { [weak self] in
      self?.retryScan = nil
      self?.startScan()
    }
    retryScan = retry
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: retry)
  }

  func peripheral(_ device: CBPeripheral, didDiscoverServices error: Error?) {
    guard device === peripheral else { return }
    guard error == nil, let services = device.services, services.count == 2 else {
      fail("На устройстве нет служб протокола T238 V2.0.")
      return
    }
    for service in services {
      let uuid = service.uuid.uuidString == "FFE0" ? "FFE4" : "FFE9"
      device.discoverCharacteristics([CBUUID(string: uuid)], for: service)
    }
  }

  func peripheral(_ device: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
    guard device === peripheral else { return }
    guard error == nil, let characteristic = service.characteristics?.first else {
      fail("Не найдена характеристика протокола T238.")
      return
    }
    switch characteristic.uuid.uuidString {
    case "FFE4": receiver = characteristic
    case "FFE9": writer = characteristic
    default: return
    }
    if let receiver, writer != nil { device.setNotifyValue(true, for: receiver) }
  }

  func peripheral(_ device: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
    guard device === peripheral, characteristic === receiver else { return }
    guard error == nil, characteristic.isNotifying else { fail("Не удалось подписаться на ответы DTU."); return }
    connectionTimeout?.cancel()
    lastIdentifier = device.identifier
    let result = pendingConnect
    pendingConnect = nil
    result?(deviceName)
  }

  func peripheral(_ device: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
    if device === peripheral, characteristic === receiver, error == nil, let value = characteristic.value {
      sink?(FlutterStandardTypedData(bytes: value))
    }
  }

  func peripheral(_ device: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
    guard device === peripheral, characteristic === writer, pendingWrite != nil else { return }
    if let error { fail(error.localizedDescription) }
    else { sendAfterPause() }
  }

  func peripheralIsReady(toSendWriteWithoutResponse device: CBPeripheral) {
    if device === peripheral, pendingWrite != nil { sendNext() }
  }

  private func write(_ frames: [Data], result: @escaping FlutterResult) {
    guard pendingConnect == nil, pendingWrite == nil, peripheral != nil, writer != nil else {
      result(FlutterError(code: "not_ready", message: "DTU не готова к обмену.", details: nil))
      return
    }
    pendingWrite = result
    packets = frames
    let timeout = DispatchWorkItem { [weak self] in self?.fail("DTU не приняла запрос.") }
    writeTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: timeout)
    sendNext()
  }

  private func sendAfterPause() {
    if packets.isEmpty { sendNext() }
    else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) { [weak self] in self?.sendNext() } }
  }

  private func sendNext() {
    guard let device = peripheral, let writer, pendingWrite != nil else { return }
    guard !packets.isEmpty else {
      writeTimeout?.cancel()
      let result = pendingWrite
      pendingWrite = nil
      result?(nil)
      return
    }
    let withResponse = writer.properties.contains(.write)
    if !withResponse && !device.canSendWriteWithoutResponse { return }
    device.writeValue(packets.removeFirst(), for: writer, type: withResponse ? .withResponse : .withoutResponse)
    if !withResponse { sendAfterPause() }
  }

  private func packet(_ payload: [Int], unsigned: Bool = false) -> Data {
    let sum = payload.reduce(payload.count) { $0 + Int(Int8(truncatingIfNeeded: $1)) }
    let inverted = ~sum
    let checksum = (unsigned ? inverted & 255 : inverted) % 255
    return Data([255, 255, 0, payload.count].map { UInt8($0) } +
      payload.map { UInt8($0) } + [UInt8(truncatingIfNeeded: checksum)])
  }

  private func fail(_ message: String) {
    let connected = peripheral != nil && pendingConnect == nil
    close(error: FlutterError(code: "ble", message: message, details: nil))
    if connected { sink?(FlutterError(code: "disconnected", message: message, details: nil)) }
  }

  private func close(error: FlutterError) {
    retryScan?.cancel()
    retryScan = nil
    connectionTimeout?.cancel()
    writeTimeout?.cancel()
    let device = peripheral
    peripheral = nil
    receiver = nil
    writer = nil
    packets.removeAll()
    pendingConnect?(error)
    pendingWrite?(error)
    pendingConnect = nil
    pendingWrite = nil
    if central.isScanning { central.stopScan() }
    if let device { central.cancelPeripheralConnection(device) }
  }
}
