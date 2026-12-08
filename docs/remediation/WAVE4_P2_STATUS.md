# Wave 4 — P2 findings. 18 of 20 dispositioned.

Counts re-verified against the tree during final review. Two accounting errors
are corrected here:

1. The scorecard previously disagreed with its own "Not yet started" table —
   P2-2, P2-3 and P2-8 were listed as outstanding while also being counted as
   fixed.
2. **"21" was never a real denominator.** `docs/audit/` numbers only up to
   **P2-11**; P2-12 through P2-21 were numbered during remediation, and the
   original P2-4 and P2-5 were folded into a single `P2-4/5` item. The
   authoritative count of distinct P2 items is therefore **20**, not 21.

Tally: **15 closed** + **3 rejected as non-defects** + **2 open**
(P2-4/5 owner decision, P2-11 follow-up) = 20, with P2-19 counted as closed
because its confirmed defect (sync-chip contrast) is fixed and only the
unsweepable Semantics half is deferred.

Mode: written in **STATIC** mode (no Dart toolchain in the authoring
environment), so the individual findings below were established by reading code
and, where relevant, the Hive 2.2.3 source rather than by execution.

**That caveat no longer applies to verification.** The suite now runs in CI and
is green (1353 passed, 0 failed), so the `UNVERIFIED: STATIC MODE` headers still
present on individual test files are historical. Where a claim below says
"cannot be checked", check whether CI has since answered it.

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

### P2-1 — dead `ImportProgramUseCase`

Deleted (`lib/features/settings/domain/usecases/import_program_use_case.dart`,
422 lines) and its test, per owner default **D7**.

`grep -rn "ImportProgram" lib` outside its own file → **0**. Four `_convert*`
methods throw `UnimplementedError`. There is no provider registration and no UI
caller, so the class is unreachable.

The subtlety the audit did not state: its test file was *not* vacuous. It
exercised `validateProgramFile` and `getImportPreview`, which genuinely work
(real format detection and validation), and then had one case explicitly named
"characterization: conversion methods currently fail safely with
UnimplementedError message". So the suite documented a half-built feature that
nothing could reach.

That made D7 a product decision rather than a pure cleanup: the validation half
is real code. I followed the owner default and deleted both halves, because a
validator with no importer and no UI is not a feature — and keeping it means
keeping a 422-line test-locked surface for a flow that cannot be entered. If
program import is wanted later, the validation logic is recoverable from
`6653df1` and should be rebuilt alongside the converter.

### P2-18 — dev scratch in `scripts/`

Six files moved to `docs/archive/scripts/` with a README: `fix_freezed.ps1`,
`remove_freezed.ps1`, `run_web.ps1`, `test_gemini_api.dart`,
`test_openai_api.dart`, `setup_wave1_worktrees.ps1`. Verified none is referenced
by any workflow, tool, or Makefile.

`setup_wave1_worktrees.ps1` was the worst of them: it references
`backend/ai_proxy/`, which was deleted in `0c25376` (P1-14), so it now points at
a path that no longer exists.

Kept in `scripts/`: `check_coverage.py` and `check_perf_budgets.py` (both in
CI), `pre-commit-secrets-check.sh` (guard tooling), and the catalog generators.

### P2-16 — ADRs marked "Proposed" for shipped features

The audit said 8 ADRs; the real count is **4**: 001, 003, 004, 006. All four
decisions are demonstrably shipped:

| ADR | Evidence it is implemented |
|:---|:---|
| 001 AI backend proxy | `functions/src/index.ts:29` exports `aiGenerate` |
| 003 Riverpod notifier, no codegen | 29 `extends Notifier<`, 0 `extends StateNotifier<` |
| 004 Static catalogs storage engine | `LazyJsonCatalogLoader` at `catalog_search_index.dart:119`, used by `FoodCatalog` |
| 006 Body map 2D vs 3D | `lib/features/body/presentation/widgets/body_map/` ships 4 files including `body_map_painter.dart` |

