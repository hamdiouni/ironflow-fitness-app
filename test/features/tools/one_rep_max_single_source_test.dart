// P1-1 regression suite — one 1RM formula for the whole app.
//
// BEFORE (6653df1) there were three implementations:
//
//   strength_engine.dart:35-58          Epley, capped at 10   <- PR engine
//   workout_metrics.dart:111-159        Epley, capped at 10   (delegates, ok)
//   one_rep_max_calculator.dart:91-110  Brzycki <=10, mean of
//                                       Brzycki+Epley+Wathan >10 (uncapped)
//
// `WorkoutMetrics` had already been unified onto `E1rmEngine` in Wave 8.3. The
// Tools hub calculator was the remaining outlier, and it is the one that
// disagrees at EVERY rep count, not just above 10:
//
//   100 kg x 5   PR engine 116.7  tools hub 112.5  (-4.2)
//   100 kg x 8   PR engine 126.7  tools hub 124.1  (-2.6)
//   100 kg x 12  PR engine 133.3  tools hub 141.8  (+8.5, +8.5%)
//   100 kg x 20  PR engine 133.3  tools hub 181.0  (+47.7, +35.8%)
//
// Two surfaces both labelled "e1RM" / "ESTIMATED 1-REP MAX" told the user two
// different numbers with no way to know which was authoritative.
//
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/features/tools/one_rep_max_single_source_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:progression_tracker/features/tools/domain/calculators/one_rep_max_calculator.dart';
import 'package:progression_tracker/features/workout/domain/services/strength_engine.dart';
import 'package:progression_tracker/features/workout/domain/usecases/workout_metrics.dart';

double _round1(double v) => (v * 10).round() / 10.0;

void main() {
  group('P1-1 · the Tools hub agrees with the PR engine', () {
    // Every weight x rep combination a user can plausibly enter.
    const weights = [20.0, 60.0, 100.0, 142.5, 200.0];
    const reps = [1, 2, 3, 5, 8, 10, 11, 12, 15, 20, 25, 30];

    for (final w in weights) {
      for (final r in reps) {
        test('${w}kg x $r agrees', () {
          final tools = OneRepMaxCalculator.calculate(weight: w, reps: r);
          final engine = E1rmEngine.estimate(w, r);

          expect(
            tools.recommended1RM,
            _round1(engine),
            reason: 'the Tools hub and the PR engine must report the same '
                'estimated 1RM; before P1-1 these differed at every rep count',
          );
        });
      }
    }
  });

  group('P1-1 · the three entry points are now one formula', () {
    test('WorkoutMetrics delegates to E1rmEngine', () {
      for (final r in [1, 5, 10, 12, 20]) {
        expect(
          WorkoutMetrics.calculateEstimated1RM(100, r),
          E1rmEngine.estimate(100, r),
        );
      }
    });

    test('the 10-rep cap is applied everywhere above 10 reps', () {
      // A 20-rep set cannot estimate a bigger 1RM than a 10-rep set at the same
      // weight. The old tools formula grew without bound (181 kg at 20 reps).
      final at10 = OneRepMaxCalculator.calculate(weight: 100, reps: 10);
      final at20 = OneRepMaxCalculator.calculate(weight: 100, reps: 20);

      expect(at20.recommended1RM, at10.recommended1RM);
      expect(at20.recommended1RM, lessThan(150.0));
    });
  });

  group('P1-1 · the per-formula breakdown is preserved', () {
    test('Brzycki, Epley and Wathan are still reported separately', () {
      // The breakdown is the point of this calculator — it shows the spread
      // between formulas. Only "recommended" had to be unified.
      final result = OneRepMaxCalculator.calculate(weight: 100, reps: 5);

      expect(result.brzycki, closeTo(112.5, 0.1));
      expect(result.epley, closeTo(116.7, 0.1));
      expect(result.wathan, closeTo(116.6, 0.1));

      // And they genuinely differ, so the breakdown carries information.
      expect(
        (result.brzycki - result.epley).abs(),
        greaterThan(1.0),
        reason: 'if all three formulas agreed the breakdown would be pointless',
      );
    });

    test('the percentage table is built from the unified number', () {
      final result = OneRepMaxCalculator.calculate(weight: 100, reps: 5);
      final top = result.percentageTable.firstWhere((p) => p.percentage == 100);
      expect(top.weight, closeTo(result.recommended1RM, 0.1));
    });
  });

  group('P1-1 · edge cases behave as before', () {
    test('zero or negative weight returns zero, not NaN', () {
      for (final w in [0.0, -10.0]) {
        final r = OneRepMaxCalculator.calculate(weight: w, reps: 5);
        expect(r.recommended1RM, 0.0);
        expect(r.percentageTable, isEmpty);
      }
    });

    test('a 1-rep set is the lifted weight exactly', () {
      final r = OneRepMaxCalculator.calculate(weight: 140, reps: 1);
      expect(r.recommended1RM, 140.0);
      expect(r.brzycki, 140.0);
      expect(r.epley, 140.0);
      expect(r.wathan, 140.0);
    });

    test('reps are clamped to 1..30', () {
      expect(
        OneRepMaxCalculator.calculate(weight: 100, reps: 0).reps,
        1,
      );
      expect(
        OneRepMaxCalculator.calculate(weight: 100, reps: 99).reps,
        30,
      );
    });
  });
}
