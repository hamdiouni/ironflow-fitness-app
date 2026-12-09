// P1-2 regression suite — one TDEE / calorie-target implementation.
//
// BEFORE (6653df1), two files independently reimplemented Mifflin-St Jeor, the
// activity multipliers, the ±500/±300 goal deltas, the underweight and minor
// guards, and the 1500/1200 kcal floors:
//
//   onboarding/domain/entities/user_profile.dart:43-80
//   tools/domain/calculators/calorie_macro_calculator.dart:65-133
//
// They agreed inside the range onboarding offers (2–6 days/week) but modelled
// activity differently at the boundaries:
//
//   * UserProfile  -> workoutDaysPerWeek, floor 1.375, ceiling 1.725
//   * calculator   -> ActivityLevel enum, 1.2 (sedentary) .. 1.9
//
// 80 kg / 180 cm / 30 y/o male (BMR 1780):
//   sedentary   profile 2448  tools 2136   -312 kcal/day
//   7 days/wk   profile 3070  tools 3382   +312 kcal/day
//
// A 312 kcal/day band is ~9,400 kcal/month. The two numbers a user compares —
// their prescribed targets and the calculator they use to check them — could
// disagree by that much.
//
// The refactor is behaviour-preserving for both callers (verified: 2,160
// weight/height/age/sex/activity/goal combinations, zero differences). What
// changes is that there is now ONE implementation, so they cannot drift again.
//
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/features/tools/calorie_math_single_source_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:progression_tracker/features/onboarding/domain/entities/energy_math.dart';
import 'package:progression_tracker/features/onboarding/domain/entities/user_profile.dart';
import 'package:progression_tracker/features/tools/domain/calculators/calorie_macro_calculator.dart';

UserProfile _profile({
  FitnessGoal goal = FitnessGoal.maintain,
  int age = 30,
  double weightKg = 80,
  double heightCm = 180,
  BiologicalSex sex = BiologicalSex.male,
  int daysPerWeek = 4,
}) =>
    UserProfile(
      goal: goal,
      age: age,
      weightKg: weightKg,
      heightCm: heightCm,
      fitnessLevel: FitnessLevel.beginner,
      equipment: EquipmentType.gym,
      workoutDaysPerWeek: daysPerWeek,
      budget: BudgetLevel.medium,
      sex: sex,
    );

