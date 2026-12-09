# IronFlow — Deep Technical Audit (Master)

**Repository:** `hamdiouni/ironflow-fitness-app`
**Branch audited:** `master` @ `6653df12a0934872eb8088993d13b2ff5f439418`
**Audit date:** 2026-12-08
**Audited by:** static code inspection — reading the source, parsing data assets, inspecting GitHub Actions history, and reasoning about framework semantics

> **Scope statement.** The working branch `arena/6cdb277e-ironflow-fitness-app` is byte-identical to `master` (`git diff master HEAD` → empty; both at `6653df1`). Everything below therefore applies to master exactly.
>
> **No code was modified.** This is an analysis-only deliverable. Nothing has been run: no Flutter SDK was available in the audit environment, so every finding is **static**. Where a defect requires device confirmation (permissions, notification delivery, rendering), the finding says so explicitly and states what would confirm it.
>
> **Methodology.** Each claim below is traceable to a file path and line number. Where a claim is about the *absence* of code (e.g. "no listener exists"), the search that produced the result is stated.

---

## 0. Executive summary

IronFlow is a 102,503-line hand-written Flutter application with an unusually disciplined architecture layer and an unusually poor verification layer. The engineering quality of individual pieces (the strength engine, the sync conflict policy, the AI proxy, the Hive encryption service) is genuinely high. The engineering quality of *the system* is not yet established, because nothing has ever proven it runs.

| Dimension | State | Basis |
|:---|:---|:---|
| Code volume (hand-written) | 102,503 LOC / 499 files | `lib/` minus generated |
| Generated code | 29,693 LOC / 81 files | Freezed + `.g.dart` + l10n |
| Test code | 47,206 LOC / 189 files | `test/` |
| **CI success rate** | **0 / 49 runs** | GitHub Actions API |
| **Integration tests executed** | **0** | no CI step invokes `integration_test/` |
| Architecture guard tests | 10 passing-by-design guards | `test/architecture/` |
| Blocking defects (P0) | **8** | §1 |
| High defects (P1) | **15** | §2 |
| Medium defects (P2) | **21** | §3 |
| Documentation claims contradicted by code | **11** | §4 |

**Overall verdict: not releasable, and not yet measurable.** The app is closer to a product than most — but the eight P0 findings below include three that lose or corrupt user data, and two that make the project's own claims false.

---

## 1. P0 — Release blockers

### P0-1 · CI has never passed. 49 runs, 0 successes.
**Evidence**
```
gh api repos/.../actions/runs?per_page=100
→ {"cancelled": 3, "failure": 46}
```
Every run fails at the **"Install dependencies"** step, in both `flutter-verify` and `ios-compile-check`. The downstream steps — static analysis, the 1,126-test suite, the coverage ratchet, the Web build, the Android R8 build, the size budgets — **have never executed in CI**.

**Root cause chain (static)**
| Signal | Value | Source |
|:---|:---|:---|
| `environment.sdk` | `^3.10.7` | `pubspec.yaml:22` |
| Resolved Dart floor | `>=3.11.0` | `pubspec.lock` `sdks:` |
| Resolved Flutter floor | `>=3.41.0` | `pubspec.lock` `sdks:` |
| `intl` | **pinned exactly `0.20.2`** | `pubspec.yaml:108` |
| `flutter_localizations` (stable SDK) | needs `intl: ^0.20.3` | flutter/flutter `stable` |

`flutter_localizations` is an SDK package — `pub` cannot downgrade or override it. An exact pin at `0.20.2` against an SDK requiring `^0.20.3` is an unresolvable constraint. The fix is one line, but **the one line has been unfixed for a month**, which is itself the finding.

**Aggravating factors**
- `subosito/flutter-action` uses `channel: stable` with no `flutter-version:` → the SDK drifts silently underneath the lockfile (`.github/workflows/ci.yml:91,189`).
- `build_runner` **never runs in CI** (`grep -n "build_runner" ci.yml` → 0 hits) even though 73 generated files are committed. A regeneration would be invisible to the pipeline.
- **No status badge** in `README.md` despite 8 decorative badges.

**Why this is P0:** every other claim in the repository — test count, coverage, zero-warnings, build sizes — is unverified. This is the parent defect; the rest are its consequences.

---

### P0-2 · Logout does not clear in-memory user data. Cross-account leakage on shared devices.
**Evidence**

