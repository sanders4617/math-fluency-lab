import 'package:flutter_test/flutter_test.dart';
import 'package:math_fluency_lab/main.dart';
import 'package:math_fluency_lab/parent_progress.dart';

Map<String, dynamic> session(List<Map<String, dynamic>> attempts) => {
  'topic': 'multiplication',
  'attempts': attempts,
};

void main() {
  test('A later day is distinguished from a same-day correction', () {
    Map<String, dynamic> dated(int day, bool correct) => {
      ...session([
        {'prompt': '7 × 8', 'correct': correct},
      ]),
      'date': '2026-11-${day.toString().padLeft(2, '0')}T10:00:00',
    };
    final prior = [dated(28, false), dated(28, true)];
    final before = ProgressReport(
      prior,
      'multiplication',
      now: DateTime(2026, 11, 29),
    );
    expect(before.laterRecall, isEmpty);
    expect(before.reviewExamples, ['7 × 8']);
    final after = ProgressReport(
      [...prior, dated(29, true)],
      'multiplication',
      now: DateTime(2026, 11, 29),
    );
    expect(after.laterRecall, ['7 × 8']);
  });

  test('Review prioritizes repeated misses over slow and isolated misses', () {
    final history = [
      session([
        {'prompt': '2 × 2', 'correct': false},
        {'prompt': '3 × 2', 'correct': true, 'responseMs': 6200},
        {'prompt': '3 × 2', 'correct': true, 'responseMs': 6400},
        {'prompt': '4 × 2', 'correct': true},
      ]),
      session([
        {'prompt': '2 × 2', 'correct': false},
        {'prompt': '3 × 2', 'correct': true, 'responseMs': 6600},
        {'prompt': '4 × 2', 'correct': false},
        {'prompt': '9 × 9', 'correct': false},
      ]),
    ];
    final report = ProgressReport(
      history,
      'multiplication',
      includes: (fact) => Topic.multiplication.includes(fact, 0),
      poolSize: 20,
    );
    expect(report.review, ['2 × 2', '3 × 2', '4 × 2']);
    expect(report.practiced, 3);
    expect(report.quicker, isEmpty);
  });

  test('Every practice pool matches its scope and coverage denominator', () {
    for (final topic in Topic.values) {
      for (var range = 0; range < 3; range++) {
        final pool = topic.pool(range);
        expect(
          pool.map((entry) => entry.$1).toSet().length,
          topic.poolSize(range),
        );
        expect(pool.every((entry) => topic.includes(entry.$1, range)), isTrue);
      }
    }
  });
}
