import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:flutter/services.dart';

const _adapterInterface = 'org.bluez.Adapter1';
const _deviceInterface = 'org.bluez.Device1';
const _characteristicInterface = 'org.bluez.GattCharacteristic1';

class BluezDtu {
  final _events = StreamController<Uint8List>.broadcast();
  DBusClient? _client;
  DBusRemoteObject? _device;
  DBusRemoteObject? _writer;
  DBusRemoteObject? _nameWriter;
  String _nameWriteType = 'request';
  StreamSubscription<DBusPropertiesChangedSignal>? _deviceChanges;
  StreamSubscription<DBusPropertiesChangedSignal>? _values;
  String? _lastAddress;
  int _generation = 0;
  String _writeType = 'request';

  Stream<Uint8List> get packets => _events.stream;

  Future<List<Map<String, String>>> discover() async {
    final client = DBusClient.system();
    DBusRemoteObject? adapter;
    try {
      final objects = await _objects(client);
      final path = objects.entries
          .where(
            (e) => e.value[_adapterInterface]?['Powered']?.asBoolean() == true,
          )
          .firstOrNull
          ?.key;
      if (path == null) {
        throw PlatformException(
          code: 'adapter',
          message: 'Включи Bluetooth в Linux.',
        );
      }
      final active = _object(client, path);
      await active.callMethod(_adapterInterface, 'SetDiscoveryFilter', [
        DBusDict.stringVariant({'Transport': const DBusString('le')}),
      ]);
      await active.callMethod(_adapterInterface, 'StartDiscovery', const []);
      adapter = active;
      await Future<void>.delayed(const Duration(seconds: 4));
      final found = <String, String>{};
      for (final entry in (await _objects(client)).entries) {
        if (!entry.key.value.startsWith('${path.value}/')) continue;
        final properties = entry.value[_deviceInterface];
        final name = properties?['Name']?.asString();
        final id = properties?['Address']?.asString();
        if (id != null && name != null && _matchesName(name)) found[id] = name;
      }
      return [
        for (final item in found.entries) {'id': item.key, 'name': item.value},
      ];
    } finally {
      try {
        await adapter?.callMethod(_adapterInterface, 'StopDiscovery', const []);
      } finally {
        await client.close();
      }
    }
  }

  static bool _matchesName(String name) =>
      const {'DTU_EXP_V2', 'T238DTU'}.contains(name.toUpperCase()) ||
      name.toUpperCase().startsWith('DTU_EXP_V2-');

  Future<String> connect({bool reconnect = false, String? address}) async {
    final client = DBusClient.system();
    _client = client;
    final generation = ++_generation;
    try {
      final objects = await _objects(client);
      final adapter = objects.entries
          .where(
            (entry) =>
                entry.value[_adapterInterface]?['Powered']?.asBoolean() == true,
          )
          .firstOrNull;
      if (adapter == null) {
        throw PlatformException(
          code: 'adapter',
          message: 'Включи Bluetooth в Linux.',
        );
      }
      final candidate = await _scan(
        client,
        adapter.key,
        generation,
        reconnect ? _lastAddress : address,
      );
      _check(generation);
      final device = _object(client, candidate.key);
      _device = device;
      await device
          .callMethod(_deviceInterface, 'Connect', const [])
          .timeout(const Duration(seconds: 12));
      _check(generation);
      final resolved = await _waitForServices(
        client,
        candidate.key,
        generation,
      );

      DBusRemoteObject? receiver;
      for (final entry in resolved.entries) {
        if (!entry.key.value.startsWith('${candidate.key.value}/')) continue;
        final properties = entry.value[_characteristicInterface];
        final uuid = properties?['UUID']?.asString().toLowerCase();
        switch (uuid) {
          case '0000ffe4-0000-1000-8000-00805f9b34fb':
            receiver = _object(client, entry.key);
          case '0000ff91-0000-1000-8000-00805f9b34fb':
            final flags = properties?['Flags']?.asStringArray() ?? [];
            if (flags.contains('write') ||
                flags.contains('write-without-response')) {
              _nameWriter = _object(client, entry.key);
              _nameWriteType = flags.contains('write') ? 'request' : 'command';
            }
          case '0000ffe9-0000-1000-8000-00805f9b34fb':
            _writer = _object(client, entry.key);
            final flags = properties?['Flags']?.asStringArray();
            _writeType = flags?.contains('write') == true
                ? 'request'
                : 'command';
        }
      }
      if (receiver == null || _writer == null) {
        throw PlatformException(
          code: 'services',
          message: 'На DTU не найдены характеристики протокола.',
        );
      }
      _values = receiver.propertiesChanged.listen((signal) {
        final value = signal.changedProperties['Value'];
        if (generation == _generation &&
            signal.propertiesInterface == _characteristicInterface &&
            value != null) {
          _events.add(Uint8List.fromList(value.asByteArray().toList()));
        }
      });
      await receiver
          .callMethod(_characteristicInterface, 'StartNotify', const [])
          .timeout(const Duration(seconds: 5));
      _check(generation);
      _deviceChanges = device.propertiesChanged.listen((signal) {
        if (generation == _generation &&
            signal.propertiesInterface == _deviceInterface &&
            signal.changedProperties['Connected']?.asBoolean() == false) {
          unawaited(_handleDrop(generation));
        }
      });
      final properties = candidate.value[_deviceInterface]!;
      _lastAddress = properties['Address']?.asString();
      return properties['Name']?.asString() ?? 'DTU_EXP_V2';
    } catch (error) {
      if (generation == _generation) await disconnect();
      if (error is PlatformException) rethrow;
      throw PlatformException(code: 'ble', message: 'BlueZ: $error');
    }
  }

