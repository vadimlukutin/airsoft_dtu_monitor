part of '../index.dart';

class _LogEvent {
  _LogEvent(this.time, this.text, Map<String, double?> values)
    : readings = {
        for (final entry in values.entries)
          if (entry.value?.isFinite ?? false) entry.key: entry.value!,
      } {
    // Extend earlier YAML sessions using the voltage and current already stored.
    if (readings['voltage_v'] case final volts?) {
      for (final mode in const ['start', 'semi', 'auto']) {
        if (readings['current_${mode}_a'] case final amps?) {
          final watts = volts * amps;
          if (watts.isFinite) {
            readings.putIfAbsent('power_${mode}_w', () => watts);
          }
        }
      }
    }
    // These labels also occur in legacy debug snapshots and changes.
    if (!text.startsWith('Изменения | ') &&
        !text.startsWith('Дебаг · ') &&
        !text.startsWith('Датчики | ')) {
      return;
    }
    for (final field in text.split(' | ').skip(1)) {
      if (field.startsWith('${DiagnosticsSession._opticalTrigger}=')) {
        final state = field.split('=').last;
        if (state == 'нажатие' || state == 'отпускание') {
          readings.putIfAbsent(
            'trigger_optical',
            () => state == 'нажатие' ? 1 : 0,
          );
        }
      }
      if (field.startsWith('${DiagnosticsSession._f9Trigger}=')) {
        final state = field.split('=').last;
        if (state.startsWith('ступень ')) {
          readings.putIfAbsent('trigger_f9', () => 1);
        } else if (state.startsWith('отпущен ')) {
          readings.putIfAbsent('trigger_f9', () => 0);
        }
      }
    }
  }

  final DateTime time;
  final String text;
  final Map<String, double> readings;

  // JSON flow mappings are valid YAML and keep each event on one line.
  String get yaml =>
      '  - ${jsonEncode({'time': time.toUtc().toIso8601String(), 'message': text, if (readings.isNotEmpty) 'readings': readings})}\n';

  String get display => '${time.toLocal().toIso8601String()}  $text';

  static _LogEvent? decode(String line) {
    try {
      final data = jsonDecode(line);
      if (data is! Map ||
          data['time'] is! String ||
          data['message'] is! String) {
        return null;
      }
      final time = DateTime.tryParse(data['time'] as String);
      if (time == null) return null;
      final readings = data['readings'];
      return _LogEvent(time, data['message'] as String, {
        if (readings is Map)
          for (final entry in readings.entries)
            if (entry.key is String && entry.value is num)
              entry.key as String: (entry.value as num).toDouble(),
      });
    } on FormatException {
      return null;
    }
  }

  static _LogEvent? fromLegacy(String line) {
    final separator = line.indexOf('  ');
    if (separator < 0) return null;
    final time = DateTime.tryParse(line.substring(0, separator));
    if (time == null) return null;
    final message = line.substring(separator + 2);
    final readings = <String, double?>{};
    for (final field in message.split(' | ')) {
      final colon = field.indexOf(': ');
      if (colon < 0) continue;
      final values = field.substring(colon + 2).split(' / ');
      switch (field.substring(0, colon)) {
        case 'напряжение тек./макс./мин.':
          readings['voltage_v'] = double.tryParse(values.first);
        case 'MOSFET тек./макс./мин.':
          readings['temperature_c'] = double.tryParse(values.first);
        case 'ток пуск/Semi/Auto' when values.length == 3:
          readings['current_start_a'] = double.tryParse(values[0]);
          readings['current_semi_a'] = double.tryParse(values[1]);
          readings['current_auto_a'] = double.tryParse(
            values[2].split(' ').first,
          );
      }
    }
    return _LogEvent(time, message, readings);
  }
}

class _RecordedSession {
  _RecordedSession(this.started, this.events, {this.legacy = false});

  static const header = 'version: 1\nevents:\n';

  final DateTime started;
  final List<_LogEvent> events;
  final bool legacy;

  String get filename => 'dtu-session-${started.microsecondsSinceEpoch}.yaml';

  String title(BuildContext context) {
    if (legacy) return 'Архив прежнего журнала';
    final date = started.toLocal();
    final localizations = MaterialLocalizations.of(context);
    return '${localizations.formatMediumDate(date)} · '
        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(date), alwaysUse24HourFormat: true)}:'
        '${date.second.toString().padLeft(2, '0')}';
  }
}

class _SessionDetails extends StatefulWidget {
  const _SessionDetails(this.session, this.log);

  final DiagnosticsSession session;
  final _RecordedSession log;

  @override
  State<_SessionDetails> createState() => _SessionDetailsState();
}

