# Handoff prompt — IronFlow remediation, remaining work

Paste everything below the line into a fresh agent session with a **Dart/Flutter
toolchain**, and — for one task only — a **physical Android device**.

---

You are continuing remediation of `hamdiouni/ironflow-fitness-app`, branch
`arena/6cdb277e-ironflow-fitness-app`, PR #2 (`OPEN`, `CLEAN`).

A previous session completed the bulk of it under a hard constraint: **no Dart,
Flutter or Java toolchain, no device, and network access limited to
github.com / npmjs.org / pypi.org.** CI job logs returned 403, step summaries
404, and artifacts failed with curl-35 — so the only channels into the build were
a committed digest and the `::error::` annotations API. With those, it got CI
green: **1353 tests passed, 0 failed**, over **46 CI runs**.

Everything that could not be finished is below. Each task states the measured
state, the commands to baseline it, and what "done" looks like. **Nothing here
has been started.** Do not assume a task is partially done because the file
mentions it.

---

## What I could not do, and why

Read this before the tasks. **Six of the seven are blocked on something that was
physically absent, not on difficulty** — only Task 7 needs nothing but console
access. If you have the missing piece, these are ordinary work; if you do not,
**do not fake them.**

| Blocked on | What that prevented | Which tasks |
|:---|:---|:---|
| **No Dart / Flutter / Java toolchain** | Could not run `flutter test`, `flutter analyze`, `pub get`, `build_runner`, or `gen-l10n` even once. Every test claim in this repo came from CI, never from a local run. | 1, 5 |
| **`pub.dev` unreachable** (egress allowed only github.com, npmjs.org, pypi.org, pythonhosted) | Could not install a single package — so no `build_runner`, no emulator package, no fix that needed a new dependency. | 1, 2, 5 |
| **No device or emulator** | Could not verify that accessibility labels read sensibly, or that a scheduled notification actually fires. | 4, 6 |
| **No Firebase project or credentials** | Could not prove a write becomes a Firestore document. This is the entire reason D1 keeps cloud sync off. | 2 |
| **Owner decisions I must not make for you** | Flipping a production flag, accepting an unattributable calorie, and adding a Play-policy-sensitive permission are all calls with consequences outside the codebase. | 2, 3, 6 |

**Also true of the environment, and the reason this repo has a diagnostic
digest at all:** CI job logs returned **403**, `$GITHUB_STEP_SUMMARY` returned
**404** from outside, and artifacts redirected to blob storage and failed with
**curl exit 35**. The only readable channels were the committed digest
(`docs/quality/CI_FAILING_TESTS.md`) and the `::error::` annotations API. See
`FINAL_REPORT.md` §8.

### Things I could not verify, that you should distrust

These are stated as true in the repo but were never executed here. Treat them as
claims, not facts:

- **The drift gate has never passed.** It reports semantic drift on the current
  green commit and on the audit base `6653df1`. Nobody has seen it return clean,
  including me. Task 1 exists because of this.
- **No test proving cloud sync works exists.** The engine is covered against
  fakes; the Firestore adapter is never instantiated. Task 2.
- **`strict-casts` output is unknown.** Never enabled, so the size of the
  triage is unmeasured. Task 5.
- **Accessibility was never exercised with a screen reader.** Counts of
  `Semantics` widgets are not evidence that the app is usable without sight.
  Task 4.
- **The `GEMINI_API_KEY` may still be live.** The file was deleted; whether a
  Worker was ever deployed cannot be determined from this repository. Task 7 is
  first for that reason.

### What I deliberately did not do

Not everything undone here was blocked. Some were judgment calls, and you should
know which:

- **Did not flip `kDefaultCloudSyncEnabled`.** A network path nobody has proven
  should not ship on, and flipping it to make the diff look finished would have
  hidden the gap.
- **Did not guess FDC IDs** for the 200 generic foods. A wrong ID is a wrong
  calorie number — worse than a documented gap.
