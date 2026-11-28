'use strict';

const providerTabs = { pedidos:'Mis trabajos', solicitudes:'Solicitudes', agenda:'Agenda', perfil:'Perfil y cobertura',
  portafolio:'Portafolio', equipo:'Equipos', tarifas:'Tarifas', ganancias:'Ganancias estimadas', notificaciones:'Notificaciones' };

function providerInbox() {
  const offers=workspaceEntries('oferta').filter(item=>item.recipient_id===model.person.id && item.state==='pendiente');
  return `<div class="market-grid"><section class="panel market-card"><h2>Emergencias difundidas</h2>
    ${activityList(offers,item=>`<p class="note" data-expiry="${esc(item.expires_at)}">${esc(fdate(item.expires_at))}</p>`+
      entryAction('aceptar_oferta',item,'Aceptar emergencia')+entryAction('rechazar_oferta',item,'Rechazar'),'Cuando estés en línea, aquí verás las ofertas cercanas.')}</section>
    <section class="panel market-card"><h2>Solicitudes abiertas</h2><ul class="market-items">${model.open.map(item=>
      `<li><strong>${esc(item.service_name)}</strong><p>${esc(item.ref)} · ${esc(item.zone_name ?? 'Quito')}</p>
      <p class="note">Rango ${esc(usd(item.base_price))} – ${esc(usd(item.price_ceiling))}</p>
      ${workspaceForm('cotizar',item.id,marketField('Monto estimado (USD)',marketInput('amount',`type="number" step="0.01" min="${Number(item.base_price)}" max="${Number(item.price_ceiling ?? 100000)}" required`))+
        marketField('Detalle de la propuesta',marketNote()),'Enviar propuesta')}</li>`).join('')}</ul>
    ${model.open.length ? '' : emptyMarket('No hay solicitudes abiertas para tu oficio y cobertura.')}</section></div>`;
}

function providerProfile() {
  const person=model.provider;
  const coverage=model.zones.map(z=>`<label><input name="coverage" type="checkbox" value="${esc(z.id)}" ${person.coverage.includes(z.id) ? 'checked':''}> ${esc(z.name)}</label>`).join('');
  const days=['Lunes','Martes','Miércoles','Jueves','Viernes','Sábado','Domingo'].map((name,index)=>
    `<label><input type="checkbox" name="days" value="${index+1}" ${person.weekly_days.includes(index+1) ? 'checked':''}> ${name}</label>`).join('');
  return `<div class="market-grid"><section class="panel market-card"><h2>${esc(person.name)}</h2>
    <p>${marketBadge(person.status)} ${person.rating>=4.7 ? marketBadge('Destacado') : ''}</p>
    ${workspaceForm('perfil',null,marketField('Biografía',`<textarea name="detail" maxlength="1200" rows="4">${esc(person.bio)}</textarea>`)+
      marketField('Años de experiencia',marketInput('years','type="number" min="0" max="65"',person.experience_years))+
      `<fieldset><legend>Disponibilidad y perfil público</legend><label><input type="checkbox" name="online" ${person.online ? 'checked':''}> En línea</label>
      <label><input type="checkbox" name="listing" ${person.public_listing ? 'checked':''}> Mostrar perfil en el catálogo</label></fieldset>
      <fieldset><legend>Sectores de cobertura</legend><div class="market-checks">${coverage}</div></fieldset>`, 'Guardar perfil')}</section>
    <section class="panel market-card"><h2>Horario semanal</h2>${workspaceForm('perfil',null,
      marketInput('detail','type="hidden"',person.bio)+`<fieldset><legend>Días de trabajo</legend><div class="market-checks">${days}</div></fieldset>`+
      marketField('Desde',marketInput('opens','type="time" required',person.opens_at.slice(0,5)))+
      marketField('Hasta',marketInput('closes','type="time" required',person.closes_at.slice(0,5))),'Guardar horario')}</section></div>`;
}

