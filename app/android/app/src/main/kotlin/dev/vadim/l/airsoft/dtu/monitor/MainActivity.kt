package dev.vadim.l.airsoft.dtu.monitor

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.content.Intent
import androidx.core.content.FileProvider
import java.io.File
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

@SuppressLint("MissingPermission")
class MainActivity : FlutterActivity() {
    private val handler = Handler(Looper.getMainLooper())
    private val adapter get() = getSystemService(BluetoothManager::class.java)?.adapter
    private var gatt: BluetoothGatt? = null
    private var scanning = false
    private var connecting: MethodChannel.Result? = null
    private var discovering: MethodChannel.Result? = null
    private val candidates = linkedMapOf<String, String>()
    private var reading: MethodChannel.Result? = null
    private var writingTo: BluetoothGattCharacteristic? = null
    private var sink: EventChannel.EventSink? = null
    private var deviceName = ""
    private var lastAddress: String? = null
    private var targetAddress: String? = null
    private val packets = ArrayDeque<ByteArray>()
    private val rx = uuid("ffe4")
    private val tx = uuid("ffe9")
    private val cccd = uuid("2902")
    private val scanTimeout = Runnable {
        val result = discovering
        if (result == null) fail("DTU не найдена. Переподключи её питание и повтори поиск.")
        else {
            stopScan()
            discovering = null
            result.success(candidates.map { (id, name) -> mapOf("id" to id, "name" to name) })
            candidates.clear()
        }
    }
    private val connectionTimeout = Runnable { fail("DTU не ответила при подключении.") }
    private val writeTimeout = Runnable { fail("DTU не подтвердила запрос отчёта.") }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val messenger = engine.dartExecutor.binaryMessenger
        EventChannel(messenger, "dev.vadim.l.airsoft.dtu.monitor/notifications").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    sink = events
                }

                override fun onCancel(arguments: Any?) {
                    sink = null
                }
            },
        )
        MethodChannel(messenger, "dev.vadim.l.airsoft.dtu.monitor/ble").setMethodCallHandler { call, result ->
            when (call.method) {
                "discover" -> connect(result, null, discoverOnly = true)
                "connect" -> connect(result, call.arguments as? String)
                "reconnect" -> {
                    val address = lastAddress
                    if (address != null) connect(result, address)
                    else result.error("no_device", "Нет сохранённой DTU.", null)
                }
                "disconnect" -> {
                    discovering?.error("cancelled", "Поиск отменён.", null)
                    connecting?.error("cancelled", "Подключение отменено.", null)
                    reading?.error("cancelled", "Соединение закрыто.", null)
                    closeConnection()
                    result.success(null)
                }
                "rename" -> {
                    val name = call.arguments as? String
                    val characteristic = gatt?.getService(uuid("ff90"))?.getCharacteristic(uuid("ff91"))
                    if (name == null || !name.matches(Regex("DTU_EXP_V2(?:-[A-Za-z0-9_-]{1,8})?"))) {
                        result.error("invalid", "Недопустимое имя DTU.", null)
                    } else if (characteristic == null || characteristic.properties and
                        (BluetoothGattCharacteristic.PROPERTY_WRITE or BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) == 0) {
                        result.error("unsupported", "Плата не предоставила характеристику записи имени.", null)
                    } else queue(result, listOf(name.toByteArray(Charsets.UTF_8)), characteristic)
                }
                "read" -> queue(result, (250..252).map { packet(listOf(it)) })
                "readDebugReport" -> queue(result, (249..252).map { packet(listOf(it)) })
                "readTrigger" -> queue(result, listOf(packet(listOf(249))))
                "readStats" -> queue(result, listOf(15, 25, 26).map { packet(listOf(253, it), true) })
                "readSetting" -> {
                    val id = call.arguments as? Int
                    if (id != null && (id in 0..11 || id in 13..14)) queue(result, listOf(packet(listOf(253, id), true)))
                    else result.error("invalid", "Неизвестный параметр.", null)
                }
                "writeSetting" -> {
                    val values = call.arguments as? List<*>
                    val id = values?.getOrNull(0) as? Int
                    val value = values?.getOrNull(1) as? Int
                    val allowed = when (id) {
                        1 -> 0..3
                        3, 4 -> 0..5
                        5, 7, 11, 16 -> 0..255
                        6, 10 -> 0..6
                        8 -> 0..2
                        9, 12 -> 0..1
                        13 -> 170..255
                        else -> IntRange.EMPTY
                    }
                    if (id != null && value != null && value in allowed) {
                        queue(result, listOf(packet(listOf(id, value))))
                    } else result.error("invalid", "Параметр вне допустимого диапазона.", null)
                }
                "monitor" -> queue(result, listOf(packet(listOf(14, if (call.arguments == true) 1 else 0), true)))
                "logPath" -> result.success(File(filesDir, "dtu-monitor.log").absolutePath)
                "shareLog" -> shareLog(call.arguments as? String ?: "", result)
                else -> result.notImplemented()
            }
        }
    }

    private fun connect(result: MethodChannel.Result, address: String?, discoverOnly: Boolean = false) {
        if (connecting != null || discovering != null || gatt != null) {
            result.error("busy", "Соединение уже открыто.", null)
            return
        }
        if (discoverOnly) discovering = result else connecting = result
        targetAddress = address
        val permissions = if (Build.VERSION.SDK_INT >= 31) {
            arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }
        val missing = permissions.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (missing.isEmpty()) startScan() else requestPermissions(missing.toTypedArray(), 238)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, results)
        if (requestCode != 238 || (connecting == null && discovering == null)) return
        if (results.isNotEmpty() && results.all { it == PackageManager.PERMISSION_GRANTED }) {
            startScan()
        } else {
            fail("Разреши доступ к Bluetooth. На Android 11 и более ранних версиях для поиска нужен доступ к местоположению.")
        }
    }

    private fun startScan() {
        val scanner = adapter?.bluetoothLeScanner
        if (scanner == null) {
            fail("Включи Bluetooth и повтори поиск.")
            return
        }
        scanning = true
        scanner.startScan(scanCallback)
        handler.postDelayed(scanTimeout, if (discovering == null) 12_000 else 4_000)
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            handler.post {
                if (!scanning) return@post
                if (targetAddress != null && targetAddress != result.device.address) return@post
                val name = result.scanRecord?.deviceName ?: result.device.name ?: return@post
                if (targetAddress == null && !name.equals("T238DTU", true) &&
                    !name.equals("DTU_EXP_V2", true) && !name.startsWith("DTU_EXP_V2-", true)) return@post
                if (discovering != null) {
                    candidates[result.device.address] = name
                    return@post
                }
                stopScan()
                deviceName = name
                gatt = result.device.connectGatt(this@MainActivity, false, callback, BluetoothDevice.TRANSPORT_LE)
                handler.postDelayed(connectionTimeout, 12_000)
            }
        }

        override fun onScanFailed(errorCode: Int) {
            handler.post { if (scanning) fail("Ошибка поиска Bluetooth ($errorCode).") }
        }
    }

    private val callback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(link: BluetoothGatt, status: Int, state: Int) {
            handler.post {
                if (link !== gatt) return@post
                if (status != BluetoothGatt.GATT_SUCCESS || state == BluetoothProfile.STATE_DISCONNECTED) {
                    fail("Соединение с DTU потеряно.")
                } else if (state == BluetoothProfile.STATE_CONNECTED && !link.discoverServices()) {
                    fail("Не удалось прочитать службы Bluetooth.")
                }
            }
        }

        override fun onServicesDiscovered(link: BluetoothGatt, status: Int) {
            handler.post {
                if (link !== gatt) return@post
                val notify = link.getService(uuid("ffe0"))?.getCharacteristic(rx)
                val descriptor = notify?.getDescriptor(cccd)
                if (status != BluetoothGatt.GATT_SUCCESS || notify == null || descriptor == null ||
                    link.getService(uuid("ffe5"))?.getCharacteristic(tx) == null ||
                    !link.setCharacteristicNotification(notify, true)
                ) {
                    fail("На устройстве нет служб протокола T238 V2.0.")
                    return@post
                }
                val value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                val started = if (Build.VERSION.SDK_INT >= 33) {
                    link.writeDescriptor(descriptor, value) == BluetoothStatusCodes.SUCCESS
                } else {
                    @Suppress("DEPRECATION")
                    descriptor.value = value
                    @Suppress("DEPRECATION")
                    link.writeDescriptor(descriptor)
                }
                if (!started) fail("Не удалось подписаться на отчёты DTU.")
            }
        }

        override fun onDescriptorWrite(link: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            handler.post {
                if (link !== gatt || descriptor.uuid != cccd || connecting == null) return@post
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    fail("DTU отклонила подписку на отчёты.")
                    return@post
                }
                handler.removeCallbacks(connectionTimeout)
                lastAddress = link.device.address
                connecting?.success(deviceName)
                connecting = null
            }
        }

        override fun onCharacteristicWrite(link: BluetoothGatt, characteristic: BluetoothGattCharacteristic, status: Int) {
            handler.post {
                if (link !== gatt || characteristic !== writingTo || reading == null) return@post
                if (status == BluetoothGatt.GATT_SUCCESS) {
                    if (packets.isEmpty()) sendNext()
                    else handler.postDelayed({ if (link === gatt && reading != null) sendNext() }, 15)
                } else fail("Не удалось отправить запрос отчёта ($status).")
            }
        }

        @Deprecated("Used on Android 12 and older")
        override fun onCharacteristicChanged(link: BluetoothGatt, characteristic: BluetoothGattCharacteristic) {
            @Suppress("DEPRECATION")
            forward(link, characteristic, characteristic.value.copyOf())
        }

        override fun onCharacteristicChanged(link: BluetoothGatt, characteristic: BluetoothGattCharacteristic, value: ByteArray) {
            forward(link, characteristic, value)
        }
    }

    private fun forward(link: BluetoothGatt, characteristic: BluetoothGattCharacteristic, value: ByteArray) {
        handler.post { if (link === gatt && characteristic.uuid == rx) sink?.success(value) }
    }

    private fun packet(payload: List<Int>, unsignedChecksum: Boolean = false): ByteArray {
        val sum = payload.sumOf { it.toByte().toInt() } + payload.size
        val complement = sum.inv()
        val checksum = (if (unsignedChecksum) complement and 255 else complement) % 255
        return byteArrayOf(-1, -1, 0, payload.size.toByte(), *payload.map { it.toByte() }.toByteArray(), checksum.toByte())
    }

    private fun queue(
        result: MethodChannel.Result,
        commands: List<ByteArray>,
        characteristic: BluetoothGattCharacteristic? = gatt?.getService(uuid("ffe5"))?.getCharacteristic(tx),
    ) {
        if (connecting != null || reading != null || characteristic == null) {
            result.error("not_ready", "DTU не готова к обмену.", null)
            return
        }
        reading = result
        writingTo = characteristic
        packets.addAll(commands)
        handler.postDelayed(writeTimeout, 5_000)
        sendNext()
    }

    private fun shareLog(text: String, result: MethodChannel.Result) {
        try {
            val folder = File(cacheDir, "exports").apply { mkdirs() }
            val file = File(folder, "dtu-monitor-${System.currentTimeMillis()}.yaml").apply { writeText(text) }
            val uri = FileProvider.getUriForFile(this, "$packageName.exports", file)
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(intent, "Поделиться журналом DTU"))
            result.success(null)
        } catch (error: Exception) {
            result.error("share", "Не удалось выгрузить журнал.", null)
        }
    }

    private fun sendNext() {
        val packet = packets.removeFirstOrNull()
        if (packet == null) {
            handler.removeCallbacks(writeTimeout)
            reading?.success(null)
            reading = null
            writingTo = null
            return
        }
        val link = gatt ?: return
        val characteristic = writingTo
        if (characteristic == null) {
            fail("Характеристика запроса недоступна.")
            return
        }
        val kind = if (characteristic.properties and BluetoothGattCharacteristic.PROPERTY_WRITE != 0)
            BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT else BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
        val started = if (Build.VERSION.SDK_INT >= 33) {
            link.writeCharacteristic(characteristic, packet, kind) == BluetoothStatusCodes.SUCCESS
        } else {
            characteristic.writeType = kind
            @Suppress("DEPRECATION")
            characteristic.value = packet
            @Suppress("DEPRECATION")
            link.writeCharacteristic(characteristic)
        }
        if (!started) fail("Не удалось запросить отчёт DTU.")
    }

    private fun stopScan() {
        if (scanning) adapter?.bluetoothLeScanner?.stopScan(scanCallback)
        scanning = false
        handler.removeCallbacks(scanTimeout)
    }

    private fun fail(message: String) {
        val wasConnected = gatt != null && connecting == null
        discovering?.error("ble", message, null)
        connecting?.error("ble", message, null)
        reading?.error("ble", message, null)
        closeConnection()
        if (wasConnected) sink?.error("disconnected", message, null)
    }

    private fun closeConnection() {
        stopScan()
        handler.removeCallbacks(connectionTimeout)
        handler.removeCallbacks(writeTimeout)
        packets.clear()
        gatt?.close()
        gatt = null
        connecting = null
        discovering = null
        candidates.clear()
        writingTo = null
        targetAddress = null
        reading = null
    }

    override fun onDestroy() {
        closeConnection()
        super.onDestroy()
    }

    private fun uuid(short: String): UUID =
        UUID.fromString("0000$short-0000-1000-8000-00805f9b34fb")
}