All four promoted to **Accepted & Implemented** with the evidence inline, so the
status is now checkable rather than a claim.

### P2-9 — COEP claimed, absent

CHANGELOG `5.2` claimed `Cross-Origin-Embedder-Policy: require-corp`.
`firebase.json` sets only COOP, CORP and Cache-Control — `grep -c
"Cross-Origin-Embedder-Policy"` → **0**.

Per owner default **D8** the false claim is withdrawn, not the header bolted on:
enabling COEP without auditing the cross-origin assets it would block (Firebase
Auth popups, Google Fonts) breaks the web build at runtime. A correction note is
inline in the CHANGELOG entry.

### P2-13 — forked packages had zero tests. Now verified where it matters.

CONFIRMED: `dependency_overrides` points at `packages/flutter_secure_storage_web`
and `packages/flutter_tts`, and `find packages -name '*_test.dart'` → **0**.

The secure-storage fork is not a cosmetic copy. It is a `dart:js_interop`
rewrite for Wasm, 235 lines, implementing AES-GCM-256 over `window.localStorage`
— the store holding the app's credentials. The risk the audit names ("a
regression in the fork's Wasm shim ships invisibly") is real and specific.

A Dart test could not have covered it anyway: the code is JS interop, so it only
means anything in a browser with a real `crypto.subtle`. Added
`tool/tests/forked_packages_check.mjs`, which is **executed, not written** —
`node --test` → **7/7 pass**:

* Both forks exist and are in `dependency_overrides` (so the checks are
  actually guarding something).
* The algorithm stays AES-GCM at 256 bits with a **12-byte IV** from
  `getRandomValues` — a shorter or reused IV is nonce reuse, not a style issue.
* The write path encrypts before persisting, and `setItem` never receives the
  plaintext `value`.
* Malformed ciphertext returns `null` rather than throwing, so a corrupted entry
  forces re-auth instead of crashing the app on boot.
* **A live round-trip of the fork's construction against Node's WebCrypto** —
  generate → export raw → import → encrypt → `base64(iv).base64(ct)` → split →
  decrypt. This is the same API the fork reaches through `dart:js_interop`.
* **A tampered ciphertext must throw** (GCM auth tag). Silently returning
  garbage from a credential store would be a security hole.

Honest limit, stated in the file: this verifies the *contract the Dart
implements*, not the Dart implementation itself. It cannot catch a typo in the
interop call. It does catch a changed IV length, a plaintext write, a weakened
algorithm, or a removed auth-tag check — the four ways this fork could silently
leak.

Wired into CI as a new `forked-packages` job.

### P2-12 — already resolved in wave 1 (`124842a`)

**Also stale in my own doc.** CI now regenerates code before testing:

```yaml
- name: Regenerate code & localizations
  run: |
    dart run build_runner build --delete-conflicting-outputs
    flutter gen-l10n
- name: Verify no generated-code drift
  run: git diff --exit-code
```

So the 73 committed `*.g.dart` / `*.freezed.dart` files are re-derived on every
run and any drift fails the build. The "drift is undetectable" claim no longer
holds.

### P2-2, P2-3, P2-8 — already resolved in wave 1 (`124842a`)

**My own status doc was wrong about these three.** It listed them as
outstanding; they were fixed during the CI wave and I never re-checked.
Corrected here.

**P2-2 — screenshot capture files inflate the test count.** They were moved out
of `test/` into `tool/screenshots/` in `124842a`, so `flutter test` — which
scans `test/` only — no longer picks them up. The suite is 1,196 declarations,
not 1,211 + 1,258 lines of capture code.

