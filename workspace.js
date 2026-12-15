'use strict';

const workspace = $('#workspace');
const model = { person:null, provider:null, orders:[], entries:[], zones:[], categories:[], active:'', tab:'', notice:'' };
let working = false;
let refreshing = false;
const workspaceUrl = new URLSearchParams(location.search);
let jumpToReview = workspaceUrl.has('pedido');
const workspaceTabs = { pedidos:'Pedidos', guardados:'Guardados', notificaciones:'Notificaciones', alta:'Postulación' };
const entryKinds = { direccion:'Direcciones', vehiculo:'Vehículos', propiedad:'Propiedades', favorito:'Favoritos', recurrente:'Servicios recurrentes' };

const emptyMarket = text => `<p class="market-empty">${esc(text)}</p>`;
const workspaceEntries = kind => model.entries.filter(entry => entry.kind === kind);
const orderLabel = order => order.services?.name ?? order.ref;
const zoneLabel = key => model.zones.find(zone => zone.id === key)?.name ?? 'Quito';
const orderState = order => order.flow_status || ({ nuevo:'solicitado', confirmado:'asignado', en_proceso:'en_progreso' }[order.status] ?? order.status);
const workspaceForm = (action,key,body,label,hidden={}) => `<form data-op="${esc(action)}" data-key="${esc(key ?? '')}">
  ${Object.entries(hidden).map(([name,value]) => marketInput(name,'type="hidden"',value)).join('')}${body}${marketButton(label,'secondary')}</form>`;
const collapsible = (title,form,open=false) => `<details class="market-form-toggle"${open ? ' open' : ''}><summary>${esc(title)}</summary>${form}</details>`;
const entryAction = (op,item,label,data={}) => workspaceForm(op,item.order_id,'',label,{ entry_id:item.id,...data });
const mediaInput = (label,imagesOnly) => marketField(label,`<input name="file" type="file" accept="${imagesOnly ? 'image/jpeg,image/png,image/webp' : 'image/jpeg,image/png,image/webp,application/pdf'}" required>`);

function ordersQuery() {
  let query = sb.from('orders').select('id,ref,user_id,provider_id,status,flow_status,request_mode,is_emergency,updated_at,created_at,scheduled_at,service,zone_id,address,lat,lng,total_amount,base_amount,extra_amount,subtotal_amount,platform_fee_amount,platform_fee_pct,provider_payout_amount,payment_status,services(name)');
  query = model.provider ? query.eq('provider_id',model.provider.id) : query.eq('user_id',model.person.id);
  return query.order('created_at',{ascending:false}).limit(120);
}

async function loadWorkspace() {
  if (refreshing) return;
  refreshing = true;
  try {
    const [orders, entries, rates, rating] = await Promise.all([
      marketRows(ordersQuery()),
      marketRows(sb.from('market_activity').select('*').order('created_at',{ascending:false}).limit(400)),
      model.provider ? marketRows(sb.from('provider_service_rates').select('service_id,amount').eq('provider_id',model.provider.id)) : [],
      rpc('market_my_rating',{}),
    ]);
    Object.assign(model,{orders,entries,rates,rating});
    renderWorkspace();
  } catch (error) {
    model.notice = error.message;
    renderWorkspace();
  } finally { refreshing = false; }
}

function ordersPanel() {
  const active = model.orders.find(order => order.id===model.active);
  return `<div class="market-grid"><section class="panel market-card"><h2>${model.provider ? 'Trabajos asignados' : 'Mis pedidos'}</h2>
      <ul class="market-items">${model.orders.map(order => `<li><button class="btn ${order===active ? 'primary':'ghost'}" type="button" data-open="${esc(order.id)}">${esc(orderLabel(order))}</button>
      <p class="note">${esc(order.ref)} · ${esc(fdate(order.scheduled_at || order.created_at))}</p>${marketBadge(orderState(order))}</li>`).join('')}</ul>
      ${model.orders.length ? '' : emptyMarket('Tus pedidos aparecerán aquí cuando solicites un servicio.')}
      ${model.provider ? '' : '<a href="./" class="btn secondary">Buscar un servicio</a>'}</section>
      ${active ? orderDetail(active) : '<section class="panel"><h2>Detalle</h2><p class="note">Elige un pedido para consultar su actividad.</p></section>'}</div>`;
}

