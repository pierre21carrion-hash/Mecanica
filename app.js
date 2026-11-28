'use strict';

const customerApp = $('#app');
const modes = { agendado: 'Agendar servicio', emergencia: 'Emergencia' };
const stepNames = ['Servicio', 'Detalles', 'Ubicación', 'Revisión'];
const defaultCategories = [
  { id: 'mecanica', name: 'Mecánica', description: 'Diagnóstico y reparaciones a domicilio' },
  { id: 'detailing', name: 'Detailing', description: 'Limpieza y cuidado de tu vehículo' },
  { id: 'plomeria', name: 'Plomería', description: 'Fugas, grifería y destapes' },
  { id: 'electricidad', name: 'Electricidad', description: 'Fallas e instalaciones eléctricas' },
  { id: 'contratistas', name: 'Red de Contratistas', description: 'Remodelación y obras menores' },
];
const categoryIcons = {
  mecanica: 'mec', detailing: 'det', plomeria: 'drop',
  electricidad: 'pulse', contratistas: 'layers',
};
const validTrackingToken = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const quitoTime = new Intl.DateTimeFormat('es-EC', {
  timeZone: 'America/Guayaquil', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
});

let customerProfile = null;
let categories = [];
let services = [];
let catalogState = 'loading';
let view = 'home';
let draft;
let confirmation;
let tracking;

const activeService = () => services.find(service => service.id === draft.serviceId);
const categoryOf = id => categories.find(category => category.id === id);
const answersFor = (category, mode) => (category?.questions ?? []).filter(question => !question.mode || question.mode === mode);
const button = (label, action, variant = 'secondary', icon = '') =>
  `<button type="button" class="btn ${variant}" data-action="${action}">${icon ? ico(icon) : ''}${label}</button>`;
const backHome = () => button('Inicio', 'home', 'ghost customer-back', 'back');
const summaryRow = (key, value) => `<div><dt>${esc(key)}</dt><dd>${esc(value)}</dd></div>`;

function display(newView, html, { focus = true } = {}) {
  view = newView;
  customerApp.innerHTML = html;
  for (const item of document.querySelectorAll('#nav [data-action]')) {
    const current = item.dataset.action === newView || item.dataset.action === 'account' && newView === 'orders';
    if (current) item.setAttribute('aria-current', 'page');
    else item.removeAttribute('aria-current');
  }
  $('#nav [data-action="account"]').textContent = customerProfile ? 'Mis pedidos' : 'Mi cuenta';
  if (focus) {
    const heading = customerApp.querySelector('h1');
    if (heading) heading.tabIndex = -1;
    (heading ?? customerApp).focus({ preventScroll: true });
    window.scrollTo(0, 0);
  }
}

function showHome(options) {
  const list = catalogState === 'loaded' ? categories : defaultCategories;
  const note = catalogState === 'error'
    ? '<p class="notice error" role="alert">El catálogo no está disponible. Intenta cargarlo de nuevo.</p>' + button('Recargar catálogo', 'reload')
    : catalogState === 'loading'
      ? '<p class="note" role="status">Cargando el catálogo…</p>'
      : list.length ? '<p class="note">Selecciona un oficio para consultar sus servicios.</p>'
        : '<p class="notice">No hay servicios disponibles por el momento.</p>';
  display('home', `
    <section class="customer-hero" aria-labelledby="customer-title">
      <div class="hero-copy">
        <p class="hero-location">${ico('pin')} Quito, Ecuador</p>
        <h1 id="customer-title">Servicios a domicilio</h1>
        <p>Elige un oficio, consulta el precio estimado y solicita asistencia urgente o agenda una visita.</p>
        <div class="actions">
          ${button('Agendar servicio', 'schedule', 'primary', 'cal')}
          ${button('Pedir asistencia urgente', 'emergency', 'danger', 'alert')}
        </div>
      </div>
      <div class="hero-visual">
        <img src="hero.jpg" width="1000" height="666" alt="" fetchpriority="high">
      </div>
    </section>
    <section class="customer-services" aria-labelledby="services-title">
      <h2 id="services-title">¿En qué podemos ayudarte?</h2>
      ${note}
      <div class="customer-category-grid">
        ${list.map(category => `
          <button type="button" class="customer-category" data-action="category" data-id="${esc(category.id)}">
            <span class="customer-category-mark">${ico(categoryIcons[category.id] || 'box')}${ico('chev')}</span>
            <strong>${esc(category.name)}</strong>
            ${category.description ? `<span class="note">${esc(category.description)}</span>` : ''}
          </button>`).join('')}
      </div>
    </section>`, options);
}

