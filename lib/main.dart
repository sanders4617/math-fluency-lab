import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'learners.dart';
import 'parent_pin.dart';
import 'parent_progress.dart';
import 'parent_settings.dart';
import 'purchase.dart';
import 'practice_keypad.dart';

export 'learners.dart' show Topic;

void main() => runApp(const FluencyApp());

extension TopicProblems on Topic {
  List<(String, int)> pool(int range) {
    final cap = [10, 20, 100][range];
    final max = [5, 10, 12][range];
    return switch (this) {
      Topic.addition => [
        for (var a = 0; a <= cap; a++)
          for (var b = 0; b <= cap - a; b++) ('$a + $b', a + b),
      ],
      Topic.subtraction => [
        for (var a = 0; a <= cap; a++)
          for (var b = 0; b <= a; b++) ('$a − $b', a - b),
      ],
      Topic.multiplication => [
        for (var a = 2; a <= max; a++)
          for (var b = 1; b <= max; b++) ('$a × $b', a * b),
      ],
      Topic.division => [
        for (var a = 2; a <= max; a++)
          for (var b = 1; b <= max; b++) ('${a * b} ÷ $a', b),
      ],
    };
  }

  int poolSize(int range) {
    final cap = [10, 20, 100][range];
    final max = [5, 10, 12][range];
    return this == Topic.addition || this == Topic.subtraction
        ? (cap + 1) * (cap + 2) ~/ 2
        : (max - 1) * max;
  }

  (String, int) problem(Random random, {int range = 0}) {
    final cap = [10, 20, 100][range];
    final maxFactor = [5, 10, 12][range];
    final a = random.nextInt(cap + 1);
    final b = random.nextInt(cap + 1 - a);
    final factor = 2 + random.nextInt(maxFactor - 1);
    final other = 1 + random.nextInt(maxFactor);
    return switch (this) {
      Topic.addition => ('$a + $b', a + b),
      Topic.subtraction => ('${a + b} − $a', b),
      Topic.multiplication => ('$factor × $other', factor * other),
      Topic.division => ('${factor * other} ÷ $factor', other),
    };
  }

  bool includes(String prompt, int range) {
    final parts = prompt.split(' ');
    if (parts.length != 3) return false;
    final a = int.tryParse(parts.first);
    final b = int.tryParse(parts.last);
    if (a == null || b == null || a < 0 || b < 0) return false;
    final cap = [10, 20, 100][range];
    final factor = [5, 10, 12][range];
    return switch (this) {
      Topic.addition => parts[1] == '+' && a + b <= cap,
      Topic.subtraction => parts[1] == '−' && a <= cap && b <= a,
      Topic.multiplication =>
        parts[1] == '×' && a >= 2 && a <= factor && b >= 1 && b <= factor,
      Topic.division =>
        parts[1] == '÷' &&
            b >= 2 &&
            b <= factor &&
            a >= b &&
            a % b == 0 &&
            a ~/ b <= factor,
    };
  }
}

class FluencyApp extends StatelessWidget {
  const FluencyApp({super.key, this.preferences});
  final SharedPreferencesAsync? preferences;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Math Fluency Lab',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xff116b65)),
    darkTheme: ThemeData(
      colorSchemeSeed: const Color(0xff116b65),
      brightness: Brightness.dark,
    ),
    home: PracticeFlow(preferences: preferences),
  );
}

enum Screen { welcome, setup, home, change, practice, result }

class PracticeFlow extends StatefulWidget {
  const PracticeFlow({super.key, this.preferences});
  final SharedPreferencesAsync? preferences;

  @override
  State<PracticeFlow> createState() => _PracticeFlowState();
}

