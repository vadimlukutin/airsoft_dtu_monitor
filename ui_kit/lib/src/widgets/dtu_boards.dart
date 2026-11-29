import 'package:flutter/material.dart';

class DtuBoards extends StatelessWidget {
  const DtuBoards({super.key, required this.readings});
  final Map<String, bool>? readings;

  static const inactiveColor = Color(0xff64726d);
  static const gearColor = Color(0xffff7577);

  static const _optical = [
    ('Auto', Color(0xff58aaff)),
    ('Semi', Color(0xff55dda4)),
    ('Gear Sensor', gearColor),
    ('Trigger 4', Color(0xffffbe6a)),
    ('Trigger 3', Color(0xffffce6a)),
    ('Trigger 2', Color(0xffffdd7a)),
    ('Trigger 1', Color(0xffffe88e)),
    ('Trigger 0', Color(0xffffefae)),
  ];

  static const _extended = [
    ('Порт 1', Color(0xffbf97ff)),
    ('Порт 2', Color(0xffbf97ff)),
    ('Порт 3', Color(0xffbf97ff)),
    ('Порт 4', Color(0xffbf97ff)),
    ('Порт 5', Color(0xff82d9ff)),
    ('Порт 6', Color(0xff82d9ff)),
    ('Порт 7', Color(0xff82d9ff)),
    ('Магазин', Color(0xfff991c7)),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Входы DTU', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              readings == null
                  ? 'Ожидание данных датчиков'
                  : 'Цветной — активен, серый — неактивен',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final boardWidth = constraints.maxWidth >= 300
                    ? (constraints.maxWidth - 10) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: boardWidth,
                      child: _Board(
                        title: 'Оптика',
                        signals: _optical,
                        readings: readings,
                      ),
                    ),
                    SizedBox(
                      width: boardWidth,
                      child: _Board(
                        title: 'Расширение',
                        signals: _extended,
                        readings: readings,
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Text(
              'Расположение входов условное',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _Board extends StatelessWidget {
  const _Board({
    required this.title,
    required this.signals,
    required this.readings,
  });
  final String title;
  final List<(String, Color)> signals;
  final Map<String, bool>? readings;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xff153830),
        border: Border.all(color: const Color(0xff437b6a)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: CustomPaint(
        painter: const _BoardTraces(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Color(0xffd0efe1),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              for (final (label, color) in signals)
                _Signal(label: label, color: color, active: readings?[label]),
            ],
          ),
        ),
      ),
    );
  }
}

class _Signal extends StatelessWidget {
  const _Signal({
    required this.label,
    required this.color,
    required this.active,
  });
  final String label;
  final Color color;
  final bool? active;

  @override
  Widget build(BuildContext context) {
    final isActive = active == true;
    final status = active == null
        ? 'нет данных'
        : isActive
        ? 'активен'
        : 'неактивен';
    return Semantics(
      label: '$label, $status',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Container(
              key: ValueKey('dtu-signal-$label'),
              width: 13,
              height: 13,
              decoration: BoxDecoration(
                color: isActive ? color : DtuBoards.inactiveColor,
                borderRadius: BorderRadius.circular(3),
                boxShadow: isActive
                    ? [
                        BoxShadow(
                          color: color.withValues(alpha: .5),
                          blurRadius: 8,
                        ),
                      ]
                    : null,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  color: isActive ? color : const Color(0xffd0ddd8),
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BoardTraces extends CustomPainter {
  const _BoardTraces();

  @override
  void paint(Canvas canvas, Size size) {
    final trace = Paint()
      ..color = const Color(0xff35725f)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (final x in [8.0, size.width - 8]) {
      canvas.drawCircle(Offset(x, 9), 2.5, trace);
      canvas.drawCircle(Offset(x, size.height - 9), 2.5, trace);
      canvas.drawLine(Offset(x, 19), Offset(x, size.height - 19), trace);
    }
    for (var index = 0; index < 8; index++) {
      final y = 50.0 + index * 20;
      if (y < size.height - 12) {
        canvas.drawLine(Offset(8, y), Offset(15, y), trace);
        canvas.drawLine(
          Offset(size.width - 13, y),
          Offset(size.width - 8, y),
          trace,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BoardTraces oldDelegate) => false;
}
