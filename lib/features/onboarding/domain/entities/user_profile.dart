import 'energy_math.dart' as energy;

/// User profile entity storing onboarding data and preferences.
class UserProfile {
  const UserProfile({
    required this.goal,
    required this.age,
    required this.weightKg,
    required this.heightCm,
    required this.fitnessLevel,
    required this.equipment,
    required this.workoutDaysPerWeek,
    required this.budget,
    this.sex = BiologicalSex.preferNotToSay,
    this.targetWeightKg,
  });

  final FitnessGoal goal;
  final int age;
  final double weightKg;
  final double heightCm;
  final FitnessLevel fitnessLevel;
  final EquipmentType equipment;
  final int workoutDaysPerWeek;
  final BudgetLevel budget;
  final BiologicalSex sex;
  final double? targetWeightKg;

  /// Effective target weight (either explicitly configured or estimated from goal)
  double get effectiveTargetWeightKg =>
      targetWeightKg ??
      switch (goal) {
        FitnessGoal.loseWeight => weightKg > 5 ? (weightKg - 5.0) : weightKg,
        FitnessGoal.gainMuscle => weightKg + 5.0,
        FitnessGoal.maintain => weightKg,
      };

  double get bmi => weightKg / ((heightCm / 100) * (heightCm / 100));

  /// Basal Metabolic Rate (BMR) - calories burned at rest
  /// Using Mifflin-St Jeor equation:
  /// - Male: 10 * weightKg + 6.25 * heightCm - 5 * age + 5
  /// - Female: 10 * weightKg + 6.25 * heightCm - 5 * age - 161
  /// - Prefer not to say: 10 * weightKg + 6.25 * heightCm - 5 * age - 78 (neutral average)
  /// Delegates to [bmrMifflinStJeor] (P1-2) — one formula for the whole app.
  double get bmr => energy.bmrMifflinStJeor(
        weightKg: weightKg,
        heightCm: heightCm,
        age: age,
        isMale: sex == BiologicalSex.male,
        isFemale: sex == BiologicalSex.female,
      );

  /// Total Daily Energy Expenditure (TDEE) - BMR + activity
  double get tdee => bmr * _activityMultiplier;

  /// Sensible calorie floor: 1500 kcal for male, 1200 kcal for female / neutral
  double get calorieFloor => energy.calorieFloor(
        isMale: sex == BiologicalSex.male,
      );

  /// Estimated daily calorie target based on goal and body stats with safety guards.
  /// Safety rules:
  /// 1. Calorie floor: Never recommend below 1500 kcal (male) or 1200 kcal (female/neutral).
  /// 2. Underweight BMI (< 18.5): No weight loss deficit allowed (minimum is TDEE / maintenance).
  /// 3. Minors (< 18): No weight loss deficit allowed (set to TDEE / maintenance).
  /// Delegates to [EnergyMath.computeCalorieTarget] (P1-2) so the guard order
  /// and the floors are identical to the Tools hub.
  double get dailyCalorieTarget => _calorieOutcome.targetCalories;

  /// The full outcome, including which guards fired, for callers that need to
  /// explain the number to the user.
  energy.CalorieTargetOutcome get calorieOutcome => _calorieOutcome;

  energy.CalorieTargetOutcome get _calorieOutcome =>
      energy.computeCalorieTarget(
        weightKg: weightKg,
        heightCm: heightCm,
        age: age,
        isMale: sex == BiologicalSex.male,
        isFemale: sex == BiologicalSex.female,
        activityMultiplier: _activityMultiplier,
        goalDelta: switch (goal) {
          FitnessGoal.loseWeight => -500.0,
          FitnessGoal.gainMuscle => 300.0,
          FitnessGoal.maintain => 0.0,
        },
        isFatLossGoal: goal == FitnessGoal.loseWeight,
      );

  /// Daily protein target in grams (sports nutrition standard)
  double get dailyProteinTargetGrams {
    final multiplier = switch (goal) {
      FitnessGoal.gainMuscle => 2.0,
      FitnessGoal.loseWeight => 1.8,
      FitnessGoal.maintain => 1.5,
    };
    return weightKg * multiplier;
  }

  /// Daily fat target in grams (25% of daily calories)
  double get dailyFatTargetGrams => (dailyCalorieTarget * 0.25) / 9.0;

  /// Daily carbs target in grams (fills remaining calorie allowance)
  double get dailyCarbTargetGrams {
    final remainingCalories = dailyCalorieTarget - (dailyProteinTargetGrams * 4.0) - (dailyFatTargetGrams * 9.0);
    return remainingCalories > 0 ? (remainingCalories / 4.0) : 0.0;
  }

  double get _activityMultiplier => switch (workoutDaysPerWeek) {
        <= 2 => 1.375,
        <= 4 => 1.55,
        _ => 1.725,
      };

  UserProfile copyWith({
    FitnessGoal? goal,
    int? age,
    double? weightKg,
    double? heightCm,
    FitnessLevel? fitnessLevel,
    EquipmentType? equipment,
    int? workoutDaysPerWeek,
    BudgetLevel? budget,
    BiologicalSex? sex,
    double? targetWeightKg,
  }) {
    return UserProfile(
      goal: goal ?? this.goal,
      age: age ?? this.age,
      weightKg: weightKg ?? this.weightKg,
      heightCm: heightCm ?? this.heightCm,
      fitnessLevel: fitnessLevel ?? this.fitnessLevel,
      equipment: equipment ?? this.equipment,
      workoutDaysPerWeek: workoutDaysPerWeek ?? this.workoutDaysPerWeek,
      budget: budget ?? this.budget,
      sex: sex ?? this.sex,
      targetWeightKg: targetWeightKg ?? this.targetWeightKg,
    );
  }

