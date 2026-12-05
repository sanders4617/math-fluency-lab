import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ParentCredentials {
  ParentCredentials(this.preferences);
  final SharedPreferencesAsync preferences;
  static const key = 'parent_credentials';
  static const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final random = Random.secure();
  final algorithm = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 120000,
    bits: 256,
  );

  Future<bool> exists() async => await preferences.getString(key) != null;

  String recoveryCode() => List.generate(
    3,
    (_) =>
        List.generate(
          4,
          (_) => alphabet[random.nextInt(alphabet.length)],
        ).join(),
  ).join('-');

  static String normalize(String value) =>
      value.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();

  Future<List<int>> digest(String value, List<int> salt) async {
    final derived = await algorithm.deriveKey(
      secretKey: SecretKey(utf8.encode(value)),
      nonce: salt,
    );
    return derived.extractBytes();
  }

  Future<Map<String, Object>> verifier(String value) async {
    final salt = List.generate(16, (_) => random.nextInt(256));
    return {
      'salt': base64Encode(salt),
      'digest': base64Encode(await digest(value, salt)),
    };
  }

  Future<void> replace(String pin, String code) async {
    final record = {
      'pin': await verifier(pin),
      'recovery': await verifier(normalize(code)),
    };
    await preferences.setString(key, jsonEncode(record));
  }

  Future<String?> verify(String input, {bool recovery = false}) async {
    final kind = recovery ? 'recovery' : 'pin';
    final raw = await preferences.getString(key);
    if (raw == null) throw StateError('Parent credentials unavailable');
    final record = jsonDecode(raw) as Map<String, dynamic>;
    final entry = record[kind] as Map<String, dynamic>;
    final now = DateTime.now().millisecondsSinceEpoch;
    final until = entry['until'] as int? ?? 0;
    if (until > now) {
      return 'Try again in ${((until - now) / 1000).ceil()} seconds.';
    }
    final expected = base64Decode(entry['digest'] as String);
    final actual = await digest(
      recovery ? normalize(input) : input,
      base64Decode(entry['salt'] as String),
    );
    var difference = 0;
    for (var i = 0; i < expected.length; i++) {
      difference |= expected[i] ^ actual[i];
    }
    if (difference == 0) {
      if (entry.remove('failures') != null) {
        entry.remove('until');
        await preferences.setString(key, jsonEncode(record));
      }
      return null;
    }
    final failures = (entry['failures'] as int? ?? 0) + 1;
    entry['failures'] = failures;
    final seconds =
        failures == 5
            ? 60
            : failures % 5 == 0
            ? 300
            : 0;
    if (seconds != 0) {
      entry['until'] = DateTime.now().millisecondsSinceEpoch + seconds * 1000;
    }
    await preferences.setString(key, jsonEncode(record));
    if (seconds != 0) {
      return 'Too many attempts. Try again in $seconds seconds.';
    }
    return recovery ? 'Recovery code didn’t match.' : 'PIN didn’t match.';
  }
}

enum _Step {
  gate,
  recovery,
  current,
  create,
  confirm,
  save,
  parent,
  progress,
  settings,
  learners,
  defaults,
  privacy,
  policy,
  purchase,
  terms,
  change,
}

class ParentPinScreen extends StatefulWidget {
  const ParentPinScreen({
    super.key,
    required this.credentials,
    this.setup = false,
    this.learner,
    this.progress,
    this.learnerName,
    this.progressBuilder,
    this.learners,
    this.defaults,
    this.openLearners = false,
    this.settings,
    this.privacy,
    this.policy,
    this.purchase,
    this.change,
    this.openChange = false,
  });
  final ParentCredentials credentials;
  final bool setup;
  final String? learner;
  final Widget? progress;
  final String? Function()? learnerName;
  final Widget Function()? progressBuilder;
  final Widget Function(bool)? learners;
  final Widget Function(VoidCallback, VoidCallback)? defaults;
  final bool openLearners;
  final Widget Function(VoidCallback)? settings;
  final Widget Function(VoidCallback)? privacy;
  final Widget? policy;
  final Widget Function(VoidCallback, VoidCallback, VoidCallback)? purchase;
  final Widget Function(VoidCallback)? change;
  final bool openChange;

  @override
  State<ParentPinScreen> createState() => _ParentPinScreenState();
}