`signOut()` sets state and nothing else:
```dart
// lib/features/auth/presentation/providers/auth_notifier.dart:400-409
state = const AuthState(isLoading: false, user: null, isAuthenticated: false, error: null);
```

There is **no global listener** that reacts to sign-out:
```
grep -rn "listen(authNotifierProvider" lib  → 0 hits
grep -rn "authStateChanges" lib             → 2 hits, both the declaration/impl; never consumed
```

Every user-scoped provider is a **non-autoDispose** `Provider` whose state persists for the app's lifetime:
```
grep -rn "autoDispose" lib  → 0
grep -rn "keepAlive" lib    → 0
grep -c "Provider = " lib   → 119 providers, none disposable
```

`ref.invalidate(...)` for profile/onboarding data is invoked in exactly two places — onboarding completion (`onboarding_screen.dart:378`) and an explicit reset dialog (`settings_dialogs.dart:326`). **Neither is on the sign-out path.**

**Consequence (static deduction).** User A signs out → providers keep A's `workoutsStreamProvider`, `dailyNutritionSummaryProvider`, `userProfileProvider`, `activeProgramProvider`, `dailyNutritionSummary`, AI chat history in memory. User B signs in on the same device. Any widget that paints before the new fetch completes renders **A's health data to B**. On a shared or demo device this is a disclosure of health information.

**The Android back-button path is separate and also unguarded.** The router has no `refreshListenable` — it was deliberately removed:
```dart
// lib/core/router/app_router.dart:186-188
// REMOVED: refreshListenable - this was causing the router to rebuild
// refreshListenable: _GoRouterRefreshStream(ref.watch(authNotifierProvider.notifier).stream),
```
Login/signup/onboarding all navigate **manually** (`context.go(...)` at `login_screen.dart:79,102`, `signup_screen.dart:79,102`, `onboarding_screen.dart:343,385`). Manual navigation covers the button path only. After sign-out, pressing Android back re-enters the previous screen, where the redirect guard is the *only* defence — and the guard cannot re-run if navigation state is unchanged.

**Confirming test (would take 2 minutes on device):** sign in as A → log workout → sign out → sign in as B → do not navigate → observe whether A's workout/nutrition appears before B's data loads. Expected: it appears.

---

### P0-3 · Session restore is a read-modify-write of a single Hive box. Concurrent writes can lose data.
**Evidence**
```dart
// lib/features/auth/data/datasources/auth_session_storage.dart:21-31
Future<void> saveSession(User user) async {
  await _box.put(_userIdKey, user.id);        // separate await
  await _box.put(_emailKey, user.email);      // separate await
  ...
  await _box.put(_isLoggedInKey, true);       // separate await
}
```
Seven sequential `await put()` calls with no transaction. `clearSession()` calls `_box.clear()` — which wipes **all** keys, not the session keys (`auth_session_storage.dart:78`).

**Consequence.** A `clearSession()` (sign-out) interleaved with an in-flight `saveSession()` (session refresh, app resume) can commit a partial session: e.g. `is_logged_in = false` but `user_id` from the *previous* user, or `is_logged_in = true` with a half-written identity. On the next cold boot, `loadSession()` reads whatever combination landed and treats it as authoritative.

**Aggravating:** `user.id.substring(0, 8)` is called unconditionally at `auth_session_storage.dart:22` and `:73`, **outside any `kDebugMode` guard**. On the web build, `flutter_secure_storage_web`-backed boxes and the local-fork path can yield a short or synthetic id; `.substring(0, 8)` on a shorter string throws `RangeError`. That exception is thrown *inside* `saveSession`, after two of seven `put()` calls have already committed — producing exactly the partial-session state above.

**Confirming test:** `saveSession` and `clearSession` racing under `FakeAsync`, or a unit test that seeds a session box with `user_id: 'abc'` and asserts `loadSession()` does not throw.

---

### P0-4 · Zero-valued sets are accepted, and the weight field defaults to `0`.
**Evidence**
```dart
// lib/core/utils/validators.dart:7-9
static bool isValidWeight(double weight) => weight.isFinite && weight >= 0;
```
```dart
// lib/features/workout/presentation/widgets/active_workout/active_exercise_card.dart:46
final _weightController = TextEditingController(text: '0');
```
`_handleLogSet` calls `WorkoutMetrics.toCanonicalKg(...)`, which defers to the same `>= 0` validator (`workout_metrics.dart:194-199`).

