import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:math_fluency_lab/main.dart';

void main() {
  test('Starter problems have valid whole-number answers', () {
    for (final topic in Topic.values) {
      final random = Random(45);
      for (var i = 0; i < 100; i++) {
        final (prompt, answer) = topic.problem(random);
        final [left, operator, right] = prompt.split(' ');
        final a = int.parse(left);
        final b = int.parse(right);
        switch (operator) {
          case '+':
            expect(a + b, answer);
            expect(answer, inInclusiveRange(0, 10));
          case '−':
            expect(a - b, answer);
            expect(a, inInclusiveRange(0, 10));
          case '×':
            expect(a * b, answer);
            expect(a, inInclusiveRange(2, 5));
          case '÷':
            expect(b, inInclusiveRange(2, 5));
            expect(a, b * answer);
          default:
            fail('Unrecognized problem: $prompt');
        }
      }
    }
  });
}
