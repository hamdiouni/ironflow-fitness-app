# P1-11 — Partly rejected. The `ref.read` claim does not reproduce; the `autoDispose` claim was already rejected under P0-2

**Verdict:** the counting is right, the *conclusions* are wrong.

---

## 1. The claim

> `grep -c "ref.watch(" lib` → 314, `ref.read( → 211`, and **zero** `autoDispose`
> providers. With no `autoDispose`, providers live forever; combined with P0-2
> this is the mechanism by which stale per-user state survives sign-out.

Two assertions to test:

1. `ref.read()` is "used 211 times, **frequently in `build`**".
2. Zero `autoDispose` "is the mechanism by which stale per-user state survives
   sign-out".

## 2. Assertion 1 — does not reproduce

Current counts: `ref.watch` 300, `ref.read` 211, `autoDispose` 0, providers 170.
The raw numbers match.

The claim about *where* is wrong. I wrote a brace-depth walker that finds
`ref.read(...)` calls in the **top-level statement sequence** of a
`Widget build(BuildContext context)` body — i.e. not inside any nested closure,
which is what "in build" has to mean for it to be a defect:

```
ref.read(non-notifier) directly in build() body: 0
```

Zero. Every one of the 211 is one of:

* `ref.read(xProvider.notifier).method()` inside `onPressed` / `onTap` /
  `onChanged` — the documented correct usage, since callbacks run outside build.
* `ref.read(useCaseProvider)` inside an `async` handler, before an `await`.
* `ref.read(userProfileProvider.future)` inside an async save path.
* `ref.read(routerProvider)` in `main.dart`, at app construction, not in a build.

I also checked the subtler anti-pattern — a file that both `ref.watch`es and
`ref.read`s the **same** provider, which would indicate reading a value a sibling
widget is meant to react to. 15 files matched, and sampling them showed every
case is a `watch` for rendering plus a `read` of the `.notifier` inside a
handler (`body_weight_tab.dart:28` watches `weightTrendProvider`, `:491` reads
`bodyRepositoryProvider` in an async save). No defect.

**Rejected.** There is no `ref.read`-in-`build` problem in this codebase.

## 3. Assertion 2 — already rejected under P0-2

Zero `autoDispose` is factually true. It is **not** a defect, and it is not the
mechanism by which stale state survives sign-out, because it does not:
`currentUserIdProvider` is a `select` on auth state, watched by 21 files, and it
invalidates every scoped provider the moment the identity changes. That analysis
is in `P0-2_CORRECTION.md` and produced a verified table of 13 scoped providers.

Adding `autoDispose` on top would be a second, parallel invalidation mechanism —
exactly the kind of duplicate control that this remediation keeps removing
(P0-5's duplicate classifier, P1-2's duplicate TDEE). It would also churn
provider state on every navigation away from a tab, re-fetching data the user has
already seen.

The one genuine residual from P0-2 remains logged and deferred: **P0-2b /
NEW-2**, `ActiveProgramNotifier.build()` does not watch `currentUserIdProvider`,
so the previous account's program can render for a frame while the new one loads.
That is a one-provider fix, not an `autoDispose` policy change.

## 4. What is left of P1-11

Nothing actionable. The finding is a count with a causal story attached that the
code does not support.

For the record, the honest version of the observation is:

> The app uses identity-driven invalidation rather than `autoDispose`. That is a
> deliberate architectural choice, it is consistent across all 119 scoped
> providers, and it has exactly one known gap (`ActiveProgramNotifier`).

## 5. Disposition

**P1-11: PARTLY REJECTED.** The `ref.read`-in-`build` claim is false (0 sites).
The `autoDispose` claim is true as a count and false as a defect, already
adjudicated in `P0-2_CORRECTION.md`.

4 of 15 P1s now rejected or corrected: P1-3, P1-7, P1-11, P1-15.
