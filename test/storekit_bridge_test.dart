import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_fluency_lab/purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StorePreferences implements SharedPreferencesAsync {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.mathfluencylab/storekit');

  test(
    'Apple access uses StoreKit and recovers from pending by restore',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final messenger = binding.defaultBinaryMessenger;
      final preferences = StorePreferences();
      // An Android preview unlock must never grant iOS access.
      await preferences.setString(PreviewStore.key, '{"full":true}');
      var replies = {
        'access': 'free',
        'price': '9,99 €',
        'buy': 'pending',
        'restore': 'canceled',
      };
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => replies[call.method],
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = PreviewStore(preferences);
      addTearDown(store.dispose);
      AccessStatus? status;
      store.watch((value) => status = value);

      expect(store.available, isFalse);
      expect((await store.read()).full, isFalse);
      expect(await store.price(), '9,99 €');
      expect(await store.performApple('buy'), 'pending');
      expect(status!.pending, isTrue);
      expect(await store.performApple('restore'), 'canceled');
      expect(status!.pending, isTrue);

      replies = {...replies, 'restore': 'full', 'access': 'full'};
      await store.performApple('restore');
      expect(status!.full, isTrue);
      expect(status!.pending, isFalse);
      expect((await store.read()).full, isTrue);
      replies = {...replies, 'access': 'free'};
      expect((await store.read()).full, isFalse);
    },
  );
}
