const $ = selector => document.querySelector(selector);
const esc = value => String(value ?? '').replace(/[&<>"']/g, char => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
})[char]);
const money = new Intl.NumberFormat('es-EC', { style: 'currency', currency: 'USD' });
const usd = value => value == null || !Number.isFinite(Number(value)) ? '—' : money.format(Number(value));
const today = () => new Date(Date.now() - 5 * 3600000).toISOString().slice(0, 10);
const fdate = value => value ? new Date(value).toLocaleString('es-EC', {
  timeZone: 'America/Guayaquil', dateStyle: 'medium', timeStyle: 'short',
}) : '—';
const wa = value => {
  const raw = String(value ?? '').trim();
  if (!/^[+0-9() .-]{7,24}$/.test(raw)) return '';
  let digits = raw.replace(/\D/g, '');
  if (/^0[2-7]\d{7}$|^09\d{8}$/.test(digits)) digits = `593${digits.slice(1)}`;
  else if (/^9\d{8}$/.test(digits)) digits = `593${digits}`;
  else if (digits.startsWith('00')) digits = digits.slice(2);
  return /^[1-9]\d{6,14}$/.test(digits) ? digits : '';
};
const ST = {
  nuevo: 'Recibido', confirmado: 'Confirmado', en_camino: 'En camino',
  en_proceso: 'En proceso', completado: 'Completado', cancelado: 'Cancelado',
};
const PAYMENT = {
  pendiente: 'Pendiente', autorizado: 'Autorizado',
  pagado_al_profesional: 'Pagado al profesional', reembolsado: 'Reembolsado',
};
const UNITS = { fijo: 'Precio fijo', por_hora: 'Por hora', emergencia_base: 'Tarifa de emergencia' };

const ICO={
emer:'<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="3.5"/><path d="m5.6 5.6 3.9 3.9m5 5 3.9 3.9m0-12.8-3.9 3.9m-5 5-3.9 3.9"/>',
det:'<path d="M10 4l1.6 4.4L16 10l-4.4 1.6L10 16l-1.6-4.4L4 10l4.4-1.6z"/><path d="M18 14v5m-2.5-2.5h5"/>',
mec:'<path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"/>',
alert:'<path d="m12 3.5 9.2 16H2.8z"/><path d="M12 10v4m0 2.6v.01"/>',
info:'<circle cx="12" cy="12" r="9"/><path d="M12 7.5v5m0 3v.01"/>',
cross:'<path d="M9 4h6v5h5v6h-5v5H9v-5H4V9h5z"/>',
car:'<path d="M5 16.5v-4l1.7-4.3A2 2 0 0 1 8.6 7h6.8a2 2 0 0 1 1.9 1.2L19 12.5v4z"/><path d="M5 12.5h14"/><circle cx="8" cy="19" r="1.4"/><circle cx="16" cy="19" r="1.4"/>',
suv:'<path d="M4.5 16.5V11L6.5 7h11l2 4v5.5z"/><path d="M4.5 11h15"/><circle cx="8" cy="19" r="1.4"/><circle cx="16" cy="19" r="1.4"/>',
pickup:'<path d="M3 16.5V11h8V7.5h5.2l2.8 3.5h2v5.5z"/><circle cx="7" cy="19" r="1.4"/><circle cx="17" cy="19" r="1.4"/>',
truck:'<path d="M3 6.5h11v10H3zM14 10h4.2l2.8 3.5v3H14z"/><circle cx="7" cy="19" r="1.4"/><circle cx="17" cy="19" r="1.4"/>',
pin:'<path d="M12 21s7-5.6 7-11a7 7 0 0 0-14 0c0 5.4 7 11 7 11z"/><circle cx="12" cy="10" r="2.5"/>',
cal:'<rect x="4" y="5.5" width="16" height="14.5" rx="3"/><path d="M4 10h16M8.5 3.5v4m7-4v4"/>',
user:'<circle cx="12" cy="8.5" r="3.5"/><path d="M5 20c.8-3.6 3.6-5.5 7-5.5s6.2 1.9 7 5.5"/>',
battery:'<rect x="3" y="7.5" width="16" height="9" rx="2.2"/><path d="M21.5 11v2M8 10.5v3m-1.5-1.5h3"/>',
tire:'<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/><circle cx="12" cy="12" r=".8"/>',
cone:'<path d="M10 5h4l4.5 14h-13z"/><path d="M8.2 11.5h7.6M6.8 15.5h10.4M3.5 19h17"/>',
fuel:'<path d="M5 20V5.5A1.5 1.5 0 0 1 6.5 4h6A1.5 1.5 0 0 1 14 5.5V20"/><path d="M4 20h11M5 9h9M14 9.5h2.2a1.8 1.8 0 0 1 1.8 1.8v4.7a1.2 1.2 0 0 0 2.4 0V8l-2.4-2.2"/>',
box:'<rect x="3.5" y="8" width="17" height="11.5" rx="2.5"/><path d="M9 8V6.2A1.7 1.7 0 0 1 10.7 4.5h2.6A1.7 1.7 0 0 1 15 6.2V8M3.5 13h17"/>',
check:'<path d="m5 12.5 4.5 4.5L19 7.5"/>',
ok:'<circle cx="12" cy="12" r="9"/><path d="m8 12.5 3 3 5-6"/>',
drop:'<path d="M12 3.5s6 6.3 6 10.5a6 6 0 0 1-12 0c0-4.2 6-10.5 6-10.5z"/>',
layers:'<path d="m12 4 8.5 4.5L12 13 3.5 8.5z"/><path d="m3.5 12.5 8.5 4.5 8.5-4.5M3.5 16.5 12 21l8.5-4.5"/>',
sound:'<path d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5z"/><path d="M15.5 9a4 4 0 0 1 0 6M18 6.5a8 8 0 0 1 0 11"/>',
down:'<path d="M12 4v13m0 0-5-5m5 5 5-5M5 20.5h14"/>',
pulse:'<path d="M3 12h3l2-6 4 12 3-9 1.5 3H21"/>',
note:'<path d="M6.5 3.5h8l4 4v13h-12z"/><path d="M9.5 12h6m-6 3.5h6"/>',
chev:'<path d="m9 6 6 6-6 6"/>',
back:'<path d="m15 6-6 6 6 6"/>',
chat:'<path d="M4.5 19.5l1.2-3.9A8 8 0 1 1 8.5 18.3z"/>',
shield:'<path d="M12 3.5 5 6v5.5c0 4.2 3 7.6 7 9 4-1.4 7-4.8 7-9V6z"/><path d="m9 12 2.2 2.2L15.5 10"/>',
home:'<path d="M4 11 12 4l8 7M6 9.5V20h12V9.5M10 20v-5h4v5"/>'
};
const ico=n=>`<svg class="i" viewBox="0 0 24 24" aria-hidden="true">${ICO[n]||''}</svg>`;

