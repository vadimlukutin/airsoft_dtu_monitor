import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:airsoft_dtu_monitor/src/data/repositories/api/dtu_protocol.dart';
import 'package:airsoft_dtu_monitor/src/data/repositories/data_models/dtu_setting.dart';

void main() {
  test('records a sensor probe without inventing trigger states', () {
    final replies = <(int, List<int>)>[];
    final protocol = DtuProtocol(
      onSensorProbe: (status, bytes) => replies.add((status, bytes)),
      onSensors: (_, _) => fail('Unverified sensor data was decoded'),
    );
    expect(
      protocol.add(Uint8List.fromList([255, 255, 0, 4, 0, 249, 1, 2, 255])),
      isNull,
    );
    expect(replies.single.$1, 0);
    expect(replies.single.$2, [1, 2]);
  });

  test('routes legacy settings and optical sensor notifications', () {
    int? fuse;
    DtuSensors? inputs;
    final protocol = DtuProtocol(
      onSetting: (id, raw) {
        expect(id, DtuSetting.fuse.readId);
        fuse = DtuSetting.fuse.decode(raw);
      },
      onSensors: (optical, extended) {
        inputs = DtuSensors(optical, extended);
      },
    );
    expect(DtuSetting.fuse.encode(100), 170);
    protocol.add(Uint8List.fromList([255, 254, 0, 4, 0, 253, 13, 170, 71]));
    protocol.add(Uint8List.fromList([255, 254, 0, 4, 0, 14, 32, 1, 204]));
    expect(fuse, 100);
    expect(inputs?.values['Gear Sensor'], isTrue);
    expect(inputs?.values['Auto'], isFalse);
    expect(inputs?.values['Магазин'], isTrue);
  });

  test('routes multi-byte diagnostic counters separately from settings', () {
    final stats = <int, int>{};
    final protocol = DtuProtocol(
      onStats: (id, value) => stats[id] = value,
      onSetting: (_, _) => fail('Diagnostic counter was routed as a setting'),
    );
    protocol.add(
      Uint8List.fromList([
        255,
        255,
        0,
        7,
        0,
        253,
        15,
        163,
        17,
        0,
        0,
        56,
        255,
        255,
        0,
        4,
        0,
        253,
        25,
        20,
        209,
        255,
        255,
        0,
        7,
        0,
        253,
        26,
        57,
        3,
        0,
        0,
        165,
      ]),
    );
    expect(stats, {15: 4515, 25: 20, 26: 825});
  });

  test('decodes split telemetry and rejects damaged packets', () {
    final protocol = DtuProtocol();
    // Synthetic V0.8 reply frames for motor current, MOSFET temperature and voltage.
    final current = Uint8List.fromList([
      255,
      254,
      0,
      8,
      0,
      250,
      1,
      104,
      0,
      72,
      0,
      108,
      223,
    ]);
    final temperature = Uint8List.fromList([
      255,
      254,
      0,
      8,
      0,
      251,
      3,
      163,
      3,
      163,
      3,
      163,
      11,
    ]);
    final voltage = Uint8List.fromList([
      255,
      254,
      0,
      8,
      0,
      252,
      3,
      150,
      3,
      233,
      3,
      57,
      58,
    ]);
    final corrupt = Uint8List.fromList(voltage)..last = 0;
    expect(protocol.add(corrupt), isNull);
    expect(protocol.add(current.sublist(0, 4)), isNull);
    expect(protocol.add(current.sublist(4)), isNull);
    expect(protocol.add(temperature), isNull);
    final report = protocol.add(voltage)!;
    expect(report.current, [10, 2, 3]);
    expect(report.voltage.first, closeTo(11.1, .1));
    expect(report.temperature.first, closeTo(25, 1));
    expect(protocol.add(voltage), isNull);
  });
}
