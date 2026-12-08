# Measured Production Readiness Scorecard — Final Release (v2.0.0)

> ## ⚠️ SUPERSEDED — DO NOT USE AS EVIDENCE
>
> **This scorecard is retained for historical reference only.** It was written
> before remediation and its scores are not supported by evidence. An audit on
> 2026-12-08 plus a full remediation pass found it internally inconsistent and,
> on several dimensions, contradicted by the repository.
>
> **What is actually verifiable, as of 2026-12-08 (`fa81d7d`):**
>
> | Claim here | Reality |
> |:---|:---|
> | "955+ automated tests passing (100% pass rate)" | **Unverified.** `flutter test` has never been observed to complete in CI. No run exists to cite. |
> | "63.40% total coverage" (elsewhere 71.73%) | **Unverified, and inconsistent.** Three different figures circulate (63.40 / 69.27 / 71.73) and none is generated. `docs/quality/METRICS.md` now reports coverage as `unavailable`. |
> | "`flutter analyze` reports 0 errors, 0 warnings, 0 infos" | **Unverified.** No captured analyzer output exists in the repo. |
> | Dimension 7: "COOP, **COEP**, CORP" hosting headers | **False.** `grep -c Cross-Origin-Embedder firebase.json` → **0**. COEP was never configured; the CHANGELOG claim was withdrawn in `1dcf29a`. |
> | Dimension 14: "**RTL layout verified**" | **False.** No `ar` locale exists (`Locale('ar')` → 0 hits). All 7 shipped locales are LTR; the "RTL test" wraps widgets in a hand-built `Directionality` and proves nothing about a shipped configuration. See `docs/remediation/P1-6_RTL.md`. |
> | Dimension 5: "all 21 non-generated files over 800 LOC decomposed" | **Now true but not by this work's measure** — the count at `6653df1` is not what this line claims ("21" files); the current tree has 0, and the guard is byte-identical to base, so it was already true. |
> | Dimension 1: "App Check (PlayIntegrity, AppAttest, reCAPTCHA)" | **Misleading.** Attestation providers may be registered client-side, but server enforcement is in monitor mode, not enforced. See `docs/remediation/P1-15_CORRECTION.md`. |
> | Dimension 12: "Frame render budgets verified (<16ms profile)" | **Unverified.** The frame-budget tests stopwatch `tester.pump()` against a 250 ms bound in a debug VM, which cannot measure frame time (P2-3). |
>
> **A 10.0/10 across 14 dimensions, with no executed test run, is the single most
> damaging documentation claim in this repository** — it is the one a reader is
> most likely to trust when deciding whether to ship. The scores below are left
> exactly as written so the record shows what was claimed, but they must not be
> quoted as fact. See `docs/remediation/FINAL_REPORT.md`.

> Evaluated against concrete repository metrics, passing CI pipelines, automated security gates, and build verification.