const sb = CONFIG.URL && CONFIG.KEY && window.supabase
  ? window.supabase.createClient(CONFIG.URL, CONFIG.KEY, document.body.hasAttribute('data-auth-recovery') ?
    { auth:{ persistSession:false, autoRefreshToken:false } } : undefined)
  : null;
const ready = Promise.resolve(sb);

async function preparePhoto(file) {
  if (file.size > 12 * 1024 * 1024 || !['image/jpeg','image/png','image/webp'].includes(file.type)) {
    throw new Error('Elige una foto JPEG, PNG o WebP de hasta 12 MB.');
  }
  const image = await createImageBitmap(file);
  try {
    const canvas = document.createElement('canvas');
    const scale = Math.min(1, 1024 / Math.max(image.width, image.height));
    canvas.width = Math.max(1, Math.round(image.width * scale));
    canvas.height = Math.max(1, Math.round(image.height * scale));
    const context = canvas.getContext('2d', { alpha: false });
    context.fillStyle = '#fff';
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.drawImage(image, 0, 0, canvas.width, canvas.height);
    for (const quality of [0.78, 0.58, 0.38]) {
      const jpeg = canvas.toDataURL('image/jpeg', quality);
      if (jpeg.startsWith('data:image/jpeg;base64,') && jpeg.length - 23 <= 349528) {
        return { name: file.name, base64: jpeg.slice(23) };
      }
    }
    throw new Error('La foto sigue siendo muy pesada. Elige una imagen más pequeña.');
  } finally {
    image.close();
  }
}

