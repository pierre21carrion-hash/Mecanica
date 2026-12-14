import { readSettings } from '../server/settings.mjs';

const MAX_BODY_BYTES = 8192;
const MAX_PHOTO_BASE64 = 349528;
const ORDER_FIELDS = new Set([
  'request_id', 'service_id', 'details', 'address', 'lat', 'lng',
  'scheduled_at', 'guest_name', 'guest_phone', 'quoted_total',
  'request_mode', 'zone_id', 'provider_id', 'coupon',
  'contact_window', 'photo_base64',
]);
const STATUS_BY_ERROR = new Map([
  ['validation_failed', 400], ['invalid_contact', 400], ['catalog_unavailable', 404],
  ['login_required', 401], ['access_denied', 403], ['slot_unavailable', 409],
  ['order_changed', 409], ['quote_changed', 409], ['rate_limited', 429],
  ['coupon_invalid', 400],
  ['photo_required', 400], ['invalid_photo', 400],
]);

function json(body, status, headers) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store', ...headers } });
}

async function readOrder(request) {
  const limit = MAX_BODY_BYTES + MAX_PHOTO_BASE64;
  if (Number(request.headers.get('content-length')) > limit) return null;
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
      if (size > limit) {
        void reader.cancel().catch(() => {});
        return null;
      }
      text += decoder.decode(value, { stream: true });
    }
    const payload = JSON.parse(text + decoder.decode());
    if (!payload || typeof payload !== 'object' || Array.isArray(payload) ||
        !Object.keys(payload).every(field => ORDER_FIELDS.has(field))) return null;
    const photo = payload.photo_base64;
    if (photo != null && (typeof photo !== 'string' || photo.length > MAX_PHOTO_BASE64)) return null;
    if (size - (photo?.length ?? 0) > MAX_BODY_BYTES) return null;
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
    const intake = Object.hasOwn(payload, 'contact_window') || Object.hasOwn(payload, 'photo_base64');
    const { contact_window, photo_base64, ...order } = payload;
    const params = intake ? { p_payload: order, p_contact_window: contact_window ?? null, p_image_base64: photo_base64 ?? null } : { p_payload: order };
    const rpc = intake ? 'market_submit_intake' : 'market_create_order';
    const result = await fetcher(`${settings.URL}/rest/v1/rpc/${rpc}`, {
      method: 'POST', headers, body: JSON.stringify(params),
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
