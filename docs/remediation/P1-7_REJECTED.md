# P1-7 — Rejected: `zh` is generated and wired, and key drift IS detected

**Verdict:** **REJECTED.** No code change. Both halves of the finding are false.

---

## 1. The claim

> `lib/l10n/` contains `app_localizations_{de,en,es,fr,ja,pt}.dart` and
> `app_localizations.dart`, plus `app_localizations_zh.dart`. … **But**
> `LanguageProvider.supportedLocales` and `AppLocalizations.supportedLocales`
> are asserted equal in a test, while the test that guards key parity asserts
> `greaterThanOrEqualTo(122)` rather than exact equality — so **key-count drift
> is undetectable**. Adding a key to `en.arb` and forgetting six others passes.

## 2. Half one: `zh` is present and wired

The audit contradicts itself in its own sentence — it lists
`app_localizations_zh.dart` as existing, then implies `zh` has no generated file.

Verified:

```
lib/l10n/app_localizations_zh.dart          exists
lib/l10n/app_localizations.dart:14          import 'app_localizations_zh.dart';
lib/l10n/app_localizations.dart:108         Locale('zh'),      <- supportedLocales
lib/l10n/app_localizations.dart:861         'zh',              <- language code table
lib/l10n/app_localizations.dart:883         case 'zh':         <- delegate switch
lib/l10n/app_zh.arb                         122 keys
```

And the generated class is complete — every ARB key has a getter and vice versa:

```
arb keys 122 -> camelCase 122
getters in app_localizations_zh.dart: 122
arb keys not covered by a getter : NONE
getters with no arb key          : NONE
```

All seven locales carry an identical 122-key set today.

## 3. Half two: drift IS detected

The audit read line 170 in isolation:

```dart
// test/accessibility/rtl_and_localization_test.dart:170
expect(enKeys.length, greaterThanOrEqualTo(122));
```

That assertion is indeed weak, and it is a sanity floor (so the test cannot
pass vacuously if `en.arb` were truncated). But it is **not** the parity check.
Twenty lines further down, inside the same test, the real check runs:

```dart
// :181-191
final missing = enKeys.difference(keys);
final extra   = keys.difference(enKeys);
expect(missing, isEmpty, reason: 'Locale $locale missing keys: $missing');
expect(extra,   isEmpty, reason: 'Locale $locale has extra keys: $extra');
```

That is **exact set equality per locale**, plus a non-empty-value assertion and a
placeholder-set assertion for every key. A key added to `app_en.arb` and
forgotten in the other six lands in `missing` and fails the test.

The scenario the finding describes — "adding a key to `en.arb` and forgetting
six others passes" — **does not pass**. It fails.

## 4. Why this keeps happening

Same failure mode as P1-3 and P1-15: a single assertion read in isolation,
without reading the rest of the test body 20 lines below. The `greaterThanOrEqualTo`
line is a guard *against* the file being emptied; the equality assertions are the
guard *against* drift. Reporting the first and missing the second inverted the
finding's conclusion.

The weak-looking line is also on the `en` file specifically, which is the
reference locale — asserting `>= 122` there is a "the reference didn't shrink"
check, and it is redundant given the per-locale equality below it. I have left it
as is rather than "fixing" a finding that is not a defect; the equality check is
what matters and it is correct.

## 5. Disposition

**P1-7: REJECTED.** 3 of 15 P1s rejected so far (P1-3, P1-7, and P1-11 in part).