const ERRORS = {
  validation_failed: 'Revisa los datos de la solicitud e inténtalo de nuevo.',
  invalid_contact: 'Ingresa un nombre y un número de teléfono válidos.',
  catalog_unavailable: 'Este servicio ya no está disponible. Elige otro del catálogo.',
  login_required: 'Inicia sesión para continuar.',
  slot_unavailable: 'Ese horario ya no está disponible. Elige otra hora.',
  order_changed: 'El pedido cambió. Actualiza la página y vuelve a intentar.',
  quote_changed: 'El precio cambió. Revisa la cotización actualizada antes de enviar el pedido.',
  rate_limited: 'Has alcanzado el límite de solicitudes. Vuelve a intentar más tarde.',
  access_denied: 'Tu cuenta no tiene permiso para realizar esta acción.',
  order_not_found: 'No encontramos el pedido con esos datos.',
  provider_unavailable: 'El profesional no está disponible para ese servicio u horario.',
  invalid_transition: 'El estado del pedido o del pago no permite este cambio.',
  configuration_unavailable: 'Por ahora no podemos registrar solicitudes en línea.',
  coupon_invalid: 'El cupón no está vigente.',
  cancellation_window: 'La cita ya está dentro del plazo de cancelación. Contacta a operaciones.',
  service_unavailable: 'El servicio no responde por el momento. Intenta de nuevo.',
  invalid_photo: 'No pudimos aceptar la foto. Vuelve a los detalles y elige otra imagen.',
  photo_required: 'Describe el trabajo y adjunta una foto para pedir la cotización.',
};

function appError(code) {
  const error = new Error(Object.hasOwn(ERRORS, code) ? ERRORS[code] : ERRORS.service_unavailable);
  error.code = code;
  return error;
}

async function rpc(name, args) {
  const { data, error } = await sb.rpc(name, args);
  if (error) throw appError(error.message);
  return data;
}

async function extraPhoto(id, access = {}) {
  const value = await rpc('market_read_extra_photo',{p_extra_id:id,...access});
  if (typeof value !== 'string' || value.length > 349528 || !/^[A-Za-z0-9+/]+={0,2}$/.test(value)) {
    throw appError('access_denied');
  }
  const img = new Image();
  img.className = 'market-portfolio-image';
  img.alt = 'Foto del extra propuesto';
  img.src = `data:image/jpeg;base64,${value}`;
  await img.decode();
  return img;
}

async function createOrder(payload) {
  const { data, error } = await sb.auth.getSession();
  if (error) throw appError('login_required');
  const headers = { 'Content-Type': 'application/json' };
  if (data.session) headers.Authorization = `Bearer ${data.session.access_token}`;
  let response;
  let result;
  try {
    response = await fetch('/api/orders', {
      method: 'POST', headers, body: JSON.stringify(payload), signal: AbortSignal.timeout(15000),
    });
    result = await response.json();
  } catch {
    throw appError('service_unavailable');
  }
  if (!response.ok) throw appError(result.error);
  return result;
}

function whatsappLink(phone, message = '') {
  const number = wa(phone);
  return number ? `https://wa.me/${number}${message ? `?text=${encodeURIComponent(message)}` : ''}` : '';
}

function supportContact(message = 'Hola, necesito ayuda con A Punto.') {
  const link = whatsappLink(CONFIG.SUPPORT_WHATSAPP, message);
  return link ? `<a href="${esc(link)}" class="btn secondary" target="_blank" rel="noopener noreferrer">Consultar por WhatsApp</a>`
    : '<p class="note">WhatsApp de A Punto pendiente de habilitar.</p>';
}

function mapsLink(order) {
  const search = order.lat != null && order.lng != null ? `${order.lat},${order.lng}` : order.address;
  return search ? `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(search)}` : '';
}

function moneyBreakdown(quote, { operations = false } = {}) {
  const line = (label, amount, className = '') => `<div${className ? ` class="${className}"` : ''}>
    <dt>${esc(label)}</dt><dd>${esc(usd(amount))}</dd></div>`;
  return `<dl class="price-lines">${line('Servicio', quote.base_amount)}
    ${line('Recargos', quote.extra_amount)}${line('Subtotal', quote.subtotal_amount)}
    ${quote.discount_amount > 0 ? line('Descuento ya aplicado', quote.discount_amount) : ''}
    ${operations ? `${line(`Comisión estimada (${quote.platform_fee_pct ?? '—'} %)`, quote.platform_fee_amount)}
      ${line('Neto estimado del profesional', quote.provider_payout_amount)}` : ''}
    ${line('Total al cliente', quote.total_amount, 'price-total')}</dl>`;
}

