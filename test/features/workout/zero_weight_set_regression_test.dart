// P0-4 regression suite — "a 0 kg set must never be recorded on a loaded
// exercise, and must never feed analytics."
//
// These tests are written to FAIL on the audit commit (6653df1) and PASS after
// the fix. On the audit commit:
//   * ActiveExerciseCard initialised `_weightController` to the string '0';
//   * Validators.isValidWeight accepted `>= 0`, and _handleLogSet used it;
//   * MuscleRecoveryCalculator counted every non-warmup set regardless of load;
// so an untouched card produced a persisted 0 kg working set that then
// inflated recovery volume.
//
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// It was written without a Flutter SDK, so its before-fix behaviour is
// argued from the pre-remediation source at 6653df1 rather than observed
// failing; the assertions themselves now run. To run it alone:
//   flutter test test/features/workout/zero_weight_set_regression_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:progression_tracker/features/body/domain/entities/muscle_region.dart';
import 'package:progression_tracker/features/workout/domain/entities/set_entry.dart';
import 'package:progression_tracker/core/theme/app_theme_tokens.dart';
import 'package:progression_tracker/core/utils/validators.dart';
import 'package:progression_tracker/features/body/domain/services/muscle_recovery_calculator.dart';
import 'package:progression_tracker/features/workout/domain/entities/entities.dart';
import 'package:progression_tracker/features/workout/domain/entities/exercise_definition.dart';
import 'package:progression_tracker/features/workout/domain/services/exercise_catalog.dart';
import 'package:progression_tracker/features/workout/domain/usecases/workout_metrics.dart';
import 'package:progression_tracker/features/workout/presentation/widgets/active_workout/active_exercise_card.dart';

