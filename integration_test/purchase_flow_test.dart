import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:math_fluency_lab/main.dart';
import 'package:math_fluency_lab/parent_pin.dart';
import 'package:math_fluency_lab/purchase.dart';

import 'learner_defaults_test.dart' show IsolatedPreferences;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Parent purchase preview unlocks paid practice without changing a draft',
    (tester) async {
      final preferences = IsolatedPreferences();
      addTearDown(() async {
        for (final key in [
          'practice_record',
          ParentCredentials.key,
          PreviewStore.key,
        ]) {
          await preferences.delegate.remove(preferences.testKey(key));
        }
      });
      await preferences.delegate.remove(preferences.testKey(PreviewStore.key));
      await preferences.setString(
        'practice_record',
        jsonEncode({
          'learner': 'Ryder',
          'topic': 'multiplication',
          'selfPaced': false,
          'history': [],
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

      Future<void> tap(String label) async {
        await waitFor(label);
        final finder = find.text(label).last;
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> unlock() async {
        await waitFor('Enter Parent PIN');
        final field = find.byType(TextField);
        await tester.enterText(field, '741586');
        await tester.pumpAndSettle();
        tester.widget<TextField>(field).controller!.text = '741586';
        await tap('Continue');
      }

      await tester.pumpWidget(FluencyApp(preferences: preferences));
      await tap('Practice Settings');
      await tap('Practice options');
      expect(find.text('10 minutes · Timed'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Session length'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tap('5 minutes · Timed');
      await tap('10 questions · At your pace');
      expect(find.text(r'$9.99'), findsNothing);
      await tap('Parent options');
      await unlock();
      await tap('Choose Tables');
      await waitFor(r'$9.99');
      await tap('Buy Full Access');
      await tap('Cancel purchase');
      await tap('Buy Full Access');
      await tap('Fail purchase');
      await waitFor('The purchase couldn’t be completed. Try again.');
      await tap('Restore Purchase');
      await tap('Fail restore check');
      await waitFor('Couldn’t check your purchase. Try again.');
      await tap('Restore Purchase');
      await tap('No purchase found');
      await waitFor(
        'No purchase found. Check that you’re using the Apple Account used to buy full access.',
      );
      await tap('Buy Full Access');
      await tap('Keep purchase pending');
      await waitFor(
        'Purchase pending. You can keep using starter practice while you wait.',
      );
      expect(find.text('Buy Full Access'), findsNothing);
      await tap('Continue Free');
      await waitFor('At your pace');
      await tap('Choose Tables');
      await tap('Simulate pending update');
      await tap('Approve pending purchase');
      await waitFor('Full access is ready.');
      await tap('Restore Purchase');
      await tap('Find existing purchase');
      await waitFor('Your purchase is already active.');
      await tap('Done');
      await waitFor('2s through 5s');
      await waitFor('At your pace');
      await tap('Choose Tables');
      await tap('7');
      await tap('8');
      await tap('Use tables');
      await waitFor('Tables: 7, 8');
      await tap('Length');
      await tap('10 minutes');
      await tap('Start Practice');
      await tap('1');
      await tap('Check answer');
      final record =
          jsonDecode((await preferences.getString('practice_record'))!) as Map;
      expect(record['pending']['minutes'], 10);
      expect(record['pending']['tables'], unorderedEquals([7, 8]));
      final prompt = record['pending']['attempts'][0]['prompt'] as String;
      expect(prompt, matches(RegExp(r'^[78] × ')));
      expect(record['learners'][0]['tenMinutes'], isFalse);
      expect(record['learners'][0]['ranges'], isEmpty);
      expect(record['learners'][0]['tables'], isEmpty);
      expect((await PreviewStore(preferences).read()).full, isTrue);
      await tester.tap(find.byTooltip('Pause'));
      await tester.pumpAndSettle();
      await tap('End Session');
      await tap('End Session');
      await tap('Done');
      expect(find.text('Tables: 7, 8'), findsNothing);
      await tap('Parent Settings');
      await unlock();
      await tap('Practice Defaults');
      await tap('Choose Tables');
      await tap('7');
      await tap('8');
      await tap('Use tables');
      await waitFor('Tables: 7, 8');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await waitFor('Tables: 7, 8');
      expect(
        tester.getTopLeft(find.text('Tables: 7, 8')).dy,
        lessThan(tester.getTopLeft(find.text('Start Practice')).dy),
      );
    },
  );
}
