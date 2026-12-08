# Wave 3 status — P1 disposition

7 of 15 P1s dispositioned. Running total: **13 of 23 high-severity items**
(8 P0 + 15 P1) dispositioned.

| # | Finding | Verdict | Commit / evidence |
|:--|:---|:---|:---|
| P1-1 | 1RM implemented twice, different answers | **CONFIRMED, fixed** | `ee24650` |
| P1-2 | TDEE duplicated | **CONFIRMED, fixed** | `5aaf13e` |
| P1-3 | Raw metric keys rendered | **REJECTED** | `P1-3_REJECTED.md` |
| P1-12 | Router lacks `refreshListenable` | **CONFIRMED, fixed** | `be6e66a` |
| P1-13 | `copyWith` cannot preserve `error` | **CONFIRMED, fixed** | `be6e66a` |
| P1-14 | Second AI proxy, undocumented | **CONFIRMED, upgraded to P0-severity, deleted** | `0c25376` |
| P1-15 | `ENFORCE_APP_CHECK: false` | **CONFIRMED, mechanism corrected, doc-only** | `P1-15_CORRECTION.md` |
| P1-4 | RPE chip overflows to "RPS" | not yet | needs golden test |
| P1-5 | ~113 hardcoded strings | not yet | D3 scope decision |
| P1-6 | No RTL locale, fake RTL test | not yet | D3 |
| P1-7 | Key-count drift undetectable | not yet | |
| P1-8 | Safety copy reachable only offline | **superseded by P0-5** | `963b932` |
| P1-9 | Integration tests never run | **done in Wave 1** | `integration.yml` |
| P1-10 | 866 `dynamic`, 126 bare catch, 0 `AppLogger.error` | not yet | large; needs scoping |
| P1-11 | 211 `ref.read`, 0 `autoDispose` | **partly rejected** — see P0-2_CORRECTION | |

## The three that mattered most

**P1-14 was misclassified by an order of magnitude.** Filed as "undocumented
second proxy". It is a JWT authentication bypass: `verifyFirebaseToken` decodes
the payload and returns it, with no signature check, while its docstring claims
x509 verification. A forged token reached a Gemini API key. It was P1 only
because nothing referenced it. **Owner must rotate `GEMINI_API_KEY` if that
Worker was ever deployed.**

**P1-1 disagreed at every rep count**, not just above 10 as the audit stated.
The PR engine and the Tools hub told the user two different 1RM numbers for the
same set, both labelled as the estimate.

**P1-15's implied fix would have done nothing.** `ENFORCE_APP_CHECK` in
`config/production.json` is a client dart-define; the deployed function reads
its own `process.env`. Setting the JSON to `true` changes one log line. The
server really is in monitor mode, but the remedy is a deployment decision, not a
file edit — and enforcing without registered attestation providers would break
every client.

## Tally of audit accuracy at high severity

23 items. **9 confirmed and fixed.** **4 rejected or corrected** (P0-2, P0-6,
P1-3, and P0-8's stated mechanism). **1 blocked** (P0-7). **1 superseded**
(P1-8). The rest pending.

That is roughly a 40% error rate on the most serious claims. The failure mode is
consistent and documented in `P0_STATUS.md`: a grep for one symbol, then a
conclusion about a mechanism that used a different one — or, in P1-3 and P1-15,
a documentation artefact read as current behaviour.

## Next

Waves 3 (rest) → 4 → 5 → 6 → 7. Wave 5 (doc truth) is where P1-3's stale
screenshots and P1-15's SCORECARD claim get corrected, plus the 11 false doc
claims.

## New findings logged this wave

* **NEW-3** — AI insight copy duplicates its own number: `analysis` says
  "trained 4 times this week", then `numbersText` appends "Workouts this week:
  4". Copy design in `ai_contextual_insight_generators.dart:89-102`.
* **NEW-4** — `ai_coach_hero_card.dart:280` uses `maxLines: 3` + ellipsis, so
  insight text truncates mid-word ("overload — yo…"). Cosmetic, changes layout.