function providerAgenda() {
  const bookings=model.orders.filter(order=>order.scheduled_at && order.status!=='cancelado')
    .sort((a,b)=>Date.parse(a.scheduled_at)-Date.parse(b.scheduled_at));
  const dates=Object.entries(Object.groupBy(bookings,order=>new Date(order.scheduled_at).toLocaleDateString('es-EC',{timeZone:'America/Guayaquil',dateStyle:'full'})));
  return `<div class="market-grid"><section class="panel market-card"><h2>Calendario de reservas</h2>${dates.map(([date,list])=>`<h3>${esc(date)}</h3>
    <ul class="market-items">${list.map(order=>`<li><strong>${esc(orderLabel(order))}</strong><p>${esc(fdate(order.scheduled_at))} · ${esc(zoneLabel(order.zone_id))}</p>${marketBadge(orderState(order))}</li>`).join('')}</ul>`).join('') || emptyMarket('Todavía no tienes reservas programadas.')}</section>
    <section class="panel market-card"><h2>Bloqueos y vacaciones</h2>
      ${activityList(workspaceEntries('bloqueo'),item=>entryAction('quitar',item,'Quitar bloqueo'))}
      ${workspaceForm('bloqueo',null,marketField('Motivo',marketInput('title','required maxlength="140"'))+
      marketField('Desde (Quito)',marketInput('start','type="datetime-local" required'))+
      marketField('Hasta (Quito)',marketInput('end','type="datetime-local" required')),'Bloquear horario')}</section></div>`;
}

function providerPortfolio() {
  return `<div class="market-grid"><section class="panel market-card"><h2>Trabajos publicados</h2>
    ${activityList(workspaceEntries('portafolio'),item=>(item.data?.path ? `<button type="button" class="btn ghost" data-file="${esc(item.data.path)}">Ver archivo</button>` : '')+entryAction('quitar',item,'Quitar del portafolio'))}
    ${workspaceForm('portafolio',null,marketField('Nombre del trabajo',marketInput('title','required maxlength="140"'))+
      marketField('Descripción',marketNote())+marketField('Foto', '<input name="file" type="file" accept="image/jpeg,image/png,image/webp">'),'Publicar trabajo')}</section>
    <section class="panel market-card"><h2>Reseñas recibidas</h2>${activityList(workspaceEntries('resena').filter(item=>item.recipient_id===model.person.id))}</section></div>`;
}

function providerTeams() {
  const teams=workspaceEntries('equipo'), members=workspaceEntries('miembro');
  return `<div class="market-grid"><section class="panel market-card"><h2>Mis equipos</h2>${activityList(teams)}
    ${workspaceForm('equipo',null,marketField('Nombre del equipo',marketInput('title','required maxlength="140"'))+marketField('Especialidades',marketNote()),'Crear equipo')}</section>
    <section class="panel market-card"><h2>Integrantes</h2>${activityList(members,item=>entryAction('quitar',item,'Quitar'))}
    ${teams.length ? workspaceForm('miembro',null,marketField('Equipo',marketSelect('team_id',teams.map(t=>[t.id,t.title])))+
      marketField('Nombre del integrante',marketInput('title','required maxlength="140"'))+marketField('Función',marketInput('detail','maxlength="140"')),'Añadir integrante') :
      emptyMarket('Crea un equipo para añadir integrantes y asignar trabajos.')}</section></div>`;
}

function providerEarnings() {
  const now=Date.now();
  return `<div class="market-grid">${[[7,'Últimos 7 días'],[30,'Últimos 30 días'],[365,'Último año']].map(([days,label])=>{
    const totals=model.orders.filter(order=>order.status==='completado' && Date.parse(order.updated_at)>=now-days*86400000)
      .reduce((sum,order)=>sum.map((value,index)=>value+Number(order[['total_amount','platform_fee_amount','provider_payout_amount'][index]] ?? 0)),[0,0,0]);
    return `<section class="panel market-card"><h2>${label}</h2><dl class="price-lines">${totals.map((amount,index)=>
      `<div><dt>${['Bruto estimado','Comisión estimada','Neto estimado'][index]}</dt><dd>${esc(usd(amount))}</dd></div>`).join('')}</dl></section>`;
  }).join('')}</div>`;
}

