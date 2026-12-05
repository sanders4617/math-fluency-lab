import 'package:flutter/material.dart';

class ProgressReport {
  ProgressReport(
    List<Map<String, dynamic>> history,
    String topic, {
    bool Function(String)? includes,
    this.poolSize,
    bool Function(Map<String, dynamic>)? includeSession,
    DateTime? now,
  }) : recent =
           history.reversed
               .where(
                 (entry) =>
                     entry['topic'] == topic &&
                     (includeSession?.call(entry) ?? true),
               )
               .take(3)
               .toList() {
    final byFact = <String, List<List<Map<String, dynamic>>>>{};
    final days = <String, Map<DateTime, List<bool>>>{};
    final today = _day(now ?? DateTime.now());
    for (final session in history.where(
      (entry) =>
          entry['topic'] == topic && (includeSession?.call(entry) ?? true),
    )) {
      final date = DateTime.tryParse(session['date'] as String? ?? '');
      final facts = <String, List<Map<String, dynamic>>>{};
      for (final raw in session['attempts'] as List) {
        final attempt = Map<String, dynamic>.from(raw as Map);
        final prompt = attempt['prompt'] as String;
        if (includes?.call(prompt) ?? true) {
          (facts[prompt] ??= []).add(attempt);
          if (date != null) {
            ((days[prompt] ??= {})[_day(date)] ??= []).add(
              attempt['correct'] == true,
            );
          }
        }
      }
      for (final entry in facts.entries) {
        (byFact[entry.key] ??= []).add(entry.value);
      }
    }
    hasHistory = byFact.isNotEmpty;
    practiced = byFact.length;
    final slow = <String, double>{};
    final recentMisses = <String>[];
    final due = <String>[];
    for (final entry in byFact.entries) {
      final sessions = entry.value;
      final latest = sessions
          .expand((items) => items)
          .toList()
          .reversed
          .take(3);
      final misses =
          latest.where((attempt) => attempt['correct'] == false).length;
      final timings = _correctTimes(latest.toList());
      final factDays = days[entry.key];
      if (factDays != null && factDays.isNotEmpty) {
        final ordered = factDays.keys.toList()..sort();
        final lastDay = ordered.last;
        final lastAnswers = factDays[lastDay]!;
        if (ordered.length >= 2 &&
            lastAnswers.first &&
            factDays[ordered[ordered.length - 2]]!.contains(false)) {
          laterRecall.add(entry.key);
        }
        if (lastDay.isBefore(today) && lastAnswers.contains(false)) {
          due.add(entry.key);
        }
      }
      if (latest.length >= 2 &&
          latest.every((item) => item['correct'] == true)) {
        familiar.add(entry.key);
      }
      if (misses >= 2) {
        review.add(entry.key);
        reasons[entry.key] = 'missed more than once';
      } else if (timings.length == 3 &&
          _median(timings) >= 5000 &&
          sessions.length >= 2) {
        slow[entry.key] = _median(timings);
        reasons[entry.key] = 'correct answers are still taking time';
      } else if (latest.first['correct'] == false) {
        recentMisses.add(entry.key);
        reasons[entry.key] = 'missed on the latest attempt';
      }
      if (sessions.length < 4) continue;
      final earlier =
          sessions
              .skip(sessions.length - 4)
              .take(2)
              .expand((items) => items)
              .toList();
      final newer =
          sessions.skip(sessions.length - 2).expand((items) => items).toList();
      final size =
          earlier.length < newer.length ? earlier.length : newer.length;
      if (size < 3) continue;
      hasComparison = true;
      final oldAccuracy =
          earlier.reversed.take(size).where((a) => a['correct'] == true).length;
      final newAccuracy =
          newer.reversed.take(size).where((a) => a['correct'] == true).length;
      final oldTimes = _correctTimes(earlier);
      final newTimes = _correctTimes(newer);
      if (oldTimes.length >= 3 &&
          newTimes.length >= 3 &&
          newAccuracy >= oldAccuracy &&
          _median(newTimes) <= 0.8 * _median(oldTimes)) {
        quicker.add(entry.key);
        evidence[entry.key] =
            '${_seconds(_median(oldTimes))} → ${_seconds(_median(newTimes))} on correct answers';
      } else if (newAccuracy > oldAccuracy) {
        consistent.add(entry.key);
        evidence[entry.key] =
            '$oldAccuracy of $size → $newAccuracy of $size correct';
      }
    }
    for (final fact in due) {
      if (!review.contains(fact)) {
        review.add(fact);
        reasons[fact] = 'due for another check after a miss on an earlier day';
      }
    }
    for (final fact in [
      ...slow.keys.toList()..sort((a, b) => slow[b]!.compareTo(slow[a]!)),
      ...recentMisses,
    ]) {
      if (!review.contains(fact)) review.add(fact);
    }
    for (final entry in byFact.entries) {
      counts[entry.key] = entry.value.fold(
        0,
        (count, attempts) => count + attempts.length,
      );
    }
  }