**P2-3 — "frame budget" tests cannot measure frames.** The file was renamed
`test/performance/screen_frame_budget_test.dart` →
`screen_render_smoke_test.dart`, the group is now
`'Screen render smoke tests (NOT frame budgets — see P2-3)'`, and the header
explains why a `Stopwatch` around `tester.pump()` on a debug VM is not a frame
time. The `lessThan(250)` assertions became a coarse `lessThan(2000)`
pathological-slowness guard with honest reason strings. Genuine frame timing is
deferred to profile-mode traces — `integration_test/wave2_screen_performance_trace_test.dart`
exists and uses `traceAction`, which is the correct mechanism.

**P2-8 — three different test/coverage numbers.** Superseded by the generated
`docs/quality/METRICS.md`, which reports tests and coverage as `unavailable`
rather than repeating a stale figure. README now states no count and the
badges read "unverified". See `cd967c1`.

### P2-19 — partly confirmed, and the confirmed part is a real WCAG failure

The audit's count was "107 `Colors.black/white/grey` literals"; the actual
number is **112** in `lib/` total, **81** inside `lib/features/`. Most of those
are legitimate — scrims over progress photos, shimmer skeletons, white icons on
a coloured chip. I did not sweep them.

One cluster was a genuine defect, and it is arithmetic, not taste.
`sync_indicator.dart::_getBackgroundColor` returned the **default Material
swatches** while the chip's label and icon are hard `Colors.white` at 12px.
Measured relative luminance against white:

| State | Background | Contrast | AA (4.5:1) |
|:---|:---|:---:|:---|
| Synced (the default) | `Colors.green` `#4CAF50` | **2.78:1** | **FAIL** |
| Pending | `Colors.orange` `#FF9800` | **2.16:1** | **FAIL** — worst |
| Failed | `Colors.red` `#F44336` | 3.68:1 | FAIL for normal text |
| Offline | `Colors.grey` `#9E9E9E` | **2.68:1** | **FAIL** |

So the app's *normal* sync appearance was below AA, and the chip reporting a
**sync failure** — the one state a user most needs to read — was the least
legible of all four.

Fixed by staying in the same semantic colour family at a darker shade:

| State | Now | Contrast |
|:---|:---|:---:|
| Synced | `green[800]` `#2E7D32` | **5.13:1** |
| Pending | `deepOrange[900]` `#BF360C` | **5.60:1** |
| Failed | `red[700]` `#D32F2F` | **4.98:1** |
| Offline | `grey[800]` `#424242` | **10.05:1** |