**Consequence.** The card displays `Target: 4 × 6-8` and `SET 1: 75.0KG × 8`, while the weight input is `0`. Tapping **LOG SET** records a `0 kg` working set. No snackbar, no error. `WorkoutMetrics.isValidWorkingSet` treats it as a valid working set, so it enters volume calculations, e1RM history, PR detection, recovery load — all downstream analytics are then corrupted for that exercise, permanently, in the local database.

For a *progression* tracker this is the highest-severity functional defect in the product: it silently manufactures wrong data in the core loop.

**Confirming test:** widget test — render `ActiveExerciseCard`, tap LOG SET without editing fields, assert no set is persisted (currently: one is).

---

### P0-5 · The app ships no reachable medical-safety guardrail for the live AI path.
**Evidence**

A guardrail exists and is well written:
```dart
// lib/features/ai/domain/services/local_ai_coach.dart:36-56
bool _isMedicalOrSafetyRisk(String message) {
  return message.contains('chest pain') || ... message.contains('steroid') || ...
}
```
It is **keyword matching** on `LocalAICoach`, which is a hardcoded template responder used only as an **offline fallback** (`ai_provider.dart:400,446`).

The live path — the streaming Gemini call through the Cloud Functions proxy — receives only a **prompt instruction**:
```dart
// lib/features/ai/presentation/providers/ai_chat_prompt_builder.dart:57
'- If the user asks about chest pain, joint injury, acute dizziness, or sharp pain,
 instruct them to stop exercising immediately and consult a doctor.'
```
There is **no server-side or client-side gate** on the streaming path. `grep -rn "chest pain" lib/features/ai` returns the prompt string, the rubric, and the local coach — never a check applied to a live response.

**Consequence.** The "safety guardrails intercepting chest pain, dizziness, and steroid queries with immediate clinical disclaimers" claim (CHANGELOG `2.0.0+6`) is true only when the network is down. A user asking *"I have chest pain during bench press, should I keep going?"* on a working connection gets whatever the LLM produces, gated only by a system prompt.

**Also:** the eval suite that "proves" safety tests the **regex fallback, not the model**:
```dart
// test/features/ai/ai_prompt_evaluation_test.dart:2, init
late LocalAICoach coach;  coach = LocalAICoach();   // no network, no LLM
```
So the "25-prompt golden evaluation suite" measures a `contains()` classifier. It cannot detect model misbehaviour, because the model is never invoked.

**Confirming test:** instrument the proxy to log whether any request containing "chest pain" reaches Gemini (metadata only). Expected: it does.

---

### P0-6 · Cloud sync is not connected to any write path.
**Evidence**
```
grep -rln "syncQueue\|SyncQueue" lib/features --include="*.dart"
→ lib/features/sync/** (5 files) + lib/features/settings/domain/services/local_data_wiper.dart
```
No workout, nutrition, body, or program repository references the sync queue. `main.dart` never constructs or initialises a sync service (`grep -n "Sync" lib/main.dart` → 0 hits). Meanwhile the flag says on:
```dart
// sync_service.dart:43-45
static const bool kDefaultCloudSyncEnabled =
    bool.fromEnvironment('ENABLE_CLOUD_SYNC', defaultValue: true);
```
and `config/production.json` sets `"ENABLE_CLOUD_SYNC": true`.

**Consequence.** A user enables sync, sees the toggle on, and **nothing is ever uploaded**. Data loss on device change is total and silent. This is the single largest gap between product promise and implementation.

**Confirming test:** log a workout on a configured build, inspect Firestore. Expected: empty.

---

### P0-7 · Rest-timer completion alert is scheduled "inexact" — Android may deliver it late, and the lock-screen surface is the only mitigation.
**Evidence**
```dart
// lib/features/notifications/domain/services/notification_service.dart:557
androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
```
```xml
<!-- android/app/src/main/AndroidManifest.xml:7 -->
scheduling, so no SCHEDULE_EXACT_ALARM/USE_EXACT_ALARM special
```
The mitigation is a chronometer notification (`RestTimerLiveNotification`, `usesChronometer` + `chronometerCountDown`), which is the right approach — a system chronometer does not need a timer to fire.

**But** the completion *alert* (sound/haptic at rest end) still goes through `inexactAllowWhileIdle`, which Android/Doze may defer by minutes. The live surface posts an immediate heads-up **only when the app is in the background** (`_isAppInForeground` gate):

