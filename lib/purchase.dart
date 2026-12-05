import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum PurchaseResult { approved, canceled, pending, failed, unconfirmed }

enum RestoreResult { found, none, canceled, failed }

class AccessStatus {
  const AccessStatus({
    this.full = false,
    this.pending = false,
    this.unconfirmed = false,
  });
  final bool full, pending, unconfirmed;
}

class PreviewStore {
  PreviewStore(this.preferences);
  final SharedPreferencesAsync preferences;
  static const key = 'debug_purchase_preview';
  static const _storeKit = MethodChannel('com.mathfluencylab/storekit');
  static const _appleStatusKey = 'apple_purchase_waiting_status';
  bool get live => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get available => kDebugMode && !live;
  ValueChanged<AccessStatus>? _listener;
  AccessStatus _apple = const AccessStatus();
  final appleChanges = ValueNotifier<int>(0);

  void watch(ValueChanged<AccessStatus> listener) {
    _listener = listener;
    if (live) {
      _storeKit.setMethodCallHandler((call) async {
        if (call.method == 'entitlementChanged') {
          await _applyApple(call.arguments as String);
        }
      });
    }
  }

  void dispose() {
    _listener = null;
    if (live) _storeKit.setMethodCallHandler(null);
  }

  Future<void> _applyApple(String value, {bool reconciled = false}) async {
    _apple = switch (value) {
      'full' => const AccessStatus(full: true),
      'free' when reconciled => const AccessStatus(),
      'free' => AccessStatus(
        pending: _apple.pending,
        unconfirmed: _apple.unconfirmed,
      ),
      'pending' => AccessStatus(full: _apple.full, pending: true),
      'unconfirmed' => AccessStatus(full: _apple.full, unconfirmed: true),
      _ => _apple,
    };
    _listener?.call(_apple);
    if (_listener != null) appleChanges.value++;
    // Full access is always derived from a verified StoreKit entitlement.
    try {
      if (_apple.pending || _apple.unconfirmed) {
        await preferences.setString(
          _appleStatusKey,
          _apple.pending ? 'pending' : 'unconfirmed',
        );
      } else {
        await preferences.remove(_appleStatusKey);
      }
    } catch (_) {
      // Failure to save the waiting message cannot invalidate a purchase.
    }
  }

  Future<String?> price() => _storeKit.invokeMethod<String>('price');

  Future<String> performApple(String method) async {
    final value = await _storeKit.invokeMethod<String>(method) ?? 'unconfirmed';
    if (value != 'canceled') {
      await _applyApple(value, reconciled: method == 'restore');
    }
    return value;
  }

  Future<AccessStatus> read() async {
    if (live) {
      try {
        final waiting = await preferences.getString(_appleStatusKey);
        if (!_apple.full) {
          _apple = AccessStatus(
            pending: waiting == 'pending',
            unconfirmed: waiting == 'unconfirmed',
          );
        }
      } catch (_) {}
      try {
        final value = await _storeKit.invokeMethod<String>('access');
        if (value != null) await _applyApple(value);
      } on PlatformException {
        // Keep starter practice available when the store is unavailable.
      } on MissingPluginException {
        // The iOS channel may not be available in a test harness.
      }
      return _apple;
    }
    if (!available) return const AccessStatus();
    final raw = await preferences.getString(key);
    final data =
        raw == null
            ? <String, dynamic>{}
            : jsonDecode(raw) as Map<String, dynamic>;
    return AccessStatus(
      full: data['full'] == true,
      pending: data['pending'] == true,
      unconfirmed: data['unconfirmed'] == true,
    );
  }

  Future<AccessStatus> write(AccessStatus status) async {
    if (!available) return const AccessStatus();
    await preferences.setString(
      key,
      jsonEncode({
        'full': status.full,
        'pending': status.pending,
        'unconfirmed': status.unconfirmed,
      }),
    );
    return status;
  }
}

class PurchasePanel extends StatefulWidget {
  const PurchasePanel({
    super.key,
    required this.store,
    required this.status,
    required this.onStatus,
    required this.onDone,
    required this.onPrivacy,
    required this.onTerms,
  });
  final PreviewStore store;
  final AccessStatus Function() status;
  final ValueChanged<AccessStatus> onStatus;
  final VoidCallback onDone, onPrivacy, onTerms;

  @override
  State<PurchasePanel> createState() => _PurchasePanelState();
}

class _PurchasePanelState extends State<PurchasePanel> {
  bool busy = false;
  bool loadingPrice = false;
  String? price;
  String? message;

  @override
  void initState() {
    super.initState();
    widget.store.appleChanges.addListener(refresh);
    if (widget.store.live && !widget.status().full) loadPrice();
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.store.appleChanges.removeListener(refresh);
    super.dispose();
  }

  Future<void> loadPrice() async {
    setState(() => loadingPrice = true);
    try {
      final result = await widget.store.price();
      if (mounted) setState(() => price = result);
    } catch (_) {
      if (mounted) setState(() => price = null);
    } finally {
      if (mounted) setState(() => loadingPrice = false);
    }
  }