- **Did not add `USE_EXACT_ALARM`** against owner default D4, or paper over the
  rest-timer precision with UI copy nobody approved.
- **Did not sweep 26 screens** adding `Semantics` wrappers I could not verify.
  A wrong label is worse than a missing one, because it reads as done.
- **Did not delete or weaken the guard tests to make CI green** — including
  `architecture_hygiene_test.dart`, which is byte-identical to `6653df1`.

---

## Read first

1. `docs/remediation/FINAL_REPORT.md` — what was done; §8 explains the CI
   diagnostic channel.
2. `docs/remediation/OPEN_ITEMS.md` — canonical open-item list (7 items).
3. `docs/remediation/WAVE4_P2_STATUS.md` — P2 dispositions: **15 closed, 3
   rejected, 2 open of 20.** The count is 20, not 21; the original audit only
   numbered to P2-11.

Verify state before changing it; do not re-derive it from scratch.

## Rules learned the expensive way

Each of these cost a full CI round (~12 min) to discover. They are not style
notes.

- **`flutter analyze` does not catch compile errors.** It passed all six compile
  errors that broke the suite. Only the compiler under `flutter test` catches
  unresolved identifiers, unqualified alias members, `static final` inside
  `const`, and nullable-argument mismatches.
- **The Dart compiler reports one error per library graph.** Six errors cost six
  rounds. Never infer "same failure" from "same failure count" — the cause can
  change underneath a flat count.
- **A test that cannot fail is worse than no test.** Four suites here were
  silently vacuous (a hand-copied colour table, a source-grep matching a comment,
  a nullable factory used as a map key, a replica widget harness) and two
  asserted the wrong thing. Before committing a test, name the change that would
  turn it red.
- **CI commits a digest to this branch after every run.** Always
  `git pull --rebase` before pushing. Every push fires two runs (push + PR).
- **`flutter pub get` in CI is not `--enforce-lockfile`.** It resolves within the
  caret ranges; it does not guarantee the lock. See Task 1.

Baseline before touching anything:

```bash
flutter --version           # CI pins Flutter 3.41.0 (.github/workflows/ci.yml:27)
flutter pub get
python3 tool/guards/preflight.py          # expect: "scanned 584 lib/**/*.dart files"
                                          #         "OK: no statically-checkable guard violation"
flutter analyze --no-fatal-infos          # what CI runs
flutter test --no-pub --timeout=60s       # expect: 1353 passed, 0 failed
```

---

## Task 1 — Generated-code drift gate

### The state

`.github/workflows/ci.yml` runs, around line 159:

```bash
dart run build_runner build --delete-conflicting-outputs
flutter gen-l10n
```

then the step `Report generated-code drift` (line 163) computes semantic drift
and calls `exit 1` on any. It is masked only by `continue-on-error: true`.

**On the current green commit this step reports semantic drift, and it reports
the same drift on the audit base `6653df1`.** It is pre-existing and was never
caused by the remediation:

```bash
git log --oneline 6653df1..HEAD -- '*.freezed.dart' '*.g.dart' 'lib/l10n/*.dart'
# expect: 0 matches — no generated file was touched
```

### The diagnosis, corrected

Earlier notes blame "generator-version skew caused by caret ranges." **That is
not the mechanism.** `pubspec.lock` is committed and tracked, pinning:

| package | locked | pubspec constraint |
|:---|:---|:---|
| `build_runner` | 2.5.4 | `^2.4.13` |
| `freezed` | 2.5.8 | `^2.5.7` |
| `json_serializable` | 6.9.5 | `^6.8.0` |
| `source_gen` | 2.0.0 | transitive |
| `analyzer` | 7.6.0 | transitive |

The lockfile footer requires `dart >=3.11.0`, `flutter >=3.41.0`, matching the
pinned `FLUTTER_VERSION: "3.41.0"`. So CI resolves the same generator versions
every run.