async function loadCatalog() {
  if (!await ready) {
    catalogState = 'error';
    if (view === 'home') showHome({ focus: false });
    return;
  }
  const [groupResult, serviceResult] = await Promise.all([
    sb.from('categories').select('id,name,description,questions').eq('active', true).order('name'),
    sb.from('services').select('id,category_id,name,description,mode,unit,base_price,extra_fee,duration_minutes')
      .eq('active', true).order('name'),
  ]);
  if (groupResult.error || serviceResult.error) {
    catalogState = 'error';
  } else {
    services = serviceResult.data ?? [];
    const availableCategories = new Set(services.map(service => service.category_id));
    categories = (groupResult.data ?? []).filter(category => availableCategories.has(category.id));
    const categoryOrder = defaultCategories.map(category => category.id);
    const position = category => categoryOrder.includes(category.id) ? categoryOrder.indexOf(category.id) : categoryOrder.length;
    categories.sort((a, b) => position(a) - position(b));
    catalogState = 'loaded';
  }
  if (view === 'home') showHome({ focus: false });
}

function begin(mode, categoryId = '') {
  if (catalogState !== 'loaded') {
    display('service', `<div class="customer-narrow customer-view">${backHome()}
      <div class="panel">
        <h1>Catálogo de servicios</h1>
        <p class="note">${catalogState === 'loading' ? 'El catálogo está cargando. Intenta nuevamente en unos segundos.' : 'No pudimos abrir el catálogo. Vuelve al inicio y comprueba la conexión.'}</p>
        ${button('Volver al inicio', 'home')}
      </div></div>`);
    return;
  }
  const categoryHasSchedule = services.some(service => service.category_id === categoryId && service.mode === 'agendado');
  draft = {
    step: 0, mode: mode || (categoryHasSchedule ? 'agendado' : 'emergencia'), categoryId, serviceId: '',
    details: {}, address: '', lat: null, lng: null, date: '', scheduledAt: '', slots: [], slotState: '',
    name: customerProfile?.full_name ?? '', phone: customerProfile?.phone ?? '',
    requestId: crypto.randomUUID(), quote: null, busy: false, error: '',
  };
  const options = draftServices();
  if (options.length === 1) draft.serviceId = options[0].id;
  renderStep();
}

function draftServices() {
  return services.filter(service => service.category_id === draft.categoryId && service.mode === draft.mode);
}

function progress() {
  return `<ol class="customer-progress" aria-label="Progreso de la solicitud">
    ${stepNames.map((step, index) => `<li ${index === draft.step ? 'aria-current="step"' : ''}
      class="${index < draft.step ? 'progress-done' : ''}">${esc(step)}</li>`).join('')}
  </ol>`;
}

function renderStep({ focus = true } = {}) {
  const forms = [serviceForm, questionsForm, locationForm, reviewForm];
  display('request', `<div class="customer-narrow customer-view">
    ${button(draft.step === 0 ? 'Inicio' : 'Atrás', 'back', 'ghost customer-back', 'back')}
    ${progress()}
    <section class="panel" aria-labelledby="request-title">${forms[draft.step]()}</section>
  </div>`, { focus });
}

function serviceOptions(options, current, emptyLabel) {
  return `<option value="">${esc(emptyLabel)}</option>
    ${options.map(option => `<option value="${esc(option.id)}" ${option.id === current ? 'selected' : ''}>${esc(option.name)}</option>`).join('')}`;
}

function serviceFacts(service) {
  if (!service) return '';
  return `<div class="customer-service-facts">
    <span>Desde ${usd(service.base_price)} · ${esc(UNITS[service.unit] ?? service.unit)}</span>
    <span>${ico('cal')} ${esc(service.duration_minutes)} min estimados</span>
  </div>${service.description ? `<p class="note">${esc(service.description)}</p>` : ''}`;
}

