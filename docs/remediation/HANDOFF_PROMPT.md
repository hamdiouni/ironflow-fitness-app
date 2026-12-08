# Handoff prompt — IronFlow remediation, remaining work

Paste everything below the line into a fresh agent session that **has a Dart/Flutter
toolchain and a physical Android device**.

---

## Context

You are continuing remediation of `hamdiouni/ironflow-fitness-app`. A previous
session completed the bulk of it under a hard constraint: **no Dart, Flutter or
Java toolchain was available, and the sandbox could reach only github.com,
npmjs.org and pypi.org.** That session still got CI green — 1353 tests passing,
0 failing — by iterating through **46 CI runs** (~20 push cycles, each firing a
push run and a PR run). Everything it could not finish is enumerated here, with
measured facts.

**Read these first, in order:**

1. `docs/remediation/FINAL_REPORT.md` — what was done, and §8 on why the CI
   diagnostic channel had to be built from scratch (job logs 403, step summaries
   404, artifacts curl-35; the committed digest `docs/quality/CI_FAILING_TESTS.md`
   is the only reliable channel, and it now prints assertion text per failure).
2. `docs/remediation/OPEN_ITEMS.md` — the canonical open-item list.
3. `docs/remediation/WAVE4_P2_STATUS.md` — P2 dispositions, 15 closed / 3 rejected
   / 2 open out of **20** (not 21; the original audit only numbered to P2-11).

**Do not re-derive the state.** It is documented and was re-verified against the
working tree. Trust the files, then verify only what you are about to change.

## Ground rules that came out of the previous session

These are not style preferences; each one cost a 12-minute CI round to learn.

- **`flutter analyze` does not catch compile errors.** It passed all six compile
  errors that broke the suite. Only `flutter test`'s compiler catches unresolved
  identifiers, unqualified alias members, `static final` inside `const`, and
  nullable-argument mismatches. Run `flutter test` before you push.
- **The Dart compiler reports one error per library graph.** Six errors cost six
  full CI rounds. Expect this; do not assume "same failure count" means "same
  failure".
- **A test that cannot fail is worse than no test.** Six suites in the previous
  work were unsound: four were silently vacuous (a hand-copied colour table, a
  source-grep matching a comment, a nullable factory used as a map key, a replica
  widget harness) and two asserted the wrong thing. When you write a test, ask
  what change would make it go red. If nothing would, it is not a test.
- **CI commits a digest to your branch after every run.** Always
  `git pull --rebase` before pushing. Every push on a PR fires two runs.
- **Run `python3 tool/guards/preflight.py` before every commit.** It was crashing
  on stale `git ls-files` entries; that is fixed, but treat a red guard as
  blocking.

---

## Task 1 — Restore the generated-code drift gate (highest value)

**State.** The CI step `Report generated-code drift` runs with
`continue-on-error: true` and still reports *semantic* drift on a green commit.
`.github/workflows/ci.yml` line ~163.

**Verified facts.**

| Fact | Evidence |
|:---|:---|
| Pre-existing, not caused by remediation | Fails identically on the audit base `6653df1` |
| Not caused by changed files | Of the 55 `lib/` files changed since the audit base, **none** contain `@HiveType`, `@JsonSerializable`, `@freezed` or `@GenerateMocks`, and **zero** generated files were touched |
| Cause | `pubspec.yaml` uses caret ranges: `build_runner: ^2.4.13`, `freezed: ^2.5.7`, `json_serializable: ^6.8.0`. CI resolves newer minors than the toolchain that produced the committed files. `FLUTTER_VERSION` is pinned to `3.41.0`; the generators are not pinned at all |
| Scale | 27 `*.g.dart`, 46 `*.freezed.dart`, 15 files under `lib/l10n/` |

**Do this.**

1. Pin the three generators to the exact versions currently resolved:
   `flutter pub deps --style=compact | grep -E 'freezed|json_serializable|build_runner'`,
   then replace each `^x.y.z` with the resolved version.
2. `dart run build_runner build --delete-conflicting-outputs && flutter gen-l10n`
3. Run the drift step's own predicate and confirm it is empty:
   ```bash
   git diff --ignore-all-space --ignore-blank-lines --unified=0 \
     | grep -E '^[+-]' | grep -vE '^[+-]{3}' \
     | grep -vE '^[+-]\s*(//|///|\*)' | grep -vE '^[+-]\s*$' | wc -l
   ```
   It must print `0`.
4. Commit the regenerated files. Then delete `continue-on-error: true` from the
   step and replace its comment block with the resolved rationale — the current
   block explains why it is still soft, and will be wrong once it is hard.
