import crypto from 'node:crypto';

/**
 * Allowed Gemini model identifiers (AI-01 / ADR-001).
 * Prevents clients from requesting expensive or unapproved models.
 */
import {
  classifyMedicalRisk,
  latestUserText,
  SAFE_RESPONSE,
} from './safety_core.mjs';

export const ALLOWED_MODELS = new Set([
  'gemini-2.5-flash',
  'gemini-2.0-flash',
  'gemini-1.5-flash',
]);

export const DEFAULT_MODEL = 'gemini-2.5-flash';
export const MAX_PROMPT_CHARS = 8000;
export const MAX_TOTAL_PAYLOAD_CHARS = 24000;
export const MAX_IMAGE_BASE64_CHARS = 1500000;
export const MAX_MESSAGES_COUNT = 20;
export const DEFAULT_MAX_OUTPUT_TOKENS = 1024;
export const MAX_OUTPUT_TOKENS_LIMIT = 4096;
export const DEFAULT_DAILY_QUOTA = 50;
export const DEFAULT_TIMEOUT_MS = 25000;

export const ALLOWED_IMAGE_MIME_TYPES = new Set([
  'image/jpeg',
  'image/png',
  'image/webp',
]);

export const DEFAULT_SAFETY_SETTINGS = [
  {
    category: 'HARM_CATEGORY_HARASSMENT',
    threshold: 'BLOCK_MEDIUM_AND_ABOVE',
  },
  {
    category: 'HARM_CATEGORY_HATE_SPEECH',
    threshold: 'BLOCK_MEDIUM_AND_ABOVE',
  },
  {
    category: 'HARM_CATEGORY_SEXUALLY_EXPLICIT',
    threshold: 'BLOCK_MEDIUM_AND_ABOVE',
  },
  {
    category: 'HARM_CATEGORY_DANGEROUS_CONTENT',
    threshold: 'BLOCK_MEDIUM_AND_ABOVE',
  },
];

/**
 * Hashes a user ID with SHA-256 (truncated to 12 hex chars) so operational logs
 * can correlate abuse without storing raw UIDs or PII (SEC-07 / AI-01).
 */
export function hashUidForLogs(uid) {
  return crypto.createHash('sha256').update(String(uid)).digest('hex').slice(0, 12);
}

/**
 * Computes UTC date key `YYYY-MM-DD` and seconds remaining until next UTC midnight.
 */
export function getUtcQuotaWindow(now = new Date()) {
  const dateKey = now.toISOString().slice(0, 10);
  const nextMidnight = Date.UTC(
    now.getUTCFullYear(),
    now.getUTCMonth(),
    now.getUTCDate() + 1,
    0,
    0,
    0,
  );
  const retryAfterSeconds = Math.max(
    1,
    Math.ceil((nextMidnight - now.getTime()) / 1000),
  );
  return { dateKey, retryAfterSeconds };
}

/**
 * Validates and normalizes the incoming AI proxy request body.
 * Enforces model allow-list, message count bounds, and character size limits.
 */
