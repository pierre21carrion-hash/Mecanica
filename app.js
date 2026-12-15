'use strict';

const customerApp = $('#app');
const modes = { agendado: 'Agendar servicio', emergencia: 'Emergencia', cotizacion: 'Pedir propuestas', visita_tecnica: 'Visita técnica', proyecto: 'Proyecto' };
const contactWindows = [['manana','Por la mañana'],['tarde','Por la tarde'],['flexible','Cualquier horario']];
const contactLabel = value => contactWindows.find(([id]) => id === value)?.[1];
const stepNames = ['Servicio', 'Detalles', 'Ubicación', 'Revisión'];
const catalogSearch = window.A_PUNTO_SEARCH;
const catalogGroups = catalogSearch.groups;
const approvedIds = new Set(CONFIG.PILOT_SERVICE_IDS ?? []);
const canRequest = service => catalogSearch.pilotIds.has(service.id) && (CONFIG.DEMO || approvedIds.has(service.id));
const categoryIcons = {
  limpieza: 'box', plomeria: 'drop', electricidad: 'pulse', instalaciones: 'layers', auto: 'car',
};
const validTrackingToken = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const quitoTime = new Intl.DateTimeFormat('es-EC', {
  timeZone: 'America/Guayaquil', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
});

let customerProfile = null;
let categories = [];
let services = [];
let catalogState = 'loading';
let catalogLoading;
let nextRequest;
let searchQuery = '';
let view = 'home';
let draft;
let confirmation;
let tracking;
let zones = [];
let savedAddresses = [];
const serviceModes = service => service.request_modes ?? [service.mode];
const groupPage = (id, section = '') => `./?categoria=${encodeURIComponent(id)}${section}`;
const groupsFor = rows => catalogGroups.filter(([id,,ids]) =>
  rows.some(service => ids.includes(service.id) || catalogSearch.groupInfo[id].categories.includes(service.category_id)));
const profilePage = (id, origin) => `./?perfil=${encodeURIComponent(id)}${origin ? '&amp;origen='+encodeURIComponent(origin) : ''}`;
const textLines = value => (value ?? '').split('\n').map(line => line.trim()).filter(Boolean);

const activeService = () => services.find(service => service.id === draft.serviceId);
const categoryOf = id => categories.find(category => category.id === id);
const answersFor = (category, mode) => (category?.questions ?? []).filter(question => !question.mode || question.mode === mode);
const button = (label, action, variant = 'secondary', icon = '') =>
  `<button type="button" class="btn ${variant}" data-action="${action}">${icon ? ico(icon) : ''}${label}</button>`;
const backHome = () => button('Inicio', 'home', 'ghost customer-back', 'back');
const summaryRow = (key, value) => `<div><dt>${esc(key)}</dt><dd>${esc(value)}</dd></div>`;

