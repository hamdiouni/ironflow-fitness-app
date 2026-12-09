# P1-6 — Confirmed. No RTL locale exists, and the README claimed one.

**Verdict:** **CONFIRMED.** Documentation corrected. No locale added (owner
default **D3**: "extract strings, drop Arabic/RTL").

---

## 1. The claim, verified

> `language_provider.dart:41-49` defines `en, es, fr, de, pt, ja, zh`. There is
> no `ar`. `grep -rn "Directionality" lib` → **0 hits**. The RTL test passes
> `TextDirection.rtl` into a test harness, proving widgets survive a wrapper —
> not that a real RTL locale works. README line 66 explicitly claims "Arabic
> [RTL]".

Every part reproduces:

```
lib/core/providers/language_provider.dart:41-49
  supportedLocales = [en, es, fr, de, pt, ja, zh]      <- no 'ar'
grep -rn "'ar'" test/accessibility/rtl_and_localization_test.dart  -> 0 hits
lib/l10n/  -> app_{de,en,es,fr,ja,pt,zh}.arb, no app_ar.arb
```

The test at `rtl_and_localization_test.dart:90-92` wraps the widget under test:

```dart
child: Directionality(
  textDirection: TextDirection.rtl,
  child: appChild ?? const SizedBox.shrink(),
),
```

That asserts a widget tree *survives* being placed inside an RTL
`Directionality`. It does not assert that any shipped configuration produces
RTL, and it cannot: no locale in `supportedLocales` is RTL. The comment in the
finding — "proving widgets survive a wrapper — not that a real RTL locale works"
— is exactly right.

## 2. The documentation was false, and specifically so

README shipped two claims that were untrue:

| Line | Claim | Reality |
|:---|:---|:---|
| 66 | "Full 7-locale support (**English, Arabic [RTL]**, German, Spanish, French, Portuguese, Chinese)" | 7 locales exist, but the set is `en, de, es, fr, pt, ja, zh`. **`ja` was omitted and `ar` invented.** |
| 248 | "7 supported locales (`en`, **`ar`**, `de`, `es`, `fr`, `pt`, `zh`) with **full RTL support**" | No `ar`. No RTL. |

The locale list was wrong in both directions: a locale that does not exist was
listed, and one that does exist (`ja`) was dropped. Both are corrected.

## 3. Why I am not adding Arabic

Owner default **D3** is explicit: *"extract strings, drop Arabic/RTL"*.

Independently, adding RTL properly is not a translation task:

1. **A translation.** 122 keys, and this is a fitness app with safety copy
   ("Stop and seek medical attention"), so a machine translation is not
   acceptable for the P0-5 gate.
2. **Layout.** Every `EdgeInsets.only(left:)`, `Positioned(left:)`,
   `Alignment.centerLeft`, text align and icon direction would need auditing.
   `grep -c "left:" lib` and `grep -c "right:" lib` show substantial usage.
   The P1-4 chip fix I just made is `Positioned`/`Align`-based and would itself
   need an RTL pass.
3. **Testing.** The existing "RTL" harness proves nothing, as established. A real
   suite would need an `ar` locale and goldens.

That is a feature project, not a stabilization fix, and the remediation brief is
explicitly stabilization-only.

## 4. What changed

* README line 66 — locale list corrected, explicit "Not supported: Arabic / RTL"
  note added.
* README line 248 — `ar` removed, "full RTL support" replaced with "No RTL locale
  ships".
* README lines 322/352/394 — the words "RTL" removed from the test-suite
  descriptions, since there is no RTL capability to describe.
* The test file `test/accessibility/rtl_and_localization_test.dart` is **left
  in place**. It still has value: it proves widgets do not hard-crash under an
  RTL ancestor, which is a precondition for ever adding Arabic. It is simply
  misnamed relative to what the README claimed. Renaming it would churn a
  400-line a11y suite for no behavioural gain; the README no longer over-claims,
  which was the defect.

## 5. Related finding in the same README paragraph

While correcting these lines I found the test count was also stale and
unverifiable as written.

* README: "**1,126** automated tests".
* Actual `test()` + `testWidgets()` declarations: **1,211**.
* README: "**10** Node.js Cloud Functions tests". Actual, and **actually
  executed**: **21** (`npm test` → 21 pass, 0 fail).
* README claimed these as verification. CI has never run a green suite in this
  repository. A "status note" is now inline pointing at
  `docs/remediation/FINAL_REPORT.md` and `docs/quality/METRICS.md`, so the number
  is not presented as a proof of passing.

Per the standing rule — any number published in README/CHANGELOG/docs must come
from generated `docs/quality/METRICS.md` — these figures are provisional until
the metrics generator runs in a real CI. They are corrected here because leaving
a known-wrong number is worse than leaving a marked-provisional one.

## 6. Disposition

**P1-6: CONFIRMED, documentation fixed, feature deliberately not added (D3).**
