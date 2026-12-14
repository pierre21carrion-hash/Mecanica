'use strict';

const opsRow=(label,value)=>`<div class="panel"><span>${esc(label)}</span><strong>${esc(value)}</strong></div>`;
const opsForm=(op,fields,label,entry='')=>`<form data-extended="${esc(op)}" data-entry="${esc(entry)}">${fields}${marketButton(label,'secondary')}</form>`;
const opsNumber=(name,label,value,min,max,step=1)=>marketField(label,marketInput(name,`type="number" required min="${min}" max="${max}" step="${step}"`,value));

async function opsApplications() {
  const read = pending => {
    let query = sb.from('professional_applications').select(
      'id,name,whatsapp,category_id,zone_id,experience,services,prices,schedule,tax_status,references_note,state,created_at,review_note,categories(name),service_zones(name)');
    query = pending ? query.eq('state','pendiente') : query.neq('state','pendiente');
    return marketRows(query.order('created_at',{ascending:false}).limit(25));
  };
  const [pending, archived] = await Promise.all([read(true),read(false)]);
  const label = { pendiente:'Pendiente de revisión', aprobado:'Revisión aprobada', rechazado:'Rechazada' };
  const tax = { factura:'Emite factura', ruc:'Tiene RUC', ninguno:'Aún no tiene' };
  const card = item => {
    const contact = whatsappLink(item.whatsapp,'Hola, soy del equipo de A Punto. Quisiera revisar tu postulación.');
    const fields = [
      ['Oficio',item.categories?.name ?? item.category_id],['Sector',item.service_zones?.name ?? item.zone_id],['Experiencia',item.experience],
      ['Servicios',item.services],['Precios declarados',item.prices],['Horario',item.schedule],
      ['Factura o registro',tax[item.tax_status]],['Referencias',item.references_note],
    ];
    return `<details class="panel market-card market-stack"><summary>${esc(item.name)} · ${esc(label[item.state])}</summary>
      <p class="note">${esc(fdate(item.created_at))}</p><dl class="price-lines">${fields.map(([title,value])=>
        `<div><dt>${esc(title)}</dt><dd>${esc(value ?? '—')}</dd></div>`).join('')}</dl>
      ${contact ? `<a href="${esc(contact)}" class="btn secondary" target="_blank" rel="noopener noreferrer">Contactar por WhatsApp</a>` : ''}
      ${item.state==='pendiente' ? opsForm('review_application',
        marketField('Decisión',marketSelect('state',[['','Selecciona'],['aprobado','Aprobar revisión'],['rechazado','Rechazar']],'','required'))+
        marketField('Nota de la revisión (opcional)',marketNote('detail',600)),
        'Guardar revisión',item.id) : `<p class="note">${esc(item.review_note ?? '')}</p>`}</details>`;
  };
  return `<h2>Postulaciones profesionales</h2><p class="note">La revisión se registra aquí. El alta de la cuenta y la publicación del perfil se gestionan por separado.</p>
    <h3>Pendientes</h3>${pending.map(card).join('') || '<p class="note">No hay postulaciones pendientes.</p>'}
    <h3>Revisadas recientemente</h3>${archived.map(card).join('') || '<p class="note">Todavía no hay revisiones.</p>'}`;
}

function opsReport(metrics) {
  const percent=value=>value==null ? '—' : `${value} %`;
  const grouping=(title,values)=>`<section class="panel"><h3>${esc(title)}</h3><dl class="price-lines">${Object.entries(values ?? {}).map(([label,value])=>
    `<div><dt>${esc(marketLabel(label))}</dt><dd>${esc(value)}</dd></div>`).join('') || '<p class="note">Sin pedidos.</p>'}</dl></section>`;
  return `<div class="market-metrics">${[
    ['Pedidos',metrics.orders],['Profesionales en línea',metrics.online],['Volumen estimado',usd(metrics.volume)],
    ['Comisión estimada',usd(metrics.commission)],['Aceptación de ofertas',percent(metrics.acceptance)],
    ['Conversión de propuestas',percent(metrics.conversion)],['Primera respuesta',metrics.response_minutes==null?'—':`${metrics.response_minutes} min`],
  ].map(([label,value])=>opsRow(label,value)).join('')}</div><div class="market-grid market-section">
    ${grouping('Pedidos por estado',metrics.statuses)}${grouping('Pedidos por oficio',metrics.categories)}${grouping('Pedidos por sector',metrics.zones)}</div>
    <p class="market-section"><button class="btn secondary" type="button" data-export>Exportar pedidos CSV</button></p>`;
}