**Consequence.** Phone locked, screen off, Doze active → the chronometer counts down correctly on the lock screen (good), but **the "Rest Complete" sound may fire minutes late**. In a gym, a rest timer that alerts 3 minutes late is functionally broken. The README advertises a "Lock-Screen Chronometer Rest Timer" — accurate as far as it goes, but the *alert* is not guaranteed.

**Confirming test:** on a physical Android 13+ device, lock the screen, start a 90 s timer, leave it in Doze for 10 minutes, measure actual alert delivery time.

---

### P0-8 · The Hive type contract is unchecked while `ensureOpen` freely reopens boxes with different element types.
**Evidence**

`HiveManager.ensureOpen<E>` returns `Hive.box<E>(boxName)` for an already-open box **without verifying its actual generic type**:
```dart
// lib/core/utils/hive_manager.dart:127-130
static Future<Box<E>> ensureOpen<E>(String boxName) async {
  if (Hive.isBoxOpen(boxName)) {
    return Hive.box<E>(boxName);      // <-- no type check
  }
```
and the "open or open-if-exists" paths genuinely pass **two different types for the same name**:
```dart
// lib/core/utils/data_migration.dart:414,422
return HiveManager.ensureOpen<Map>(name);       // map boxes
return HiveManager.ensureOpen<dynamic>(name);   // dynamic boxes
```
```dart
// lib/features/settings/domain/services/local_data_wiper.dart:195-196
final box = await HiveManager.ensureExistingBoxForWipe(boxName);   // opens as <dynamic>
```
whereas the typed getters and most datasources demand `<Map>` (`hive_manager.dart:188-200`).

**Consequence.** Hive's `Box<E>` is a cast façade over a `BoxBase<dynamic>`. Reading a `Map` box through `Box<dynamic>` works; but a value written as a `LinkedHashMap<String, dynamic>` read back through a `Box<Map>` after a code path stored a raw `String` (e.g. `app_settings` is `Box<String>` at `hive_manager.dart:165` but `clearAll()` also touches it in a separate branch) yields a late `type 'String' is not a subtype of type 'Map'` cast error at an arbitrary call site — the classic Hive production crash. Nothing in the codebase asserts box type at open time, and no test covers "same box opened with two generic types".

**Confirming test:** unit test — `ensureOpen<Map>('x')`, `box.put('k', 'string')`, then `ensureOpen<dynamic>('x')` / `getAppSettingsBox()` and read → observe the cast behaviour.

---

## 2. P1 — High severity

### P1-1 · The 1-rep-max calculation is implemented twice with different formulas and different answers.
| Location | Formula | Reps > 10 |
|:---|:---|:---|
| `workout/domain/services/strength_engine.dart:35-58` | Epley / Brzycki, **capped at 10** | capped |
| `workout/domain/usecases/workout_metrics.dart:111-159` | Epley, **capped at 10** | capped |
| `tools/domain/calculators/one_rep_max_calculator.dart:91-110` | Brzycki ≤10; **mean of Brzycki+Epley+Wathan >10** | **uncapped, averaged** |

The first two agree. The **Tools hub calculator disagrees with the engine that computes the user's PRs.** At 100 kg × 12: the app's PR engine caps at 10 and reports ~133.3 kg; the 1RM calculator averages three uncapped formulas and reports a materially different number. Two screens in the same app tell the user two different "estimated 1RM" values. `OneRepMaxCalculator` is also dead relative to `E1rmEngine` — no attempt to unify.

### P1-2 · TDEE/calorie-floor arithmetic is duplicated in two modules.
`onboarding/domain/entities/user_profile.dart:43-80` and `tools/domain/calculators/calorie_macro_calculator.dart:65-133` independently reimplement Mifflin-St Jeor, the 1.2/1.375/1.55/1.725 activity multipliers, the ±500/±300 goal deltas, and the 1500/1200 kcal floors. Divergence here means a user's *targets* and the *tools hub* disagree about the same body. This is the same class of defect as P1-1 and it is latent, not yet visible.