  Map<String, dynamic> toJson() => {
        'goal': goal.name,
        'age': age,
        'weightKg': weightKg,
        'heightCm': heightCm,
        'fitnessLevel': fitnessLevel.name,
        'equipment': equipment.name,
        'workoutDaysPerWeek': workoutDaysPerWeek,
        'budget': budget.name,
        'sex': sex.name,
        if (targetWeightKg != null) 'targetWeightKg': targetWeightKg,
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        goal: FitnessGoal.values.byName(json['goal'] as String),
        age: json['age'] as int,
        weightKg: (json['weightKg'] as num).toDouble(),
        heightCm: (json['heightCm'] as num).toDouble(),
        fitnessLevel: FitnessLevel.values.byName(json['fitnessLevel'] as String),
        equipment: EquipmentType.values.byName(json['equipment'] as String),
        workoutDaysPerWeek: json['workoutDaysPerWeek'] as int,
        budget: BudgetLevel.values.byName(json['budget'] as String),
        sex: json['sex'] != null
            ? BiologicalSex.values.byName(json['sex'] as String)
            : BiologicalSex.preferNotToSay,
        targetWeightKg: (json['targetWeightKg'] as num?)?.toDouble(),
      );
}

enum BiologicalSex { male, female, preferNotToSay }

extension BiologicalSexX on BiologicalSex {
  String get displayName => switch (this) {
        BiologicalSex.male => 'Male',
        BiologicalSex.female => 'Female',
        BiologicalSex.preferNotToSay => 'Prefer not to say',
      };

  String get shortLabel => switch (this) {
        BiologicalSex.male => 'M',
        BiologicalSex.female => 'F',
        BiologicalSex.preferNotToSay => '–',
      };
}

enum FitnessGoal { loseWeight, gainMuscle, maintain }

enum FitnessLevel { beginner, intermediate, advanced }

enum EquipmentType { gym, home }

enum BudgetLevel { low, medium, high }

extension FitnessGoalX on FitnessGoal {
  String get displayName => switch (this) {
        FitnessGoal.loseWeight => 'Lose Weight',
        FitnessGoal.gainMuscle => 'Gain Muscle',
        FitnessGoal.maintain => 'Maintain',
      };

  String get emoji => switch (this) {
        FitnessGoal.loseWeight => '🔥',
        FitnessGoal.gainMuscle => '💪',
        FitnessGoal.maintain => '⚖️',
      };

  String get description => switch (this) {
        FitnessGoal.loseWeight => 'Burn fat and get lean',
        FitnessGoal.gainMuscle => 'Build strength and size',
        FitnessGoal.maintain => 'Stay fit and healthy',
      };
}

extension FitnessLevelX on FitnessLevel {
  String get displayName => switch (this) {
        FitnessLevel.beginner => 'Beginner',
        FitnessLevel.intermediate => 'Intermediate',
        FitnessLevel.advanced => 'Advanced',
      };

  String get description => switch (this) {
        FitnessLevel.beginner => 'Less than 1 year of training',
        FitnessLevel.intermediate => '1–3 years of training',
        FitnessLevel.advanced => '3+ years of training',
      };
}

extension EquipmentTypeX on EquipmentType {
  String get displayName => switch (this) {
        EquipmentType.gym => 'Full Gym',
        EquipmentType.home => 'Home / Dumbbells',
      };

  String get description => switch (this) {
        EquipmentType.gym => 'Access to barbells, machines, cables',
        EquipmentType.home => 'Dumbbells, bodyweight, bands',
      };
}

extension BudgetLevelX on BudgetLevel {
  String get displayName => switch (this) {
        BudgetLevel.low => 'Low Budget',
        BudgetLevel.medium => 'Medium Budget',
        BudgetLevel.high => 'High Budget',
      };

  String get description => switch (this) {
        BudgetLevel.low => 'Simple, affordable meals',
        BudgetLevel.medium => 'Balanced variety',
        BudgetLevel.high => 'Premium foods & supplements',
      };
}

/// Canonical neutral reference metrics and profile used only as pre-setup
/// fallbacks before the user saves personal body stats or nutrition targets.
abstract final class UserProfileDefaults {
  static const double weightKg = 70.0;
  static const double heightCm = 175.0;
  static const int age = 26;
  static const int workoutDaysPerWeek = 3;
  static const double targetWeightDeltaKg = 5.0;
  static const double neckCm = 38.0;
  static const double waistCm = 84.0;
  static const double hipCm = 96.0;

  static const UserProfile referenceProfile = UserProfile(
    goal: FitnessGoal.maintain,
    age: age,
    weightKg: weightKg,
    heightCm: heightCm,
    fitnessLevel: FitnessLevel.intermediate,
    equipment: EquipmentType.gym,
    workoutDaysPerWeek: workoutDaysPerWeek,
    budget: BudgetLevel.medium,
    sex: BiologicalSex.male,
    targetWeightKg: weightKg,
  );
}
