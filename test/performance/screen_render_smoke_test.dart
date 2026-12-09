import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:progression_tracker/core/theme/app_theme_tokens.dart';
import 'package:progression_tracker/features/body/presentation/providers/body_map_providers.dart';
import 'package:progression_tracker/features/body/presentation/screens/progress_screen.dart';
import 'package:progression_tracker/features/workout/domain/entities/entities.dart';
import 'package:progression_tracker/features/workout/presentation/providers/workout_providers.dart';
import 'package:progression_tracker/features/workout/presentation/screens/workout_summary_screen.dart';

void main() {
  final now = DateTime(2026, 11, 7, 12, 0);

  final sampleWorkout = Workout(
    id: 'perf-workout-1',
    date: now,
    duration: const Duration(minutes: 50),
    totalVolume: 5200.0,
    exercises: [
      Exercise(
        id: 'ex-bench',
        name: 'Barbell Bench Press',
        type: ExerciseType.strength,
        exerciseDefinitionId: 'chest_001',
        sets: [
          SetEntry.create(reps: 10, weight: 80.0, type: SetType.normal),
          SetEntry.create(reps: 8, weight: 85.0, type: SetType.normal),
        ],
      ),
    ],
  );

  Widget wrapWithTheme(Widget child) {
    return ProviderScope(
      overrides: [
        workoutsStreamProvider.overrideWith((ref) => Stream.value([sampleWorkout])),
        manualSorenessProvider.overrideWith(() => _FakeSorenessNotifier()),
      ],
      child: MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData.dark().copyWith(
          extensions: [AppThemeTokens.dark],
        ),
        home: MediaQuery(
          data: const MediaQueryData(size: Size(390, 844)),
          child: Scaffold(body: child),
        ),
      ),
    );
  }

  // P2-3 (remediation): this file previously claimed to verify "frame budgets".
  // It cannot. A Stopwatch around `tester.pump()` measures how long the *test
  // harness* takes to build and lay out a widget tree on a debug VM — it is not
  // a frame time, it is not measured in a release/profile build, and the 250 ms
  // threshold is three orders of magnitude away from the 16 ms budget the file
  // name implies. What these tests honestly establish is:
  //   (a) the screen builds and lays out without throwing or overflowing, and
  //   (b) it renders against the real theme tokens.
  // Genuine frame timing has to come from a profile-mode trace on a device; see
  // integration_test/wave2_screen_performance_trace_test.dart and
  // docs/quality/DEVICE_TEST_PLAN.md. The wall-clock assertions below are kept
  // only as a coarse "did this take pathologically long" guard, with an honest
  // reason string.
  group('Screen render smoke tests (NOT frame budgets — see P2-3)', () {
    testWidgets('1. ProgressScreen (Body Map tab) builds and lays out cleanly',
        (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(const ProgressScreen(initialTab: 'bodymap')),
      );

      final buildStopwatch = Stopwatch()..start();
      await tester.pump();
      buildStopwatch.stop();

      // Coarse pathological-slowness guard only. This is NOT a frame budget.
      final elapsedMs = buildStopwatch.elapsedMilliseconds;
      expect(elapsedMs, lessThan(2000),
          reason: 'Debug-VM build took ${elapsedMs}ms — pathological slowness '
              'guard only, not a frame budget');
      expect(find.byType(ProgressScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('2. WorkoutSummaryScreen builds with zero overflow',
        (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          WorkoutSummaryScreen(
            workoutId: sampleWorkout.id,
            exercises: sampleWorkout.exercises,
            duration: sampleWorkout.duration,
            totalSets: 2,
            totalVolume: sampleWorkout.totalVolume,
          ),
        ),
      );

      final buildStopwatch = Stopwatch()..start();
      await tester.pump();
      buildStopwatch.stop();

      // Coarse pathological-slowness guard only. This is NOT a frame budget.
      final elapsedMs = buildStopwatch.elapsedMilliseconds;
      expect(elapsedMs, lessThan(2000),
          reason: 'Debug-VM build took ${elapsedMs}ms — pathological slowness '
              'guard only, not a frame budget');
      expect(find.byType(WorkoutSummaryScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

class _FakeSorenessNotifier extends ManualSorenessNotifier {
  @override
  Set<String> build() => const {};
}
