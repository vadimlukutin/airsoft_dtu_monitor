import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:airsoft_dtu_monitor_ui_kit/airsoft_dtu_monitor_ui_kit.dart';

void main() {
  testWidgets('shows incoming sensor states on both boards', (tester) async {
    Future<void> show(Map<String, bool>? readings) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DtuBoards(readings: readings)),
      ),
    );

    Color? indicator(String name) {
      final widget = tester.widget<Container>(
        find.byKey(ValueKey('dtu-signal-$name')),
      );
      return (widget.decoration as BoxDecoration).color;
    }

    await show(null);
    expect(find.text('Ожидание данных датчиков'), findsOneWidget);
    expect(indicator('Gear Sensor'), DtuBoards.inactiveColor);

    await show({'Gear Sensor': true, 'Порт 2': true, 'Auto': false});
    expect(indicator('Gear Sensor'), DtuBoards.gearColor);
    expect(indicator('Порт 2'), isNot(DtuBoards.inactiveColor));
    expect(indicator('Auto'), DtuBoards.inactiveColor);

    await show({'Gear Sensor': false, 'Порт 2': false});
    expect(indicator('Gear Sensor'), DtuBoards.inactiveColor);
    expect(indicator('Порт 2'), DtuBoards.inactiveColor);
  });
}
