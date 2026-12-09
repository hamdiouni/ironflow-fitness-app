# IronFlow Remediation — Preflight & Baseline

**Date:** 2026-12-08
**Audit commit:** `6653df12a0934872eb8088993d13b2ff5f439418`
**Working branch:** `arena/6cdb277e-ironflow-fitness-app`
**Execution mode:** **STATIC MODE**

---

## 0. Two constraints that shape this entire program

### 0.1 STATIC MODE — no Flutter/Dart SDK can be installed

| Check | Result |
|:---|:---|
| `flutter --version` | **MISSING** |
| `dart --version` | **MISSING** |
| `java -version` | **MISSING** (required for Android Gradle) |
| `node --version` | v22.22.3 ✅ |
| `npm --version` | 10.9.8 ✅ |
| `python3 --version` | 3.11.2 ✅ |
| `curl https://storage.googleapis.com` | **blocked** (not in egress allowlist) |
| `curl https://dl.google.com` | **blocked** |
| `npm view dart-sdk` | E404 — no Dart SDK on npm |

The Flutter engine artifacts are served from `storage.googleapis.com` and `dl.google.com`. **Neither is reachable from this environment**, so the SDK cannot be downloaded. `npm dart@0.49.0` is an unrelated package (a BDD test runner), not the Dart SDK.

Per §2.2 of the master prompt, this forces **STATIC MODE**: all code and test changes are made, everything is marked **UNVERIFIED**, and the program finishes with the exact commands the owner must run.

**What this means concretely**
- No `flutter pub get`, no `flutter analyze`, no `flutter test`, no build.
- Every "proof" in this remediation is a **written test that has never been executed**.
- The remediation is still valuable — the logic bugs are demonstrable by reading — but **no fix is "Verified"** until the owner runs gate G2/G3.
- Consequently, per §1.12/§6, the coverage floors and test counts **cannot be re-based** in this pass. They remain at the audit-time values.

### 0.2 Branch constraint — `arena/remediation` cannot be created

§1.3 of the master prompt specifies branching `arena/remediation` from `master`. **This session is pinned to `arena/6cdb277e-ironflow-fitness-app`** and cannot create or switch branches. All work is committed to the pinned branch, which is branched from and byte-identical to `master` @ `6653df1`.

**Impact:** the per-issue commit structure and the merge/PR workflow in §4 are preserved (one commit per issue ID), but every commit lands on one branch instead of nine agent branches. The A0/A1…A9 agent split is executed **sequentially** by one actor (§4, "Sequential mode"). This is a deviation from the letter of §1.3 and is logged here rather than silently.

---

## 1. Preflight checks

| # | Check | Result |
|:--:|:---|:---|
| 1 | `git status` clean | ✅ clean at start (two untracked audit docs, now moved into `docs/audit/`) |
| 2 | `git rev-parse HEAD` | `6653df12a0934872eb8088993d13b2ff5f439418` — **matches**, no drift |
| 3 | `git rev-parse --is-shallow-repository` | was `true` → ran `git fetch --unshallow` → now `false`, **221 commits** restored |
| 4 | History rewritten? | **No.** `--unshallow` only fetched; no rewrite performed |
| 5 | Toolchain | see §0.1 → **STATIC MODE** |
| 6 | `flutter pub get` on untouched master | **CANNOT RUN** — see §0.1. P0-1 diagnosis is therefore *static*, see P0-1 below |

### P0-1 diagnosis (static, in lieu of a real `pub get`)

The resolver failure could not be reproduced because Flutter cannot be installed. The static evidence is nonetheless specific and internally consistent:

| Constraint | Value | Source |
|:---|:---|:---|
| `environment.sdk` | `^3.10.7` (= `>=3.10.7 <4.0.0`) | `pubspec.yaml:22` |
| resolved `dart` floor | `>=3.11.0 <4.0.0` | `pubspec.lock` `sdks:` |
| resolved `flutter` floor | `>=3.41.0` | `pubspec.lock` `sdks:` |
| `intl` | **exactly `0.20.2`** | `pubspec.yaml:108` |
| `flutter_localizations` (stable SDK) | requires `intl: ^0.20.3` | flutter/flutter `stable` `packages/flutter_localizations/pubspec.yaml` |

`flutter_localizations` is an SDK package. `pub` cannot override or downgrade it, and an exact pin at `0.20.2` cannot satisfy `^0.20.3`. This is an unresolvable constraint and matches the observed CI failure signature exactly: every run dies at **"Install dependencies"** in both the Flutter job and the iOS job, before any other step runs.

**Confidence: high, but UNVERIFIED.** The owner must confirm with `flutter pub get` on untouched master before the fix is considered proven (command in §4).

---

