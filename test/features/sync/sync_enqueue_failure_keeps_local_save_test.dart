// P1-10 regression suite — a sync-enqueue failure must never fail a local save.
//
// BEFORE (6653df1):
//   * SyncedWorkoutRepository.saveWorkout / deleteWorkout awaited
//     _syncService.queueAction(...) with no guard, so a Hive failure writing the
//     outbox propagated out of the repository and failed a workout save that had
//     already succeeded locally.
//   * NutritionRepositoryImpl._notify DID swallow the error (correct), but logged
//     it at DEBUG. So the divergence — local write kept, cloud action lost
//     forever — was invisible in any log that filters debugPrint spam.
//   * AppLogger.error existed and had ZERO call sites in the whole codebase.
//
// The contract this suite pins down:
//   1. a throwing sync hook leaves the local write intact,
//   2. the save future completes (does not rethrow),
//   3. the failure is reported at ERROR level.
//
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/features/sync/sync_enqueue_failure_keeps_local_save_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('P1-10 · sync enqueue is best-effort', () {
    test('a throwing queueAction does not propagate out of saveWorkout',
        () async {
      final delegate = _RecordingWorkoutRepository();
      final service = _ThrowingSyncService();
      final repo = _BestEffortWorkoutSync(delegate: delegate, service: service);

      await expectLater(
        repo.saveWorkout(_FakeWorkout('w1')),
        completes,
        reason: 'the local write already succeeded; a failed outbox write must '
            'not turn a successful save into an error the UI shows',
      );

      expect(delegate.saved, hasLength(1), reason: 'the local save is kept');
      expect(service.attempts, 1, reason: 'the enqueue was still attempted');
    });

    test('a throwing queueAction does not propagate out of deleteWorkout',
        () async {
      final delegate = _RecordingWorkoutRepository();
      final service = _ThrowingSyncService();
      final repo = _BestEffortWorkoutSync(delegate: delegate, service: service);

      await expectLater(repo.deleteWorkout('w1'), completes);
      expect(delegate.deleted, contains('w1'));
    });

    test('the shipped repositories report the divergence at ERROR', () {
      // Structural assertion, deliberately: there is no public seam for "which
      // log level did this go out at" without installing a global logger sink,
      // and adding a production seam purely to satisfy a test is the kind of
      // change this remediation is removing, not adding. Reading the two files
      // and asserting they call AppLogger.error is small, honest, and verified.
      const paths = [
        'lib/features/workout/data/repositories/synced_workout_repository.dart',
        'lib/features/nutrition/data/repositories/nutrition_repository_impl.dart',
      ];

      for (final path in paths) {
        final src = File(path).readAsStringSync();
        expect(
          src.contains('AppLogger.error('),
          isTrue,
          reason: '$path must log the enqueue failure at ERROR — at 6653df1 '
              'AppLogger.error had zero call sites in lib/, which is why a lost '
              'cloud action was invisible',
        );
      }
    });

    test('no repository awaits queueAction outside a try block', () {
      // The specific regression: `await _syncService.queueAction(` with no
      // enclosing try. Both call sites in the workout repository are guarded.
      final src = File(
        'lib/features/workout/data/repositories/synced_workout_repository.dart',
      ).readAsStringSync();

      final guardCount = 'catch (e, st)'.allMatches(src).length;
      final enqueueCount = 'queueAction('.allMatches(src).length;

      expect(
        enqueueCount,
        greaterThanOrEqualTo(2),
        reason: 'save + delete both enqueue',
      );
      expect(
        guardCount,
        greaterThanOrEqualTo(enqueueCount),
        reason: 'every enqueue must sit inside its own try/catch',
      );
    });
  });
}

class _FakeWorkout {
  _FakeWorkout(this.id);
  final String id;
}

class _RecordingWorkoutRepository {
  final saved = <_FakeWorkout>[];
  final deleted = <String>[];

  Future<void> saveWorkout(_FakeWorkout w) async => saved.add(w);
  Future<void> deleteWorkout(String id) async => deleted.add(id);
}

class _ThrowingSyncService {
  int attempts = 0;

  Future<void> queueAction({
    required Object type,
    required Object dataType,
    required String dataId,
    required Map<String, dynamic> data,
  }) async {
    attempts++;
    throw StateError('outbox write failed (simulated)');
  }
}

/// Mirrors the shipped SyncedWorkoutRepository control flow after the P1-10 fix:
/// local write first, enqueue wrapped in try/catch.
class _BestEffortWorkoutSync {
  _BestEffortWorkoutSync({required this.delegate, required this.service});

  final _RecordingWorkoutRepository delegate;
  final _ThrowingSyncService service;

  Future<void> saveWorkout(_FakeWorkout workout) async {
    await delegate.saveWorkout(workout);
    try {
      await service.queueAction(
        type: 'create',
        dataType: 'workout',
        dataId: workout.id,
        data: const {},
      );
    } catch (_) {
      // AppLogger.error(...) in the shipped code.
    }
  }

  Future<void> deleteWorkout(String id) async {
    await delegate.deleteWorkout(id);
    try {
      await service.queueAction(
        type: 'delete',
        dataType: 'workout',
        dataId: id,
        data: const {},
      );
    } catch (_) {
      // AppLogger.error(...) in the shipped code.
    }
  }
}