function serviceForm() {
  const available = categories.filter(category => services.some(service => service.category_id === category.id && service.mode === draft.mode));
  const matching = draftServices();
  return `<h1 id="request-title">Elige el servicio</h1>
    <form id="request-form" data-form="service">
      <fieldset class="customer-mode">
        <legend>Modalidad</legend>
        ${Object.entries(modes).map(([value, label]) => `
          <label><input type="radio" name="mode" value="${value}" ${draft.mode === value ? 'checked' : ''}>${esc(label)}</label>`).join('')}
      </fieldset>
      ${available.length ? '' : '<p class="notice">Esta modalidad no tiene servicios disponibles.</p>'}
      <label class="field"><span>Oficio</span><select name="category" required>
        ${serviceOptions(available, draft.categoryId, 'Selecciona un oficio')}
      </select></label>
      <label class="field"><span>${draft.mode === 'emergencia' ? 'Tipo de emergencia' : 'Servicio'}</span>
        <select name="service" required ${matching.length ? '' : 'disabled'}>
          ${serviceOptions(matching, draft.serviceId, 'Selecciona un servicio')}
        </select>
      </label>
      ${serviceFacts(activeService())}
      <div class="actions"><button class="btn primary" type="submit" ${activeService() ? '' : 'disabled'}>Continuar</button></div>
    </form>`;
}

function questionInput(question) {
  const name = `q_${question.key}`;
  const value = draft.details[question.key] ?? '';
  const required = question.required ? 'required' : '';
  const label = esc(question.label);
  if (question.type === 'select') {
    const options = (question.options ?? []).map(option => ({ id: option, name: option }));
    return `<label class="field"><span>${label}</span><select name="${esc(name)}" ${required}>${serviceOptions(options, value, 'Selecciona una opción')}</select></label>`;
  }
  const constraints = question.type === 'number'
    ? `step="any" min="${esc(question.min ?? -1000000)}" max="${esc(question.max ?? 1000000)}"`
    : 'maxlength="500"';
  return `<label class="field"><span>${label}</span><input type="${question.type === 'number' ? 'number' : 'text'}" name="${esc(name)}" value="${esc(value)}" ${constraints} ${required}></label>`;
}

function questionsForm() {
  const questions = answersFor(categoryOf(draft.categoryId), draft.mode);
  return `<h1 id="request-title">Cuéntanos qué necesitas</h1>
    <p class="note">${esc(activeService().name)}</p>
    <form id="request-form" data-form="details">
      ${questions.map(questionInput).join('')}
      <label class="field"><span>Notas adicionales <small>(opcional)</small></span>
        <textarea name="notes" rows="3" maxlength="1000" placeholder="Información que ayude al profesional">${esc(draft.details.notes)}</textarea>
      </label>
      <div class="actions"><button type="submit" class="btn primary">Continuar</button></div>
    </form>`;
}

