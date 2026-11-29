import 'dart:math' as math;
import 'dart:typed_data';

import '../data_models/telemetry.dart';

class DtuProtocol {
  DtuProtocol({
    this.onSetting,
    this.onSensors,
    this.onSensorProbe,
    this.onStats,
  });
  final void Function(int id, int value)? onSetting;
  final void Function(int id, int value)? onStats;
  final void Function(int optical, int extended)? onSensors;

  final void Function(int status, List<int> payload)? onSensorProbe;

  static Uint8List encodeRequest(
    List<int> payload, {
    bool unsignedChecksum = false,
  }) {
    final sum = payload.fold(
      payload.length,
      (sum, byte) => sum + (byte >= 128 ? byte - 256 : byte),
    );
    final complement = ~sum;
    final checksum =
        (unsignedChecksum ? complement & 255 : complement).remainder(255) & 255;
    return Uint8List.fromList([
      255,
      255,
      0,
      payload.length,
      ...payload,
      checksum,
    ]);
  }

  static const sensorProbe = 0xf9;
  static const requests = [0xfa, 0xfb, 0xfc];
  final _buffer = <int>[];
  final _readings = <int, List<double?>>{};

  void resetTelemetry() => _readings.clear();

  Telemetry? add(Uint8List chunk) {
    _buffer.addAll(chunk);
    while (_buffer.length >= 5) {
      if (_buffer[0] != 0xff || (_buffer[1] != 0xff && _buffer[1] != 0xfe)) {
        _buffer.removeAt(0);
        continue;
      }
      final length = _buffer[3];
      if (length < 2 || length > 32) {
        _buffer.removeAt(0);
        continue;
      }
      final size = length + 5;
      if (_buffer.length < size) break;

      final id = _buffer[5];
      final sum = _buffer
          .sublist(4, size - 1)
          .fold(
            _buffer[2] + length,
            (sum, byte) => sum + (byte >= 128 ? byte - 256 : byte),
          );
      if (((~sum).remainder(255) & 0xff) != _buffer[size - 1]) {
        _buffer.removeAt(0);
        continue;
      }

      final frame = _buffer.sublist(0, size);
      _buffer.removeRange(0, size);
      if (id == sensorProbe) {
        onSensorProbe?.call(frame[4], frame.sublist(6, size - 1));
        continue;
      }
      if (frame[4] != 0) continue;
      if (id == 0xfd && length >= 4) {
        final subcommand = frame[6];
        final width = switch (subcommand) {
          15 || 26 => 4,
          25 => 1,
          _ => 0,
        };
        if (width == 0) {
          onSetting?.call(subcommand, frame[7]);
        } else if (length == 3 + width) {
          var value = 0;
          for (var index = 0; index < width; index++) {
            value |= frame[7 + index] << (8 * index);
          }
          onStats?.call(subcommand, value);
        }
      } else if (id == 14 && length >= 4) {
        onSensors?.call(frame[6], frame[7]);
      }
      if (length != 8 || !requests.contains(id)) continue;

      final raw = [
        for (var index = 6; index < 12; index += 2)
          frame[index] * 256 + frame[index + 1],
      ];
      _readings[id] = switch (id) {
        0xfc => raw.map((value) => math.min(value / 82.7, 12.6)).toList(),
        0xfb => raw.map(_temperature).toList(),
        _ => raw.map((value) => value / 36).toList(),
      };
    }
    if (_readings.length != requests.length) return null;
    final report = Telemetry(
      voltage: _readings[0xfc]!,
      temperature: _readings[0xfb]!,
      current: _readings[0xfa]!,
    );
    _readings.clear();
    return report;
  }

  double? _temperature(int raw) {
    if (raw <= 0 || raw >= 1024) return null;
    final ratio = raw / ((1024 - raw) * 10);
    final value = 1177692.5 / (298.15 * math.log(ratio) + 3950) - 273.15;
    return value.isFinite ? value : null;
  }
}
