/**
 * First-party BiConcept Workers AI agent.
 *
 * Replaces the Appwrite workers-ai-proxy. Flutter calls this Worker on every
 * platform (web, Android, Windows). Credentials stay in the Cloudflare AI
 * binding — devices never need a Cloudflare API token.
 *
 * POST JSON:
 *   { action: "run"|"verify"|"vision"|"chat", model, payload }
 * Compatible with the old Appwrite proxy body shape.
 */

const TEXT_MODELS = [
  '@cf/meta/llama-3.1-8b-instruct',
  '@cf/meta/llama-3.2-3b-instruct',
  '@cf/mistral/mistral-7b-instruct-v0.2',
];

const VISION_MODELS = [
  '@cf/meta/llama-3.2-11b-vision-instruct',
  '@cf/llava-hf/llava-1.5-7b-hf',
];

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'content-type, authorization, x-biconcept-client',
  'Access-Control-Max-Age': '86400',
};

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS });
    }
    if (request.method !== 'POST') {
      return json({ error: 'method_not_allowed' }, 405);
    }

    const secret = String(env.AGENT_SECRET || '').trim();
    if (secret) {
      const auth = String(request.headers.get('authorization') || '')
        .replace(/^bearer\s+/i, '')
        .trim();
      if (auth !== secret) {
        return json({ error: 'unauthorized' }, 401);
      }
    }

    let body = {};
    try {
      body = await request.json();
    } catch {
      return json({ error: 'invalid_json' }, 400);
    }

    const action = String(body.action || 'run').trim().toLowerCase();
    if (action === 'verify') {
      return json({ status: 200, body: { success: true, result: { status: 'active' } } });
    }

    if (!env.AI) {
      return json({ error: 'ai_binding_missing' }, 500);
    }

    try {
      if (action === 'chat') {
        return await runChat(env, body);
      }
      if (action === 'vision') {
        return await runVision(env, body);
      }
      return await runModel(env, body);
    } catch (error) {
      return json(
        {
          error: 'cloudflare_unreachable',
          details: error?.message || String(error),
        },
        502,
      );
    }
  },
};

async function runChat(env, body) {
  const payload = asObject(body.payload) || chatPayload(body);
  const requested = String(body.model || '').trim();
  const models = unique([requested, ...TEXT_MODELS]);
  return runWithFallback(env, models, payload);
}

async function runVision(env, body) {
  const payload = normalizeVisionPayload(asObject(body.payload) || body);
  const requested = String(body.model || '').trim();
  const models = unique([requested, ...VISION_MODELS]);
  return runWithFallback(env, models, payload);
}

async function runModel(env, body) {
  const model = String(body.model || '').trim();
  if (!isAllowedModel(model)) {
    return json({ error: 'invalid_model' }, 400);
  }
  const payload = asObject(body.payload);
  if (payload == null) {
    return json({ error: 'payload_required' }, 400);
  }
  const normalized = looksLikeVision(model, payload)
    ? normalizeVisionPayload(payload)
    : payload;
  try {
    const result = await env.AI.run(model, normalized);
    return json({ status: 200, body: { success: true, result } });
  } catch (error) {
    const fallbacks = looksLikeVision(model, payload) ? VISION_MODELS : TEXT_MODELS;
    return runWithFallback(
      env,
      fallbacks.filter((item) => item !== model),
      normalized,
      error,
    );
  }
}

async function runWithFallback(env, models, payload, firstError) {
  let lastError = firstError;
  for (const model of models) {
    if (!isAllowedModel(model)) continue;
    try {
      const result = await env.AI.run(model, payload);
      return json({ status: 200, body: { success: true, result, model } });
    } catch (error) {
      lastError = error;
    }
  }
  return json(
    {
      status: 502,
      body: {
        success: false,
        errors: [{ message: lastError?.message || String(lastError || 'no_model') }],
      },
    },
    502,
  );
}

function chatPayload(body) {
  const messages = Array.isArray(body.messages) ? body.messages : [];
  return {
    messages,
    temperature: 0.2,
    max_tokens: 768,
  };
}

function looksLikeVision(model, payload) {
  if (VISION_MODELS.includes(model) || model.includes('vision') || model.includes('llava')) {
    return true;
  }
  return payload != null && (payload.image != null || hasImageMessage(payload));
}

function hasImageMessage(payload) {
  const messages = payload.messages;
  if (!Array.isArray(messages)) return false;
  return messages.some((item) => {
    const content = item?.content;
    if (!Array.isArray(content)) return false;
    return content.some((part) => part?.type === 'image_url' || part?.image_url);
  });
}

function normalizeVisionPayload(payload) {
  const out = { ...payload };
  if (typeof out.image === 'string') {
    const bytes = base64ToBytes(out.image);
    if (bytes) out.image = bytes;
  }
  return out;
}

function isAllowedModel(model) {
  return /^@cf\/[a-z0-9._-]+\/[a-z0-9._-]+$/i.test(model) && !model.includes('..');
}

function asObject(value) {
  return value != null && typeof value === 'object' && !Array.isArray(value) ? value : null;
}

function unique(items) {
  const seen = new Set();
  const out = [];
  for (const item of items) {
    const value = String(item || '').trim();
    if (!value || seen.has(value)) continue;
    seen.add(value);
    out.push(value);
  }
  return out;
}

function base64ToBytes(raw) {
  const cleaned = String(raw || '')
    .replace(/^data:[^;]+;base64,/i, '')
    .replace(/\s/g, '');
  if (!cleaned) return null;
  try {
    const binary = atob(cleaned);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return [...bytes];
  } catch {
    return null;
  }
}

function json(payload, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { 'Content-Type': 'application/json', ...CORS },
  });
}
