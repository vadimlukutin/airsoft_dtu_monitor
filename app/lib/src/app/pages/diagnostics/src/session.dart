part of '../index.dart';

class DiagnosticsSession extends ChangeNotifier {
  DiagnosticsSession(this._controller) {
    _reports = _controller.stream.listen(_onReport);
    _inputs = _repository.sensors.listen(_onSensors);
    _triggers = _repository.triggerSamples.listen(_onTrigger);
    _stats = _repository.statSamples.listen((sample) {
      _recordChanges({_statLabels[sample.$1]!: sample.$2.toString()});
    });
    _ready = _loadLog();
  }

  final DiagnosticsController _controller;
  DtuRepository get _repository => _controller._repository;
  late final StreamSubscription<DiagnosticsState> _reports;
  late final StreamSubscription<DtuSensors> _inputs;
  Timer? _poll;
  late final StreamSubscription<int> _triggers;
  late final StreamSubscription<(int, int)> _stats;
  static const _cycleCounter = 'Счётчик циклов';
  static const _statLabels = {
    15: _cycleCounter,
    25: 'Темп (сырое значение)',
    26: 'Время работы (сырое значение)',
  };
  final _debugValues = <String, String>{};
  Future<void>? _debugRead;
  bool _snapshotting = false;
  String? _lastError;
  File? _file;
  late final Future<void> _ready;
  Future<void> _writes = Future.value();
  final _rows = <String>[];
  final settings = <DtuSetting, int>{};
  Telemetry? _lastReport;
  DtuSensors? sensors;
  bool recording = false;
  bool monitoring = false;
  bool debugging = false;
  bool busy = false;
  bool _disposed = false;
  String? message;

  late final List<String> rows = UnmodifiableListView(_rows);
  bool get connected => _controller.state.device != null;

  Future<void> _loadLog() async {
    try {
      final file = File(await _repository.logPath());
      final lines = await file.exists() ? await file.readAsLines() : <String>[];
      if (_disposed) return;
      _file = file;
      _rows.insertAll(0, lines);
      _notify();
    } catch (_) {
      if (_disposed) return;
      message = 'Журнал доступен только до закрытия приложения.';
      _notify();
    }
  }

  void _add(String entry) {
    final line = '${DateTime.now().toIso8601String()}  $entry';
    _rows.add(line);
    _writes = _writes.then((_) async {
      await _ready;
      final file = _file;
      if (file == null) return;
      try {
        await file.writeAsString('$line\n', mode: FileMode.append);
      } on FileSystemException {
        message = 'Не удалось сохранить строку журнала.';
        _notify();
      }
    });
    _notify();
  }

  void _onReport(DiagnosticsState state) {
    if (recording && state.error != null && state.error != _lastError) {
      _add('Ошибка: ${state.error}');
    }
    _lastError = state.error;
    if (state.device == null && !state.busy) {
      if (!state.reconnecting) {
        _poll?.cancel();
        recording = false;
        if (debugging) _finishDebug();
      }
      monitoring = false;
      if (debugging) {
        _recordChanges({for (final key in _debugValues.keys) key: '—'});
      }
      sensors = null;
      settings.clear();
    }
    final report = state.report;
    if (report != null && !identical(_lastReport, report)) {
      _lastReport = report;
      if (debugging) {
        _recordChanges(_telemetryValues(report));
      } else if (recording) {
        _add(
          'Телеметрия | напряжение тек./макс./мин.: ${_format(report.voltage)} В | '
          'MOSFET тек./макс./мин.: ${_format(report.temperature)} °C | '
          'ток пуск/Semi/Auto: ${_format(report.current)} А | '
          'оценка мощности пуск/Semi/Auto: ${_format(_power(report))} Вт',
        );
      }
    }
    _notify();
  }

