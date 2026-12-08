/// Validation utilities for entity data
library;

/// Utility class for validating entity data
class Validators {
  /// Validates that weight is finite and non-negative.
  ///
  /// `0` is structurally valid because bodyweight exercises legitimately load
  /// no external weight. This is therefore a *storage* predicate only.
  ///
  /// P0-4 (remediation): do NOT use this to decide whether a working set is
  /// meaningful. A `0` on a barbell exercise is almost always a UI default that
  /// the user never edited. Use [isValidLoadedWeight] for that decision.
  static bool isValidWeight(double weight) {
    return weight.isFinite && weight >= 0;
  }

  /// Validates that a *loaded* (externally weighted) set actually carries load.
  ///
  /// P0-4 (remediation): the weight field on the active-workout card was
  /// initialised to the string `'0'` and `0` passed every check, so tapping
  /// LOG SET on an untouched card silently recorded a `0 kg` working set that
  /// then entered volume, e1RM, PR and recovery calculations.
  ///
  /// A non-bodyweight exercise must carry strictly positive weight.
  static bool isValidLoadedWeight(double weight) {
    return weight.isFinite && weight > 0;
  }

  /// Validates that reps is a positive integer
  static bool isValidReps(int reps) {
    return reps > 0;
  }

  /// Validates that RPE is within 1-10 range
  static bool isValidRPE(int? rpe) {
    if (rpe == null) return true;
    return rpe >= 1 && rpe <= 10;
  }

  /// Validates that macro value is non-negative
  static bool isValidMacro(double macro) {
    return macro >= 0;
  }

  /// Validates that calories is non-negative
  static bool isValidCalories(double calories) {
    return calories >= 0;
  }

  /// Validates that a string is not empty
  static bool isNotEmpty(String value) {
    return value.trim().isNotEmpty;
  }

  /// Validates that a measurement value is positive
  static bool isValidMeasurement(double measurement) {
    return measurement > 0;
  }
}
