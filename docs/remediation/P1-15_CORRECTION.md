# P1-15 — Confirmed, but the audit's mechanism is wrong. Documentation fix only.

**Verdict:** the *conclusion* is right, the *reasoning* is wrong, and the fix the
audit implies would not have worked.

---

## 1. The claim

> `config/production.json` → `"ENFORCE_APP_CHECK": false`, while
> `functions/src/index.ts:12-17` documents staged monitor mode and
> `docs/audit/SCORECARD.md` claims App Check is enforced. In production, App
> Check tokens are verified *if present* but unverified clients are not
> rejected.

That last sentence is **correct about the runtime behaviour**. The rest is not.

## 2. What is actually true

### 2.1 `config/production.json` never reaches the server

`config/production.json` is a **client-side dart-define file**, consumed by:

```
.github/workflows/ci.yml:164,189,212,245   --dart-define-from-file=config/production.json
lib/core/config/flavor_config.dart:135,188,228   (reads ENFORCE_APP_CHECK)
lib/core/services/app_check_service.dart:29      (reads ENFORCE_APP_CHECK)
```

The deployed Cloud Function reads a **different** variable, from its own runtime
environment:

```ts
// functions/src/index.ts:38-39
const enforceAppCheck =
  String(process.env.ENFORCE_APP_CHECK ?? 'false').toLowerCase() === 'true';
```

`grep -rn "config/production.json" functions/` → 0 hits. Editing the JSON
therefore **cannot** change server enforcement. The audit's implied remedy —
"set it to true in production.json" — would have changed nothing on the server
and would only have changed a client log line. That is worth knowing before
someone "fixes" it.

### 2.2 The client flag is cosmetic

```dart
// app_check_service.dart:34-36
static AppCheckStage get currentStage =>
    _enforceAppCheckEnv ? AppCheckStage.enforce : AppCheckStage.monitor;
```

`currentStage` has exactly **two** uses in the whole codebase: this declaration
and one log line (`:83`). `getToken()` does not consult it, and nothing stops
attaching a token based on it. So the client always behaves identically; the
dart-define only changes the word printed at startup.

### 2.3 The server *is* in monitor mode

```js
// proxy_core.mjs:354
if (!appCheckVerified && enforceAppCheck) { ...reject 401 APP_CHECK_FAILED... }
```

With `enforceAppCheck` false, a request with a missing or invalid App Check
token proceeds. `appCheckVerified` is only recorded for logging.

### 2.4 What still protects the endpoint

Not nothing — this is why P1-15 is a P1 and not a P0:

* **Firebase Auth is mandatory.** `index.ts` verifies a Bearer ID token and
  rejects with `UNAUTHENTICATED` when it is absent or invalid
  (`proxy_core.mjs:300-334`). An anonymous attacker cannot call the proxy.
* **Per-user daily quota** is enforced atomically in Firestore
  (`users/{uid}/ai_usage/{yyyy-mm-dd}`).
* **Model allow-list and payload size caps** are enforced.

So the real risk is narrower than "the proxy is open": an attacker who obtains
a **valid Firebase ID token** — e.g. by scripting the app's own sign-in flow
against the published Firebase API key — can call the proxy without presenting
attestation. App Check is the control that stops exactly that, and it is off.

## 3. Why it is off, and why I am not turning it on

`docs/audit/SCORECARD.md` implies enforcement is live. The code comments say the
rollout is staged and depends on real Play Integrity / App Attest / reCAPTCHA
Enterprise registration in the Firebase Console. **I cannot verify from this
repository whether those providers are registered.** If they are not, flipping
`ENFORCE_APP_CHECK=true` on the deployed function rejects *every* request from
*every* legitimately built client — a total AI outage in production.

Owner default **D6** says: keep `ENFORCE_APP_CHECK=false` **and document it.**
That is the correct call, and it is what I have done.

## 4. Changes made

Documentation only. No behaviour change, because any behaviour change here is
either a no-op (client flag) or a production outage risk I cannot verify.

1. `config/production.json` — left at `false` (D6), but the sibling key
   `ALLOW_DIRECT_AI_KEYS` remains `false`. No edit needed; the file is already
   correct for a monitor-mode release.
2. `docs/remediation/P1-15_CORRECTION.md` — this file.
3. A comment will be added in Wave 5 to `config/*.json` and the store checklist
   making explicit that `ENFORCE_APP_CHECK` is a **client** flag and that server
   enforcement is a separate deployment concern. That is the documentation
   defect the audit was actually pointing at.

### Escalation

Turning App Check enforcement on requires, out of band:

1. Confirm Play Integrity, App Attest and reCAPTCHA Enterprise are registered
   for project `ironflow-5b79d`.
2. Confirm the shipped release builds currently obtain tokens successfully
   (check `ai_proxy_app_check_rejected` metric volume, or log
   `app_check_verified=false` counts in monitor mode).
3. Then set the **function's** env var, not `config/production.json`.

I am not asking for production access for this; it is recorded as an owner
decision, consistent with D6.

## 5. Disposition

**P1-15: CONFIRMED (behaviour), corrected (mechanism), mitigated by D6, no code
change.** The documentation claim in `SCORECARD.md` is false and belongs to the
Wave 5 doc-truth pass.
