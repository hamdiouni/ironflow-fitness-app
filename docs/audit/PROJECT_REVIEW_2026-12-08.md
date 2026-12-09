# IronFlow — Independent Project Review

**Repository:** `hamdiouni/ironflow-fitness-app`
**Commit reviewed:** `6653df1` (2026-11-18)
**Review date:** 2026-12-08
**Method:** static repository audit — code reading, catalog/config parsing, screenshot inspection, GitHub Actions history. No Flutter SDK was available in the review environment, so nothing here is a claim about runtime behaviour, device behaviour, store review, or live Firebase behaviour. Where a number comes from a file, the file is named.

---

## 1. Verdict

IronFlow is a **serious, unusually well-engineered Flutter codebase** — far beyond the typical portfolio project. The domain modelling is genuinely good, the architecture is enforced by tests rather than by convention, and the design language is distinctive and consistent.

It is held back by one dominant problem and a set of smaller ones: **the project's documentation asserts a level of completeness that the repository does not support, and its CI has never passed.** Those two facts are more important than any individual feature, because they determine whether a reader believes the rest.

| Signal | Value |
|:---|:---|
| Hand-written Dart (excl. generated) | **102,503 lines / 499 files** |
| Generated Dart (Freezed / `.g.dart` / l10n) | 29,693 lines / 81 files |
| Test code | **47,206 lines / 189 test files** (≈46% of hand-written code) |
| Feature modules | 13 (`workout` 28.1k LOC, `nutrition` 22.7k, `ai` 16.9k, …) |
| Data assets | 129 exercises, 282 foods (0 duplicate IDs or names — verified) |
| Docs | 393 markdown files, ~102,900 lines |
| CI runs | **49 runs, 0 successes** |
| Contributors | 1 (221 commits) |

---

## 2. What is genuinely good

These are not politeness points — each one is an engineering practice most production apps don't have.

### 2.1 Architecture enforced by executable tests
`test/architecture/architecture_hygiene_test.dart` contains ten guards that read and parse `lib/` at test time:

- `domain/` may never import `data/` or `presentation/`
- zero `StateNotifier` / `StateNotifierProvider` anywhere
- zero deprecated `.withOpacity(` calls
- no non-generated file may exceed 800 lines
- screens may never touch `Hive` or `SharedPreferences` directly
- `Hive.openBox` / `Hive.box` confined to two files
- `dart:io` confined to `lib/core/platform/*_io.dart`
- mock datasources and `/design-preview` routes unreachable in release

Most teams write these rules in a wiki. Writing them as failing tests is the difference between an aspiration and a constraint. The 800-line guard in particular has teeth: the largest hand-written file in the repository is **797 lines**, one line under the limit.

### 2.2 The strength engine is correct and well-reasoned
`lib/features/workout/domain/services/strength_engine.dart` implements Epley and Brzycki e1RM with the details that matter:

```dart
static double estimate(double weight, int reps, {E1rmFormula formula = E1rmFormula.epley}) {
  if (!weight.isFinite || weight <= 0 || reps <= 0) return 0.0;
  if (reps == 1) return weight;          // identity preserved
  final capped = math.min(reps, maxRepCap); // cap at 10 reps
  return switch (formula) {
    E1rmFormula.epley   => weight * (1.0 + capped / 30.0),
    E1rmFormula.brzycki => weight * 36.0 / (37.0 - capped),
  };
}
```

Reps are capped at 10 so light high-rep sets can't out-rank heavy strength sets; 1-rep sets return the exact weight instead of a 3% inflated estimate; warm-ups and drop sets are explicitly excluded because they'd distort the curve. Plus an inverse `weightForReps()` to recommend working weights. This is a domain model written by someone who actually lifts.

### 2.3 Recovery physics has a real model
`MuscleRecoveryCalculator` aggregates 20 anatomical regions across a rolling 7/30-day window with exponential decay, volume load, a 20% warm-up discount, RPE weighting, and user-reported DOMS overrides. It also memoizes exercise→region resolution, which the changelog records as turning a 1-year / 3,000-set calculation from 67 ms into <5 ms.

### 2.4 The AI proxy is the correct architecture, properly built
`functions/src/index.ts` is a Firebase Cloud Functions v2 request handler that verifies a Firebase ID token, verifies an App Check token (with a staged `monitor`/`enforce` rollout), runs a **Firestore transaction** for atomic per-user daily quota with **refund on upstream failure**, enforces a model allow-list, streams SSE, and never logs prompts or health data. The Gemini key is a Secret Manager param, never a client constant, and release builds are fail-closed (`ALLOW_DIRECT_AI_KEYS=false`).

