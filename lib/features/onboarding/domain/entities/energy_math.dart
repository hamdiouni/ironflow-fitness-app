/// Single source of truth for BMR / TDEE / calorie-target arithmetic.
///
/// Extracted from `UserProfile` during remediation (P1-2) so the onboarding
/// profile and the Tools-hub calculator cannot drift apart. They previously
/// reimplemented Mifflin-St Jeor, the activity multipliers, the ±500/±300 goal
/// deltas and the 1500/1200 kcal floors independently.
///
/// ## The divergence this closes
///
/// The two copies agreed *inside* the range onboarding offers (2–6 days/week)
/// but disagreed at the boundaries, because they modelled activity differently:
///
/// * `UserProfile` used `workoutDaysPerWeek` with a floor of **1.375** and no
///   ceiling below 1.725.
/// * `CalorieMacroCalculator` used an `ActivityLevel` enum spanning
///   **1.2 (sedentary)** to **1.9 (extremely active)**.
///
/// For an 80 kg / 180 cm / 30-year-old male (BMR 1780 kcal):
///
/// | activity | profile | tools | delta |
/// |:---|--:|--:|--:|
/// | sedentary (0–1 days) | 2448 (1.375) | 2136 (1.2) | **−312 kcal** |
/// | 2 days | 2448 | 2448 | 0 |
/// | 4 days | 2759 | 2759 | 0 |
/// | 6 days | 3070 | 3070 | 0 |
/// | 7 days | 3070 (1.725) | 3382 (1.9) | **+312 kcal** |
///
/// A 312 kcal/day band is material: over a month it is ~9,400 kcal, roughly
/// 1.2 kg of fat mass, and it appears in the two places a user compares —
/// their prescribed targets and the calculator they use to sanity-check them.
///
/// ## What this file guarantees
///
/// One formula, one set of floors, one set of guards. Both callers delegate.
library;

/// Mifflin-St Jeor basal metabolic rate, in kcal/day.
///
/// * male: `10w + 6.25h − 5a + 5`
/// * female: `10w + 6.25h − 5a − 161`
/// * prefer not to say: neutral midpoint of the two constants (−78)
double bmrMifflinStJeor({
  required double weightKg,
  required double heightCm,
  required int age,
  required bool isMale,
  required bool isFemale,
}) {
  final base = 10.0 * weightKg + 6.25 * heightCm - 5.0 * age;
  if (isMale) return base + 5.0;
  if (isFemale) return base - 161.0;
  return base - 78.0;
}

/// Sensible calorie floor, in kcal/day.
double calorieFloor({required bool isMale}) => isMale ? 1500.0 : 1200.0;

/// Why a calorie target was raised above the naive goal arithmetic.
///
/// The UI surfaces these so a user is told *why* their deficit was removed
/// rather than silently receiving a different number than they expected.
enum CalorieGuard {
  /// BMI < 18.5 and the goal is fat loss: no deficit permitted.
  underweight,

  /// Age < 18 and the goal is fat loss: no deficit permitted.
  minor,

  /// The computed target fell below the absolute floor and was raised to it.
  floor,
}

/// Result of a calorie-target computation.
class CalorieTargetOutcome {
  const CalorieTargetOutcome({
    required this.bmr,
    required this.tdee,
    required this.targetCalories,
    required this.guardsApplied,
  });

  final double bmr;
  final double tdee;
  final double targetCalories;

  /// Empty when the naive target was used unchanged.
  final List<CalorieGuard> guardsApplied;

  bool get isUnderweightGuardApplied =>
      guardsApplied.contains(CalorieGuard.underweight);
  bool get isMinorGuardApplied => guardsApplied.contains(CalorieGuard.minor);
  bool get isFloorApplied => guardsApplied.contains(CalorieGuard.floor);
}

/// Computes BMR, TDEE and the guarded daily calorie target.
///
/// [activityMultiplier] is supplied by the caller because the two features
/// model activity differently — see the file-level doc. Everything else is
/// shared, so the numbers agree whenever the multiplier agrees.
///
/// [goalDelta] is `-500` for fat loss, `+300` for muscle gain, `0` for maintain.
/// It is a parameter rather than an enum so this file does not need to know
/// about `FitnessGoal`; callers pass the value that matches their enum.
CalorieTargetOutcome computeCalorieTarget({
  required double weightKg,
  required double heightCm,
  required int age,
  required bool isMale,
  required bool isFemale,
  required double activityMultiplier,
  required double goalDelta,
  required bool isFatLossGoal,
}) {
  final bmr = bmrMifflinStJeor(
    weightKg: weightKg,
    heightCm: heightCm,
    age: age,
    isMale: isMale,
    isFemale: isFemale,
  );
  final tdee = bmr * activityMultiplier;

  final heightM = heightCm / 100.0;
  final bmi = heightM > 0 ? weightKg / (heightM * heightM) : 22.0;

  final guards = <CalorieGuard>[];
  var target = tdee + goalDelta;

  // Guard 1: never prescribe a deficit to an underweight user.
  if (bmi < 18.5 && isFatLossGoal) {
    target = tdee;
    guards.add(CalorieGuard.underweight);
  }

  // Guard 2: never prescribe a deficit to a minor.
  if (age < 18 && isFatLossGoal) {
    target = tdee;
    guards.add(CalorieGuard.minor);
  }

  // Guard 3: absolute floor.
  final floor = calorieFloor(isMale: isMale);
  if (target < floor) {
    target = floor;
    guards.add(CalorieGuard.floor);
  }

  return CalorieTargetOutcome(
    bmr: bmr,
    tdee: tdee,
    targetCalories: target,
    guardsApplied: List.unmodifiable(guards),
  );
}