async function logout() {
  const { error } = await sb.auth.signOut({ scope: 'local' });
  if (error) throw appError('service_unavailable');
  location.assign(location.pathname);
}

async function profile() {
  const { data: { session }, error: sessionError } = await sb.auth.getSession();
  if (sessionError) throw appError('service_unavailable');
  if (!session) return null;
  const { data, error } = await sb.from('profiles').select('id,full_name,phone,role').eq('id', session.user.id).single();
  if (error) throw appError('service_unavailable');
  return data;
}

function authView(el, done, { allowRegistration = true, title: signinTitle = 'Iniciar sesión' } = {}) {
  let mode = 'signin';

  function draw() {
    const signup = mode === 'signup';
    const recovery = mode === 'recovery';
    const title = recovery ? 'Restablecer contraseña' : signup ? 'Crear cuenta' : signinTitle;
    el.innerHTML = `<section class="panel auth" aria-labelledby="auth-title">
      <h2 id="auth-title">${title}</h2>
      <form>
        ${signup ? `<label class="field">Nombre completo<input name="full_name" required minlength="2" maxlength="100" autocomplete="name"></label>
          <label class="field">Teléfono / WhatsApp<input name="phone" type="tel" required maxlength="24" autocomplete="tel" placeholder="Ej. 099 123 4567"></label>` : ''}
        <label class="field">Correo<input name="email" type="email" required maxlength="254" autocomplete="email"></label>
        ${recovery ? '' : `<label class="field">Contraseña<input name="password" type="password" required ${signup ? 'minlength="8"' : ''} maxlength="128" autocomplete="${signup ? 'new-password' : 'current-password'}"></label>`}
        <p class="notice" aria-live="polite" hidden></p>
        <button class="btn primary" type="submit">${recovery ? 'Enviar enlace' : signup ? 'Crear cuenta' : 'Entrar'}</button>
      </form>
      <div class="actions auth-links">
        ${mode === 'signin' ? `<button type="button" class="btn ghost" data-auth-mode="recovery">Olvidé mi contraseña</button>
          ${allowRegistration ? '<button type="button" class="btn ghost" data-auth-mode="signup">Crear cuenta</button>' : ''}` :
          '<button type="button" class="btn ghost" data-auth-mode="signin">Volver a iniciar sesión</button>'}
      </div></section>`;
    for (const button of el.querySelectorAll('[data-auth-mode]')) {
      button.addEventListener('click', () => { mode = button.dataset.authMode; draw(); el.querySelector('input').focus(); });
    }
    el.querySelector('form').addEventListener('submit', async event => {
      event.preventDefault();
      const form = event.currentTarget;
      const button = form.querySelector('[type="submit"]');
      const message = form.querySelector('.notice');
      const fields = new FormData(form);
      const email = fields.get('email').trim();
      const password = fields.get('password');
      const fullName = fields.get('full_name')?.trim();
      const phone = wa(fields.get('phone'));
      const report = (text, error = false) => {
        message.textContent = text;
        message.classList.toggle('error', error);
        message.hidden = false;
      };
      button.disabled = true;
      message.hidden = true;
      try {
        if (recovery) {
          const { error } = await sb.auth.resetPasswordForEmail(email, { redirectTo: `${location.origin}/restablecer.html` });
          if (error) throw appError('service_unavailable');
          report('Si hay una cuenta con ese correo, recibirás un enlace para restablecer tu contraseña.');
          return;
        }
        if (signup && (!fullName || fullName.length < 2 || !phone)) {
          report(ERRORS.invalid_contact, true);
          return;
        }
        const { data, error } = signup
          ? await sb.auth.signUp({ email, password, options: { data: { full_name: fullName, phone }, emailRedirectTo: `${location.origin}/` } })
          : await sb.auth.signInWithPassword({ email, password });
        if (error) {
          report(signup ? 'Revisa los datos de tu cuenta e inténtalo de nuevo.' : 'Revisa tu correo y contraseña o solicita un enlace de recuperación.', true);
          return;
        }
        if (!data.session) {
          report('Revisa tu correo para confirmar la cuenta. Después podrás iniciar sesión.');
          return;
        }
        await done();
      } catch {
        report(ERRORS.service_unavailable, true);
      } finally {
        button.disabled = false;
      }
    });
  }

  draw();
}