  void _onSensors(DtuSensors data) {
    if (!monitoring && !debugging) return;
    final previous = sensors?.values;
    sensors = data;
    if (debugging) {
      _recordChanges(_sensorValues(data));
      _notify();
      return;
    }
    final changes = data.values.entries
        .where((item) => previous?[item.key] != item.value)
        .map((item) => '${_sensorLogLabel(item.key)}=${item.value ? 1 : 0}')
        .join(', ');
    if (recording && changes.isNotEmpty) {
      _add('Датчики | $changes');
    } else {
      _notify();
    }
  }

  Future<void> toggleRecording() async {
    if ((!connected && !debugging) || _snapshotting) return;
    final stopping = recording;
    if (debugging) await _endDebug();
    if (_disposed || (stopping && !recording)) return;
    recording = !stopping;
    if (recording) {
      _add('Запись начата · ${_controller.state.device}');
      for (final entry in settings.entries) {
        _add(
          'Настройка | ${entry.key.label}: ${entry.key.format(entry.value)}',
        );
      }
      final snapshot = sensors;
      sensors = null;
      if (snapshot != null) _onSensors(snapshot);
      _startPolling();
      _sample();
    } else {
      _poll?.cancel();
      _add('Запись остановлена');
    }
  }

  Future<void> toggleDebug() async {
    if (_snapshotting || (!connected && !debugging) || busy) return;
    if (debugging) {
      await _endDebug();
      if (recording && connected && !_disposed) _startPolling();
      return;
    }
    _poll?.cancel();
    if (!recording) {
      recording = true;
      _add('Запись начата · ${_controller.state.device}');
    }
    debugging = true;
    _debugValues.clear();
    _debugValues.addAll({
      for (final key in _sensorValues(const DtuSensors(0, 0)).keys) key: '—',
      'Триггер F9': '—',
      for (final label in _statLabels.values) label: '—',
      ..._telemetryValues(null),
      ..._settingsSnapshot(),
    });
    await _captureSnapshot('Дебаг · начальный снимок');
    if (debugging && recording && !_disposed) _startPolling();
  }

  Future<void> _endDebug() async {
    _poll?.cancel();
    await _captureSnapshot('Дебаг · конечный снимок');
    if (debugging && !_disposed) _finishDebug(snapshotAlreadyWritten: true);
  }

  void _finishDebug({bool snapshotAlreadyWritten = false}) {
    if (!snapshotAlreadyWritten) {
      _writeSnapshot('Дебаг · конечный снимок (последние данные)');
    }
    debugging = false;
    _add('Дебаг выключен');
  }

  Future<void> _captureSnapshot(String title) async {
    _snapshotting = true;
    _notify();
    try {
      if (sensors case final data?) _recordChanges(_sensorValues(data));
      await _debugRead;
      if (_controller.state.busy && connected) {
        await _controller.stream.firstWhere((state) => !state.busy);
      }
      if (!debugging || !connected || _disposed) return;
      await _controller.refresh(probeSensors: true);
      if (!debugging || !connected || _disposed) return;
      final report = _controller.state.report;
      if (_controller.state.error == null && report != null) {
        _debugValues.addAll(_telemetryValues(report));
      }
      await _repository.readStats();
    } catch (error) {
      if (!_disposed && debugging) {
        _add('Ошибка чтения снимка: ${_controller._message(error)}');
      }
    } finally {
      _snapshotting = false;
      if (!_disposed && debugging) {
        _debugValues.addAll(_settingsSnapshot());
        _writeSnapshot(
          title,
          note:
              '— = данных нет. Датчики и счётчики: последние полученные значения.',
        );
      }
    }
  }

  void _writeSnapshot(String title, {String? note}) {
    final fields = _debugValues.entries.map(
      (item) => '${item.key}=${item.value}',
    );
    _add('$title | ${fields.join(' | ')}${note == null ? '' : ' | $note'}');
  }

  static String _sensorLogLabel(String label) =>
      label == 'Gear Sensor' ? 'Gear Sensor (FFE4 / 0x0E / бит 5)' : label;