class _ParentPinScreenState extends State<ParentPinScreen>
    with WidgetsBindingObserver {
  final field = TextEditingController();
  late _Step step = widget.setup ? _Step.create : _Step.gate;
  String? pin, code, error;
  bool busy = false, saved = false, relock = false;
  late bool creatingFirstPin = widget.setup;
  late _Step adultDestination =
      widget.openChange
          ? _Step.change
          : widget.openLearners
          ? _Step.learners
          : _Step.parent;
  late bool addOnOpen = widget.openLearners;
  _Step learnersBack = _Step.parent;
  _Step purchaseBack = _Step.parent;
  _Step policyBack = _Step.privacy;
  ModalRoute<dynamic>? gateRoute;
  NavigatorState? gateNavigator;

  bool get detail => const {
    _Step.progress,
    _Step.settings,
    _Step.learners,
    _Step.defaults,
    _Step.privacy,
    _Step.policy,
    _Step.purchase,
    _Step.terms,
    _Step.change,
  }.contains(step);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    gateRoute = ModalRoute.of(context);
    gateNavigator = Navigator.of(context);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    field.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.hidden &&
        state != AppLifecycleState.paused) {
      return;
    }
    if (!creatingFirstPin &&
        (step == _Step.parent ||
            detail ||
            step == _Step.current ||
            (step == _Step.gate && busy))) {
      if (busy) {
        relock = true;
      } else {
        if (detail) {
          adultDestination = step;
        }
        addOnOpen = false;
        if (gateRoute != null) {
          gateNavigator?.popUntil((route) => route == gateRoute);
        }
        go(_Step.gate);
      }
    }
  }

  void go(_Step next) {
    field.clear();
    setState(() {
      error = null;
      step = next;
    });
  }

  void backFromDetail() {
    final destination = switch (step) {
      _Step.learners => learnersBack,
      _Step.policy => policyBack,
      _Step.terms => _Step.purchase,
      _Step.purchase => purchaseBack,
      _ => _Step.parent,
    };
    addOnOpen = false;
    if (step == _Step.change && widget.openChange) {
      Navigator.pop(context);
      return;
    }
    go(destination);
  }

  void openPurchase(_Step from) {
    purchaseBack = from;
    go(_Step.purchase);
  }

  void openPolicy(_Step from) {
    policyBack = from;
    go(_Step.policy);
  }

  Future<void> proceed() async {
    if (busy) return;
    final value = field.text;
    if (step == _Step.create || step == _Step.confirm) {
      if (!RegExp(r'^\d{6}$').hasMatch(value)) {
        setState(() => error = 'Enter six digits.');
      } else if (step == _Step.create) {
        pin = value;
        go(_Step.confirm);
      } else if (value != pin) {
        field.clear();
        setState(
          () => error = 'PINs didn’t match. Enter the confirmation again.',
        );
      } else {
        code = widget.credentials.recoveryCode();
        saved = false;
        go(_Step.save);
      }
      return;
    }
    if (step == _Step.save && !saved) return;
    if (step != _Step.save &&
        step != _Step.recovery &&
        !RegExp(r'^\d{6}$').hasMatch(value)) {
      setState(() => error = 'Enter six digits.');
      return;
    }
    final from = step;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (from == _Step.save) {
        await widget.credentials.replace(pin!, code!);
        if (!mounted) return;
        pin = code = null;
        if (creatingFirstPin) {
          creatingFirstPin = false;
          go(adultDestination);
        } else {
          go(_Step.gate);
        }
      } else {
        final message = await widget.credentials.verify(
          value,
          recovery: from == _Step.recovery,
        );
        if (!mounted) return;
        if (relock) {
          relock = false;
          go(_Step.gate);
        } else if (message != null) {
          field.clear();
          setState(() => error = message);
        } else {
          go(from == _Step.gate ? adultDestination : _Step.create);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              error =
                  from == _Step.save
                      ? 'Couldn’t save parent credentials. Try again.'
                      : 'Couldn’t check parent credentials. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void cancel() {
    if (busy) return;
    pin = code = null;
    if (widget.setup || step == _Step.gate || step == _Step.parent) {
      Navigator.pop(context);
    } else {
      go(_Step.gate);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (step) {
      _Step.gate => 'Enter Parent PIN',
      _Step.recovery => 'Enter Recovery Code',
      _Step.current => 'Enter Current PIN',
      _Step.create => creatingFirstPin ? 'Create Parent PIN' : 'Create New PIN',
      _Step.confirm => 'Confirm Parent PIN',
      _Step.save => 'Save Recovery Code',
      _Step.parent => 'Parent Area',
      _Step.progress => 'Progress',
      _Step.settings => 'Settings',
      _Step.learners => 'Learners',
      _Step.defaults => 'Practice Defaults',
      _Step.privacy => 'Privacy & Data',
      _Step.policy => 'Privacy Policy',
      _Step.purchase => 'Purchase & Restore',
      _Step.terms => 'Terms',
      _Step.change => 'Change Practice',
    };
    final activeName = widget.learnerName?.call() ?? widget.learner;
    final destinations = <String, _Step>{
      if (widget.progress != null || widget.progressBuilder != null)
        'Progress': _Step.progress,
      if (widget.learners != null) 'Learners': _Step.learners,
      if (widget.defaults != null) 'Practice Defaults': _Step.defaults,
      'Settings': _Step.settings,
      if (widget.privacy != null) 'Privacy & Data': _Step.privacy,
      if (widget.purchase != null) 'Purchase & Restore': _Step.purchase,
    };
    return PopScope(
      canPop: !busy && !detail,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && detail) backFromDetail();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading:
              detail || step == _Step.parent
                  ? BackButton(onPressed: detail ? backFromDetail : cancel)
                  : null,
          title: Text(title),
        ),
        body: SafeArea(
          child: ListView(
            key: ValueKey(step),
            padding: const EdgeInsets.all(24),
            children: [
              if (step == _Step.parent) ...[
                Text(activeName ?? 'No learner selected.'),
                const SizedBox(height: 24),
                for (final label in [
                  'Progress',
                  'Learners',
                  'Practice Defaults',
                  'Settings',
                  'Purchase & Restore',
                  'Privacy & Data',
                ]) ...[
                  if (label == 'Settings') const SizedBox(height: 24),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(label),
                    trailing: const Icon(Icons.chevron_right),
                    enabled: destinations.containsKey(label),
                    onTap:
                        !destinations.containsKey(label)
                            ? null
                            : () {
                              learnersBack = _Step.parent;
                              addOnOpen = false;
                              if (destinations[label] == _Step.purchase) {
                                openPurchase(_Step.parent);
                              } else {
                                go(destinations[label]!);
                              }
                            },
                  ),
                  if (label != 'Practice Defaults' && label != 'Privacy & Data')
                    const Divider(height: 1),
                ],
              ] else if (step == _Step.progress) ...[
                if (widget.progressBuilder != null)
                  widget.progressBuilder!()
                else if (widget.progress != null)
                  widget.progress!,
              ] else if (step == _Step.learners) ...[
                if (widget.learners != null) widget.learners!(addOnOpen),
              ] else if (step == _Step.defaults) ...[
                if (widget.defaults != null)
                  widget.defaults!(() {
                    if (widget.learners == null) return;
                    learnersBack = _Step.defaults;
                    addOnOpen = true;
                    go(_Step.learners);
                  }, () => openPurchase(_Step.defaults)),
              ] else if (step == _Step.settings) ...[
                if (widget.settings != null)
                  widget.settings!(() => go(_Step.current))
                else
                  ListTile(
                    title: const Text('Change Parent PIN'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => go(_Step.current),
                  ),
              ] else if (step == _Step.privacy) ...[
                if (widget.privacy != null)
                  widget.privacy!(() => openPolicy(_Step.privacy)),
              ] else if (step == _Step.policy) ...[
                if (widget.policy != null) widget.policy!,
              ] else if (step == _Step.purchase) ...[
                if (widget.purchase != null)
                  widget.purchase!(
                    backFromDetail,
                    () => openPolicy(_Step.purchase),
                    () => go(_Step.terms),
                  ),
              ] else if (step == _Step.terms) ...[
                const Text(
                  'Full Access is a one-time unlock. Restore Purchase checks '
                  'your purchase access separately from local practice history.',
                ),
              ] else if (step == _Step.change) ...[
                if (widget.change != null)
                  widget.change!(() => openPurchase(_Step.change)),
              ] else ...[
                if (step == _Step.gate)
                  const Text('Ask a grown-up to continue.'),
                if (step == _Step.create)
                  const Text(
                    'Choose a PIN your child doesn’t know. Use a different PIN from your iPhone passcode.',
                  ),
                if (step == _Step.recovery)
                  const Text(
                    'Use the code you saved during setup. If you lost both credentials, the app can’t recover adult access. Starting fresh by reinstalling can erase local practice history.',
                  ),
                if (step == _Step.save) ...[
                  const Text(
                    'Save this somewhere only you can access. You’ll need it if you forget your PIN. Local practice history cannot be recovered through the app if this device is lost.',
                  ),
                  const SizedBox(height: 16),
                  SelectableText(
                    code!,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  TextButton(
                    onPressed:
                        busy
                            ? null
                            : () async {
                              await Clipboard.setData(
                                ClipboardData(text: code!),
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Recovery code copied.'),
                                  ),
                                );
                              }
                            },
                    child: const Text('Copy Code'),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('I’ve Saved It'),
                    value: saved,
                    onChanged:
                        busy ? null : (value) => setState(() => saved = value!),
                  ),
                ] else ...[
                  const SizedBox(height: 16),
                  TextField(
                    key: ValueKey(step),
                    controller: field,
                    enabled: !busy,
                    obscureText: step != _Step.recovery,
                    keyboardType:
                        step == _Step.recovery
                            ? TextInputType.text
                            : TextInputType.number,
                    enableSuggestions: false,
                    autocorrect: false,
                    inputFormatters:
                        step == _Step.recovery
                            ? null
                            : [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(6),
                            ],
                    decoration: InputDecoration(
                      labelText:
                          step == _Step.recovery
                              ? 'Recovery code'
                              : 'Six-digit PIN',
                    ),
                    onSubmitted: (_) => proceed(),
                  ),
                ],
                if (error != null)
                  Semantics(liveRegion: true, child: Text(error!)),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed:
                      busy || (step == _Step.save && !saved) ? null : proceed,
                  child: Text(
                    step == _Step.save
                        ? (creatingFirstPin ? 'Save PIN' : 'Save New PIN')
                        : 'Continue',
                  ),
                ),
                if (step == _Step.gate)
                  TextButton(
                    onPressed: busy ? null : () => go(_Step.recovery),
                    child: const Text('Forgot PIN?'),
                  ),
                TextButton(
                  onPressed: busy ? null : cancel,
                  child: const Text('Cancel'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
