import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_fluency_lab/main.dart';
import 'package:math_fluency_lab/parent_pin.dart';
import 'package:math_fluency_lab/purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemoryPreferences implements SharedPreferencesAsync {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async => values[key] = value;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'All missing-number equations have one nonnegative integer solution',
    () {
      for (final topic in Topic.values) {
        final questions = practiceQuestions(
          topic,
          2,
          {},
          QuestionStyle.missing,
        );
        final algebra = practiceQuestions(topic, 2, {}, QuestionStyle.algebra);
        expect(
          questions.map((item) => item.key),
          algebra.map((item) => item.key),
        );
        expect(
          questions.map((item) => item.key).toSet(),
          hasLength(questions.length),
        );
        for (final question in questions) {
          bool solves(int value) {
            final a =
                question.missing == EquationPosition.left
                    ? value
                    : question.left;
            final b =
                question.missing == EquationPosition.right
                    ? value
                    : question.right;
            return switch (topic) {
              Topic.addition => a + b == question.result,
              Topic.subtraction => a - b == question.result,
              Topic.multiplication => a * b == question.result,
              Topic.division => b != 0 && a == b * question.result,
            };
          }

          expect(
            [
              for (var value = 0; value <= 150; value++)
                if (solves(value)) value,
            ],
            [question.answer],
            reason: question.key,
          );
        }
      }
    },
  );

  Future<void> tap(WidgetTester tester, String label) async {
    final finder = find.text(label);
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('A fresh launch starts practice in one tap without a PIN', (
    tester,
  ) async {
    final prefs = MemoryPreferences();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 667);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(FluencyApp(preferences: prefs));
    await tester.pumpAndSettle();
    await tap(tester, 'Start Practice');
    expect(find.text('Question 1 of 10'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d+ \+ \d+ = □$')), findsOneWidget);
    expect(find.text('Check answer').hitTestable(), findsOneWidget);
    await tap(tester, '9');
    await tap(tester, 'Check answer');
    await tap(tester, 'Next question');
    expect(find.text('Question 2 of 10'), findsOneWidget);
    expect(prefs.values[ParentCredentials.key], isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Find x records its own practice and keeps the selected operation',
    (tester) async {
      final prefs = MemoryPreferences();
      await tester.pumpWidget(FluencyApp(preferences: prefs));
      await tester.pumpAndSettle();
      await tap(tester, 'Choose Math');
      await tap(tester, 'Division');
      await tap(tester, 'Find x');
      await tap(tester, 'Start Practice');
      expect(find.text('Question 1 of 10'), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'^(x|\d+) ÷ (x|\d+) = \d+$')),
        findsOneWidget,
      );
      await tap(tester, '2');
      await tap(tester, 'Check answer');
      final record = jsonDecode(prefs.values['practice_record']!) as Map;
      final pending = record['pending'] as Map;
      expect(pending['style'], 'algebra');
      expect(pending['topic'], 'division');
      expect(pending['attempts'].single['prompt'], contains('□'));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Custom tables survive changing only the session length', (
    tester,
  ) async {
    final prefs = MemoryPreferences();
    prefs.values[PreviewStore.key] = jsonEncode({'full': true});
    prefs.values['practice_record'] = jsonEncode({
      'learner': 'Sam',
      'topic': 'multiplication',
      'selfPaced': true,
      'tables': {
        'multiplication': [7, 8],
      },
      'history': [],
    });
    await tester.pumpWidget(FluencyApp(preferences: prefs));
    await tester.pumpAndSettle();
    expect(find.text('Tables: 7, 8'), findsOneWidget);
    await tap(tester, 'Choose Math');
    await tap(tester, 'Practice options');
    await tester.scrollUntilVisible(
      find.text('Session length'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(tester, '10 questions · At your pace');
    await tester.tap(find.text('5 minutes · Timed').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Start Practice'),
      -240,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(tester, 'Start Practice');
    expect(find.textContaining(RegExp(r'^[78] × \d+ = □$')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('A child can start a focused review directly from results', (
    tester,
  ) async {
    final prefs = MemoryPreferences();
    await tester.pumpWidget(FluencyApp(preferences: prefs));
    await tester.pumpAndSettle();
    await tap(tester, 'Start Practice');
    for (var i = 0; i < 10; i++) {
      await tap(tester, '9');
      await tap(tester, '9');
      await tap(tester, 'Check answer');
      await tap(tester, 'Next question');
    }
    expect(find.text('0 of 10 correct'), findsOneWidget);
    await tap(tester, 'Review 2 facts');
    expect(find.text('Question 1 of 6'), findsOneWidget);
    expect(prefs.values[ParentCredentials.key], isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