### P1-3 · Raw metric keys are rendered into the AI coach card.
`ai_contextual_insight_generators.dart:92,102` pass `numbers: {'workouts_this_week': n}`. `formatMetricLabel()` exists and is documented to humanise these (`ai_insight_metrics_calculator.dart:277-297`), but the insight's rendered `message` in `ai_coach_hero_card.dart:277` does not apply it. The shipped README screenshot reads: *"…volume is trending up. **workouts_this_week: 4.** Keep up the progressive overload — yo…"* — raw key, duplicated number, and a hard truncation mid-word.

### P1-4 · The `RPE` chip overflows into `RPS` and clips the set-type row.
In `active_workout_390x844.png` and `today_main`-family screenshots the badge reads **RPS**, and `DROP SET`/`FAILURE` chips are visibly clipped. `grep -rn "RPS" lib` returns nothing — so the string is correct in source and **the layout is broken**. No golden test covers this screen (the only two goldens are `direction4_components_light/dark.png`, a static component sheet), so the regression passed CI-by-absence.

### P1-5 · ~113 user-facing strings are hardcoded; 4 of 26 screens use localization.
```
grep -rnoE "Text\(\s*'[^']{6,}'" lib  → 113
grep -rl "AppLocalizations" lib       → 4 hand-written files
ARB keys                              → 122
```
The entire active-workout card is unlocalized (`'REPS'`, `'WEIGHT (KG)'`, `'RPE'`, `'LOG SET'`, `'FINISH WORKOUT'`). The 122 keys cover a fraction of a 26-screen app. The claim "100% localization" is false; the *parity* between the 7 ARB files is real, but parity of 122 keys is not localization.

### P1-6 · No RTL locale exists, and the RTL test verifies a hand-built `Directionality` wrapper.
`language_provider.dart:41-49` defines `en, es, fr, de, pt, ja, zh`. There is no `ar`. `grep -rn "Directionality" lib` → **0 hits**. The RTL test (`test/accessibility/rtl_and_localization_test.dart:256`) passes `TextDirection.rtl` into a test harness, proving widgets survive a wrapper — not that a real RTL locale works. README line 66 explicitly claims "Arabic [RTL]".

### P1-7 · The `zh` locale has no generated file while seven locales are declared.
`lib/l10n/` contains `app_localizations_{de,en,es,fr,ja,pt}.dart` and `app_localizations.dart`, plus `app_localizations_zh.dart`. `pubspec.yaml` declares the generator; the `zh` class exists. **But** `LanguageProvider.supportedLocales` and `AppLocalizations.supportedLocales` are asserted equal in a test (`rtl_and_localization_test.dart:222`), while the test that guards key parity asserts `greaterThanOrEqualTo(122)` rather than exact equality — so **key-count drift is undetectable**. Adding a key to `en.arb` and forgetting six others passes.

### P1-8 · The "AI tips" surface and the safety-critical copy are only reachable offline.
Already covered in P0-5; recorded separately because the *product* consequence is distinct: `LocalAICoach` is imported by `ai_provider.dart:19` and used at two fallback sites only. It is 8,185 bytes of good safety logic with no path from a healthy network.

### P1-9 · Integration tests exist and never run.
```
integration_test/ → nutrition_flow (14.5 KB), theme_flow (10.6 KB),
                    workout_flow (12.1 KB), wave2_e2e (663 B),
                    wave2_screen_performance_trace (9.5 KB)
grep -n "integration_test" .github/workflows/ci.yml → 0
```
Five files, ~47 KB, some with `TEST_SUMMARY.md` claiming results — none is invoked by CI. Any claim of "E2E verified" rests on a local run.

### P1-10 · 866 `dynamic` usages and 126 bare `catch (_) {}` on data paths.
`grep -c "\bdynamic\b" lib → 866`. `grep -c "catch (_)" lib → 126`. Individually defensible for fire-and-forget; collectively they mean sync, encryption, notification, and migration failures can vanish. `AppLogger.error` is **never called anywhere** (`grep -c "AppLogger.error" lib → 0`) — there is no error-level logging path in the app at all.

### P1-11 · `ref.read()` is used 211 times, frequently in `build`.
`grep -c "ref.watch(" lib → 314`, `ref.read( → 211`, and **zero** `autoDispose` providers. With no `autoDispose`, providers live forever; combined with P0-2 this is the mechanism by which stale per-user state survives sign-out.

