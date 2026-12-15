(() => {
  'use strict';

  const app = $('#app');
  const nav = $('#nav');
  const pages = {
    orders: 'Solicitudes',
    calendar: 'Agenda',
    categories: 'Oficios',
    services: 'Servicios',
    providers: 'Profesionales',
    applications: 'Postulaciones',
    reports: 'Indicadores', support: 'Soporte y verificación', policies: 'Políticas y comisiones',
  };
  const modes = { emergencia: 'Emergencia', agendado: 'Agendado', cotizacion:'Cotización', visita_tecnica:'Visita técnica', proyecto:'Proyecto' };
  const providerStates = { activo: 'Activo', inactivo: 'Inactivo', verificado: 'Verificado' };
  const openStatuses = ['nuevo', 'confirmado', 'en_camino', 'en_proceso'];
  const readPage = 100;
  const filters = { category: '', mode: '', status: 'open', query: '', zone:'' };
  const state = {
    account: null,
    page: 'orders',
    orders: [],
    categories: [],
    services: [],
    providers: [],
    selected: null,
    offset: 0, total: 0, metrics: {}, zones: [],
    live: 'Conectando…',
    connected: false,
    loading: null,
    queued: false,
    saved: '',
    edit: null,
    calendarDay: today(),
    calendarProvider: '',
  };

  const isAdmin = () => state.account?.role === 'admin';
  const usableProvider = provider => provider.profile_id && provider.status !== 'inactivo' &&
    (CONFIG.DEMO || (!provider.is_demo && !/^equipo demo /i.test(provider.name)));
  const shiftDay = (day, offset) => {
    const date = new Date(day + 'T12:00:00Z');
    date.setUTCDate(date.getUTCDate() + offset);
    return date.toISOString().slice(0, 10);
  };
  const calendarDate = new Intl.DateTimeFormat('es-EC', { timeZone: 'America/Guayaquil', dateStyle: 'full' });
  const calendarTime = new Intl.DateTimeFormat('es-EC', { timeZone: 'America/Guayaquil', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' });
  const quitoDay = new Intl.DateTimeFormat('sv-SE', { timeZone: 'America/Guayaquil', year:'numeric', month:'2-digit', day:'2-digit' });
  const listOptions = entries => Object.entries(entries);
  const orderMode = order => order.request_mode || (order.is_emergency ? 'emergencia' : 'agendado');
  const categoryName = id => state.categories.find(category => category.id === id)?.name || id || 'Oficio sin especificar';
  const serviceName = order => state.services.find(service => service.id === order.service)?.name || 'Solicitud anterior';
  const active = order => openStatuses.includes(order.status);
  const urgent = order => order.status === 'nuevo' && order.is_emergency;
  const categoryOptions = () => state.categories.map(category => [category.id, category.name]);
  const normalize = value => String(value ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  const slug = (value, limit = 64) => normalize(value).replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, limit).replace(/-$/, '');
  let fieldCount = 0;
  const statusLabel = status => ST[status] ?? status ?? 'Sin estado';
  const paymentLabel = status => PAYMENT[status] ?? status ?? 'Sin estado';
  const contact = order => ({
    name: order.contact_name || order.guest_name || order.customer?.full_name || 'Cliente sin nombre',
    phone: order.contact_phone || order.guest_phone || order.customer?.phone || '',
  });

  function field(label, control, className = '') {
    const id = `ops-label-${++fieldCount}`;
    const accessibleControl = control.replace(/^<(input|select|textarea)\b/, `<$1 aria-labelledby="${id}"`);
    return `<label class="field ${className}"><span id="${id}">${esc(label)}</span>${accessibleControl}</label>`;
  }

  function select(name, options, current, attrs = '') {
    return `<select name="${name}" ${attrs}>${options.map(([value, text]) =>
      `<option value="${esc(value)}"${value === current ? ' selected' : ''}>${esc(text)}</option>`).join('')}</select>`;
  }

  function input(name, value, attrs = '') {
    return `<input name="${name}" value="${esc(value)}" ${attrs}>`;
  }

  function numeric(name, value, max, { required = false, min = 0, step = '0.01' } = {}) {
    return input(name, value, `type="number" min="${min}" max="${max}" step="${step}" ${required ? 'required' : ''}`);
  }

  function tag(label, tone = '') {
    return `<span class="ops-tag ${tone}">${esc(label)}</span>`;
  }

  function empty(message) {
    return `<p class="ops-empty">${esc(message)}</p>`;
  }

  function message(id) {
    return `<p class="ops-msg" id="${id}" role="status" hidden></p>`;
  }

  function showMessage(id, value, error = false) {
    const element = $(`#${id}`);
    if (!element) return;
    element.hidden = !value;
    element.classList.toggle('error', error);
    element.textContent = value;
  }

  function accessPage(title, text, { retry = false, signOut = false } = {}) {
    app.innerHTML = `<section class="panel ops-access">
      <h1>${esc(title)}</h1><p class="note">${esc(text)}</p>
      <div class="ops-actions">
        <a class="btn secondary" href="index.html">Vista cliente</a>
        ${retry ? '<button type="button" class="btn primary" id="ops-retry">Reintentar</button>' : ''}
        ${signOut ? '<button type="button" class="btn ghost" id="ops-access-sign-out">Cerrar sesión</button>' : ''}
      </div>${message('ops-access-message')}
    </section>`;
    $('#ops-retry')?.addEventListener('click', start);
    $('#ops-access-sign-out')?.addEventListener('click', signOutSession);
  }

  async function signOutSession() {
    try {
      await logout();
    } catch {
      showMessage($('#ops-system') ? 'ops-system' : 'ops-access-message', 'No pudimos cerrar la sesión. Vuelve a intentarlo.', true);
    }
  }

  async function allRows(makeQuery) {
    const rows = [];
    for (let offset = 0; ; offset += readPage) {
      const { data, error } = await makeQuery().range(offset, offset + readPage - 1);
      if (error) throw error;
      rows.push(...data);
      if (data.length < readPage) return rows;
    }
  }

  async function readOrders() {
    const [page,metrics] = await Promise.all([rpc('market_queue',{ p_filters:{...filters},p_page:state.offset }),rpc('market_metrics',{})]);
    state.total=page.total; state.metrics=metrics;
    return page.items;
  }

  async function readCatalog() {
    const [categories, services, providers,zones] = await Promise.all([
      allRows(() => sb.from('categories').select('id,name,description,active,commission_pct,questions,sector_group').order('name').order('id')),
      allRows(() => sb.from('services').select('id,category_id,name,description,active,mode,unit,base_price,price_ceiling,requires_credential,request_modes,extra_fee,duration_minutes,commission_pct,included_work,excluded_work').order('name').order('id')),
      allRows(() => sb.from('providers').select('id,profile_id,name,category_id,secondary_category_ids,city,zone,base_rate,status,phone,whatsapp,commission_pct,is_demo,bio,experience_years,experience_summary,avatar,public_listing,coverage,service_ids,public_references').order('name').order('id')),
      marketRows(sb.from('service_zones').select('*').order('name')),
    ]);
    Object.assign(state, { categories, services, providers, zones });
  }

  async function start() {
    try {
      await ready;
      if (!sb) {
        accessPage('Panel sin configurar', 'Configura la conexión con Supabase para continuar.');
        return;
      }
      state.account = await profile();
      if (!state.account) {
        authView(app, start, { allowRegistration: false, title: 'Acceso a operaciones' });
        return;
      }
      if (!['staff', 'admin'].includes(state.account.role)) {
        accessPage('Acceso restringido', 'Inicia sesión con una cuenta del equipo de operaciones.', { signOut: true });
        return;
      }
      await bootDashboard();
    } catch {
      accessPage('No se pudo abrir el panel', 'Por ahora el panel de operaciones no está disponible.', { retry: true });
    }
  }

  async function bootDashboard() {
    const [orders] = await Promise.all([readOrders(), readCatalog()]);
    state.orders = orders;
    nav.innerHTML = '<a href="./" class="btn ghost">Vista cliente</a><button type="button" class="btn secondary" id="ops-sign-out">Cerrar sesión</button>';
    $('#ops-sign-out').addEventListener('click', signOutSession);
    app.innerHTML = `
      <div class="operations-top">
        <h1>Operaciones</h1>
        <div class="ops-sync">
          <span id="ops-live" role="status"></span>
          <button class="ops-text-button" id="ops-refresh" type="button">${ico('pulse')} Actualizar pedidos</button>
        </div>
      </div>
      ${message('ops-system')}
      <dl class="operations-metrics" id="ops-metrics" aria-label="Resumen de solicitudes"></dl>
      <nav class="operations-tabs" aria-label="Secciones de operaciones">
        ${listOptions(pages).filter(([id]) => id !== 'applications' || isAdmin())
          .map(([id, label]) => `<button type="button" data-page="${id}">${esc(label)}</button>`).join('')}
      </nav>
      ${message('ops-section-message')}
      <section id="ops-content" aria-label="${pages.orders}"></section>`;
    $('.operations-tabs').addEventListener('click', event => {
      const target = event.target.closest('[data-page]');
      if (target && target.dataset.page !== state.page && confirmNavigation()) {
        state.page = target.dataset.page;
        state.selected = null;
        state.saved = '';
        renderPage();
      }
    });
    $('#ops-refresh').addEventListener('click', () => refreshOrders(true));
    renderMetrics();
    renderLive();
    renderPage();
    watchOrders();
  }

  function watchOrders() {
    let timer;
    sb.channel('operations-orders')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'orders' }, () => {
        clearTimeout(timer);
        timer = setTimeout(() => refreshOrders(), 180);
      })
      .subscribe(status => {
        state.connected = status === 'SUBSCRIBED';
        state.live = state.connected ? 'En vivo' : 'Conexión en vivo interrumpida';
        renderLive();
        if (state.connected) refreshOrders();
      });
  }

  function renderLive() {
    const element = $('#ops-live');
    if (element) element.innerHTML = `<span class="ops-live-dot${state.connected ? ' connected' : ''}" aria-hidden="true"></span>${esc(state.live)}`;
  }

  function refreshOrders(manual = false) {
    if (state.loading) {
      state.queued = true;
      return state.loading;
    }
    state.loading = loadLatestOrders(manual).finally(() => {
      state.loading = null;
      if (state.queued) {
        state.queued = false;
        return refreshOrders();
      }
    });
    return state.loading;
  }

  async function loadLatestOrders(manual) {
    $('#ops-refresh').disabled = true;
    try {
      state.orders = await readOrders();
      if (manual) showMessage('ops-system', 'Pedidos actualizados.');
      else if ($('#ops-system')?.classList.contains('error')) showMessage('ops-system', '');
      renderMetrics();
      if (state.page === 'orders') refreshOrderView();
      if (state.page === 'calendar') await loadCalendar();
    } catch {
      showMessage('ops-system', 'No se pudo actualizar la lista. Usa Actualizar pedidos para reintentar.', true);
    } finally {
      $('#ops-refresh').disabled = false;
    }
  }

  function renderMetrics() {
    const counters = [
      ['Por atender', state.metrics.pending ?? 0, ''],
      ['Emergencias activas', state.metrics.urgent ?? 0, 'urgent'],
      ['Citas de hoy', state.metrics.today ?? 0, ''],
    ];
    $('#ops-metrics').innerHTML = counters.map(([label, count, tone]) =>
      `<div class="${tone}"><dt>${label}</dt><dd>${count}</dd></div>`).join('');
  }

  function renderPage() {
    state.edit = null;
    showMessage('ops-section-message', state.saved);
    for (const button of document.querySelectorAll('.operations-tabs button')) {
      button.setAttribute('aria-pressed', String(button.dataset.page === state.page));
    }
    const content = $('#ops-content');
    content.setAttribute('aria-label', pages[state.page]);
    if (state.page === 'orders') renderOrders(content);
    else if (state.page === 'calendar') renderCalendar(content);
    else if (['reports','support','policies','applications'].includes(state.page)) drawOpsExtension(content,state.page,state.account,state.metrics,state.orders);
    else renderEntities(content);
  }

  function renderCalendar(content) {
    content.innerHTML = `<div class="panel ops-calendar">
      <h2>Agenda de visitas</h2>
      <p class="note">Hora de Quito. Las solicitudes sin cita se coordinan desde Solicitudes.</p>
      <form id="ops-calendar-filters" class="ops-fields">
        ${field('Desde', input('day', state.calendarDay, 'type="date" required'))}
        ${field('Profesional', select('provider', [['','Todos'], ...state.providers.filter(usableProvider).map(p => [p.id,p.name])],state.calendarProvider))}
      </form>
      <div class="ops-actions">
        <button class="btn ghost" type="button" data-week="-7">Semana anterior</button>
        <button class="btn ghost" type="button" data-week="0">Hoy</button>
        <button class="btn ghost" type="button" data-week="7">Semana siguiente</button>
      </div>
      <div id="ops-calendar-results" aria-live="polite"></div>
    </div>`;
    const form = $('#ops-calendar-filters');
    form.addEventListener('submit', event => event.preventDefault());
    form.addEventListener('change', () => {
      if (!form.checkValidity()) return;
      state.calendarDay = form.elements.day.value;
      state.calendarProvider = form.elements.provider.value;
      loadCalendar();
    });
    content.querySelector('.ops-calendar').addEventListener('click', event => {
      const week = event.target.closest('[data-week]');
      if (week) {
        const days = Number(week.dataset.week);
        state.calendarDay = days ? shiftDay(state.calendarDay,days) : today();
        form.elements.day.value = state.calendarDay;
        loadCalendar();
      }
      const order = event.target.closest('[data-calendar-ref]');
      if (order) {
        Object.assign(filters,{ category:'', mode:'', status:'', query:order.dataset.calendarRef, zone:'' });
        state.page = 'orders';
        state.offset = 0;
        state.orders = [];
        state.total = 0;
        state.selected = order.dataset.calendarId;
        renderPage();
        refreshOrders();
      }
    });
    loadCalendar();
  }

  async function loadCalendar() {
    const target = $('#ops-calendar-results');
    if (!target) return;
    const { calendarDay: day, calendarProvider: provider } = state;
    const next = shiftDay(day, 7);
    target.innerHTML = '<p class="note">Cargando citas…</p>';
    try {
      const appointments = await allRows(() => {
        let query = sb.from('orders').select('id,ref,service,provider_id,zone_id,status,flow_status,scheduled_at,scheduled_end_at')
          .gte('scheduled_at',day+'T00:00:00-05:00').lt('scheduled_at',next+'T00:00:00-05:00')
          .neq('status','cancelado').order('scheduled_at').order('id');
        if (provider) query = query.eq('provider_id',provider);
        return query;
      });
      if (!target.isConnected || day !== state.calendarDay || provider !== state.calendarProvider) return;
      const groups = new Map();
      for (const appointment of appointments) {
        const date = quitoDay.format(new Date(appointment.scheduled_at));
        if (!groups.has(date)) groups.set(date, []);
        groups.get(date).push(appointment);
      }
      target.innerHTML = Array.from({length:7}, (_,index) => {
        const date = shiftDay(day,index);
        const rows = groups.get(date) ?? [];
        return `<section class="ops-calendar-day"><h3>${esc(calendarDate.format(new Date(date+'T12:00:00Z')))}</h3>
          ${rows.length ? `<ul class="ops-queue">${rows.map(order => {
            const professional = state.providers.find(p => p.id === order.provider_id);
            const start = calendarTime.format(new Date(order.scheduled_at));
            const end = order.scheduled_end_at ? '–'+calendarTime.format(new Date(order.scheduled_end_at)) : '';
            const zone = state.zones.find(z => z.id === order.zone_id)?.name;
            return `<li><button type="button" class="ops-queue-item" data-calendar-ref="${esc(order.ref)}" data-calendar-id="${esc(order.id)}">
              <b>${esc(start+end)} · ${esc(serviceName(order))}</b>${tag(marketLabel(order.flow_status || order.status))}
              <span class="ops-queue-meta">${esc([professional?.name || 'Sin asignar',zone,order.ref].filter(Boolean).join(' · '))}</span>
            </button></li>`;
          }).join('')}</ul>` : empty('Sin citas')}</section>`;
      }).join('');
    } catch {
      if (target.isConnected && day === state.calendarDay && provider === state.calendarProvider) {
        target.textContent = 'No se pudo cargar la agenda. Usa Actualizar pedidos para reintentar.';
      }
    }
  }

  function renderOrders(content) {
    content.innerHTML = `
      <div class="ops-filters" id="ops-filters">
        ${field('Buscar pedidos', input('query', filters.query, 'type="search" maxlength="120" placeholder="Referencia, cliente o dirección"'), 'ops-filter-search')}
        ${field('Oficio', select('category', [['', 'Todos'], ...categoryOptions()], filters.category))}
        ${field('Modalidad', select('mode', [['', 'Todas'], ...listOptions(modes)], filters.mode))}
        ${field('Sector', select('zone', [['','Todos'],...state.zones.map(zone=>[zone.id,zone.name])],filters.zone))}
        ${field('Estado', select('status', [['open', 'En curso'], ['', 'Todos'], ...listOptions(ST)], filters.status))}
      </div>
      <div class="ops-layout">
        <section id="ops-queue" aria-label="Resultados de búsqueda"></section>
        <section class="ops-detail" id="ops-detail" aria-label="Detalle del pedido"></section>
      </div>`;
    let filterTimer;
    $('#ops-filters').addEventListener('input', event => {
      if (!(event.target.name in filters)) return;
      filters[event.target.name] = event.target.value;
      clearTimeout(filterTimer);
      filterTimer=setTimeout(()=>{ state.offset=0; refreshOrders(); },180);
    });
    $('#ops-queue').addEventListener('click', event => {
      const page = event.target.closest('[data-op-page]');
      if (page) {
        if (!confirmNavigation()) return;
        state.offset=Number(page.dataset.opPage);
        state.selected=null;
        state.edit=null;
        refreshOrders();
        return;
      }
      const button = event.target.closest('[data-order]');
      if (!button || button.dataset.order === state.selected || !confirmNavigation()) return;
      state.selected = button.dataset.order;
      state.saved = '';
      renderQueue();
      drawOrder();
      focusDetail();
    });
    refreshOrderView();
  }

  function filteredOrders() {
    return state.orders;
  }

  function renderQueue() {
    const orderId = document.activeElement?.dataset?.order;
    const orders = filteredOrders();
    const results = orders;
    $('#ops-queue').innerHTML = `<p class="note ops-result-count" role="status">${state.total} ${state.total === 1 ? 'pedido' : 'pedidos'}</p>
      ${results.length ? `<ol class="ops-queue">${results.map(order => `<li><button type="button" class="ops-queue-item${urgent(order) ? ' is-urgent' : ''}" data-order="${esc(order.id)}" aria-pressed="${state.selected === order.id}">
        <b>${esc(serviceName(order))}</b>${tag(marketLabel(order.flow_status || order.status), urgent(order) ? 'urgent' : '')}
        <span class="ops-queue-meta">${esc(order.ref)} · ${esc(modes[orderMode(order)])} · ${esc(contact(order).name)}</span>
      </button></li>`).join('')}</ol>` : empty('No hay pedidos que coincidan con estos filtros.')}
      <div class="actions">${state.offset ? `<button type="button" class="btn ghost" data-op-page="${state.offset-1}">Anterior</button>` : ''}
      ${state.total > (state.offset+1)*24 ? `<button type="button" class="btn ghost" data-op-page="${state.offset+1}">Siguiente</button>` : ''}</div>`;
    if (orderId) [...$('#ops-queue').querySelectorAll('[data-order]')].find(button => button.dataset.order === orderId)?.focus({ preventScroll: true });
  }

  function refreshOrderView() {
    if (!state.orders.some(order=>order.id===state.selected) && !state.edit?.dirty) state.selected = filteredOrders()[0]?.id ?? null;
    renderQueue();
    const selected = state.orders.find(order => order.id === state.selected);
    if (state.edit?.dirty || state.edit?.busy) {
      if (selected?.updated_at !== state.edit.original?.updated_at) {
        showMessage('ops-order-conflict', 'Este pedido cambió. Carga la última versión antes de editarlo.', true);
      }
      return;
    }
    if (state.edit?.original?.updated_at === selected?.updated_at && $('#ops-detail').firstElementChild) return;
    drawOrder();
  }

  function focusDetail() {
    $('#ops-detail h2')?.focus({ preventScroll: true });
    if (window.matchMedia('(max-width: 829px)').matches) $('#ops-detail').scrollIntoView({ block: 'start' });
  }

  function confirmNavigation() {
    return !state.edit?.busy && (!state.edit?.dirty || window.confirm('¿Descartar los cambios sin guardar?'));
  }

  function definition(label, value) {
    return `<div><dt>${esc(label)}</dt><dd>${esc(value)}</dd></div>`;
  }

  function detailsList(order) {
    const category = state.categories.find(entry => entry.id === order.category_id);
    const labels = new Map((category?.questions || []).map(question => [question.key, question.label]));
    labels.set('notes', 'Notas');
    labels.set('estimated_hours', 'Horas estimadas');
    const data = order.details?.answers || order.details || {};
    const rows = Object.entries(data).filter(([, value]) => ['number', 'string', 'boolean'].includes(typeof value));
    return rows.map(([key, value]) => definition(labels.get(key) || key, value)).join('');
  }

  function drawOrder() {
    const region = $('#ops-detail');
    const order = state.orders.find(entry => entry.id === state.selected);
    if (!order) {
      region.innerHTML = empty('Selecciona un pedido para ver su contacto, asignación y cobro.');
      state.edit = null;
      return;
    }
    const { name, phone } = contact(order);
    const link = whatsappLink(phone, `Hola, ${name}. Te contactamos de A Punto por tu pedido ${order.ref}.`);
    const provider = state.providers.find(entry => entry.id === order.provider_id);
    const providerLink = whatsappLink(provider?.whatsapp || provider?.phone, `Hola, ${provider?.name || ''}. Te contactamos de A Punto por la solicitud ${order.ref}.`);
    const questionRows = detailsList(order);
    region.innerHTML = `<article class="panel">
      <div class="ops-detail-heading">
        <div class="ops-detail-title"><h2 tabindex="-1">${esc(serviceName(order))}</h2>
          <p class="note">${esc(order.ref)} · ${esc(categoryName(order.category_id))} · ${esc(modes[orderMode(order)])}</p></div>
        ${tag(statusLabel(order.status), urgent(order) ? 'urgent' : '')}
      </div>
      <div class="ops-detail-body">
        <dl class="ops-detail-list">
          ${definition('Cliente', name)}${definition('Teléfono', phone || 'Sin teléfono')}
          ${definition('Dirección', order.address)}
          ${definition(order.scheduled_at ? 'Cita en Quito' : 'Solicitud recibida', fdate(order.scheduled_at || order.created_at))}
          ${questionRows}
        </dl>
        <div class="ops-actions">
          <a class="btn secondary" href="${esc(mapsLink(order))}" target="_blank" rel="noopener noreferrer">${ico('pin')} Google Maps</a>
          ${link ? `<a class="btn secondary" href="${esc(link)}" target="_blank" rel="noopener noreferrer">${ico('chat')} WhatsApp cliente</a>` : ''}
          ${providerLink ? `<a class="btn secondary" href="${esc(providerLink)}" target="_blank" rel="noopener noreferrer">${ico('chat')} WhatsApp profesional</a>` : ''}
        </div>
      </div>
    </article>
    <article class="panel"><h3>Estado de cobro (interno/manual)</h3>${moneyBreakdown(order, { operations: true })}
      <p class="note">${esc(paymentLabel(order.payment_status))}</p></article>
    <article class="panel"><h3>Datos de la solicitud</h3><div id="ops-intake" aria-live="polite">Cargando datos…</div></article>
    <article class="panel"><h3>Línea de tiempo</h3><div id="ops-audit" aria-live="polite">Cargando actividad…</div></article>
    <article class="panel"><h3>Gestionar pedido</h3>${orderForm(order)}</article>
    ${appointmentPanel(order, provider)}`;
    bindOrderForm(order);
    bindAppointment(order);
    const intakePanel = $('#ops-intake');
    rpc('market_staff_intake', { p_order_id: order.id }).then(intake => {
      if (!intakePanel.isConnected) return;
      const hours = { manana:'Por la mañana', tarde:'Por la tarde', flexible:'Cualquier horario' };
      intakePanel.textContent = hours[intake?.contact_window] ?? 'Sin horario preferido registrado.';
      if (intake?.photo && /^[A-Za-z0-9+/]+={0,2}$/.test(intake.photo)) {
        const photo = document.createElement('img');
        photo.className = 'market-portfolio-image';
        photo.alt = 'Foto adjunta por el cliente';
        photo.src = `data:image/jpeg;base64,${intake.photo}`;
        intakePanel.append(photo);
      }
    }).catch(() => { intakePanel.textContent = 'Por ahora no se pudieron consultar los datos de la solicitud.'; });
    const audit=$('#ops-audit');
    rpc('market_audit_order',{p_order_id:order.id})
      .then(rows=>{audit.innerHTML=marketTimeline(rows);}).catch(error=>{audit.textContent=error.message;});
  }

  function appointmentPanel(order, provider) {
    if (order.is_emergency || !['nuevo','confirmado'].includes(order.status) || order.payment_status !== 'pendiente') return '';
    const appointment = order.scheduled_at ? new Date(order.scheduled_at) : null;
    const scheduledDay = appointment ? quitoDay.format(appointment) : today();
    return `<article class="panel"><h3>${appointment ? 'Reprogramar visita' : 'Programar visita'}</h3>
      ${provider && usableProvider(provider) ? `<form id="ops-appointment" class="ops-form">
        <p class="note">Horario de Quito. La cita se actualiza en el seguimiento y en la agenda de ${esc(provider.name)}.</p>
        <div class="ops-fields">
          ${field('Fecha',input('day',scheduledDay,`type="date" min="${today()}" max="${shiftDay(today(),30)}" required`))}
          ${field('Hora',select('time',[['','Selecciona una hora'], ...['08:00','09:30','11:00','14:00','15:30','17:00'].map(t => [t,t])],appointment ? calendarTime.format(appointment) : '','required'))}
        </div>
        <div class="ops-actions"><button class="btn primary" type="submit">Guardar cita</button></div>
        ${message('ops-appointment-message')}
      </form>` : '<p class="note">Primero guarda la asignación a un profesional activo con cuenta.</p>'}
    </article>`;
  }

  function bindAppointment(order) {
    const form = $('#ops-appointment');
    if (!form) return;
    form.addEventListener('submit', async event => {
      event.preventDefault();
      const edit = state.edit;
      if (edit.busy) return;
      if (edit.dirty) {
        showMessage('ops-appointment-message','Guarda primero los cambios del pedido.',true);
        return;
      }
      const button = form.querySelector('button[type="submit"]');
      button.disabled = edit.busy = true;
      try {
        await rpc('market_schedule_visit',{ p_order_id:order.id, p_updated_at:order.updated_at,
          p_start:form.elements.day.value+'T'+form.elements.time.value+':00-05:00' });
        await refreshOrders();
        state.edit = null;
        drawOrder();
        showMessage('ops-appointment-message','Cita guardada.');
      } catch (error) {
        showMessage('ops-appointment-message',error.message,true);
      } finally {
        button.disabled = edit.busy = false;
      }
    });
  }

  function statusOptions(order) {
    const forward = openStatuses.slice(openStatuses.indexOf(order.status));
    return (active(order) ? [...forward, 'completado', 'cancelado'] : [order.status]).map(value => [value, statusLabel(value)]);
  }

  function paymentOptions(order, status = order.status, providerId = order.provider_id) {
    const next = { pendiente: ['autorizado'], autorizado: ['pagado_al_profesional', 'reembolsado'], pagado_al_profesional: ['reembolsado'], reembolsado: [] };
    const allowed = (next[order.payment_status] || []).filter(payment => {
      if (payment === 'autorizado') return status !== 'cancelado';
      if (payment === 'pagado_al_profesional') return isAdmin() && status === 'completado' && providerId;
      return isAdmin();
    });
    return [order.payment_status, ...allowed].map(value => [value, paymentLabel(value)]);
  }

  function orderForm(order) {
    const canAdjust = order.payment_status === 'pendiente' && order.status !== 'cancelado';
    const providers = state.providers.filter(provider => provider.id === order.provider_id ||
      (usableProvider(provider) && [provider.category_id, ...(provider.secondary_category_ids || [])].includes(order.category_id)));
    const options = providers.map(provider => [provider.id, `${provider.name}${provider.zone ? ` · ${provider.zone}` : ''}${provider.status === 'inactivo' ? ' (inactivo)' : ''}`]);
    if (!order.scheduled_at || !order.provider_id) options.unshift(['', 'Sin asignar']);
    const statuses = statusOptions(order);
    const payments = paymentOptions(order);
    return `<form id="ops-order-form" class="ops-form">
      <div class="ops-fields">
        ${field('Profesional', select('provider_id', options, order.provider_id || '', canAdjust ? '' : 'disabled'))}
        ${field('Estado del pedido', select('status', statuses, order.status, statuses.length === 1 ? 'disabled' : ''))}
        ${field('Estado de cobro (interno/manual)', select('payment_status', payments, order.payment_status, payments.length === 1 ? 'disabled' : ''))}
        ${field('Precio base (USD)', canAdjust ? numeric('base_amount', order.base_amount, 100000, { required: order.base_amount != null }) : input('base_amount', order.base_amount, 'disabled'))}
        ${field('Recargos (USD)', canAdjust ? numeric('extra_amount', order.extra_amount, 100000, { required: order.extra_amount != null }) : input('extra_amount', order.extra_amount, 'disabled'))}
      </div>
      ${canAdjust ? `<p class="note">Total con ajustes <strong id="ops-estimate">${esc(usd(order.total_amount))}</strong>. El sistema recalcula la comisión y el pago al profesional al guardar.</p>` : ''}
      <div class="ops-actions">
        <button class="btn primary" type="submit" ${canAdjust || statuses.length > 1 || payments.length > 1 ? '' : 'disabled'}>Guardar cambios</button>
        <button class="btn ghost" type="button" id="ops-order-reset">Cargar última versión</button>
      </div>
      ${message('ops-order-conflict')}${message('ops-order-message')}
    </form>`;
  }

  function bindOrderForm(order) {
    const form = $('#ops-order-form');
    const edit = { original: order, busy: false, dirty: false };
    state.edit = edit;
    form.addEventListener('change', event => {
      if (!['status', 'provider_id'].includes(event.target.name)) return;
      const control = form.elements.payment_status;
      const choices = paymentOptions(order, form.elements.status.value, form.elements.provider_id.value);
      const current = control.value;
      control.replaceChildren(...choices.map(([value, label]) => new Option(label, value)));
      control.disabled = choices.length === 1;
      control.value = choices.some(([value]) => value === current) ? current : order.payment_status;
    });
    form.addEventListener('input', () => {
      edit.dirty = true;
      const estimate = $('#ops-estimate');
      if (estimate) {
        const base = form.elements.base_amount.valueAsNumber;
        const extra = form.elements.extra_amount.valueAsNumber;
        estimate.textContent = Number.isFinite(base) && Number.isFinite(extra) ? usd(base + extra) : '—';
      }
    });
    $('#ops-order-reset').addEventListener('click', async () => {
      if (!confirmNavigation()) return;
      state.edit = null;
      await refreshOrders();
    });
    form.addEventListener('submit', event => {
      event.preventDefault();
      saveOrder(form, order, edit);
    });
  }

  async function saveOrder(form, order, edit) {
    if (edit.busy) return;
    const payload = new FormData(form);
    const patch = {};
    for (const [key, raw] of payload) {
      const isAmount = key.endsWith('_amount');
      if (isAmount && raw === '') continue;
      const value = isAmount ? Number(raw) : (raw || null);
      const current = isAmount ? nullableNumber(order[key]) : order[key];
      if (value !== current || (isAmount && order.platform_fee_pct == null)) patch[key] = value;
    }
    if (!Object.keys(patch).length) {
      edit.dirty = false;
      showMessage('ops-order-message', 'No hay cambios para guardar.');
      return;
    }
    if (order.updated_at) patch.updated_at = order.updated_at;
    const submit = form.querySelector('[type="submit"]');
    submit.disabled = true;
    edit.busy = true;
    try {
      const result = await rpc('market_update_order', { p_order_id: order.id, p_patch: patch });
      edit.dirty = false;
      if (result?.id === order.id) {
        state.orders = state.orders.map(entry => entry.id === order.id ? { ...entry, ...result } : entry);
      }
      await refreshOrders();
      drawOrder();
      showMessage('ops-order-message', 'Cambios guardados.');
    } catch (error) {
      showMessage('ops-order-message', error.code ? error.message : 'No se pudo guardar el pedido.', true);
    } finally {
      submit.disabled = false;
      edit.busy = false;
    }
  }

  const entities = {
    categories: { singular: 'oficio', title: 'Oficios', newLabel: 'Nuevo oficio', form: categoryFields, parse: categoryValues },
    services: { singular: 'servicio', title: 'Servicios', newLabel: 'Nuevo servicio', form: serviceFields, parse: serviceValues },
    providers: { singular: 'profesional', title: 'Profesionales', newLabel: 'Nuevo profesional', form: providerFields, parse: providerValues },
  };

  function renderEntities(content) {
    const entity = entities[state.page];
    const records = state[state.page];
    const selected = records.find(entry => entry.id === state.selected);
    content.innerHTML = `
      ${isAdmin() ? `<div class="ops-actions ops-actions-top"><button class="btn primary" type="button" id="ops-new">${esc(entity.newLabel)}</button>
        ${state.page === 'providers' ? '<button class="btn secondary" type="button" id="ops-clear-workers">Borrar todas las fichas</button>' : ''}</div>` : ''}
      <div class="ops-layout">
        <section aria-label="${esc(entity.title)}">
          ${records.length ? `<ul class="ops-queue">${records.map(record => entityRow(record)).join('')}</ul>` : empty(`Todavía no hay registros en ${entity.title.toLowerCase()}.`)}
        </section>
        <section class="ops-detail" id="ops-detail" aria-label="Detalle de ${entity.singular}">
          ${entityDetail(entity, selected)}
        </section>
      </div>`;
    $('#ops-new')?.addEventListener('click', () => selectEntity('new'));
    $('#ops-clear-workers')?.addEventListener('click', event => clearWorkerCards(event.currentTarget));
    for (const button of content.querySelectorAll('[data-entity]')) {
      button.addEventListener('click', () => selectEntity(button.dataset.entity));
    }
    if (isAdmin() && (selected || state.selected === 'new')) bindEntityForm(entity, selected);
  }

  async function clearWorkerCards(button) {
    if (!confirmNavigation()) return;
    const confirmation = window.prompt(
      'Se borrarán los perfiles ficticios y se vaciarán las fichas públicas de los trabajadores, incluida la foto vinculada, la bio y las referencias. Los pedidos, cuentas y datos internos se conservan. Escribe BORRAR FICHAS para confirmar.'
    );
    if (confirmation !== 'BORRAR FICHAS') return;
    button.disabled = true;
    try {
      const result = await rpc('market_clear_worker_cards',{p_confirmation:confirmation});
      state.providers = state.providers.map(provider => ({...provider,public_listing:false,bio:'',experience_years:0,experience_summary:'',
        avatar:null,public_references:'',service_ids:[]}));
      if (state.page === 'providers') {
        state.selected = null;
        state.saved = `Fichas vaciadas: ${result.profiles_cleared}. Perfiles ficticios borrados: ${result.examples_deleted}.`;
        renderPage();
      }
    } catch (error) {
      if (state.page === 'providers') showMessage('ops-section-message',error.message,true);
    } finally {
      button.disabled = false;
    }
  }

  function entityRow(entity) {
    const activeStatus = entity.status ?? (entity.active ? 'activo' : 'inactivo');
    let meta = entity.description;
    if (state.page === 'services') meta = `${categoryName(entity.category_id)} · ${modes[entity.mode]} · ${usd(entity.base_price)}`;
    if (state.page === 'providers') meta = `${categoryName(entity.category_id)} · ${entity.city}${entity.zone ? ` · ${entity.zone}` : ''}`;
    return `<li><button class="ops-queue-item" type="button" data-entity="${esc(entity.id)}" aria-pressed="${state.selected === entity.id}">
      <b>${esc(entity.name)}</b>${tag(providerStates[activeStatus], activeStatus === 'inactivo' ? '' : 'active')}
      ${meta ? `<span class="ops-queue-meta">${esc(meta)}</span>` : ''}
    </button></li>`;
  }

  function selectEntity(id) {
    if ((state.selected === id && id !== 'new') || !confirmNavigation()) return;
    state.selected = id;
    state.saved = '';
    renderPage();
    focusDetail();
  }

  function entityDetail(entity, record) {
    if (!record && state.selected !== 'new') {
      return empty(`Selecciona un ${entity.singular} para consultar sus datos.`);
    }
    if (!isAdmin()) return entityReadOnly(record);
    const title = record ? `Editar ${entity.singular}` : entity.newLabel;
    return `<article class="panel">
      <h2 tabindex="-1">${esc(title)}</h2>
      <form id="ops-entity-form" class="ops-form">
        ${entity.form(record || {})}
        <div class="ops-actions"><button type="submit" class="btn primary">Guardar ${esc(entity.singular)}</button></div>
        ${message('ops-entity-message')}
      </form>
    </article>`;
  }

  function entityReadOnly(record) {
    const price = record.base_price ?? record.base_rate;
    const profession = record.category_id ? definition('Oficio', categoryName(record.category_id)) : '';
    const status = record.status ?? (record.active ? 'activo' : 'inactivo');
    const phone = record.phone ? definition('Teléfono', record.phone) : '';
    const rate = price === undefined ? '' : definition('Tarifa base', usd(price));
    const commission = definition('Comisión', record.commission_pct == null ? 'Predeterminada' : `${record.commission_pct} %`);
    return `<article class="panel"><h2 tabindex="-1">${esc(record.name)}</h2>
      ${record.description ? `<p class="note">${esc(record.description)}</p>` : ''}
      <div class="ops-detail-body"><dl class="ops-detail-list">
        ${definition('Estado', providerStates[status])}${profession}${rate}${commission}${phone}
      </dl><p class="note">La edición está disponible para administradores.</p></div>
    </article>`;
  }

  function textarea(name, value, attrs = '') {
    return `<textarea name="${name}" ${attrs}>${esc(value)}</textarea>`;
  }

  function activeInput(checked) {
    return `<label class="ops-check"><input name="active" type="checkbox" ${checked ? 'checked' : ''}> Visible y activo</label>`;
  }

  function categoryFields(record) {
    return `<div class="ops-fields">
      ${field('Nombre', input('name', record.name, 'required maxlength="120"'))}
      ${field('Sector del catálogo', input('sector_group', record.sector_group || 'Hogar y mantenimiento', 'required maxlength="100"'))}
      ${field('Comisión del oficio (%)', numeric('commission_pct', record.commission_pct, 100))}
      ${field('Descripción', textarea('description', record.description, 'rows="2" maxlength="500"'), 'ops-field-wide')}
    </div>
    <p class="note">Si dejas la comisión vacía, se aplica la predeterminada de la plataforma.</p>
    ${activeInput(record.active ?? true)}
    <fieldset><legend>Preguntas del oficio</legend>
      <div id="ops-questions" class="ops-entity-list">${(record.questions || []).map(questionRow).join('')}</div>
      <button class="ops-text-button" type="button" id="ops-add-question">Agregar pregunta</button>
    </fieldset>`;
  }

  function questionRow(question = {}) {
    const type = question.type || 'text';
    return `<div class="ops-question" data-question-key="${esc(question.key)}">
      <div class="ops-fields">
        ${field('Pregunta', input('q-label', question.label, 'required maxlength="120"'), 'ops-field-wide')}
        ${field('Tipo de respuesta', select('q-type', [['text', 'Texto libre'], ['select', 'Opciones'], ['number', 'Número']], type))}
        ${field('Modalidad', select('q-mode', [['', 'Todas'],['agendado','Programadas y propuestas'],['emergencia','Emergencia']], question.mode || ''))}
        <div class="ops-field-wide" data-question-options ${type === 'select' ? '' : 'hidden'}>
          ${field('Opciones, una por línea', textarea('q-options', (question.options || []).join('\n'), 'rows="3" maxlength="1935"'))}
        </div>
        <div class="ops-question-range ops-field-wide" data-question-range ${type === 'number' ? '' : 'hidden'}>
          ${field('Mínimo', input('q-min', question.min, `type="number" step="any" min="-1000000" max="1000000" ${type === 'number' ? '' : 'disabled'}`))}
          ${field('Máximo', input('q-max', question.max, `type="number" step="any" min="-1000000" max="1000000" ${type === 'number' ? '' : 'disabled'}`))}
        </div>
      </div>
      <div class="ops-actions">
        <label class="ops-check"><input type="checkbox" name="q-required" ${question.required ? 'checked' : ''}> Respuesta obligatoria</label>
        <button class="ops-text-button" type="button" data-remove-question>Quitar pregunta</button>
      </div>
    </div>`;
  }

  function nullableNumber(value) {
    return value === '' || value == null ? null : Number(value);
  }

  function baseFields(data) {
    return {
      name: String(data.get('name')).trim(),
      commission_pct: nullableNumber(data.get('commission_pct')),
    };
  }

  function validateKey(value) {
    if (!value) throw new Error('Incluye al menos una letra o un número en el nombre.');
    return value;
  }

  function categoryKey(name) {
    const candidate = validateKey(slug(name, 57));
    return /^[a-z][a-z0-9-]+$/.test(candidate) ? candidate : `oficio-${candidate}`;
  }

  function questionKey(label) {
    const candidate = validateKey(slug(label, 30)).replaceAll('-', '_');
    return /^[a-z]/.test(candidate) && candidate !== 'notes' ? candidate : `q_${candidate}`;
  }

  function readQuestions(form) {
    const keys = new Set();
    return [...form.querySelectorAll('[data-question-key]')].map(row => {
      const value = name => row.querySelector(`[name="q-${name}"]`).value.trim();
      const label = value('label');
      if (!label) throw new Error('Escribe el texto de cada pregunta.');
      const key = row.dataset.questionKey || questionKey(label);
      if (keys.has(key)) throw new Error('Cambia el texto de las preguntas que se repiten.');
      keys.add(key);
      const type = value('type');
      const mode = value('mode');
      const question = { key, label, type, required: row.querySelector('[name="q-required"]').checked };
      if (mode) question.mode = mode;
      if (type === 'select') {
        question.options = [...new Set(value('options').split('\n').map(option => option.trim()).filter(Boolean))];
        if (question.options.length < 1 || question.options.length > 16 || question.options.some(option => option.length > 120)) {
          throw new Error(`Escribe de 1 a 16 opciones de hasta 120 caracteres para «${label}».`);
        }
      }
      if (type === 'number') {
        const min = nullableNumber(value('min'));
        const max = nullableNumber(value('max'));
        if (min !== null) question.min = min;
        if (max !== null) question.max = max;
        if (min !== null && max !== null && min > max) throw new Error(`Revisa el rango de «${label}».`);
      }
      return question;
    });
  }

  function categoryValues(data, form, record) {
    const fields = baseFields(data);
    return {
      ...(!record && { id: categoryKey(fields.name) }),
      ...fields,
      sector_group: String(data.get('sector_group')).trim(),
      description: String(data.get('description')).trim(),
      active: data.has('active'),
      questions: readQuestions(form),
    };
  }

  function serviceFields(record) {
    return `<div class="ops-fields">
      ${field('Nombre', input('name', record.name, 'required maxlength="120"'))}
      ${field('Oficio', select('category_id', categoryOptions(), record.category_id, record.id ? 'disabled' : 'required'))}
      ${field('Modalidad base', select('mode', [['agendado','Programada'],['emergencia','Emergencia']], record.mode || 'agendado'))}
      ${field('Unidad de cobro', select('unit', listOptions(UNITS), record.unit || 'fijo'))}
      ${field('Precio base (USD)', numeric('base_price', record.base_price ?? 0, 100000, { required: true }))}
      ${field('Recargo fijo (USD)', numeric('extra_fee', record.extra_fee ?? 0, 100000, { required: true }))}
      ${field('Hasta (USD)', numeric('price_ceiling', record.price_ceiling, 100000))}
      ${field('Duración (minutos)', numeric('duration_minutes', record.duration_minutes ?? 60, 480, { required: true, min: 15, step: '1' }))}
      ${field('Comisión del servicio (%)', numeric('commission_pct', record.commission_pct, 100))}
      ${field('Descripción', textarea('description', record.description, 'rows="2" maxlength="500"'), 'ops-field-wide')}
      ${field('Qué se puede hacer (una tarea por línea)', textarea('included_work', record.included_work, 'rows="4" maxlength="1200"'), 'ops-field-wide')}
      ${field('Qué queda fuera (una tarea por línea)', textarea('excluded_work', record.excluded_work, 'rows="3" maxlength="1200"'), 'ops-field-wide')}
    </div>
    <p class="note">Deja la comisión vacía para usar la del oficio o la predeterminada de la plataforma.</p>
    <fieldset><legend>Modalidades permitidas</legend><div class="market-checks">${listOptions(modes).map(([key,label])=>
      `<label><input type="checkbox" name="request_modes" value="${key}" ${(record.request_modes ?? [record.mode || 'agendado']).includes(key) ? 'checked':''}> ${esc(label)}</label>`).join('')}</div></fieldset>
    <label class="ops-check"><input type="checkbox" name="requires_credential" ${record.requires_credential ? 'checked':''}> Requiere acreditación profesional</label>
    ${activeInput(record.active ?? true)}`;
  }

  function serviceValues(data, _form, record) {
    const fields = baseFields(data);
    const categoryId = record?.category_id || data.get('category_id');
    const mode=data.get('mode');
    const allowed=data.getAll('request_modes');
    if (!allowed.length || (allowed.includes('emergencia') !== (mode==='emergencia')) || (mode==='emergencia' && allowed.length!==1)) {
      throw new Error('Revisa las modalidades permitidas para la modalidad base elegida.');
    }
    const ceiling=nullableNumber(data.get('price_ceiling'));
    if (ceiling != null && ceiling < Number(data.get('base_price'))+Number(data.get('extra_fee'))) throw new Error('El máximo debe cubrir el precio base y el recargo.');
    if (!categoryId) throw new Error('Crea primero el oficio de este servicio.');
    return {
      ...(!record && { id: `${categoryId.slice(0, 32)}-${validateKey(slug(fields.name, 31))}` }),
      ...fields,
      category_id: categoryId,
      mode,
      request_modes:allowed,
      requires_credential:data.has('requires_credential'),
      price_ceiling:ceiling,
      unit: data.get('unit'),
      base_price: Number(data.get('base_price')),
      extra_fee: Number(data.get('extra_fee')),
      duration_minutes: Number(data.get('duration_minutes')),
      description: String(data.get('description')).trim(),
      included_work: String(data.get('included_work')).trim(),
      excluded_work: String(data.get('excluded_work')).trim(),
      active: data.has('active'),
    };
  }

  function providerFields(record) {
    return `<div class="ops-fields">
      ${field('Nombre o razón social', input('name', record.name, 'required maxlength="120"'))}
      ${field('Oficio principal', select('category_id', categoryOptions(), record.category_id, 'required'))}
      ${field('Ciudad', input('city', record.city ?? 'Quito', 'required minlength="2" maxlength="100"'))}
      ${field('Zona', input('zone', record.zone, 'required minlength="2" maxlength="120" placeholder="Ej. Centro Norte"'))}
      ${field('Teléfono', input('phone', record.phone, 'type="tel" maxlength="24"'))}
      ${field('WhatsApp', input('whatsapp', record.whatsapp, 'type="tel" maxlength="24"'))}
      ${field('Tarifa base (USD)', numeric('base_rate', record.base_rate ?? 0, 100000, { required: true }))}
      ${field('Estado', select('status', listOptions(providerStates), record.status ?? 'activo'))}
      ${field('Comisión del profesional (%)', numeric('commission_pct', record.commission_pct, 100))}
      ${field('ID de cuenta (UUID, opcional)', input('profile_id', record.profile_id, 'maxlength="36" autocapitalize="none" spellcheck="false"'), 'ops-field-wide')}
    </div>
    <fieldset><legend>Oficios secundarios</legend><div class="ops-checks">${categoryOptions().map(([id, name]) =>
      `<label><input type="checkbox" name="secondary" value="${esc(id)}" ${(record.secondary_category_ids || []).includes(id) ? 'checked' : ''}> ${esc(name)}</label>`).join('')}</div></fieldset>
    <fieldset><legend>Ficha pública</legend>
      <div class="ops-fields">
        ${field('Foto pública (URL HTTPS)',input('avatar',record.avatar,'type="url" maxlength="1000" placeholder="https://"'), 'ops-field-wide')}
        ${field('Biografía',textarea('bio',record.bio,'rows="4" maxlength="1200"'),'ops-field-wide')}
        ${field('Años de experiencia',numeric('experience_years',record.experience_years ?? 0,65,{step:'1',required:true}))}
        ${field('Dónde y en qué ha trabajado',textarea('experience_summary',record.experience_summary,'rows="4" maxlength="1600"'),'ops-field-wide')}
        ${field('Referencias públicas (una por línea)',textarea('public_references',record.public_references,'rows="3" maxlength="1600"'),'ops-field-wide')}
      </div>
      <p class="note">Usa una foto autorizada y referencias con permiso de publicación. Omite teléfonos, documentos y direcciones. La calificación se calcula con reseñas publicadas de trabajos pagados.</p>
      <label class="ops-check"><input type="checkbox" name="public_listing" ${record.public_listing ? 'checked' : ''}> Publicar ficha</label>
      ${record.id && record.public_listing ? `<p><a href="./?perfil=${encodeURIComponent(record.id)}" target="_blank" rel="noopener noreferrer">Abrir perfil público</a></p>` : ''}
    </fieldset>
    <fieldset><legend>Servicios que realiza</legend>
      <div class="ops-checks">${state.services.filter(s => s.active || (record.service_ids || []).includes(s.id)).map(s =>
        `<label data-catalog-category="${esc(s.category_id)}"><input type="checkbox" name="service_ids" value="${esc(s.id)}" ${(record.service_ids || []).includes(s.id) ? 'checked' : ''}> ${esc(s.name)}${s.active ? '' : ' (inactivo)'}</label>`).join('')}</div>
    </fieldset>
    <fieldset><legend>Sectores de cobertura</legend><div class="ops-checks">${state.zones.map(z =>
      `<label><input type="checkbox" name="coverage" value="${esc(z.id)}" ${(record.coverage || []).includes(z.id) ? 'checked' : ''}> ${esc(z.name)}</label>`).join('')}</div></fieldset>`;
  }

  function providerValues(data) {
    const categoryId = data.get('category_id');
    if (!categoryId) throw new Error('Crea primero el oficio principal del profesional.');
    const phone = String(data.get('phone')).trim();
    const whatsapp = String(data.get('whatsapp')).trim();
    if ((phone && !wa(phone)) || (whatsapp && !wa(whatsapp))) throw new Error('Escribe un teléfono y WhatsApp válidos.');
    const profileId = String(data.get('profile_id')).trim();
    if (profileId && !/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(profileId)) {
      throw new Error('Escribe un identificador de cuenta con formato UUID.');
    }
    const secondaries = data.getAll('secondary').filter(id => id !== categoryId);
    if (secondaries.length > 12) throw new Error('Selecciona hasta 12 oficios secundarios.');
    const serviceIds = data.getAll('service_ids');
    const avatar = String(data.get('avatar')).trim();
    const published = data.has('public_listing');
    if (avatar && !/^https:\/\/[A-Za-z0-9.-]+(?::\d+)?(?:\/|$)/.test(avatar)) throw new Error('Escribe una URL HTTPS directa de la foto.');
    if (published && (!avatar || !serviceIds.some(id => state.services.find(s => s.id === id)?.active))) {
      throw new Error('Añade una foto y selecciona un servicio activo antes de publicar la ficha.');
    }
    return {
      ...baseFields(data),
      profile_id: profileId || null,
      category_id: categoryId,
      secondary_category_ids: secondaries,
      city: String(data.get('city')).trim(),
      zone: String(data.get('zone')).trim(),
      phone: wa(phone) || null,
      whatsapp: wa(whatsapp) || null,
      base_rate: Number(data.get('base_rate')),
      status: data.get('status'),
      avatar: avatar || null,
      bio: String(data.get('bio')).trim(),
      experience_years: Number(data.get('experience_years')),
      experience_summary: String(data.get('experience_summary')).trim(),
      public_references: String(data.get('public_references')).trim(),
      service_ids: serviceIds,
      coverage: data.getAll('coverage'),
      public_listing: published,
    };
  }

  function bindQuestions(form) {
    const questions = $('#ops-questions');
    if (!questions) return;
    $('#ops-add-question').addEventListener('click', () => {
      if (questions.children.length >= 12) {
        showMessage('ops-entity-message', 'Puedes configurar hasta 12 preguntas por oficio.', true);
        return;
      }
      questions.insertAdjacentHTML('beforeend', questionRow());
      state.edit.dirty = true;
      questions.lastElementChild.querySelector('input').focus();
    });
    form.addEventListener('click', event => {
      const button = event.target.closest('[data-remove-question]');
      if (!button) return;
      button.closest('[data-question-key]').remove();
      state.edit.dirty = true;
      $('#ops-add-question').focus();
    });
    form.addEventListener('change', event => {
      if (event.target.name !== 'q-type') return;
      const row = event.target.closest('[data-question-key]');
      row.querySelector('[data-question-options]').hidden = event.target.value !== 'select';
      const range = row.querySelector('[data-question-range]');
      range.hidden = event.target.value !== 'number';
      for (const input of range.querySelectorAll('input')) input.disabled = range.hidden;
    });
  }

  function bindEntityForm(entity, record) {
    const form = $('#ops-entity-form');
    const edit = { busy: false, dirty: false };
    state.edit = edit;
    form.addEventListener('input', () => { edit.dirty = true; });
    bindQuestions(form);
    if (state.page === 'providers') {
      const syncSecondary = () => {
        for (const input of form.querySelectorAll('[name="secondary"]')) {
          input.disabled = input.value === form.elements.category_id.value;
          if (input.disabled) input.checked = false;
        }
        const allowed = new Set([form.elements.category_id.value, ...new FormData(form).getAll('secondary')]);
        for (const label of form.querySelectorAll('[data-catalog-category]')) {
          label.hidden = !allowed.has(label.dataset.catalogCategory);
          label.querySelector('input').disabled = label.hidden;
        }
      };
      syncSecondary();
      form.addEventListener('change', event => {
        if (['category_id','secondary'].includes(event.target.name)) syncSecondary();
      });
    } else if (state.page === 'services') {
      const syncUnit = () => {
        const emergencyBase = [...form.elements.unit.options].find(option => option.value === 'emergencia_base');
        emergencyBase.disabled = form.elements.mode.value !== 'emergencia';
        if (emergencyBase.disabled && form.elements.unit.value === emergencyBase.value) form.elements.unit.value = 'fijo';
      };
      syncUnit();
      form.elements.mode.addEventListener('change', syncUnit);
    }
    form.addEventListener('submit', event => {
      event.preventDefault();
      saveEntity(form, entity, record, edit);
    });
  }

  function mutationError(error, label) {
    if (error.code === '23505') return label === 'profesional'
      ? 'Esa cuenta ya está asociada a otro profesional.' : `Ya existe un ${label} con ese identificador.`;
    if (error.code === '23503') return label === 'profesional'
      ? 'Revisa que la cuenta y los oficios vinculados existan.' : 'El oficio vinculado ya no está disponible.';
    if (error.code === '23514' || error.code === '23502' || error.code === '22P02') return 'Revisa los valores del formulario.';
    if (error.code === '42501') return 'Tu cuenta no tiene permisos para guardar estos cambios.';
    return `No se pudo guardar el ${label}. Vuelve a intentarlo.`;
  }

  async function saveEntity(form, entity, original, edit) {
    if (edit.busy) return;
    let values;
    try {
      values = entity.parse(new FormData(form), form, original);
      if (values.name.length < 2) throw new Error('Escribe un nombre de al menos dos caracteres.');
    } catch (error) {
      showMessage('ops-entity-message', error.message, true);
      return;
    }
    const submit = form.querySelector('[type="submit"]');
    submit.disabled = true;
    edit.busy = true;
    const key = state.page;
    try {
      const table = sb.from(key);
      const mutation = original ? table.update(values).eq('id', original.id) : table.insert(values);
      const { data, error } = await mutation.select().single();
      if (error) {
        showMessage('ops-entity-message', mutationError(error, entity.singular), true);
        return;
      }
      state[key] = [...state[key].filter(entry => entry.id !== data.id), data]
        .sort((a, b) => a.name.localeCompare(b.name, 'es-EC'));
      state.selected = data.id;
      state.saved = `Cambios guardados en ${data.name}.`;
      renderPage();
      focusDetail();
    } catch {
      showMessage('ops-entity-message', `No se pudo guardar el ${entity.singular}. Vuelve a intentarlo.`, true);
    } finally {
      submit.disabled = false;
      edit.busy = false;
    }
  }

  start();
})();