5. Confirm a green run **with the gate hard-failing** before you call it done.

**Done when:** the step has no `continue-on-error`, and a run on the branch is
green with it enforced.

---

## Task 2 — Cloud-sync round trip, so D1 can be reversed

**State.** `kDefaultCloudSyncEnabled` is `false`
(`lib/features/sync/domain/sync_feature_flags.dart`), and the UI says
"Coming soon". Owner default D1 said: do not ship a network path nobody has
proven.

The write side is real and well covered — `SyncedWorkoutRepository` plus the
nutrition/body/program callbacks enqueue a `SyncAction` on every write, and
`sync_correctness_wave1_test.dart` + `sync_pipeline_test.dart` (13 tests, green)
cover the engine against in-memory fakes. **What is missing is proof that a
saved workout becomes a Firestore document carrying the right `userId`.**

**Do this.**

**Why the existing tests do not already prove this.** Check the fakes in
`sync_correctness_wave1_test.dart`: `FakeFirestoreSyncDataSource implements
FirestoreSyncDataSource`. Everything below the interface is stubbed. The suite
proves the *engine* decides correctly; it cannot prove the adapter puts the right
`userId` in the right Firestore path, because the real adapter is never
instantiated.

Note `fake_cloud_firestore` is **not** a dependency of this project (only
`mockito: ^5.4.4`, plus `cloud_firestore: ^5.0.0`, `firebase_auth: ^5.1.0`).
You will add it, or run the Firestore emulator. Either is legitimate; say which.

1. Write `test/features/sync/sync_roundtrip_emulator_test.dart`. Either add
   `fake_cloud_firestore` to `dev_dependencies`, or start the emulator
   (`firebase emulators:start --only firestore,auth`) and point the test at it
   with `Firebase.initializeTestApp`. It must assert, for a signed-in user `u1`:
   - a workout saved through the repository produces exactly one document;
   - the document's `userId == 'u1'`;
   - `totalVolume`, `updatedAt`, `deletedAt` round-trip;
   - a second save updates rather than duplicating (idempotency);
   - a save by `bob` never lands under `u1`'s path.
2. Only then flip `kDefaultCloudSyncEnabled` to `true`, or keep it `false` and
   record the decision. **This is an owner call** — do not flip it silently.
   If you flip it, remove the "Coming soon" copy and update
   `test/features/sync/sync_flag_default_test.dart`, which currently asserts the
   default is `false` and will correctly fail.
3. `config/{dev,staging,production}.json` each carry `ENABLE_CLOUD_SYNC`. The
   same test asserts they are `false`. Update them together or not at all.

**Done when:** either the round trip is proven and the flag is on with the tests
updated, or the round trip is proven and the owner has explicitly chosen to keep
it off.

---

## Task 3 — Food provenance (P2-4/5) — needs an owner decision first

**The audit's claim was wrong, and the real problem is narrower.** It said "90% of
foods lack provenance; 82 `source` formats". Measured against
`assets/data/foods_catalog.json`:

| Measure | Actual |
|:---|:---|
| Foods | 282 |
| Foods with **no** `source` | **0** — every one has an attribution |
| Distinct `source` strings | **81**, but only **2** semantic forms |
| `USDA FoodData Central (Public Domain)` | 200 — **no FDC ID**, not individually traceable |
| `USDA FoodData Central (FDC ID <n>)` | 82 — fully traceable |
| `fdcId` present | 82 / 282 |
| `microsPer100g` present | 82 / 282 |

So: provenance **exists** and is uniformly USDA; what is missing is
**per-item traceability for 200 of 282** items, and micronutrients for the same
200.

**Do not start the data work until the owner answers:** for the 200 generic
items, is "USDA FoodData Central (Public Domain)" an acceptable attribution, or
must every food resolve to an FDC ID?

- **If acceptable:** the fix is a schema/normalisation task — collapse the 81
  strings into a structured `{source: usda, fdcId?: int}` field, and add a test
  asserting the invariant. No data curation.
- **If every item must resolve:** 200 FDC matches must be found. That is real
  curation and should not be guessed — a wrong FDC ID is a wrong calorie number,
  which is the actual harm this finding is about.

Either way, add a test that fails if a food is added without a `source`, so the
gap cannot regrow.

---

## Task 4 — Semantics coverage (P2-19, second half) — needs a device

**State.** 21 `Semantics` widgets in `lib/`; **25 of 26** screen files have none.
The contrast half of P2-19 is fixed and — importantly — now bound to the
*rendered* widget rather than a hand-copied colour table
(`test/features/sync/sync_chip_contrast_test.dart`, group
`'the rendered chip paints an AA-passing colour'`). Do the same for labels: bind
to the widget tree, not to a list of strings.