class _PracticeFlowState extends State<PracticeFlow>
    with WidgetsBindingObserver {
  late final prefs = widget.preferences ?? SharedPreferencesAsync();
  late final credentials = ParentCredentials(prefs);
  late final store = PreviewStore(prefs);
  AccessStatus access = const AccessStatus();
  Learner? draft, originalDraft;
  final name = TextEditingController();
  final random = Random();
  final activeTime = Stopwatch();
  final attempts = <Map<String, Object>>[];
  final history = <Map<String, dynamic>>[];
  PracticePreferences deviceSettings = const PracticePreferences();
  static const deviceSettingsKey = 'practice_device_settings';
  List<Learner> profiles = [];
  String? activeId;
  Screen screen = Screen.welcome;
  Topic topic = Topic.addition;
  bool selfPaced = false, paused = false, partial = false, ready = false;
  bool busy = false, savedLearner = false;
  String learner = 'Learner', input = '';
  String? feedback, error;
  (String, int) problem = ('', 0);
  Timer? ticker;
  Duration? feedbackEnd;
  Duration problemStarted = Duration.zero;
  bool timingEligible = true;
  int range = 0, minutes = 5;
  Set<int> selectedTables = {};
  Duration get length => Duration(minutes: minutes);
  int? reviewLength;
  String get lengthLabel =>
      reviewLength != null
          ? 'Focused review · At your pace'
          : selfPaced
          ? 'At your pace'
          : '$minutes minutes';
  List<(String, int)> sessionPool = [];
  List<(String, int)> familiar = [];
  Map<String, (String, int)> sessionFacts = {};
  List<String> sessionReview = [];

  bool inTables(Topic focus, String prompt, Set<int> tables) =>
      tables.isEmpty ||
      tables.contains(
        int.tryParse(
          focus == Topic.division
              ? prompt.split(' ').last
              : prompt.split(' ').first,
        ),
      );

  ProgressReport reportFor(
    Topic focus,
    int selectedRange, {
    Set<int> tables = const {},
  }) => ProgressReport(
    history,
    focus.name,
    includes:
        (prompt) =>
            focus.includes(prompt, tables.isEmpty ? selectedRange : 2) &&
            inTables(focus, prompt, tables),
    poolSize:
        tables.isEmpty ? focus.poolSize(selectedRange) : tables.length * 12,
  );
  ProgressReport get report => reportFor(topic, range, tables: selectedTables);
  Set<int> tablesFor(Topic focus) =>
      access.full && focus.supportsTableSelection
          ? currentLearner?.tablesFor(focus) ?? {}
          : {};
  int rangeFor(Topic focus) =>
      access.full ? currentLearner?.rangeFor(focus) ?? 0 : 0;

  List<Learner> get currentProfiles => [
    for (final profile in profiles)
      if (profile.id == activeId)
        profile.copyWith(history: List.of(history))
      else
        profile,
  ];

  Learner? get currentLearner =>
      currentProfiles.where((profile) => profile.id == activeId).firstOrNull;

  void applyProfiles(List<Learner> next, String? id) {
    profiles = next;
    activeId = id;
    final active = next.where((profile) => profile.id == id).firstOrNull;
    savedLearner = active != null;
    learner = active?.name ?? 'Learner';
    topic = active?.topic ?? Topic.addition;
    selfPaced = active?.selfPaced ?? false;
    minutes = access.full && (active?.tenMinutes ?? false) ? 10 : 5;
    range = access.full ? active?.rangeFor(topic) ?? 0 : 0;
    selectedTables =
        access.full && topic.supportsTableSelection
            ? active?.tablesFor(topic) ?? {}
            : {};
    history
      ..clear()
      ..addAll(active?.history ?? []);
  }

  Future<void> saveProfiles(List<Learner> next, String? id) async {
    await writeProfiles(next, id);
    if (mounted) setState(() => applyProfiles(next, id));
  }

  Future<void> readDeviceSettings() async {
    final raw = await prefs.getString(deviceSettingsKey);
    final next =
        raw == null
            ? const PracticePreferences()
            : PracticePreferences.fromJson(
              jsonDecode(raw) as Map<String, dynamic>,
            );
    if (mounted) setState(() => deviceSettings = next);
  }

  Future<void> saveDeviceSettings(PracticePreferences next) async {
    await prefs.setString(deviceSettingsKey, jsonEncode(next.toJson()));
    if (mounted) setState(() => deviceSettings = next);
  }

  Future<void> deleteHistory(String id) async {
    final current = currentProfiles;
    if (!current.any((profile) => profile.id == id)) {
      throw StateError('Learner unavailable');
    }
    await saveProfiles([
      for (final profile in current)
        profile.id == id ? profile.copyWith(history: []) : profile,
    ], activeId);
  }

  void setAccess(AccessStatus status) {
    if (mounted) {
      setState(() {
        access = status;
        if (screen == Screen.home) applyProfiles(currentProfiles, activeId);
      });
    }
  }

  Widget changePanel({
    VoidCallback? onUpgrade,
    required VoidCallback onStart,
  }) => PracticeDefaultsPanel(
    learner: () => draft,
    save: (value) async => draft = value,
    onAddLearner: () {},
    fullAccess: () => onUpgrade != null && access.full,
    onUpgrade: onUpgrade,
    temporary: true,
    onStart: onStart,
    onReset: () => draft = originalDraft,
    showReset: () => draft != originalDraft,
  );

  void backHome() {
    reviewLength = null;
    applyProfiles(currentProfiles, activeId);
    draft = originalDraft = null;
    screen = Screen.home;
  }

  void preparePractice(List<String> focusedFacts) {
    final recommendation = report;
    sessionPool =
        topic
            .pool(selectedTables.isEmpty ? range : 2)
            .where((fact) => inTables(topic, fact.$1, selectedTables))
            .toList()
          ..shuffle(random);
    sessionFacts = {for (final fact in sessionPool) fact.$1: fact};
    sessionReview =
        focusedFacts.isEmpty
            ? recommendation.reviewExamples
            : focusedFacts.where(sessionFacts.containsKey).toList();
    reviewLength =
        focusedFacts.isNotEmpty && sessionReview.isNotEmpty
            ? sessionReview.length + 4
            : null;
    if (reviewLength != null) selfPaced = true;
    sessionPool.sort(
      (a, b) => (recommendation.counts[a.$1] ?? 0).compareTo(
        recommendation.counts[b.$1] ?? 0,
      ),
    );
    familiar =
        sessionPool
            .where((fact) => recommendation.familiar.contains(fact.$1))
            .toList();
  }

  (String, int) nextProblem({String? previous}) {
    final submitted = attempts.map((item) => item['prompt']).toSet();
    for (final prompt in sessionReview) {
      if (submitted.contains(prompt) || prompt == previous) continue;
      final fact = sessionFacts[prompt];
      if (fact != null) return fact;
    }
    for (final prompt in sessionReview) {
      final previousAttempts = [
        for (var i = 0; i < attempts.length; i++)
          if (attempts[i]['prompt'] == prompt) i,
      ];
      if (previousAttempts.length == 1 &&
          attempts.length - previousAttempts.single >= 4 &&
          prompt != previous) {
        final fact = sessionFacts[prompt];
        if (fact != null) return fact;
      }
    }
    bool unplayed((String, int) item) =>
        item.$1 != previous && !submitted.contains(item.$1);
    if (reviewLength != null || attempts.length % 3 == 2) {
      final known = familiar.where(unplayed).firstOrNull;
      if (known != null) return known;
    }
    return sessionPool.where(unplayed).firstOrNull ??
        sessionPool
            .where((fact) => fact.$1 != previous)
            .elementAt(
              random.nextInt(sessionPool.length - (previous == null ? 0 : 1)),
            );
  }

  Future<void> writes = Future<void>.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.watch(setAccess);
    load();
  }

  Future<void> load() async {
    try {
      access = await store.read();
    } catch (_) {
      // Keep starter practice available if the preview entitlement cannot load.
    }
    try {
      await readDeviceSettings();
    } catch (_) {
      // Practice remains available with silent feedback until preferences load.
    }
    try {
      final raw = await prefs.getString('practice_record');
      if (!mounted) return;
      if (raw != null) {
        final record = jsonDecode(raw) as Map<String, dynamic>;
        final list = record['learners'] as List?;
        applyProfiles(
          list == null
              ? [Learner.fromJson(record)]
              : list
                  .map((item) => Learner.fromJson(item as Map<String, dynamic>))
                  .toList(),
          list == null ? 'first' : record['activeId'] as String?,
        );
        screen = Screen.home;
        final pending = record['pending'] as Map<String, dynamic>?;
        if (pending != null && savedLearner) {
          attempts.addAll(
            (pending['attempts'] as List).map(
              (attempt) => Map<String, Object>.from(attempt as Map),
            ),
          );
          final recovered = {...pending, 'partial': true};
          topic = Topic.values.byName(pending['topic'] as String);
          selfPaced = pending['selfPaced'] as bool? ?? selfPaced;
          reviewLength = pending['reviewLength'] as int?;
          minutes = pending['minutes'] as int? ?? minutes;
          range = pending['range'] as int? ?? range;
          selectedTables =
              (pending['tables'] as List? ?? []).cast<int>().toSet();
          history.add(recovered);
          partial = true;
          screen = Screen.result;
          try {
            await save();
          } catch (_) {
            history.remove(recovered);
            error = 'This session couldn’t be saved.';
          }
        }
      }
    } catch (_) {
      error = 'Saved practice couldn’t load.';
    }
    if (mounted) setState(() => ready = true);
  }

  Future<void> save({Map<String, dynamic>? pending}) =>
      writeProfiles(currentProfiles, activeId, pending: pending);

  Future<void> writeProfiles(
    List<Learner> next,
    String? id, {
    Map<String, dynamic>? pending,
  }) {
    final snapshot = jsonEncode({
      'learners': next.map((profile) => profile.toJson()).toList(),
      'activeId': id,
      'pending': pending,
    });
    final write = writes.then(
      (_) => prefs.setString('practice_record', snapshot),
    );
    writes = write.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return write;
  }

  Map<String, dynamic> sessionRecord({required bool early}) => {
    'date': DateTime.now().toIso8601String(),
    'topic': topic.name,
    'selfPaced': selfPaced,
    if (reviewLength != null) 'reviewLength': reviewLength,
    'minutes': minutes,
    'range': range,
    'tables': selectedTables.toList(),
    'seconds': activeTime.elapsed.inSeconds,
    'partial': early,
    'attempts': List.of(attempts),
  };

  Future<void> start({
    Learner? override,
    bool verified = false,
    List<String> focusedFacts = const [],
  }) async {
    if (busy) return;
    if (!savedLearner) {
      setState(() {
        busy = true;
        error = null;
      });
      learner = name.text.trim().isEmpty ? 'Learner' : name.text.trim();
      try {
        final created = Learner(
          id: 'first',
          name: learner,
          startingTopic: topic,
          topic: topic,
          selfPaced: selfPaced,
        );
        await saveProfiles([created], created.id);
      } catch (_) {
        if (!mounted) return;
        setState(() {
          busy = false;
          error = 'Couldn’t save the learner. Try again.';
        });
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      if (override != null) {
        topic = override.topic;
        selfPaced = override.selfPaced;
        minutes = verified && access.full && override.tenMinutes ? 10 : 5;
        range = verified && access.full ? override.rangeFor(topic) : 0;
        selectedTables =
            verified && access.full && topic.supportsTableSelection
                ? override.tablesFor(topic)
                : {};
      }
      draft = originalDraft = null;
      busy = false;
      error = null;
      attempts.clear();
      paused = false;
      partial = false;
      preparePractice(focusedFacts);
      problem = nextProblem();
      problemStarted = Duration.zero;
      timingEligible = true;
      input = '';
      feedback = null;
      feedbackEnd = null;
      screen = Screen.practice;
      activeTime
        ..reset()
        ..start();
    });
    ticker?.cancel();
    ticker = Timer.periodic(const Duration(milliseconds: 100), (_) => tick());
  }

  Future<void> openParent({
    required bool starting,
    bool adding = false,
    bool changing = false,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    late final bool exists;
    try {
      exists = await credentials.exists();
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Parent settings couldn’t load. Try again.';
        });
      }
      return;
    }
    if (!mounted) return;
    Learner? progressChoice;
    List<String> focusedFacts = const [];
    if (!starting || !exists) {
      Widget page(BuildContext routeContext) => ParentPinScreen(
        credentials: credentials,
        setup: !exists,
        learnerName: () => currentLearner?.name,
        openLearners: adding,
        openChange: changing,
        change:
            (onUpgrade) => changePanel(
              onUpgrade: onUpgrade,
              onStart: () => Navigator.of(routeContext).pop(true),
            ),
        purchase:
            (onDone, onPrivacy, onTerms) => PurchasePanel(
              store: store,
              status: () => access,
              onStatus: setAccess,
              onDone: onDone,
              onPrivacy: onPrivacy,
              onTerms: onTerms,
            ),
        settings:
            (onChangePin) => DeviceSettingsPanel(
              load: readDeviceSettings,
              preferences: () => deviceSettings,
              save: saveDeviceSettings,
              onChangePin: onChangePin,
            ),
        privacy:
            (onPolicy) => PrivacyDataPanel(
              learner: () => currentLearner,
              onDeleteHistory: deleteHistory,
              onPolicy: onPolicy,
            ),
        policy: const PreviewPrivacyPolicy(),
        learners:
            (addOnOpen) => LearnersPanel(
              learners: () => currentProfiles,
              activeId: () => activeId,
              save: saveProfiles,
              addOnOpen: addOnOpen,
            ),
        defaults:
            (onAddLearner, onUpgrade) => PracticeDefaultsPanel(
              learner: () => currentLearner,
              onAddLearner: onAddLearner,
              fullAccess: () => access.full,
              onUpgrade: onUpgrade,
              save:
                  (updated) => saveProfiles([
                    for (final profile in currentProfiles)
                      profile.id == updated.id ? updated : profile,
                  ], activeId),
            ),
        progressBuilder:
            () =>
                !savedLearner
                    ? const Text('No learner selected.')
                    : ParentProgress(
                      learner: learner,
                      topicLabel: topic.label,
                      topic: topic.name,
                      length: lengthLabel,
                      report: report,
                      onStart: () => Navigator.of(routeContext).pop(true),
                      topics: {
                        for (final focus in Topic.values)
                          focus.name: focus.label,
                      },
                      reportFor: (name) {
                        final focus = Topic.values.byName(name);
                        return reportFor(
                          focus,
                          rangeFor(focus),
                          tables: tablesFor(focus),
                        );
                      },
                      rangeFor: (name) {
                        final focus = Topic.values.byName(name);
                        final tables = tablesFor(focus);
                        return tables.isEmpty
                            ? focus.ranges[rangeFor(focus)]
                            : focus.tablesLabel(tables);
                      },
                      onStartTopic: (name) {
                        progressChoice = currentLearner?.copyWith(
                          topic: Topic.values.byName(name),
                        );
                        Navigator.of(routeContext).pop(true);
                      },
                      allSessions: List.of(history),
                      onReview: (name, facts) {
                        progressChoice = currentLearner?.copyWith(
                          topic: Topic.values.byName(name),
                        );
                        focusedFacts = facts;
                        Navigator.of(routeContext).pop(true);
                      },
                    ),
      );
      final reduceMotion =
          deviceSettings.reduceMotion ||
          MediaQuery.disableAnimationsOf(context);
      final completed = await Navigator.of(context).push<bool>(
        reduceMotion
            ? PageRouteBuilder<bool>(
              pageBuilder: (context, _, __) => page(context),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
            )
            : MaterialPageRoute<bool>(builder: page),
      );
      if (!mounted) return;
      setState(() => busy = false);
      if (completed != true || (!starting && !exists)) return;
    } else {
      setState(() => busy = false);
    }
    await start(
      override: changing ? draft : progressChoice,
      verified: changing || progressChoice != null,
      focusedFacts: focusedFacts,
    );
  }

  void tick() {
    if (paused || screen != Screen.practice) return;
    final end = feedbackEnd;
    if (end != null && activeTime.elapsed >= end) {
      advance();
    } else if (!selfPaced && feedback == null && activeTime.elapsed >= length) {
      finish();
    } else if (!selfPaced) {
      setState(() {});
    }
  }

  Future<void> submit() async {
    if (input.isEmpty || feedback != null || paused) return;
    if (!selfPaced && activeTime.elapsed >= length) {
      finish();
      return;
    }
    final correct = int.parse(input) == problem.$2;
    if (correct && deviceSettings.sound) {
      unawaited(
        SystemSound.play(SystemSoundType.click).catchError((Object _) {}),
      );
    }
    final manualFeedback =
        selfPaced || MediaQuery.of(context).accessibleNavigation;
    setState(() {
      attempts.add({
        'prompt': problem.$1,
        'answer': int.parse(input),
        'correct': correct,
        if (timingEligible && !manualFeedback)
          'responseMs': (activeTime.elapsed - problemStarted).inMilliseconds,
      });
      feedback = correct ? 'Correct' : '${problem.$1} = ${problem.$2}';
      if (!manualFeedback) {
        feedbackEnd =
            activeTime.elapsed + Duration(milliseconds: correct ? 600 : 2000);
      }
    });
    try {
      await save(pending: sessionRecord(early: true));
    } catch (_) {
      if (mounted && screen == Screen.practice) {
        setState(
          () => error = 'Recent answers may not recover if the app closes.',
        );
      }
    }
  }

  void advance() {
    if ((selfPaced && attempts.length >= (reviewLength ?? 10)) ||
        (!selfPaced && activeTime.elapsed >= length)) {
      finish();
      return;
    }
    setState(() {
      problem = nextProblem(previous: problem.$1);
      problemStarted = activeTime.elapsed;
      timingEligible = true;
      input = '';
      feedback = null;
      feedbackEnd = null;
    });
  }

  Future<void> finish({bool early = false}) async {
    ticker?.cancel();
    activeTime.stop();
    setState(() {
      partial = early;
      if (attempts.isEmpty && early) {
        backHome();
      } else {
        screen = Screen.result;
      }
    });
    if (attempts.isEmpty) return;
    final entry = sessionRecord(early: early);
    setState(() {
      history.add(entry);
      busy = true;
    });
    try {
      await save();
      error = null;
    } catch (_) {
      history.remove(entry);
      error = 'This session couldn’t be saved.';
    }
    if (mounted) setState(() => busy = false);
  }

  void pause() {
    if (paused) return;
    activeTime.stop();
    timingEligible = false;
    setState(() => paused = true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && screen == Screen.practice) {
      pause();
    }
  }

  Future<void> end() async {
    if (attempts.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              title: const Text('End this practice session?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('End Session'),
                ),
              ],
            ),
      );
      if (!mounted || confirmed != true) return;
    }
    await finish(early: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker?.cancel();
    name.dispose();
    store.dispose();
    super.dispose();
  }

  Widget title(String value) =>
      Text(value, style: Theme.of(context).textTheme.headlineLarge);
  Widget action(String value, VoidCallback? tap) => FilledButton(
    style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
    onPressed: tap,
    child: Text(value),
  );
  Widget gap([double size = 16]) => SizedBox(height: size);
  int correctCount(List items) =>
      items.where((item) => item['correct'] == true).length;

  List<Widget> content() {
    switch (screen) {
      case Screen.welcome:
        return [
          title('Five calm minutes for faster math recall.'),
          gap(),
          const Text('Short practice for math your child has already learned.'),
          gap(),
          const Text('No ads. No account needed.'),
          gap(32),
          if (error != null) Text(error!),
          action('Start', () => setState(() => screen = Screen.setup)),
        ];
      case Screen.setup:
        return [
          title('Set up first practice'),
          gap(24),
          TextField(
            controller: name,
            decoration: const InputDecoration(
              labelText: 'Name or nickname (optional)',
            ),
          ),
          gap(24),
          DropdownButtonFormField<Topic>(
            value: topic,
            decoration: const InputDecoration(labelText: 'Focus'),
            items:
                Topic.values
                    .map(
                      (option) => DropdownMenuItem(
                        value: option,
                        child: Text(option.label),
                      ),
                    )
                    .toList(),
            onChanged: (value) => setState(() => topic = value!),
          ),
          gap(),
          DropdownButtonFormField<bool>(
            value: selfPaced,
            decoration: const InputDecoration(labelText: 'Length'),
            items: const [
              DropdownMenuItem(value: false, child: Text('5 minutes')),
              DropdownMenuItem(value: true, child: Text('At your pace')),
            ],
            onChanged: (value) => setState(() => selfPaced = value!),
          ),
          gap(32),
          if (error != null) Text(error!),
          action(
            busy ? 'Preparing practice…' : 'Continue',
            busy ? null : () => openParent(starting: true),
          ),
        ];
      case Screen.home:
        if (!savedLearner) {
          return [
            title('Start practice'),
            gap(),
            const Text('Add a learner to begin.'),
            gap(24),
            action(
              'Add Learner',
              busy ? null : () => openParent(starting: false, adding: true),
            ),
            TextButton(
              onPressed: busy ? null : () => openParent(starting: false),
              child: const Text('Parent Area'),
            ),
            if (error != null) Text(error!),
          ];
        }
        final last = history.isEmpty ? null : history.last['attempts'] as List;
        return [
          title(learner),
          gap(24),
          const Text('Today’s practice'),
          gap(8),
          title(topic.label),
          if (selectedTables.isNotEmpty)
            Text(topic.tablesLabel(selectedTables)),
          Text(lengthLabel),
          gap(24),
          action('Start Practice', start),
          TextButton(
            onPressed:
                busy
                    ? null
                    : () {
                      setState(() {
                        draft = originalDraft = currentLearner;
                        screen = Screen.change;
                      });
                    },
            child: const Text('Change Practice'),
          ),
          TextButton(
            onPressed: busy ? null : () => openParent(starting: false),
            child: const Text('Parent Area'),
          ),
          if (error != null) Text(error!),
          if (last != null) ...[
            gap(24),
            const Text('Last session'),
            Text('${correctCount(last)} of ${last.length} correct'),
          ],
        ];
      case Screen.change:
        return [
          title('Change Practice'),
          gap(24),
          changePanel(onStart: () => start(override: draft)),
          TextButton(
            onPressed:
                busy ? null : () => openParent(starting: false, changing: true),
            child: const Text('Parent options'),
          ),
          if (error != null) Text(error!),
        ];
      case Screen.result:
        final observed = <String, int>{};
        for (final attempt in attempts.where(
          (item) => item['correct'] == true,
        )) {
          final fact = attempt['prompt'] as String;
          observed[fact] = (observed[fact] ?? 0) + 1;
        }
        final example =
            observed.entries.where((item) => item.value >= 2).firstOrNull ??
            observed.entries.firstOrNull;
        final remembered =
            report.laterRecall.where(observed.containsKey).firstOrNull;
        final nextTopic = currentLearner?.topic ?? topic;
        final next = reportFor(
          nextTopic,
          rangeFor(nextTopic),
          tables: tablesFor(nextTopic),
        );
        return [
          title(partial ? 'Practice ended early' : 'Practice complete'),
          Text('${topic.label} · $lengthLabel'),
          gap(24),
          Text('${correctCount(attempts)} of ${attempts.length} correct'),
          if (remembered != null) ...[
            gap(16),
            Text(
              '$remembered: missed on an earlier day, then correct on the first try.',
            ),
          ] else if (example != null) ...[
            gap(16),
            Text(
              example.value == 1
                  ? '${example.key}: answered correctly this session.'
                  : '${example.key}: answered correctly ${example.value} times this session.',
            ),
          ],
          gap(24),
          const Text('Next practice'),
          Text(nextTopic.label),
          Text(next.nextPractice),
          for (final fact in next.reviewExamples)
            Text('$fact: ${next.reasons[fact]}.'),
          gap(32),
          if (error != null) Text(error!),
          action('Done', busy ? null : () => setState(backHome)),
        ];
      case Screen.practice:
        if (paused) {
          return [
            title('Practice paused'),
            gap(32),
            action('Resume', () {
              setState(() {
                paused = false;
                activeTime.start();
              });
            }),
            TextButton(onPressed: end, child: const Text('End Session')),
          ];
        }
        final progress =
            selfPaced
                ? attempts.length / (reviewLength ?? 10)
                : activeTime.elapsedMilliseconds / length.inMilliseconds;
        return [
          Row(
            children: [
              Expanded(
                child: LinearProgressIndicator(
                  value: progress.clamp(0.0, 1.0),
                  semanticsLabel: 'Session progress',
                ),
              ),
              IconButton(
                tooltip: 'Pause',
                onPressed: pause,
                icon: const Icon(Icons.pause),
              ),
            ],
          ),
          gap(36),
          Center(
            child: Text(
              problem.$1,
              style: Theme.of(context).textTheme.displayMedium,
            ),
          ),
          gap(),
          Center(
            child: Semantics(
              label: 'Answer',
              child: Text(
                input.isEmpty ? '—' : input,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
          ),
          gap(8),
          Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                ExcludeSemantics(
                  child: Opacity(
                    opacity: 0,
                    child: Text(
                      '${problem.$1} = ${problem.$2}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                if (feedback != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(feedback!, textAlign: TextAlign.center),
                  ),
              ],
            ),
          ),
          if (error != null) Text(error!),
          gap(24),
          PracticeKeypad(
            input: input,
            locked: feedback != null,
            onKey: (key) {
              setState(
                () =>
                    input =
                        key == '<'
                            ? input.substring(0, input.length - 1)
                            : input + key,
              );
            },
          ),
          gap(),
          if (feedback != null && feedbackEnd == null)
            action('Next', advance)
          else
            action('Submit', input.isEmpty || feedback != null ? null : submit),
        ];
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: screen != Screen.practice && screen != Screen.change,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && screen == Screen.practice) pause();
      if (!didPop && screen == Screen.change && !busy) setState(backHome);
    },
    child: Scaffold(
      appBar:
          screen == Screen.setup
              ? AppBar(
                leading: BackButton(
                  onPressed:
                      busy
                          ? null
                          : () => setState(() => screen = Screen.welcome),
                ),
              )
              : null,
      body: SafeArea(
        child:
            ready
                ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: ListView(
                      padding: const EdgeInsets.all(24),
                      children: content(),
                    ),
                  ),
                )
                : const Center(child: CircularProgressIndicator()),
      ),
    ),
  );
}
