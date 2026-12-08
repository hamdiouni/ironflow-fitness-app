# P0 status after Wave 2

All eight P0 findings are now dispositioned. This is the honest scoreboard.
**Six verified-then-fixed, one rejected as written, one blocked on an owner
decision.** Five of the eight audit findings were materially wrong about the
mechanism; that fact is more important than the fixes.

| # | Audit claim | Verdict | Evidence file | Test | Proven how |
|:--|:---|:---|:---|:---|:---|
| P0-1 | `intl` deadlock keeps CI red | **CONFIRMED** | commit `124842a` | CI workflow | static; CI not runnable here |
| P0-2 | Cross-account data leak via unscoped providers | **REJECTED** | `P0-2_CORRECTION.md` | — | 13 providers traced to `currentUserIdProvider` |
| P0-3 | Non-atomic session persistence | **CONFIRMED** | commit `dce24f4` | `auth_session_storage_atomicity_test.dart` | Monte-Carlo: 26.3% → 0% torn |
| P0-4 | Zero-load sets corrupt volume metrics | **CONFIRMED** | commit `be9c1bc` | `zero_weight_set_regression_test.dart` | static |
| P0-5 | Safety gate missing on live AI path | **CONFIRMED** | commit `963b932` | `medical_risk_classifier_test.dart` + `safety_core.test.mjs` | **executed before/after** |
| P0-6 | Cloud sync not wired to any write path | **SUBSTANTIALLY REJECTED** | `P0-6_CORRECTION.md` | `sync_flag_default_test.dart` | wiring exists; default flipped |
| P0-7 | Rest alert is inexact | **CONFIRMED, NOT FIXED** | `P0-7_BLOCKED.md` | none (needs device) | blocked on D4 |
| P0-8 | Hive box type contract unchecked | **REJECTED as stated**; adjacent defect fixed | commit `8d70e84` | `hive_wipe_type_poisoning_test.dart` | verified against Hive 2.2.3 source |

## The pattern

Every rejected or corrected finding failed the same way: **a `grep` for one
symbol, followed by a confident conclusion about a mechanism that used a
different symbol.**

| Finding | Symbol searched | Actual mechanism |
|:---|:---|:---|
| P0-2 | `autoDispose`, `refreshListenable` | `currentUserIdProvider` (21 consumers) |
| P0-6 | `SyncQueue`, `Sync` in `main.dart` | `SyncService.queueAction` injected as callbacks at provider construction |
| P0-8 | two `ensureOpen` calls at `data_migration.dart:414/422` | the poisoning is `ensureExistingBoxForWipe` opening `<Map>` boxes as `<dynamic>` |

Each conclusion was *plausible from the grep alone*. Two of the three were also
about the right area of the code — P0-8 really did have a serious Hive defect
one function away from where the audit pointed. That is the dangerous kind of
wrong: right neighbourhood, wrong mechanism, and a fix aimed at the wrong place
would have "passed" a test written from the same bad premise.

**Rule for Waves 3–7:** read the consumer, then write the test, then change the
code. Never in another order.

## DoD impact

The DoD row *"8 P0 fixed, each with a before-fail/after-pass regression test"*
**cannot be marked complete.** Honest status:

* **6** fixed with a regression test.
* **1** (P0-2) rejected — no code change is correct; the finding was wrong.
* **1** (P0-7) confirmed but blocked on owner default D4; no fix attempted.

`FINAL_REPORT.md` must state "6 of 8 fixed, 1 rejected with evidence, 1 blocked
pending an owner decision" — not "8 of 8".

## Only one P0 has an *executed* test

P0-5. Everything else is `UNVERIFIED` because no Dart/Flutter toolchain exists
in this environment. The exact commands to close each row:

```bash
flutter test test/features/workout/zero_weight_set_regression_test.dart
flutter test test/features/auth/auth_session_storage_atomicity_test.dart
flutter test test/features/sync/sync_flag_default_test.dart
flutter test test/features/ai/medical_risk_classifier_test.dart
flutter test test/features/settings/hive_wipe_type_poisoning_test.dart
flutter test test/features/settings/local_data_wiper_unopened_boxes_test.dart
cd functions && npm test        # <-- the only one actually run: 21/21 pass
```