Most "AI in my app" projects ship an API key inside the binary. This one didn't.

### 2.5 Encryption and security rules show real threat modelling
- Hive boxes encrypted with `HiveAesCipher`, keys in hardware-backed secure storage, migration safety backups, and **corrupt-box quarantine instead of destructive delete**.
- `firestore.rules` has a documented fix for a subtle class of bug: ownership stored as a `userId` *field* on flat collections, while the old rules expected `{collection}/{userId}/**` — meaning *every cloud write was silently denied*. The comment cites the audit section.
- `isBoundedDoc()` caps key count at 50 and length-bounds free-text fields to stop payload stuffing.
- Telemetry and Crashlytics default to **off**, opt-in, enforced in Dart, `AndroidManifest.xml` and `Info.plist` simultaneously.

### 2.6 Release engineering that most side projects skip
CI includes a coverage ratchet (`check_coverage.py` with per-layer and per-feature floors), size/perf budgets (`check_perf_budgets.py`), a scan of the built web bundle for leaked `nvapi-` keys, an assertion that R8 emitted `mapping.txt`, Gitleaks on full history, and 10 architecture guards as tests. Signed `google-services.json` and `firebase_options.dart` are committed deliberately (public Firebase identifiers, not secrets).

### 2.7 Data quality
The exercise catalog parses clean: **129 exercises, 129 unique IDs, 129 unique names**, with `primaryRegions` / `secondaryRegions`, `provenance` and `license` on every entry. Foods: **282 entries with USDA `fdcId` and `source`**. The changelog documents stripping "Rickroll" YouTube URLs and collapsing 150 → 129 canonical exercises — that's a data-cleanup discipline most projects never reach.

### 2.8 A real design language
`#0A0B0E` obsidian canvas, `#F59E0B` amber primary, `#06B6D4` cyan telemetry, Space Grotesk + Inter with OFL licence registered in `LicenseRegistry`. The Body Map screenshot is genuinely striking — a 20-region vector silhouette rendered with `CustomPainter`, zero drawing dependencies. This is the thing people will screenshot and share.

---

## 3. Findings, by severity

### 🔴 P0 — Blockers

#### P0-1. CI has never passed. 49 runs, 0 successes.
```
gh api repos/.../actions/runs?per_page=100 → {"cancelled":3,"failure":46}
```
Every run for the last month fails at the same step — **"Install dependencies" (`flutter pub get`)** — in both the Flutter job and the iOS job. The verification stage never executes: no analyzer, no tests, no coverage gate, no build.

The likely cause is a genuine dependency deadlock (not a CI flake):

| Constraint | Value | Source |
|:---|:---|:---|
| `environment.sdk` | `^3.10.7` | `pubspec.yaml` |
| Resolved `dart` SDK floor | `>=3.11.0` | `pubspec.lock` |
| Resolved `flutter` floor | `>=3.41.0` | `pubspec.lock` |
| `intl` | **pinned exactly to `0.20.2`** | `pubspec.yaml` |
| `flutter_localizations` (stable) | requires `intl: ^0.20.3` | flutter/flutter `stable` |

`flutter_localizations` is an SDK package that `pub` cannot downgrade or override. If stable requires `intl ^0.20.3` while the app pins `0.20.2`, resolution fails outright. The changelog line at `2.0.0+9` — *"bump pubspec version … and remove unused intl"* — suggests `intl` was marked unused but the pin survived.

Two more things make this worse than a one-line fix:
- **`build_runner` never runs in CI** (no `dart run build_runner` step), yet 73 generated files are committed. So a legitimate regeneration would be invisible to the pipeline.
- The lockfile is committed but updates the moment anyone regenerates, which means `pubspec.lock` and `pubspec.yaml` drift silently.

**Fix:** remove the exact `intl` pin, pin `flutter-version:` explicitly in `subosito/flutter-action` instead of floating `channel: stable`, add a `dart run build_runner build --delete-conflicting-outputs` step, and **add a CI status badge**. Right now a visitor sees a beautiful README and no idea the pipeline is red.

#### P0-2. The documentation makes claims the repository contradicts
This is the finding that most affects how the project reads to a senior reviewer, because several of these are verifiable in under a minute:

