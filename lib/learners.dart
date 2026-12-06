import 'package:flutter/material.dart';

enum Topic {
  addition('Addition', 'Answers up to 10'),
  subtraction('Subtraction', 'Starting numbers up to 10'),
  multiplication('Multiplication', '2s through 5s'),
  division('Division', 'Divide by 2–5');

  const Topic(this.label, this.starterRange);
  final String label, starterRange;
  bool get supportsTableSelection => this == multiplication || this == division;
  String tablesLabel(Set<int> tables) {
    final sorted = tables.toList()..sort();
    return 'Tables: ${sorted.join(', ')}';
  }

  int get minimumNumber => this == division ? 1 : 0;
  int get maximumNumber => supportsTableSelection ? 12 : 20;

  Set<int> validNumbers(Iterable<int> numbers) =>
      numbers
          .where((number) => number >= minimumNumber && number <= maximumNumber)
          .toSet();

  String get numberPickerHelp => switch (this) {
    addition => 'Pick the numbers to add together.',
    subtraction => 'Pick the numbers to subtract from one another.',
    multiplication => 'Pick the numbers to multiply together.',
    division =>
      'Pick the divisors and answers. The app makes the starting numbers.',
  };

  List<String> get ranges => switch (this) {
    addition => [starterRange, 'Answers up to 20', 'Answers up to 100'],
    subtraction => [
      starterRange,
      'Starting numbers up to 20',
      'Starting numbers up to 100',
    ],
    multiplication => [starterRange, '2s through 10s', '2s through 12s'],
    division => [starterRange, 'Divide by 2–10', 'Divide by 2–12'],
  };
}

class Learner {
  const Learner({
    required this.id,
    required this.name,
    required this.startingTopic,
    required this.topic,
    this.selfPaced = false,
    this.tenMinutes = false,
    this.ranges = const {},
    this.tables = const {},
    this.numbers = const {},
    this.history = const [],
  });

  final String id, name;
  final Topic startingTopic, topic;
  final bool selfPaced;
  final bool tenMinutes;
  final Map<String, int> ranges;
  final Map<String, List<int>> tables, numbers;
  Set<int> numbersFor(Topic focus) =>
      focus.validNumbers(numbers[focus.name] ?? []);

  Learner withNumbers(Set<int> selected) => copyWith(
    numbers: {...numbers, topic.name: selected.toList()..sort()},
    tables: {...tables}..remove(topic.name),
  );

  Learner withRange(int range) => copyWith(
    ranges: {...ranges, topic.name: range},
    numbers: {...numbers}..remove(topic.name),
    tables: {...tables}..remove(topic.name),
  );
  Set<int> tablesFor(Topic focus) =>
      (tables[focus.name] ?? [])
          .where((table) => table >= 2 && table <= 12)
          .toSet();
  int rangeFor(Topic focus) => (ranges[focus.name] ?? 0).clamp(0, 2);
  final List<Map<String, dynamic>> history;