class _SessionDetailsState extends State<_SessionDetails> {
  bool _exporting = false;

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final path = await widget.session._share(widget.log);
      if (mounted && path != null) _feedback('Сессия сохранена в $path');
    } on PlatformException catch (error) {
      if (mounted) {
        _feedback(error.message ?? 'Не удалось экспортировать сессию.');
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _feedback(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: SelectableText(message)));
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: AnimatedBuilder(
      animation: widget.session,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(widget.log.title(context)),
          actions: [
            IconButton(
              tooltip: 'Экспорт YAML',
              onPressed: _exporting ? null : _export,
              icon: const Icon(Icons.ios_share),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Текстовый лог'),
              Tab(text: 'График'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            ListView.separated(
              itemCount: widget.log.events.length,
              itemBuilder: (context, index) => ListTile(
                title: SelectableText(
                  widget
                      .log
                      .events[widget.log.events.length - 1 - index]
                      .display,
                ),
                dense: true,
              ),
              separatorBuilder: (_, _) => const Divider(height: 1),
            ),
            _SessionGraphs(widget.log),
          ],
        ),
      ),
    ),
  );
}

class _SessionGraphs extends StatelessWidget {
  const _SessionGraphs(this.log);

  final _RecordedSession log;

  static const _metrics = {
    'voltage_v': 'Напряжение, В',
    'temperature_c': 'Температура MOSFET, °C',
    'current_start_a': 'Пусковой ток, А',
    'current_semi_a': 'Ток Semi, А',
    'current_auto_a': 'Ток Auto, А',
    'power_start_w': 'Расчётная мощность при пуске, Вт',
    'power_semi_w': 'Расчётная мощность Semi, Вт',
    'power_auto_w': 'Расчётная мощность Auto, Вт',
    'trigger_optical': 'Спуск по оптическим датчикам',
    'trigger_f9': 'Спуск по запросу F9',
  };

  @override
  Widget build(BuildContext context) {
    final series = <String, List<Offset>>{};
    for (final event in log.events) {
      final seconds = event.time.difference(log.started).inMilliseconds / 1000;
      for (final reading in event.readings.entries) {
        if (_metrics.containsKey(reading.key)) {
          (series[reading.key] ??= []).add(
            Offset(math.max(0, seconds), reading.value),
          );
        }
      }
    }
    if (series.isEmpty) {
      return const Center(
        child: Text('В этой сессии нет показаний для графика.'),
      );
    }

    final duration = log.events.last.time.difference(log.started);
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final metric in _metrics.entries)
          if (series[metric.key] case final points?)
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(metric.value, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 150,
                    child: CustomPaint(
                      painter: _ReadingChart(
                        points,
                        math.max(1, duration.inMilliseconds / 1000),
                        theme.colorScheme,
                        Directionality.of(context),
                        discrete: metric.key.startsWith('trigger_'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class _ReadingChart extends CustomPainter {
  const _ReadingChart(
    this.points,
    this.seconds,
    this.colors,
    this.direction, {
    required this.discrete,
  });

  final List<Offset> points;
  final double seconds;
  final ColorScheme colors;
  final TextDirection direction;
  final bool discrete;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(
      discrete ? 70 : 56,
      9,
      size.width - 20,
      size.height - 24,
    );
    if (plot.width <= 0) return;
    var low = discrete ? 0.0 : points.map((point) => point.dy).reduce(math.min);
    var high = discrete
        ? 1.0
        : points.map((point) => point.dy).reduce(math.max);
    if (low == high) {
      low -= 0.5;
      high += 0.5;
    }

    void label(String text, Offset offset, {bool right = false}) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11),
        ),
        textDirection: direction,
      )..layout();
      painter.paint(
        canvas,
        right ? offset.translate(-painter.width, 0) : offset,
      );
      painter.dispose();
    }

    final grid = Paint()..color = colors.outlineVariant;
    for (var index = 0; index <= 2; index += discrete ? 2 : 1) {
      final fraction = index / 2;
      final y = plot.bottom - plot.height * fraction;
      final value = low + (high - low) * fraction;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      label(
        discrete
            ? (index == 0 ? 'Отпущен' : 'Нажат')
            : value.toStringAsFixed(2),
        Offset(plot.left - 6, y - 7),
        right: true,
      );
    }
    label('0 с', Offset(plot.left, plot.bottom + 6));
    label(
      '${seconds.toStringAsFixed(1)} с',
      Offset(plot.right, plot.bottom + 6),
      right: true,
    );

    final line = Paint()
      ..color = colors.primary
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (final (index, point) in points.indexed) {
      final x = plot.left + plot.width * (point.dx / seconds).clamp(0.0, 1.0);
      final y = plot.bottom - plot.height * (point.dy - low) / (high - low);
      if (discrete || points.length == 1) {
        canvas.drawCircle(Offset(x, y), 3, Paint()..color = colors.primary);
      } else if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(_ReadingChart oldDelegate) =>
      points != oldDelegate.points ||
      seconds != oldDelegate.seconds ||
      colors != oldDelegate.colors ||
      direction != oldDelegate.direction ||
      discrete != oldDelegate.discrete;
}
