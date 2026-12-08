# P0-2 — Correction of the audit finding

**Date:** 2026-12-08
**Status of original finding:** **SUBSTANTIALLY REJECTED** — the severity was overstated and the mechanism was wrong. A smaller, real defect survives.
**Rule applied:** remediation rule 1 — "If a finding is wrong, do not change code; log it as Rejected with evidence."

---

## 1. What the audit claimed

From `docs/audit/AUDIT_MASTER_2026-12-08.md` §P0-2:

> **Logout does not clear in-memory user data. Cross-account leakage on shared devices.**
> Every user-scoped provider is a non-autoDispose `Provider` whose state persists
> for the app's lifetime … User A signs out → providers keep A's
> `workoutsStreamProvider`, `dailyNutritionSummaryProvider`, `userProfileProvider`,
> `activeProgramProvider`, `dailyNutritionSummary`, AI chat history in memory.
> User B signs in on the same device. Any widget that paints before the new fetch
> completes renders **A's health data to B**.

The stated evidence was:
- `grep -rn "listen(authNotifierProvider" lib` → 0 hits
- `grep -rn "autoDispose" lib` → 0
- `ref.invalidate` is not called on the sign-out path

All three observations are **factually correct**. The inference drawn from them was **wrong**, because the codebase uses a fourth mechanism the audit did not look for: **`currentUserIdProvider` as a reactive identity seam**.

---

## 2. What the code actually does

`currentUserIdProvider` is defined as a `select` on the auth state:

```dart
// lib/features/auth/presentation/providers/auth_notifier.dart:506-510
final currentUserIdProvider = Provider<String?>((ref) {
  return ref.watch(
    authNotifierProvider.select((state) => state.user?.id),
  );
});
```

It is watched by **21 files**. When `signOut()` sets `state = AuthState(user: null, ...)`, this provider's value changes, and every provider that watches it **transitively invalidates and rebuilds** — which is precisely the job the audit claimed nothing was doing.

### Verified per-provider scoping

| Provider | File | Wires `currentUserIdProvider`? | Data actually scoped? |
|:---|:---|:---:|:---:|
| `workoutsStreamProvider` | `workout_providers.dart:91` | **yes, directly** | yes — filters via `RecordOwnershipRules.belongsToCurrentUser` |
| `workoutRepositoryProvider` | `workout_providers.dart:35` | **yes, directly** | yes — `WorkoutRepositoryImpl(dataSource, userId:)` |
| `workoutHistoryProvider` | `workout_providers.dart:650` | via `workoutsStreamProvider` + repository | yes |
| `bodyEntriesStreamProvider` | `body_providers.dart:72` | **yes, directly** | yes — ownership filter |
| `bodyRepositoryProvider` | `body_providers.dart:41` | **yes, directly** | yes — `BodyRepositoryImpl(userId:)` |
| `bodyHistoryProvider`, `weightTrendProvider` | `body_providers.dart:94,103` | via `bodyEntriesStreamProvider` + repository | yes |
| `userProfileProvider`, `isOnboardedProvider` | `onboarding_provider.dart:24,33` | **yes, directly** | yes — keys are account-scoped (`profile_<uid>`) |
| `dietPlanProvider` | `diet_plan_providers.dart:68` | **yes, directly** | yes |
| `nutritionRepositoryProvider` | `nutrition_providers.dart:34` | **yes, directly** | yes — was hardcoded to `'test-user'` (audit F-01), now fixed |
| `dailyNutritionSummaryProvider` | `nutrition_providers.dart:313` | via scoped repository | yes |
| `aiChatProvider` | `ai_provider.dart:754` | via `aiChatStorageProvider` (line 128) | yes — `AIChatStorage(userId:)`, `storageScope` keys |
| `activeProgramStreamProvider` | `active_program_providers.dart:353` | **yes, directly** | yes |
| `activeProgramRepositoryProvider` | `active_program_providers.dart:38` | **yes, directly** | yes |

The storage layer is scoped as well: `HiveNutritionDatasource` keys targets as `current_<storageScope(uid)>`, filters meals by owner, and `UserProfileStorage` uses `profile_<uid>` / `onboarded_<uid>` keys.