async function opsSupport(admin) {
  const kinds=['alta','documento','ticket','incidencia','resena'];
  const rows=await marketRows(sb.from('market_activity').select('*').in('kind',kinds).order('created_at',{ascending:false}).range(0,49));
  return `<div class="market-grid">${Object.entries({alta:'Postulaciones',documento:'Documentación',ticket:'Soporte y garantías',incidencia:'Disputas',resena:'Moderación de reseñas'})
    .map(([kind,title])=>`<section class="panel market-card"><h2>${title}</h2><ul class="market-items">${rows.filter(row=>row.kind===kind).map(item=>{
      let actions='';
      if (admin && ['alta','documento'].includes(kind) && item.state==='pendiente') {
        actions=[['aprobado','Aprobar'],['rechazado','Rechazar']].map(([state,label])=>opsForm('verificar',marketInput('state','type="hidden"',state),label,item.id)).join('');
      } else if (['ticket','incidencia'].includes(kind) && item.state==='abierto') {
        actions=opsForm('resolver',marketField('Resolución',marketInput('detail','required minlength="3" maxlength="1500"')),'Resolver',item.id);
      } else if (kind==='resena') {
        actions=[['publicado','Publicar'],['oculto','Ocultar']].map(([state,label])=>opsForm('moderar',marketInput('state','type="hidden"',state),label,item.id)).join('');
      }
      return `<li><strong>${esc(item.title)}</strong> ${marketBadge(item.state)}<p>${esc(item.detail)}</p>
        ${item.data?.path ? `<button class="btn ghost" data-ops-file="${esc(item.data.path)}" type="button">Abrir archivo privado</button>` : ''}
        ${item.data?.resolution ? `<p>${esc(item.data.resolution)}</p>` : ''}${actions}</li>`;
    }).join('') || '<li>Sin registros.</li>'}</ul></section>`).join('')}</div>`;
}

async function opsPolicies(admin) {
  const policy=await rpc('market_settings',{});
  const zones=await marketRows(sb.from('service_zones').select('*').order('name'));
  return `<div class="market-grid"><section class="panel market-card"><h2>Reglas operativas</h2>${admin ? opsForm('politicas',
    opsNumber('commission','Comisión global (%)',policy.commission_pct,0,100,.01)+
    opsNumber('cancellation','Horas mínimas para cancelar',policy.cancellation_hours,0,72)+
    opsNumber('radius','Radio de emergencia (km)',policy.search_radius_km,1,100,.1)+
    opsNumber('seconds','Segundos para responder',policy.offer_seconds,15,3600)+
    opsNumber('batch','Profesionales por ronda',policy.offer_batch,1,15)+
    marketField('Orden de matching',marketSelect('sorting',[['distancia','Distancia'],['calificacion','Calificación']],policy.match_order)),'Guardar políticas') :
    `<p>Comisión global ${esc(policy.commission_pct)} % · Radio ${esc(policy.search_radius_km)} km · Ventana ${esc(policy.offer_seconds)} s</p>`}</section>
    <section class="panel market-card"><h2>Vista previa y cupones</h2>
      <form data-extended="vista_previa">${opsNumber('base','Importe estimado (USD)',100,0,100000,.01)}
      ${opsNumber('percent','Comisión a comparar (%)',policy.commission_pct,0,100,.01)}${marketButton('Calcular','secondary')}</form><p id="ops-preview" role="status"></p>
      ${admin ? opsForm('cupon',marketField('Código',marketInput('title','required pattern="[A-Z0-9\\-]{3,24}"'))+
        opsNumber('amount','Descuento (%)',10,1,70,.01),'Crear cupón') : ''}</section>
    <section class="panel market-card"><h2>Zonas de cobertura</h2><ul class="market-items">${zones.map(zone=>`<li>${esc(zone.name)}
      ${admin ? opsForm('zona',marketInput('id','type="hidden"',zone.id)+marketInput('active','type="hidden"',!zone.active),zone.active?'Desactivar':'Activar') : ''}</li>`).join('')}</ul>
      ${admin ? opsForm('zona',marketField('Identificador',marketInput('id','required pattern="[a-z0-9\\-]+"'))+
        marketField('Nombre del sector',marketInput('name','required maxlength="120"'))+opsNumber('lat','Latitud',-.22,-90,90,.0001)+
        opsNumber('lng','Longitud',-78.51,-180,180,.0001),'Agregar sector') : ''}</section></div>`;
}

