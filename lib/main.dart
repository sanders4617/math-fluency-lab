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

enum QuestionStyle {
  facts('Fill in the answer'),
  missing('Find the Missing Number');

  const QuestionStyle(this.label);
  final String label;

  static QuestionStyle read(Object? value) =>
      value == 'missing' || value == 'algebra' ? missing : facts;
}

enum EquationPosition { left, right, result }

class PracticeQuestion {
  const PracticeQuestion(
    this.left,
    this.operator,
    this.right,
    this.result,
    this.missing,
  );

  final int left, right, result;
  final String operator;
  final EquationPosition missing;

  int get answer => switch (missing) {
    EquationPosition.left => left,
    EquationPosition.right => right,
    EquationPosition.result => result,
  };

  String equation(String blank) =>
      '${missing == EquationPosition.left ? blank : left} $operator '
      '${missing == EquationPosition.right ? blank : right} = '
      '${missing == EquationPosition.result ? blank : result}';

  String? get hint {
    if (missing == EquationPosition.result) return null;
    return switch (operator) {
      '+' => '$result − ${missing == EquationPosition.left ? right : left}',
      '−' when missing == EquationPosition.left => '$result + $right',
      '−' => '$left − $result',
      '×' => '$result ÷ ${missing == EquationPosition.left ? right : left}',
      '÷' when missing == EquationPosition.left => '$result × $right',
      '÷' => '$left ÷ $result',
      _ => null,
    };
  }

  // Keep the existing identifiers for answer recall and share one identifier
  // for the box and x versions of each missing-number question.
  String get key =>
      missing == EquationPosition.result
          ? '$left $operator $right'
          : equation('□');

  String keyFor(QuestionStyle style) =>
      style == QuestionStyle.facts ? key : equation('□');
}

Iterable<(int, String, int, int)> practiceEquations(
  Topic topic,
  int range,
  Set<int> tables,
  Set<int> numbers,
) sync* {
  if (numbers.isNotEmpty) {
    for (final a in numbers) {
      for (final b in numbers) {
        switch (topic) {
          case Topic.addition:
            yield (a, '+', b, a + b);
          case Topic.subtraction:
            if (a >= b) yield (a, '−', b, a - b);
          case Topic.multiplication:
            yield (a, '×', b, a * b);
          case Topic.division:
            yield (a * b, '÷', a, b);
        }
      }
    }
    return;
  }
  for (final (prompt, result) in topic.pool(tables.isEmpty ? range : 2)) {
    final [a, operator, b] = prompt.split(' ');
    final left = int.parse(a), right = int.parse(b);
    if (tables.isEmpty ||
        tables.contains(topic == Topic.division ? right : left)) {
      yield (left, operator, right, result);
    }
  }
}

