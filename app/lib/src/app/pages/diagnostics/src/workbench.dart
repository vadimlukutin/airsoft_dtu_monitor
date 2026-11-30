part of '../index.dart';

extension on DtuSetting {
  String get label => switch (this) {
    DtuSetting.battery => 'Напряжение аккумулятора',
    DtuSetting.safe => 'Положение SAFE',
    DtuSetting.semi => 'Положение SEMI',
    DtuSetting.auto => 'Положение AUTO',
    DtuSetting.firingInterval => 'Интервал срабатываний',
    DtuSetting.trigger => 'Режим спуска',
    DtuSetting.selector => 'Тип селектора',
    DtuSetting.autoLoad => 'Автоподача',
    DtuSetting.sector => 'Секторная шестерня',
    DtuSetting.precocking => 'Предвзвод',
    DtuSetting.interval => 'Задержка одиночных',
    DtuSetting.braking => 'Активный тормоз',
    DtuSetting.fuse => 'Электронный предохранитель',
    DtuSetting.magazine => 'Лимит магазина',
  };

  IconData get icon => switch (this) {
    DtuSetting.battery => Icons.battery_alert,
    DtuSetting.safe => Icons.lock_outline,
    DtuSetting.semi || DtuSetting.auto || DtuSetting.selector => Icons.tune,
    DtuSetting.firingInterval => Icons.timer_outlined,
    DtuSetting.trigger => Icons.touch_app_outlined,
    DtuSetting.autoLoad => Icons.timelapse,
    DtuSetting.sector => Icons.settings_outlined,
    DtuSetting.precocking => Icons.compress,
    DtuSetting.interval => Icons.timer_outlined,
    DtuSetting.braking => Icons.pan_tool_alt_outlined,
    DtuSetting.fuse => Icons.shield_outlined,
    DtuSetting.magazine => Icons.format_list_numbered,
  };

  String get help => switch (this) {
    DtuSetting.battery =>
      'Номинальное напряжение для предупреждения о разряде. Для LiPo 3S — 11,1 В.',
    DtuSetting.safe =>
      'Функция первого положения селектора. Здесь отображается текущее значение.',
    DtuSetting.semi =>
      'Режим в положении SEMI. «Одиночный» — один цикл за нажатие.',
    DtuSetting.auto =>
      'Режим в положении AUTO. Здесь тоже можно выбрать одиночный.',
    DtuSetting.firingInterval =>
      'Пауза между срабатываниями в базовых настройках.',
    DtuSetting.trigger => 'Способ обработки хода спускового крючка.',
    DtuSetting.selector => 'Схема считывания положения селектора.',
    DtuSetting.autoLoad =>
      'Длительность работы автоподачи для гелевых приводов.',
    DtuSetting.sector =>
      'Non DSG для одного зубчатого сектора, DSG для двойного.',

    DtuSetting.precocking =>
      'Задерживает остановку поршня после цикла. При 0 предвзвод отключён.',
    DtuSetting.interval =>
      'Задаёт минимальную паузу между одиночными. При 0 пауза отключена.',
    DtuSetting.braking =>
      'Задаёт силу торможения мотора после цикла. При 0 тормоз отключён.',
    DtuSetting.fuse => 'Порог тока, при котором DTU останавливает мотор.',
    DtuSetting.magazine =>
      'Задаёт число циклов до имитации смены магазина. При 0 лимит отключён.',
  };

  String format(int value) {
    if (options.isNotEmpty) {
      return value >= 0 && value < options.length
          ? options[value]
          : 'Код $value';
    }
    return switch (this) {
      DtuSetting.interval => '$value мс',
      DtuSetting.fuse => '$value А',
      _ => value.toString(),
    };
  }
}

class DiagnosticsWorkbench extends StatefulWidget {
  const DiagnosticsWorkbench({super.key, this.versionLabel});

  final String? versionLabel;

  @override
  State<DiagnosticsWorkbench> createState() => _DiagnosticsWorkbenchState();
}