  factory Learner.fromJson(Map<String, dynamic> json) {
    final topic = Topic.values.byName(json['topic'] as String);
    return Learner(
      id: json['id'] as String? ?? 'first',
      name: (json['name'] ?? json['learner']) as String,
      startingTopic:
          json['startingTopic'] == null
              ? topic
              : Topic.values.byName(json['startingTopic'] as String),
      topic: topic,
      selfPaced: json['selfPaced'] as bool,
      tenMinutes: json['tenMinutes'] == true,
      ranges: Map<String, int>.from(json['ranges'] as Map? ?? {}),
      tables: (json['tables'] as Map<String, dynamic>? ?? {}).map(
        (key, value) => MapEntry(key, (value as List).cast<int>()),
      ),
      numbers: (json['numbers'] as Map<String, dynamic>? ?? {}).map(
        (key, value) => MapEntry(key, (value as List).cast<int>()),
      ),
      history: (json['history'] as List).cast<Map<String, dynamic>>(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'startingTopic': startingTopic.name,
    'topic': topic.name,
    'selfPaced': selfPaced,
    'tenMinutes': tenMinutes,
    'ranges': ranges,
    'tables': tables,
    'numbers': numbers,
    'history': history,
  };

  Learner copyWith({
    String? name,
    Topic? topic,
    bool? selfPaced,
    bool? tenMinutes,
    Map<String, int>? ranges,
    Map<String, List<int>>? tables,
    Map<String, List<int>>? numbers,
    List<Map<String, dynamic>>? history,
  }) => Learner(
    id: id,
    name: name ?? this.name,
    startingTopic: startingTopic,
    topic: topic ?? this.topic,
    selfPaced: selfPaced ?? this.selfPaced,
    tenMinutes: tenMinutes ?? this.tenMinutes,
    ranges: ranges ?? this.ranges,
    tables: tables ?? this.tables,
    numbers: numbers ?? this.numbers,
    history: history ?? this.history,
  );
}

String numbersLabel(Set<int> numbers) =>
    'Numbers: ${(numbers.toList()..sort()).join(', ')}';

Future<Set<int>?> pickPracticeNumbers(
  BuildContext context,
  Topic topic,
  Set<int> current,
) {
  final chosen = {...current};
  return showDialog<Set<int>>(
    context: context,
    builder:
        (context) => StatefulBuilder(
          builder:
              (context, update) => AlertDialog(
                title: const Text('Choose Specific Numbers'),
                content: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(topic.numberPickerHelp),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (
                            var number = topic.minimumNumber;
                            number <= topic.maximumNumber;
                            number++
                          )
                            FilterChip(
                              label: Text('$number'),
                              selected: chosen.contains(number),
                              onSelected:
                                  (selected) => update(() {
                                    if (selected) {
                                      chosen.add(number);
                                    } else {
                                      chosen.remove(number);
                                    }
                                  }),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed:
                        chosen.isEmpty
                            ? null
                            : () => Navigator.pop(context, chosen),
                    child: const Text('Use numbers'),
                  ),
                ],
              ),
        ),
  );
}

typedef SaveLearners = Future<void> Function(List<Learner>, String?);

class LearnersPanel extends StatefulWidget {
  const LearnersPanel({
    super.key,
    required this.learners,
    required this.activeId,
    required this.save,
    this.addOnOpen = false,
  });
  final List<Learner> Function() learners;
  final String? Function() activeId;
  final SaveLearners save;
  final bool addOnOpen;

