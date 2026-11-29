import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_fluency_lab/parent_pin.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemoryPreferences implements SharedPreferencesAsync {
  final _records = <String, String>{};
  String? get record => _records[ParentCredentials.key];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<String?> getString(String key) async => record;

  @override
  Future<void> setString(String key, String value) async {
    _records[key] = value;
  }
}

void main() {
  testWidgets('Gate routes a recovery to PIN confirmation', (tester) async {
    await tester.runAsync(() async {
      final preferences = MemoryPreferences();
      final credentials = ParentCredentials(preferences);
      final code = credentials.recoveryCode();
      await credentials.replace('741586', code);
      await tester.pumpWidget(
        MaterialApp(home: ParentPinScreen(credentials: credentials)),
      );
      await tester.tap(find.text('Forgot PIN?'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), code);
      await tester.tap(find.text('Continue'));
      for (
        var i = 0;
        i < 100 && find.text('Create New PIN').evaluate().isEmpty;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
      expect(find.text('Create New PIN'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '864137');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm Parent PIN'), findsOneWidget);
    });
  });

  test(
    'Recovery accepts formatted codes and rotates both credentials',
    () async {
      final prefs = MemoryPreferences();
      final credentials = ParentCredentials(prefs);
      final original = credentials.recoveryCode();
      await credentials.replace('741586', original);
      expect(prefs.record, isNot(contains('741586')));
      expect(prefs.record, isNot(contains(original)));
      expect(
        await credentials.verify(
          original.toLowerCase().replaceAll('-', ' '),
          recovery: true,
        ),
        isNull,
      );
      final replacement = credentials.recoveryCode();
      await credentials.replace('864137', replacement);
      expect(await credentials.verify('741586'), isNotNull);
      expect(await credentials.verify(original, recovery: true), isNotNull);
      expect(await credentials.verify('864137'), isNull);
      expect(await credentials.verify(replacement, recovery: true), isNull);
    },
  );

  test('PIN lockout persists and does not lock the recovery code', () async {
    final prefs = MemoryPreferences();
    final credentials = ParentCredentials(prefs);
    final code = credentials.recoveryCode();
    await credentials.replace('741586', code);
    for (var i = 0; i < 5; i++) {
      expect(await credentials.verify('000000'), isNotNull);
    }
    final reopened = ParentCredentials(prefs);
    expect(await reopened.verify('741586'), startsWith('Try again in'));
    expect(await reopened.verify(code, recovery: true), isNull);
  });
}
