import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:math_fluency_lab/main.dart';
import 'package:math_fluency_lab/parent_pin.dart';
import 'package:shared_preferences/shared_preferences.dart';

class IsolatedPreferences implements SharedPreferencesAsync {
  final delegate = SharedPreferencesAsync();
  String testKey(String key) => 'learners_qa_$key';

  @override
  Future<String?> getString(String key) => delegate.getString(testKey(key));

  @override
  Future<void> setString(String key, String value) =>
      delegate.setString(testKey(key), value);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Manages learners, defaults, device settings and local history', (
    tester,
  ) async {
    final preferences = IsolatedPreferences();
    addTearDown(() async {
      for (final key in [
        'practice_record',
        'practice_device_settings',
        ParentCredentials.key,
      ]) {
        await preferences.delegate.remove(preferences.testKey(key));
      }
    });
    await preferences.setString(
      'practice_record',
      jsonEncode({
        'learner': 'Ryder',
        'topic': 'multiplication',
        'selfPaced': false,
        'history': [
          {
            'topic': 'multiplication',
            'date': '2026-11-29',
            'partial': false,
            'attempts': [
              {'prompt': '2 × 2', 'correct': false},
            ],
          },
        ],
      }),
    );
    final credentials = ParentCredentials(preferences);
    await credentials.replace('741586', credentials.recoveryCode());

    Future<void> waitFor(String label) async {
      for (var i = 0; i < 160; i++) {
        if (find.text(label).evaluate().isNotEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
      expect(find.text(label), findsOneWidget);
    }

    Future<void> press(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> tap(String label) => press(find.text(label).last);
    Future<void> back() => press(find.byType(BackButton));
    Future<void> unlock() async {
      await tap('Parent Settings');
      await tester.enterText(find.byType(TextField), '741586');
      await tap('Continue');
      await waitFor('Practice Defaults');
    }

    await tester.pumpWidget(FluencyApp(preferences: preferences));
    await waitFor('Last session: 0 of 1 correct');
    await unlock();
    await tap('Learners');
    await tap('Add Learner');
    await tester.enterText(find.byType(TextField), 'Emma');
    await tap('Add Learner');
    await waitFor('Emma');
    expect(find.text('Active'), findsOneWidget);
    await press(find.byTooltip('More options for Emma'));
    await tap('Rename');
    await tester.enterText(find.byType(TextField), 'Em');
    await tap('Save');
    await waitFor('Em');
    await back();
    await tap('Practice Defaults');
    await tap('Focus');
    await tap('Division');
    await waitFor('Divide by 2–5');
    await tap('Length');
    await tap('At your pace');
    await waitFor('Reset to Recommended');
    await back();
    await tap('Learners');
    await tap('Ryder');
    await back();
    await tap('Practice Defaults');
    await waitFor('2s through 5s');
    expect(find.text('5 minutes'), findsOneWidget);
    await back();
    await tap('Progress');
    await waitFor('Recent practice');
    await waitFor('Practiced 1 of 20 facts in this range.');
    await tap('See All Sessions');
    await waitFor('All Sessions');
    await tap('Show Recent Practice');
    await tap('Review These Facts');
    for (var i = 0; i < 5; i++) {
      if (i == 0 || i == 4) await waitFor('2 × 2 = □');
      await tap('4');
      await tap('Check answer');
      await tap('Next question');
    }
    await waitFor('Practice complete');
    expect(find.textContaining('of 5 correct'), findsOneWidget);
    await tap('Done');
    await unlock();
    await tap('Progress');
    await tap('See All Sessions');
    expect(find.textContaining('Focused review'), findsOneWidget);
    await tap('Show Recent Practice');
    await press(find.byType(DropdownButtonFormField<String>));
    await tap('Division');
    await waitFor('No practice yet.');
    await waitFor('Divide by 2–5');
    await back();
    await tap('Settings');
    await waitFor('Practice sound');
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value,
      isFalse,
    );
    await tap('Practice sound');
    await tester.pumpAndSettle();
    await tap('Reduce motion');
    await tap('Automatically show next question');
    await back();
    await tap('Settings');
    await waitFor('Practice sound');
    expect(
      tester
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .map((item) => item.value),
      [true, true, true],
    );
    await back();
    await tap('Privacy & Data');
    await tap('Privacy Policy');
    await waitFor('Privacy Policy');
    await back();
    await tap('Delete Practice History');
    await tap('Cancel');
    expect(find.text('Delete Practice History'), findsOneWidget);
    await tap('Delete Practice History');
    await tap('Delete History');
    await waitFor('Ryder’s practice history was deleted.');
    await back();
    await tap('Progress');
    await waitFor('No practice yet.');
    await back();
    await tap('Practice Defaults');
    await waitFor('2s through 5s');
    await back();
    await tap('Learners');
    await tap('Em');
    await back();
    await tap('Practice Defaults');
    await waitFor('Divide by 2–5');
    expect(find.text('At your pace'), findsOneWidget);
    await tap('Reset to Recommended');
    await tap('Cancel');
    expect(find.text('At your pace'), findsOneWidget);
    await tap('Reset to Recommended');
    await tap('Reset Defaults');
    await waitFor('Recommended defaults restored.');
    expect(find.text('Answers up to 10'), findsOneWidget);
    await back();
    await tap('Learners');
    await press(find.byTooltip('More options for Em'));
    await tap('Delete');
    await tap('Delete Learner');
    await waitFor('Ryder');
    expect(find.text('Em'), findsNothing);
    await press(find.byTooltip('More options for Ryder'));
    await tap('Delete');
    await tap('Delete Learner');
    await waitFor('No learners yet.');
    await back();
    await back();
    await waitFor('Math Practice');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(FluencyApp(preferences: preferences));
    await waitFor('Math Practice');
    expect(find.text('Start Practice'), findsOneWidget);
    final settings = jsonDecode(
      (await preferences.getString('practice_device_settings'))!,
    );
    expect(settings, {
      'sound': true,
      'reduceMotion': true,
      'autoAdvance': true,
    });
  });
}