  @override
  State<LearnersPanel> createState() => _LearnersPanelState();
}

class _LearnersPanelState extends State<LearnersPanel> {
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    if (widget.addOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) edit();
      });
    }
  }

  Future<void> select(Learner learner) async {
    if (busy || learner.id == widget.activeId()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.save(widget.learners(), learner.id);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Couldn’t switch learners. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([Learner? learner]) async {
    await showDialog<void>(
      context: context,
      builder:
          (_) => _LearnerEditor(
            learner: learner,
            current: widget.learners,
            onSave: (name, topic) async {
              final current = widget.learners();
              if (learner == null) {
                final added = Learner(
                  id: DateTime.now().microsecondsSinceEpoch.toString(),
                  name: name,
                  startingTopic: topic,
                  topic: topic,
                );
                await widget.save([...current, added], added.id);
              } else {
                await widget.save([
                  for (final item in current)
                    item.id == learner.id ? item.copyWith(name: name) : item,
                ], widget.activeId());
              }
            },
          ),
    );
    if (mounted) setState(() {});
  }

  Future<void> delete(Learner learner) async {
    final remaining =
        widget.learners().where((item) => item.id != learner.id).toList();
    final active =
        widget.activeId() == learner.id
            ? (remaining.isEmpty ? null : remaining.first.id)
            : widget.activeId();
    await showDialog<void>(
      context: context,
      builder:
          (_) => SaveConfirmation(
            title: 'Delete ${learner.name}?',
            message:
                '${learner.name}’s profile, practice history, and practice defaults will be removed from this device.'
                '${remaining.isEmpty ? '\n\nYou’ll need to add a learner before starting practice.' : ''}',
            action: 'Delete Learner',
            failure: 'Couldn’t delete this learner. Try again.',
            save: () => widget.save(remaining, active),
          ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final learners = widget.learners();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (learners.isEmpty) const Text('No learners yet.'),
        for (final learner in learners) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(learner.name),
            subtitle:
                learner.id == widget.activeId() ? const Text('Active') : null,
            selected: learner.id == widget.activeId(),
            onTap: busy ? null : () => select(learner),
            trailing: PopupMenuButton<String>(
              tooltip: 'More options for ${learner.name}',
              enabled: !busy,
              onSelected:
                  (value) =>
                      value == 'Rename' ? edit(learner) : delete(learner),
              itemBuilder:
                  (_) => [
                    const PopupMenuItem(value: 'Rename', child: Text('Rename')),
                    PopupMenuItem(
                      value: 'Delete',
                      child: Text(
                        'Delete',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
            ),
          ),
          if (learner != learners.last) const Divider(height: 1),
        ],
        if (error != null) Semantics(liveRegion: true, child: Text(error!)),
        const SizedBox(height: 24),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          onPressed: busy ? null : () => edit(),
          child: const Text('Add Learner'),
        ),
      ],
    );
  }
}

class _LearnerEditor extends StatefulWidget {
  const _LearnerEditor({
    this.learner,
    required this.current,
    required this.onSave,
  });
  final Learner? learner;
  final List<Learner> Function() current;
  final Future<void> Function(String, Topic) onSave;

  @override
  State<_LearnerEditor> createState() => _LearnerEditorState();
}

class _LearnerEditorState extends State<_LearnerEditor> {
  late final name = TextEditingController(text: widget.learner?.name);
  Topic focus = Topic.addition;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  String get fallback {
    final names =
        widget.current().map((item) => item.name.toLowerCase()).toSet();
    var label = 'Learner';
    for (var i = 2; names.contains(label.toLowerCase()); i++) {
      label = 'Learner $i';
    }
    return label;
  }

  Future<void> save() async {
    final entered = name.text.trim();
    if (entered.isEmpty && widget.learner != null) {
      setState(() => error = 'Enter a name or nickname.');
      return;
    }
    if (widget.current().any(
      (item) =>
          item.id != widget.learner?.id &&
          item.name.toLowerCase() == entered.toLowerCase(),
    )) {
      setState(
        () => error = 'That name is already in use. Try a different nickname.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onSave(entered.isEmpty ? fallback : entered, focus);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Couldn’t save this learner. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final adding = widget.learner == null;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text(adding ? 'Add learner' : 'Rename learner'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: name,
                enabled: !busy,
                autofocus: true,
                maxLength: 28,
                decoration: InputDecoration(
                  labelText: 'Name or nickname',
                  hintText: adding ? fallback : null,
                ),
              ),
              if (adding)
                DropdownButtonFormField<Topic>(
                  value: focus,
                  decoration: const InputDecoration(labelText: 'Start with'),
                  items:
                      Topic.values
                          .map(
                            (topic) => DropdownMenuItem(
                              value: topic,
                              child: Text(topic.label),
                            ),
                          )
                          .toList(),
                  onChanged:
                      busy ? null : (value) => setState(() => focus = value!),
                ),
              if (error != null)
                Semantics(liveRegion: true, child: Text(error!)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: busy ? null : save,
            child: Text(adding ? 'Add Learner' : 'Save'),
          ),
        ],
      ),
    );
  }
}

class PracticeDefaultsPanel extends StatefulWidget {
  const PracticeDefaultsPanel({
    super.key,
    required this.learner,
    required this.save,
    required this.onAddLearner,
    this.fullAccess,
    this.onUpgrade,
    this.temporary = false,
    this.onStart,
    this.onReset,
    this.showReset,
  });
  final Learner? Function() learner;
  final Future<void> Function(Learner) save;
  final VoidCallback onAddLearner;
  final bool Function()? fullAccess;
  final VoidCallback? onUpgrade;
  final bool temporary;
  final VoidCallback? onStart, onReset;
  final bool Function()? showReset;

  @override
  State<PracticeDefaultsPanel> createState() => _PracticeDefaultsPanelState();
}

class _PracticeDefaultsPanelState extends State<PracticeDefaultsPanel> {
  bool busy = false;
  String? status;