async function exportMarketOrders() {
  const headings=['Referencia','Estado','Modalidad','Sector','Importe estimado','Comisión estimada','Creación'];
  const csv=value=>`"${String(value ?? '').replace(/^[=+@\-\t\r]/,"'$&").replaceAll('"','""')}"`;
  const content=[headings.map(csv).join(',')];
  for (let pageIndex=0;;pageIndex++) {
    const page=await rpc('market_queue',{p_filters:{},p_page:pageIndex});
    for (const row of page.items) content.push([row.ref,marketLabel(row.flow_status || row.status),row.request_mode,row.zone_id,row.total_amount,row.platform_fee_amount,row.created_at].map(csv).join(','));
    if ((pageIndex+1)*24>=page.total) break;
  }
  const url=URL.createObjectURL(new Blob([content.join('\r\n')],{type:'text/csv;charset=utf-8'}));
  const link=document.createElement('a'); link.download='pedidos-a-punto.csv'; link.href=url; link.click();
  setTimeout(()=>URL.revokeObjectURL(url),1000);
}

async function drawOpsExtension(container,page,account,metrics) {
  const admin=account.role==='admin';
  const pane=document.createElement('div');
  pane.innerHTML='<p class="note" role="status">Cargando…</p>';
  container.replaceChildren(pane);
  try {
    const content=page==='reports' ? opsReport(metrics) : page==='support' ? await opsSupport(admin)
      : page==='applications' ? (admin ? await opsApplications() : '<p>Acceso restringido.</p>') : await opsPolicies(admin);
    if (!pane.isConnected) return;
    pane.innerHTML=`<p class="note" role="status" data-extended-note></p>${content}`;
  } catch (error) { pane.textContent=error.message; return; }
  const notice=pane.querySelector('[data-extended-note]');
  pane.addEventListener('submit',async event=>{
    const form=event.target;
    if (!form.dataset.extended) return;
    event.preventDefault();
    const op=form.dataset.extended, button=form.querySelector('button'); button.disabled=true;
    const values=Object.fromEntries(new FormData(form));
    try {
      if (op==='vista_previa') {
        const fee=Math.round(Number(values.base)*Number(values.percent))/100;
        pane.querySelector('#ops-preview').textContent=`Comisión estimada ${usd(fee)} · Neto estimado ${usd(Number(values.base)-fee)}`;
        return;
      }
      if (op==='zona') {
        const mutation=values.name ? sb.from('service_zones').insert({id:values.id,name:values.name,lat:Number(values.lat),lng:Number(values.lng)}) :
          sb.from('service_zones').update({active:values.active==='true'}).eq('id',values.id);
        await marketRows(mutation);
      } else if (op==='review_application') {
        await rpc('market_review_application',{ p_application_id:form.dataset.entry,p_state:values.state,p_note:values.detail || null });
      } else await marketAction(op,null,{entry_id:form.dataset.entry,...values,amount:values.amount ? Number(values.amount):undefined,data:values});
      if (pane.isConnected) await drawOpsExtension(container,page,account,metrics);
    } catch (error) { notice.textContent=error.message; }
    finally { button.disabled=false; }
  });
  pane.addEventListener('click',async event=>{
    const button=event.target.closest('button');
    if (!button) return;
    try {
      if (Object.hasOwn(button.dataset,'export')) await exportMarketOrders();
      if (button.dataset.opsFile) {
        const { data,error }=await sb.storage.from('market-media').createSignedUrl(button.dataset.opsFile,60);
        if (error) throw new Error('Archivo no disponible.');
        const link=document.createElement('a'); link.href=data.signedUrl; link.target='_blank'; link.rel='noopener noreferrer'; link.click();
      }
    } catch (error) { notice.textContent=error.message; }
  });
}