  final List<Map<String, dynamic>> recent;
  final quicker = <String>[], consistent = <String>[], review = <String>[];
  final reasons = <String, String>{}, evidence = <String, String>{};
  final counts = <String, int>{};
  final familiar = <String>{};
  final laterRecall = <String>[];
  final int? poolSize;
  late final int practiced;
  late final bool hasHistory;
  bool hasComparison = false;
  static DateTime _day(DateTime timestamp) {
    final local = timestamp.toLocal();
    return DateTime(local.year, local.month, local.day);
  }

  static List<int> _correctTimes(List<Map<String, dynamic>> attempts) => [
    for (final attempt in attempts)
      if (attempt['correct'] == true && attempt['responseMs'] is int)
        attempt['responseMs'] as int,
  ]..sort();

  static double _median(List<int> sorted) =>
      (sorted[(sorted.length - 1) ~/ 2] + sorted[sorted.length ~/ 2]) / 2;

  List<String> get reviewExamples => review.take(2).toList();
  String get nextPractice =>
      reviewExamples.isEmpty
          ? 'Continue with a mixed review.'
          : 'Includes ${reviewExamples.join(' and ')}.';

  static String _seconds(double milliseconds) =>
      '${(milliseconds / 1000).toStringAsFixed(1)} s';
}

class ParentProgress extends StatefulWidget {
  const ParentProgress({
    super.key,
    required this.learner,
    required this.topicLabel,
    required this.topic,
    required this.length,
    required this.report,
    required this.onStart,
    this.topics = const {},
    this.reportFor,
    this.rangeFor,
    this.onStartTopic,
    this.onReview,
    this.allSessions = const [],
  });

  final String learner, topicLabel, topic, length;
  final ProgressReport report;
  final VoidCallback onStart;
  final Map<String, String> topics;
  final ProgressReport Function(String)? reportFor;
  final String Function(String)? rangeFor;
  final ValueChanged<String>? onStartTopic;
  final void Function(String, List<String>)? onReview;
  final List<Map<String, dynamic>> allSessions;

  @override
  State<ParentProgress> createState() => _ParentProgressState();
}

class _ParentProgressState extends State<ParentProgress> {
  late String topic = widget.topic;
  int shown = 0;

  Widget heading(BuildContext context, String value) =>
      Text(value, style: Theme.of(context).textTheme.titleMedium);