  Future<void> choose<T>(
    String title,
    Map<T, String> options,
    T selected,
    Learner Function(T) change, {
    Set<T> locked = const {},
  }) async {
    if (busy) return;
    final value = await showDialog<T>(
      context: context,
      builder:
          (context) => SimpleDialog(
            title: Text(title),
            children: [
              for (final item in options.entries)
                ListTile(
                  title: Text(item.value),
                  selected: item.key == selected,
                  trailing:
                      locked.contains(item.key)
                          ? const Icon(
                            Icons.lock_outline,
                            semanticLabel: 'Requires Full Access',
                          )
                          : item.key == selected
                          ? const Icon(Icons.check)
                          : null,
                  onTap: () {
                    if (locked.contains(item.key)) {
                      Navigator.pop(context);
                      widget.onUpgrade?.call();
                    } else {
                      Navigator.pop(context, item.key);
                    }
                  },
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          ),
    );
    if (!mounted || value == null || value == selected) return;
    await saveChoice(change(value));
  }

  Future<void> saveChoice(Learner next) async {
    setState(() {
      busy = true;
      status = null;
    });
    try {
      await widget.save(next);
    } catch (_) {
      if (mounted) {
        setState(() => status = 'Couldn’t save this change. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<Learner?> chooseTables(Learner learner) async {
    final chosen = learner.tablesFor(learner.topic);
    final selection = await showDialog<List<int>>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, update) => AlertDialog(
                  title: const Text('Choose Tables'),
                  content: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var table = 2; table <= 12; table++)
                          FilterChip(
                            label: Text('$table'),
                            selected: chosen.contains(table),
                            onSelected:
                                (selected) => update(() {
                                  if (selected) {
                                    chosen.add(table);
                                  } else {
                                    chosen.remove(table);
                                  }
                                }),
                          ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed:
                          chosen.isEmpty
                              ? null
                              : () => Navigator.pop(
                                context,
                                chosen.toList()..sort(),
                              ),
                      child: const Text('Use tables'),
                    ),
                  ],
                ),
          ),
    );
    if (selection == null) return null;
    return learner.copyWith(
      tables: {...learner.tables, learner.topic.name: selection},
      numbers: {...learner.numbers}..remove(learner.topic.name),
    );
  }