**Do this.** With TalkBack and VoiceOver available:

1. For each of the 26 screens, enumerate interactive elements (buttons, icon
   buttons, inputs, chart regions) and confirm each has a usable accessible name.
2. Prefer `Semantics(label:)`, `tooltip:`, or `excludeSemantics` over literal
   string lists in tests.
3. Write the assertions against `tester.getSemantics(...)` so they fail when a
   label is removed. A test asserting `find.text('x')` does not test semantics.

**Why this was not done before:** with no device, sweeping 26 screens would have
produced plausible-looking `Semantics` wrappers with no verification that they
read sensibly — worse than leaving the gap visible.

---

## Task 5 — `strict-casts` (P2-11) — the framing in the audit was wrong

**State.** `analysis_options.yaml` has no `strict-casts` / `strict-raw-types`.

Corrected facts:

- `strict-raw-types` flags **raw generics**, not `dynamic`. Measured: **0**
  genuine raw generics remain — all 6 were fixed during remediation. That half is
  **complete**; enabling the lint is now safe and should be done.
- There are **850** lines containing `dynamic` (408 counting a stricter
  definition), of which **642** are `Map<String, dynamic>` in JSON-decode paths,
  where `dynamic` is correct.
- `strict-casts` is the lint with real work behind it.

**Do this.**

1. Enable `strict-raw-types` immediately — it should be a no-op. Confirm.
2. Enable `strict-casts` and triage the output. Do not blanket-`// ignore`; each
   implicit downcast is either a genuine runtime hazard (fix it) or provably safe
   (annotate with a reason).

---

## Task 6 — Rest-alert precision (P0-7, blocked on D4)

**State.** Every notification schedules with
`AndroidScheduleMode.inexactAllowWhileIdle` — **8 real call sites**: 6 in
`notification_service.dart` (lines 201, 259, 287, 315, 369, 499), 1 in
`schedule_meal_reminder_use_case.dart`, 1 in
`schedule_workout_reminder_use_case.dart`. `AndroidManifest.xml` declares
neither `SCHEDULE_EXACT_ALARM` nor `USE_EXACT_ALARM`, and carries a comment
explaining that.

Owner default D4 said: **do not add `USE_EXACT_ALARM`** — it is a Play Store
policy risk for an app whose core function is not an alarm clock.

**Do this.** Get the decision, do not assume it.

- **If D4 stands:** no code change. The rest timer will fire within a minute or
  so rather than to the second. Document that in the UI copy if it is not already
  obvious, and close P0-7 as accepted.
- **If exact alarms are accepted:** add `SCHEDULE_EXACT_ALARM` (not
  `USE_EXACT_ALARM`, which is for alarm-clock-class apps), switch the rest-timer
  call site only, and handle the `exactAlarmsEnabled` permission denial path.
  Do not switch the reminders — inexact is correct for those.

---

## Task 7 — Rotate `GEMINI_API_KEY` (security, owner action, do first)

`backend/ai_proxy/worker.js` (deleted in `0c25376`) "validated" Firebase ID
tokens with `atob()` and **no signature verification**, then interpolated the
attacker-controlled `sub` into `?key=${env.GEMINI_API_KEY}` — owner-billed quota,
bypassing the P0-5 safety gate.

Deleting the file does not revoke a deployed Worker.

1. If it was ever `wrangler deploy`ed: revoke the key in Google AI Studio, issue
   a new one, delete the Worker in Cloudflare.
2. Check Gemini billing for unexpected usage.
3. Confirm nothing in `functions/` or `lib/` still references the retired path.

---

## Definition of done for this handoff

- Drift gate hard-fails and CI is green with it enforced.
- Sync round trip proven, or explicitly accepted as unproven by the owner.
- Food provenance decision recorded and the invariant tested.
- Semantics assertions bound to the widget tree, verified on a device.
- `strict-raw-types` enabled (no-op) and `strict-casts` triaged.
- D4 answered; P0-7 either fixed or closed as accepted.
- Key rotated.
- `OPEN_ITEMS.md` updated so it describes only what is *still* open.

## How to update the record

The previous session's most repeated failure was asserting things it had not
re-checked — a stale count, a self-contradicting status doc, a "21" denominator
that was really 20, `UNVERIFIED` headers on suites that ran green. When you close
an item, state **how you verified it**, and when you correct something, correct
it everywhere it appears rather than only where you found it. `WAVE4_P2_STATUS.md`
disagreed with its own scorecard for exactly that reason.
