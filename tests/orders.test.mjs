import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { test } from 'node:test';
import { handleOrders } from '../api/orders.mjs';
import { readSettings } from '../server/settings.mjs';

const env = {
  SUPABASE_URL: 'https://market-test.supabase.co',
  SUPABASE_ANON_KEY: 'sb_publishable_fixture_key',
};
const payload = {
  request_id: '00000000-0000-4000-8000-000000000001', service_id: 'plo_emergencia',
  details: { instalacion: 'Cocina', llave: 'No' }, address: 'Av. Coruña y Toledo',
  guest_name: 'Cliente Demo', guest_phone: '099 123 4567', quoted_total: 38,
};
function request(body = JSON.stringify(payload), headers = {}) {
  return new Request('http://localhost/api/orders', {
    method: 'POST', headers: { 'Content-Type': 'application/json', ...headers }, body,
  });
}

const neverFetch = () => assert.fail('La solicitud no debería llegar a Supabase');

function sampleJwt(role) {
  return `header.${Buffer.from(JSON.stringify({ role })).toString('base64url')}.signature`;
}

test('la configuración pública acepta publishable y JWT anon y rechaza claves privilegiadas', () => {
  assert.equal(readSettings(env).KEY, env.SUPABASE_ANON_KEY);
  assert.equal(readSettings({ SUPABASE_ANON_KEY: sampleJwt('anon') }).KEY, sampleJwt('anon'));
  assert.throws(() => readSettings({ SUPABASE_ANON_KEY: sampleJwt('service_role') }), /publishable o anon/);
  assert.throws(() => readSettings({ SUPABASE_ANON_KEY: 'sb_secret_fixture_key' }), /publishable o anon/);
  assert.throws(() => readSettings({ SUPABASE_URL: 'https://usuario:clave@servidor.test' }), /origen/);
  assert.throws(() => readSettings({ DEFAULT_COMMISSION_PERCENT: '101' }), /entre 0 y 100/);
  assert.equal(readSettings({ DEFAULT_COMMISSION_PERCENT: '18.50' }).DEFAULT_COMMISSION_PERCENT, 18.5);
  assert.equal(readSettings({ DEFAULT_COMMISSION_PERCENT: '0' }).DEFAULT_COMMISSION_PERCENT, 0);
});

test('envía invitados al cálculo transaccional con la clave pública y devuelve la confirmación', async () => {
  const result = await handleOrders(request(), { env, fetcher: async (url, options) => {
    assert.equal(url, `${env.SUPABASE_URL}/rest/v1/rpc/market_create_order`);
    assert.equal(options.headers.apikey, env.SUPABASE_ANON_KEY);
    assert.equal(options.headers.Authorization, undefined);
    assert.deepEqual(JSON.parse(options.body), { p_payload: payload });
    return Response.json({ ref: 'QT-TEST', total_amount: 38, tracking_token: payload.request_id });
  } });
  assert.equal(result.status, 201);
  assert.equal(result.headers.get('cache-control'), 'no-store');
  assert.equal((await result.json()).tracking_token, payload.request_id);
});

test('reenvía la sesión sin aceptar identidad o comisión impuestas en el JSON', async () => {
  const token = `Bearer ${sampleJwt('authenticated')}`;
  const result = await handleOrders(request(undefined, { Authorization: token }), { env, fetcher: async (_, options) => {
    assert.equal(options.headers.Authorization, token);
    return Response.json({ ref: 'QT-TEST' });
  } });
  assert.equal(result.status, 201);
  for (const input of [{ ...payload, user_id: 'otro' }, { ...payload, platform_fee_pct: 0 }, []]) {
    const failure = await handleOrders(request(JSON.stringify(input)), { env, fetcher: neverFetch });
    assert.equal(failure.status, 400);
  }
});

