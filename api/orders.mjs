import { readSettings } from '../server/settings.mjs';

const MAX_BODY_BYTES = 8192;
const ORDER_FIELDS = new Set([
  'request_id', 'service_id', 'details', 'address', 'lat', 'lng',
  'scheduled_at', 'guest_name', 'guest_phone', 'quoted_total',
  'request_mode', 'zone_id', 'provider_id', 'coupon',
]);
const STATUS_BY_ERROR = new Map([
  ['validation_failed', 400], ['invalid_contact', 400], ['catalog_unavailable', 404],
  ['login_required', 401], ['access_denied', 403], ['slot_unavailable', 409],
  ['order_changed', 409], ['quote_changed', 409], ['rate_limited', 429],
  ['coupon_invalid', 400],
]);

function json(body, status, headers) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store', ...headers } });
}

async function readOrder(request) {
  if (Number(request.headers.get('content-length')) > MAX_BODY_BYTES) return null;
  if (!request.body) return null;
  const reader = request.body.getReader();
  const decoder = new TextDecoder('utf-8', { fatal: true });
  let size = 0;
  let text = '';
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > MAX_BODY_BYTES) {
        void reader.cancel().catch(() => {});
        return null;
      }
      text += decoder.decode(value, { stream: true });
    }
    const payload = JSON.parse(text + decoder.decode());
    if (!payload || typeof payload !== 'object' || Array.isArray(payload) ||
        !Object.keys(payload).every(field => ORDER_FIELDS.has(field))) return null;
    return payload;
  } catch {
    return null;
  } finally {
    reader.releaseLock();
  }
}

export async function handleOrders(request, { env = process.env, fetcher = fetch } = {}) {
  if (request.method !== 'POST') return json({ error: 'method_not_allowed' }, 405, { Allow: 'POST' });
  if (!/^application\/json(?:\s*;|$)/i.test(request.headers.get('content-type') ?? '')) {
    return json({ error: 'validation_failed' }, 415);
  }
  const authorization = request.headers.get('authorization');
  if (authorization && !/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/i.test(authorization)) {
    return json({ error: 'login_required' }, 401);
  }
  const payload = await readOrder(request);
  if (!payload) return json({ error: 'validation_failed' }, 400);

  try {
    const settings = readSettings(env);
    if (!settings.URL || !settings.KEY) return json({ error: 'configuration_unavailable' }, 503);
    const headers = { apikey: settings.KEY, 'Content-Type': 'application/json' };
    if (authorization) headers.Authorization = authorization;
    const result = await fetcher(`${settings.URL}/rest/v1/rpc/market_create_order`, {
      method: 'POST', headers, body: JSON.stringify({ p_payload: payload }),
      signal: AbortSignal.timeout(10000), redirect: 'error',
    });
    const response = await result.json();
    if (result.ok && response?.ref) return json(response, 201);
    if (STATUS_BY_ERROR.has(response?.message)) {
      return json({ error: response.message }, STATUS_BY_ERROR.get(response.message));
    }
    if (result.status === 401) return json({ error: 'login_required' }, 401);
  } catch {
    // Return a stable error. Upstream errors can include customer data and database details.
  }
  return json({ error: 'service_unavailable' }, 503);
}

export default { fetch: request => handleOrders(request) };
