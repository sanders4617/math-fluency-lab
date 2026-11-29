import 'package:flutter/material.dart';

class ProgressReport {
  ProgressReport(
    List<Map<String, dynamic>> history,
    String topic, {
    bool Function(String)? includes,
  }) : recent = history.reversed.take(3).toList() {
    final byFact = <String, List<List<Map<String, dynamic>>>>{};
    for (final session in history.where((entry) => entry['topic'] == topic)) {
      final facts = <String, List<Map<String, dynamic>>>{};
      for (final raw in session['attempts'] as List) {
        final attempt = Map<String, dynamic>.from(raw as Map);
        final prompt = attempt['prompt'] as String;
        if (includes?.call(prompt) ?? true) {
          (facts[prompt] ??= []).add(attempt);
        }
      }
      for (final entry in facts.entries) {
        (byFact[entry.key] ??= []).add(entry.value);
      }
    }
    hasHistory = history.isNotEmpty;
    for (final entry in byFact.entries) {
      final sessions = entry.value;
      final latest = sessions
          .expand((items) => items)
          .toList()
          .reversed
          .take(3);
      if (latest.where((attempt) => attempt['correct'] == false).length >= 2) {
        review.add(entry.key);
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
      } else if (newAccuracy > oldAccuracy) {
        consistent.add(entry.key);
      }
    }
  }

  final List<Map<String, dynamic>> recent;
  final quicker = <String>[], consistent = <String>[], review = <String>[];
  late final bool hasHistory;
  bool hasComparison = false;

  static List<int> _correctTimes(List<Map<String, dynamic>> attempts) => [
    for (final attempt in attempts)
      if (attempt['correct'] == true && attempt['responseMs'] is int)
        attempt['responseMs'] as int,
  ]..sort();

  static double _median(List<int> sorted) =>
      (sorted[(sorted.length - 1) ~/ 2] + sorted[sorted.length ~/ 2]) / 2;

  List<String> get reviewExamples => review.take(2).toList();
}

class ParentProgress extends StatelessWidget {
  const ParentProgress({
    super.key,
    required this.learner,
    required this.topicLabel,
    required this.topic,
    required this.length,
    required this.report,
    required this.onStart,
  });

  final String learner, topicLabel, topic, length;
  final ProgressReport report;
  final VoidCallback onStart;

  Widget heading(BuildContext context, String value) =>
      Text(value, style: Theme.of(context).textTheme.titleMedium);

  String historyLabel(BuildContext context, Map<String, dynamic> session) {
    final date = DateTime.tryParse(session['date'] as String? ?? '');
    final items = session['attempts'] as List;
    final correct = items.where((item) => item['correct'] == true).length;
    final other = session['topic'] as String? ?? '';
    final otherLabel =
        other.isEmpty || other == topic
            ? ''
            : ' · ${other[0].toUpperCase()}${other.substring(1)}';
    final partial = session['partial'] == true ? ' · Partial' : '';
    final dateLabel =
        date == null
            ? ''
            : MaterialLocalizations.of(context).formatShortDate(date);
    return '$dateLabel$otherLabel$partial\n$correct of ${items.length} correct';
  }

  @override
  Widget build(BuildContext context) {
    final examples = report.reviewExamples;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('$learner · $topicLabel'),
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
          ],
          if (report.consistent.isNotEmpty && report.quicker.length < 2) ...[
            if (report.quicker.isNotEmpty) const SizedBox(height: 16),
            heading(context, 'Getting more consistent'),
            Text(
              report.consistent.take(2 - report.quicker.length).join(' and '),
            ),
            const Text('Answered correctly more often across recent sessions.'),
          ],
        ] else ...[
          heading(
            context,
            report.hasComparison
                ? 'No clear change yet.'
                : 'Still getting a picture.',
          ),
        ],
        if (examples.isNotEmpty) ...[
          const SizedBox(height: 24),
          heading(context, 'Still practicing'),
          Text(examples.join(' and ')),
          const Text('Answers have been less consistent.'),
        ],
        const SizedBox(height: 24),
        heading(context, 'Next practice'),
        Text('$topicLabel · $length'),
        Text(
          examples.isEmpty
              ? 'Continue with a mixed review.'
              : 'Includes ${examples.join(' and ')}.',
        ),
        const SizedBox(height: 12),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          onPressed: onStart,
          child: const Text('Start Recommended Practice'),
        ),
        if (report.recent.isNotEmpty) ...[
          const SizedBox(height: 24),
          heading(context, 'Recent practice'),
          for (final session in report.recent)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(historyLabel(context, session)),
            ),
        ],
      ],
    );
  }
}
