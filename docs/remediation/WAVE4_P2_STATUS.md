# Wave 4 — P2 findings, first pass. 6 of 21 dispositioned.

Mode: **STATIC**. No Dart toolchain. Claims below are verified by reading code
and, where relevant, the Hive 2.2.3 source.

---

## Fixed

### P2-20 — `AppLogger.warning` was gated behind `kDebugMode`

```dart
// BEFORE
static void warning(...) {
  if (kDebugMode) { _log('WARN', ...); }   // never runs in release
}
```

Combined with `AppLogger.error` having **zero call sites** before P1-10, release
builds had **no WARN and no ERROR output at all** — only an unused `debugPrint`
path. The audit's phrase "release builds have no logging at all" was accurate.

`warning()` is now ungated. `debug()` and `info()` stay dev-only: they are
routine noise and belong out of production logs. `error()` was already ungated.

Rationale for WARN specifically: a warning marks a condition the app tolerated
but should not have — degraded sync, a fallback taken, a value discarded. Those
are precisely what a release incident needs, and they were being thrown away.

### P2-17 — 0-byte `foods.json` at the repo root

Deleted. Confirmed unreferenced: every `foods.json` hit in the repo is
`assets/data/foods_catalog.json` or a doc describing the deprecated
`verified_foods.json`, never the root file.

### P2-14 — 8 markdown files inside `lib/`

`find lib -name "*.md"` → 8, now **0**. Moved to `docs/archive/lib-notes/` with
a README explaining the provenance, rather than deleted, because two of them
(the food and exercise upload guides) are still the only written record of the
catalog ingestion workflow.

The audit said "12+"; the actual count is 8.

---

## Confirmed but NOT a defect

### P2-6 — "wipe targets a box that does not exist"

**The observation is right; the conclusion is wrong, and the suggested fix would
have been actively harmful.**

The audit is correct that `local_data_wiper.dart:288` builds
`user_profile_box_$userId` and no such box exists, and that profiles are stored
as per-user **keys** inside the single `user_profile` box (necessary, because
`Hive.box<E>()` type-checks `E` on every lookup, so a physical box per user is
not viable).

But the wipe is not incomplete, for two independent reasons:

1. `HiveManager.userProfileBox` is already at `local_data_wiper.dart:75`, inside
   `_userScopedBoxNames`. The real box is wiped by the main loop.
2. The phantom box is genuinely a no-op, not a failure. I traced it to the Hive
   source rather than assuming:
   `Hive.deleteBoxFromDisk` → `BackendManager.deleteBox` →
   `_deleteFileIfExists`, which is `if (await file.exists()) await file.delete()`.
   A non-existent file is silently skipped. So the phantom `_clearBoxSafely`
   never throws, never lands in `failures`, and never reports a false wipe
   failure.

I initially wrote a fix that added `userProfileBox` to the wipe — which is
**already there**. Caught it before committing and reverted. That is the same
duplicate-control trap this remediation keeps finding, this time in my own work.
Changing the code here would add a second `_clearBoxSafely` for the same box.

### P2-7 — "wiper probes `app_state`, a dead branch"

Same shape, same verdict. `Hive.isBoxOpen('app_state')` is always false —
`app_state` exists only as an unused constant in `app_constants.dart:53`. The
comment above it says it holds `active_workout_state` and `active_program`, but
those have their own boxes (`HiveManager.activeWorkoutStateBox`,
`activeProgramBox`), and **both are already in `_userScopedBoxNames` at lines
77 and 81**.

So both are wiped correctly and the dead branch skips nothing. The branch is
dead code (harmless), not a data-retention bug.

Fix cost/benefit: removing the branch touches the privacy wipe path to delete
three lines that provably do nothing. That is a change to the most
safety-sensitive file in the repo for zero behavioural gain, in STATIC mode
where I cannot run the wipe test suite. **Left in place, documented.** If a
future wave has a green Flutter toolchain, deleting it plus the `app_state`
constant is a 4-line cleanup with a test.

---

## Not yet started

| # | Finding | Note |
|:---|:---|:---|
| P2-1 | Dead `ImportProgramUseCase` | Owner default **D7** = delete. Straightforward; needs the caller check repeated. |
| P2-2 | Screenshot capture files are not tests | Inflate the test count. Belongs with the METRICS work. |
| P2-3 | Frame-budget tests cannot measure frames | Needs a decision: delete or relabel as smoke. |
| P2-4/5 | 90% of foods lack provenance; 82 `source` formats | Data work, not code. Owner decision. |
| P2-8 | Three different test/coverage numbers | Covered partially in `P1-6_RTL.md`; METRICS generator still pending. |
| P2-9 | COEP claimed, absent | Owner default **D8** = drop the false claim. Wave 5. |
| P2-10 | `/generate` rewrite duplicates the Functions route | Needs a live-route decision. |
| P2-11 | No strict-analysis lints | Enabling `strict-raw-types` on 419 `dynamic`s would surface many errors at once; not a STATIC-mode change. |
| P2-12 | `build_runner` not in CI | CI work, blocked on the toolchain. |
| P2-13 | Forked packages untested/unpinned | — |
| P2-15/16 | ADR numbering; 8 ADRs say "Proposed" for shipped features | Doc work, Wave 5. |
| P2-18 | Dev scratch in `scripts/` | `setup_wave1_worktrees.ps1` also references the now-deleted AI proxy. |
| P2-19 | 21 `Semantics` across 26 screens; 107 color literals | Large; scope decided per **D9** (theme tokens) and the a11y budget. |
| P2-21 | 834 `AppLogger.debug`, 200 double-guarded | Harmless at runtime; the interpolation cost happens before the guard. |

## Scorecard

**3 fixed** (P2-14, P2-17, P2-20) · **2 confirmed-and-documented-not-a-defect**
(P2-6, P2-7) · **16 outstanding.**
