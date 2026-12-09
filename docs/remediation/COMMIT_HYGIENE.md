# Commit hygiene debt — self-inflicted, logged, not rewritten

**Rule that was broken:** remediation rule 5 says *one commit per issue ID, each with its test*.
**What actually happened:** I used `git add -A` three times, which swept unrelated
already-modified files into the wrong commit.

Per rule 5 ("never force-push / rewrite history"), these are **not** being fixed by
rewriting. They are recorded here and in `FINAL_REPORT.md` so the history is honest.

| Commit | Intended scope | Also absorbed (belonged to another issue) |
|:---|:---|:---|
| `124842a` fix(P0-1) | pubspec `intl`, workflow, metrics tooling | P1-9, P2-2, P2-3, P2-8 (wave-1 CI/lint/doc files) |
| `be9c1bc` fix(P0-4) | zero-weight working sets | the same wave-1 files, still uncommitted at that point |
| `5de07d7` fix(P0-6) | cloud sync default OFF | `docs/remediation/P0-2_CORRECTION.md` (a doc-only file) |

## Impact assessment

* **No code defect.** Every file that landed in the "wrong" commit was intended for
  the same wave and would have been committed anyway. Nothing is half-applied.
* **Reviewability** is the real cost: `git show 124842a` is not a reviewable unit
  for P0-1 alone. A reviewer bisecting a CI failure starts from a larger diff.
* **`docs/remediation/P0-2_CORRECTION.md`** is documentation, so its placement in a
  P0-6 commit has zero runtime effect. It was authored before P0-6 and simply
  stayed uncommitted.

## Correction

From `5de07d7` onwards every commit stages **explicit paths**, never `-A`:

```
git add path/one.dart path/two.dart test/path/three_test.dart
git status --short        # assert nothing unexpected is staged
git commit -F -           # heredoc message
```

`5de07d7` itself was the last lapse (it used `-A`); `963b932` (P0-5) used explicit
paths and the post-stage assertion `git status --short | grep -v <expected>` was
empty before committing.

## For the final report

When writing the "one commit per issue" row, this must be marked **partially met**
with a pointer to this file. Do not claim clean per-issue history.