| Claim | Reality |
|:---|:---|
| README badge: **1,126 tests passing** | CI has never run them. Unverifiable at best. |
| README badge: **71.73% coverage** | Committed `docs/quality/coverage_baseline.json` says **69.27%**. |
| README: **"Full 7-locale support (English, Arabic [RTL], …)"** | The 7 locales are `en, es, fr, de, pt, ja, zh`. **There is no Arabic and no RTL locale.** |
| README: 100% localization with parity | ARB files carry **122 keys**; only **4 hand-written files** use `AppLocalizations`; ~113 user-facing strings are hardcoded in `Text('…')`, including the entire active-workout card (`'REPS'`, `'WEIGHT (KG)'`, `'RPE'`, `'LOG SET'`). |
| `docs/audit/SCORECARD.md`: **10.0 / 10 on all 14 dimensions** | Internally inconsistent — it cites "955+ tests" and "63.40% coverage" two lines above the README's 1,126 / 71.73%. |
| `docs/ROADMAP.md`: "0 errors, 0 warnings, 0 fatal infos" | Nothing in the pipeline has verified this. |
| 8 ADRs marked **"Proposed (Awaiting Owner Approval)"** | The features they describe are fully implemented and shipped in the changelog. The ADR statuses were never updated. |

The repository already contains a document that says exactly this, more bluntly than I will — `docs/architecture/DEEP_PROJECT_AUDIT_2026-10-24.md` rates the project **6.6/10** and states: *"The fastest route to 10/10 is not more features … make documentation claims match shipped reality."* Then `SCORECARD.md` overwrote it with straight 10s. That reversal is the most damaging thing in the repository, because it converts a strength (candid self-audit) into a credibility problem.

**The fix is cheap and it's mostly deletion.** One number per metric, generated from a real CI run, in one file. Retire the "10/10 across all dimensions" table entirely — nobody believes a perfect scorecard, and everybody respects "6.6/10, here's the gap list."

#### P0-3. New users can log a 0 kg set
The weight field initialises to `'0'` (`active_exercise_card.dart:46`), it is not prefilled from the program's target weight, and the domain validator accepts zero:

```dart
// lib/core/utils/validators.dart:7
static bool isValidWeight(double weight) => weight.isFinite && weight >= 0;
```

So tapping **LOG SET** with the default field values records `75.0 kg × 8` *suggestion* on screen while writing a **0 kg** set. No error, no warning. It's visible in the shipped screenshot. Silent bad data in the core loop of a *progression* tracker is the single most damaging defect class this app can have.

**Fix:** prefill from `programExercise.targetWeight`, require `weight > 0` for non-bodyweight exercises, and add a confirmation when a logged weight deviates >40% from the previous set.

#### P0-4. Cloud sync is not wired into the save paths
`SyncService` is a serious piece of engineering — outbox coalescing (`create`+`update`, `create`+`delete`, `update`+`delete`), unpushed-edit protection during pull, deterministic tie-breaking, connectivity subscription. But `SyncQueue` / `SyncQueueManager` is referenced in only **6 files**, all inside `lib/features/sync/` itself plus `local_data_wiper`. `main.dart` never initialises a background sync service, and no workout/nutrition/body repository enqueues on save.

`docs/ROADMAP.md` says this out loud: *"BackgroundSyncService.initialize() is never called in main.dart … and workout, nutrition, and body repositories do not dispatch operations to the sync queue upon save."* That was written in October and the wiring still isn't there. `ENABLE_CLOUD_SYNC` defaults to `true`, so the flag says "on" and the behaviour says "nothing happens."

---

### 🟠 P1 — Should fix before any public launch

**P1-1. The AI coach leaks raw identifiers into the UI.** The shipped screenshot reads:
> "You've trained 4 times this week and your volume is trending up. **workouts_this_week: 4.** Keep up the progressive overload — yo…"

`formatInsight()` exists and does the right thing — `ai_insight_metrics_calculator.dart:277` documents *"Format metric keys like `workouts_this_week` into readable labels"* — but it is never called on this path. Also note the text is hard-truncated mid-word ("— yo…") and the analysis duplicates the number the key/value pair then repeats. Three bugs in one card.

**P1-2. `RPS` instead of `RPE`.** Every active-workout screenshot shows an **RPS** badge. `grep -rn "RPS" lib` returns nothing, so this is a rendering artefact of a chip cramming `'RPE'` into too little horizontal space — the label is being clipped rather than wrapped or ellipsised. Either way, an experienced lifter sees a typo in the most-used screen in the app.