void main() {
  group('P0-4 · Validators', () {
    test('isValidWeight still accepts 0 (bodyweight storage predicate)', () {
      expect(Validators.isValidWeight(0), isTrue);
    });

    test('isValidLoadedWeight rejects 0 and negatives', () {
      expect(Validators.isValidLoadedWeight(0), isFalse);
      expect(Validators.isValidLoadedWeight(-5), isFalse);
      expect(Validators.isValidLoadedWeight(double.nan), isFalse);
      expect(Validators.isValidLoadedWeight(double.infinity), isFalse);
    });

    test('isValidLoadedWeight accepts a real load', () {
      expect(Validators.isValidLoadedWeight(0.5), isTrue);
      expect(Validators.isValidLoadedWeight(80), isTrue);
    });
  });

  group('P0-4 · WorkoutMetrics read-side protection', () {
    SetEntry set({required double weight, SetType type = SetType.normal}) =>
        SetEntry.create(reps: 8, weight: weight, type: type);

    test('a 0 kg working set is NOT countable on a loaded exercise', () {
      expect(
        WorkoutMetrics.isCountableWorkingSet(
          set(weight: 0),
          isBodyweight: false,
        ),
        isFalse,
        reason: 'a loadless set on a loaded exercise is bad data (P0-4)',
      );
    });

    test('a 0 kg working set IS countable on a bodyweight exercise', () {
      expect(
        WorkoutMetrics.isCountableWorkingSet(
          set(weight: 0),
          isBodyweight: true,
        ),
        isTrue,
        reason: 'bodyweight exercises legitimately log 0 kg',
      );
    });

    test('a loaded working set is countable', () {
      expect(
        WorkoutMetrics.isCountableWorkingSet(
          set(weight: 80),
          isBodyweight: false,
        ),
        isTrue,
      );
    });

    test('warmups are never countable, even when loaded', () {
      expect(
        WorkoutMetrics.isCountableWorkingSet(
          set(weight: 40, type: SetType.warmup),
          isBodyweight: false,
        ),
        isFalse,
      );
    });

    test('isValidWorkingSet keeps accepting 0 for back-compat', () {
      // The legacy predicate has no exercise context, so it must not start
      // rejecting stored records — that would be a data-breaking change.
      expect(WorkoutMetrics.isValidWorkingSet(set(weight: 0)), isTrue);
    });

    test('countableSetsForExercise filters a barbell exercise with a 0 kg set',
        () {
      final exercise = Exercise(
        id: 'ex-1',
        name: 'Barbell Bench Press',
        type: ExerciseType.strength,
        sets: [set(weight: 0), set(weight: 80)],
      );
      final countable = WorkoutMetrics.countableSetsForExercise(
        exercise,
        isBodyweight: false,
      );
      expect(countable.length, 1);
      expect(countable.single.weight, 80);
    });

    test('countableSetsForExercise keeps 0 kg sets for a bodyweight exercise',
        () {
      final exercise = Exercise(
        id: 'ex-2',
        name: 'Pull Up',
        type: ExerciseType.strength,
        sets: [set(weight: 0), set(weight: 0)],
      );
      expect(
        WorkoutMetrics.countableSetsForExercise(exercise).length,
        2,
        reason: 'pull-ups carry no external load; both sets are real',
      );
    });
  });

  group('P0-4 · recovery engine ignores bad 0 kg records', () {
    final now = DateTime(2026, 12, 8, 12);

    Workout workoutWith(String name, double weight) => Workout(
          id: 'w-1',
          date: now.subtract(const Duration(hours: 6)),
          duration: const Duration(minutes: 45),
          totalVolume: weight * 8,
          exercises: [
            Exercise(
              id: 'e-1',
              name: name,
              type: ExerciseType.strength,
              sets: [
                SetEntry.create(reps: 8, weight: weight, type: SetType.normal),
              ],
            ),
          ],
        );

    const calculator = MuscleRecoveryCalculator();

    test('a barbell exercise logged at 0 kg contributes no recovery load', () {
      final result = calculator.calculate(
        workouts: [workoutWith('Barbell Bench Press', 0)],
        referenceNow: now,
      );
      // fromId is nullable; asserting on it unconditionally keeps a bad lookup
      // from silently making this assertion vacuous (a null key yields null,
      // and `chest?.volumeLoad7Days ?? 0` would then pass for the wrong reason).
      final chestRegion = MuscleRegion.fromId('chest');
      expect(chestRegion, isNotNull, reason: 'chest must be a known region id');
      final chest = result[chestRegion!];
      expect(
        chest?.volumeLoad7Days ?? 0,
        0,
        reason: 'a 0 kg barbell set must not create recovery load (P0-4)',
      );
      expect(chest?.sets7Days ?? 0, 0);
    });

    test('a bodyweight exercise logged at 0 kg still counts', () {
      final result = calculator.calculate(
        workouts: [workoutWith('Pull Up', 0)],
        referenceNow: now,
      );
      // Pull Up's catalog regions include lats; at minimum some region must
      // have registered a set.
      final totalSets = result.values.fold<int>(0, (a, b) => a + b.sets7Days);
      expect(
        totalSets,
        greaterThan(0),
        reason: 'bodyweight sets are real sets (P0-4)',
      );
    });
  });

  group('P0-4 · the card cannot submit an untouched field', () {
    testWidgets('tapping LOG SET with an empty weight persists nothing',
        (tester) async {
      var logged = 0;
      final exercise = Exercise(
        id: 'ex-1',
        name: 'Barbell Bench Press',
        type: ExerciseType.strength,
        sets: const [],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(
              // NOT const: AppThemeTokens.dark is `static final`, so it is not a
              // compile-time constant and cannot appear in a const list.
              extensions: [AppThemeTokens.dark],
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: ActiveExerciseCard(
                  exercise: exercise,
                  isAnimating: false,
                  onAnimationComplete: () {},
                  // Non-nullable optionals: the field is declared
                  // `Function(int, double, [SetType, int?])`.
                  onLogSet: (reps, weight,
                      [SetType type = SetType.normal, int? rpe]) async {
                    logged++;
                  },
                  onUpdateSetType: (i, t) async {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('LOG SET'));
      await tester.pumpAndSettle();

      expect(
        logged,
        0,
        reason: 'an untouched card has no weight; it must not log a set '
            '(this is the P0-4 regression)',
      );
      expect(find.textContaining('Enter valid reps and weight'), findsOneWidget);
    });

    testWidgets('a typed 0 on a loaded exercise is rejected with guidance',
        (tester) async {
      var logged = 0;
      final exercise = Exercise(
        id: 'ex-1',
        name: 'Barbell Bench Press',
        type: ExerciseType.strength,
        sets: const [],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(
              // NOT const: AppThemeTokens.dark is `static final`, so it is not a
              // compile-time constant and cannot appear in a const list.
              extensions: [AppThemeTokens.dark],
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: ActiveExerciseCard(
                  exercise: exercise,
                  isAnimating: false,
                  onAnimationComplete: () {},
                  // Non-nullable optionals: the field is declared
                  // `Function(int, double, [SetType, int?])`.
                  onLogSet: (reps, weight,
                      [SetType type = SetType.normal, int? rpe]) async {
                    logged++;
                  },
                  onUpdateSetType: (i, t) async {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField).at(1), '0');
      await tester.tap(find.text('LOG SET'));
      await tester.pumpAndSettle();

      expect(logged, 0);
      expect(find.textContaining('0 is only valid for bodyweight'), findsOneWidget);
    });
  });

  group('P0-4 · the catalog resolves the spellings users actually type', () {
    // Found while diagnosing a CI failure, not by the audit. 'pullup' was
    // aliased to 'pull-up' but 'pull up' was not, so the same exercise
    // resolved or vanished depending on typing. When it vanished the
    // definition was null, primaryRegions came back empty, and
    // MuscleRecoveryCalculator skipped the exercise entirely — bodyweight
    // push/pull work silently contributed nothing to the Body Map.
    const spellings = {
      'Pull Up': Equipment.bodyweight,
      'Pull-Up': Equipment.bodyweight,
      'Push Up': Equipment.bodyweight,
      'Push-Up': Equipment.bodyweight,
      'Chin Up': Equipment.bodyweight,
    };

    spellings.forEach((spelling, equipment) {
      test('"$spelling" resolves to a bodyweight definition', () {
        final definition = ExerciseCatalog.getByName(spelling);
        expect(
          definition,
          isNotNull,
          reason: '"$spelling" must resolve; an unresolved name drops the '
              'exercise out of recovery entirely',
        );
        expect(definition!.equipment, equipment);
      });
    });
  });
}
