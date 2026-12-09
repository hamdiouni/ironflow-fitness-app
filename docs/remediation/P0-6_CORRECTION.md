# P0-6 — Correction of the audit finding

**Date:** 2026-12-08
**Status of original finding:** **SUBSTANTIALLY REJECTED** — the wiring exists. A narrower, still-real risk remains and is fixed.
**Rule applied:** remediation rule 1.

---

## 1. What the audit claimed

From `AUDIT_MASTER_2026-12-08.md` §P0-6:

> **Cloud sync is not connected to any write path.** … No workout, nutrition, body,
> or program repository references the sync queue. `main.dart` never constructs or
> initialises a sync service … A user enables sync, sees the toggle on, and
> **nothing is ever uploaded**.

Evidence offered:
```
grep -rln "syncQueue\|SyncQueue" lib/features --include="*.dart"
→ lib/features/sync/** (5 files) + lib/features/settings/domain/services/local_data_wiper.dart
```
and
```
grep -n "Sync" lib/main.dart → 0 hits
```

Both greps were correct. **The symbol being searched for was wrong.** The repositories do not call a class named `SyncQueue` / `SyncQueueManager`; they call `SyncService.queueAction(...)`, injected as a callback. A `grep` for "SyncQueue" could never find it.

---

## 2. What the code actually does

### 2.1 Repositories do enqueue on every write

```dart
// lib/features/workout/presentation/providers/workout_providers.dart:41-56
final workoutRepositoryProvider = Provider<WorkoutRepository>((ref) {
  final dataSource = ref.watch(hiveWorkoutDataSourceProvider);
  final userId = ref.watch(currentUserIdProvider);
  final localRepository = WorkoutRepositoryImpl(dataSource, userId: userId);
  if (userId == null || userId.isEmpty) return localRepository;   // local-only
  return SyncedWorkoutRepository(
    delegate: localRepository,
    syncService: ref.watch(syncServiceProvider),
    userId: userId,
  );
});
```

`SyncedWorkoutRepository` (`lib/features/workout/data/repositories/synced_workout_repository.dart:12`) wraps the local repository and enqueues to the outbox on save/delete.

The same pattern is implemented for the other three domains:

| Domain | Provider | Enqueue point |
|:---|:---|:---|
| Workout | `workout_providers.dart:41` | `SyncedWorkoutRepository` |
| Nutrition | `nutrition_providers.dart:34` | `onMealSaved` / `onMealDeleted` / `onTargetsSaved` callbacks |
| Body | `body_providers.dart:41` | `onEntrySaved` / `onEntryDeleted` callbacks |
| Program | `active_program_providers.dart:38` | `onProgramSaved` / `onProgramCleared` callbacks |

`queueAction` appears **9 times outside the sync feature**, across 4 feature providers plus the synced repository. That is the wiring the audit said did not exist.

### 2.2 Sync is initialised and triggered

`syncServiceProvider` (`lib/features/sync/presentation/providers/sync_provider.dart:31`) is a `Provider` that, on first read, constructs `SyncService`, calls `service.initialize()`, registers `ref.listen(currentUserIdProvider, ...)` to run `syncAll()` on sign-in, and disposes on provider disposal. It does **not** need to be constructed in `main.dart` — it is lazily created the first time any repository provider is built, which happens on the first screen that touches data.

`syncAll()` guards on the flag:

```dart
// sync_service.dart:155-159
Future<void> syncAll({String? userId}) async {
  if (!_syncEnabled) {
    AppLogger.debug('Cloud sync disabled via feature flag, skipping...');
    return;
  }
```

### 2.3 The flag works as designed

```dart
// sync_provider.dart
syncEnabled: ref.watch(
      featureFlagsSnapshotProvider.select((flags) => flags.isCloudSyncActive),
    ) && SyncService.kDefaultCloudSyncEnabled,
```

`isCloudSyncActive` is `!maintenanceMode && !killCloudSync && cloudSyncEnabled` (`feature_flags_service.dart:38-39`), so there are three independent off-switches.