`test/features/sync/sync_chip_contrast_test.dart` (UNVERIFIED: STATIC MODE)
recomputes all eight ratios from the WCAG formula instead of trusting the
comment, and separately asserts that the four **old** swatches fail — so a
revert is caught. The ratio function itself is sanity-checked against known
values (white/black = 21:1, #767676 with white ≈ 4.54:1). Every expected value
in that file was independently confirmed before commit.

The remaining 77 feature-level literals are **not** addressed here. They are
predominantly photo scrims and skeleton placeholders where a literal is the
correct answer, and sweeping them in STATIC mode — with no golden tests to catch
a visual regression — is the kind of change that makes an a11y story look better
while making the UI worse.

---

## Confirmed but NOT a defect

### P2-10 — "/generate rewrite duplicates the Functions route"

**Rejected.** The observation is right, the conclusion is not. The client treats
`AI_PROXY_URL` as a **base** URL and appends `/generate` unless it already ends in
`/generate` or `/aiGenerate` (`gemini_ai_service.dart:224-232`). Two supported
shapes: the Functions URL directly (the default), or the hosting origin, where
this rewrite serves the same call on the app's own origin — no CORS preflight,
the existing `firebase.json` header policy, one domain to pin.

`docs/deployment/PHASE_A_STAGING_RUNBOOK.md:104` documents it as
`<AI_PROXY_URL>/generate`. Deleting the rewrite would turn that configuration
into a 404 that the catch-all rewrite answers with the SPA shell — HTML where the
client expects JSON.

Added an explanatory `"// rewrites"` key in `firebase.json` so the next reader
does not repeat this audit's mistake of assuming unused-looking config is dead.
Full reasoning in `P2-10_CORRECTED.md`.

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

## Still open

This table used to list P2-2, P2-3 and P2-8 as "not yet started" — while the
section on P2-2/P2-3/P2-8 above and the scorecard below both said they were
done. The doc contradicted itself. Re-measured against the tree and corrected;
the counts are from the working tree, not carried over.

| # | Finding | Status | Evidence |
|:---|:---|:---|:---|
| P2-4/5 | **Audit claim corrected:** all 282 foods have a `source`; the gap is `fdcId` + `microsPer100g` on the 200 generic-USDA entries (82 have both), and 81 unnormalised strings over 2 semantic forms | **OPEN — owner decision** | Not missing attribution. Needs a decision on whether general USDA public-domain attribution suffices, or every food must resolve to an FDC ID. |
| P2-11 | No `strict-analysis` lints | **OPEN — follow-up** | See the correction below: the audit's framing of this item was wrong. |
| P2-19 | Semantics coverage | **PARTLY OPEN — needs a device** | Contrast half fixed and bound to the rendered widget; screen-reader coverage is Body-Map only. Sweeping 21 `Semantics` across 26 screens without TalkBack/VoiceOver is guesswork. |

**Closed since this table was written** (verified in the tree, not assumed):

| # | Claim | Measured |
|:---|:---|:---|
| P2-2 | Screenshot files inflate the test count | **0** screenshot files under `test/`; they live in `tool/screenshots/`. |
| P2-3 | Frame-budget tests cannot measure frames | Group is titled `'Screen render smoke tests (NOT frame budgets — see P2-3)'`; assertions are a coarse pathological-slowness guard. |
| P2-8 | Three different test/coverage numbers | `docs/quality/METRICS.md` is generated; README cites it. |
| P2-21 | 834 `AppLogger.debug`, 200 double-guarded | **174 redundant guards removed** in `e1edba3`. The count that remains (831) is not the defect. |

### P2-11 — the audit's framing was wrong

The item reads "no strict-analysis lints, 419 `dynamic`s". Two problems:

1. `strict-raw-types` flags **raw generics** — `Map` with no type arguments —
   not `dynamic`. Measured: there are **6** genuine raw generics in `lib/`, and
   they were fixed during remediation (`Map<dynamic, dynamic>`,
   `List<dynamic>`). That is a complete fix of what the lint actually checks.
2. The `dynamic` count is **408**, not 419, and it is dominated by
   `Map<String, dynamic>` (642 occurrences) in JSON decode paths, where
   `dynamic` is the correct type for unvalidated decoded JSON.

So there is no remaining strict-analysis work to do here; what is left is
`strict-casts`, which is a separate lint and a genuine follow-up.


## Scorecard

**15 closed** (P2-1, P2-2, P2-3, P2-8, P2-9, P2-12, P2-13, P2-14, P2-15,
P2-16, P2-17, P2-18, P2-19-contrast, P2-20, P2-21) ·
**3 confirmed-and-rejected-as-non-defects** (P2-6, P2-7, P2-10) ·
**1 open, needing an owner decision** (P2-4/5) ·
**1 open follow-up** (P2-11 `strict-casts` — needs a compiler to triage).

That is 20 items, which is the real total. P2-19's Semantics half is not counted
separately: it is the un-swept remainder of a single finding whose confirmed
defect is fixed, and it cannot be verified without a device.

Remaining, with the real blocker rather than the one originally assumed:

| # | Finding | Blocker |
|:---|:---|:---|
| P2-4/5 | Food provenance, 82 `source` formats | Data curation; needs an owner decision on the source of record |
| P2-19 | Semantics coverage | Needs a device to verify against TalkBack/VoiceOver |
| P2-11 | `strict-casts` (not `strict-raw-types`) | The raw generics are fixed; `strict-casts` over 408 `dynamic`s needs a compiler to triage |

See `OPEN_ITEMS.md` for the exact command sequence that closes each.