The one real hazard stands: **CI runs plain `flutter pub get`, not
`flutter pub get --enforce-lockfile`.** If the lockfile and `pubspec.yaml` ever
disagree, CI silently resolves something else and drift appears with no commit
to blame.

### So why is there drift?

Two candidates remain, and **you must determine which before fixing anything**:

1. **`flutter gen-l10n` is not byte-stable across SDK versions.** A comment at
   `ci.yml:149` already asserts this. Scope is small: 7 `.arb` → 8 generated
   `.dart` in `lib/l10n/`.
2. **The committed generated files were produced by a different toolchain than
   the lockfile pins** — possible because the lockfile was last touched at
   `6653df1`, the same commit as the generated files, so both predate any
   verification.

### Do this

```bash
# 1. Establish the lockfile is honoured (this is a real, separate hardening)
flutter pub get --enforce-lockfile        # expect success; if it fails, that IS the bug

# 2. Regenerate and inspect the actual drift, by area
dart run build_runner build --delete-conflicting-outputs
flutter gen-l10n
git diff --stat

# 3. Separate l10n drift from model drift
git diff --stat -- lib/l10n/                       # candidate 1
git diff --stat -- '*.g.dart' '*.freezed.dart'     # candidate 2
```

Judge with the gate's own predicate — **verified** to return `0` for
whitespace-only and comment-only changes, and `2` for a one-line semantic change:

```bash
git diff --ignore-all-space --ignore-blank-lines --unified=0 \
  | grep -E '^[+-]' | grep -vE '^[+-]{3}' \
  | grep -vE '^[+-]\s*(//|///|\*)' | grep -vE '^[+-]\s*$' | wc -l
```

- **`0`** → the drift is cosmetic. Commit the regeneration; the gate can go hard.
- **`>0`** → read the printed lines. If it is l10n formatting churn, pin the SDK
  that produced it or accept the regeneration as the new baseline. If it is
  model output (`fromJson`, `copyWith`), that is a **real stale-generated-code
  defect** and the regeneration is the fix — say so in the commit message.

Then:

1. Change `flutter pub get` → `flutter pub get --enforce-lockfile` in `ci.yml`
   (both occurrences, lines ~138 and ~474) so the lockfile is actually load-bearing.
2. Delete `continue-on-error: true` at **line 193 only**, and **replace the entire
   comment block** at lines 164–192. It explains why the gate is soft and is wrong
   the moment the gate is hard.

   **There are four `continue-on-error: true` in this workflow** — at 193 (drift),
   234 (outdated dependency audit), 238 (static analysis), and 443 (informational
   Web Wasm build). Only **193** is the drift gate. The others are deliberate and
   out of scope; do not sweep them.
3. Optionally pin the three generators to the locked versions exactly
   (`2.5.4`, `2.5.8`, `6.9.5`) in `pubspec.yaml`. This is defence in depth, not
   the fix — the lockfile already pins them. Do it only if you also keep the
   lockfile enforced.

**Done when:** the step has no `continue-on-error`, `--enforce-lockfile` is in
place, and a run on this branch is green with the gate enforced.

---

## Task 2 — Cloud-sync round trip, so D1 can be reversed

### The state

`lib/features/sync/domain/sync_feature_flags.dart`:

```dart
const bool kDefaultCloudSyncEnabled =
    bool.fromEnvironment('ENABLE_CLOUD_SYNC', defaultValue: false);
```

It is a **compile-time** constant, not a literal. `test/features/sync/sync_flag_default_test.dart`
asserts it is `false` and that all three `config/{dev,staging,production}.json`
carry `"ENABLE_CLOUD_SYNC": false`.

The write side is real. `SyncedWorkoutRepository` plus the nutrition/body/program
provider callbacks enqueue a `SyncAction` on every write; `syncServiceProvider`
initialises `SyncService`, listens to `currentUserIdProvider`, and drains the
outbox. `sync_correctness_wave1_test.dart` and `sync_pipeline_test.dart` cover the
engine against in-memory fakes and pass.