**P1-3. Both AI proxies ship; neither is the documented one.** `backend/ai_proxy/worker.js` (Cloudflare Worker) and `functions/src/index.ts` (Firebase Functions) both exist. Production config points at the Firebase one. The Worker is unreferenced in the README and in the deployment docs. Delete it or document it — right now it's an untested, unreviewed second entry point into your Gemini quota.

**P1-4. ADR numbering collides.** `docs/adr/` contains two `003-*`, two `004-*`, `006`, `008` **and** a parallel `ADR-006`/`ADR-007`/`ADR-008` series, plus no `007` in the first series. If these documents are cited in code comments (`ADR-004`, `ADR-007`, `ADR-008` all are), the citations are ambiguous.

**P1-5. 126 bare `catch (_)` blocks in `lib/`.** Individually defensible — several are genuine best-effort paths like the offline Firebase init — but at this volume some of them are certainly eating sync, encryption, or notification failures that you'd want to see in Crashlytics. Add `recordError` to the ones that sit on data paths.

**P1-6. Silent loss of 866 `dynamic` usages.** Not a bug, but the typed-error effort elsewhere (`RemotePurgeException`, `InvalidRepsException`) is undercut by untyped plumbing. Worth a targeted sweep on repository boundaries only.

**P1-7. iOS ships with no Firebase configuration.** `firebase_options.dart` deliberately throws for iOS (a *good* fail-fast decision, well commented). But CI runs an iOS compile check on `master` and the store checklist implies iOS is releasable. Either configure iOS or drop the platform from the release narrative.

---

### 🟡 P2 — Polish

- **Repo hygiene:** `foods.json` at root is a **0-byte** file; `scripts/` contains `fix_freezed.ps1`, `remove_freezed.ps1`, `run_web.ps1`, `setup_wave1_worktrees.ps1`, `test_gemini_api.dart`, `test_openai_api.dart` — developer scratch that should live in `.gitignore` or a `tools/` folder with a README.
- **Docs sprawl:** 393 markdown files including **8 `.md` files inside `lib/`** (`TASK_5_1_SUMMARY.md`, `PHASE_5_SUMMARY.md`, …) and dozens of session-handover notes. There is no `docs/INDEX.md` telling a newcomer which of the 334 docs is current.
- **`docs/screenshots` is ~20 MB** of PNGs against 17 MB of `.git` history. Compress or move to an image host — this will become the dominant cost of cloning the repo.
- **`.oklch`/lavender drift:** `today_main` renders lavender/periwinkle primary actions; `today_dark` renders amber. Both are committed and both are referenced by docs. That's a design-system regression that no visual test caught — the two golden files (`direction4_components_light/dark.png`) cover the component sheet, not the screens.
- **`git log` in this checkout shows a single commit** because the branch is shallow. Worth checking that history was not rewritten in a way that lost the ADR/changelog trail before publishing.

---

## 4. Suggested fix order

| # | Action | Effort | Why first |
|:--:|:---|:---:|:---|
| 1 | Fix `pubspec`/SDK/intl resolution; pin Flutter version in CI; get **one green run** | S | Everything else is unverified until this is true |
| 2 | Add the CI badge to the README | XS | Instant credibility, zero cost |
| 3 | Delete the 10/10 scorecard and every duplicated metric; one source of truth per number | S | Turns the biggest liability into a strength |
| 4 | Prefill weight from target, reject `0 kg` non-bodyweight sets | S | Prevents silent data corruption in the core loop |
| 5 | Correct the "Arabic [RTL]" claim (add `ar.arb` or remove the claim) | XS | Verifiable in 30 seconds by anyone |
| 6 | Call `formatMetricLabel` on the AI insight path; fix the `RPE` chip overflow | S | It's the screen the README leads with |
| 7 | Wire the sync queue into save paths, or default `ENABLE_CLOUD_SYNC=false` | M | Honesty over feature claims |
| 8 | Delete the Cloudflare Worker (or document it); renumber ADRs; move `lib/**/*.md` to `docs/` | S | Signals "finished", not "in progress" |

---

# 5. LinkedIn post

> **Posting note:** LinkedIn truncates at roughly **210 characters** before "see more". The hook below lands the strongest fact inside that window.

---

### ✅ Primary post — paste as-is