class _DiagnosticsWorkbenchState extends State<DiagnosticsWorkbench>
    with SingleTickerProviderStateMixin {
  late final session = DiagnosticsSession(
    context.read<DiagnosticsController>(),
  );

  late final TabController _tabs;
  var _activeTab = 0;
  var _wasReconnecting = false;
  late final StreamSubscription<DiagnosticsState> _connection;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this)..addListener(_tabChanged);
    _connection = context.read<DiagnosticsController>().stream.listen((state) {
      if (_wasReconnecting && state.device != null && _tabs.index == 1) {
        _queueSettingsLoad();
      }
      _wasReconnecting = state.reconnecting;
    });
  }

  void _tabChanged() {
    if (_tabs.index == _activeTab) return;
    _activeTab = _tabs.index;
    if (_activeTab == 1) _queueSettingsLoad();
  }

  void _queueSettingsLoad() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _tabs.index == 1) unawaited(_loadOnEntry());
    });
  }

  Future<void> _loadOnEntry() async {
    final controller = session._controller;
    if (!session.connected || session.busy) return;
    if (controller.state.busy) {
      await controller.stream.firstWhere((state) => !state.busy);
    }
    if (mounted && _tabs.index == 1) {
      await session.loadSettings();
    }
  }

  @override
  void dispose() {
    unawaited(_connection.cancel());
    _tabs.dispose();
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: session,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('DTU Monitor'),
            if (widget.versionLabel case final label?)
              Text(label, style: Theme.of(context).textTheme.labelMedium),
          ],
        ),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Показания'),
            Tab(text: 'Настройки'),
            Tab(text: 'Сессии'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          DiagnosticsPage(session: session),
          _settings(),
          _log(),
        ],
      ),
    ),
  );

  Widget _settings() {
    final canRead =
        session.connected && !session.busy && !session._controller.state.busy;
    final canEdit = session.connected && !session.busy && !session.monitoring;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.icon(
          onPressed: canRead ? session.loadSettings : null,
          icon: const Icon(Icons.download_outlined),
          label: const Text('Считать настройки с платы'),
        ),
        if (!session.connected)
          const Text('Подключи DTU на вкладке «Показания».'),
        if (session.monitoring)
          const Text('Для записи выключи монитор датчиков.'),
        if (session.busy) const LinearProgressIndicator(),
        if (session.message case final message?)
          Padding(padding: const EdgeInsets.all(8), child: Text(message)),
        for (final (title, settings) in const [
          ('Аккумулятор', [DtuSetting.battery]),
          (
            'Режимы огня',
            [
              DtuSetting.semi,
              DtuSetting.auto,
              DtuSetting.safe,
              DtuSetting.trigger,
              DtuSetting.selector,
            ],
          ),
          (
            'Цикл и защита',
            [
              DtuSetting.sector,
              DtuSetting.firingInterval,
              DtuSetting.interval,
              DtuSetting.precocking,
              DtuSetting.braking,
              DtuSetting.fuse,
            ],
          ),
          ('Подача', [DtuSetting.autoLoad, DtuSetting.magazine]),
        ]) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          for (final setting in settings)
            _InlineSetting(
              key: ValueKey(setting),
              setting: setting,
              actual: session.settings[setting],
              enabled: canEdit,
              onSave: (value) => _saveSetting(setting, value),
            ),
        ],
      ],
    );
  }

  Future<void> _saveSetting(DtuSetting setting, int value) async {
    await session.save(setting, value);
    final message = session.message;
    if (mounted && message != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget _log() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 12,
            children: [
              FilledButton.icon(
                onPressed:
                    (session.connected || session.debugging) &&
                        !session._snapshotting
                    ? session.toggleRecording
                    : null,
                icon: Icon(
                  session.recording
                      ? Icons.stop_circle_outlined
                      : Icons.fiber_manual_record,
                ),
                label: Text(session.recording ? 'Остановить' : 'Начать запись'),
              ),
              OutlinedButton.icon(
                onPressed:
                    (session.connected || session.debugging) &&
                        !session._snapshotting
                    ? session.toggleDebug
                    : null,
                icon: const Icon(Icons.bug_report_outlined),
                label: Text(
                  session.debugging ? 'Выключить дебаг' : 'Включить дебаг',
                ),
              ),
              if (session.debugging)
                OutlinedButton.icon(
                  onPressed: session.connected ? session.markDebugEvent : null,
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Поставить метку'),
                ),
            ],
          ),
        ),
        if (session.message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: SelectableText(session.message!),
          ),
        if (session.debugging)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text(
              'Дебаг сохраняет снимки при запуске и остановке, между ними — изменения. Gear Sensor зависит от оптических отчётов DTU.',
            ),
          ),
        if (session._loadingHistory)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Загрузка истории сессий…'),
          ),
        if (session._history.isEmpty && !session._loadingHistory)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Начни запись, чтобы создать диагностическую сессию.'),
          ),
        Expanded(
          child: ListView.separated(
            itemCount: session._history.length,
            itemBuilder: (context, index) {
              final log = session._history[index];
              final active = identical(log, session._active);
              return ListTile(
                leading: Icon(
                  active ? Icons.fiber_manual_record : Icons.history,
                ),
                title: Text(log.title(context)),
                subtitle: Text(
                  active ? 'Идёт запись' : 'Записей: ${log.events.length}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _SessionDetails(session, log),
                  ),
                ),
              );
            },
            separatorBuilder: (_, _) => const Divider(height: 1),
          ),
        ),
      ],
    );
  }
}

