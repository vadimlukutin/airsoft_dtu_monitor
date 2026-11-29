part of '../index.dart';

class DiagnosticsPage extends StatelessWidget {
  const DiagnosticsPage({super.key, required this.session});

  final DiagnosticsSession session;

  @override
  Widget build(BuildContext context) {
    final controller = context.read<DiagnosticsController>();
    return BlocBuilder<DiagnosticsController, DiagnosticsState>(
      builder: (context, state) {
        final report = state.report;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              state.device ?? 'T238 DTU V2.0 Bluetooth',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              state.reconnecting
                  ? 'Переподключение к DTU…'
                  : state.device == null
                  ? 'Включи Bluetooth и подай питание на DTU перед поиском.'
                  : 'Подключено по Bluetooth',
            ),
            const SizedBox(height: 16),
            if (state.busy) const LinearProgressIndicator(),
            if (state.error case final error?) ...[
              const SizedBox(height: 12),
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            if (state.reconnecting)
              TextButton(
                onPressed: controller.disconnect,
                child: const Text('Отменить переподключение'),
              )
            else if (state.device == null)
              FilledButton.icon(
                onPressed: state.busy ? null : controller.connect,
                icon: const Icon(Icons.bluetooth_searching),
                label: const Text('Найти DTU'),
              )
            else
              Wrap(
                spacing: 12,
                children: [
                  FilledButton.icon(
                    onPressed: state.busy || session.busy
                        ? null
                        : session.refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Считать отчёт'),
                  ),
                  TextButton(
                    onPressed: state.busy || session.busy
                        ? null
                        : session.disconnect,
                    child: const Text('Отключиться'),
                  ),
                ],
              ),
            const SizedBox(height: 16),
            if (session.connected)
              Card(
                child: SwitchListTile(
                  secondary: const Icon(Icons.sensors),
                  title: const Text('Монитор датчиков'),
                  subtitle: const Text(
                    'Стендовый режим DTU. Включай с отключённым мотором.',
                  ),
                  value: session.monitoring,
                  onChanged: state.busy || session.busy
                      ? null
                      : (_) => session.toggleMonitor(),
                ),
              ),
            if (session.monitoring)
              DtuBoards(readings: session.sensors?.values),
            if (session.message case final message?)
              ListTile(title: Text(message)),
            if (report != null) ...[
              MetricCard(
                title: 'Входное напряжение',
                icon: Icons.bolt,
                readings: _metrics(report.voltage, [
                  'Текущее',
                  'Максимум',
                  'Минимум',
                ], 'В'),
              ),
              MetricCard(
                title: 'Температура MOSFET',
                icon: Icons.thermostat,
                readings: _metrics(report.temperature, [
                  'Текущая',
                  'Максимум',
                  'Минимум',
                ], '°C'),
              ),
              MetricCard(
                title: 'Ток мотора',
                icon: Icons.show_chart,
                readings: _metrics(report.current, [
                  'Пусковой',
                  'Semi',
                  'Auto',
                ], 'А'),
              ),
              MetricCard(
                title: 'Оценочная мощность на входе',
                icon: Icons.electric_meter_outlined,
                readings: _metrics(DiagnosticsSession._power(report), [
                  'Пусковая',
                  'Semi',
                  'Auto',
                ], 'Вт'),
              ),
              const ListTile(
                subtitle: Text(
                  'Расчёт U × I по данным отчёта. Напряжение и ток могли быть измерены в разное время.',
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Map<String, String> _metrics(
    List<double?> values,
    List<String> labels,
    String unit,
  ) => {
    for (var i = 0; i < labels.length; i++)
      labels[i]: values[i] == null
          ? '—'
          : '${values[i]!.toStringAsFixed(1)} $unit',
  };
}
