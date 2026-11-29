import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:math_fluency_lab/parent_pin.dart';
import 'package:math_fluency_lab/parent_progress.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestPreferences implements SharedPreferencesAsync {
  final delegate = SharedPreferencesAsync();
  static const testKey = 'integration_test_parent_credentials';

  @override
  Future<String?> getString(String key) => delegate.getString(testKey);

  @override
  Future<void> setString(String key, String value) =>
      delegate.setString(testKey, value);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Recovery rotates credentials and backgrounding closes the gate', (
    tester,
  ) async {
    final preferences = TestPreferences();
    addTearDown(() => preferences.delegate.remove(TestPreferences.testKey));
    final credentials = ParentCredentials(preferences);
    final code = credentials.recoveryCode();
    await credentials.replace('741586', code);
    final report = ProgressReport([
      for (final time in [2000, 2000, 1000, 1000])
        {
          'date': '2026-11-29',
          'topic': 'addition',
          'partial': true,
          'attempts': [
            for (var i = 0; i < 2; i++)
              {'prompt': '1 + 1', 'correct': true, 'responseMs': time},
            {'prompt': '2 + 2', 'correct': false},
          ],
        },
    ], 'addition');
    var started = false;
    await tester.pumpWidget(
      MaterialApp(
        home: ParentPinScreen(
          credentials: credentials,
          learner: 'Ryder',
          progress: ParentProgress(
            learner: 'Ryder',
            topicLabel: 'Addition',
            topic: 'addition',
            length: '5 minutes',
            report: report,
            onStart: () => started = true,
          ),
        ),
      ),
    );

    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    Future<void> enter(String value, {String action = 'Continue'}) async {
      await tester.enterText(find.byType(TextField), value);
      await tester.pumpAndSettle();
      final controller =
          tester.widget<TextField>(find.byType(TextField)).controller!;
      if (controller.text != value && value.length == 6) {
        // Android's test IME can retain the previous PIN after a failed check.
        controller.text = value;
        await tester.pumpAndSettle();
      }
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text ==
            value,
        isTrue,
        reason: 'The credential field should receive the entire input.',
      );
      await tester.ensureVisible(find.text(action));
      await tap(action);
    }

    Future<void> waitFor(String label) async {
      for (var i = 0; i < 450; i++) {
        if (find.text(label).evaluate().isNotEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
      expect(
        find.text(label),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .where(
              (value) =>
                  value != null &&
                  !RegExp(r'^[A-Z2-9]{4}(?:-[A-Z2-9]{4}){2}$').hasMatch(value),
            )
            .join(' | '),
      );
    }

    await enter('111111');
    await waitFor('PIN didn’t match.');
    await tap('Forgot PIN?');
    await enter(ParentCredentials.normalize(code).toLowerCase());
    await waitFor('Create New PIN');
    await enter('864137');
    await enter('864137');
    await waitFor('Save Recovery Code');
    final replacement =
        tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(replacement == code, isFalse);
    await tap('I’ve Saved It');
    await tap('Save New PIN');
    await waitFor('Enter Parent PIN');

    await enter('741586');
    await waitFor('PIN didn’t match.');
    await enter('864137');
    await waitFor('Practice Defaults');
    await tap('Progress');
    await waitFor('Getting quicker');
    expect(find.text('Still practicing'), findsOneWidget);
    expect(find.text('Includes 2 + 2.'), findsOneWidget);
    await tester.ensureVisible(find.text('Start Recommended Practice'));
    await tap('Start Recommended Practice');
    expect(started, isTrue);
    debugPrint('PIN_QA_BACKGROUND_NOW');
    await waitFor('Enter Parent PIN');
    expect(find.text('Enter Parent PIN'), findsOneWidget);
    expect(find.text('Getting quicker'), findsNothing);
    await enter('864137');
    await waitFor('Getting quicker');
  });
}