class _InlineSetting extends StatefulWidget {
  const _InlineSetting({
    super.key,
    required this.setting,
    required this.actual,
    required this.enabled,
    required this.onSave,
  });
  final DtuSetting setting;
  final int? actual;
  final bool enabled;
  final Future<void> Function(int) onSave;

  @override
  State<_InlineSetting> createState() => _InlineSettingState();
}

class _InlineSettingState extends State<_InlineSetting> {
  int? _draft;
  int? _pending;

  Future<void> _commit(int value) async {
    if (_pending != null) return;
    setState(() {
      _draft = null;
      if (value != widget.actual) _pending = value;
    });
    if (_pending == null) return;
    try {
      await widget.onSave(value);
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final setting = widget.setting;
    final actual = widget.actual;
    final draft = _draft;
    final value = (draft ?? _pending ?? actual ?? setting.min).clamp(
      setting.min,
      setting.max,
    );
    final editable = setting != DtuSetting.safe;
    final canAdjust = widget.enabled && _pending == null;
    void update(int newValue) => setState(() => _draft = newValue);

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(setting.icon),
            title: Text(setting.label),
            subtitle: Text(setting.help),
            trailing: IconButton(
              tooltip: 'Схема: ${setting.label}',
              icon: const Icon(Icons.info_outline),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(setting.label),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _SettingIllustration(setting: setting),
                      const SizedBox(height: 12),
                      Text(setting.help),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  actual == null
                      ? 'Значение ещё не считано'
                      : 'На плате: ${setting.format(actual)}',
                ),
                if (editable && setting.options.isNotEmpty)
                  DropdownButton<int>(
                    key: ValueKey('setting-${setting.name}'),
                    isExpanded: true,
                    value:
                        actual != null &&
                            actual >= setting.min &&
                            actual <= setting.max
                        ? actual
                        : null,
                    hint: const Text('Выбрать значение'),
                    items: [
                      for (final (index, option) in setting.options.indexed)
                        DropdownMenuItem(value: index, child: Text(option)),
                    ],
                    onChanged: canAdjust
                        ? (next) {
                            if (next != null) unawaited(_commit(next));
                          }
                        : null,
                  )
                else if (editable)
                  Slider(
                    key: ValueKey('setting-${setting.name}'),
                    min: setting.min.toDouble(),
                    max: setting.max.toDouble(),
                    divisions: setting.max - setting.min,
                    value: value.toDouble(),
                    label: setting.format(value),
                    onChanged: canAdjust
                        ? (next) => update(next.round())
                        : null,
                    onChangeEnd: canAdjust
                        ? (next) => unawaited(_commit(next.round()))
                        : null,
                  ),
                if (_pending case final pending?)
                  Text('Запись: ${setting.format(pending)}…'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingIllustration extends StatelessWidget {
  const _SettingIllustration({required this.setting});
  final DtuSetting setting;

  @override
  Widget build(BuildContext context) {
    final (left, right) = switch (setting) {
      DtuSetting.precocking => (Icons.settings, Icons.compress),
      DtuSetting.interval => (Icons.touch_app_outlined, Icons.schedule),
      DtuSetting.braking => (Icons.settings, Icons.stop_circle_outlined),
      DtuSetting.fuse => (Icons.bolt, Icons.power_off_outlined),
      DtuSetting.magazine => (Icons.numbers, Icons.pause_circle_outline),
      _ => (setting.icon, Icons.memory_outlined),
    };
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Icon(left, size: 34, color: colors.onSecondaryContainer),
          Icon(Icons.arrow_forward, color: colors.onSecondaryContainer),
          Icon(right, size: 34, color: colors.onSecondaryContainer),
        ],
      ),
    );
  }
}
