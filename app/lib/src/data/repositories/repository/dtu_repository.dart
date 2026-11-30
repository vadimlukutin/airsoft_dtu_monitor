import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../api/dtu_protocol.dart';
import '../api/bluez_dtu.dart';
import '../api/desktop_dtu.dart';
import '../api/windows_dtu.dart';
import '../data_models/dtu_setting.dart';
import '../data_models/telemetry.dart';

class DtuRepository {
  final DesktopDtu? _desktop = switch (Platform.operatingSystem) {
    'linux' => BluezDtu(),
    'windows' => WindowsDtu(),
    _ => null,
  };

  static const _channel = MethodChannel('dev.vadim.l.airsoft.dtu.monitor/ble');
  static const _notifications = EventChannel(
    'dev.vadim.l.airsoft.dtu.monitor/notifications',
  );

  final _debug = StreamController<String>.broadcast(sync: true);
  Stream<String> get debugEvents => _debug.stream;

  final _trigger = StreamController<int>.broadcast(sync: true);
  final _stats = StreamController<(int, int)>.broadcast(sync: true);
  Stream<int> get triggerSamples => _trigger.stream;
  Stream<(int, int)> get statSamples => _stats.stream;

  final _settings = StreamController<(int, int)>.broadcast(sync: true);
  final _sensors = StreamController<DtuSensors>.broadcast(sync: true);
  late final _protocol = DtuProtocol(
    onStats: (id, value) => _stats.add((id, value)),
    onSensorProbe: (status, payload) {
      if (status == 0 && payload.length == 1) _trigger.add(payload.single);
      if (_debug.hasListener) {
        _debug.add(
          'BLE ответ 0xF9 | статус=$status | данные: ${_hex(payload)}',
        );
      }
    },
    onSetting: (id, value) => _settings.add((id, value)),
    onSensors: (optical, extended) =>
        _sensors.add(DtuSensors(optical, extended)),
  );

  Future<List<({String id, String name})>> discover() async {
    final devices =
        await (_desktop?.discover() ??
            _channel.invokeListMethod<Map<Object?, Object?>>('discover')) ??
        [];
    return [
      for (final device in devices)
        (id: device['id'] as String, name: device['name'] as String),
    ];
  }

  Future<String> connectTo(String id) async =>
      (await (_desktop?.connect(address: id) ??
          _channel.invokeMethod<String>('connect', id))) ??
      (throw PlatformException(code: 'ble', message: 'DTU не найдена.'));

  Future<String> connect() async =>
      await (_desktop?.connect() ?? _channel.invokeMethod<String>('connect')) ??
      (throw PlatformException(code: 'ble', message: 'DTU не найдена.'));

  Future<String> reconnect() async =>
      await (_desktop?.connect(reconnect: true) ??
          _channel.invokeMethod<String>('reconnect')) ??
      (throw PlatformException(code: 'ble', message: 'DTU не найдена.'));

  static bool isValidBluetoothName(String name) =>
      RegExp(r'^DTU_EXP_V2(?:-[A-Za-z0-9_-]{1,8})?$').hasMatch(name);

  Future<void> rename(String name) {
    if (!isValidBluetoothName(name)) {
      throw ArgumentError.value(name, 'name');
    }
    return _desktop?.rename(name) ??
        _channel.invokeMethod<void>('rename', name);
  }

  Future<void> disconnect() =>
      _desktop?.disconnect() ?? _channel.invokeMethod<void>('disconnect');

  Stream<DtuSensors> get sensors => _sensors.stream;

  Stream<Telemetry> get telemetry =>
      (_desktop?.packets ??
              _notifications.receiveBroadcastStream().cast<Uint8List>())
          .map((packet) {
            if (_debug.hasListener) {
              _debug.add('BLE RX | ${_hex(packet)}');
            }
            return _protocol.add(packet);
          })
          .where((report) => report != null)
          .cast<Telemetry>();

  Future<void> read() => _readReport(probeSensors: false);

  Future<void> readDebugReport() => _readReport(probeSensors: true);

