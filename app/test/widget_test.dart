import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:airsoft_dtu_monitor/src/app/pages/diagnostics/index.dart';
import 'package:airsoft_dtu_monitor/src/data/repositories/data_models/dtu_setting.dart';
import 'package:airsoft_dtu_monitor/src/data/repositories/data_models/telemetry.dart';
import 'package:airsoft_dtu_monitor/src/data/repositories/repository/dtu_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:airsoft_dtu_monitor/main.dart';

void main() {
  testWidgets('shows the DTU scan action on startup', (tester) async {
    await tester.pumpWidget(
      const DiagnosticsApp(versionLabel: 'Версия 0.3.5 · билд 16'),
    );
    expect(find.text('DTU Monitor'), findsOneWidget);
    expect(find.text('Версия 0.3.5 · билд 16'), findsOneWidget);
    expect(find.text('Найти DTU'), findsOneWidget);

    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    expect(find.text('Считать настройки с платы'), findsOneWidget);
    expect(find.text('Напряжение аккумулятора'), findsOneWidget);

    await tester.tap(find.text('Сессии'));
    await tester.pumpAndSettle();
    expect(find.text('Начать запись'), findsOneWidget);
  });

  testWidgets('selects a specific board when discovery returns two DTUs', (
    tester,
  ) async {
    final repository = _TestRepository()
      ..candidates = [
        (id: 'board-1', name: 'DTU_EXP_V2'),
        (id: 'board-2', name: 'DTU_EXP_V2'),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => DiagnosticsController(repository),
          child: const DiagnosticsWorkbench(),
        ),
      ),
    );
    await tester.tap(find.text('Найти DTU'));
    await tester.pumpAndSettle();
    expect(repository.selected, isNull);
    await tester.tap(find.text('board-2'));
    await tester.pumpAndSettle();
    expect(repository.selected, 'board-2');
    await tester.tap(find.text('Изменить имя DTU'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField)).initialValue,
      'DTU_EXP_V2',
    );
    await tester.enterText(find.byType(TextFormField), 'DTU_EXP_V2-bench');
    await tester.tap(find.text('Записать'));
    await tester.pumpAndSettle();
    expect(repository.renamed, 'DTU_EXP_V2-bench');
    await tester.pumpWidget(const SizedBox());
    await repository.events.close();
  });

  testWidgets('loads settings on tab entry and verifies an inline change', (
    tester,
  ) async {
    final repository = _TestRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => DiagnosticsController(repository),
          child: const DiagnosticsWorkbench(),
        ),
      ),
    );
    await tester.tap(find.text('Найти DTU'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    expect(repository.reads, DtuSetting.values);
    expect(find.text('Аккумулятор'), findsOneWidget);
    final semi = find.byKey(const ValueKey('setting-semi'));
    await tester.dragUntilVisible(
      semi,
      find.byType(ListView),
      const Offset(0, -240),
    );
    expect(tester.widget<DropdownButton<int>>(semi).onChanged, isNotNull);
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('setting-battery')),
      find.byType(ListView),
      const Offset(0, 240),
    );
    expect(find.text('На плате: 7,4 В'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('setting-battery')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('11,1 В').last);
    await tester.pumpAndSettle();
    expect(repository.writes, [(DtuSetting.battery, 2)]);
    expect(repository.reads, [...DtuSetting.values, DtuSetting.battery]);
    expect(find.text('На плате: 11,1 В'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('Плата подтвердила'),
      ),
      findsOneWidget,
    );

    final slider = find.byKey(const ValueKey('setting-precocking'));
    await tester.dragUntilVisible(
      slider,
      find.byType(ListView),
      const Offset(0, -350),
    );
    final control = tester.widget<Slider>(slider);
    control.onChanged!(20);
    await tester.pump();
    expect(repository.writes, [(DtuSetting.battery, 2)]);
    control.onChangeEnd!(20);
    await tester.pumpAndSettle();
    expect(repository.writes, [
      (DtuSetting.battery, 2),
      (DtuSetting.precocking, 20),
    ]);
  });

  testWidgets('can change a value even if its original value is unreadable', (
    tester,
  ) async {
    final repository = _TestRepository()..skipInitialBatteryRead = true;
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => DiagnosticsController(repository),
          child: const DiagnosticsWorkbench(),
        ),
      ),
    );
    await tester.tap(find.text('Найти DTU'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();

    final battery = find.byKey(const ValueKey('setting-battery'));
    expect(tester.widget<DropdownButton<int>>(battery).value, isNull);
    await tester.tap(battery);
    await tester.pumpAndSettle();
    await tester.tap(find.text('11,1 В').last);
    await tester.pumpAndSettle();
    expect(repository.writes, [(DtuSetting.battery, 2)]);
    expect(find.text('На плате: 11,1 В'), findsOneWidget);
  });

  testWidgets('reconnects after a drop and cancels when requested', (
    tester,
  ) async {
    final repository = _TestRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => DiagnosticsController(repository),
          child: const DiagnosticsWorkbench(),
        ),
      ),
    );
    await tester.tap(find.text('Найти DTU'));
    await tester.pumpAndSettle();
    expect(repository.reportReads, 1);
    expect(find.text('Входное напряжение'), findsOneWidget);

    repository.drop();
    await tester.pumpAndSettle();
    expect(find.text('Переподключение к DTU…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    await tester.pump();
    expect(repository.reconnections, 1);
    expect(repository.reportReads, 2);
    expect(find.text('Подключено по Bluetooth'), findsOneWidget);

    repository.drop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отменить переподключение'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(repository.reconnections, 1);
    expect(find.text('Найти DTU'), findsOneWidget);
    await repository.events.close();
  });

  testWidgets('records, exports and restores a diagnostic session', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('dtu-session-test-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final repository = _TestRepository()
      ..testLogPath = '${directory.path}/dtu-monitor.log';
    Widget app() => MaterialApp(
      home: BlocProvider(
        create: (_) => DiagnosticsController(repository),
        child: const DiagnosticsWorkbench(),
      ),
    );

    Future<void> waitForIo(bool Function() done) async {
      for (var attempt = 0; attempt < 100 && !done(); attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(done(), isTrue);
    }

    await tester.pumpWidget(app());
    await tester.tap(find.text('Найти DTU'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сессии'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Включить дебаг'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Идёт запись'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Дебаг · начальный снимок'), findsOneWidget);
    expect(
      find.textContaining('Gear Sensor (FFE4 / 0x0E / бит 5)=—'),
      findsOneWidget,
    );
    final readsAtStart = repository.triggerReads;
    final statsAtStart = repository.statsReads;
    for (var index = 0; index < 5; index++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(repository.triggerReads - readsAtStart, 5);
    expect(repository.statsReads - statsAtStart, 5);
    repository.triggers.add(0x54);
    repository.triggers.add(0x54);
    repository.inputs.add(const DtuSensors(33, 0));
    repository.inputs.add(const DtuSensors(33, 0));
    repository.inputs.add(const DtuSensors(1, 0));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Изменения | Триггер F9=ступень 1'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Изменения | Gear Sensor (FFE4 / 0x0E / бит 5)=0'),
      findsOneWidget,
    );
    repository.triggers.add(0x74);
    repository.inputs.add(const DtuSensors(0, 0));
    repository.stats.add((15, 4573));
    repository.stats.add((15, 4575));
    repository.stats.add((15, 4575));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Счётчик циклов=4575 (+2 с предыдущего чтения)'),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Остановить'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Записей:'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Дебаг · конечный снимок'), findsOneWidget);
    expect(
      find.textContaining('Напряжение · текущее=11.100 В'),
      findsOneWidget,
    );
    await tester.tap(find.text('График'));
    await tester.pumpAndSettle();
    expect(find.text('Напряжение, В'), findsOneWidget);

    await tester.tap(find.byTooltip('Экспорт YAML'));
    await tester.pumpAndSettle();
    final exported = repository.exported!;
    expect(exported, startsWith('version: 1\nevents:\n'));
    final entries = exported
        .split('\n')
        .where((line) => line.startsWith('  - '))
        .map((line) => jsonDecode(line.substring(4)) as Map);
    expect(entries.first['message'], startsWith('Запись начата'));
    expect(entries.last['message'], 'Запись остановлена');
    expect(
      entries.any((entry) => entry['readings']?['voltage_v'] == 11.1),
      isTrue,
    );
    for (final key in ['trigger_optical', 'trigger_f9']) {
      expect(
        entries.map((entry) => entry['readings']?[key]).whereType<num>(),
        containsAll([0, 1]),
      );
    }
    expect(
      entries.any((entry) => entry['readings']?['power_start_w'] == 111),
      isTrue,
    );
    final sessions = Directory('${directory.path}/sessions');
    List<File> files() => sessions.existsSync()
        ? sessions.listSync().whereType<File>().toList()
        : [];
    await waitForIo(
      () => files().any((file) => file.readAsStringSync() == exported),
    );
    expect(files(), hasLength(1));
    expect(files().single.path, endsWith('.yaml'));

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app());
    await tester.tap(find.text('Сессии'));
    await tester.pumpAndSettle();
    final savedSession = find.textContaining('Записей:');
    await waitForIo(() => savedSession.evaluate().isNotEmpty);
    await tester.tap(savedSession);
    await tester.pumpAndSettle();
    expect(find.textContaining('Запись остановлена'), findsOneWidget);
    await tester.tap(find.text('График'));
    await tester.pumpAndSettle();
    expect(find.text('Напряжение, В'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await repository.events.close();
    await repository.inputs.close();
    await repository.triggers.close();
    await repository.stats.close();
  });
}