function providerRates() {
  const rows=(model.providerServices ?? []).filter(service=>(service.request_modes ?? [service.mode]).includes('agendado'));
  return `<div class="market-grid">${rows.map(service=>`<section class="panel market-card"><h2>${esc(service.name)}</h2>
    <p class="note">Rango ${esc(usd(service.base_price))} – ${esc(usd(service.price_ceiling ?? service.base_price))}</p>
    ${workspaceForm('tarifa',null,marketField('Mi tarifa base de reserva directa',marketInput('amount',
      `type="number" required step="0.01" min="${Number(service.base_price)}" max="${Number(service.price_ceiling ?? service.base_price)}"`,
      model.rates.find(rate=>rate.service_id===service.id)?.amount ?? service.base_price)),'Guardar tarifa',{service_id:service.id})}</section>`).join('') ||
    emptyMarket('No hay servicios con reserva directa en tus oficios.')}</div>`;
}

function providerOrderActions(order,state) {
  const next={asignado:'aceptado',aceptado:'en_camino',en_camino:'en_sitio',en_sitio:'en_progreso',en_progreso:'completado'}[state];
  const members=workspaceEntries('miembro');
  return `${next ? workspaceForm('estado',order.id,'',marketLabel(next),{state:next}) : ''}
    ${state==='asignado' ? workspaceForm('estado',order.id,'','Rechazar trabajo',{state:'rechazado'}) : ''}
    ${state==='en_progreso' ? collapsible('Proponer un extra',workspaceForm('extra',order.id,marketField('Material o trabajo',marketInput('title','required maxlength="140"'))+
        marketField('Monto estimado',marketInput('amount','required type="number" min="0.01" step="0.01"'))+marketField('Explicación',marketNote()),'Enviar a aprobación')) : ''}
    ${order.request_mode==='proyecto' ? collapsible('Registrar progreso',workspaceForm('hito',order.id,
      marketField('Hito',marketInput('title','required maxlength="140"'))+marketField('Avance (%)',marketInput('amount','required type="number" min="0" max="100"'))+
      marketField('Detalle',marketNote()),'Registrar hito')) : ''}
    ${members.length ? collapsible('Asignar internamente',workspaceForm('asignar_equipo',order.id,
      marketField('Integrante',marketSelect('entry_id',members.map(member=>[member.id,member.title]))),'Asignar')) : ''}`;
}

function prepareProviderForm(action,data,payload) {
  if (action==='perfil' && data.has('opens')) payload.data.days=data.getAll('days').map(Number);
  else if (action==='perfil') {
    payload.data.online=data.has('online');
    payload.data.listing=data.has('listing');
    payload.data.coverage=data.getAll('coverage');
  } else if (action==='bloqueo') {
    payload.data.start=payload.start;
    payload.data.end=`${data.get('end')}:00-05:00`;
  }
}

const providerSections={ solicitudes:providerInbox,perfil:providerProfile,agenda:providerAgenda,
  portafolio:providerPortfolio,equipo:providerTeams,ganancias:providerEarnings,tarifas:providerRates };

setInterval(()=>{
  for (const clock of document.querySelectorAll('[data-expiry]')) {
    const remaining=Math.max(0,Math.ceil((Date.parse(clock.dataset.expiry)-Date.now())/1000));
    clock.textContent=remaining ? `${Math.floor(remaining/60)}:${String(remaining%60).padStart(2,'0')} para responder` : 'Oferta expirada';
    if (!remaining && !clock.dataset.renewed) {
      clock.dataset.renewed='true';
      const key=clock.parentElement.querySelector('[data-key]')?.dataset.key;
      if (key) marketAction('actualizar_difusion',key,{}).then(loadWorkspace).catch(()=>{});
    }
  }
},1000);