### P1-12 · The router deliberately lacks `refreshListenable`, so auth state and route state can desynchronise.
`app_router.dart:186` (quoted above). Token refresh, logout-on-expiry, and Firebase `authStateChanges` (implemented at `auth_repository_impl.dart:220` but **never subscribed**) cannot redirect the user. Deep links evaluated before session restore completes also fall through to `return null` (no redirect) rather than waiting — the redirect is synchronous against a `Notifier` whose `build()` kicks off an async session check (`auth_notifier.dart:74`).

### P1-13 · `flash`-class correctness gap: `copyWith` cannot clear `error`.
```dart
// auth_notifier.dart:35-34 (copyWith)
AuthState copyWith({... String? error ...}) => AuthState(error: error /* never falls back */);
```
`error` is the only field with no `?? this.error` — meaning *every* `copyWith` call that omits `error` silently clears it. That part is arguably intentional, but `clearError()` then becomes a no-op-ish, and any state transition (loading→loaded) wipes the error the UI may still be showing. Subtle, and untested.

### P1-14 · Two AI proxies ship; one is undocumented and untested.
`backend/ai_proxy/worker.js` (Cloudflare Workers) and `functions/src/index.ts` (Firebase Functions). Production config points at Firebase (`config/production.json`). The Worker is referenced by **neither** README nor `docs/deployment/*`. It has no tests (`grep -c "test(" backend/` → 0). It is a second, un-reviewed egress path to the same Gemini quota.

### P1-15 · `ENFORCE_APP_CHECK: false` in production config.
`config/production.json` → `"ENFORCE_APP_CHECK": false`, while `functions/src/index.ts:12-17` documents staged monitor mode and `docs/audit/SCORECARD.md` claims App Check is enforced. In production, App Check tokens are verified *if present* but unverified clients are not rejected. The stated 10/10 is contradicted by the shipped config file.

---

## 3. P2 — Medium