### Why that is not proof

Look at the fakes in `sync_correctness_wave1_test.dart`:

```
class FakeFirestoreSyncDataSource implements FirestoreSyncDataSource {
```

Everything below the interface is stubbed. The suite proves the **engine** decides
correctly; it cannot prove the **adapter** writes the right `userId` to the right
path, because the real adapter is never instantiated.

`fake_cloud_firestore` is **not** a dependency. Dev dependencies provide
`mockito: ^5.4.4` only, alongside `cloud_firestore: ^5.0.0` and
`firebase_auth: ^5.1.0`.

### Do this

```bash
# Baseline the current claim
flutter test test/features/sync/sync_flag_default_test.dart   # expect: pass
```

1. Write `test/features/sync/sync_roundtrip_emulator_test.dart`. Either add
   `fake_cloud_firestore` to `dev_dependencies`, or run the emulator
   (`firebase emulators:start --only firestore,auth`) and initialise a test app.
   State which you chose. Assert, for signed-in user `u1`:
   - one workout saved through the repository produces **exactly one** document;
   - that document's `userId == 'u1'`;
   - `totalVolume`, `updatedAt`, `deletedAt` round-trip;
   - a second save **updates** rather than duplicating (idempotency);
   - a save by `bob` never lands under `u1`'s path.
2. Then, and only then, decide the flag. **This is an owner call — do not flip it
   silently.** Flipping it means:
   - `kDefaultCloudSyncEnabled` default → `true` (in `sync_feature_flags.dart`,
     **not** `SyncService` — note the test reads it via
     `SyncService.kDefaultCloudSyncEnabled`, so check the re-export still resolves);
   - all three `config/*.json` → `true`;
   - remove the "Coming soon" copy;
   - **rewrite `sync_flag_default_test.dart`**, which currently calls the default
     `false` a P0-6 requirement and will correctly fail. Do not delete it — invert
     it so it still guards *whatever the decision was*.

**Done when:** the round trip is proven, and either the flag is on with the guard
test inverted, or the owner has explicitly chosen to keep it off and that choice
is recorded in `OPEN_ITEMS.md` §2.

---

## Task 3 — Food provenance (P2-4/5): decide before coding

### The audit's claim is wrong

The audit says "~90% of foods lack provenance; 82 `source` formats." Measured on
`assets/data/foods_catalog.json`:

| Measure | Actual |
|:---|:---|
| Foods | 282 |
| Foods with **no** `source` | **0** |
| Distinct `source` strings | 81, but only **2 semantic forms** |
| `USDA FoodData Central (Public Domain)` | **200** — no FDC ID |
| `USDA FoodData Central (FDC ID <n>)` | **82** — has `fdcId` **and** `microsPer100g` |

Reproduce:

```bash
python3 - <<'PY'
import json, collections
d = json.load(open('assets/data/foods_catalog.json'))
foods = d['foods'] if isinstance(d, dict) and 'foods' in d else d
c = collections.Counter(f['source'] for f in foods)
print("total:", len(foods), "| missing source:", sum(1 for f in foods if not f.get('source')))
print("distinct strings:", len(c))
pub = sum(n for s,n in c.items() if s == 'USDA FoodData Central (Public Domain)')
fdc = sum(n for s,n in c.items() if s.startswith('USDA FoodData Central (FDC ID'))
print("public-domain:", pub, "| FDC-ID:", fdc, "| other:", len(foods)-pub-fdc)
PY
```

So the gap is **per-item traceability and micronutrients for 200 of 282**, not
attribution. It only becomes curation if an FDC ID is mandatory.

### Decide first

**For the 200 generic entries: is `USDA FoodData Central (Public Domain)`
acceptable attribution, or must every food resolve to an individual FDC ID?**

- **Acceptable** → schema/normalisation work only. Collapse 81 strings into a
  structured `{source: usda, fdcId?: int}`; add a test that fails if a food is
  added without a `source`. No data curation.