function statusMap(order,events) {
  if (!CONFIG.DEMO) return '';
  const active = ['en_camino','en_sitio','en_progreso'].includes(orderState(order));
  if (!active || order.lat == null || order.lng == null) return '';
  const lat = Number(order.lat), lng = Number(order.lng);
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return '';
  const bounds = [lng-.02,lat-.012,lng+.02,lat+.012].join(',');
  const shift = orderState(order)==='en_camino' ? .005 : 0;
  const recent=events.find(event=>event.title==='Posición de demostración');
  const point=orderState(order)==='en_camino' && recent ? `${Number(recent.data.lat)},${Number(recent.data.lng)}` : `${lat+shift},${lng-shift}`;
  const src = `https://www.openstreetmap.org/export/embed.html?bbox=${encodeURIComponent(bounds)}&amp;marker=${encodeURIComponent(point)}`;
  return `<section><h3>Ubicación simulada</h3><div class="market-map"><iframe title="Mapa de referencia" loading="lazy" src="${src}"></iframe></div>
    <p class="note">Posición ilustrativa durante la demostración.</p></section>`;
}

function activityList(items, action, fallback = 'Todavía no hay actividad aquí.') {
  return items.length ? `<ul class="market-items">${items.map(item => `<li><strong>${esc(marketLabel(item.title))}</strong>
    ${item.amount == null ? '' : ` · ${esc(item.kind==='resena' ? `${item.amount} de 5` : item.kind==='hito' ? `${item.amount} %` : usd(item.amount))}`}
    <p>${esc(item.detail)}</p><small>${esc([marketLabel(item.state),fdate(item.expires_at)].filter(value => value && value!=='—').join(' · '))}</small>
    ${item.data?.resolution ? `<p>${esc(item.data.resolution)}</p>` : ''}${action?.(item) ?? ''}</li>`).join('')}</ul>` : emptyMarket(fallback);
}