class _TestRepository extends DtuRepository {
  String? exported;
  String? testLogPath;

  @override
  Future<String?> shareLog(String text) async {
    exported = text;
    return null;
  }

  final reads = <DtuSetting>[];
  final writes = <(DtuSetting, int)>[];
  int value = 1;
  bool skipInitialBatteryRead = false;
  int reconnections = 0;
  int reportReads = 0;
  int triggerReads = 0;
  int statsReads = 0;
  final events = StreamController<Telemetry>.broadcast();
  final inputs = StreamController<DtuSensors>.broadcast();
  final triggers = StreamController<int>.broadcast();
  final stats = StreamController<(int, int)>.broadcast();

  @override
  Stream<(int, int)> get statSamples => stats.stream;

  @override
  Stream<DtuSensors> get sensors => inputs.stream;

  @override
  Stream<int> get triggerSamples => triggers.stream;

  @override
  Future<void> readStats() async {
    statsReads++;
  }

  void drop() => events.addError(PlatformException(code: 'disconnected'));

  @override
  Future<String> reconnect() async {
    reconnections++;
    return 'T238DTU';
  }

  @override
  Future<List<({String id, String name})>> discover() async => candidates;

  List<({String id, String name})> candidates = [(id: 'a', name: 'T238DTU')];
  String? selected;
  String? renamed;

