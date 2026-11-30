import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_fluency_lab/practice_keypad.dart';

void main() {
  testWidgets('Digit keys accept taps near the edge of their hit area', (
    tester,
  ) async {
    final entered = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 280,
              child: PracticeKeypad(
                input: '',
                locked: false,
                onKey: entered.add,
              ),
            ),
          ),
        ),
      ),
    );
    final key = find.ancestor(
      of: find.text('5'),
      matching: find.byType(TextButton),
    );
    final bounds = tester.getRect(key);
    expect(bounds.width, greaterThanOrEqualTo(60));
    expect(bounds.height, greaterThanOrEqualTo(60));
    await tester.tapAt(bounds.topLeft + const Offset(4, 4));
    expect(entered, ['5']);
  });
}