function orderDetail(order) {
  const activity = model.entries.filter(entry => entry.order_id===order.id);
  const byKind = kind => activity.filter(entry => entry.kind===kind);
  const state = orderState(order);
  const client = !model.provider;
  const reviewed = byKind('resena').some(entry => entry.owner_id === model.person.id);
  const canReview = client && order.status === 'completado' && order.payment_status === 'pagado_al_profesional' && order.provider_id;
  const amend = client && order.payment_status==='pendiente' && ['nuevo','confirmado','en_camino'].includes(order.status);
  const date = order.scheduled_at ? `<p>${esc(fdate(order.scheduled_at))}</p>` : '';
  const reason = marketField('Motivo',marketInput('detail','required minlength="3" maxlength="500"'));
  return `<section class="panel market-card market-stack"><div><h2>${esc(orderLabel(order))}</h2>
    <p class="note">${esc(order.ref)} · ${esc(zoneLabel(order.zone_id))}</p>${marketBadge(state)}${date}</div>
    ${moneyBreakdown(order,{ operations:!client })}${client ? '<p class="note">El pago se coordinará con el profesional.</p>' : ''}
    ${statusMap(order,byKind('evento'))}
    <section><h3>Línea de tiempo</h3>${marketTimeline(byKind('evento').reverse())}
      ${state==='buscando_profesional' ? workspaceForm('actualizar_difusion',order.id,'','Actualizar búsqueda') : ''}</section>
    ${client && ['cotizacion','visita_tecnica','proyecto'].includes(order.request_mode) ? `<section><h3>Propuestas</h3>${activityList(byKind('propuesta'),entry =>
      entry.state==='pendiente' && !order.provider_id && new Date(entry.expires_at)>new Date() ? entryAction('elegir_propuesta',entry,'Elegir propuesta') : '', 'Aún no tienes propuestas.')}</section>` : ''}
    ${order.provider_id ? `<section><h3>Chat del pedido</h3>${activityList(byKind('mensaje').reverse())}
      ${workspaceForm('mensaje',order.id,marketField('Mensaje',marketInput('detail','required maxlength="1500"')),'Enviar')}</section>` : ''}
    <section><h3>Extras y materiales</h3>${activityList(byKind('extra'),entry =>
      (entry.data?.has_photo ? `<button type="button" class="btn ghost" data-extra-photo="${esc(entry.id)}">Ver foto del extra</button><div></div>` : '') +
      (client && entry.state==='pendiente' ? entryAction('resolver_extra',entry,'Aprobar',{state:'aceptado'})+
        entryAction('resolver_extra',entry,'Rechazar',{state:'rechazado'}) : ''))}</section>
    ${order.request_mode==='proyecto' ? `<section><h3>Hitos y progreso</h3>${activityList(byKind('hito'))}</section>` : ''}
    <section><h3>Fotos</h3>${activityList(byKind('foto'),entry => `<button type="button" class="btn ghost" data-file="${esc(entry.data?.path)}">Ver foto</button>`)}
      ${workspaceForm('foto',order.id,mediaInput('Adjunta una foto del pedido',true),'Adjuntar')}</section>
    ${amend ? collapsible('Cancelar pedido',workspaceForm('cancelar',order.id,reason,'Confirmar cancelación')) : ''}
    ${amend && order.provider_id && !order.is_emergency ? collapsible('Reprogramar cita',workspaceForm('reprogramar',order.id,
      marketField('Nueva fecha y hora de Quito',marketInput('start','type="datetime-local" required'))+reason,'Confirmar horario')) : ''}
    ${canReview ? reviewed ? '<p class="note">Ya enviaste una reseña por este trabajo.</p>' :
      collapsible('Calificar al profesional',workspaceForm('resena',order.id,
        marketField('Calificación',marketSelect('amount',[['','Elige de 1 a 5'],['5','5 · Excelente'],['4','4 · Buena'],['3','3 · Regular'],['2','2 · Mala'],['1','1 · Muy mala']],'','required aria-label="Calificación"'))+
        marketField('Comentario (opcional)',marketNote()),'Enviar reseña'),workspaceUrl.get('pedido')===order.id) : ''}
    ${client ? collapsible('Soporte o garantía',workspaceForm('ticket',order.id,
      marketField('Asunto',marketInput('title','required maxlength="140"'))+marketField('Describe el problema',marketNote()),'Abrir ticket')) : ''}
    ${client && ['en_progreso','completado','calificado'].includes(state) ? collapsible('Reportar una disputa',workspaceForm('incidencia',order.id,
      marketField('Motivo de disputa',marketInput('title','required maxlength="140"'))+marketField('Explicación',marketNote()),'Reportar')) : ''}
    ${client && byKind('ticket').length ? activityList(byKind('ticket')) : ''}
    ${client && order.service ? `<a class="btn ghost" href="?tab=guardados&amp;repetir=${encodeURIComponent(order.service)}" data-repeat="${esc(order.id)}">Repetir este servicio</a>` : ''}
    ${model.provider && typeof providerOrderActions==='function' ? providerOrderActions(order,state) : ''}
  </section>`;
}