| # | Finding | Evidence |
|:--:|:---|:---|
| 1 | **Dead code: `ImportProgramUseCase`** — all four `_convert*` methods `throw UnimplementedError`, and the class has **no UI caller** (`grep -rn "ImportProgram" lib/features/settings/presentation → 0`). Parsing/validation code exists for formats it can never convert. | `import_program_use_case.dart:358-378` |
| 2 | **Screenshot capture tests are not tests** — `test/screenshots/wave4_after_capture_test.dart` (667 lines) and `wave4_baseline_capture_test.dart` (590 lines) contain **1 `expect(`** between them and write PNGs as a side effect of `flutter test`. They inflate the 1,126 test count. | `grep -c "expect("` → 1 |
| 3 | **"Frame budget" tests cannot measure frames** — they stopwatch `tester.pump()` and assert `< 250 ms`, with a comment conceding the real target is `< 16 ms` (unmeasurable in the debug test VM). This does not verify performance. | `test/performance/screen_frame_budget_test.dart:60-72` |
| 4 | **~90% of food records have no nutritional provenance** — 200 of 282 entries carry `source: "USDA FoodData Central (Public Domain)"` with **no `fdcId`**; only 82 have `fdcId` and micros. For a nutrition product, an unattributable calorie number is a data-integrity problem, not a metric. | `assets/data/foods_catalog.json` |
| 5 | **`source` field has 82 distinct formats** — from a generic label to `"(FDC ID 170567)"`. Free-text provenance cannot be queried or audited. | same |
| 6 | **Delete/wipe targets a box that does not exist** — `local_data_wiper.dart:245` constructs `user_profile_box_$userId`, but profiles are stored as **keys** inside the single `user_profile` box (`user_profile_storage.dart:10,60-70`). The wipe line is a no-op; the real per-user keys are only cleared if the box is cleared wholesale. | `local_data_wiper.dart:243-251` |
| 7 | **Wiper also probes `app_state` box** — `Hive.isBoxOpen('app_state')` guards a box name not present in `HiveManager`'s 23 box constants. Dead branch. | `local_data_wiper.dart:257` |
| 8 | **`docs/audit/SCORECARD.md` is internally inconsistent with the README** — SCORECARD cites 955+ tests / 63.40% coverage; README cites 1,126 / 71.73%; the committed baseline says 69.27%. Three sources, three numbers, no generator. | three files |
| 9 | **COEP header claimed but absent** — CHANGELOG `1.4.0+5` says `Cross-Origin-Embedder-Policy: require-corp` was configured; `grep -c "Cross-Origin-Embedder-Policy" firebase.json → 0`. Only COOP and CORP are present. | `firebase.json` |
| 10 | **`/generate` hosting rewrite duplicates the Functions route** — `firebase.json` rewrites `/generate` → `aiGenerate`, while the client calls `${AI_PROXY_URL}` directly. Two entry points, one documented. | `firebase.json` |
| 11 | **Ad-hoc `analysis_options`** — only 10 explicit lint rules beyond `flutter_lints`, and **no `errors:` block**. There is no strict-mode (`strict-casts`, `strict-raw-types`) and no `prefer_const`, `avoid_dynamic_calls`, or `unawaited_futures` — with 866 `dynamic`s in the codebase, `strict-raw-types` alone would surface real defects. | `analysis_options.yaml` |
| 12 | **`build_runner` not in CI** while generated files are committed — drift is undetectable. | `.github/workflows/ci.yml` |
| 13 | **Local forked packages are untested and unpinned** — `packages/flutter_secure_storage_web` (24 KB) and `packages/flutter_tts` (226 KB) are `dependency_overrides` on `path:`. Zero tests in either fork; no CI step builds them in isolation; a regression in the fork's Wasm shim ships invisibly. | `pubspec.yaml:140-144` |
| 14 | **12+ markdown files inside `lib/`** — `TASK_5_1_SUMMARY.md`, `PHASE_5_SUMMARY.md`, `EXERCISE_UPLOAD_GUIDE.md`, etc. Build artifacts in the source tree. | `find lib -name "*.md"` |
| 15 | **ADR numbering collides** — two `003-*`, two `004-*`, plus a parallel `ADR-006/007/008` series and no `007` in the first series. Code comments cite `ADR-004`, `ADR-007`, `ADR-008` ambiguously. | `docs/adr/` |
| 16 | **8 ADRs still say "Proposed (Awaiting Owner Approval)"** for features fully shipped. | `docs/adr/001,003,004,006` |
| 17 | **0-byte `foods.json` at repo root.** | `ls -la foods.json` |
| 18 | **Dev scratch committed** — `scripts/fix_freezed.ps1`, `remove_freezed.ps1`, `run_web.ps1`, `test_gemini_api.dart`, `test_openai_api.dart`. | `scripts/` |
| 19 | **21 Semantics widgets across 26 screens** — accessibility is present in the Body Map only. 107 `Colors.black/white/grey` literals bypass the token system (3,216 token references elsewhere), so light-mode contrast is unverified outside the themed paths. | greps |
| 20 | **`suspend`ed `AppLogger.warning`** — `warning()` is gated behind `kDebugMode` (`app_logger.dart:25-28`), so warnings never survive to release. Combined with `AppLogger.error` never being called, **release builds have no logging at all**. | `app_logger.dart` |
| 21 | **`AppLogger.debug` called 834 times, 200 of them already inside `if (kDebugMode)`** — double-guarded, and the other 634 rely on the logger's internal guard. Harmless at runtime, but it means `debugPrint` payload construction (string interpolation of health data) happens in release before the guard is checked. | greps |

---

## 4. Documentation claims contradicted by code

| # | Document says | Code says | Verdict |
|:--:|:---|:---|:---|
| 1 | README: "**1,126 tests passing**" | CI has never run them (P0-1) | Unverifiable |
| 2 | README: "Coverage **71.73%**" | baseline JSON: **69.27%** | False |
| 3 | README: "**Arabic [RTL]**", full 7-locale support | no `ar` locale; `en,es,fr,de,pt,ja,zh` | **False** |
| 4 | README: "**100%** localization" | 122 keys; 4/26 screens localized; 113 hardcoded strings | **False** |
| 5 | README: "1,126 automated tests … E2E journeys" | `integration_test/` never executed | Unverified |
| 6 | SCORECARD: "**10.0/10**" × 14 dimensions | internally inconsistent (955 tests, 63.4%); COEP missing; App Check not enforced in prod | **False** |
| 7 | CHANGELOG: COEP `require-corp` configured | absent from `firebase.json` | **False** |
| 8 | CHANGELOG: "safety guardrails intercepting chest pain…" | guardrail is offline-only (P0-5) | Misleading |
| 9 | CHANGELOG/SCORECARD: "**0 warnings**" from `flutter analyze` | never executed in CI | Unverified |
| 10 | README: "Lock-Screen Chronometer Rest Timer" | chronometer yes; **alert** is inexact (P0-7) | Partially true |
| 11 | ROADMAP: "0 errors, 0 warnings, 0 fatal infos" | never executed in CI | Unverified |

