# Open items after remediation

Things that are **not** fixed, why, and exactly what would close each one.
Written so the next engineer does not have to rediscover them.

Status legend: **BLOCKED** = cannot be done in this environment · **OWNER** = needs
a product/owner decision · **FOLLOW-UP** = doable, just not here.

---

## 1. Generated-code drift gate — BLOCKED

**State:** `Report generated-code drift` still runs with `continue-on-error: true`
and still reports *semantic* drift on a green commit.

**Measured facts**

| Fact | Evidence |
|:---|:---|
| Pre-existing, not introduced by remediation | Identical failure on the audit base commit `6653df1` |
| Not caused by changed files | None of the 46 changed `lib/` files contain `@HiveType`, `@JsonSerializable`, `@freezed` or mockito annotations; no `*.g.dart`, `*.freezed.dart` or `lib/l10n/*` file was modified |
| Cause | Caret ranges in `pubspec.yaml` (`freezed: ^2.5.7`, `json_serializable: ^6.8.0`, `build_runner: ^2.4.13`) let CI resolve newer minors than the toolchain that produced the committed files |

**Why not flipped to hard-fail:** doing so turns CI permanently red on a defect
that cannot be verified fixed without a Dart toolchain (unavailable for this
remediation — STATIC MODE). A gate flipped deliberately red is worse than one
honestly documented, because a real regression becomes indistinguishable from
the known one.

**To close:**
1. Pin those three `dev_dependencies` to exact versions (drop the `^`).
2. `dart run build_runner build --delete-conflicting-outputs && flutter gen-l10n`.
3. Commit the regenerated files and confirm this step reports no semantic diff.
4. Delete `continue-on-error: true` from the step.

---

## 2. Cloud-sync round trip — OWNER (default D1)

**State:** `kDefaultCloudSyncEnabled` is `false` and the UI says "Coming soon".

The write-side wiring is real (`SyncedWorkoutRepository` plus the
nutrition/body/program callbacks enqueue a `SyncAction` on every write), but
**no test proves a saved workout becomes a Firestore document with the right
`userId`.** The sync *engine* is now well covered
(`sync_correctness_wave1_test.dart`, `sync_pipeline_test.dart` — 13 tests, all
passing), which is what those suites were always meant to establish.

**To close:** add a Firestore-emulator round-trip test asserting document
content and ownership, then flip the default and remove the "Coming soon" copy.

---

## 3. `GEMINI_API_KEY` rotation — OWNER

`verifyFirebaseToken` only `atob`-decodes the JWT; it does not verify a
signature. See `docs/remediation/P1-14_RETIRED.md`. The key exposed through that
path should be treated as compromised and rotated.

**To close:** rotate the key in the Firebase console, then confirm the retired
verifier is not referenced anywhere in `functions/`.

---

## 4. Semantics coverage — FOLLOW-UP

21 `Semantics` widgets across 26 screens. The contrast half of this finding
(P2-19) is fixed and now bound to the rendered widget rather than a copied
colour table, but screen-reader labelling was not swept — doing so in STATIC
mode, with no device to run TalkBack/VoiceOver against, would be guesswork.

---

## 5. `dynamic` in domain boundaries — FOLLOW-UP

408 `dynamic` occurrences remain, dominated by `Map<String, dynamic>` in
serialisation layers, where `dynamic` is the correct type for decoded JSON.

Six genuine raw generics (`Map`, `List` with no type arguments) were fixed.
Note for the next reader: `strict-raw-types` flags **raw generics**, not
`dynamic`, so the audit's framing of this item ("419 `dynamic`s") was measuring
something the lint does not check. Measured now: **zero genuine raw generics
remain**, so `strict-raw-types` can be enabled and should be a no-op.
`strict-casts` is the half with real work behind it.

## 6. Food provenance — OWNER (P2-4/5)

The audit claimed "~90% of foods lack provenance; 82 `source` formats".
Measured against `assets/data/foods_catalog.json` that is **wrong**: all 282
entries carry a `source`, and the 81 distinct strings collapse into two forms —
200 × `USDA FoodData Central (Public Domain)` and 82 ×
`USDA FoodData Central (FDC ID <n>)`.

What is actually missing: `fdcId` and `microsPer100g` on 200 of 282 entries, i.e.
**per-item traceability and micronutrients for the generic-USDA majority** — not
attribution.

**Blocked on an owner decision:** for those 200, is a general USDA public-domain
attribution acceptable, or must every food resolve to an individual FDC ID?

- Acceptable → schema/normalisation task (collapse 81 strings into
  `{source: usda, fdcId?: int}`), plus a test that fails if a food is added
  without a `source`. No curation.
- Must resolve → 200 FDC matches are real curation and must not be guessed; a
  wrong FDC ID is a wrong calorie number.

## 7. Rest-alert precision — OWNER (P0-7 / D4)

Measured: **9** call sites schedule with `AndroidScheduleMode.inexactAllowWhileIdle`
(6 in `notification_service.dart`, 1 in `schedule_meal_reminder_use_case.dart`,
2 in `schedule_workout_reminder_use_case.dart`). `AndroidManifest.xml` declares
neither `SCHEDULE_EXACT_ALARM` nor `USE_EXACT_ALARM`, by explicit default D4
(Play Store policy risk).

Decision needed: accept inexact rest-timer firing (±1 min), or add
`SCHEDULE_EXACT_ALARM` for the rest timer only and handle the permission-denial
path. Do not switch the meal/workout reminders either way — inexact is correct
for those.