function storagePanel() {
  const create = (kind, label, fields) => workspaceForm(kind,null,marketField('Nombre',marketInput('title','required maxlength="140"'))+fields,label);
  const recent = model.orders.filter(order => order.service);
  return `<div class="market-grid">${Object.entries(entryKinds).map(([kind,title]) => `<section class="panel market-card"><h2>${esc(title)}</h2>
    ${activityList(workspaceEntries(kind),entry => entryAction('quitar',entry,'Quitar')+
      (kind==='recurrente' ? workspaceForm('reservar_recurrencia',null,marketField('Próxima fecha en Quito',marketInput('start','type="datetime-local" required')),
        'Reservar siguiente visita',{entry_id:entry.id}) : ''))}
    ${kind==='direccion' ? create(kind,'Guardar dirección',marketField('Dirección',marketInput('detail','required maxlength="240"'))+marketField('Sector',marketSelect('zone_id',model.zones.map(zone=>[zone.id,zone.name])))) : ''}
    ${kind==='vehiculo' || kind==='propiedad' ? create(kind,'Guardar',marketField('Detalles',marketInput('detail','required maxlength="240"'))) : ''}
    ${kind==='favorito' ? emptyMarket('Guarda perfiles desde el directorio.') : ''}
    ${kind==='recurrente' && recent.length ? create(kind,'Guardar recurrencia',marketField('Servicio reciente',marketSelect('service_id',recent.map(order=>[order.service,orderLabel(order)])))+
      marketField('Frecuencia',marketSelect('frequency',[['semanal','Semanal'],['mensual','Mensual']]))) : ''}</section>`).join('')}</div>`;
}

function registrationPanel() {
  const application = workspaceEntries('alta')[0];
  return `<div class="market-grid"><section class="panel market-card"><h2>Postulación profesional</h2>
    <div id="my-application" aria-live="polite">Consultando tu postulación…</div>
    ${application ? '<h3>Postulación anterior</h3>' + activityList([application]) : ''}</section>
    ${application ? `<section class="panel market-card"><h2>Documentos</h2>${activityList(workspaceEntries('documento'))}
      ${workspaceForm('documento',null,marketField('Tipo de documento',marketSelect('title',[
        ['Cédula','Cédula'],['Título','Título'],['Certificado','Certificado'],['Antecedentes','Antecedentes']]))+
        mediaInput('Documento privado',false),'Adjuntar documento')}</section>` : ''}</div>`;
}

async function showMyApplication(panel) {
  try {
    const rows = await marketRows(sb.from('professional_applications').select('state,created_at')
      .eq('owner_id',model.person.id).order('created_at',{ascending:false}).limit(1));
    if (!panel.isConnected) return;
    const application = rows[0];
    const labels = { pendiente:'Pendiente de revisión', aprobado:'Revisión aprobada', rechazado:'Revisión cerrada' };
    panel.innerHTML = application ? `<p><strong>${esc(labels[application.state])}</strong> · ${esc(fdate(application.created_at))}</p>`
      : '<p class="note">Aquí aparecerá la postulación enviada desde tu cuenta.</p>';
    if (application?.state !== 'pendiente') panel.insertAdjacentHTML('beforeend','<a href="postular.html" class="btn secondary">Postular como profesional</a>');
  } catch {
    if (panel.isConnected) panel.textContent='Por ahora no podemos consultar tu postulación.';
  }
}

function notificationPanel() {
  return `<section class="panel"><h2>Notificaciones</h2>${activityList(workspaceEntries('notificacion'),entry =>
    entry.state!=='leido' ? entryAction('leer',entry,'Marcar como leída') : '')}</section>`;
}