function advanceDay(value, days) {
  const date = new Date(`${value}T12:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}

function slotOptions() {
  if (!draft.date) return '<p class="note">Selecciona una fecha para ver los horarios.</p>';
  if (draft.slotState === 'loading') return '<p class="note" role="status">Buscando horarios disponibles…</p>';
  if (draft.slotState === 'error') return '<p class="notice error" role="alert">No pudimos consultar la disponibilidad.</p>' + button('Volver a intentar', 'retry-slots');
  if (!draft.slots.some(slot => slot.available)) return '<p class="note">No hay horarios disponibles para esta fecha. Elige otro día.</p>';
  return `<fieldset class="customer-slots"><legend>Horarios de Quito</legend>
    ${draft.slots.map(({ slot_at, available }) => `<label>
      <input type="radio" name="slot" value="${esc(slot_at)}" ${available ? '' : 'disabled'}
        ${slot_at === draft.scheduledAt ? 'checked' : ''} required>
      ${esc(quitoTime.format(new Date(slot_at)))}
    </label>`).join('')}
  </fieldset>`;
}

function locationForm() {
  const scheduled = draft.mode === 'agendado';
  const signedIn = Boolean(customerProfile);
  const canReview = !scheduled || draft.slots.some(slot => slot.available);
  return `<h1 id="request-title">Ubicación y contacto</h1>
    <form id="request-form" data-form="location">
      <label class="field"><span>Dirección en Quito</span>
        <input name="address" autocomplete="street-address" minlength="3" maxlength="500" required
          placeholder="Calle, número y sector" value="${esc(draft.address)}">
      </label>
      <div class="customer-location-actions">
        ${button('Usar mi ubicación', 'locate', 'secondary', 'pin')}
        <span class="note" id="location-status" role="status">${draft.lat != null ? 'Ubicación GPS añadida.' : 'GPS opcional'}</span>
        <button type="button" class="btn ghost" data-action="clear-location" ${draft.lat == null ? 'hidden' : ''}>Quitar GPS</button>
      </div>
      ${scheduled ? `<div class="customer-appointment">
        <label class="field"><span>Fecha de la visita</span>
          <input type="date" name="date" min="${today()}" max="${advanceDay(today(), 30)}" value="${esc(draft.date)}" required>
        </label>
        <div id="customer-slots" aria-live="polite">${slotOptions()}</div>
      </div>` : ''}
      <div class="field-grid">
        <label class="field"><span>Nombre de contacto</span><input name="name" autocomplete="name" value="${esc(draft.name)}" minlength="2" maxlength="100" required></label>
        <label class="field"><span>Teléfono o WhatsApp</span><input name="phone" type="tel" autocomplete="tel" value="${esc(draft.phone)}"
          placeholder="099 123 4567" minlength="7" maxlength="25" required></label>
      </div>
      ${scheduled && !signedIn ? '<p class="note">Para agendar, inicia sesión o crea una cuenta. Conservaremos los datos que ingresaste en esta página.</p>' : ''}
      ${formError()}
      <div class="actions">
        ${scheduled && !signedIn
          ? button('Iniciar sesión para agendar', 'resume-auth', 'primary')
          : `<button id="location-next" type="submit" class="btn primary" ${canReview ? '' : 'disabled'}>Revisar solicitud</button>`}
      </div>
    </form>`;
}

function saveLocation(form) {
  const data = new FormData(form);
  draft.address = String(data.get('address') ?? '').trim();
  draft.name = String(data.get('name') ?? '').trim();
  draft.phone = String(data.get('phone') ?? '').trim();
  const nextDate = String(data.get('date') ?? '');
  if (nextDate !== draft.date) {
    draft.date = nextDate;
    draft.scheduledAt = '';
    draft.slots = [];
    draft.slotState = '';
  }
  if (data.has('slot')) draft.scheduledAt = String(data.get('slot'));
}

async function refreshSlots() {
  if (!draft.date) return;
  const lookup = {};
  const date = draft.date;
  const serviceId = draft.serviceId;
  draft.slotLookup = lookup;
  draft.slotState = 'loading';
  draft.slots = [];
  draft.scheduledAt = '';
  updateSlots();
  try {
    const result = await rpc('taken_slots', { p_service_id: serviceId, p_date: date });
    if (draft?.slotLookup !== lookup || date !== draft.date || serviceId !== draft.serviceId) return;
    draft.slots = result ?? [];
    draft.slotState = 'loaded';
  } catch {
    if (draft?.slotLookup !== lookup || date !== draft.date || serviceId !== draft.serviceId) return;
    draft.slotState = 'error';
  }
  updateSlots();
}

function updateSlots() {
  const section = $('#customer-slots');
  if (!section) return;
  section.innerHTML = slotOptions();
  const next = $('#location-next');
  if (next) next.disabled = !draft.slots.some(slot => slot.available);
}

function locationMessage(text) {
  $('#location-status').textContent = text;
  $('[data-action="clear-location"]').hidden = draft.lat == null;
}

function locate() {
  if (!navigator.geolocation) return locationMessage('La ubicación del dispositivo no está disponible.');
  const currentDraft = draft;
  const form = $('#request-form');
  const control = $('[data-action="locate"]');
  control.disabled = true;
  locationMessage('Buscando tu ubicación…');
  const stillActive = () => draft === currentDraft && $('#request-form') === form;
  navigator.geolocation.getCurrentPosition(({ coords }) => {
    if (!stillActive()) return;
    draft.lat = Number(coords.latitude.toFixed(6));
    draft.lng = Number(coords.longitude.toFixed(6));
    control.disabled = false;
    locationMessage('Ubicación GPS añadida.');
  }, () => {
    if (!stillActive()) return;
    control.disabled = false;
    locationMessage('No pudimos obtener tu ubicación. Puedes continuar con la dirección.');
  }, { enableHighAccuracy: false, timeout: 10000, maximumAge: 60000 });
}

function formError() {
  return draft.error ? `<p class="notice error" id="request-error" role="alert">${esc(draft.error)}</p>` : '';
}

function reviewForm() {
  const service = activeService();
  const questions = answersFor(categoryOf(draft.categoryId), draft.mode);
  const rows = [
    ['Modalidad', modes[draft.mode]],
    ['Oficio', categoryOf(draft.categoryId)?.name],
    ['Servicio', service.name],
    ...questions.filter(question => Object.hasOwn(draft.details, question.key)).map(question => [question.label, draft.details[question.key]]),
  ];
  if (draft.details.notes) rows.push(['Notas', draft.details.notes]);
  rows.push(['Dirección', draft.address], ['Contacto', `${draft.name} · ${draft.phone}`]);
  if (draft.scheduledAt) rows.push(['Fecha y hora', fdate(draft.scheduledAt)]);
  const note = service.unit === 'por_hora'
    ? 'El estimado corresponde a la primera hora. Las horas adicionales se cotizan con el equipo.'
    : 'El precio es referencial. El equipo confirmará el valor final y cualquier ajuste.';
  return `<h1 id="request-title">Revisa tu solicitud</h1>
    <dl class="customer-summary">${rows.map(([key, value]) => summaryRow(key, value)).join('')}</dl>
    ${draft.quote ? moneyBreakdown(draft.quote) + `<p class="note">${esc(note)}</p>` : draft.busy ? '<p class="note" role="status">Calculando el precio estimado…</p>' : ''}
    ${formError()}
    <div class="actions">
      ${draft.quote
        ? `<button type="button" class="btn primary" data-action="submit" ${draft.busy ? 'disabled' : ''}>
          ${draft.busy ? 'Enviando…' : draft.mode === 'emergencia' ? 'Solicitar asistencia' : 'Solicitar cita'}
        </button>`
        : draft.busy ? '' : button('Volver a cotizar', 'quote', 'primary')}
    </div>`;
}

async function loadQuote(message = '') {
  const lookup = {};
  draft.quoteLookup = lookup;
  draft.error = message;
  draft.busy = true;
  renderStep();
  try {
    const quote = await rpc('market_quote', { p_service_id: draft.serviceId });
    if (draft?.quoteLookup !== lookup || draft.step !== 3 || view !== 'request') return;
    draft.quote = quote;
  } catch (error) {
    if (draft?.quoteLookup !== lookup || draft.step !== 3 || view !== 'request') return;
    draft.error = error.message;
  }
  draft.busy = false;
  renderStep({ focus: false });
}

async function submitOrder() {
  if (draft.busy || !draft.quote) return;
  const currentDraft = draft;
  draft.busy = true;
  draft.error = '';
  renderStep({ focus: false });
  try {
    const result = await createOrder({
      service_id: draft.serviceId, details: draft.details, address: draft.address,
      lat: draft.lat, lng: draft.lng, scheduled_at: draft.scheduledAt || null,
      guest_name: draft.name, guest_phone: draft.phone, request_id: draft.requestId,
      quoted_total: Number(draft.quote.total_amount),
    });
    if (draft !== currentDraft || view !== 'request') return;
    confirmation = { result, serviceName: activeService().name };
    showConfirmation();
  } catch (error) {
    if (draft !== currentDraft || view !== 'request') return;
    draft.busy = false;
    draft.error = error.message;
    if (error.code === 'quote_changed') {
      draft.quote = null;
      await loadQuote('El precio cambió. Revisa el nuevo estimado antes de confirmar.');
    } else if (error.code === 'login_required' && draft.mode === 'agendado') {
      customerProfile = null;
      draft.step = 2;
      showAuth(true);
    } else if (error.code === 'slot_unavailable') {
      draft.step = 2;
      renderStep();
      await refreshSlots();
    } else {
      renderStep({ focus: false });
    }
  }
}

function supportLink(ref) {
  const message = ref ? `Hola, quisiera consultar el pedido ${ref}.` : 'Hola, necesito ayuda con A Punto.';
  return whatsappLink(CONFIG.SUPPORT_WHATSAPP, message);
}

function trackingUrl(ref, token) {
  const url = new URL(location.href);
  url.search = '';
  url.hash = new URLSearchParams({ ref, clave: token }).toString();
  return url.href;
}

function orderStatus(status) {
  return `<span class="badge ${esc(status)}">${esc(ST[status] ?? status)}</span>`;
}

function showConfirmation() {
  const { result, serviceName } = confirmation;
  const support = supportLink(result.ref);
  display('confirmation', `<div class="customer-narrow customer-view">
    <div class="panel">
      <span class="customer-success-symbol">${ico('check')}</span>
      <h1>Recibimos tu solicitud</h1>
      <p class="note">${esc(serviceName)} · El equipo revisará la solicitud y se pondrá en contacto contigo.</p>
      <div class="customer-ref"><span>Referencia del pedido</span><strong>${esc(result.ref)}</strong></div>
      <div class="customer-order-heading"><span>Estado del servicio</span>${orderStatus(result.status)}</div>
      ${moneyBreakdown(result)}
      ${result.tracking_token ? `<div class="customer-track-details">
        <p>Guarda el enlace o la clave privada para seguir este pedido.</p>
        <p class="note">Clave de seguimiento <samp>${esc(result.tracking_token)}</samp></p>
        <p class="note" id="copy-status" role="status"></p>
      </div>` : ''}
      <div class="actions">
        ${result.tracking_token ? button('Ver seguimiento', 'track-confirmation', 'primary') : button('Ver mis pedidos', 'account', 'primary')}
        ${result.tracking_token ? button('Copiar enlace de seguimiento', 'copy-tracking') : ''}
        ${support ? `<a class="btn secondary" href="${esc(support)}" target="_blank" rel="noopener noreferrer">${ico('chat')} WhatsApp</a>` : ''}
        ${button('Volver al inicio', 'home', 'ghost')}
      </div>
    </div>
  </div>`);
}

async function copyTracking() {
  const { ref, tracking_token: token } = confirmation.result;
  const status = $('#copy-status');
  try {
    await navigator.clipboard.writeText(trackingUrl(ref, token));
    status.textContent = 'Enlace copiado.';
  } catch {
    status.textContent = 'No pudimos copiar el enlace. Guarda la referencia y la clave que aparecen arriba.';
  }
}

function showTracking(ref = '', token = '') {
  tracking = { ref, token };
  display('track', `<div class="customer-narrow customer-view">${backHome()}
    <div class="panel">
      <h1>Seguimiento de un pedido</h1>
      <p class="note">Usa la referencia y la clave privada que recibiste al enviar tu solicitud.</p>
      <form id="track-form" data-form="track">
        <div class="field-grid">
          <label class="field"><span>Referencia</span><input name="ref" required maxlength="40" autocapitalize="characters"
            value="${esc(ref)}" autocomplete="off"></label>
          <label class="field"><span>Clave privada</span><input name="token" required maxlength="36" spellcheck="false" autocapitalize="off"
            value="${esc(token)}" autocomplete="off"></label>
        </div>
        <div class="actions"><button class="btn primary" type="submit">Consultar estado</button></div>
      </form>
      <div id="tracking-result" class="customer-track-details" aria-live="polite"></div>
    </div></div>`);
  if (ref && token) loadTracking(ref, token);
}

async function loadTracking(ref, token) {
  const current = tracking;
  const target = $('#tracking-result');
  const submit = $('#track-form button[type="submit"]');
  if (!validTrackingToken.test(token)) {
    target.innerHTML = '<p class="notice error" role="alert">Revisa la referencia y la clave de seguimiento.</p>';
    return;
  }
  target.innerHTML = '<p class="note" role="status">Consultando pedido…</p>';
  submit.disabled = true;
  try {
    if (!await ready) throw new Error('El seguimiento no está disponible en este momento.');
    const result = await rpc('market_track_order', { p_ref: ref, p_token: token });
    if (view !== 'track' || tracking !== current) return;
    if (!result) throw new Error('Revisa la referencia y la clave de seguimiento.');
    const support = supportLink(result.ref);
    target.innerHTML = `<div class="customer-order-heading"><h2>${esc(result.service_name || 'Servicio solicitado')}</h2>${orderStatus(result.status)}</div>
      <dl class="customer-summary">
        ${summaryRow('Referencia', result.ref)}
        ${result.scheduled_at ? summaryRow('Fecha y hora', fdate(result.scheduled_at)) : ''}
        ${summaryRow('Total', usd(result.total_amount))}
        ${summaryRow('Pago', PAYMENT[result.payment_status] ?? result.payment_status)}
        ${result.updated_at ? summaryRow('Última actualización', fdate(result.updated_at)) : ''}
      </dl>
      ${support ? `<a class="btn secondary" href="${esc(support)}" target="_blank" rel="noopener noreferrer">${ico('chat')} Consultar por WhatsApp</a>` : ''}`;
  } catch (error) {
    if (view === 'track' && tracking === current) {
      target.innerHTML = `<p class="notice error" role="alert">${esc(error.message)}</p>`;
    }
  } finally {
    submit.disabled = false;
  }
}

async function showAuth(resume = false) {
  const currentDraft = draft;
  display('auth', `<div class="customer-narrow customer-view">
    ${resume ? button('Volver a mi solicitud', 'resume-request', 'ghost customer-back', 'back') : backHome()}
    <div id="customer-auth"><p class="note" role="status">Cargando acceso…</p></div>
  </div>`);
  const section = $('#customer-auth');
  if (!await ready) {
    section.innerHTML = '<p class="notice error" role="alert">El acceso a cuentas no está disponible en este momento.</p>';
    return;
  }
  if ($('#customer-auth') !== section) return;
  authView(section, async () => {
    customerProfile = await profile();
    if ($('#customer-auth') !== section) return;
    if (resume && currentDraft === draft && customerProfile) {
      draft.name ||= customerProfile.full_name ?? '';
      draft.phone ||= customerProfile.phone ?? '';
      renderStep();
    } else if (customerProfile) {
      showOrders();
    } else {
      throw new Error('No se pudo cargar el perfil.');
    }
  });
}

function orderCard(order) {
  const support = supportLink(order.ref);
  return `<article class="panel">
    <div class="customer-order-heading">
      <h2>${esc(order.services?.name || (order.is_emergency ? 'Asistencia urgente' : 'Servicio agendado'))}</h2>
      ${orderStatus(order.status)}
    </div>
    <div class="customer-order-details">
      <p><strong>${esc(order.ref)}</strong> · ${usd(order.total_amount ?? order.price)}</p>
      <p class="note">${order.scheduled_at ? fdate(order.scheduled_at) : fdate(order.created_at)}</p>
      <p class="note">${esc(order.address)}</p>
      <p class="note">Pago · ${esc(PAYMENT[order.payment_status] ?? order.payment_status)}</p>
    </div>
    <div class="actions">
      ${order.status === 'nuevo' && order.payment_status === 'pendiente' ? `<button type="button" class="btn secondary" data-action="cancel-order" data-id="${esc(order.id)}">Cancelar pedido</button>` : ''}
      ${support ? `<a class="btn secondary" href="${esc(support)}" target="_blank" rel="noopener noreferrer">${ico('chat')} WhatsApp</a>` : ''}
    </div>
  </article>`;
}

async function showOrders() {
  if (!customerProfile) return showAuth();
  display('orders', `<div class="customer-narrow customer-view">
    ${backHome()}
    <div class="customer-order-heading"><h1>Mis pedidos</h1>
      <div class="actions">
        ${['staff', 'admin'].includes(customerProfile.role) ? '<a class="btn secondary" href="admin.html">Panel operativo</a>' : ''}
        ${button('Cerrar sesión', 'signout')}
      </div>
    </div>
    <p class="notice error customer-data-error" id="orders-error" role="alert" hidden></p>
    <div id="customer-orders" class="customer-view"><p class="note" role="status">Cargando pedidos…</p></div>
  </div>`);
  const list = $('#customer-orders');
  const { data, error } = await sb.from('orders')
    .select('id,ref,is_emergency,status,payment_status,address,scheduled_at,created_at,total_amount,price,services(name)')
    .eq('user_id', customerProfile.id).order('created_at', { ascending: false }).limit(50);
  if ($('#customer-orders') !== list) return;
  if (error) {
    list.innerHTML = '<p class="notice error" role="alert">No pudimos consultar tus pedidos.</p>' + button('Volver a intentar', 'account');
  } else if (!data.length) {
    list.innerHTML = '<div class="panel"><p class="note">Todavía no tienes pedidos.</p>' + button('Solicitar un servicio', 'schedule', 'primary') + '</div>';
  } else {
    list.innerHTML = data.map(orderCard).join('');
  }
}

async function cancelOrder(control) {
  if (!window.confirm('¿Confirmas que quieres cancelar este pedido?')) return;
  control.disabled = true;
  try {
    await rpc('market_cancel_order', { p_order_id: control.dataset.id });
    if (view === 'orders') showOrders();
  } catch (error) {
    const notice = $('#orders-error');
    if (notice) {
      notice.hidden = false;
      notice.textContent = error.message;
    }
    control.disabled = false;
  }
}

async function signOut() {
  const { error } = await sb.auth.signOut({ scope: 'local' });
  if (error) {
    const notice = $('#orders-error');
    notice.hidden = false;
    notice.textContent = 'No pudimos cerrar la sesión. Intenta nuevamente.';
    return;
  }
  customerProfile = null;
  draft = null;
  confirmation = null;
  tracking = null;
  showHome();
}

function resetServiceFields() {
  draft.details = {};
  draft.scheduledAt = '';
  draft.date = '';
  draft.slots = [];
  draft.slotState = '';
  draft.quote = null;
  draft.requestId = crypto.randomUUID();
}

function saveDetails(form) {
  const data = new FormData(form);
  const questions = answersFor(categoryOf(draft.categoryId), draft.mode);
  const details = {};
  for (const question of questions) {
    const raw = String(data.get(`q_${question.key}`) ?? '');
    const value = question.type === 'select' ? raw : raw.trim();
    if (value) details[question.key] = question.type === 'number' ? Number(value) : value;
  }
  const notes = String(data.get('notes') ?? '').trim();
  if (notes) details.notes = notes;
  draft.details = details;
}

function back() {
  if (draft.busy && draft.quote) return;
  if (!draft.step) return showHome();
  const form = $('#request-form');
  if (draft.step === 1 && form) saveDetails(form);
  if (draft.step === 2 && form) saveLocation(form);
  draft.step -= 1;
  draft.error = '';
  draft.busy = false;
  renderStep();
}

document.addEventListener('click', event => {
  const control = event.target.closest('[data-action]');
  if (!control) return;
  event.preventDefault();
  const action = control.dataset.action;
  if (draft?.busy && draft.quote && view === 'request') return;
  switch (action) {
    case 'home': showHome(); break;
    case 'reload': catalogState = 'loading'; showHome({ focus: false }); loadCatalog(); break;
    case 'schedule': begin('agendado'); break;
    case 'emergency': begin('emergencia'); break;
    case 'category': begin(null, control.dataset.id); break;
    case 'back': back(); break;
    case 'locate': locate(); break;
    case 'clear-location': draft.lat = null; draft.lng = null; locationMessage('GPS opcional'); break;
    case 'retry-slots': refreshSlots(); break;
    case 'quote': loadQuote(); break;
    case 'submit': submitOrder(); break;
    case 'track': showTracking(); break;
    case 'track-confirmation': showTracking(confirmation.result.ref, confirmation.result.tracking_token); break;
    case 'copy-tracking': copyTracking(); break;
    case 'account': showOrders(); break;
    case 'resume-auth': saveLocation($('#request-form')); showAuth(true); break;
    case 'resume-request': renderStep(); break;
    case 'signout': signOut(); break;
    case 'cancel-order': cancelOrder(control); break;
  }
});

customerApp.addEventListener('change', event => {
  if (!draft || view !== 'request') return;
  const { name, value } = event.target;
  if (draft.step === 0) {
    if (name === 'mode') {
      draft.mode = value;
      if (!draftServices().length) draft.categoryId = '';
      draft.serviceId = '';
    } else if (name === 'category') {
      draft.categoryId = value;
      draft.serviceId = '';
    } else if (name === 'service') {
      draft.serviceId = value;
    } else {
      return;
    }
    resetServiceFields();
    if (!draft.serviceId && draftServices().length === 1) draft.serviceId = draftServices()[0].id;
    renderStep({ focus: false });
    customerApp.querySelector(`[name="${name}"]${name === 'mode' ? ':checked' : ''}`)?.focus();
  } else if (draft.step === 2 && name === 'date') {
    saveLocation($('#request-form'));
    if (value && !event.target.validity.valid) {
      updateSlots();
      return;
    }
    if (draft.date) refreshSlots();
    else updateSlots();
  }
});

customerApp.addEventListener('submit', event => {
  const kind = event.target.dataset.form;
  if (!kind) return;
  event.preventDefault();
  if (kind === 'track') {
    const data = new FormData(event.target);
    loadTracking(String(data.get('ref')).trim(), String(data.get('token')).trim());
  } else if (kind === 'service' && activeService()) {
    draft.step = 1;
    renderStep();
  } else if (kind === 'details') {
    saveDetails(event.target);
    draft.step = 2;
    renderStep();
  } else if (kind === 'location') {
    saveLocation(event.target);
    if (draft.mode === 'agendado' && !customerProfile) return showAuth(true);
    if (draft.mode === 'agendado' && !draft.scheduledAt) return;
    if (draft.address.length < 3 || draft.name.length < 2 || !wa(draft.phone)) {
      draft.error = 'Revisa la dirección, el nombre y el número de contacto.';
      renderStep();
      return;
    }
    draft.step = 3;
    draft.quote = null;
    loadQuote();
  }
});

async function startCustomer() {
  const params = new URLSearchParams(location.hash.slice(1));
  const ref = params.get('ref');
  const token = params.get('clave');
  if (ref && token) {
    history.replaceState(null, '', location.pathname + location.search);
    showTracking(ref, token);
  } else {
    showHome({ focus: false });
  }
  const client = await ready;
  if (client) {
    const link = supportLink();
    const footer = $('#customer-support');
    if (link) {
      footer.href = link;
      footer.hidden = false;
    }
    profile().then(me => {
      customerProfile = me;
      $('#nav [data-action="account"]').textContent = me ? 'Mis pedidos' : 'Mi cuenta';
      if (me && view === 'request' && !draft.name && !draft.phone && draft.step < 2) {
        draft.name = me.full_name ?? '';
        draft.phone = me.phone ?? '';
      }
    }).catch(() => {
      // A failed profile read keeps guest assistance available.
    });
  }
  await loadCatalog();
}

startCustomer();