  Future<void> _handleDrop(int generation) async {
    await disconnect();
    if (_generation == generation + 1) {
      _events.addError(
        PlatformException(
          code: 'disconnected',
          message: 'Связь с DTU потеряна.',
        ),
      );
    }
  }

  Future<void> disconnect() async {
    _generation++;
    final device = _device;
    final client = _client;
    final values = _values;
    final deviceChanges = _deviceChanges;
    _device = null;
    _client = null;
    _writer = null;
    _nameWriter = null;
    _values = null;
    _deviceChanges = null;
    try {
      await values?.cancel();
      await deviceChanges?.cancel();
      if (device != null) {
        await device
            .callMethod(_deviceInterface, 'Disconnect', const [])
            .timeout(const Duration(seconds: 2));
      }
    } on Exception {
      // A remote disconnect can remove the D-Bus object before cleanup.
    } finally {
      await client?.close();
    }
  }

  Future<void> write(List<int> payload, {bool unsignedChecksum = false}) async {
    final writer = _writer;
    if (writer == null) {
      throw PlatformException(code: 'not_ready', message: 'DTU не подключена.');
    }
    final sum = payload.fold(
      payload.length,
      (sum, byte) => sum + (byte >= 128 ? byte - 256 : byte),
    );
    final complement = ~sum;
    final checksum =
        (unsignedChecksum ? complement & 255 : complement).remainder(255) & 255;
    return _writeValue(writer, _writeType, [
      255,
      255,
      0,
      payload.length,
      ...payload,
      checksum,
    ]);
  }

  Future<void> rename(String name) async {
    final writer = _nameWriter;
    if (writer == null) {
      throw PlatformException(
        code: 'unsupported',
        message: 'Плата не предоставила характеристику записи имени.',
      );
    }
    await _writeValue(writer, _nameWriteType, name.codeUnits);
  }

  Future<void> _writeValue(
    DBusRemoteObject writer,
    String type,
    List<int> bytes,
  ) async {
    try {
      await writer
          .callMethod(_characteristicInterface, 'WriteValue', [
            DBusArray.byte(bytes),
            DBusDict.stringVariant({'type': DBusString(type)}),
          ])
          .timeout(const Duration(seconds: 5));
    } catch (error) {
      throw PlatformException(
        code: 'write',
        message: 'BlueZ не отправил запрос: $error',
      );
    }
  }

  Future<MapEntry<DBusObjectPath, Map<String, Map<String, DBusValue>>>> _scan(
    DBusClient client,
    DBusObjectPath adapterPath,
    int generation,
    String? address,
  ) async {
    final adapter = _object(client, adapterPath);
    await adapter.callMethod(_adapterInterface, 'SetDiscoveryFilter', [
      DBusDict.stringVariant({'Transport': const DBusString('le')}),
    ]);
    await adapter.callMethod(_adapterInterface, 'StartDiscovery', const []);
    try {
      for (var attempt = 0; attempt < 30; attempt++) {
        _check(generation);
        final objects = await _objects(client);
        for (final entry in objects.entries) {
          if (!entry.key.value.startsWith('${adapterPath.value}/')) continue;
          final data = entry.value[_deviceInterface];
          final name = data?['Name']?.asString();
          final candidateAddress = data?['Address']?.asString();
          if (address != null
              ? candidateAddress == address
              : name != null && _matchesName(name)) {
            return entry;
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      throw PlatformException(
        code: 'not_found',
        message: 'DTU не найдена. Переподключи её питание и повтори поиск.',
      );
    } finally {
      if (generation == _generation) {
        await adapter.callMethod(_adapterInterface, 'StopDiscovery', const []);
      }
    }
  }

  Future<Map<DBusObjectPath, Map<String, Map<String, DBusValue>>>>
  _waitForServices(
    DBusClient client,
    DBusObjectPath device,
    int generation,
  ) async {
    for (var attempt = 0; attempt < 30; attempt++) {
      _check(generation);
      final objects = await _objects(client);
      if (objects[device]?[_deviceInterface]?['ServicesResolved']
              ?.asBoolean() ==
          true) {
        return objects;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    throw PlatformException(
      code: 'services',
      message: 'DTU не завершила обнаружение BLE-служб.',
    );
  }

  void _check(int generation) {
    if (generation != _generation) {
      throw PlatformException(
        code: 'cancelled',
        message: 'Подключение отменено.',
      );
    }
  }

  DBusRemoteObject _object(DBusClient client, DBusObjectPath path) =>
      DBusRemoteObject(client, name: 'org.bluez', path: path);

  Future<Map<DBusObjectPath, Map<String, Map<String, DBusValue>>>> _objects(
    DBusClient client,
  ) async {
    final response = await _object(client, DBusObjectPath('/'))
        .callMethod(
          'org.freedesktop.DBus.ObjectManager',
          'GetManagedObjects',
          const [],
          replySignature: DBusSignature('a{oa{sa{sv}}}'),
        )
        .timeout(const Duration(seconds: 5));
    return response.returnValues.single.asDict().map(
      (path, interfaces) => MapEntry(
        path.asObjectPath(),
        interfaces.asDict().map(
          (name, properties) =>
              MapEntry(name.asString(), properties.asStringVariantDict()),
        ),
      ),
    );
  }
}