export function validateProxyPayload(body) {
  if (!body || typeof body !== 'object') {
    return {
      ok: false,
      status: 400,
      code: 'INVALID_PAYLOAD',
      message: 'Request body must be a JSON object.',
    };
  }

  const requestedModel =
    typeof body.model === 'string' && body.model.trim().length > 0
      ? body.model.trim()
      : DEFAULT_MODEL;

  if (!ALLOWED_MODELS.has(requestedModel)) {
    return {
      ok: false,
      status: 400,
      code: 'MODEL_NOT_ALLOWED',
      message: `Model '${requestedModel}' is not in the approved allow-list.`,
    };
  }

  const contents = Array.isArray(body.contents) ? body.contents : null;
  if (!contents || contents.length === 0) {
    return {
      ok: false,
      status: 400,
      code: 'EMPTY_CONTENTS',
      message: 'Request must include a non-empty contents array.',
    };
  }

  if (contents.length > MAX_MESSAGES_COUNT) {
    return {
      ok: false,
      status: 400,
      code: 'PAYLOAD_TOO_LARGE',
      message: `Conversation history exceeds maximum of ${MAX_MESSAGES_COUNT} messages.`,
    };
  }

  let totalChars = 0;
  let hasInlineMedia = false;
  for (const item of contents) {
    if (!item || typeof item !== 'object' || !Array.isArray(item.parts)) {
      return {
        ok: false,
        status: 400,
        code: 'INVALID_CONTENTS_FORMAT',
        message: 'Each content item must contain a parts array.',
      };
    }
    for (const part of item.parts) {
      if (part?.inlineData && typeof part.inlineData === 'object') {
        const mimeType = String(part.inlineData.mimeType ?? '').trim();
        const data = String(part.inlineData.data ?? '').trim();
        if (!ALLOWED_IMAGE_MIME_TYPES.has(mimeType) || data.length === 0) {
          return {
            ok: false,
            status: 400,
            code: 'INVALID_MEDIA_FORMAT',
            message: 'Inline media must be image/jpeg, image/png, or image/webp.',
          };
        }
        if (data.length > MAX_IMAGE_BASE64_CHARS) {
          return {
            ok: false,
            status: 400,
            code: 'PAYLOAD_TOO_LARGE',
            message: `Inline image exceeds maximum size limit.`,
          };
        }
        hasInlineMedia = true;
      }
      const text = typeof part?.text === 'string' ? part.text : '';
      if (text.length > MAX_PROMPT_CHARS) {
        return {
          ok: false,
          status: 400,
          code: 'PAYLOAD_TOO_LARGE',
          message: `Individual message exceeds ${MAX_PROMPT_CHARS} character limit.`,
        };
      }
      totalChars += text.length;
    }
  }

  let validatedSystemInstruction = undefined;
  if (body.systemInstruction && typeof body.systemInstruction === 'object') {
    const rawParts = Array.isArray(body.systemInstruction.parts)
      ? body.systemInstruction.parts
      : [];
    const cleanParts = [];
    for (const part of rawParts) {
      const text = typeof part?.text === 'string' ? part.text.trim() : '';
      if (!text) continue;
      if (text.length > MAX_PROMPT_CHARS) {
        return {
          ok: false,
          status: 400,
          code: 'PAYLOAD_TOO_LARGE',
          message: `systemInstruction exceeds ${MAX_PROMPT_CHARS} character limit.`,
        };
      }
      totalChars += text.length;
      cleanParts.push({ text });
    }
    if (cleanParts.length > 0) {
      validatedSystemInstruction = { parts: cleanParts };
    }
  }

  if (totalChars === 0 && !hasInlineMedia) {
    return {
      ok: false,
      status: 400,
      code: 'EMPTY_CONTENTS',
      message: 'Message text cannot be empty.',
    };
  }

  if (totalChars > MAX_TOTAL_PAYLOAD_CHARS) {
    return {
      ok: false,
      status: 400,
      code: 'PAYLOAD_TOO_LARGE',
      message: `Total payload exceeds ${MAX_TOTAL_PAYLOAD_CHARS} character limit.`,
    };
  }

  const rawGenConfig =
    body.generationConfig && typeof body.generationConfig === 'object'
      ? body.generationConfig
      : {};
  const temperature =
    typeof rawGenConfig.temperature === 'number'
      ? Math.min(Math.max(rawGenConfig.temperature, 0.0), 1.5)
      : 0.7;
  const maxOutputTokens =
    typeof rawGenConfig.maxOutputTokens === 'number'
      ? Math.min(Math.max(Math.trunc(rawGenConfig.maxOutputTokens), 64), MAX_OUTPUT_TOKENS_LIMIT)
      : DEFAULT_MAX_OUTPUT_TOKENS;

  const geminiPayload = {
    contents,
    ...(validatedSystemInstruction
      ? { systemInstruction: validatedSystemInstruction }
      : {}),
    generationConfig: {
      temperature,
      maxOutputTokens,
      topP: 0.95,
      topK: 40,
    },
    safetySettings: DEFAULT_SAFETY_SETTINGS,
  };

  return {
    ok: true,
    model: requestedModel,
    stream: Boolean(body.stream),
    totalChars: Math.max(totalChars, hasInlineMedia ? 256 : 0),
    geminiPayload,
  };
}