List<PracticeQuestion> practiceQuestions(
  Topic topic,
  int range,
  Set<int> tables,
  QuestionStyle style, {
  Set<int> numbers = const {},
}) {
  final questions = <PracticeQuestion>[];
  for (final (left, operator, right, result) in practiceEquations(
    topic,
    range,
    tables,
    topic.validNumbers(numbers),
  )) {
    final positions = [
      if (style == QuestionStyle.facts ||
          (operator == '×' && left == 0 && right == 0))
        EquationPosition.result
      else ...[
        if (operator != '×' || right != 0) EquationPosition.left,
        if (operator != '×' || left != 0) EquationPosition.right,
      ],
    ];
    for (final position in positions) {
      questions.add(PracticeQuestion(left, operator, right, result, position));
    }
  }
  return questions;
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

enum Screen { home, change, practice, result }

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
  final random = Random();
  final activeTime = Stopwatch();
  final attempts = <Map<String, Object>>[];
  final history = <Map<String, dynamic>>[];
  PracticePreferences deviceSettings = const PracticePreferences();
  static const deviceSettingsKey = 'practice_device_settings';
  List<Learner> profiles = [];
  String? activeId;
  Screen screen = Screen.home;
  Topic topic = Topic.addition;
  bool selfPaced = true, paused = false, partial = false, ready = false;
  bool busy = false, savedLearner = false;
  String learner = 'Learner', input = '';
  String? feedback, error;
  late PracticeQuestion problem;
  QuestionStyle style = QuestionStyle.facts;
  QuestionStyle draftStyle = QuestionStyle.facts;
  bool saveUsual = false;
  bool showPracticeOptions = false;
  bool restoredSession = false;
  static const defaultLength = 10;
  Timer? ticker;
  Duration? feedbackEnd;
  Duration problemStarted = Duration.zero;
  bool timingEligible = true;
  int range = 0, minutes = 5;
  Set<int> selectedTables = {}, selectedNumbers = {};
  static const xIntroductionQuestion = 4;
  Duration get length => Duration(minutes: minutes);
  int? reviewLength;
  String get lengthLabel =>
      reviewLength != null
          ? 'Focused review · At your pace'
          : selfPaced
          ? '$defaultLength questions · At your pace'
          : '$minutes minutes';
  List<PracticeQuestion> sessionPool = [];
  List<PracticeQuestion> familiar = [];
  Map<String, PracticeQuestion> sessionFacts = {};
  List<String> sessionReview = [];

  ProgressReport reportFor(
    Topic focus,
    int selectedRange, {
    Set<int> tables = const {},
    Set<int> numbers = const {},
    QuestionStyle questionStyle = QuestionStyle.facts,
  }) {
    final keys = {
      for (final question in practiceQuestions(
        focus,
        selectedRange,
        tables,
        questionStyle,
        numbers: numbers,
      ))
        question.keyFor(questionStyle),
    };
    return ProgressReport(
      history,
      focus.name,
      includes: keys.contains,
      poolSize: keys.length,
      includeSession:
          (session) =>
              (QuestionStyle.read(session['style']) == QuestionStyle.facts) ==
              (questionStyle == QuestionStyle.facts),
    );
  }

  ProgressReport get report => reportFor(
    topic,
    range,
    tables: selectedTables,
    numbers: selectedNumbers,
    questionStyle: style,
  );
  Set<int> tablesFor(Topic focus) =>
      access.full && focus.supportsTableSelection
          ? currentLearner?.tablesFor(focus) ?? {}
          : {};
  Set<int> numbersFor(Topic focus) => currentLearner?.numbersFor(focus) ?? {};
  int rangeFor(Topic focus) =>
      availableRange(focus, currentLearner?.rangeFor(focus) ?? 0);
  int availableRange(Topic focus, int requested) =>
      access.full || focus.supportsTableSelection
          ? requested
          : min(requested, 1);

  String scope(Topic focus, int range, Set<int> tables, Set<int> numbers) =>
      numbers.isNotEmpty
          ? numbersLabel(numbers)
          : tables.isEmpty
          ? focus.ranges[range]
          : focus.tablesLabel(tables);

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
    selfPaced = active?.selfPaced ?? true;
    minutes = access.full && (active?.tenMinutes ?? false) ? 10 : 5;
    range = availableRange(topic, active?.rangeFor(topic) ?? 0);
    style = QuestionStyle.facts;
    selectedTables =
        access.full && topic.supportsTableSelection
            ? active?.tablesFor(topic) ?? {}
            : {};
    selectedNumbers = active?.numbersFor(topic) ?? {};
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

  Future<void> setAutoAdvance(bool value) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await saveDeviceSettings(deviceSettings.copyWith(autoAdvance: value));
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Couldn’t save this change. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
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
    fullAccess: () => access.full,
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
    sessionPool = practiceQuestions(
      topic,
      range,
      selectedTables,
      style,
      numbers: selectedNumbers,
    )..shuffle(random);
    sessionFacts = {for (final fact in sessionPool) fact.keyFor(style): fact};
    sessionReview =
        focusedFacts.isEmpty
            ? recommendation.reviewExamples.toList()
            : focusedFacts.where(sessionFacts.containsKey).toList();
    reviewLength =
        focusedFacts.isNotEmpty && sessionReview.isNotEmpty
            ? sessionReview.length + 4
            : null;
    if (reviewLength != null || style != QuestionStyle.facts) selfPaced = true;
    sessionPool.sort(
      (a, b) => (recommendation.counts[a.keyFor(style)] ?? 0).compareTo(
        recommendation.counts[b.keyFor(style)] ?? 0,
      ),
    );
    familiar =
        sessionPool
            .where(
              (fact) => recommendation.familiar.contains(fact.keyFor(style)),
            )
            .toList();
  }

  PracticeQuestion nextProblem({String? previous}) {
    final submitted = attempts.map((item) => item['prompt']).toSet();
    for (final key in sessionReview) {
      if (!submitted.contains(key) && key != previous) {
        return sessionFacts[key]!;
      }
    }
    for (final key in sessionReview) {
      final prior = [
        for (var i = 0; i < attempts.length; i++)
          if (attempts[i]['prompt'] == key) i,
      ];
      if (prior.length == 1 &&
          attempts.length - prior.single >= 4 &&
          key != previous) {
        return sessionFacts[key]!;
      }
    }
    bool unplayed(PracticeQuestion item) =>
        item.keyFor(style) != previous &&
        !submitted.contains(item.keyFor(style));
    if (reviewLength != null || attempts.length % 3 == 2) {
      final known = familiar.where(unplayed).firstOrNull;
      if (known != null) return known;
    }
    final unplayedQuestion = sessionPool.where(unplayed).firstOrNull;
    if (unplayedQuestion != null) return unplayedQuestion;
    final alternatives =
        sessionPool.where((fact) => fact.keyFor(style) != previous).toList();
    return alternatives.isEmpty
        ? sessionPool.first
        : alternatives[random.nextInt(alternatives.length)];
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
          style = QuestionStyle.read(pending['style']);
          selfPaced = pending['selfPaced'] as bool? ?? selfPaced;
          reviewLength = pending['reviewLength'] as int?;
          minutes = pending['minutes'] as int? ?? minutes;
          range = pending['range'] as int? ?? range;
          selectedTables =
              (pending['tables'] as List? ?? []).cast<int>().toSet();
          selectedNumbers = topic.validNumbers(
            (pending['numbers'] as List? ?? []).whereType<int>(),
          );
          history.add(recovered);
          partial = true;
          screen = Screen.result;
          restoredSession = true;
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
    'style': style.name,
    'selfPaced': selfPaced,
    if (reviewLength != null) 'reviewLength': reviewLength,
    'minutes': minutes,
    'range': range,
    'tables': selectedTables.toList(),
    if (selectedNumbers.isNotEmpty) 'numbers': selectedNumbers.toList(),
    'seconds': activeTime.elapsed.inSeconds,
    'partial': early,
    'attempts': List.of(attempts),
  };

  Future<void> start({
    Learner? override,
    QuestionStyle questionStyle = QuestionStyle.facts,
    bool remember = false,
    List<String> focusedFacts = const [],
  }) async {
    if (busy) return;
    if (!savedLearner || (remember && override != null)) {
      setState(() {
        busy = true;
        error = null;
      });
      final created =
          override ??
          const Learner(
            id: 'first',
            name: 'Learner',
            startingTopic: Topic.addition,
            topic: Topic.addition,
            selfPaced: true,
          );
      final next =
          savedLearner
              ? [
                for (final profile in currentProfiles)
                  if (profile.id == created.id) created else profile,
              ]
              : [created];
      try {
        await saveProfiles(next, created.id);
      } catch (_) {
        if (!mounted) return;
        setState(() {
          busy = false;
          error = 'Couldn’t save practice settings. Try again.';
        });
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      if (override != null) {
        topic = override.topic;
        selfPaced = override.selfPaced;
        minutes = access.full && override.tenMinutes ? 10 : 5;
        range = availableRange(topic, override.rangeFor(topic));
        selectedTables =
            access.full && topic.supportsTableSelection
                ? override.tablesFor(topic)
                : {};
        selectedNumbers = override.numbersFor(topic);
      }
      style = questionStyle;
      draft = originalDraft = null;
      busy = false;
      error = null;
      attempts.clear();
      restoredSession = false;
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

  Future<void> openParent({bool changing = false}) async {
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
    {
      Widget page(BuildContext routeContext) => ParentPinScreen(
        credentials: credentials,
        setup: !exists,
        learnerName: () => currentLearner?.name,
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
                          numbers: numbersFor(focus),
                        );
                      },
                      rangeFor: (name) {
                        final focus = Topic.values.byName(name);
                        return scope(
                          focus,
                          rangeFor(focus),
                          tablesFor(focus),
                          numbersFor(focus),
                        );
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
      if (completed != true) return;
    }
    await start(
      override: changing ? draft : progressChoice,
      questionStyle: changing ? draftStyle : QuestionStyle.facts,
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
    final correct = int.parse(input) == problem.answer;
    if (correct && deviceSettings.sound) {
      unawaited(
        SystemSound.play(SystemSoundType.click).catchError((Object _) {}),
      );
    }
    final accessibleNavigation = MediaQuery.of(context).accessibleNavigation;
    setState(() {
      attempts.add({
        'prompt': problem.keyFor(style),
        'answer': int.parse(input),
        'correct': correct,
        if (timingEligible && !selfPaced && !accessibleNavigation)
          'responseMs': (activeTime.elapsed - problemStarted).inMilliseconds,
      });
      final hint = problem.hint;
      feedback =
          correct
              ? 'Correct!'
              : hint == null
              ? 'The answer is ${problem.answer}.'
              : 'The answer is ${problem.answer}. Think: $hint.';
      if (!correct &&
          reviewLength == null &&
          !sessionReview.contains(problem.keyFor(style))) {
        sessionReview.add(problem.keyFor(style));
      }
      if (deviceSettings.autoAdvance && !accessibleNavigation) {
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
      problem = nextProblem(previous: problem.keyFor(style));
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

  void chooseMath() => setState(() {
    draft =
        currentLearner ??
        const Learner(
          id: 'first',
          name: 'Learner',
          startingTopic: Topic.addition,
          topic: Topic.addition,
          selfPaced: true,
        );
    originalDraft = draft;
    draftStyle = QuestionStyle.facts;
    saveUsual = false;
    showPracticeOptions = false;
    screen = Screen.change;
  });

  String example(Topic focus, QuestionStyle option) {
    final sample = switch (focus) {
      Topic.addition => const PracticeQuestion(
        3,
        '+',
        5,
        8,
        EquationPosition.right,
      ),
      Topic.subtraction => const PracticeQuestion(
        9,
        '−',
        4,
        5,
        EquationPosition.right,
      ),
      Topic.multiplication => const PracticeQuestion(
        3,
        '×',
        3,
        9,
        EquationPosition.right,
      ),
      Topic.division => const PracticeQuestion(
        12,
        '÷',
        3,
        4,
        EquationPosition.right,
      ),
    };
    return switch (option) {
      QuestionStyle.facts =>
        '${sample.left} ${sample.operator} ${sample.right} = □',
      QuestionStyle.missing => sample.equation('□'),
    };
  }

  Future<void> openProgress() async {
    final profile = currentLearner;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (routeContext) {
          var filter = style;
          return Scaffold(
            appBar: AppBar(title: const Text('Progress')),
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      if (profile == null)
                        const Text(
                          'Finish a practice session to see your progress here.',
                        )
                      else
                        StatefulBuilder(
                          builder: (context, update) {
                            (int, Set<int>, Set<int>) progressScope(
                              Topic focus,
                            ) {
                              final latest =
                                  history.reversed
                                      .where(
                                        (session) =>
                                            session['topic'] == focus.name &&
                                            (QuestionStyle.read(
                                                      session['style'],
                                                    ) ==
                                                    QuestionStyle.facts) ==
                                                (filter == QuestionStyle.facts),
                                      )
                                      .firstOrNull;
                              if (latest == null) {
                                return (
                                  rangeFor(focus),
                                  tablesFor(focus),
                                  numbersFor(focus),
                                );
                              }
                              return (
                                availableRange(
                                  focus,
                                  (latest['range'] as int? ?? rangeFor(focus))
                                      .clamp(0, 2),
                                ),
                                access.full && focus.supportsTableSelection
                                    ? (latest['tables'] as List? ?? [])
                                        .whereType<int>()
                                        .where(
                                          (table) => table >= 2 && table <= 12,
                                        )
                                        .toSet()
                                    : <int>{},
                                focus.validNumbers(
                                  (latest['numbers'] as List? ?? [])
                                      .whereType<int>(),
                                ),
                              );
                            }

                            ProgressReport reportForName(String name) {
                              final focus = Topic.values.byName(name);
                              final (
                                selectedRange,
                                tables,
                                numbers,
                              ) = progressScope(focus);
                              return reportFor(
                                focus,
                                selectedRange,
                                tables: tables,
                                numbers: numbers,
                                questionStyle: filter,
                              );
                            }

                            void launch(
                              String name, [
                              List<String> facts = const [],
                            ]) {
                              final focus = Topic.values.byName(name);
                              final (
                                selectedRange,
                                tables,
                                numbers,
                              ) = progressScope(focus);
                              Navigator.pop(routeContext);
                              start(
                                override: profile.copyWith(
                                  topic: focus,
                                  ranges: {
                                    ...profile.ranges,
                                    name: selectedRange,
                                  },
                                  tables: {
                                    ...profile.tables,
                                    name: tables.toList(),
                                  },
                                  numbers: {
                                    ...profile.numbers,
                                    name: numbers.toList(),
                                  },
                                ),
                                questionStyle: filter,
                                focusedFacts: facts,
                              );
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    ChoiceChip(
                                      label: const Text('Math facts'),
                                      selected: filter == QuestionStyle.facts,
                                      onSelected:
                                          (_) => update(
                                            () => filter = QuestionStyle.facts,
                                          ),
                                    ),
                                    ChoiceChip(
                                      label: const Text('Missing numbers'),
                                      selected: filter != QuestionStyle.facts,
                                      onSelected:
                                          (_) => update(
                                            () =>
                                                filter = QuestionStyle.missing,
                                          ),
                                    ),
                                  ],
                                ),
                                gap(),
                                ParentProgress(
                                  key: ValueKey(filter),
                                  learner: profile.name,
                                  topicLabel: profile.topic.label,
                                  topic: profile.topic.name,
                                  length:
                                      filter == QuestionStyle.facts
                                          ? lengthLabel
                                          : '10 questions · At your pace',
                                  report: reportForName(profile.topic.name),
                                  reportFor: reportForName,
                                  rangeFor: (name) {
                                    final focus = Topic.values.byName(name);
                                    final (
                                      selectedRange,
                                      tables,
                                      numbers,
                                    ) = progressScope(focus);
                                    return scope(
                                      focus,
                                      selectedRange,
                                      tables,
                                      numbers,
                                    );
                                  },
                                  topics: {
                                    for (final focus in Topic.values)
                                      focus.name: focus.label,
                                  },
                                  onStart: () => launch(profile.topic.name),
                                  onStartTopic: launch,
                                  onReview: launch,
                                  allSessions: List.of(history),
                                ),
                              ],
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> content() {
    switch (screen) {
      case Screen.home:
        final last = history.lastOrNull;
        return [
          title(
            savedLearner && learner != 'Learner' ? learner : 'Math Practice',
          ),
          gap(24),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    topic.label,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(scope(topic, range, selectedTables, selectedNumbers)),
                  Text(lengthLabel),
                  gap(),
                  action('Start Practice', busy ? null : start),
                ],
              ),
            ),
          ),
          gap(12),
          OutlinedButton(
            onPressed: busy ? null : chooseMath,
            child: const Text('Practice Settings'),
          ),
          TextButton(
            onPressed: busy ? null : () => openProgress(),
            child: const Text('Progress'),
          ),
          if (last != null)
            Center(
              child: Text(
                'Last session: ${correctCount(last['attempts'] as List)} '
                'of ${(last['attempts'] as List).length} correct',
              ),
            ),
          gap(),
          TextButton(
            onPressed: busy ? null : () => openParent(),
            child: const Text('Parent Settings'),
          ),
          if (error != null) Text(error!),
        ];
      case Screen.change:
        final choice = draft!;
        final focus = choice.topic;
        final selectedRange = availableRange(focus, choice.rangeFor(focus));
        final tables = access.full ? choice.tablesFor(focus) : <int>{};
        final numbers = choice.numbersFor(focus);
        final paced = draftStyle != QuestionStyle.facts || choice.selfPaced;
        final duration = access.full && choice.tenMinutes ? 10 : 5;
        return [
          Text(
            'What do you want to practice?',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          gap(12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final option in Topic.values)
                ChoiceChip(
                  label: Text(option.label),
                  selected: focus == option,
                  onSelected:
                      busy
                          ? null
                          : (_) => setState(
                            () => draft = choice.copyWith(topic: option),
                          ),
                ),
            ],
          ),
          gap(20),
          for (final option in QuestionStyle.values)
            RadioListTile<QuestionStyle>(
              contentPadding: EdgeInsets.zero,
              title: Text(option.label),
              subtitle: Text(example(focus, option)),
              value: option,
              groupValue: draftStyle,
              onChanged:
                  busy
                      ? null
                      : (value) => setState(() {
                        draftStyle = value!;
                        if (value != QuestionStyle.facts) saveUsual = false;
                      }),
            ),
          gap(12),
          Text(
            '${scope(focus, selectedRange, tables, numbers)} · '
            '${paced ? '$defaultLength questions' : '$duration minutes'}',
          ),
          gap(8),
          action(
            'Start Practice',
            busy
                ? null
                : () => start(
                  override: choice,
                  questionStyle: draftStyle,
                  remember: saveUsual,
                ),
          ),
          TextButton(
            onPressed:
                busy
                    ? null
                    : () => setState(
                      () => showPracticeOptions = !showPracticeOptions,
                    ),
            child: Text(
              showPracticeOptions
                  ? 'Hide practice options'
                  : 'Practice options',
            ),
          ),
          if (showPracticeOptions) ...[
            DropdownButtonFormField<int>(
              isExpanded: true,
              key: ValueKey((
                focus,
                selectedRange,
                tables.isNotEmpty,
                numbers.isNotEmpty,
              )),
              value: tables.isEmpty && numbers.isEmpty ? selectedRange : -1,
              decoration: const InputDecoration(labelText: 'Number range'),
              items: [
                if (tables.isNotEmpty || numbers.isNotEmpty)
                  DropdownMenuItem(
                    value: -1,
                    child: Text(
                      numbers.isNotEmpty
                          ? 'Specific numbers'
                          : focus.tablesLabel(tables),
                    ),
                  ),
                for (var i = 0; i < focus.ranges.length; i++)
                  if (availableRange(focus, i) == i)
                    DropdownMenuItem(
                      value: i,
                      child: Text(
                        focus.ranges[i],
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
              ],
              onChanged:
                  busy
                      ? null
                      : (value) {
                        if (value == null || value == -1) return;
                        setState(() => draft = choice.withRange(value));
                      },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Choose Specific Numbers'),
              trailing: const Icon(Icons.chevron_right),
              onTap:
                  busy
                      ? null
                      : () async {
                        final selected = await pickPracticeNumbers(
                          context,
                          focus,
                          numbers,
                        );
                        if (mounted && selected != null) {
                          setState(() => draft = choice.withNumbers(selected));
                        }
                      },
            ),
            if (draftStyle == QuestionStyle.facts) ...[
              gap(),
              DropdownButtonFormField<int>(
                isExpanded: true,
                value:
                    choice.selfPaced
                        ? 0
                        : (access.full && choice.tenMinutes ? 10 : 5),
                decoration: const InputDecoration(labelText: 'Session length'),
                items: [
                  const DropdownMenuItem(
                    value: 0,
                    child: Text(
                      '10 questions · At your pace',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const DropdownMenuItem(
                    value: 5,
                    child: Text('5 minutes · Timed'),
                  ),
                  if (access.full)
                    const DropdownMenuItem(
                      value: 10,
                      child: Text('10 minutes · Timed'),
                    ),
                ],
                onChanged:
                    busy
                        ? null
                        : (value) => setState(
                          () =>
                              draft = choice.copyWith(
                                selfPaced: value == 0,
                                tenMinutes: value == 10,
                              ),
                        ),
              ),
              if (savedLearner)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Make this my usual practice'),
                  value: saveUsual,
                  onChanged:
                      busy
                          ? null
                          : (value) => setState(() => saveUsual = value),
                ),
            ],
            TextButton(
              onPressed: busy ? null : () => openParent(changing: savedLearner),
              child: const Text('Parent options'),
            ),
          ],
          AutoAdvanceSwitch(
            value: deviceSettings.autoAdvance,
            onChanged: busy ? null : setAutoAdvance,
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
        final reviewFacts = report.reviewExamples;
        final sessionChoice = currentLearner?.copyWith(
          topic: topic,
          ranges: {...?currentLearner?.ranges, topic.name: range},
          tables: {
            ...?currentLearner?.tables,
            topic.name: selectedTables.toList(),
          },
          numbers: {
            ...?currentLearner?.numbers,
            topic.name: selectedNumbers.toList(),
          },
        );
        return [
          title(
            partial
                ? (restoredSession
                    ? 'Practice recovered'
                    : 'Practice ended early')
                : 'Practice complete',
          ),
          Text('${topic.label} · ${style.label}'),
          gap(24),
          Text(
            '${correctCount(attempts)} of ${attempts.length} correct',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (remembered != null) ...[
            gap(12),
            Text(
              'You remembered $remembered after missing it on an earlier day.',
            ),
          ] else if (example != null) ...[
            gap(12),
            Text('You got ${example.key} right.'),
          ],
          gap(24),
          if (error != null) Text(error!),
          if (reviewFacts.isNotEmpty && sessionChoice != null) ...[
            Text('Practice again: ${reviewFacts.join(' and ')}'),
            gap(12),
            action(
              'Review ${reviewFacts.length} ${reviewFacts.length == 1 ? 'fact' : 'facts'}',
              busy
                  ? null
                  : () => start(
                    override: sessionChoice,
                    questionStyle: style,
                    focusedFacts: reviewFacts,
                  ),
            ),
            TextButton(
              onPressed: busy ? null : () => setState(backHome),
              child: const Text('Done'),
            ),
          ] else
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
        final target = reviewLength ?? defaultLength;
        final number = min(
          target,
          attempts.length + (feedback == null ? 1 : 0),
        );
        final progress =
            selfPaced
                ? attempts.length / target
                : activeTime.elapsedMilliseconds / length.inMilliseconds;
        final compact = MediaQuery.sizeOf(context).height < 720;
        final useX =
            style == QuestionStyle.missing && number >= xIntroductionQuestion;
        final blank = input.isNotEmpty ? input : (useX ? 'x' : '□');
        final equation = problem.equation(
          feedback == null ? blank : '${problem.answer}',
        );
        return [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selfPaced
                          ? 'Question $number of $target'
                          : 'Timed practice',
                    ),
                    gap(6),
                    LinearProgressIndicator(
                      value: progress.clamp(0.0, 1.0),
                      semanticsLabel: 'Session progress',
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Pause',
                onPressed: pause,
                icon: const Icon(Icons.pause),
              ),
            ],
          ),
          gap(compact ? 16 : 28),
          Semantics(
            liveRegion: true,
            label: equation.replaceAll('□', 'blank'),
            excludeSemantics: true,
            child: Text(
              equation,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.displaySmall,
            ),
          ),
          gap(8),
          Center(
            child: Semantics(
              liveRegion: true,
              child: Text(
                feedback ??
                    (useX
                        ? (number == xIntroductionQuestion
                            ? 'x is another way to show the missing number. Type its value.'
                            : 'What number is x?')
                        : 'Type the missing number.'),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          if (error != null) Text(error!),
          gap(compact ? 8 : 20),
          PracticeKeypad(
            maxKeySize: compact ? 60 : 76,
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
          gap(8),
          if (feedback != null && feedbackEnd == null)
            action('Next question', advance)
          else
            action(
              'Check answer',
              input.isEmpty || feedback != null ? null : submit,
            ),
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
          screen == Screen.change
              ? AppBar(
                title: const Text('Practice Settings'),
                leading: BackButton(
                  onPressed: busy ? null : () => setState(backHome),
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