## 2. Baseline metrics (before)

Recorded from the audit commit. These are the values every later measurement is compared against.

| Metric | Before | Source |
|:---|---:|:---|
| Hand-written Dart files in `lib/` | 499 | `find` |
| Largest hand-written file (lines) | **797** | `find` + `wc -l` |
| Generated Dart files | 81 | `find` |
| Test files (`test/`) | 189 | `find` |
| Test LOC (`test/`) | 47,206 | `wc -l` |
| `integration_test/` files | 5 | `ls` |
| `autoDispose` \| `keepAlive` | **0** | grep |
| `ref.read(` | 211 | grep |
| `ref.watch(` | 301 | grep |
| bare `catch (_)` | **126** | grep |
| word `dynamic` | 883 | grep |
| `Text('…')` literals ≥ 6 chars | **113** | grep |
| `Colors.black\|white\|grey` | 107 | grep |
| `.md` files under `lib/` | 8 | `find` |
| `AppLogger.error(` calls | **0** | grep |
| `AppLogger.debug(` calls | 834 | grep |
| `StateNotifier` in `lib/` | 0 | grep (guard is holding) |
| `.withOpacity(` | 0 | grep (guard is holding) |
| `Semantics(` widgets | 21 | grep |
| ARB keys (all 7 locales) | 122 | parse |
| Hand-localized files | 4 of 26 screens | grep |
| Food catalog entries | 282 | parse |
| — with `fdcId` provenance | 82 (29%) | parse |
| Exercise catalog | 129 (129 unique IDs and names) | parse |
| CI runs total / green | **49 / 0** | GitHub Actions API |
| Coverage (committed baseline) | 69.27 % | `docs/quality/coverage_baseline.json` |
| Coverage (README claim) | 71.73 % | `README.md` |
| Coverage (SCORECARD claim) | 63.40 % | `docs/audit/SCORECARD.md` |

The three coverage numbers are not rounding differences — they are three different measurements presented as one fact. Resolving this is P2-8.

---

## 3. Guard baseline

The ten architecture guards in `test/architecture/architecture_hygiene_test.dart` pass **by construction on this tree**, verified statically:

| Guard | Static check | State |
|:---|:---|:---|
| domain never imports data/presentation | grep of `lib/**/domain/**` imports | ✅ 0 violations |
| no `StateNotifier` | grep | ✅ 0 |
| no `.withOpacity(` | grep | ✅ 0 |
| ≤ 800 lines per hand-written file | max file = 797 | ✅ |
| `Hive.openBox`/`Hive.box` confined | 5 hits, all in allowed files | ✅ |
| `dart:io` confined to `core/platform/*_io.dart` | grep | ✅ |
| screens never touch Hive/SharedPreferences | grep | ✅ |
| mock datasources unreachable in release | grep | ✅ |
| debug routes absent from release table | grep | ✅ |
| retired files absent | grep | ✅ |

**These must stay green through every wave.** Any fix that would need an exception is stopped and escalated (§1.5).

---

## 4. Owner commands (must run after this pass)

```bash
# 1. Confirm or refute the P0-1 diagnosis on UNTOUCHED master
git checkout master && flutter pub get      # expect: version solving failed on intl

# 2. Apply the remediation branch, then:
flutter pub get                              # regenerates pubspec.lock — COMMIT IT
flutter analyze --fatal-warnings

# 3. Regenerate derived code and confirm no drift
dart run build_runner build --delete-conflicting-outputs
git diff --exit-code                         # must be empty

# 4. The suite that has never run
flutter test --coverage --timeout=60s
python3 scripts/check_coverage.py coverage/lcov.info \
  --baseline docs/quality/coverage_baseline.json --fail-on-drop

# 5. Builds
flutter build web --release --dart-define-from-file=config/production.json
flutter build apk --release --split-per-abi

# 6. Backend
cd functions && npm ci && npm test && cd ..

# 7. Secrets
gitleaks detect --no-git -v
```

---

## 5. File inventory created by this pass

| Path | Purpose |
|:---|:---|
| `docs/remediation/PREFLIGHT.md` | this file |
| `docs/remediation/BASELINE.md` | real post-`pub get` measurements (owner fills after step 2) |
| `docs/remediation/REMEDIATION_LOG.md` | one row per issue ID, status + evidence |
| `docs/remediation/FINAL_REPORT.md` | summary, residual risk, owner actions |
| `docs/quality/METRICS.md` | generated metrics (single source of truth) |
| `docs/quality/DEVICE_TEST_PLAN.md` | 30-minute owner checklist |
| `docs/quality/QUARANTINE.md` | quarantined tests (starts empty) |
| `docs/l10n/NEEDS_REVIEW.md` | translation keys awaiting native review |
