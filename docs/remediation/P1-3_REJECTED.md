# P1-3 — Rejected: raw metric keys are already humanised

**Verdict:** **REJECTED.** No code change.
`ai_contextual_insight_generators.dart:92,102` **do** produce a raw key
(`numbers: {'workouts_this_week': n}`), but that key never reaches the screen.

---

## 1. The claim

> `ai_contextual_insight_generators.dart:92,102` pass `numbers: {'workouts_this_week': n}`.
> `formatMetricLabel()` exists and is documented to humanise these
> (`ai_insight_metrics_calculator.dart:277-297`), but the insight's rendered
> `message` in `ai_coach_hero_card.dart:277` does not apply it. The shipped README
> screenshot reads: *"…volume is trending up. **workouts_this_week: 4.** Keep up…"*

## 2. The actual call chain

```
ai_contextual_insight_generators.dart:88   _calc.createHighPriorityInsight(numbers: {'workouts_this_week': n})
ai_insight_metrics_calculator.dart:354     createHighPriorityInsight -> return formatInsight(...)
ai_insight_metrics_calculator.dart:314-318 formatInsight builds numbersText as:
                                             '${formatMetricLabel(entry.key)}: ${formatNumber(entry.value)}'
ai_insight_metrics_calculator.dart:328     Insight(message: message, ...)
ai_coach_hero_card.dart:277                Text(insight.message)
```

The label is applied **at insight construction**, not at render. The hero card
correctly renders a finished string; it has no key to humanise.

`formatMetricLabel('workouts_this_week')` → `'Workouts this week'`.

So the analysed path renders:

> "You've trained 4 times this week and your volume is trending up. **Workouts
> this week: 4.** Keep up the progressive overload — …"

Not the raw key. I reproduced this by porting both functions to python and
running them.

The audit's own line citations contradict its conclusion: it points at
`ai_insight_metrics_calculator.dart:277-297` as the place where
`formatMetricLabel` is *defined*, and at `ai_coach_hero_card.dart:277` where the
final string is *rendered*. Neither is a place where a key could leak.

## 3. Why the screenshot text exists anyway

The string really does appear in this repository — as **documentation of a past
state**, not as a live bug:

* `docs/design-preview/00-current-design/README.md:15`
* `docs/design-preview/index.html:185,258` ("Notice raw `workouts_this_week: 4`")
* `docs/plans/wave-4-plan.md:26,81` — a Wave 4 task to *remove* it
* `docs/audit/PROJECT_REVIEW_2026-12-08.md:156`

Wave 4's plan explicitly lists eliminating `workouts_this_week` from user-visible
text. `formatMetricLabel` was added in `b8be3f0` ("feat(wave-4): … coherent
units/l10n") and is present and wired at `6653df1`.

**Conclusion:** the audit read the design-preview document's description of the
old UI and reported it as the current UI. A stale screenshot is not a live
defect — though it *is* a documentation defect, which belongs to Wave 5.

## 4. What IS still wrong (recorded, not fixed)

Two things in the audit's paragraph are real, and neither is the raw key:

1. **The number is duplicated.** `analysis` already says "You've trained 4 times
   this week" and `numbersText` then appends "Workouts this week: 4". The user
   reads 4 twice. That is a copy-design issue in
   `ai_contextual_insight_generators.dart:89-102`, not a formatting bug.
2. **Hard truncation mid-word.** `ai_coach_hero_card.dart:280-281` sets
   `maxLines: 3` with `TextOverflow.ellipsis`, so "…progressive overload — yo…"
   is a real rendering artefact. It is cosmetic, and fixing it (shortening the
   copy or allowing more lines) changes card layout. Logged as **NEW-3** for a
   UI wave rather than folded into this finding.

## 5. Disposition

**P1-3: REJECTED.** 1 of 15 P1s. The finding describes a state the repository
has already left, which the repository's own design-preview documents make easy
to mistake for the present.

See `docs/remediation/P0_STATUS.md` for why this keeps happening: an artefact
that *mentions* a defect is not evidence that the defect exists today.
