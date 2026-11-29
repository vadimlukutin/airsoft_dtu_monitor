import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:airsoft_dtu_monitor_ui_kit/airsoft_dtu_monitor_ui_kit.dart';

void main() {
  testWidgets('metric card displays its reading', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MetricCard(
            title: 'Входное напряжение',
            icon: Icons.bolt,
            readings: {'Текущее': '11.1 В'},
          ),
        ),
      ),
    );
    expect(find.text('11.1 В'), findsOneWidget);
  });
}