  Future<void> appleAction(String method) async {
    if (busy) return;
    final wasFull = widget.status().full;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final outcome = await widget.store.performApple(method);
      if (!mounted) return;
      setState(
        () =>
            message = switch (outcome) {
              'full' when method == 'restore' =>
                wasFull
                    ? 'Your purchase is already active.'
                    : 'Purchase restored.',
              'free' when method == 'restore' =>
                'No purchase found. Check that you’re using the Apple Account used to buy full access.',
              _ => null,
            },
      );
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              message =
                  method == 'restore'
                      ? 'Couldn’t check your purchase. Try again.'
                      : 'The purchase couldn’t be completed. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<T?> choose<T>(String title, Map<T, String> options) => showDialog<T>(
    context: context,
    builder:
        (context) => SimpleDialog(
          title: Text(title),
          children: [
            for (final entry in options.entries)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, entry.key),
                child: Text(entry.value),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Back'),
            ),
          ],
        ),
  );

  Future<void> persist(AccessStatus status, String? feedback) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      widget.onStatus(await widget.store.write(status));
      if (mounted) setState(() => message = feedback);
    } catch (_) {
      if (mounted) {
        setState(() => message = 'Couldn’t update access. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> buy() async {
    if (widget.store.live) return appleAction('buy');
    final result = await choose('Simulate purchase', {
      PurchaseResult.approved: 'Approve purchase',
      PurchaseResult.canceled: 'Cancel purchase',
      PurchaseResult.pending: 'Keep purchase pending',
      PurchaseResult.failed: 'Fail purchase',
      PurchaseResult.unconfirmed: 'Leave purchase unconfirmed',
    });
    if (!mounted || result == null) return;
    switch (result) {
      case PurchaseResult.approved:
        await persist(const AccessStatus(full: true), null);
      case PurchaseResult.pending:
        await persist(const AccessStatus(pending: true), null);
      case PurchaseResult.unconfirmed:
        await persist(const AccessStatus(unconfirmed: true), null);
      case PurchaseResult.failed:
        setState(
          () => message = 'The purchase couldn’t be completed. Try again.',
        );
      case PurchaseResult.canceled:
        setState(() => message = null);
    }
  }

  Future<void> restore() async {
    if (widget.store.live) return appleAction('restore');
    final result = await choose('Simulate restore', {
      RestoreResult.found: 'Find existing purchase',
      RestoreResult.none: 'No purchase found',
      RestoreResult.canceled: 'Cancel authentication',
      RestoreResult.failed: 'Fail restore check',
    });
    if (!mounted || result == null) return;
    switch (result) {
      case RestoreResult.found:
        if (widget.status().full) {
          setState(() => message = 'Your purchase is already active.');
        } else {
          await persist(const AccessStatus(full: true), 'Purchase restored.');
        }
      case RestoreResult.none:
        setState(
          () =>
              message =
                  'No purchase found. Check that you’re using the Apple Account used to buy full access.',
        );
      case RestoreResult.failed:
        setState(() => message = 'Couldn’t check your purchase. Try again.');
      case RestoreResult.canceled:
        setState(() => message = null);
    }
  }

  Future<void> resolvePending() async {
    final approved = await choose('Simulate pending update', {
      true: 'Approve pending purchase',
      false: 'Decline pending purchase',
    });
    if (!mounted || approved == null) return;
    await persist(
      AccessStatus(full: approved),
      approved ? null : 'The pending purchase was declined.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.store.available) ...[
          const Text('Purchase preview · no charge'),
          const SizedBox(height: 16),
        ],
        if (status.full) ...[
          Text(
            'Full access is ready.',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const Text(
            'All learners on this device can choose specific tables, practice addition and subtraction up to 100, and practice for 10 minutes.',
          ),
        ] else ...[
          Text('Full access', style: Theme.of(context).textTheme.headlineSmall),
          const Text(
            'Choose specific multiplication and division tables, practice addition and subtraction up to 100, and use 10-minute sessions for every learner on this device.',
          ),
          const SizedBox(height: 24),
          if (widget.store.available || widget.store.live) ...[
            if (widget.store.available || price != null) ...[
              Text(
                widget.store.available ? r'$9.99' : price!,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Text('One-time purchase'),
              const SizedBox(height: 12),
            ],
            if (status.pending)
              const Text(
                'Purchase pending. You can keep using starter practice while you wait.',
              )
            else if (status.unconfirmed)
              const Text(
                'We couldn’t confirm full access yet. Try Restore Purchase.',
              )
            else if (widget.store.available || price != null)
              FilledButton(
                onPressed: busy ? null : buy,
                child: const Text('Buy Full Access'),
              )
            else if (loadingPrice)
              const Text('Checking App Store price…')
            else ...[
              const Text('Full access is temporarily unavailable.'),
              TextButton(onPressed: loadPrice, child: const Text('Try Again')),
            ],
            if (status.pending && widget.store.available)
              TextButton(
                onPressed: busy ? null : resolvePending,
                child: const Text('Simulate pending update'),
              ),
          ] else
            const Text('Full access is temporarily unavailable.'),
        ],
        if (busy) const Text('Checking purchase…'),
        if (message != null) Semantics(liveRegion: true, child: Text(message!)),
        const SizedBox(height: 12),
        if (status.full)
          FilledButton(
            onPressed: busy ? null : widget.onDone,
            child: const Text('Done'),
          )
        else ...[
          OutlinedButton(
            onPressed: widget.onDone,
            child: const Text('Continue Free'),
          ),
          const Text('Keep using starter practice.'),
        ],
        const SizedBox(height: 24),
        if (widget.store.available || widget.store.live)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Restore Purchase'),
            subtitle: const Text('Already bought full access?'),
            onTap: busy ? null : restore,
          ),
        Wrap(
          children: [
            TextButton(onPressed: widget.onTerms, child: const Text('Terms')),
            TextButton(
              onPressed: widget.onPrivacy,
              child: const Text('Privacy'),
            ),
          ],
        ),
      ],
    );
  }
}
