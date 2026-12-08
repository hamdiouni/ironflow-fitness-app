# P1-14 — Retired: the second AI proxy had an authentication bypass

**Verdict:** P1-14 confirmed and upgraded — this was a **P0-severity auth
bypass**, not merely an undocumented second egress path.
**Action:** deleted per owner default **D5** ("delete `backend/ai_proxy/worker.js`").

---

## 1. What the audit said

> Two AI proxies ship; one is undocumented and untested.
> `backend/ai_proxy/worker.js` (Cloudflare Workers) and `functions/src/index.ts`
> (Firebase Functions). Production config points at Firebase. The Worker is
> referenced by neither README nor `docs/deployment/*`. It has no tests. It is a
> second, un-reviewed egress path to the same Gemini quota.

All true. It understated the problem.

## 2. What is actually in the file

```js
// backend/ai_proxy/worker.js:96-120
/**
 * Validates Firebase ID Token against Google's public x509 certs
 */
async function verifyFirebaseToken(token, projectId) {
  try {
    const parts = token.split('.');
    if (parts.length !== 3) return null;

    // Decode header and payload
    const payload = JSON.parse(atob(parts[1].replace(/-/g, '+').replace(/_/g, '/')));

    const now = Math.floor(Date.now() / 1000);
    if (payload.exp && payload.exp < now) return null;      // Expired
    if (projectId && payload.aud !== projectId) return null; // Audience mismatch

    return payload;
  } catch (_) {
    return null;
  }
}
```

The docstring claims verification against Google's x509 certificates. The body
**base64-decodes the payload and returns it.** There is no signature check, no
fetch of Google's certs:

```
grep -n "x509\|cert\|googleapis\|jwks\|RS256\|crypto\|subtle" backend/ai_proxy/worker.js
-> only line 97, the comment itself
```

This is the classic `alg: none` confusion. A JWT's middle segment is
unauthenticated base64url. Anyone can mint:

```
header.payload.signature
        ^^^^^^^      <- these two are never checked
```

with any `sub`, any `exp` in the future, and any `aud` equal to the project id,
and this function returns it as a valid user.

## 3. What that unlocks

The proxy path is:

```
worker.js:39   const userPayload = await verifyFirebaseToken(idToken, env.FIREBASE_PROJECT_ID);
               -> uid is taken from the forged payload
worker.js:65   const geminiApiKey = env.GEMINI_API_KEY;
worker.js:70   https://generativelanguage.googleapis.com/...generateContent?key=${geminiApiKey}
worker.js:72   fetch(geminiUrl, ...)
```

So a forged token yields a request path to **Gemini billed against the
owner's API key**, with only a Cloudflare-KV rate limit keyed on the attacker's
own chosen uid — i.e. trivially rotated.

Contrast with the Firebase Function, which is the shipped path:

* `functions/src/index.ts` verifies the ID token via the Admin SDK's
  `verifyIdToken` (real RS256 signature check, revocation aware).
* App Check monitor mode is a genuine gap (P1-15) but Firebase Auth is still
  mandatory there.

**The Cloudflare Worker had no such protection.** If it was ever deployed, the
`wrangler.toml` secret `GEMINI_API_KEY` and its quota are exposed.

## 4. Why delete rather than fix

Owner default **D5** says delete. Independent reasons it is also the right call:

1. **Nothing references it.** `grep -rn "ai_proxy/worker\|wrangler" README.md
   docs/deployment/ config/` → no hits outside audit documents. Production
   `config/*.json` all point at `AI_PROXY_URL =
   https://us-central1-ironflow-5b79d.cloudfunctions.net/aiGenerate`.
2. **It is untested.** `grep -c "test(" backend/` → 0. There is no harness to
   prove a fix.
3. **It targets a retired model.** `gemini-1.5-flash`; the Firebase proxy's
   allow-list is `gemini-2.5-flash`, `gemini-2.0-flash`, `gemini-1.5-flash`.
   Keeping a second, differently-configured egress is how quota and safety rules
   drift.
4. **It duplicates a control that P0-5 just centralised.** The server safety gate
   I added lives in `functions/src/safety_core.mjs`. This Worker would bypass it
   entirely.

Fixing it would mean reimplementing signature verification, the allow-list, the
safety gate, quotas and payload caps in a second runtime — for a path nothing
uses.

## 5. What was removed

```
backend/ai_proxy/worker.js
backend/ai_proxy/wrangler.toml
backend/ai_proxy/README.md
backend/ai_proxy/            (now empty)
```

If any deployment pipeline references these, it will fail loudly rather than
silently serving an insecure proxy — which is the outcome we want.

## 6. Residual action for the owner

I cannot inspect your Cloudflare account. **If this Worker was ever deployed,
rotate `GEMINI_API_KEY` and delete the Worker.** The presence of
`wrangler.toml` with a bound secret suggests it was at least configured. This is
recorded here and belongs in `FINAL_REPORT.md` as an owner action item, not a
code task.

## 7. Disposition

**P1-14: CONFIRMED, UPGRADED IN SEVERITY, RETIRED (deleted).**
The finding was filed as a P1. On inspection it is a P0-class authentication
bypass that happens to sit in dead code. Dead code is the only reason it is not
P0 — and dead code with a live secret is not something to leave lying around.
