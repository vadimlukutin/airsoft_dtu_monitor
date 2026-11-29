import 'dart:async';

import 'package:flutter/services.dart';
import 'package:universal_ble/universal_ble.dart';

import 'desktop_dtu.dart';
import 'dtu_protocol.dart';

class WindowsDtu implements DesktopDtu {
  static const _receiverService = 'ffe0';
  static const _receiver = 'ffe4';
  static const _writerService = 'ffe5';
  static const _writer = 'ffe9';
  static const _nameService = 'ff90';
  static const _nameWriter = 'ff91';
  static const _connectTimeout = Duration(seconds: 12);
  static const _ioTimeout = Duration(seconds: 5);

  final _events = StreamController<Uint8List>.broadcast();
  final _names = <String, String>{};
  StreamSubscription<Uint8List>? _values;
  StreamSubscription<bool>? _connection;
  String? _id;
  String? _lastId;
  bool _ready = false;
  bool _writeWithoutResponse = false;
  bool? _nameWithoutResponse;

  @override
  Stream<Uint8List> get packets => _events.stream;

  @override
  Future<List<Map<String, String>>> discover() async {
    final found = <String, String>{};
    try {
      if (await UniversalBle.getBluetoothAvailabilityState() !=
          AvailabilityState.poweredOn) {
        throw PlatformException(
          code: 'adapter',
          message: 'Включи Bluetooth в настройках Windows.',
        );
      }
      final scanError = Completer<void>();
      final subscription = UniversalBle.scanStream.listen(
        (device) {
          final name = device.rawName ?? device.name;
          final normalized = name?.toUpperCase();
          if (name != null &&
              (normalized == 'T238DTU' ||
                  normalized == 'DTU_EXP_V2' ||
                  normalized!.startsWith('DTU_EXP_V2-'))) {
            found[device.deviceId] = name;
          }
        },
        onError: (Object error, StackTrace stack) {
          if (!scanError.isCompleted) scanError.completeError(error, stack);
        },
      );
      try {
        await Future.any<void>([
          UniversalBle.startScan().then(
            (_) => Future<void>.delayed(const Duration(seconds: 4)),
          ),
          scanError.future,
        ]);
      } finally {
        try {
          await UniversalBle.stopScan();
        } finally {
          await subscription.cancel();
        }
      }
    } catch (error) {
      if (error is PlatformException) rethrow;
      throw PlatformException(
        code: 'ble',
        message: 'Bluetooth Windows: $error',
      );
    }
    _names.addAll(found);
    return [
      for (final entry in found.entries) {'id': entry.key, 'name': entry.value},
    ];
  }

  @override
  Future<String> connect({bool reconnect = false, String? address}) async {
    final id = reconnect ? _lastId : address;
    if (id == null || _id != null) {
      throw PlatformException(
        code: 'not_ready',
        message: 'Выбери доступную DTU.',
      );
    }
    _id = id;
    try {
      await UniversalBle.connect(id, timeout: _connectTimeout);
      _check(id);
      final services = await UniversalBle.discoverServices(
        id,
        timeout: _connectTimeout,
      );
      _check(id);
      final receiver = _characteristic(services, _receiverService, _receiver);
      final mode = _writeMode(
        _characteristic(services, _writerService, _writer),
      );
      if (receiver == null || mode == null) {
        throw PlatformException(
          code: 'services',
          message: 'На DTU не найдены характеристики протокола.',
        );
      }
      _writeWithoutResponse = mode;
      _nameWithoutResponse = _writeMode(
        _characteristic(services, _nameService, _nameWriter),
      );
      _values = UniversalBle.characteristicValueStream(
        id,
        _receiver,
      ).listen(_events.add, onError: _events.addError);
      _connection = UniversalBle.connectionStream(id).listen((connected) {
        if (connected || _id != id) return;
        final wasReady = _ready;
        unawaited(_clearConnection());
        if (wasReady) {
          _events.addError(
            PlatformException(
              code: 'disconnected',
              message: 'Связь с DTU потеряна.',
            ),
          );
        }
      });
      await UniversalBle.subscribeNotifications(
        id,
        _receiverService,
        _receiver,
        timeout: _ioTimeout,
      );
      _check(id);
      _ready = true;
      _lastId = id;
      return _names[id] ?? 'DTU';
    } catch (error) {
      if (_id == id) await disconnect();
      if (error is PlatformException) rethrow;
      throw PlatformException(
        code: 'ble',
        message: 'Bluetooth Windows: $error',
      );
    }
  }

  void _check(String id) {
    if (_id != id) {
      throw PlatformException(
        code: 'cancelled',
        message: 'Подключение отменено.',
      );
    }
  }

  static BleCharacteristic? _characteristic(
    List<BleService> services,
    String service,
    String characteristic,
  ) => services
      .where((item) => item.uuid == BleUuidParser.string(service))
      .expand((item) => item.characteristics)
      .where((item) => item.uuid == BleUuidParser.string(characteristic))
      .firstOrNull;

  static bool? _writeMode(BleCharacteristic? characteristic) {
    final properties = characteristic?.properties;
    if (properties?.contains(CharacteristicProperty.write) == true) {
      return false;
    }
    if (properties?.contains(CharacteristicProperty.writeWithoutResponse) ==
        true) {
      return true;
    }
    return null;
  }

  Future<void> _clearConnection() async {
    _id = null;
    _ready = false;
    final connection = _connection;
    final values = _values;
    _connection = null;
    _values = null;
    await connection?.cancel();
    await values?.cancel();
  }

  @override
  Future<void> disconnect() async {
    final id = _id;
    await _clearConnection();
    if (id == null) return;
    try {
      await UniversalBle.disconnect(id, timeout: _ioTimeout);
    } on Exception {
      // The peripheral may already have disconnected.
    }
  }

  @override
  Future<void> write(List<int> payload, {bool unsignedChecksum = false}) =>
      _write(
        _writerService,
        _writer,
        DtuProtocol.encodeRequest(payload, unsignedChecksum: unsignedChecksum),
        _writeWithoutResponse,
      );

  @override
  Future<void> rename(String name) async {
    final mode = _nameWithoutResponse;
    if (mode == null) {
      throw PlatformException(
        code: 'unsupported',
        message: 'Плата не предоставила характеристику записи имени.',
      );
    }
    await _write(
      _nameService,
      _nameWriter,
      Uint8List.fromList(name.codeUnits),
      mode,
    );
  }

  Future<void> _write(
    String service,
    String characteristic,
    Uint8List value,
    bool withoutResponse,
  ) async {
    final id = _id;
    if (id == null || !_ready) {
      throw PlatformException(code: 'not_ready', message: 'DTU не подключена.');
    }
    try {
      await UniversalBle.write(
        id,
        service,
        characteristic,
        value,
        withoutResponse: withoutResponse,
        timeout: _ioTimeout,
      );
    } catch (error) {
      throw PlatformException(
        code: 'write',
        message: 'Bluetooth Windows: $error',
      );
    }
  }
}