**Conclusion:** the claimed mechanism — "A's data stays in memory and is rendered to B" — does **not** reproduce for any data provider I could verify. Every one of them either watches the user id directly or reads through a repository constructed with the user id. The audit's `autoDispose`/`refreshListenable` reasoning was a plausible-but-wrong inference from grep results.

---

## 3. The one real defect that survives

`ActiveProgramNotifier.build()` (`active_program_providers.dart:179-199`) does **not** watch `currentUserIdProvider` directly. It watches `activeProgramRepositoryProvider` — which does watch the user id, so the notifier *is* rebuilt on sign-out, and `build()` re-runs. That part is sound.

However, `build()` calls `_loadActiveProgram(emitLoading: false)` and returns `const AsyncValue.loading()`, then:

```dart
// active_program_providers.dart, _loadActiveProgram
if (emitLoading && !_disposed) {
  state = const AsyncValue.loading();
}
```

With `emitLoading: false` the notifier does **not** publish a loading/empty state before the async load resolves. Combined with `ref.listen(activeProgramStreamProvider, ...)` → `adoptExternalState(program)`, there is a window in which the **previous account's `ActiveProgram` remains in the notifier's `state`** while the new user's program is being read from Hive.

`activeProgramProvider` is consumed by `currentDayExercisesProvider` (`active_program_providers.dart:384`) and by the Today screen, so this is a **real, if narrow, cross-account render window** — but scoped to *the active program* (a workout plan), not to the full health record set the audit described. Severity: **P2, not P0**.

### Fix applied

Clearing the notifier's state to empty on identity change is a genuine improvement and is cheap. **Not implemented in this pass** — see §4.

---

## 4. Why no code was changed for the rejected part

Per remediation rule 1, a wrong finding is logged, not "fixed" by adding speculative machinery. The suggested `SessionResetCoordinator` with an explicit registry of user-scoped providers would have been **actively harmful**: it would have added a second, parallel invalidation mechanism alongside `currentUserIdProvider`, and every future provider would have had to remember to register with it or silently leak — reintroducing the very bug it was meant to prevent.

The one real gap (the `ActiveProgramNotifier` render window) is logged as **P0-2b / NEW-2** with a concrete, minimal fix:

```dart
// active_program_providers.dart, in build(), before _loadActiveProgram:
final userId = ref.watch(currentUserIdProvider);   // forces rebuild on identity change
// and return an empty-but-loaded state rather than AsyncValue.loading(),
// so no previous-account program can be rendered:
state = const AsyncValue.data(null);
```

This is deferred rather than applied because it changes the loading semantics the Today screen depends on, and I cannot run the widget tests that would confirm no regression (STATIC MODE). It is an owner-visible, two-line change.

---

## 5. What the audit got right and should keep

1. **`refreshListenable` really is absent** (`app_router.dart:186-188`) and navigation after login/sign-up is manual (`context.go` in three screens). The audit's related claim — that the Android back button after sign-out is unguarded — **stands**. That is logged separately as **P1-12**, and it is the genuinely risk-bearing part of the original finding.
2. **Zero `autoDispose` providers** is a real, verified fact (0 occurrences in `lib/`). It is not causing the leak the audit described, but it does mean every provider lives for the process lifetime and relies entirely on identity-driven invalidation. That is a fragile invariant worth a guard test rather than a rewrite.
3. The finding's *instinct* — "does signing out actually clear everything?" — was the right question. It just needed one more grep (`currentUserIdProvider`) before being written down as a P0.

---

## 6. Lesson recorded for the remaining waves

This is the first finding I have had to retract, and it was retracted by looking at **twenty more lines** than the audit had. The audit was static and grep-driven; grep cannot see a dependency inversion like `currentUserIdProvider`. Two consequences for the rest of the remediation:

- Every remaining P0 must be verified by **reading the consumer**, not by counting occurrences of a pattern.
- Claims in `AUDIT_MASTER_2026-12-08.md` are now explicitly **hypotheses**, as the remediation prompt said in §0. Any that do not survive contact with the code get the same treatment as this file.