function display(newView, html, { focus = true } = {}) {
  view = newView;
  customerApp.dataset.view = newView;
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

function groupCard([id,name]) {
  return `<a class="customer-category" href="${groupPage(id)}">
    <span class="customer-category-mark">${ico(categoryIcons[id])}${ico('chev')}</span>
    <strong>${esc(name)}</strong><span class="note">Ver profesionales</span></a>`;
}

function homeCatalog() {
  return `<div class="customer-category-grid">${catalogGroups.map(groupCard).join('')}</div>`;
}

function updateHomeCatalog() {
  if (view === 'home') $('#home-catalog').innerHTML = homeCatalog();
  if (view === 'search') $('#search-results').innerHTML = searchResults(searchQuery);
  updateSuggestions();
}

function helpLink(topic = '') {
  const message = topic ? `Hola, necesito ayuda de A Punto con ${topic}.` : 'Hola, necesito ayuda con A Punto.';
  const link = whatsappLink(CONFIG.SUPPORT_WHATSAPP, message);
  return link ? `<a class="btn secondary" href="${esc(link)}" target="_blank" rel="noopener noreferrer">Consultar por WhatsApp</a>`
    : '';
}

function searchForm(query = '') {
  return `<form class="customer-search" role="search" data-form="search">
    <label class="field"><span>¿Qué necesitas resolver?</span>
      <input name="search" type="search" placeholder="Ej. fuga, limpieza o repisa" value="${esc(query)}"
        maxlength="100" required aria-controls="search-suggestions" autocomplete="off"></label>
    <button class="btn customer-cta" type="submit">Buscar</button>
  </form><div id="search-suggestions" class="actions" aria-label="Sugerencias de búsqueda"></div>`;
}

function updateSuggestions() {
  const panel = $('#search-suggestions');
  if (!panel) return;
  const query = $('[name="search"]').value;
  panel.innerHTML = catalogSearch.suggestions(query, services, categories).map(label =>
    `<button class="btn secondary" type="button" data-action="search-suggestion" data-query="${esc(label)}">${esc(label)}</button>`).join('');
}

function showHome(options) {
  const url = new URL(location.href);
  if (!options?.preserveLocation) {
    for (const key of ['buscar','categoria','detalle','perfil','origen','servicio','profesional','modalidad']) url.searchParams.delete(key);
  }
  if (url.href !== location.href) history.replaceState(null, '', url);
  document.title = 'A Punto · Servicios a domicilio en Quito';
  display('home', `
    <section class="customer-hero" aria-labelledby="customer-title">
      <div class="hero-visual">
        <img src="hero.jpg" width="1000" height="666" alt="" fetchpriority="high">
      </div>
      <div class="shell hero-inner">
        <div class="hero-copy">
          <p class="hero-location">Quito, Ecuador</p>
          <h1 id="customer-title">Servicios a <span>domicilio</span></h1>
          <p class="hero-description">Resuelve trabajos pequeños en Quito con alguien presente. Consulta el precio antes de confirmar y revisa quién viene cuando se asigne la visita.</p>
          <div class="actions">
            <a class="btn customer-cta" href="#servicios" data-action="home-section">Ver servicios ${ico('chev')}</a>
            ${button('Pedir asistencia urgente', 'emergency', 'danger', 'alert')}
          </div>
          ${button('Agendar servicio', 'schedule', 'ghost hero-schedule', 'cal')}
        </div>
      </div>
    </section>
    <section class="shell customer-services" aria-labelledby="servicios">
      <h2 id="servicios" tabindex="-1">¿En qué podemos ayudarte?</h2>
      ${searchForm()}
      <div id="home-catalog">${homeCatalog()}</div>
    </section>
    <section class="customer-guide" aria-labelledby="como-funciona">
      <div class="shell customer-guide-inner">
        <div>
          <h2 id="como-funciona" tabindex="-1">Cómo funciona</h2>
          <ol class="customer-steps">
            <li>Busca el oficio que necesitas.</li>
            <li>Agenda una visita o compara propuestas.</li>
            <li>Coordina y sigue el pedido desde tu espacio.</li>
          </ol>
        </div>
        <div class="customer-questions">
          <h3>Preguntas frecuentes</h3>
          <details><summary>¿Puedo pedir asistencia sin cuenta?</summary><p>Sí. Puedes pedir una urgencia, agendar o solicitar una cotización. Guarda la referencia y la clave privada para seguir tu pedido.</p></details>
          <details><summary>¿Cómo se define el precio?</summary><p>Antes de confirmar, revisa el precio, el rango o el costo de la visita. Los extras pendientes quedan fuera del total.</p></details>
          <details><summary>¿Qué hago si algo sale mal?</summary><p>Consulta la garantía, las opciones para cambiar la cita y el canal de reclamos en las <a href="confianza.html">condiciones del servicio</a>.</p></details>
        </div>
      </div>
    </section>
    <section class="shell customer-join" aria-labelledby="customer-join-title">
      <div>
        <h2 id="customer-join-title">Trabaja con nosotros</h2>
        <p>Registra tu oficio, experiencia y cobertura en Quito. Revisaremos tu solicitud.</p>
      </div>
      <a href="postular.html" class="btn customer-cta">Postular como profesional ${ico('chev')}</a>
    </section>`, options);
}

function openHomeSection(hash) {
  if (view !== 'home') showHome({ focus: false });
  const heading = document.getElementById(hash.slice(1));
  heading?.focus({ preventScroll: true });
  heading?.scrollIntoView({ block: 'start' });
}

function loadCatalog() {
  catalogLoading ??= fetchCatalog().finally(() => { catalogLoading = undefined; });
  return catalogLoading;
}

async function fetchCatalog() {
  if (!await ready) {
    catalogState = 'error';
    updateHomeCatalog();
    return;
  }
  const [groupResult, serviceResult, zoneResult] = await Promise.all([
    sb.from('categories').select('id,name,description,questions,sector_group').eq('active', true).order('name'),
    sb.from('services').select('id,category_id,name,description,mode,unit,base_price,extra_fee,duration_minutes,request_modes,price_ceiling,requires_credential,included_work,excluded_work')
      .eq('active', true).order('name'),
    sb.from('service_zones').select('id,name,lat,lng').order('name'),
  ]);
  if (groupResult.error || serviceResult.error) {
    console.warn('A Punto: error de catálogo', groupResult.error?.code, serviceResult.error?.code);
    catalogState = 'error';
  } else {
    services = serviceResult.data ?? [];
    zones = zoneResult.data ?? [];
    const availableCategories = new Set(services.map(service => service.category_id));
    categories = (groupResult.data ?? []).filter(category => availableCategories.has(category.id));

    catalogState = 'loaded';
  }
  updateHomeCatalog();
}

async function begin(mode, categoryId = '', { serviceId = '', providerId = '', providerName = '', address = '', zone = '', initialNote = '' } = {}) {
  if (catalogState === 'loading') {
    const screen = customerApp.firstElementChild;
    const intent = nextRequest = {};
    await loadCatalog();
    if (nextRequest !== intent || customerApp.firstElementChild !== screen) return;
  }
  if (catalogState !== 'loaded' || (mode && !services.some(service => canRequest(service) && serviceModes(service).includes(mode)))) {
    showOfflineRequest(mode);
    return;
  }
  if (serviceId && !services.some(service => service.id === serviceId && canRequest(service))) serviceId = '';
  const firstMode = services.flatMap(service => service.category_id === categoryId && canRequest(service) ? serviceModes(service) : []);
  draft = {
    step: 0, mode: mode || (firstMode.includes('agendado') ? 'agendado' : firstMode[0] ?? 'agendado'), categoryId, serviceId,
    details: {}, initialNote, address, zone, providerId, providerName, coupon: '', lat: null, lng: null, date: '', scheduledAt: '', slots: [], slotState: '', contactWindow: '',
    name: customerProfile?.full_name ?? '', phone: customerProfile?.phone ?? '',
    requestId: crypto.randomUUID(), quote: null, busy: false, error: '',
  };
  const options = draftServices();
  if (options.length === 1) draft.serviceId = options[0].id;
  renderStep();
}

function showOfflineRequest(mode) {
  const title = modes[mode] ?? 'Solicitar servicio';
  display('offline-request', `<section class="customer-narrow customer-view">${backHome()}<div class="panel">
    <h1>${esc(title)}</h1>
    <p class="notice">Por ahora no podemos registrar este pedido. Puedes reintentar desde aquí.</p>
    <form data-form="offline-request" data-mode="${esc(mode ?? '')}">
      <label class="field"><span>¿Qué necesitas resolver?</span><textarea name="problem" minlength="3" maxlength="300" required></textarea></label>
      <label class="field"><span>Sector de Quito</span><input name="sector" maxlength="80" required></label>
      <label class="field"><span>Horario que te sirve</span><input name="when" maxlength="80" required></label>
      <div class="actions">
        <button class="btn primary" type="button" data-action="retry-request">Reintentar solicitud</button>
        ${CONFIG.SUPPORT_WHATSAPP ? '<button class="btn secondary" type="submit">Preparar mensaje</button>' : ''}
      </div>
    </form>
    <p id="offline-status" class="note" role="status"></p>
    <div id="offline-help" aria-live="polite">${helpLink(title)}</div>
  </div></section>`);
}

async function retryRequest(button) {
  const form = button.form;
  const status = $('#offline-status');
  const mode = form.dataset.mode;
  button.disabled = true;
  status.textContent = 'Consultando disponibilidad…';
  try {
    await loadCatalog();
    if (!form.isConnected) return;
    if (catalogState !== 'loaded' || !services.some(service => canRequest(service) && (!mode || serviceModes(service).includes(mode)))) {
      status.textContent = 'El servicio sigue sin estar disponible. Tus datos se conservan en este formulario.';
      return;
    }
    const { problem, sector, when } = form.elements;
    const initialNote = [problem.value.trim(), sector.value.trim() && 'Sector: '+sector.value.trim(),
      when.value.trim() && 'Horario preferido: '+when.value.trim()].filter(Boolean).join('\n');
    begin(mode,'',{ initialNote });
  } catch {
    if (status.isConnected) status.textContent = 'No pudimos consultar el catálogo. Puedes volver a reintentar.';
  } finally {
    button.disabled = false;
  }
}

function searchResults(query) {
  if (catalogState !== 'loaded') return `<p class="notice" role="status">${catalogState === 'loading' ?
    'Estamos consultando el catálogo…' : 'Por ahora no podemos comprobar qué servicios están disponibles.'}</p>
    ${helpLink(query)}${catalogState === 'error' ? button('Recargar catálogo', 'reload') : ''}`;
  const { matches, related } = catalogSearch.search(query, services, categories);
  const found = groupsFor(matches);
  if (found.length) return `<div class="customer-category-grid">${found.map(groupCard).join('')}</div>`;
  const alternatives = groupsFor(related);
  return `<p class="notice">Todavía no ofrecemos un servicio para esta búsqueda.</p>${helpLink(query)}
    ${alternatives.length ? `<h2>Servicios relacionados</h2><div class="customer-category-grid">${alternatives.map(groupCard).join('')}</div>` : ''}`;
}

function searchCatalog(query, { share = true, focus = true } = {}) {
  searchQuery = query.trim().slice(0, 100);
  if (!searchQuery) return;
  if (share) {
    const url = new URL(location.href);
    for (const key of ['categoria','detalle','perfil','origen']) url.searchParams.delete(key);
    url.searchParams.set('buscar', searchQuery);
    url.hash = '';
    history.replaceState(null, '', url);
  }
  display('search', `<section class="customer-view customer-services">${backHome()}<h1>Resultados para ${esc(searchQuery)}</h1>
    ${searchForm(searchQuery)}<div id="search-results">${searchResults(searchQuery)}</div></section>`, { focus });
  updateSuggestions();
}

function showGroup(id, focusTeam = false) {
  const group = catalogGroups.find(entry => entry[0] === id);
  if (!group) {
    display('catalog', `<section class="customer-view"><h1>Servicio no disponible</h1><a class="btn secondary" href="./#servicios">Ver servicios</a></section>`);
    return;
  }
  const [, name, ids] = group;
  const { description,capabilities,categories:offices } = catalogSearch.groupInfo[id];
  document.title = `${name} · A Punto`;
  display('catalog', `<div class="customer-view catalog-detail group-detail">
    <a class="btn ghost customer-back" href="./#servicios">${ico('back')} Todos los servicios</a>
    <section class="panel catalog-service-intro group-intro">
      <span class="customer-category-mark" aria-hidden="true">${ico(categoryIcons[id])}</span>
      <h1>${esc(name)}</h1>
      <p>${esc(description)}</p>
      <a class="btn primary" data-action="view-team" href="#profesionales">Ver profesionales ${ico('chev')}</a>
    </section>
    <div class="market-grid catalog-scope">
      <section class="panel"><h2>Capacidades del oficio</h2><p>${esc(capabilities)}</p></section>
      <section class="panel"><h2>Experiencia del equipo</h2><p id="group-experience" class="note" aria-live="polite">Consultando las fichas publicadas…</p></section>
    </div>
    <section aria-labelledby="profesionales"><h2 id="profesionales" tabindex="-1">Profesionales de ${esc(name.toLocaleLowerCase('es-EC'))}</h2>
      <div id="group-directory" class="market-grid" aria-live="polite"></div>
    </section>
  </div>`);
  const directory = $('#group-directory');
  const experience = $('#group-experience');
  const loadTeam = async () => {
    directory.textContent = 'Cargando profesionales…';
    experience.textContent = 'Consultando las fichas publicadas…';
    try {
      if (!await ready) throw appError('service_unavailable');
      const people = await rpc('market_group_directory',{p_categories:offices,p_services:ids});
      if (!directory.isConnected) return;
      const years = people.map(person => person.experience_years).filter(value => value > 0);
      if (years.length) {
        const least = Math.min(...years), most = Math.max(...years);
        const range = least === most ? `${most} ${most === 1 ? 'año' : 'años'}` : `de ${least} a ${most} años`;
        experience.textContent = `Las fichas que declaran experiencia registran ${range} en su oficio. Revisa la trayectoria de cada profesional en su perfil.`;
      } else {
        experience.textContent = 'Aún no hay experiencia publicada para este oficio.';
      }
      directory.innerHTML = people.length ? people.map(person => providerCard(person,id)).join('')
        : '<div class="panel"><p>Todavía no hay profesionales publicados para este servicio.</p><a class="btn secondary" href="./#servicios">Explorar otros servicios</a></div>';
    } catch {
      if (!directory.isConnected) return;
      experience.textContent = 'Por ahora no pudimos consultar la experiencia del equipo.';
      directory.innerHTML = '<div class="panel"><p>No pudimos cargar los profesionales.</p><button class="btn secondary" type="button">Reintentar</button></div>';
      directory.querySelector('button').addEventListener('click',loadTeam);
    }
  };
  loadTeam();
  if (focusTeam) scrollToTeam();
}

function scrollToTeam() {
  const heading = $('#profesionales');
  if (!heading) return;
  history.replaceState(null,'','#profesionales');
  heading.focus({preventScroll:true});
  heading.scrollIntoView({block:'start'});
}

function infoList(lines, emptyText) {
  return lines.length ? `<ul class="catalog-info-list">${lines.map(line => `<li>${esc(line)}</li>`).join('')}</ul>`
    : `<p class="note">${esc(emptyText)}</p>`;
}

function providerAvatar(person) {
  const avatar = /^https:\/\/[A-Za-z0-9.-]+(?::\d+)?(?:\/|$)/.test(person.avatar ?? '') ? person.avatar : '';
  return `<span class="market-avatar">${avatar
    ? `<img src="${esc(avatar)}" alt="Foto de ${esc(person.name)}" width="72" height="72" loading="lazy" referrerpolicy="no-referrer">`
    : `<span aria-hidden="true">${esc(person.name.slice(0,2).toUpperCase())}</span>`}</span>`;
}

function providerFacts(person) {
  const score = person.rating == null || !person.review_count ? 'Sin calificaciones publicadas' :
    `${new Intl.NumberFormat('es-EC',{maximumFractionDigits:1}).format(person.rating)}/5 · ${person.review_count} ${person.review_count === 1 ? 'reseña' : 'reseñas'}`;
  const years = person.experience_years > 0 ? `${person.experience_years} ${person.experience_years === 1 ? 'año' : 'años'} de experiencia` : 'Experiencia por confirmar';
  return `<p class="note">${esc(years)} · ${esc(score)}${person.status === 'verificado' ? ' · Verificado' : ''}</p>`;
}

function providerCard(person, origin) {
  const references = textLines(person.public_references).slice(0,2);
  return `<article class="panel market-card catalog-provider">
    <div class="market-profile">${providerAvatar(person)}
      <div><h3>${esc(person.name)}</h3>${providerFacts(person)}</div>
    </div>
    ${references.length ? `<div><h4>Referencias</h4>${infoList(references,'')}</div>` : '<p class="note">Sin referencias publicadas</p>'}
    <a class="btn secondary" href="${profilePage(person.id,origin)}" aria-label="Ver perfil de ${esc(person.name)}">Ver perfil</a>
  </article>`;
}

async function showPublicProvider(id, origin) {
  const parent = catalogGroups.find(group => group[0] === origin);
  display('professional', `<section class="customer-view catalog-detail">
    <a class="btn ghost customer-back" href="${parent ? groupPage(origin,'#profesionales') : './#servicios'}">${ico('back')} ${parent ? 'Volver a '+esc(parent[1]) : 'Todos los servicios'}</a>
    <div id="provider-public" aria-live="polite">Cargando perfil…</div>
  </section>`);
  const panel = $('#provider-public');
  try {
    if (!validTrackingToken.test(id)) { panel.innerHTML = '<h1>Perfil no disponible</h1>'; return; }
    const [person] = await rpc('market_directory', { p_provider:id });
    if (!person) { panel.innerHTML = '<h1>Perfil no disponible</h1><p>Esta ficha ya no está publicada.</p>'; return; }
    if (!panel.isConnected) return;
    document.title = `${person.name} · A Punto`;
    const offered = services.filter(service => (person.service_ids ?? []).includes(service.id));
    const bookable = offered.filter(service => canRequest(service) && serviceModes(service).includes('agendado'));
    const orderLink = service => `./?servicio=${encodeURIComponent(service.id)}&amp;profesional=${encodeURIComponent(id)}&amp;modalidad=agendado`;
    const coverage = (person.coverage ?? []).map(key => zones.find(zone => zone.id === key)?.name).filter(Boolean);
    panel.classList.add('catalog-detail');
    panel.innerHTML = `<article class="panel market-profile catalog-provider-header">${providerAvatar(person)}
      <div><h1 tabindex="-1">${esc(person.name)}</h1><p>${esc(categoryOf(person.category_id)?.name || parent?.[1] || '')}</p>${providerFacts(person)}
      ${coverage.length ? `<p class="note">Atiende en ${esc(coverage.join(', '))}</p>` : ''}
      <div class="actions">
      ${bookable.length === 1 ? `<a class="btn primary" href="${orderLink(bookable[0])}">Agendar visita</a>` :
        bookable.length > 1 ? '<a class="btn primary" href="#agenda-profesional" data-action="provider-agenda">Ver opciones de agenda</a>' :
        '<p class="note">Agenda en línea sin disponibilidad por ahora.</p>'}
      ${customerProfile ? `<button class="btn secondary" data-action="favorite" data-id="${esc(id)}">Guardar perfil</button><p id="favorite-result" role="status"></p>` : ''}
      </div></div></article>
      <section class="panel"><h2>Sobre el profesional</h2><p class="catalog-bio">${esc(person.bio || 'Información por publicar.')}</p></section>
      <section class="panel"><h2>Trayectoria</h2><p class="catalog-bio">${esc(person.experience_summary || 'Todavía no hay detalles de la trayectoria.')}</p></section>
      <section class="panel"><h2>Referencias</h2>${infoList(textLines(person.public_references),'Sin referencias publicadas.')}</section>
      <section class="panel"><h2>Reseñas de clientes</h2>
        ${person.reviews?.length ? `<ul class="market-items">${person.reviews.map(review => `<li><strong>${esc(review.rating)}/5</strong><p>${esc(review.detail)}</p></li>`).join('')}</ul>` :
          '<p class="note">Este profesional aún no tiene reseñas publicadas.</p>'}</section>
      ${person.portfolio?.length ? `<section><h2>Trabajos anteriores</h2><div class="market-grid">${person.portfolio.map(entry =>
        `<article class="panel"><h3>${esc(entry.title)}</h3><p>${esc(entry.detail)}</p>
          ${entry.photo ? `<img class="market-portfolio-image" data-portfolio="${esc(entry.photo)}" alt="${esc(entry.title)}" hidden>` : ''}</article>`).join('')}</div></section>` : ''}
      ${bookable.length > 1 ? `<section class="panel"><h2 id="agenda-profesional" tabindex="-1">Agenda de ${esc(person.name)}</h2>
        <div class="actions">${bookable.map(service => `<a class="btn secondary" href="${orderLink(service)}">${esc(service.name)}</a>`).join('')}</div></section>` : ''}`;
    panel.querySelector('h1').focus({preventScroll:true});
    for (const photo of panel.querySelectorAll('[data-portfolio]')) {
      sb.storage.from('market-media').createSignedUrl(photo.dataset.portfolio,120).then(({data})=>{
        if (data?.signedUrl) { photo.src=data.signedUrl; photo.hidden=false; }
      });
    }
  } catch { panel.textContent = 'No pudimos cargar esta ficha. Vuelve a abrir la página para reintentar.'; }
}

function draftServices() {
  return services.filter(service => canRequest(service) && service.category_id === draft.categoryId && serviceModes(service).includes(draft.mode));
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
    <span>${usd(Number(service.base_price)+Number(service.extra_fee ?? 0))}${service.price_ceiling ? ` – ${usd(service.price_ceiling)}` : ''} · ${esc(UNITS[service.unit] ?? service.unit)}</span>
    <span>${ico('cal')} ${esc(service.duration_minutes)} min estimados</span>
    ${service.requires_credential ? '<span>Requiere acreditación profesional</span>' : ''}
  </div>${service.description ? `<p class="note">${esc(service.description)}</p>` : ''}`;
}

function serviceForm() {
  if (draft.providerId) return `<h1 id="request-title">Agendar con ${esc(draft.providerName)}</h1>
    <form id="request-form" data-form="service">
      <h2>${esc(activeService().name)}</h2>
      ${serviceFacts(activeService())}
      <div class="actions"><button class="btn primary" type="submit">Continuar</button>
        <a class="btn secondary" href="${profilePage(draft.providerId)}">Volver al perfil</a></div>
    </form>`;
  const available = categories.filter(category => services.some(service => canRequest(service) && service.category_id === category.id && serviceModes(service).includes(draft.mode)));
  const matching = draftServices();
  return `<h1 id="request-title">Elige el servicio</h1>
    <form id="request-form" data-form="service">
      <fieldset class="customer-mode">
        <legend>Modalidad</legend>
        ${Object.entries(modes).map(([value, label]) => `
          <label><input type="radio" name="mode" value="${value}" ${draft.mode === value ? 'checked' : ''}>${esc(label)}</label>`).join('')}
      </fieldset>
      ${draft.mode === 'cotizacion' ? '<p class="note">Envía una foto y una descripción. El equipo de A Punto revisará la solicitud y coordinará la cotización contigo.</p>' : ''}
      ${available.length ? '' : '<p class="notice">Esta modalidad todavía no tiene servicios disponibles.</p>' + helpLink(modes[draft.mode])}
      <label class="field"><span id="request-category-label">Oficio</span><select name="category" aria-labelledby="request-category-label" required>
        ${serviceOptions(available, draft.categoryId, 'Selecciona un oficio')}
      </select></label>
      <label class="field"><span id="request-service-label">${draft.mode === 'emergencia' ? 'Tipo de emergencia' : 'Servicio'}</span>
        <select name="service" aria-labelledby="request-service-label" required ${matching.length ? '' : 'disabled'}>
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
  const photoRequired = draft.mode === 'cotizacion';
  return `<h1 id="request-title">Cuéntanos qué necesitas</h1>
    <p class="note">${esc(activeService().name)}</p>
    <form id="request-form" data-form="details">
      ${questions.map(questionInput).join('')}
      <label class="field"><span>${photoRequired ? 'Describe el trabajo que quieres cotizar' : 'Cuéntanos el problema (opcional)'}</span>
        <textarea name="notes" rows="3" maxlength="1000" ${photoRequired ? 'required minlength="10"' : ''}>${esc(draft.details.notes ?? draft.initialNote)}</textarea>
      </label>
      <label class="field"><span>${photoRequired ? 'Foto del trabajo (obligatoria)' : 'Foto del problema (opcional)'}</span>
        <input type="file" name="photo" accept="image/jpeg,image/png,image/webp" ${photoRequired && !draft.photo ? 'required' : ''}></label>
      ${draft.photo ? `<p class="note">Foto seleccionada · ${esc(draft.photo.name)}</p>${button('Quitar foto', 'remove-photo', 'ghost')}` : ''}
      <p class="note">Usa una imagen del problema. Evita incluir caras, documentos o datos personales.</p>
      <p id="photo-error" class="notice error" role="alert" hidden></p>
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
  const canReview = !scheduled || draft.slots.some(slot => slot.available);
  return `<h1 id="request-title">Ubicación y contacto</h1>
    <form id="request-form" data-form="location">
      ${savedAddresses.length ? `<label class="field"><span>Direcciones guardadas</span><select name="saved">${serviceOptions(savedAddresses,'','Elige una dirección guardada')}</select></label>` : ''}
      <label class="field"><span>Sector</span><select name="zone" required>${serviceOptions(zones,draft.zone,'Selecciona un sector de Quito')}</select></label>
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
      </div>` : `<label class="field"><span>Horario que te sirve</span><select name="contact_window" required>
        ${serviceOptions(contactWindows.map(([id,name]) => ({id,name})),draft.contactWindow,'Selecciona un horario')}
      </select></label>`}
      <div class="field-grid">
        <label class="field"><span>Nombre de contacto</span><input name="name" autocomplete="name" value="${esc(draft.name)}" minlength="2" maxlength="100" required></label>
        <label class="field"><span>Teléfono de contacto</span><input name="phone" type="tel" autocomplete="tel" value="${esc(draft.phone)}"
          placeholder="099 123 4567" minlength="7" maxlength="25" required></label>
      </div>
      ${zones.length ? '' : '<p class="notice">Por ahora no podemos consultar los sectores.</p>' + helpLink(activeService().name)}
      ${formError()}
      <div class="actions">
        <button id="location-next" type="submit" class="btn primary" ${canReview ? '' : 'disabled'}>Revisar solicitud</button>
      </div>
    </form>`;
}

function saveLocation(form) {
  const data = new FormData(form);
  draft.address = String(data.get('address') ?? '').trim();
  draft.name = String(data.get('name') ?? '').trim();
  draft.phone = String(data.get('phone') ?? '').trim();
  draft.zone = String(data.get('zone') ?? '');
  draft.contactWindow = String(data.get('contact_window') ?? '');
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
    const result = await rpc('market_available_slots', { p_service_id: serviceId, p_date: date,
      p_zone: draft.zone || null, p_provider: draft.providerId || null });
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
  else if (draft.contactWindow) rows.push(['Horario preferido', contactLabel(draft.contactWindow)]);
  if (draft.photo) rows.push(['Foto', 'Adjunta a la solicitud']);
  const pendingPrice = draft.mode === 'cotizacion';
  const note = service.unit === 'por_hora'
    ? 'El estimado corresponde a la primera hora. Las horas adicionales se cotizan con el equipo.'
    : draft.mode === 'agendado' && service.unit === 'fijo'
      ? 'Este es el precio de la reserva. Cualquier extra requiere tu aprobación.'
      : 'Este es el importe inicial. El equipo confirmará el alcance contigo antes de cualquier ajuste.';
  return `<h1 id="request-title">Revisa tu solicitud</h1>
    <dl class="customer-summary">${rows.map(([key, value]) => summaryRow(key, value)).join('')}</dl>
    ${pendingPrice ? '<p class="notice">Precio por confirmar. Revisaremos la foto y te avisaremos antes de iniciar el trabajo.</p>' :
      draft.quote ? moneyBreakdown(draft.quote) + `<p class="note">${esc(note)}</p>` : draft.busy ? '<p class="note" role="status">Calculando el precio estimado…</p>' : ''}
    <p class="note">Si corresponde una seña, A Punto te confirmará el monto antes. El saldo se paga al aprobar el trabajo.</p>
    ${pendingPrice ? '' : `<form class="market-search" data-form="coupon"><label class="field"><span>Cupón (opcional)</span><input name="coupon" maxlength="24" value="${esc(draft.coupon)}"></label>
      <button class="btn secondary" type="submit" ${draft.busy ? 'disabled' : ''}>Aplicar cupón</button></form>`}
    ${formError()}
    <div class="actions">
      ${draft.quote || pendingPrice
        ? `<button type="button" class="btn primary" data-action="submit" ${draft.busy ? 'disabled' : ''}>
          ${draft.busy ? 'Enviando…' : draft.mode === 'emergencia' ? 'Solicitar asistencia' : 'Enviar solicitud'}
        </button>`
        : draft.busy ? '' : button('Volver a cotizar', 'quote', 'primary')}
    </div>
    ${draft.error ? helpLink(service.name) : ''}`;
}

async function loadQuote(message = '') {
  const lookup = {};
  draft.quoteLookup = lookup;
  draft.error = message;
  draft.busy = true;
  renderStep();
  try {
    const args={ p_service_id: draft.serviceId, p_coupon: draft.coupon || null };
    const quote = draft.providerId ? await rpc('market_direct_price',{...args,p_provider:draft.providerId}) : await rpc('market_price_preview',args);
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
  if (draft.busy || (!draft.quote && draft.mode !== 'cotizacion')) return;
  const currentDraft = draft;
  draft.submitting = true;
  draft.busy = true;
  draft.error = '';
  renderStep({ focus: false });
  try {
    const result = await createOrder({
      service_id: draft.serviceId, details: draft.details, address: draft.address,
      lat: draft.lat, lng: draft.lng, scheduled_at: draft.scheduledAt || null,
      guest_name: draft.name, guest_phone: draft.phone, request_id: draft.requestId,
      ...(draft.mode === 'cotizacion' ? {} : { quoted_total: Number(draft.quote.total_amount) }),
      request_mode: draft.mode, zone_id: draft.zone || null, provider_id: draft.providerId || null, coupon: draft.coupon || null,
      contact_window: draft.contactWindow || null, photo_base64: draft.photo?.base64 ?? null,
    });
    if (draft !== currentDraft || view !== 'request') return;
    confirmation = { result, serviceName: activeService().name, mode: draft.mode };
    draft = null;
    showConfirmation();
  } catch (error) {
    if (draft !== currentDraft || view !== 'request') return;
    draft.submitting = false;
    draft.busy = false;
    draft.error = error.message;
    if (error.code === 'quote_changed') {
      draft.quote = null;
      await loadQuote('El precio cambió. Revisa el nuevo estimado antes de confirmar.');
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
  url.search = '';
  url.hash = new URLSearchParams({ ref, clave: token }).toString();
  return url.href;
}

function orderStatus(status) {
  return `<span class="badge ${esc(status)}">${esc(marketLabel(status))}</span>`;
}

function showConfirmation() {
  const { result, serviceName, mode } = confirmation;
  const support = supportLink(result.ref);
  display('confirmation', `<div class="customer-narrow customer-view">
    <div class="panel">
      <span class="customer-success-symbol">${ico('check')}</span>
      <h1>Recibimos tu solicitud</h1>
      <p class="note">${esc(serviceName)} · Consulta la fecha de tu cita y los cambios del pedido en el seguimiento.</p>
      ${result.photo_attached ? '<p class="note">Foto recibida por el equipo de A Punto.</p>' : ''}
      <div class="customer-ref"><span>Referencia del pedido</span><strong>${esc(result.ref)}</strong></div>
      <div class="customer-order-heading"><span>Estado del servicio</span>${orderStatus(result.flow_status || result.status)}</div>
      ${mode === 'cotizacion' ? '<p class="notice">Precio por confirmar</p>' : moneyBreakdown(result)}
      ${result.tracking_token ? `<div class="customer-track-details">
        <p>Guarda el enlace o la clave privada para seguir este pedido.</p>
        <p class="note">Clave de seguimiento <samp>${esc(result.tracking_token)}</samp></p>
        <p class="note" id="copy-status" role="status"></p>
      </div>` : ''}
      <div class="actions">
        ${result.tracking_token ? button('Ver seguimiento', 'track-confirmation', 'primary') : '<a class="btn primary" href="workspace.html">Abrir mis pedidos</a>'}
        ${result.tracking_token ? button('Copiar enlace de seguimiento', 'copy-tracking') : ''}
        ${support ? `<a class="btn secondary" href="${esc(support)}" target="_blank" rel="noopener noreferrer">${ico('chat')} Ayuda por WhatsApp</a>` : ''}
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
          <label class="field"><span>Clave privada</span><input type="password" name="token" required maxlength="36" spellcheck="false" autocapitalize="off"
            value="${esc(token)}" autocomplete="off"></label>
        </div>
        <div class="actions"><button class="btn primary" type="submit">Consultar estado</button></div>
      </form>
      <div id="tracking-result" class="customer-track-details" aria-live="polite"></div>
      <p class="note">Si perdiste la referencia o la clave, contacta a A Punto para verificar tu identidad.</p>
      ${helpLink('recuperar el acceso a mi pedido')}
    </div></div>`);
  if (ref && token) loadTracking(ref, token);
}

function guestExtraForms(extras) {
  if (!extras?.length) return '';
  return `<section><h3>Extras por aprobar</h3>
    <p class="note">El total solo cambia cuando apruebas un extra.</p>
    ${extras.map(extra => `<article class="panel customer-view">
      <h4>${esc(extra.title || 'Extra propuesto')}</h4><p>${esc(extra.detail)}</p>
      <p><strong>${esc(usd(extra.amount))}</strong></p>
      ${extra.has_photo ? `<form data-form="guest-extra" data-extra-id="${esc(extra.id)}" data-amount="${esc(extra.amount)}">
        <button type="button" class="btn secondary" data-action="guest-extra-photo">Ver foto del extra</button>
        <div data-extra-image></div>
        <fieldset class="actions" disabled>
          <legend class="note">Revisa la foto antes de decidir</legend>
          <button class="btn primary" type="submit" value="aceptado">Aprobar ${esc(usd(extra.amount))}</button>
          <button class="btn secondary" type="submit" value="rechazado">Rechazar extra</button>
        </fieldset>
        <p class="note" data-extra-status role="status"></p>
      </form>` : '<p class="note">Pide a A Punto la foto de este extra para poder decidir.</p>'}
    </article>`).join('')}</section>`;
}

async function showGuestExtraPhoto(control) {
  const form = control.closest('form[data-form="guest-extra"]');
  if (!form || view !== 'track') return;
  const current = tracking;
  const status = form.querySelector('[data-extra-status]');
  control.disabled = true;
  status.textContent = 'Abriendo la foto…';
  try {
    const image = await extraPhoto(form.dataset.extraId,{p_ref:current.ref,p_token:current.token});
    if (tracking !== current || !form.isConnected) return;
    form.querySelector('[data-extra-image]').replaceChildren(image);
    form.querySelector('fieldset').disabled = false;
    status.textContent = 'Foto disponible.';
  } catch { status.textContent = 'No pudimos abrir la foto. Vuelve a intentarlo o contacta a A Punto.'; }
  finally { control.disabled = false; }
}

async function decideGuestExtra(form, decision) {
  if (view !== 'track' || tracking.deciding || !['aceptado','rechazado'].includes(decision)) return;
  const fieldset = form.querySelector('fieldset');
  if (fieldset.disabled) return;
  const current = tracking;
  const status = form.querySelector('[data-extra-status]');
  current.deciding = true;
  fieldset.disabled = true;
  try {
    await rpc('market_resolve_guest_extra',{
      p_ref:current.ref,p_token:current.token,p_extra_id:form.dataset.extraId,
      p_amount:Number(form.dataset.amount),p_decision:decision,
    });
    if (tracking !== current || view !== 'track') return;
    current.extraNotice = decision === 'aceptado' ? 'Extra aprobado.' : 'Extra rechazado. El total no cambió.';
    await loadTracking(current.ref,current.token);
  } catch (error) {
    status.textContent = error.code === 'quote_changed' || error.code === 'order_changed'
      ? 'El extra cambió. Consulta el pedido de nuevo antes de decidir.' : 'No pudimos guardar la decisión. Puedes reintentar.';
    fieldset.disabled = ['quote_changed','order_changed'].includes(error.code);
  } finally { current.deciding = false; }
}

async function loadTracking(ref, token, quiet = false) {
  const current = tracking;
  clearTimeout(current.timer);
  const target = $('#tracking-result');
  const submit = $('#track-form button[type="submit"]');
  if (!validTrackingToken.test(token)) {
    target.innerHTML = '<p class="notice error" role="alert">Revisa la referencia y la clave de seguimiento.</p>';
    return;
  }
  if (!quiet) target.innerHTML = '<p class="note" role="status">Consultando pedido…</p>';
  submit.disabled = true;
  try {
    if (!await ready) throw new Error('El seguimiento no está disponible en este momento.');
    const result = await rpc('market_track_order', { p_ref: ref, p_token: token });
    if (view !== 'track' || tracking !== current) return;
    if (!result) throw new Error('Revisa la referencia y la clave de seguimiento.');
    const support = supportLink(result.ref);
    const progress = result.flow_status || result.status;
    const state = ['cancelado','rechazado','expirado','en_disputa'].includes(progress) ? marketLabel(progress) :
      result.price_pending ? 'Precio por confirmar' : result.payment_status === 'pagado_al_profesional' ? 'Pagado' : marketLabel(progress);
    const avatar = /^https:\/\//.test(result.provider_photo ?? '') ? result.provider_photo : '';
    target.innerHTML = `<div class="customer-order-heading"><h2>${esc(result.service_name || 'Servicio solicitado')}</h2><span class="badge">${esc(state)}</span></div>
      <dl class="customer-summary">
        ${summaryRow('Referencia', result.ref)}
        ${result.scheduled_at ? summaryRow('Fecha y hora', fdate(result.scheduled_at)) : ''}
        ${result.contact_window ? summaryRow('Horario preferido', contactLabel(result.contact_window)) : ''}
        ${summaryRow('Profesional', result.provider_name || 'Por asignar')}
        ${result.initial_total != null ? summaryRow('Precio inicial', usd(result.initial_total)) : ''}
        ${result.approved_extras > 0 ? summaryRow('Extras aprobados', usd(result.approved_extras)) : ''}
        ${summaryRow('Total', result.price_pending ? 'Por confirmar' : usd(result.total_amount))}
        ${result.updated_at ? summaryRow('Última actualización', fdate(result.updated_at)) : ''}
      </dl>
      ${current.extraNotice ? `<p role="status" class="notice">${esc(current.extraNotice)}</p>` : ''}
      ${guestExtraForms(result.pending_extras)}
      ${avatar ? `<img src="${esc(avatar)}" alt="Profesional asignado" width="72" height="72" referrerpolicy="no-referrer">` : ''}
      ${result.timeline?.length ? `<h3>Línea de tiempo</h3>${marketTimeline(result.timeline)}` : ''}
      ${support ? `<a class="btn secondary" href="${esc(support)}" target="_blank" rel="noopener noreferrer">${ico('chat')} Consultar por WhatsApp</a>` : ''}`;
    if (!result.pending_extras?.length && !['completado','calificado','cancelado','expirado','rechazado'].includes(result.flow_status || result.status)) {
      current.timer=setTimeout(()=>{
        if (view==='track' && tracking===current) loadTracking(ref,token,true);
      },20000);
    }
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
    section.innerHTML = '<p class="notice" role="status">Por ahora no podemos abrir el acceso a cuentas.</p>' + helpLink('mi cuenta');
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
      <p class="note">El pago se coordinará con el profesional.</p>
    </div>
    <div class="actions">
      ${order.status === 'nuevo' && order.payment_status === 'pendiente' ? `<button type="button" class="btn secondary" data-action="cancel-order" data-id="${esc(order.id)}">Cancelar pedido</button>` : ''}
      ${order.status === 'completado' && order.payment_status === 'pagado_al_profesional' && order.provider_id ?
        `<a class="btn secondary" href="workspace.html?pedido=${encodeURIComponent(order.id)}">Calificar al profesional</a>` : ''}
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
    .select('id,ref,provider_id,is_emergency,status,payment_status,address,scheduled_at,created_at,total_amount,price,services(name)')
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
  draft.photo = null;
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

async function advanceDetails(form) {
  const current = draft;
  saveDetails(form);
  const file = new FormData(form).get('photo');
  const submit = form.querySelector('button[type="submit"]');
  const notice = $('#photo-error');
  submit.disabled = true;
  try {
    if (file?.size) {
      const photo = await preparePhoto(file);
      if (draft !== current || !form.isConnected) return;
      current.photo = photo;
    }
    if (current.mode === 'cotizacion' && (!current.photo || (current.details.notes?.length ?? 0) < 10)) {
      throw new Error('Describe el trabajo con al menos 10 caracteres y adjunta una foto.');
    }
    current.step = 2;
    renderStep();
  } catch (error) {
    if (!form.isConnected) return;
    notice.textContent = error instanceof DOMException ? 'No pudimos abrir esa foto. Elige otra imagen.' : error.message;
    notice.hidden = false;
  } finally {
    submit.disabled = false;
  }
}

function back() {
  if (draft.submitting || (draft.busy && draft.quote)) return;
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
  const action = control.dataset.action;
  if (control.matches('a') && (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey)) return;
  event.preventDefault();
  if (view === 'request' && (draft?.submitting || (draft?.busy && draft.quote))) return;
  switch (action) {
    case 'home': showHome(); break;
    case 'home-section': openHomeSection(control.hash); break;
    case 'reload': catalogState = 'loading'; updateHomeCatalog(); loadCatalog(); break;
    case 'retry-request': retryRequest(control); break;
    case 'schedule': begin('agendado'); break;
    case 'quote-request': begin('cotizacion'); break;
    case 'emergency': begin('emergencia'); break;
    case 'view-team': scrollToTeam(); break;
    case 'provider-agenda': {
      const agenda = $('#agenda-profesional');
      agenda?.focus({preventScroll:true});
      agenda?.scrollIntoView({block:'start'});
      break;
    }
    case 'favorite': {
      const message=$('#favorite-result');
      control.disabled=true;
      marketAction('favorito',null,{title:'Perfil guardado',data:{provider_id:control.dataset.id}})
        .then(()=>{message.textContent='Perfil guardado en Mi espacio.';}).catch(error=>{message.textContent=error.message;})
        .finally(()=>{control.disabled=false;});
      break;
    }
    case 'search-suggestion': searchCatalog(control.dataset.query); break;
    case 'guest-extra-photo': showGuestExtraPhoto(control); break;
    case 'remove-photo': {
      saveDetails($('#request-form'));
      draft.photo = null;
      renderStep({ focus: false });
      break;
    }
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
      draft.providerId = '';
      if (!draftServices().length) draft.categoryId = '';
      draft.serviceId = '';
    } else if (name === 'category') {
      draft.categoryId = value;
      draft.providerId = '';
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
  } else if (draft.step===2 && name==='saved') {
    const entry=savedAddresses.find(item=>item.id===value);
    if (entry) {
      saveLocation($('#request-form'));
      draft.address=entry.detail;
      draft.zone=entry.data?.zone_id || '';
      renderStep({focus:false});
      if (draft.date) refreshSlots();
    }
  } else if (draft.step === 2 && ['date','zone'].includes(name) && draft.mode === 'agendado') {
    saveLocation($('#request-form'));
    if (value && !event.target.validity.valid) {
      updateSlots();
      return;
    }
    if (draft.date) refreshSlots();
    else updateSlots();
  }
});

customerApp.addEventListener('input', event => {
  if (event.target.name === 'search') updateSuggestions();
});

customerApp.addEventListener('submit', event => {
  const kind = event.target.dataset.form;
  if (!kind) return;
  event.preventDefault();
  if (kind === 'guest-extra') {
    decideGuestExtra(event.target,event.submitter?.value);
  } else if (kind === 'offline-request') {
    const data = new FormData(event.target);
    const title = modes[event.target.dataset.mode] ?? 'Solicitar servicio';
    const message = [title, data.get('problem'), data.get('sector'), data.get('when')].join(' · ');
    $('#offline-help').innerHTML = helpLink(message);
  } else if (kind === 'track') {
    const data = new FormData(event.target);
    clearTimeout(tracking?.timer);
    tracking={ref:String(data.get('ref')).trim(),token:String(data.get('token')).trim()};
    loadTracking(tracking.ref,tracking.token);
  } else if (kind === 'search') {
    searchCatalog(String(new FormData(event.target).get('search')));
  } else if (kind === 'coupon') {
    draft.coupon = String(new FormData(event.target).get('coupon')).trim();
    draft.quote = null;
    loadQuote();
  } else if (kind === 'service' && activeService()) {
    draft.step = 1;
    renderStep();
  } else if (kind === 'details') {
    advanceDetails(event.target);
  } else if (kind === 'location') {
    saveLocation(event.target);
    if (draft.mode === 'agendado' && !draft.scheduledAt) return;
    if (draft.address.length < 3 || draft.name.length < 2 || !wa(draft.phone)) {
      draft.error = 'Revisa la dirección, el nombre y el número de contacto.';
      renderStep();
      return;
    }
    draft.step = 3;
    draft.quote = null;
    if (draft.mode === 'cotizacion') renderStep();
    else loadQuote();
  }
});

async function startCustomer() {
  if (CONFIG.DEMO) $('#nav').insertAdjacentHTML('beforeend','<a href="demo.html" class="btn secondary">Modo demo</a>');
  const params = new URLSearchParams(location.hash.slice(1));
  const url = new URLSearchParams(location.search);
  const ref = params.get('ref');
  const token = params.get('clave');
  if (ref && token) {
    history.replaceState(null, '', location.pathname + location.search);
    showTracking(ref, token);
  } else if (url.has('categoria') && !url.has('perfil')) {
    showGroup(url.get('categoria'),location.hash==='#profesionales');
  } else if (url.has('detalle') || url.has('perfil')) {
    display('public-loading','<section class="customer-view"><p role="status">Cargando información…</p></section>',{focus:false});
  } else {
    const sharedQuery = url.get('buscar')?.trim();
    if (sharedQuery) searchCatalog(sharedQuery, { share: false, focus: false });
    else {
      showHome({ focus: false, preserveLocation:url.has('servicio') });
      if (['#servicios', '#como-funciona'].includes(location.hash)) openHomeSection(location.hash);
    }
  }
  const client = await ready;
  const link = supportLink();
  const footer = $('#customer-support');
  if (link) {
    footer.href = link;
    footer.hidden = false;
  }
  if (client) {
    profile().then(me => {
      customerProfile = me;
      if (me) marketRows(sb.from('market_activity').select('id,title,detail,data').eq('kind','direccion').eq('owner_id',me.id))
        .then(rows=>{savedAddresses=rows.map(row=>({...row,name:row.title}));}).catch(()=>{});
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
  if (view === 'public-loading') {
    if (url.has('perfil')) await showPublicProvider(url.get('perfil'),url.get('origen'));
    else {
      const oldService = services.find(service => service.id === url.get('detalle'));
      const groupId = url.get('categoria') ?? (oldService ? groupsFor([oldService])[0]?.[0] : null);
      showGroup(groupId,location.hash==='#profesionales');
    }
    return;
  }
  if (!ref && view === 'home' && catalogState === 'loaded') {
    const service = services.find(item => item.id === url.get('servicio'));
    if (service && canRequest(service)) {
      const mode = url.get('modalidad');
      const providerId = url.get('profesional');
      let providerName = '';
      if (providerId) {
        try {
          const [person] = validTrackingToken.test(providerId) ? await rpc('market_directory',{p_provider:providerId}) : [];
          if (!person?.service_ids?.includes(service.id) || !serviceModes(service).includes('agendado')) throw appError('provider_unavailable');
          providerName = person.name;
        } catch {
          if (view === 'home') display('catalog', `<section class="customer-view"><h1>Esta visita no está disponible</h1>
            <p>Elige otro profesional para consultar su agenda.</p><a class="btn secondary" href="./#servicios">Ver servicios</a></section>`);
          return;
        }
      }
        if (view !== 'home') return;
      begin(providerId ? 'agendado' : serviceModes(service).includes(mode) ? mode : serviceModes(service)[0], service.category_id, {
        serviceId: service.id, providerId:providerId || '', providerName,
        address: url.get('direccion') || '', zone: url.get('sector') || ''
      });
    }
  }
}

startCustomer();
