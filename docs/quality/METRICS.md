# IronFlow Metrics

> **Generated file — do not edit by hand.**
> Regenerate with `python3 tool/metrics/generate_metrics.py`.
> Any number published in README, CHANGELOG or docs must come from here.

| Field | Value |
|:---|:---|
| Commit | `fa81d7d` |
| Branch | `arena/6cdb277e-ironflow-fitness-app` |
| Generated (UTC) | 2026-12-08T02:54:11Z |
| Working tree dirty | False |

## Tests

_Unavailable: no JUnit report was produced by this run._

The suite has not been executed, so the test count is **not** a claim.

## Coverage

_Unavailable: no `coverage/lcov.info` in this run._

## Static analysis

_Unavailable: `flutter analyze` output was not captured._

## Guard baseline (must trend down)

| Counter | Value |
|:---|---:|
| Hand-written files in `lib/` | 502 |
| `autoDispose` / `keepAlive` occurrences | 0 |
| Bare `catch (_)` | 125 |
| `AppLogger.error` calls | 3 |
| `AppLogger.debug` calls | 831 |
| Word `dynamic` | 408 |
| `StateNotifier` (must stay 0) | 0 |
| `.withOpacity(` (must stay 0) | 0 |
| Largest hand-written file | `lib/features/sync/data/services/sync_service.dart` (800 lines) |

---

## Why some values are `unavailable`

A missing measurement is reported as unavailable rather than carried over
from a previous run. An unmeasured number that looks precise is exactly the
failure mode this file exists to prevent.