  static Map<String, String> _sensorValues(DtuSensors data) => {
    for (final item in data.values.entries)
      _sensorLogLabel(item.key): item.value ? '1' : '0',
    'Спуск по оптическим датчикам': data.optical & 0x1f != 0
        ? 'нажатие'
        : 'отпускание',
  };

  Map<String, String> _settingsSnapshot() => {
    for (final setting in DtuSetting.values)
      'Настройка · ${setting.label}': settings.containsKey(setting)
          ? setting.format(settings[setting]!)
          : '—',
  };

  static Map<String, String> _telemetryValues(Telemetry? report) {
    String field(double? value, String unit) =>
        value == null ? '—' : '${value.toStringAsFixed(3)} $unit';
    final power = report == null ? null : _power(report);
    return {
      for (final (i, label) in const ['текущее', 'макс.', 'мин.'].indexed)
        'Напряжение · $label': field(report?.voltage[i], 'В'),
      for (final (i, label) in const ['текущая', 'макс.', 'мин.'].indexed)
        'Температура MOSFET · $label': field(report?.temperature[i], '°C'),
      for (final (i, label) in const ['пуск', 'Semi', 'Auto'].indexed)
        'Ток · $label': field(report?.current[i], 'А'),
      for (final (i, label) in const ['пуск', 'Semi', 'Auto'].indexed)
        'Оценка мощности · $label': field(power?[i], 'Вт'),
    };
  }

  void _onTrigger(int value) {
    final stage = switch (value) {
      0x74 => 'отпущен',
      0x54 => 'ступень 1',
      0x50 => 'ступень 2',
      0x40 => 'ступень 3',
      0x00 => 'ступень 4',
      _ => 'неизвестное состояние',
    };
    _recordChanges({
      'Триггер F9': '$stage (0x${value.toRadixString(16).padLeft(2, '0')})',
    });
  }

  void _recordChanges(Map<String, String> values) {
    if (!debugging || _disposed) return;
    final changes = <String>[];
    for (final item in values.entries) {
      final previous = _debugValues[item.key];
      if (previous == item.value) continue;
      _debugValues[item.key] = item.value;
      var change = '${item.key}=${item.value}';
      if (item.key == _cycleCounter) {
        final before = int.tryParse(previous ?? '');
        final after = int.tryParse(item.value);
        if (before != null && after != null && after > before) {
          change += ' (+${after - before} с предыдущего чтения)';
        }
      }
      changes.add(change);
    }
    if (!_snapshotting && changes.isNotEmpty) {
      _add('Изменения | ${changes.join(' | ')}');
    }
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(
      debugging ? const Duration(milliseconds: 10) : const Duration(seconds: 2),
      (_) => debugging ? _pollDebug() : _sample(),
    );
  }

  void _pollDebug() {
    if (!connected ||
        busy ||
        _controller.state.busy ||
        _snapshotting ||
        _debugRead != null) {
      return;
    }
    _debugRead = _readDebug().whenComplete(() => _debugRead = null);
  }

  Future<void> _readDebug() async {
    try {
      await _controller.refresh(probeSensors: true);
      if (connected && !_disposed) await _repository.readStats();
    } catch (error) {
      if (debugging && connected) {
        _recordChanges({'Чтение BLE': _controller._message(error)});
      }
    }
  }

  void markDebugEvent() {
    if (!debugging || !connected) return;
    _add('Метка пользователя');
    _pollDebug();
  }

  void _sample() {
    if (connected && !busy && _debugRead == null && !_controller.state.busy) {
      unawaited(_controller.refresh());
    }
  }

  Future<void> rename(String name) async {
    await _operation(() async {
      await _repository.rename(name);
      message =
          'Имя отправлено. Переподключи питание DTU и проверь имя в поиске.';
      if (recording) _add('Запись имени DTU | $name');
    }, waitForTelemetry: true);
  }

  Future<void> refresh() => _operation(_controller.refresh);