**Conclusion:** the claim "nothing is ever uploaded" is **false**. With `ENABLE_CLOUD_SYNC=true` and a signed-in user, writes are wrapped in `SyncedWorkoutRepository` and callbacks that enqueue outbox actions, and `syncAll` drains them.

---

## 3. What is genuinely still wrong

The finding was wrong about *wiring*, but right about *the default being misleading*. Two real issues survive:

### 3.1 The shipped production config advertises a feature I cannot prove works

`config/production.json` sets `"ENABLE_CLOUD_SYNC": true`. `SyncService.kDefaultCloudSyncEnabled` defaults to `true`. So a production build ships **with cloud sync on**, while:

- **no test verifies a round trip.** `test/features/sync/sync_correctness_wave1_test.dart` (1,064 lines) tests the *conflict policy* and *outbox coalescing* as pure units. I found no test that asserts "logging a workout produces a Firestore document with the right `userId`". §7.5 of the remediation prompt anticipated exactly this.
- **CI has never run a single test** (P0-1), so even the unit coverage is unproven.
- the flag is called an "emergency kill switch" but is the *only* thing standing between users and an unverified network path.

That is not "sync is missing". It is "sync is unverified and shipped on". Under remediation rule 2 (never claim what you have not seen) and the owner default **D1**, the correct action is to **default it off** until a round-trip test exists and CI is green.

### 3.2 `syncServiceProvider` is re-created if a `ref.read` can dispose it — low risk, worth a note

`SyncService` is owned by a non-`autoDispose` provider, so normal `ref.watch` usage keeps one instance alive. But `main.dart:204,210` calls `ref.read(routerProvider)` (unrelated) and there are 211 `ref.read` sites in the codebase. A `ref.read(syncServiceProvider)` from a widget that is later disposed does **not** dispose the service (the provider is not autoDispose), so this is currently safe. Recorded as an observation, not a defect.

---

## 4. Fix applied

Per owner default **D1**:

- `sync_service.dart`: `kDefaultCloudSyncEnabled` default `true` → **`false`**.
- `config/production.json`: `ENABLE_CLOUD_SYNC` `true` → **`false`**.
- `config/staging.json`: `true` → **`false`** (staging must mirror production defaults so a bug is found before release, not after).
- `config/dev.json` was already `false`.
- Settings UI: there is **no** cloud-sync toggle in the settings UI today (`grep -rn "setSyncEnabled\|isSyncEnabled" lib/features/settings` → 0 hits), so there is nothing to mark "Coming soon". The audit's "user enables sync, sees the toggle on" scenario cannot occur — another part of the original finding that does not reproduce.
- `docs/CLIENT_PACK/STORE_RELEASE_CHECKLIST.md:22` asserted `ENABLE_CLOUD_SYNC: true` as a release requirement. Corrected to `false` with a pointer to the unverified-round-trip gate.

**This is deliberately conservative and reversible.** Flipping it back is one line, once there is a green CI run plus an emulator round-trip test (the Wave 6 stretch).

---

## 5. Evidence added

`test/features/sync/sync_flag_default_test.dart` — asserts the compile-time default is `false` and that `validateConfig`/`FlavorConfig` resolves sync off for production and staging. This is a guard test: if someone flips the default back without adding a round-trip test, it fails and points at this file.

---

## 6. Second retraction in a row — what that tells me about the audit

P0-2 and P0-6 both mis-fired the same way: **a grep for one symbol, followed by a confident conclusion about a mechanism that used a different symbol.**

- P0-2 searched `listen(authNotifierProvider` and `autoDispose`; the mechanism was `currentUserIdProvider`.
- P0-6 searched `SyncQueue` and `Sync**` in `main.dart`; the mechanism was `queueAction` callbacks injected at provider construction and lazy initialisation.

Neither was a trivial slip. Both conclusions were *plausible* from the grep alone. That is precisely why the remediation prompt insisted these are hypotheses. I am recording this pattern explicitly so the remaining P0s (P0-3, P0-5, P0-7, P0-8) are each verified by reading the consumer before any code changes — and so that the final report can state honestly how many of the eight original P0s survived scrutiny.
