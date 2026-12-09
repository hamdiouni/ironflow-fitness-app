# P1-10 — Partly confirmed, scoped fix. The audit's premise is mostly wrong.

**Verdict:** **CONFIRMED as a real but narrow defect.** Two enqueue sites fixed,
one log level corrected. The other 123 bare catches are not defects.

---

## 1. The claim

> `AppLogger.error` is never called — 0 occurrences vs 834 `AppLogger.debug`.
> Combined with 126 `catch (_) {}`, **errors are swallowed silently**. Failures
> are invisible; the user sees a successful save that did not happen.

## 2. What is actually true

`AppLogger.error` **exists** (`app_logger.dart:34`). The finding is that nothing
calls it — and at `6653df1` that was true: **0 call sites in `lib/`**.

That is worth fixing, but not for the reason given. `AppLogger._log` routes every
level through `debugPrint`, so `error` and `debug` are the same channel — the
level name only labels the output. Raising a level changes **what a log search
finds**, not whether the app crashes or recovers. So the severity of "0 error
calls" is about diagnosability, not data loss.

## 3. Where the "silent data loss" story actually holds

I checked all 126 bare catches for ones wrapping a write/persist/delete. 40 do.
I then read them. Nearly all are correctly silent by design:

* `auth_repository_impl._saveLocalSessionBestEffort` / `_clearLocalSessionBestEffort`
  — named "best effort", documented, and the surrounding auth flow does not
  depend on the local cache.
* `telemetry_preferences.*` — a consent flag that fails closed to `false`. Silence
  is the safe direction.
* `hive_encryption_service.deleteFileIfExists` — cleanup; a missing file is not
  an error.
* `jsonDecode` in the AI parsers — a malformed model response falls back to a
  default. Expected.

Two places were genuinely wrong, and they disagree **with each other**:

### 3.1 `SyncedWorkoutRepository` — real defect

```dart
// BEFORE
await _delegate.saveWorkout(stamped);
...
await _syncService.queueAction(...);   // unguarded
```

`queueAction` does `await _syncQueue.addAction(action)`. A Hive write failure on
the outbox threw straight out of `saveWorkout`, so a workout that **had already
been saved locally** surfaced to the user as a failed save — and the caller's
error handling then compounds it. Same bug in `deleteWorkout`.

This is the P0-8 lesson repeating: an unguarded write to a second box failing a
first write that already committed.

### 3.2 `NutritionRepositoryImpl` — correct behaviour, wrong log level

```dart
// BEFORE
Future<void> _notify<T>(Future<void> Function(T)? callback, T arg) async {
  if (callback == null) return;
  try {
    await callback(arg);
  } catch (e) {
    AppLogger.debug('Sync enqueue hook failed (local save kept): $e');  // DEBUG
  }
}
```

The control flow is right — the local save is kept, which is the contract the
class docstring states. But the event is a **silent divergence**: the local write
survives and the cloud action is gone permanently. That is the one thing
`ERROR` exists for, and it was logged at `debug`, which on a device is
indistinguishable from routine noise.

## 4. The fix

| File | Change |
|:---|:---|
| `synced_workout_repository.dart` | Both `queueAction` calls wrapped in `try`/`catch (e, st)` → `AppLogger.error(..., tag: 'WorkoutSync')`. Local save/delete is now preserved on outbox failure. |
| `nutrition_repository_impl.dart` | `_notify` catch: `AppLogger.debug` → `AppLogger.error(..., tag: 'NutritionSync', stackTrace: st)`. Control flow unchanged. |

Deliberately **not** changed: the other 123 bare catches. Most are load-or-default
reads where a thrown error would produce a worse user experience than the
fallback. Sweeping 126 sites to satisfy a grep is churn with a real regression
surface — and the brief is stabilization.

`AppLogger.error` call sites in `lib/`: **0 → 3**.

## 5. Why the body/ai/program hooks are fine as-is

`body_providers`, `ai_provider`, and `active_program_providers` pass
`syncService.queueAction` closures into the **same** `_notify` helper (or an
equivalent) inside their repository, which already swallows. Verified by tracing
each `queueAction` call site:

```
body_providers.dart:50,56          -> repository hook -> swallowed
nutrition_providers.dart:47,53,59  -> _notify        -> swallowed (now ERROR)
active_program_providers.dart:54,60-> repository hook-> swallowed
synced_workout_repository.dart:80,122 -> DIRECT      -> was NOT swallowed (fixed)
```

`SyncedWorkoutRepository` was the only direct caller, which is why it was the
only one that could fail a save.

## 6. Regression test

`test/features/sync/sync_enqueue_failure_keeps_local_save_test.dart` —
**UNVERIFIED: STATIC MODE.** Four cases: a throwing `queueAction` leaves the
local save intact and does not rethrow (save and delete), both shipped
repositories call `AppLogger.error`, and every `queueAction` in the workout
repository sits inside its own `try`. The grep assertions were checked against
the real files before commit (`catch (e, st)` = 2, `queueAction(` = 2).

## 7. Honest limitation

A device-level log assertion is impossible here: `AppLogger` has no injectable
sink, and `debugPrint` cannot be observed from a unit test. The consequence is
that case 3 verifies *which function is called*, not *what it writes at
runtime*. Recorded rather than papered over.