  String historyLabel(
    BuildContext context,
    Map<String, dynamic> session, {
    bool showTopic = false,
  }) {
    final date = DateTime.tryParse(session['date'] as String? ?? '');
    final items = session['attempts'] as List;
    final correct = items.where((item) => item['correct'] == true).length;
    final other = session['topic'] as String? ?? '';
    final otherLabel =
        other.isEmpty || (!showTopic && other == topic)
            ? ''
            : ' · ${other[0].toUpperCase()}${other.substring(1)}';
    final partial = session['partial'] == true ? ' · Partial' : '';
    final style = switch (session['style']) {
      'algebra' => ' · Find x',
      'missing' => ' · Missing numbers',
      _ => '',
    };
    final focused = session['reviewLength'] is int ? ' · Focused review' : '';
    final dateLabel =
        date == null
            ? ''
            : MaterialLocalizations.of(context).formatShortDate(date);
    return '$dateLabel$otherLabel$style$focused$partial\n$correct of ${items.length} correct';
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.reportFor?.call(topic) ?? widget.report;
    final topicLabel = widget.topics[topic] ?? widget.topicLabel;
    final examples = report.reviewExamples;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.learner),
        if (widget.topics.isNotEmpty)
          DropdownButtonFormField<String>(
            value: topic,
            decoration: const InputDecoration(labelText: 'Practice topic'),
            items: [
              for (final item in widget.topics.entries)
                DropdownMenuItem(value: item.key, child: Text(item.value)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => topic = value);
            },
          )
        else
          Text(topicLabel),
        if (widget.rangeFor != null) Text(widget.rangeFor!(topic)),
        const SizedBox(height: 24),
        if (!report.hasHistory) ...[
          heading(context, 'No practice yet.'),
          const Text('After the first session, you’ll see how it went here.'),
        ] else if (report.quicker.isNotEmpty ||
            report.consistent.isNotEmpty) ...[
          if (report.quicker.isNotEmpty) ...[
            heading(context, 'Getting quicker'),
            Text(report.quicker.take(2).join(' and ')),
            const Text('Answered correctly and faster across recent sessions.'),
            for (final fact in report.quicker.take(2))
              Text('$fact: ${report.evidence[fact]}'),
          ],
          if (report.consistent.isNotEmpty && report.quicker.length < 2) ...[
            if (report.quicker.isNotEmpty) const SizedBox(height: 16),
            heading(context, 'Getting more consistent'),
            Text(
              report.consistent.take(2 - report.quicker.length).join(' and '),
            ),
            const Text('Answered correctly more often across recent sessions.'),
            for (final fact in report.consistent.take(
              2 - report.quicker.length,
            ))
              Text('$fact: ${report.evidence[fact]}'),
          ],
        ] else if (report.laterRecall.isNotEmpty) ...[
          heading(context, 'Remembered on a later day'),
          for (final fact in report.laterRecall.take(2))
            Text(
              '$fact: missed on an earlier day, then correct on the first try.',
            ),
        ] else ...[
          heading(
            context,
            report.hasComparison
                ? 'No clear change yet.'
                : 'Still getting a picture.',
          ),
        ],
        if (report.hasHistory &&
            report.quicker.isEmpty &&
            report.consistent.isEmpty &&
            report.laterRecall.isEmpty &&
            report.recent.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            '${historyLabel(context, report.recent.first).split('\n').last}'
            ' in the latest session.',
          ),
        ],
        if (examples.isNotEmpty) ...[
          const SizedBox(height: 24),
          heading(context, 'Still practicing'),
          Text(examples.join(' and ')),
          for (final fact in examples) Text('$fact: ${report.reasons[fact]}.'),
        ],
        const SizedBox(height: 24),
        heading(context, 'Next practice'),
        Text('$topicLabel · ${widget.length}'),
        Text(report.nextPractice),
        const SizedBox(height: 12),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          onPressed:
              widget.onStartTopic == null
                  ? widget.onStart
                  : () => widget.onStartTopic!(topic),
          child: const Text('Start Recommended Practice'),
        ),
        if (examples.isNotEmpty && widget.onReview != null) ...[
          OutlinedButton(
            onPressed: () => widget.onReview!(topic, examples),
            child: const Text('Review These Facts'),
          ),
          Text('${examples.length + 4} questions · At your pace'),
        ],
        if (report.hasHistory && report.poolSize != null) ...[
          const SizedBox(height: 20),
          Text(
            report.poolSize! > 200
                ? 'Practiced ${report.practiced} different facts in this range.'
                : 'Practiced ${report.practiced} of ${report.poolSize} facts in this range.',
          ),
        ],
        if (report.recent.isNotEmpty || widget.allSessions.isNotEmpty) ...[
          const SizedBox(height: 24),
          heading(context, shown > 0 ? 'All Sessions' : 'Recent practice'),
          for (final session
              in shown > 0
                  ? widget.allSessions.reversed.take(shown)
                  : report.recent)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(historyLabel(context, session, showTopic: shown > 0)),
            ),
          if (widget.allSessions.isNotEmpty)
            TextButton(
              onPressed: () => setState(() => shown = shown == 0 ? 20 : 0),
              child: Text(
                shown == 0 ? 'See All Sessions' : 'Show Recent Practice',
              ),
            ),
          if (shown > 0 && shown < widget.allSessions.length)
            TextButton(
              onPressed: () => setState(() => shown += 20),
              child: const Text('Show More Sessions'),
            ),
        ],
      ],
    );
  }
}
