# Wave 3 — P1 findings. Status: 15 of 15 dispositioned.

**Mode:** STATIC. Flutter/Dart/Java are unavailable in this environment and
cannot be installed (`storage.googleapis.com`, `dl.google.com`, `pub.dev` all
return HTTP 000). Every Dart test added here carries an
`UNVERIFIED: STATIC MODE` header. Node paths genuinely execute
(`functions`: 21/21 pass).

| # | Finding | Verdict | Evidence |
|:---|:---|:---|:---|
| P1-1 | Two different 1RM formulas | **FIXED** `ee24650` | Diverged at every rep count, not just >10. 20 reps: 133.3 vs 181.0 (+35.8%). Single 10-rep cap now. |
| P1-2 | Two different TDEE implementations | **FIXED** `5aaf13e` | Activity input was the divergence, not arithmetic. ±312 kcal/day at 0 and 7 days/week. 2160-combination simulation → 0 differences. |
| P1-3 | Raw i18n key rendered on the AI hero card | **REJECTED** | `formatMetricLabel` IS applied inside `formatInsight`. The raw-key text exists only in `docs/design-preview/*`, describing pre-`b8be3f0` UI. `P1-3_REJECTED.md` |
| P1-4 | RPE pill clipped to "RPS" | **FIXED** `440f2f4` | `Stack` sized to its unpositioned child (48px); pill needs ~26px + inherits a 48px tap target. Row gave the column 45.6px at 360px. Now painted via `Clip.none` + `Transform.translate`; column 69.2px (+52%). |
| P1-5 | Untranslated user-facing strings | **DEFERRED → Wave 4** | Per **D3** (extract strings, drop Arabic/RTL). 113 `Text` literals ≥6 chars is a Wave 4 sweep, not a single fix. |
| P1-6 | README claims an Arabic/RTL locale that does not exist | **CONFIRMED, doc fixed** `c7a86a0` | `supportedLocales` has no `ar`; README listed one and omitted `ja`. Corrected; locale deliberately not added (**D3**). `P1-6_RTL.md` |
| P1-7 | `zh` not generated; key drift undetectable | **REJECTED** | `app_localizations_zh.dart` exists, is wired at `:14/:108/:861/:883`, and covers all 122 keys. Drift IS detected — exact set equality at `:181-191`, 20 lines after the line the audit quoted. `P1-7_REJECTED.md` |
| P1-8 | Safety copy is offline-only | **CLOSED by P0-5** `963b932` | Gate runs before any repository read or network call, so it is online and offline. |
| P1-9 | — | **DONE in Wave 1** | — |
| P1-10 | Errors swallowed silently | **PARTLY CONFIRMED, fixed** `0a04f76` | 40 of 126 bare catches wrap persistence; 38 are correctly silent. `SyncedWorkoutRepository` enqueued unguarded and could fail a save that already committed. `_notify` logged a permanent divergence at `debug`. `AppLogger.error`: 0 → 3 call sites. `P1-10_CORRECTED.md` |
| P1-11 | `ref.read` overused in `build`; no `autoDispose` | **PARTLY REJECTED** | 0 `ref.read`-in-`build` sites (brace-depth walk). All 211 are `.notifier` reads in callbacks or async handlers. `autoDispose` already adjudicated in `P0-2_CORRECTION.md`. `P1-11_CORRECTED.md` |
| P1-12 | Router never re-runs `redirect` on auth change | **FIXED** `be6e66a` | `_RouterRefreshBridge` fires only on identity change; `routerProvider` stays a plain `Provider`. |
| P1-13 | `copyWith` wipes `error` on every omitted call | **FIXED** `be6e66a` | `_keepError` sentinel. 17 call sites unaffected; explicit `error: null` still clears. |
| P1-14 | Undocumented second AI proxy | **RETIRED** `0c25376` | **Upgraded severity: JWT authentication bypass.** Docstring claimed x509 verification; body only `atob`-decoded the payload. Deleted per **D5**. **OWNER: rotate `GEMINI_API_KEY` if ever deployed.** `P1-14_RETIRED.md` |
| P1-15 | App Check not enforced server-side | **CORRECTED, doc-only** `797e388` | Server really is in monitor mode, but `config/production.json` is a *client* dart-define — the implied fix changes one log line. Not flipped (**D6**). `P1-15_CORRECTION.md` |

## Scorecard

**5 fixed** (P1-1, P1-2, P1-4, P1-12, P1-13) · **1 partly fixed** (P1-10) ·
**3 rejected** (P1-3, P1-7, P1-11) · **1 corrected doc-only** (P1-15) ·
**1 confirmed doc-fix** (P1-6) · **1 retired/escalated** (P1-14) ·
**1 closed by P0-5** (P1-8) · **1 done in Wave 1** (P1-9) ·
**1 deferred to Wave 4** (P1-5).

## The pattern, again

7 of 15 P1 findings (P1-3, P1-6, P1-7, P1-10, P1-11, P1-15, and P1-2's
mechanism) were **wrong in their stated cause** while pointing at something real.
Two failure modes dominate:

1. **Grep one symbol, conclude about a different mechanism.** P1-7 read an
   assertion 20 lines above the real check. P1-2 named the arithmetic when the
   input was the problem. P1-4 blamed the font string `"RPS"` when the string
   was correct and the `Stack` was not.
2. **Read a documentation artefact as live behaviour.** P1-3's raw key exists
   only in `docs/design-preview/*`. P1-15's "server config" is a client
   `--dart-define`. P1-6's "Arabic [RTL]" was a README bullet.

Standing rule, unchanged: **read the consumer → write the test → change the
code.** Never another order. Exclude `docs/` hits before declaring a string
user-visible.

## What this means for the DoD

The DoD line "every P1 dispositioned" is now **satisfiable**, but it is not the
same claim as "every P1 fixed". 3 could not be fixed because they are not
defects, and 1 (P1-6) is a documentation truth failure with a product decision
attached. `FINAL_REPORT.md` must state those separately rather than reporting a
flat "15/15 fixed".