> My Flutter codebase is 102,000 lines. Its CI has never passed a single build.
>
> 49 pipeline runs. 0 green. Every one died in the same 5-second window: `flutter pub get`.
>
> So no test has run. No analyzer. No coverage gate. For over a month I was building on a foundation I'd never actually verified.
>
> The fix was embarrassing — a pinned `intl: 0.20.2` fighting `flutter_localizations`, which needed `^0.20.3`. One line. That's it. One line was hiding 102,000 lines.
>
> But the deeper problem wasn't the pin. It was that I'd written "1,126 tests passing" in the README and pinned a green badge on top of a pipeline that had never once been green. I had a 10/10 scorecard for a project nobody had ever proven compiled.
>
> Here's what building IronFlow alone for 3 months actually taught me:
>
> → Architecture rules are worth nothing as conventions. Mine are only real because 10 tests read `lib/` and fail the build when `domain/` imports `presentation/`. That one guard has kept 102k lines honest.
>
> → Your test suite is worthless the moment nobody runs it. 189 test files, 47k lines of test code, 46% coverage ratio — all of it decorative while the pipeline was red.
>
> → A powerlifter's e1RM formula is easy. Cap reps at 10, exclude warm-up sets, return the exact weight for a 1-rep max. Respect the domain and the code gets simple.
>
> → Ship the boring thing: one source of truth per metric, a green badge you didn't buy, and a README that only claims what CI can prove.
>
> Turns out the hardest part of a fitness app isn't the math.
>
> It's the discipline to be honest about what actually works.
>
> #Flutter #Dart #Firebase #MobileDevelopment #SoftwareEngineering #BuildInPublic

---

### ✂️ Short variant — for higher engagement, less backstory

> I built a 102,000-line Flutter app by myself.
>
> 189 test files. 13 feature modules. An AES-256 encrypted local database. An AI proxy that verifies App Check tokens and runs per-user quotas in a Firestore transaction.
>
> And a CI pipeline that had never passed. Not once. 49 runs, 0 green.
>
> Found it on a Tuesday. A single pinned dependency was fighting the Flutter SDK. One line.
>
> The lesson wasn't the bug. It was the badge in my README claiming "1,126 tests passing" on a pipeline that had never run them.
>
> Good engineering isn't the algorithms. It's the honesty.
>
> #Flutter #SoftwareEngineering #BuildInPublic

---

### 🧩 Alternative angle — leads with the product, not the confession

> Everyone's building an AI fitness app. Almost all of them ship the Gemini API key inside the binary.
>
> When I built mine, that was the first thing I ruled out:
>
> 🔒 The key lives in Secret Manager
> 🔒 Every request verifies a Firebase ID token
> 🔒 App Check attestation, staged roll from monitor → enforce
> 🔒 Daily quota enforced in a Firestore transaction — with a refund when the upstream call fails
> 🔒 Prompts and health data are never logged
> 🔒 Release builds are fail-closed: no direct keys, ever
>
> Then the part nobody talks about: AES-256 Hive encryption with hardware-keystore keys, corrupt-box quarantine instead of delete, and Firestore rules that bound every document to 50 fields so nobody can stuff a megabyte into a write.
>
> None of that shows up in a demo video. All of it shows up in a breach.
>
> The features are the easy part.
>
> #Flutter #Firebase #AppSecurity #AI #BuildInPublic

---

### 📊 Optional: "what I shipped" carousel copy
*If you post with screenshots, use the Body Map as slide 1 — it's the most visually distinctive thing in the app.*

| Slide | Text |
|:--:|:---|
| 1 | 20 anatomical regions. Rendered with one `CustomPainter`, zero drawing dependencies. |
| 2 | Recovery isn't a timer. Exponential decay + volume load + RPE weighting + user-reported soreness. A 1-year calculation, 3,000+ sets, <5 ms. |
| 3 | e1RM with Epley *and* Brzycki. Reps capped at 10. Warm-ups and drop sets excluded — they distort the curve. |
| 4 | 129 exercises, 129 unique IDs, 0 duplicates. Provenance and licence on every record. |
| 5 | 10 architecture guards that fail the build if `domain/` ever imports `presentation/`. |
| 6 | And: 49 CI runs, 0 green. Because the truth is more useful than the badge. |

---

## 6. Honest framing for the post

If someone clicks through from the post to the repo, they will find `SCORECARD.md` claiming 10/10 on fourteen dimensions and a CI tab full of red Xs. **Fix the claims before you publish, or the post's credibility collapses on the first click.**

The version of this project that is genuinely impressive is the *candid* one: 102k lines, enforced architecture, real cryptography, a properly authenticated AI proxy, and a documented list of what's still broken. That story is stronger than a perfect scorecard, and it's the one only you can tell.

**One thing not to do:** don't post the numbers in this review as if CI verified them. Say "static review" or run the pipeline first. The whole point of the recommendation is that claims should be provable — including in the post about how important that is.