function renderWorkspace() {
  const tabs = model.provider && typeof providerTabs==='object' ? providerTabs : workspaceTabs;
  if (model.person.role === 'provider' && !model.provider) {
    workspace.innerHTML = `<h1>Espacio profesional</h1><p class="notice">Tu perfil profesional todavía no está vinculado a esta cuenta.</p>
      ${supportContact()}<button class="btn ghost" data-logout type="button">Salir</button>`;
    return;
  }
  if (!Object.hasOwn(tabs,model.tab)) model.tab='pedidos';
  const sections = { pedidos:ordersPanel,guardados:storagePanel,notificaciones:notificationPanel,alta:registrationPanel,
    ...(model.provider && typeof providerSections==='object' ? providerSections : {}) };
  workspace.innerHTML = `<header><p class="note">A Punto · Quito</p><h1>${model.provider ? 'Espacio profesional' : 'Mi espacio'}</h1>
    ${model.rating != null ? `<p class="note">Tu calificación · ${esc(model.rating)} de 5</p>` : ''}
    <div class="actions"><a href="./" class="btn ghost">Ver catálogo</a>
    ${CONFIG.DEMO ? '<a href="demo.html" class="btn ghost">Modo demo</a>' : ''}
    ${['staff','admin'].includes(model.person.role) ? '<a href="admin.html" class="btn secondary">Operaciones</a>' : ''}
    <button class="btn ghost" data-refresh type="button">Actualizar</button><button class="btn ghost" data-logout type="button">Salir</button></div></header>
    <nav class="market-tabs" aria-label="Mi espacio">${Object.entries(tabs).map(([id,label])=>`<button class="btn ${id===model.tab ? 'primary':'secondary'}"
      data-tab="${id}" type="button" ${id===model.tab ? 'aria-current="page"' : ''}>${esc(label)}</button>`).join('')}</nav>
    <p id="workspace-note" role="status" class="note">${esc(model.notice)}</p><div class="market-section">${sections[model.tab]()}</div>`;
  if (model.tab === 'alta') showMyApplication($('#my-application'));
  if (jumpToReview && model.active === workspaceUrl.get('pedido')) {
    const score = workspace.querySelector('[data-op="resena"] select');
    if (score) {
      jumpToReview = false;
      score.focus({preventScroll:true});
      score.scrollIntoView({block:'center'});
    }
  }
}

function fieldValues(data) {
  const payload = {data:{}};
  const direct = new Set(['title','detail','entry_id','state','start','amount']);
  for (const [name,value] of data) {
    if (name==='file' || value==='') continue;
    if (name==='amount') payload.amount=Number(value);
    else if (direct.has(name)) payload[name] = name==='start' ? `${value}:00-05:00` : value;
    else payload.data[name]=value;
  }
  return payload;
}

workspace.addEventListener('submit',async event => {
  const form=event.target;
  if (!form.dataset.op) return;
  event.preventDefault();
  if (working) return;
  working=true;
  const button=form.querySelector('button[type="submit"]'); button.disabled=true;
  const data=new FormData(form), action=form.dataset.op, key=form.dataset.key;
  try {
    const payload=fieldValues(data);
    if (typeof prepareProviderForm==='function') prepareProviderForm(action,data,payload);
    if (action!=='extra' && data.get('file')?.size) payload.data.path=form.dataset.uploaded || (form.dataset.uploaded=await uploadMarketMedia(
      data.get('file'),model.person.id,key,action==='documento' ? 'documento' : 'imagen'));
    const requestId=form.dataset.requestId ||= crypto.randomUUID();
    if (action==='extra') {
      const file=data.get('file');
      if (!file?.size) throw appError('photo_required');
      const photo=await preparePhoto(file);
      await rpc('market_propose_photo_extra',{ p_order_id:key,p_request_id:requestId,p_title:payload.title,
        p_detail:payload.detail,p_amount:payload.amount,p_photo:photo.base64 });
    } else if (action==='tarifa') await rpc('market_set_rate',{p_service_id:payload.data.service_id,p_amount:payload.amount});
    else if (action==='reservar_recurrencia') await rpc('market_recurrence',{p_template:payload.entry_id,p_slot:payload.start,p_request_id:requestId});
    else await marketAction(action,key,payload,requestId);
    model.notice=action==='resena' ? 'Reseña enviada para revisión.' : 'Cambios guardados.';
    await loadWorkspace();
  } catch (error) {
    $('#workspace-note').textContent=error.message;
  } finally { working=false; button.disabled=false; }
});

