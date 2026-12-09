# ADR Index — resolving the numbering collisions (P2-15)

There are 13 ADR files in this directory with **colliding numbers**: two `003-*`,
two `004-*`, and a third `ADR-00N` prefix style used for a parallel series.
`007` is missing from the first series.

**This index is the resolution.** The files were deliberately *not* renamed,
because **24 code comments in `lib/` cite ADR numbers** and renaming would
silently break every one of them:

```
ADR-001 ×2   ADR-003 ×6   ADR-004 ×12   ADR-005 ×2   ADR-006 ×1   ADR-008 ×1
```

A comment saying `ADR-004` would then point at the wrong document — which is the
exact failure mode this remediation has been removing, not adding. The map below
removes the ambiguity without touching a single citation.

---

## The collision, and which document a citation means

| Cited as | Code references it meaning | Ambiguous file | Resolution |
|:---|:---|:---|:---|
| `ADR-001` | AI backend proxy architecture | `001-ai-backend-proxy-architecture.md` | **No collision.** Unique. |
| `ADR-003` | AI actions & meal-photo estimate (Wave 7.3) | `003-ai-actions-and-meal-photo-estimate.md` | Collides with `003-riverpod-notifier-without-codegen.md`. **All 6 code citations refer to the AI one.** The Riverpod one is cited in prose only, never by number. |
| `ADR-004` | Lock-screen rest timer & strength engine | `004-lock-screen-rest-timer-and-strength-engine.md` | Collides with `004-static-catalogs-storage-engine.md`. **All 12 code citations refer to the timer one** (notifier/notification bridges). The catalog one is cited in prose only. |
| `ADR-005` | Observability & feature flags | `005-observability-and-feature-flags.md` | **No collision.** |
| `ADR-006` | Body map 2D vs 3D rendering | `006-body-map-rendering-2d-vs-3d.md` | Collides with `ADR-006-lint-rules-and-deprecation-policy.md`. The code citation (`feature_flags_service.dart` area) is prose-only; treat `ADR-006` as ambiguous and qualify it. |
| `ADR-007` | Riverpod notifier migration | `ADR-007-riverpod-notifier-migration.md` | **No numeric collision**, but note `007` does not exist in the first series — the number is only used in the `ADR-` prefixed series. |
| `ADR-008` | Static catalog architecture | `ADR-008-static-catalog-architecture.md` | **No collision.** |

**Rule for new citations:** use the `ADR-00N` form only where the table above
shows it is unambiguous. Where it is not (003, 004, 006), cite the full filename
stem instead of the number.

---

## All ADRs

| File | Title | Status |
|:---|:---|:---|
| `001-ai-backend-proxy-architecture.md` | AI backend proxy architecture | Accepted & Implemented |
| `002-local-health-data-encryption.md` | Local health data encryption | Accepted |
| `003-ai-actions-and-meal-photo-estimate.md` | AI actions & meal-photo estimate | Accepted (Wave 7.3) |
| `003-riverpod-notifier-without-codegen.md` | Riverpod notifier without codegen | Accepted & Implemented |
| `004-lock-screen-rest-timer-and-strength-engine.md` | Lock-screen rest timer & strength engine | Accepted |
| `004-static-catalogs-storage-engine.md` | Static catalogs storage engine | Accepted & Implemented |
| `005-observability-and-feature-flags.md` | Observability & feature flags | Accepted |
| `006-body-map-rendering-2d-vs-3d.md` | Body map 2D vs 3D rendering | Accepted & Implemented |
| `008-wasm-barcode-and-health-sync.md` | Wasm barcode & health sync | Accepted & Implemented |
| `009-firebase-rules-unit-testing.md` | Firebase rules unit testing | Accepted |
| `ADR-006-lint-rules-and-deprecation-policy.md` | Lint rules & deprecation policy | Accepted |
| `ADR-007-riverpod-notifier-migration.md` | Riverpod notifier migration | Accepted |
| `ADR-008-static-catalog-architecture.md` | Static catalog architecture | Accepted & Implemented |

## A note on `ADR-006` and `ADR-008` appearing twice

`006-body-map-rendering-2d-vs-3d.md` versus
`ADR-006-lint-rules-and-deprecation-policy.md`, and
`008-wasm-barcode-and-health-sync.md` versus
`ADR-008-static-catalog-architecture.md`, are genuinely different decisions that
received the same number from two parallel series. Any new document must be
numbered from the highest existing value plus one (currently **010**) and must
not reuse the `ADR-` prefix.
