# P2-10 — Corrected. The rewrite is not duplicate dead weight, it is a documented entry point

**Verdict:** **REJECTED as filed.** The `/generate` rewrite is not redundant, and
deleting it would break a supported configuration.

---

## 1. The claim

> **`/generate` hosting rewrite duplicates the Functions route** — `firebase.json`
> rewrites `/generate` → `aiGenerate`, while the client calls `${AI_PROXY_URL}`
> directly. Two entry points, one documented.

The first clause is true. The conclusion — "duplicates" — is not.

## 2. What the client actually does

`gemini_ai_service.dart:224-232`:

```dart
if (usesProxy) {
  final cleanProxy = _proxyUrl.trim();
  targetUri = Uri.parse(
    cleanProxy.endsWith('/generate') || cleanProxy.endsWith('/aiGenerate')
        ? cleanProxy
        : cleanProxy.endsWith('/')
            ? '${cleanProxy}generate'
            : '$cleanProxy/generate',
  );
```

The client **appends `/generate`** unless the configured URL already ends in
`/generate` or `/aiGenerate`. So `AI_PROXY_URL` is a **base URL**, not a full
endpoint, and two shapes are both supported:

| `AI_PROXY_URL` | Client requests | Served by |
|:---|:---|:---|
| `https://us-central1-ironflow-5b79d.cloudfunctions.net/aiGenerate` (the **default**) | exactly that | Cloud Functions directly |
| `https://ironflow-5b79d.web.app` | `https://ironflow-5b79d.web.app/generate` | **the hosting rewrite** |

## 3. Why this is deliberate, not redundant

`docs/deployment/PHASE_A_STAGING_RUNBOOK.md:104` documents the contract
explicitly:

> - Base URL supplied as `AI_PROXY_URL`
> - Client posts to `<AI_PROXY_URL>/generate`

And it states the rationale: *"Production AI must not use client-bundled
provider keys"*, with the proxy owning credentials, per-user quota, timeouts,
request-size limits, logging and provider error mapping.

The hosting rewrite exists so that a deployment can point `AI_PROXY_URL` at the
**same origin the app is served from**. That is not a duplicate route — it is the
same-origin configuration of the same endpoint. Its concrete benefits are:

1. **No third-party origin** in the request path, so no CORS preflight and no
   relaxed `Access-Control-Allow-Origin` on the Functions side.
2. **Same-origin means the existing `firebase.json` header policy applies**
   (CORP, Cache-Control) instead of Cloud Functions' defaults.
3. **One domain to pin** in an App Transport Security / CSP allowlist.

Removing the rewrite would silently turn the same-origin configuration into a 404
on `/generate` → `/index.html`, which the catch-all rewrite would serve as the
SPA shell. The client would receive HTML where it expects JSON — a confusing
failure, not a clean one.

## 4. What *is* mildly wrong, and fixed

The audit's phrasing "one documented" points at something real, just not at a
duplicate route: the two configurations are **not documented in one place**.
A reader of `firebase.json` sees a `/generate` rewrite with no explanation of when
it is used, and a reader of the runbook sees `<AI_PROXY_URL>/generate` with no
note that the URL may point at hosting or at Functions.

Added an inline comment in `firebase.json` (JSON-with-comments, which Firebase
accepts) recording both shapes and when each applies, so the rewrite is not
mistaken for dead config by the next person — which is exactly what happened to
this audit.

## 5. Disposition

**P2-10: REJECTED.** No code change. One explanatory comment added. This is the
fifth P1/P2 finding where the observation held but the causal story did not
(see P1-3, P1-7, P1-11, P2-6, P2-7).