workspace.addEventListener('click', async event => {
  const button=event.target.closest('button,[data-repeat]');
  if (!button || working) return;
  if (button.dataset.tab) { model.tab=button.dataset.tab; model.notice=''; renderWorkspace(); }
  if (button.dataset.open) { model.active=button.dataset.open; renderWorkspace(); }
  if (Object.hasOwn(button.dataset,'logout')) await logout();
  if (Object.hasOwn(button.dataset,'refresh')) await loadWorkspace();
  if (button.dataset.repeat) {
    event.preventDefault();
    const order=model.orders.find(order=>order.id===button.dataset.repeat);
    if (order) location.href=`./?servicio=${encodeURIComponent(order.service)}`;
  }
  if (button.dataset.extraPhoto) {
    button.disabled=true;
    try {
      const image=await extraPhoto(button.dataset.extraPhoto);
      if (button.isConnected) button.nextElementSibling.replaceChildren(image);
    } catch { if ($('#workspace-note')) $('#workspace-note').textContent='No pudimos abrir la foto del extra.'; }
    finally { button.disabled=false; }
  }
  if (button.dataset.file) {
    const { data,error }=await sb.storage.from('market-media').createSignedUrl(button.dataset.file,60);
    if (error) $('#workspace-note').textContent='No se pudo abrir el archivo.';
    else { const link=document.createElement('a'); link.href=data.signedUrl; link.target='_blank'; link.rel='noopener noreferrer'; link.click(); }
  }
});

async function openWorkspace() {
  if (!await ready) {
    workspace.innerHTML=`<h1>Mi espacio</h1><p class="notice">Por ahora no podemos abrir el acceso a cuentas.</p>
      ${supportContact()}<a href="./" class="btn ghost">Volver al inicio</a>`;
    return;
  }
  try {
    model.person=await profile();
    if (!model.person) {
      workspace.innerHTML='<h1>Mi espacio</h1><div id="workspace-auth"></div><div class="actions"><a href="postular.html" class="btn ghost">Postular como profesional</a><a href="./" class="btn ghost">Volver al inicio</a></div>';
      authView($('#workspace-auth'),openWorkspace);
      return;
    }
    model.tab=workspaceUrl.get('tab') || 'pedidos';
    model.active=workspaceUrl.get('pedido') || '';
    const [zones,categories,providers]=await Promise.all([
      marketRows(sb.from('service_zones').select('*').order('name')),
      marketRows(sb.from('categories').select('id,name').eq('active',true).order('name')),
      model.person.role==='provider' ? marketRows(sb.from('providers').select('*').eq('profile_id',model.person.id).limit(1)) : [],
    ]);
    Object.assign(model,{zones,categories,provider:providers[0] ?? null});
    if (model.provider) model.providerServices=await marketRows(sb.from('services').select('id,name,mode,request_modes,base_price,price_ceiling')
      .in('category_id',[model.provider.category_id,...model.provider.secondary_category_ids]).eq('active',true).order('name'));
    await loadWorkspace();
    sb.channel('market-workspace').on('postgres_changes',{event:'*',schema:'public',table:'market_activity'},()=>{
      if (!working && !workspace.contains(document.activeElement)) loadWorkspace();
      else if ($('#workspace-note')) $('#workspace-note').textContent='Hay actividad nueva. Actualiza para verla.';
    }).subscribe();
    setInterval(()=>{
      if (working || refreshing || document.hidden) return;
      for (const order of model.orders.filter(item=>item.flow_status==='buscando_profesional')) {
        marketAction('actualizar_difusion',order.id,{}).then(()=>{
          if (!workspace.contains(document.activeElement)) loadWorkspace();
        }).catch(()=>{});
      }
    },20000);
  } catch (error) { workspace.innerHTML=`<h1>Mi espacio</h1><p class="note">${esc(error.message)}</p>`; }
}

openWorkspace();