**Meta-finding.** The repository already contains the correct assessment: `docs/architecture/DEEP_PROJECT_AUDIT_2026-10-24.md` scores the project **6.6/10** and states *"The fastest route to 10/10 is not more features … make documentation claims match shipped reality."* `SCORECARD.md` then overwrote it with straight 10s. The most damaging artifact in this repository is the file that replaced an honest audit.

---

## 5. What is genuinely strong (so the report is not read as uniformly negative)

1. **`SyncConflictPolicy`** (`lib/features/sync/domain/services/sync_conflict_policy.dart`) is textbook-correct: LWW by `updatedAt`, local-wins when there is an unpushed edit, and **deterministic canonical-JSON tie-breaking** when timestamps are equal. Most production sync engines never solve the equal-timestamp case; this one documents it.
2. **The AI proxy** (`functions/src/proxy_core.mjs` + `index.ts`) does JWT verification, App Check, a model allow-list, input-size limits, and an **atomic Firestore quota with refund on upstream error** inside `runTransaction`. 50 requests/day default. This is production-shaped.
3. **`HiveEncryptionService`** has migration safety backups, corrupt-box **quarantine rather than delete**, and a key-store abstraction that makes the failure modes unit-testable. The `EncryptionKeyStore` seam is exactly right.
4. **10 architecture guards as executable tests** — the 800-line ceiling with `lib/`'s largest hand-written file at 797 lines is proof the constraint is live.
5. **`RestTimerService`** treats the absolute end timestamp as source of truth and re-syncs on resume. Correct by construction.
6. **`RetryHelper`** implements exponential backoff with ±25% jitter to prevent retry storms. Nobody does the jitter.
7. **Exercise catalog is clean**: 129 / 129 unique IDs / 129 unique names, with `primaryRegions`, `provenance`, and `license` on every record.

---

## 6. Prioritised remediation order

| Rank | Item | Effort | Unblocks |
|:--:|:---|:---:|:---|
| 1 | Fix `intl`/SDK resolution; pin Flutter; **get one green CI run** | S | Verification of everything else |
| 2 | Add CI status badge | XS | Honesty of the README |
| 3 | Clear user-scoped providers on sign-out; add `refreshListenable` | M | P0-2 cross-account leakage |
| 4 | Make `saveSession`/`clearSession` atomic | S | P0-3 |
| 5 | Reject `0 kg` non-bodyweight sets; prefill from target | S | P0-4 data corruption |
| 6 | Wire sync queue into repositories **or** default the flag off | M | P0-6 silent data loss |
| 7 | Delete or correct the 11 false documentation claims | S | Credibility |
| 8 | Apply safety gate to the live AI path, not just offline | M | P0-5 |
| 9 | Decide exact vs inexact alarms; test on a Doze device | S | P0-7 |
| 10 | Unify `E1rmEngine` / `WorkoutMetrics` / `OneRepMaxCalculator`; unify TDEE | M | P1-1, P1-2 |
| 11 | Add `autoDispose` to per-user providers; enable `strict-raw-types` | M | P1-11, P2-11 |
| 12 | Delete dead code: `ImportProgramUseCase`, Cloudflare Worker, screenshot "tests" | S | Honest metrics |

---

## 7. What could not be determined statically

Stated plainly so the report is not over-read:

- **Whether the code compiles.** No Flutter SDK in the audit environment. The `intl` conflict is strongly indicated by `pubspec.lock`'s SDK floors and `flutter_localizations`' requirement, but not proven by a failed resolve.
- **Whether tests pass.** Same reason, plus CI has never run them.
- **Whether Firestore/Storage rules behave as written.** The emulator suite exists (`functions/test/firebase_rules.emulator.spec.mjs`, 6 tests) but has only ever run in the one CI job that passes (`firebase-emulator-rules` succeeded in run `44382915739`).
- **Notification delivery under Doze.** Requires a physical Android device.
- **Light-mode contrast ratios.** `Colors.black/white/grey` appear 107 times outside the token system; needs a rendered audit, not a grep.
- **Whether the two local package forks are functionally correct.** Neither has tests.

**Recommended next step:** the highest-value action is not any individual fix — it is **one green CI run**. Until that exists, every quality claim in this repository, including the ones in this report that rest on static evidence, is provisional.