- **Must resolve** → 200 FDC matches are real curation. **Do not guess.** A wrong
  FDC ID is a wrong calorie number, which is the actual harm this finding names.

Either way the invariant test is the deliverable that stops the gap regrowing.

---

## Task 4 — Semantics coverage (P2-19): needs a device

21 `Semantics` widgets exist in `lib/`. **25 of 26** screen files have none:

```bash
for f in $(git ls-files 'lib/features/*/presentation/screens/*.dart'); do
  n=$(grep -c 'Semantics(' "$f"); [ "$n" -eq 0 ] && echo "none: $(basename $f)"
done | wc -l     # expect: 25
```

The contrast half of P2-19 is **done** and is a good model: it is bound to the
*rendered* widget (`test/features/sync/sync_chip_contrast_test.dart`, group
`'the rendered chip paints an AA-passing colour'`), not to a hand-copied colour
table. Copy that discipline for labels.

With TalkBack and VoiceOver available:

1. For each of the 26 screens, enumerate interactive elements (buttons, icon
   buttons, inputs, chart regions) and confirm each has a usable accessible name.
2. Prefer `Semantics(label:)`, `tooltip:`, `excludeSemantics` over literal string
   lists.
3. Assert via `tester.getSemantics(...)` so removing a label turns the test red.
   A test doing `find.text('x')` does not test semantics.

**Why this was deferred:** with no device, sweeping 26 screens would have produced
plausible-looking wrappers nobody verified read sensibly — worse than a visible
gap.

---

## Task 5 — `dynamic` and casts (P2-11)

`analysis_options.yaml` currently sets `include`, `analyzer.exclude`, and
`linter.rules`; **neither `strict-casts` nor `strict-raw-types` is present.**

Measured:

- **`strict-raw-types` flags raw generics, not `dynamic`.** **Zero** genuine raw
  generics remain — all six were fixed during remediation. This half is
  effectively complete.
- **850** lines contain `dynamic` (408 under a stricter definition); **642** are
  `Map<String, dynamic>` in JSON-decode paths, where `dynamic` is correct.
- **`strict-casts`** is the half with real work.

### Do this

1. Enable `strict-raw-types` under `analyzer.language` — it should be a no-op:

   ```yaml
   analyzer:
     language:
       strict-raw-types: true
   ```

   Confirm with `flutter analyze --no-fatal-infos`. Expect no new issues. If any
   appear, they are genuine and were invisible before.

2. Enable `strict-casts: true` alongside it and triage. **Do not blanket-ignore.**
   Each implicit downcast is either a runtime hazard (fix it) or provably safe
   (annotate with a reason).

**Done when:** both flags are on, analyse is clean or every suppression carries a
justification comment, and the count of suppressions is recorded.

---

## Task 6 — Rest-alert precision (P0-7): blocked on D4

Every notification schedules `AndroidScheduleMode.inexactAllowWhileIdle` —
**9 real call sites**: 6 in `notification_service.dart` (lines 201, 259, 287, 315,
369, 499), 1 in `schedule_meal_reminder_use_case.dart`, 2 in
`schedule_workout_reminder_use_case.dart`. `AndroidManifest.xml` declares neither
`SCHEDULE_EXACT_ALARM` nor `USE_EXACT_ALARM`, with a comment explaining why.

```bash
grep -rn "androidScheduleMode: AndroidScheduleMode" --include=*.dart lib/ | wc -l
# expect: 9

grep -c "uses-permission.*EXACT_ALARM" android/app/src/main/AndroidManifest.xml
# expect: 0
```

**Careful with that second grep.** A naive
`grep -c "SCHEDULE_EXACT_ALARM"` returns **1**, because line 7 is a comment that
reads *"so no SCHEDULE_EXACT_ALARM/USE_EXACT_ALARM special access is declared."*
Anchor on `uses-permission` or you will "confirm" a permission that is not there.
The same trap applies to counting call sites: `notification_service.dart`
contains 7 matches for the string, of which one is a doc comment.