  Future<void> _readReport({required bool probeSensors}) async {
    _protocol.resetTelemetry();
    if (probeSensors) _trace('0xF9, экспериментальное чтение входов');
    _trace('отчёт тока, температуры и напряжения');
    final desktop = _desktop;
    if (desktop == null) {
      await _channel.invokeMethod<void>(
        probeSensors ? 'readDebugReport' : 'read',
      );
    } else {
      final commands = [
        if (probeSensors) DtuProtocol.sensorProbe,
        ...DtuProtocol.requests,
      ];
      for (final (index, command) in commands.indexed) {
        if (index > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        await desktop.write([command]);
      }
    }
  }

  String _hex(Iterable<int> bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(' ');

  void _trace(String request) {
    if (_debug.hasListener) _debug.add('BLE TX запрос | $request');
  }

  Future<void> readTrigger() async {
    final reply = triggerSamples
        .timeout(
          const Duration(milliseconds: 350),
          onTimeout: (sink) => sink.add(-1),
        )
        .first;
    await (_desktop?.write([DtuProtocol.sensorProbe]) ??
        _channel.invokeMethod<void>('readTrigger'));
    await reply;
  }

  Future<void> readStats() async {
    _trace('счётчики и темп циклов');
    const ids = [15, 25, 26];
    final seen = <int>{};
    final done = Completer<void>();
    final subscription = statSamples.listen((sample) {
      if (seen.add(sample.$1) && seen.length == ids.length) done.complete();
    });
    try {
      final desktop = _desktop;
      if (desktop == null) {
        await _channel.invokeMethod<void>('readStats');
      } else {
        for (final id in ids) {
          await desktop.write([253, id], unsignedChecksum: true);
        }
      }
      await done.future.timeout(
        const Duration(milliseconds: 200),
        onTimeout: () {},
      );
    } finally {
      await subscription.cancel();
    }
  }

  Future<int> readSetting(DtuSetting setting) async {
    _trace('чтение ${setting.name}');
    final reply = Completer<int>();
    final subscription = _settings.stream.listen((entry) {
      if (entry.$1 == setting.readId && !reply.isCompleted) {
        reply.complete(setting.decode(entry.$2));
      }
    });
    try {
      await (_desktop?.write([253, setting.readId], unsignedChecksum: true) ??
          _channel.invokeMethod<void>('readSetting', setting.readId));
      return await reply.future.timeout(const Duration(seconds: 2));
    } finally {
      await subscription.cancel();
    }
  }

  Future<void> writeSetting(DtuSetting setting, int value) {
    _trace('запись ${setting.name}=$value');
    final payload = [setting.writeId, setting.encode(value)];
    return _desktop?.write(payload) ??
        _channel.invokeMethod<void>('writeSetting', payload);
  }

  Future<void> setSensorMonitor(bool enabled) {
    _trace('монитор датчиков: $enabled');
    return _desktop?.write([14, enabled ? 1 : 0], unsignedChecksum: true) ??
        _channel.invokeMethod<void>('monitor', enabled);
  }

  Future<String> logPath() async {
    if (_desktop == null) {
      return (await _channel.invokeMethod<String>('logPath'))!;
    }
    final home =
        Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ??
        Directory.current.path;
    final state = Platform.isWindows
        ? Platform.environment['LOCALAPPDATA'] ?? '$home/AppData/Local'
        : Platform.environment['XDG_STATE_HOME'] ?? '$home/.local/state';
    final folder = await Directory(
      '$state/dtu-monitor',
    ).create(recursive: true);
    return '${folder.path}/dtu-monitor.log';
  }

  Future<String?> shareLog(String text) async {
    if (_desktop == null) {
      return _channel.invokeMethod<String>('shareLog', text);
    }
    try {
      final home =
          Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ??
          Directory.current.path;
      final downloads = Directory('$home/Downloads');
      final folder = await downloads.exists() ? downloads.path : home;
      final file = File(
        '$folder/dtu-monitor-${DateTime.now().millisecondsSinceEpoch}.yaml',
      );
      await file.writeAsString(text, flush: true);
      return file.path;
    } on FileSystemException catch (error) {
      throw PlatformException(
        code: 'export',
        message: 'Не удалось сохранить отчёт: ${error.message}',
      );
    }
  }
}
