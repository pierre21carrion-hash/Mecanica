export function readSettings(env = process.env) {
  const url = readSupabaseUrl(env.SUPABASE_URL);
  const key = readPublicKey(env.SUPABASE_ANON_KEY);
  const whatsapp = env.SUPPORT_WHATSAPP?.trim() || '';
  const rawCommission = (env.DEFAULT_COMMISSION_PERCENT ?? '18').trim();
  const demo = env.A_PUNTO_DEMO === '1';
  const catalogExamples = env.A_PUNTO_CATALOG_EXAMPLES === '1' &&
    (env.VERCEL === '1' ? env.VERCEL_ENV === 'preview' : env.VERCEL_ENV !== 'production');
  if (demo && (!url || env.VERCEL === '1' || !['localhost','127.0.0.1','[::1]'].includes(new URL(url).hostname))) {
    throw new Error('El selector de roles de demostración requiere Supabase local.');
  }
  if (whatsapp && !/^593(?:[2-7]\d{7}|9\d{8})$/.test(whatsapp)) {
    throw new Error('SUPPORT_WHATSAPP debe ser un número ecuatoriano en formato 593.');
  }
  if (!/^\d{1,3}(?:\.\d{1,2})?$/.test(rawCommission) || Number(rawCommission) > 100) {
    throw new Error('DEFAULT_COMMISSION_PERCENT debe estar entre 0 y 100 y tener hasta dos decimales.');
  }
  const pilotServiceIds = (env.PILOT_SERVICE_IDS ?? '').split(',').map(id => id.trim()).filter(Boolean);
  if (pilotServiceIds.some(id => !/^[a-z0-9_-]+$/.test(id))) throw new Error('PILOT_SERVICE_IDS requiere identificadores separados por comas.');
  return { URL: url, KEY: key, SUPPORT_WHATSAPP: whatsapp, DEFAULT_COMMISSION_PERCENT: Number(rawCommission), DEMO: demo,
    CATALOG_EXAMPLES: catalogExamples, PILOT_SERVICE_IDS: pilotServiceIds };
}

function readSupabaseUrl(value) {
  const raw = value?.trim();
  if (!raw || raw === 'https://tu-proyecto.supabase.co') return '';
  let url;
  try { url = new URL(raw); } catch { throw new Error('SUPABASE_URL no es válida.'); }
  const local = ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname);
  if ((url.protocol !== 'https:' && !(local && url.protocol === 'http:')) ||
      url.username || url.password || url.pathname !== '/' || url.search || url.hash) {
    throw new Error('SUPABASE_URL debe ser el origen HTTPS del proyecto o el origen local de Supabase.');
  }
  return url.origin;
}

function readPublicKey(value) {
  const key = value?.trim();
  if (!key || key === 'sb_publishable_reemplazar') return '';
  if (/^sb_publishable_[A-Za-z0-9_-]{10,}$/.test(key)) return key;
  if (/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(key)) {
    try {
      const claims = JSON.parse(Buffer.from(key.split('.')[1], 'base64url').toString('utf8'));
      if (claims.role === 'anon') return key;
    } catch {
      // Report the same configuration error for invalid and privileged keys.
    }
  }
  throw new Error('SUPABASE_ANON_KEY debe ser una clave publishable o anon.');
}