  Future<void> reset(Learner learner) async {
    final restored = await showDialog<bool>(
      context: context,
      builder:
          (_) => SaveConfirmation(
            title: 'Reset ${learner.name}’s practice defaults?',
            message:
                'Focus: ${learner.startingTopic.label}\nRange: ${learner.startingTopic.starterRange}'
                '\nLength: 5 minutes\n\nPractice history will be kept.',
            action: 'Reset Defaults',
            failure: 'Couldn’t reset defaults. Try again.',
            save:
                () => widget.save(
                  learner.copyWith(
                    topic: learner.startingTopic,
                    selfPaced: false,
                    tenMinutes: false,
                    ranges: {},
                    tables: {},
                    numbers: {},
                  ),
                ),
          ),
    );
    if (mounted && restored == true) {
      setState(() => status = 'Recommended defaults restored.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final learner = widget.learner();
    if (learner == null) {
      return Column(
        children: [
          const Text('Add a learner to set practice defaults.'),
          TextButton(
            onPressed: widget.onAddLearner,
            child: const Text('Add Learner'),
          ),
        ],
      );
    }
    final full = widget.fullAccess?.call() ?? false;
    final canOfferPaid = widget.onUpgrade != null;
    final requestedRange = learner.rangeFor(learner.topic);
    final range =
        full || learner.topic.supportsTableSelection || requestedRange < 2
            ? requestedRange
            : 1;
    final tables = full ? learner.tablesFor(learner.topic) : <int>{};
    final numbers = learner.numbersFor(learner.topic);
    final minutes =
        learner.selfPaced
            ? 0
            : full && learner.tenMinutes
            ? 10
            : 5;
    final lengths = {
      5: '5 minutes',
      0: 'At your pace',
      if (full || canOfferPaid) 10: '10 minutes',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.temporary
              ? '${learner.name} · This session only'
              : learner.name,
        ),
        const SizedBox(height: 24),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Focus'),
          subtitle: Text(learner.topic.label),
          trailing: const Icon(Icons.chevron_right),
          enabled: !busy,
          onTap:
              () => choose(
                'Focus',
                {for (final topic in Topic.values) topic: topic.label},
                learner.topic,
                (topic) => learner.copyWith(topic: topic),
              ),
        ),
        const Divider(height: 1),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Range'),
          subtitle: Text(
            numbers.isNotEmpty
                ? numbersLabel(numbers)
                : tables.isEmpty
                ? learner.topic.ranges[range]
                : 'Custom tables',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap:
              busy
                  ? null
                  : () => choose<int>(
                    'Range',
                    {
                      for (var i = 0; i < learner.topic.ranges.length; i++)
                        if (i < 2 ||
                            learner.topic.supportsTableSelection ||
                            full ||
                            canOfferPaid)
                          i: learner.topic.ranges[i],
                    },
                    tables.isEmpty && numbers.isEmpty ? range : -1,
                    learner.withRange,
                    locked:
                        full || learner.topic.supportsTableSelection
                            ? const {}
                            : const {2},
                  ),
        ),
        const Divider(height: 1),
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
                      learner.topic,
                      numbers,
                    );
                    if (mounted && selected != null) {
                      await saveChoice(learner.withNumbers(selected));
                    }
                  },
        ),
        if (learner.topic.supportsTableSelection && (full || canOfferPaid)) ...[
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Choose Tables'),
            subtitle: Text(
              full
                  ? (tables.isEmpty
                      ? 'Pick specific tables'
                      : learner.topic.tablesLabel(tables))
                  : 'Requires Full Access',
            ),
            trailing: Icon(full ? Icons.chevron_right : Icons.lock_outline),
            enabled: !busy,
            onTap:
                busy
                    ? null
                    : () async {
                      if (!full) {
                        widget.onUpgrade?.call();
                        return;
                      }
                      final selected = await chooseTables(learner);
                      if (mounted && selected != null) {
                        await saveChoice(selected);
                      }
                    },
          ),
        ],
        const Divider(height: 1),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Length'),
          subtitle: Text(lengths[minutes]!),
          trailing: const Icon(Icons.chevron_right),
          enabled: !busy,
          onTap:
              () => choose(
                'Length',
                lengths,
                minutes,
                (value) => learner.copyWith(
                  selfPaced: value == 0,
                  tenMinutes: value == 10,
                ),
                locked: full ? const {} : const {10},
              ),
        ),
        const SizedBox(height: 12),
        if (widget.temporary)
          FilledButton(
            onPressed: busy ? null : widget.onStart,
            child: const Text('Start Practice'),
          )
        else
          Text('Applies to ${learner.name}’s future sessions.'),
        if (widget.showReset?.call() ??
            (learner.topic != learner.startingTopic ||
                learner.selfPaced ||
                learner.tenMinutes ||
                learner.ranges.values.any((value) => value != 0) ||
                learner.tables.isNotEmpty ||
                learner.numbers.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: TextButton(
              onPressed:
                  busy
                      ? null
                      : widget.temporary
                      ? () => setState(() => widget.onReset?.call())
                      : () => reset(learner),
              child: Text(
                widget.temporary
                    ? 'Reset to Today’s Recommendation'
                    : 'Reset to Recommended',
              ),
            ),
          ),
        if (status != null) Semantics(liveRegion: true, child: Text(status!)),
      ],
    );
  }
}

class SaveConfirmation extends StatefulWidget {
  const SaveConfirmation({
    super.key,
    required this.title,
    required this.message,
    required this.action,
    required this.failure,
    required this.save,
  });
  final String title, message, action, failure;
  final Future<void> Function() save;

  @override
  State<SaveConfirmation> createState() => _SaveDialogState();
}

class _SaveDialogState extends State<SaveConfirmation> {
  bool busy = false, failed = false;

  Future<void> confirm() async {
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await widget.save();
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Text(
          failed ? '${widget.message}\n\n${widget.failure}' : widget.message,
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: busy ? null : confirm,
          child: Text(failed ? 'Try Again' : widget.action),
        ),
      ],
    ),
  );
}