Owner default **D4**: do not add `USE_EXACT_ALARM` — Play Store policy risk for an
app whose core function is not an alarm clock.

### Do this — get the decision, do not assume it

- **If D4 stands:** no code change. The rest timer fires within ~a minute rather
  than to the second. Make that visible in UI copy if it is not already, and close
  P0-7 as *accepted*.
- **If exact alarms are accepted:** add `SCHEDULE_EXACT_ALARM` (**not**
  `USE_EXACT_ALARM`, which is for alarm-clock-class apps), switch the **rest-timer
  call site only**, and handle the `exactAlarmsEnabled` permission-denial path.
  **Do not switch the reminders** — inexact is correct for meal/workout reminders.

---

## Task 7 — Rotate `GEMINI_API_KEY` (do first)

`backend/ai_proxy/worker.js`, deleted in `0c25376`, "validated" Firebase ID tokens
with `atob()` and **no signature verification**, then interpolated the
attacker-controlled `sub` into `?key=${env.GEMINI_API_KEY}` — owner-billed quota,
bypassing the P0-5 safety gate.

**Deleting the file does not revoke a deployed Worker.**

1. If it was ever `wrangler deploy`ed: revoke the key in Google AI Studio, issue a
   new one, delete the Worker in Cloudflare.
2. Check Gemini billing for unexpected usage.
3. Confirm nothing still *calls* the retired endpoint. This returns **three
   hits, all benign** — learn to read them rather than expecting zero:

   ```bash
   grep -rn "ai_proxy\|GEMINI_API_KEY" --include=*.dart --include=*.js \
     --include=*.json lib/ functions/ 2>/dev/null | grep -v node_modules
   ```

   | hit | verdict |
   |:---|:---|
   | `lib/core/config/app_config.dart:15` — `String.fromEnvironment('GEMINI_API_KEY')` | Benign: the key is read at **compile time** from `--dart-define`, never fetched. Worth confirming no build passes a real key into a shipped bundle. |
   | `gemini_ai_service.dart:118` — an error-message string | Benign: prose, not a call. |
   | `functions/package.json:12` — `node --test test/ai_proxy.test.mjs` | Benign but **looks alarming**: that test targets `functions/src/proxy_core.mjs`, the *replacement* proxy, which verifies tokens with a real `verifyIdToken` (`proxy_core.mjs:323`). It is not the deleted Worker. Verify it still passes: `cd functions && npm test` → expect **21 pass, 0 fail**. |

   What you are looking for is a **live network call to the Worker's URL** — there
   is none in `lib/` or `functions/`. Confirm with:
   ```bash
   grep -rn "workers.dev\|ai_proxy" --include=*.dart lib/   # expect: no matches
   ```

This needs no toolchain and no device. Do it before anything else.

---

## Definition of done

- Drift gate hard-fails, `--enforce-lockfile` in place, CI green.
- Sync round trip proven — or explicitly accepted as unproven by the owner.
- Food provenance decision recorded; invariant test added.
- Semantics assertions bound to the widget tree, verified on a device.
- `strict-raw-types` and `strict-casts` enabled; suppressions justified and counted.
- D4 answered; P0-7 fixed or closed as accepted.
- Key rotated.
- `OPEN_ITEMS.md` describes only what is **still** open.

## How to update the record

The previous session's most repeated failure was asserting things it had not
re-checked: a stale count, a self-contradicting status file, a "21" denominator
that was really 20, `UNVERIFIED` headers on suites that ran green.

- When you close an item, state **how** you verified it.
- When you correct something, correct it **everywhere it appears**, not only where
  you found it. `WAVE4_P2_STATUS.md` disagreed with its own scorecard for exactly
  that reason.
- Never describe a task as done because a document says so. Check the tree.