/**
 * Scrubs any accidental secret or key pattern from error strings before
 * logging or returning errors.
 */
export function sanitizeErrorString(raw) {
  const text = String(raw ?? 'Unknown error');
  return text
    .replace(/AIza[0-9A-Za-z\-_]{10,}/g, '[REDACTED_KEY]')
    .replace(/key=[^&\s]+/gi, 'key=[REDACTED]');
}

/**
 * Core handler for the IronFlow AI Proxy (ADR-001).
 *
 * Dependencies are injected so the handler can be unit-tested deterministically
 * and wired to Firebase Admin SDK in production.
 */
export async function handleAiProxyRequest({
  method,
  headers,
  body,
  verifyIdToken,
  verifyAppCheckToken,
  enforceAppCheck = false,
  checkAndIncrementDailyQuota,
  refundDailyQuota,
  dailyQuotaLimit = DEFAULT_DAILY_QUOTA,
  geminiApiKey,
  fetchImpl = globalThis.fetch,
  timeoutMs = DEFAULT_TIMEOUT_MS,
  logger = console.log,
  now = new Date(),
  onStreamStart,
  onStreamChunk,
  onStreamEnd,
}) {
  const startedAt = Date.now();

  if (method !== 'POST') {
    return {
      status: 405,
      headers: { 'Content-Type': 'application/json' },
      body: {
        error: {
          code: 'METHOD_NOT_ALLOWED',
          message: 'Only POST requests are supported.',
        },
      },
    };
  }

  // 1. Verify Firebase Auth Bearer ID token
  const authHeader = headers?.authorization || headers?.Authorization || '';
  const match = /^Bearer\s+(.+)$/i.exec(String(authHeader).trim());
  if (!match || !match[1]) {
    return {
      status: 401,
      headers: { 'Content-Type': 'application/json' },
      body: {
        error: {
          code: 'UNAUTHENTICATED',
          message: 'Missing Firebase Auth Bearer ID token.',
        },
      },
    };
  }

  let uid;
  try {
    const decoded = await verifyIdToken(match[1].trim());
    uid = decoded?.uid;
    if (!uid) {
      throw new Error('Missing uid in token');
    }
  } catch (_) {
    return {
      status: 401,
      headers: { 'Content-Type': 'application/json' },
      body: {
        error: {
          code: 'UNAUTHENTICATED',
          message: 'Invalid or expired Firebase Auth ID token.',
        },
      },
    };
  }

  // 2. Verify Firebase App Check token (staged monitor vs enforce mode — Wave 1 Step 7)
  const appCheckToken =
    headers?.['x-firebase-appcheck'] || headers?.['X-Firebase-AppCheck'] || '';
  let appCheckVerified = false;
  if (appCheckToken) {
    try {
      await verifyAppCheckToken(String(appCheckToken).trim());
      appCheckVerified = true;
    } catch (_) {
      appCheckVerified = false;
    }
  }

  if (!appCheckVerified && enforceAppCheck) {
    logger({
      event: 'ai_proxy_app_check_rejected',
      uidHash: hashUidForLogs(uid),
      enforced: true,
    });
    return {
      status: 401,
      headers: { 'Content-Type': 'application/json' },
      body: {
        error: {
          code: 'APP_CHECK_FAILED',
          message: 'Firebase App Check attestation required.',
        },
      },
    };
  }

  // 3. Validate payload size, message bounds, and model allow-list
  const validation = validateProxyPayload(body);
  if (!validation.ok) {
    return {
      status: validation.status,
      headers: { 'Content-Type': 'application/json' },
      body: {
        error: {
          code: validation.code,
          message: validation.message,
        },
      },
    };
  }

  // 3b. P0-5 (remediation): server-side medical / acute-safety gate.
  //
  // Defence in depth. The client gates before sending, but an older or modified
  // client could still reach this endpoint, and the audit found that the live
  // streaming path had no safety check at all — only a system-prompt
  // instruction. Mirrors lib/features/ai/domain/services/
  // medical_risk_classifier.dart, and both are driven by
  // test/fixtures/safety_prompts.json.
  //
  // Placed BEFORE the quota transaction on purpose: a refused request must not
  // consume the user's daily allowance.
  const gatedText = latestUserText(validation.geminiPayload?.contents);
  const risk = classifyMedicalRisk(gatedText);
  if (risk.isRisk) {
    logger({
      level: 'warn',
      event: 'ai_safety_blocked',
      category: risk.category,
      matchedPhrase: risk.matchedPhrase,
      // Never log the prompt itself.
    });
    return {
      status: 200,
      headers: { 'Content-Type': 'application/json' },
      body: {
        safetyBlocked: true,
        category: risk.category,
        candidates: [
          {
            content: {
              role: 'model',
              parts: [{ text: SAFE_RESPONSE }],
            },
          },
        ],
      },
    };
  }

  // 4. Ensure server-side Gemini API key is configured BEFORE quota check/increment
  if (!geminiApiKey || typeof geminiApiKey !== 'string' || !geminiApiKey.trim()) {
    return {
      status: 503,
      headers: { 'Content-Type': 'application/json' },
      body: {
        error: {
          code: 'PROXY_MISCONFIGURED',
          message: 'AI service is temporarily unavailable.',
        },
      },
    };
  }

  // 5. Enforce durable per-user daily quota in Firestore (`users/{uid}/ai_usage/{yyyy-mm-dd}`)
  const { dateKey, retryAfterSeconds } = getUtcQuotaWindow(now);
  const quotaResult = await checkAndIncrementDailyQuota({
    uid,
    dateKey,
    dailyLimit: dailyQuotaLimit,
    inputChars: validation.totalChars,
  });

  if (!quotaResult.allowed) {
    logger({
      event: 'ai_proxy_quota_exceeded',
      uidHash: hashUidForLogs(uid),
      dateKey,
      requestCount: quotaResult.requestCount,
      dailyLimit: dailyQuotaLimit,
    });
    return {
      status: 429,
      headers: {
        'Content-Type': 'application/json',
        'Retry-After': String(retryAfterSeconds),
      },
      body: {
        error: {
          code: 'RATE_LIMIT_EXCEEDED',
          message: 'Daily AI coaching limit reached. Quota resets at midnight UTC.',
          retryAfterSeconds,
        },
      },
    };
  }

  // 6. Call upstream Gemini API with explicit AbortController timeout
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  const endpointAction = validation.stream
    ? 'streamGenerateContent?alt=sse'
    : 'generateContent';
  const upstreamUrl =
    `https://generativelanguage.googleapis.com/v1beta/models/${validation.model}:${endpointAction}`;

  try {
    const upstreamResponse = await fetchImpl(upstreamUrl, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': geminiApiKey.trim(),
      },
      body: JSON.stringify(validation.geminiPayload),
      signal: controller.signal,
    });

    const latencyMs = Date.now() - startedAt;

    if (!upstreamResponse.ok) {
      logger({
        event: 'ai_proxy_upstream_error',
        uidHash: hashUidForLogs(uid),
        model: validation.model,
        upstreamStatus: upstreamResponse.status,
        appCheckVerified,
        latencyMs,
      });

      if (typeof refundDailyQuota === 'function') {
        try {
          await refundDailyQuota({
            uid,
            dateKey,
            inputChars: validation.totalChars,
          });
        } catch (refundErr) {
          logger({
            event: 'ai_proxy_refund_error',
            uidHash: hashUidForLogs(uid),
            error: sanitizeErrorString(refundErr?.message || refundErr),
          });
        }
      }

      let mappedStatus = 502;
      let errorCode = 'UPSTREAM_ERROR';
      let errorMessage = 'Failed to generate AI response from upstream provider.';
      if (upstreamResponse.status === 429) {
        mappedStatus = 429;
        errorCode = 'UPSTREAM_RATE_LIMIT';
        errorMessage = 'AI service is busy. Please wait a moment and try again.';
      } else if (upstreamResponse.status === 503) {
        mappedStatus = 503;
        errorCode = 'UPSTREAM_UNAVAILABLE';
        errorMessage = 'AI service is temporarily unavailable. Please try again later.';
      } else if (upstreamResponse.status === 504) {
        mappedStatus = 504;
        errorCode = 'GATEWAY_TIMEOUT';
        errorMessage = 'AI response timed out. Please try a shorter question.';
      }

      return {
        status: mappedStatus,
        headers: { 'Content-Type': 'application/json' },
        body: {
          error: {
            code: errorCode,
            message: errorMessage,
          },
        },
      };
    }

    // Operational log without PII or prompt content
    logger({
      event: 'ai_proxy_success',
      uidHash: hashUidForLogs(uid),
      model: validation.model,
      stream: validation.stream,
      inputChars: validation.totalChars,
      appCheckVerified,
      latencyMs,
    });

    if (validation.stream) {
      const sseHeaders = {
        'Content-Type': 'text/event-stream',
        'Cache-Control': 'no-cache',
        Connection: 'keep-alive',
      };

      if (typeof onStreamStart === 'function') {
        await onStreamStart({ status: 200, headers: sseHeaders });
      }

      const chunks = [];
      if (
        upstreamResponse.body &&
        typeof upstreamResponse.body.getReader === 'function'
      ) {
        const reader = upstreamResponse.body.getReader();
        const decoder = new TextDecoder('utf-8');
        while (true) {
          const { done, value } = await reader.read();
          if (done) break;
          const textChunk =
            typeof value === 'string'
              ? value
              : decoder.decode(value, { stream: true });
          if (textChunk) {
            chunks.push(textChunk);
            if (typeof onStreamChunk === 'function') {
              await onStreamChunk(textChunk);
            }
          }
        }
        const tail = decoder.decode();
        if (tail) {
          chunks.push(tail);
          if (typeof onStreamChunk === 'function') {
            await onStreamChunk(tail);
          }
        }
      } else if (
        upstreamResponse.body &&
        typeof upstreamResponse.body[Symbol.asyncIterator] === 'function'
      ) {
        const decoder = new TextDecoder('utf-8');
        for await (const value of upstreamResponse.body) {
          const textChunk =
            typeof value === 'string'
              ? value
              : decoder.decode(value, { stream: true });
          if (textChunk) {
            chunks.push(textChunk);
            if (typeof onStreamChunk === 'function') {
              await onStreamChunk(textChunk);
            }
          }
        }
      } else if (typeof upstreamResponse.text === 'function') {
        const fallbackText = await upstreamResponse.text();
        if (fallbackText) {
          chunks.push(fallbackText);
          if (typeof onStreamChunk === 'function') {
            await onStreamChunk(fallbackText);
          }
        }
      }

      if (typeof onStreamEnd === 'function') {
        await onStreamEnd();
      }

      return {
        status: 200,
        headers: sseHeaders,
        streamed: typeof onStreamChunk === 'function',
        rawBody: chunks.join(''),
      };
    }

    const data = await upstreamResponse.json();
    return {
      status: 200,
      headers: { 'Content-Type': 'application/json' },
      body: data,
    };
  } catch (err) {
    const isAbort =
      err?.name === 'AbortError' ||
      String(err?.message || '').toLowerCase().includes('abort');
    logger({
      event: isAbort ? 'ai_proxy_timeout' : 'ai_proxy_network_error',
      uidHash: hashUidForLogs(uid),
      model: validation.model,
      error: sanitizeErrorString(err?.message || err),
      latencyMs: Date.now() - startedAt,
    });

    if (typeof refundDailyQuota === 'function') {
      try {
        await refundDailyQuota({
          uid,
          dateKey,
          inputChars: validation.totalChars,
        });
      } catch (refundErr) {
        logger({
          event: 'ai_proxy_refund_error',
          uidHash: hashUidForLogs(uid),
          error: sanitizeErrorString(refundErr?.message || refundErr),
        });
      }
    }

    return {
      status: isAbort ? 504 : 502,
      headers: { 'Content-Type': 'application/json' },
      body: {
        error: {
          code: isAbort ? 'GATEWAY_TIMEOUT' : 'UPSTREAM_NETWORK_ERROR',
          message: isAbort
            ? 'AI response timed out. Please try a shorter question.'
            : 'Unable to reach AI provider.',
        },
      },
    };
  } finally {
    clearTimeout(timer);
  }
}