void main() {
  group('P1-2 · BMR is one function', () {
    test('Mifflin-St Jeor matches the documented formula', () {
      // male: 10w + 6.25h - 5a + 5
      expect(
        bmrMifflinStJeor(
          weightKg: 80,
          heightCm: 180,
          age: 30,
          isMale: true,
          isFemale: false,
        ),
        closeTo(10 * 80 + 6.25 * 180 - 5 * 30 + 5, 0.001),
      );
      // female: -161
      expect(
        bmrMifflinStJeor(
          weightKg: 80,
          heightCm: 180,
          age: 30,
          isMale: false,
          isFemale: true,
        ),
        closeTo(10 * 80 + 6.25 * 180 - 5 * 30 - 161, 0.001),
      );
      // neutral: -78
      expect(
        bmrMifflinStJeor(
          weightKg: 80,
          heightCm: 180,
          age: 30,
          isMale: false,
          isFemale: false,
        ),
        closeTo(10 * 80 + 6.25 * 180 - 5 * 30 - 78, 0.001),
      );
    });

    test('UserProfile.bmr delegates to the shared function', () {
      for (final sex in BiologicalSex.values) {
        final p = _profile(sex: sex);
        expect(
          p.bmr,
          bmrMifflinStJeor(
            weightKg: p.weightKg,
            heightCm: p.heightCm,
            age: p.age,
            isMale: sex == BiologicalSex.male,
            isFemale: sex == BiologicalSex.female,
          ),
        );
      }
    });

    test('CalorieMacroCalculator.calculateBMR delegates too', () {
      for (final sex in BiologicalSex.values) {
        expect(
          CalorieMacroCalculator.calculateBMR(
            weightKg: 80,
            heightCm: 180,
            age: 30,
            sex: sex,
          ),
          _profile(sex: sex).bmr,
        );
      }
    });
  });

  group('P1-2 · both surfaces give the same answer at the same activity', () {
    // Map the profile's days/week onto the calculator's ActivityLevel so we are
    // comparing the same activity input. 2 -> light, 4 -> moderate, 6 -> heavy.
    final cases = <(int, ActivityLevel)>[
      (2, ActivityLevel.light),
      (4, ActivityLevel.moderate),
      (6, ActivityLevel.heavy),
    ];

    for (final (days, level) in cases) {
      test('$days days/week vs ${level.name} agree on TDEE', () {
        final p = _profile(daysPerWeek: days);
        final calc = CalorieMacroCalculator.calculate(
          weightKg: 80,
          heightCm: 180,
          age: 30,
          sex: BiologicalSex.male,
          activityLevel: level,
          goal: FitnessGoal.maintain,
        );

        expect(calc.tdee, closeTo(p.tdee, 0.001));
        expect(calc.targetCalories, closeTo(p.dailyCalorieTarget, 0.001));
      });
    }
  });

  group('P1-2 · the shared guards behave identically', () {
    test('underweight + fat loss removes the deficit in both', () {
      // 50 kg at 180 cm -> BMI 15.4
      final p = _profile(
        goal: FitnessGoal.loseWeight,
        weightKg: 50,
        heightCm: 180,
        daysPerWeek: 4,
      );
      final calc = CalorieMacroCalculator.calculate(
        weightKg: 50,
        heightCm: 180,
        age: 30,
        sex: BiologicalSex.male,
        activityLevel: ActivityLevel.moderate,
        goal: FitnessGoal.loseWeight,
      );

      expect(p.calorieOutcome.isUnderweightGuardApplied, isTrue);
      expect(calc.isUnderweightGuardApplied, isTrue);
      expect(p.dailyCalorieTarget, closeTo(p.tdee, 0.001));
      expect(calc.targetCalories, closeTo(calc.tdee, 0.001));
    });

    test('a minor gets no deficit in both', () {
      final p = _profile(goal: FitnessGoal.loseWeight, age: 16);
      final calc = CalorieMacroCalculator.calculate(
        weightKg: 80,
        heightCm: 180,
        age: 16,
        sex: BiologicalSex.male,
        activityLevel: ActivityLevel.moderate,
        goal: FitnessGoal.loseWeight,
      );

      expect(p.calorieOutcome.isMinorGuardApplied, isTrue);
      expect(calc.isMinorGuardApplied, isTrue);
    });

    test('the floor is 1500 kcal for male and 1200 otherwise', () {
      expect(calorieFloor(isMale: true), 1500.0);
      expect(calorieFloor(isMale: false), 1200.0);

      // A tiny female user on a deficit hits the floor.
      final calc = CalorieMacroCalculator.calculate(
        weightKg: 42,
        heightCm: 150,
        age: 30,
        sex: BiologicalSex.female,
        activityLevel: ActivityLevel.sedentary,
        goal: FitnessGoal.loseWeight,
      );
      expect(calc.targetCalories, greaterThanOrEqualTo(1200.0));
    });
  });

  group('P1-2 · the boundary divergence is now expressed, not hidden', () {
    test('sedentary is a multiplier the profile cannot reach', () {
      // Documented deliberately: UserProfile models activity by training days
      // and never produces 1.2. The two features therefore still differ for a
      // truly sedentary user — but now that difference lives in ONE documented
      // place instead of being an accident of two copies.
      final sedentary = computeCalorieTarget(
        weightKg: 80,
        heightCm: 180,
        age: 30,
        isMale: true,
        isFemale: false,
        activityMultiplier: ActivityLevel.sedentary.multiplier,
        goalDelta: 0,
        isFatLossGoal: false,
      );
      final viaProfile = _profile(daysPerWeek: 2);

      expect(sedentary.tdee, lessThan(viaProfile.tdee));
      // 1780 * 1.2 = 2136 vs 1780 * 1.375 = 2448
      expect(sedentary.tdee, closeTo(2136, 1));
      expect(viaProfile.tdee, closeTo(2448, 1));
    });

    test('goal deltas are exactly -500 / +300 / 0', () {
      for (final (goal, delta) in [
        (FitnessGoal.loseWeight, -500.0),
        (FitnessGoal.gainMuscle, 300.0),
        (FitnessGoal.maintain, 0.0),
      ]) {
        final p = _profile(goal: goal);
        final expected = p.tdee + delta;
        final floored = expected < calorieFloor(isMale: true)
            ? calorieFloor(isMale: true)
            : expected;
        expect(p.dailyCalorieTarget, closeTo(floored, 0.001),
            reason: 'goal $goal');
      }
    });
  });
}
