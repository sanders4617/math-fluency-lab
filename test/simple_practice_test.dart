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
        final questions = [
          ...practiceQuestions(topic, 2, {}, QuestionStyle.missing),
          ...practiceQuestions(
            topic,
            2,
            {},
            QuestionStyle.missing,
            numbers: {0, 1, 7},
          ),
        ];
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
            final result =
                question.missing == EquationPosition.result
                    ? value
                    : question.result;
            return switch (topic) {
              Topic.addition => a + b == result,
              Topic.subtraction => a - b == result,
              Topic.multiplication => a * b == result,
              Topic.division => b != 0 && a == b * result,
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
    'Missing numbers start with a box and introduce x on question four',
    (tester) async {
      final prefs = MemoryPreferences();
      await tester.pumpWidget(FluencyApp(preferences: prefs));
      await tester.pumpAndSettle();
      await tap(tester, 'Practice Settings');
      await tap(tester, 'Division');
      expect(find.text('Find x'), findsNothing);
      await tap(tester, 'Find the Missing Number');
      await tap(tester, 'Start Practice');
      expect(find.text('Question 1 of 10'), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'^(□|\d+) ÷ (□|\d+) = \d+$')),
        findsOneWidget,
      );
      for (var i = 0; i < 3; i++) {
        await tap(tester, '2');
        await tap(tester, 'Check answer');
        await tap(tester, 'Next question');
      }
      expect(find.text('Question 4 of 10'), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'^(x|\d+) ÷ (x|\d+) = \d+$')),
        findsOneWidget,
      );
      expect(
        find.textContaining('x is another way to show the missing number'),
        findsOneWidget,
      );
      await tap(tester, '2');
      await tap(tester, 'Check answer');
      final record = jsonDecode(prefs.values['practice_record']!) as Map;
      final pending = record['pending'] as Map;
      expect(pending['style'], 'missing');
      expect(pending['topic'], 'division');
      expect(pending['attempts'].last['prompt'], contains('□'));
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('Specific numbers restrict the fact inputs for all four operations', () {
    const selected = {3, 7};
    for (final topic in Topic.values) {
      for (final style in QuestionStyle.values) {
        final questions = practiceQuestions(
          topic,
          0,
          {},
          style,
          numbers: selected,
        );
        expect(questions, isNotEmpty);
        for (final question in questions) {
          expect(
            selected,
            contains(topic == Topic.division ? question.result : question.left),
          );
          expect(selected, contains(question.right));
        }
        expect(
          questions.map((item) => item.keyFor(style)).toSet(),
          hasLength(questions.length),
        );
      }
    }
    expect(QuestionStyle.read('algebra'), QuestionStyle.missing);
  });

  testWidgets('A single selected number can be used for an entire session', (
    tester,
  ) async {
    final prefs = MemoryPreferences();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(FluencyApp(preferences: prefs));
    await tester.pumpAndSettle();
    await tap(tester, 'Practice Settings');
    await tap(tester, 'Practice options');
    await tap(tester, 'Choose Specific Numbers');
    await tap(tester, '7');
    await tap(tester, 'Use numbers');
    expect(find.text('Numbers: 7 · 10 questions'), findsOneWidget);
    await tap(tester, 'Start Practice');
    for (var i = 0; i < 10; i++) {
      expect(find.text('7 + 7 = □'), findsOneWidget);
      await tap(tester, '1');
      await tap(tester, '4');
      await tap(tester, 'Check answer');
      await tap(tester, 'Next question');
    }
    expect(find.text('10 of 10 correct'), findsOneWidget);
    await tap(tester, 'Done');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(FluencyApp(preferences: prefs));
    await tester.pumpAndSettle();
    expect(find.text('Numbers: 7'), findsOneWidget);
  });

  testWidgets('Auto-advance is optional, saved, and works after feedback', (
    tester,
  ) async {
    final prefs = MemoryPreferences();
    prefs.values['practice_device_settings'] = jsonEncode({
      'sound': false,
      'reduceMotion': true,
    });
    await tester.pumpWidget(FluencyApp(preferences: prefs));
    await tester.pumpAndSettle();
    await tap(tester, 'Practice Settings');
    expect(find.text('Tap Next question after feedback.'), findsOneWidget);
    await tap(tester, 'Automatically show next question');
    expect(
      find.text('The next question appears after feedback.'),
      findsOneWidget,
    );
    expect(jsonDecode(prefs.values['practice_device_settings']!), {
      'sound': false,
      'reduceMotion': true,
      'autoAdvance': true,
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(FluencyApp(preferences: prefs));
    await tester.pumpAndSettle();
    await tap(tester, 'Start Practice');
    final pattern = RegExp(r'^(\d+) \+ (\d+) = □$');
    final equation = tester.widget<Text>(find.textContaining(pattern)).data!;
    final terms = pattern.firstMatch(equation)!;
    final answer = int.parse(terms[1]!) + int.parse(terms[2]!);
    for (final digit in '$answer'.split('')) {
      await tap(tester, digit);
    }
    await tap(tester, 'Check answer');
    expect(find.text('Correct!'), findsOneWidget);
    expect(find.text('Next question'), findsNothing);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 750)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Question 2 of 10'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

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
    await tap(tester, 'Practice Settings');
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