  @override
  Future<void> rename(String name) async {
    renamed = name;
  }

  @override
  Future<String> connectTo(String id) async {
    selected = id;
    return candidates.firstWhere((candidate) => candidate.id == id).name;
  }

  @override
  Future<void> disconnect() async {}

  @override
  Stream<Telemetry> get telemetry => events.stream;

  @override
  Future<void> readDebugReport() {
    triggerReads++;
    return read();
  }

  @override
  Future<void> readTrigger() async {
    triggerReads++;
  }

  @override
  Future<void> read() async {
    reportReads++;
    events.add(
      const Telemetry(
        voltage: [11.1, 12.6, 10.2],
        temperature: [25, 25, 24],
        current: [10, 12, 14],
      ),
    );
  }

  @override
  Future<String> logPath() async =>
      testLogPath ?? (throw UnsupportedError('Test has no log file'));

  @override
  Future<int> readSetting(DtuSetting setting) async {
    reads.add(setting);
    if (setting == DtuSetting.battery &&
        skipInitialBatteryRead &&
        writes.isEmpty) {
      throw TimeoutException('No reply');
    }
    return setting == DtuSetting.battery ? value : setting.min;
  }

  @override
  Future<void> writeSetting(DtuSetting setting, int updated) async {
    writes.add((setting, updated));
    value = updated;
  }
}