test('rechaza formato, tamaño, autenticación y método inválidos antes de consultar Supabase', async () => {
  const cases = [
    [request('{"details":'), 400],
    [request(' '.repeat(8193)), 400],
    [request('{}', { 'Content-Type': 'text/plain' }), 415],
    [request('{}', { Authorization: 'Bearer no-es-un-jwt' }), 401],
    [new Request('http://localhost/api/orders'), 405],
  ];
  for (const [attempt, expected] of cases) {
    const result = await handleOrders(attempt, { env, fetcher: neverFetch });
    assert.equal(result.status, expected);
  }
  const missing = await handleOrders(request(), { env: {}, fetcher: neverFetch });
  assert.equal(missing.status, 503);
});

test('traduce conflictos conocidos y oculta detalles de errores de Supabase', async () => {
  for (const [code, expected] of [['slot_unavailable', 409], ['quote_changed', 409], ['rate_limited', 429], ['login_required', 401], ['coupon_invalid',400]]) {
    const result = await handleOrders(request(), { env, fetcher: async () => Response.json({ message: code, details: 'privado' }, { status: 400 }) });
    assert.equal(result.status, expected);
    assert.deepEqual(await result.json(), { error: code });
  }
  const unexpected = await handleOrders(request(), { env, fetcher: async () => Response.json({ message: 'detalle interno' }, { status: 500 }) });
  assert.equal(unexpected.status, 503);
  assert.deepEqual(await unexpected.json(), { error: 'service_unavailable' });
});

test('acepta opciones de modalidad y profesional sin aceptar importes controlados por el cliente', async () => {
  const enhanced={ ...payload,request_mode:'agendado',zone_id:'carolina',provider_id:'00000000-0000-4000-8000-000000000002',coupon:'QUITO' };
  const response=await handleOrders(request(JSON.stringify(enhanced)),{env,fetcher:async (_,options)=>{
    assert.deepEqual(JSON.parse(options.body),{p_payload:enhanced});
    return Response.json({ref:'QT-TEST'});
  }});
  assert.equal(response.status,201);
  assert.equal((await handleOrders(request(JSON.stringify({...enhanced,discount_amount:100})),{env,fetcher:neverFetch})).status,400);
});

test('el selector de cuentas de demostración solo admite Supabase local',()=>{
  assert.equal(readSettings(env).DEMO,false);
  assert.throws(()=>readSettings({...env,A_PUNTO_DEMO:'1'}),/Supabase local/);
  assert.throws(()=>readSettings({A_PUNTO_DEMO:'1'}),/Supabase local/);
  assert.throws(()=>readSettings({...env,SUPABASE_URL:'http://127.0.0.1:54321',A_PUNTO_DEMO:'1',VERCEL:'1'}),/Supabase local/);
  assert.equal(readSettings({...env,SUPABASE_URL:'http://127.0.0.1:54321',A_PUNTO_DEMO:'1'}).DEMO,true);
});

test('envía contacto y foto a la operación transaccional sin sesión de usuario', async () => {
  const order = { ...payload, request_mode:'cotizacion', zone_id:'carolina' };
  const response = await handleOrders(request(JSON.stringify({
    ...order, contact_window:'tarde', photo_base64:'/9j/4P/Z',
  })), { env, fetcher:async (url, options) => {
    assert.match(url, /\/rpc\/market_submit_intake$/);
    assert.equal(options.headers.Authorization, undefined);
    assert.deepEqual(JSON.parse(options.body), {
      p_payload:order, p_contact_window:'tarde', p_image_base64:'/9j/4P/Z',
    });
    return Response.json({ ref:'QT-TEST', photo_attached:true });
  } });
  assert.equal(response.status, 201);
  assert.equal((await handleOrders(request(JSON.stringify({
    ...order, contact_window:'tarde', photo_base64:'A'.repeat(349529),
  })), { env, fetcher:neverFetch })).status, 400);
});

test('el SQL acumulado coincide con el orden de migraciones',()=>{
  execFileSync(process.execPath,['scripts/sync-sql.mjs','--check'],{cwd:new URL('../',import.meta.url),stdio:'pipe'});
});