  Future<void> toggleMonitor() async {
    await _operation(() async {
      final enabled = !monitoring;
      monitoring = enabled;
      sensors = null;
      if (!enabled) {
        _recordChanges({
          for (final key in _sensorValues(const DtuSensors(0, 0)).keys)
            key: '—',
        });
      }
      try {
        await _repository.setSensorMonitor(enabled);
      } catch (_) {
        monitoring = false;
        rethrow;
      }
      if (recording) {
        _add('Монитор датчиков: ${enabled ? 'включён' : 'выключен'}');
      }
    });
  }

  Future<void> loadSettings() async {
    await _operation(() async {
      for (final setting in DtuSetting.values) {
        try {
          await _readSetting(setting);
        } on TimeoutException {
          settings.remove(setting);
          message = 'Плата вернула только часть настроек.';
        }
      }
    });
  }

  Future<int> _readSetting(DtuSetting setting) async {
    final value = await _repository.readSetting(setting);
    settings[setting] = value;
    if (debugging) {
      _recordChanges({'Настройка · ${setting.label}': setting.format(value)});
    } else if (recording) {
      _add('Настройка | ${setting.label}: ${setting.format(value)}');
    } else {
      _notify();
    }
    return value;
  }

  Future<void> save(DtuSetting setting, int value) async {
    await _operation(() async {
      await _repository.writeSetting(setting, value);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      try {
        final actual = await _repository.readSetting(setting);
        settings[setting] = actual;
        if (actual != value) {
          message =
              'Плата вернула ${setting.format(actual)}. Изменение не подтверждено.';
        } else {
          message =
              'Плата подтвердила ${setting.label.toLowerCase()}: ${setting.format(actual)}.';
        }
      } on TimeoutException {
        settings.remove(setting);
        message =
            'Команда записи отправлена. Плата не вернула значение для проверки.';
      }
      if (debugging) _recordChanges(_settingsSnapshot());
      if (recording) _add('Запись настройки | $message');
    }, waitForTelemetry: true);
  }

  Future<void> disconnect() async {
    await _operation(() async {
      if (recording) await toggleRecording();
      if (monitoring) await _repository.setSensorMonitor(false);
      await _controller.disconnect();
    });
  }

  Future<void> share() async {
    try {
      final path = await _repository.shareLog(
        'DTU Monitor · журнал диагностики\n'
        'Мощность — оценка по показаниям напряжения и тока.\n\n'
        '${_rows.join('\n')}\n',
      );
      if (path != null) {
        message = 'Журнал сохранён в $path';
        _notify();
      }
    } on PlatformException catch (error) {
      message = error.message ?? 'Не удалось выгрузить журнал.';
      _notify();
    }
  }

  Future<void> _operation(
    Future<void> Function() action, {
    bool waitForTelemetry = false,
  }) async {
    if (!connected ||
        busy ||
        _snapshotting ||
        (!waitForTelemetry && _controller.state.busy)) {
      return;
    }
    busy = true;
    message = null;
    _notify();
    try {
      await _debugRead;
      if (_controller.state.busy) {
        await _controller.stream.firstWhere((state) => !state.busy);
        if (!connected || _disposed) {
          message = 'Соединение потеряно до записи.';
          return;
        }
      }
      if (connected && !_disposed) await action();
    } catch (error) {
      message = _controller._message(error);
      if (recording) _add('Ошибка: $message');
    } finally {
      busy = false;
      _notify();
    }
  }

  static List<double?> _power(Telemetry report) => [
    for (final current in report.current)
      if (current != null && report.voltage.first != null)
        report.voltage.first! * current
      else
        null,
  ];

  static String _format(List<double?> values) =>
      values.map((value) => value?.toStringAsFixed(1) ?? '—').join(' / ');

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    unawaited(_reports.cancel());
    unawaited(_inputs.cancel());
    unawaited(_triggers.cancel());
    unawaited(_stats.cancel());
    super.dispose();
  }
}