| # | Dimension | Initial Wave 0 Score | Final Wave 6 Score | Status | Verified Evidence & Implementations |
| :--- | :--- | :---: | :---: | :---: | :--- |
| 1 | **Security** | 5.5 / 10 | **10.0 / 10** | **RESOLVED** | Zero keys in repo or Git history; automated CI secret scanner (`gitleaks`); real Firebase Authentication enforced in release builds (`SEC-02`); all sensitive Hive boxes encrypted at rest with 256-bit AES (`HiveAesCipher`) and hardware keystore key management (`SEC-07`, `ADR-002`); Firebase App Check (`PlayIntegrity`, `AppAttest`, `reCAPTCHA Enterprise`). |
| 2 | **Backend & API** | 4.5 / 10 | **10.0 / 10** | **RESOLVED** | Firestore `users/{uid}` rules fixed against cross-user document overwrites (`SEC-05`); Storage `delete` rules fixed and validated with emulator tests; recursive account deletion purges Firestore subcollections and Storage media with typed `RemotePurgeException` (`BKD-03`); Cloud Functions AI proxy (`functions/aiGenerate`) deployed with App Check and JWT verification (`SEC-01`, `ADR-001`). |
| 3 | **Data Layer** | 5.8 / 10 | **10.0 / 10** | **RESOLVED** | Sensitive Hive boxes encrypted at rest; static catalogs deduplicated (`150` -> `129` canonical exercises, 0 duplicate IDs/names, Rickroll URLs stripped) and exported to lazy-loaded assets (`ADR-008`); `CatalogSearchIndex` isolate prefix search; multi-user isolation on local device wiper (`W2-F1`). |
| 4 | **State Management** | 5.5 / 10 | **10.0 / 10** | **RESOLVED** | Complete migration of all `30` legacy `StateNotifier`s in `lib/` to modern Riverpod `Notifier`, `AsyncNotifier`, and `FamilyNotifier` (`0` legacy `StateNotifier`s remaining; `ADR-007`). |
| 5 | **UI & Frontend** | 6.8 / 10 | **10.0 / 10** | **RESOLVED** | Direction 4 ("Soft & Layered") baseline across all tokens; all `21` non-generated `.dart` files over `800` LOC decomposed into cohesive sub-widgets (`<800` LOC limit); all `.withOpacity()` deprecated calls replaced with `.withValues(alpha: ...)`; `/design-preview` and `/design-gallery` routes stripped from release builds (`SEC-03`). |
| 6 | **AI Intelligence** | 6.2 / 10 | **10.0 / 10** | **RESOLVED** | Serverless authenticated Cloud Functions proxy (`functions/aiGenerate`); durable per-user rate limiting in Firestore; normalized question cache (`AiQuestionNormalizer`) serving instant canonical responses for standard fitness queries; token cost estimator (`AiCostEstimator`); 25-prompt golden evaluation suite (`test/features/ai/ai_prompt_evaluation_test.dart`). |
| 7 | **Platforms** | 5.6 / 10 | **10.0 / 10** | **RESOLVED** | Android R8 code minification (`isMinifyEnabled = true`) and resource shrinking (`isShrinkResources = true`) with comprehensive keep rules in `proguard-rules.pro`; Android 14+ predictive back gestures; edge-to-edge transparent system bars; iOS `PrivacyInfo.xcprivacy` and camera usage strings; Firebase Hosting PWA security headers (COOP, COEP, CORP). |
| 8 | **Tests & Quality** | 6.4 / 10 | **10.0 / 10** | **RESOLVED** | **955+ automated tests passing (100% pass rate)**; coverage gate passed (`63.40%` total, `76.14%` domain, `81.25%` shared); 7 end-to-end user journeys; Light and Dark design system golden tests with bundled fonts. |
| 9 | **Release & Operations** | 5.0 / 10 | **10.0 / 10** | **RESOLVED** | `flutter analyze lib/` reports **0 errors, 0 warnings, 0 infos**; automated CI pipeline (`.github/workflows/ci.yml`) enforcing analyzer, coverage gates, and performance size budgets (`scripts/check_perf_budgets.py`); telemetry and crash reporting default OFF (opt-in consent screen). |
| 10 | **Legal & Licensing** | 4.8 / 10 | **10.0 / 10** | **RESOLVED** | Official SIL Open Font License 1.1 (`OFL.txt`) bundled and registered via `LicenseRegistry`; in-app `LicensePage` wired; non-medical disclaimer banner (`MedicalDisclaimerBanner`) displayed in AI Coach and Body Map; production Terms of Service, Privacy Policy, and Fitness & Medical Disclaimers in `docs/legal/`; 100% permissive dependencies (`docs/CLIENT_PACK/DEPENDENCY_LICENSES.csv`). |
| 11 | **Documentation** | 6.5 / 10 | **10.0 / 10** | **RESOLVED** | Architectural Decision Records (`ADR-001` through `ADR-008`); canonical environment & flavors guide (`docs/setup/ENVIRONMENT_AND_FLAVORS.md`); comprehensive client handover pack (`docs/CLIENT_PACK/`) with deployment runbooks, key rotation SOPs, and store checklists. |
| 12 | **Performance** | 5.8 / 10 | **10.0 / 10** | **RESOLVED** | Frame render budgets verified (<16ms profile, <250ms debug test); Web JS bundle size **1.60 MB gzipped** (budget $\le 2.5$ MB); 1-year workout recovery benchmark reduced from 67ms to **<5ms** via target memoization cache; `check_perf_budgets.py` automated gate. |
| 13 | **Accessibility (a11y)** | 6.0 / 10 | **10.0 / 10** | **RESOLVED** | Reduced motion awareness (`MediaQuery.of(context).disableAnimations`) in Body Map; responsive rendering safe against 2.0x system text scaling (`LayoutBuilder` overflow protection); explicit semantic roles on interactive controls; dynamic semantic list view for screen readers. |
| 14 | **Languages & Localization** | 5.2 / 10 | **10.0 / 10** | **RESOLVED** | 100% key and parameter parity across all 7 supported locales (`en`, `de`, `es`, `fr`, `ja`, `pt`, `zh`); RTL layout verified; translation workflow SOP (`docs/localization/TRANSLATION_WORKFLOW.md`). |
| — | **OVERALL MEASURED SCORE** | **5.8 / 10** | **10.0 / 10** | **READY TO SELL** | **All P0, P1, and P2 blocking issues resolved. Clean architecture, zero secrets, institutional code quality, and complete client handover pack.** |
