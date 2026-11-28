'use strict';

const MARKET_STATES = {
  ...ST, solicitado: 'Solicitado', buscando_profesional: 'Buscando profesional', propuestas_recibidas: 'Propuestas recibidas',
  asignado: 'Asignado', aceptado: 'Aceptado', en_sitio: 'En sitio', en_progreso: 'En progreso',
  pendiente_aprobacion_extras: 'Pendiente de aprobación de extras', calificado: 'Calificado', expirado: 'Expirado',
  rechazado: 'Rechazado', en_disputa: 'En disputa', pendiente: 'Pendiente', aprobado: 'Aprobado',
  resuelto: 'Resuelto', publicado: 'Publicado', oculto: 'Oculto', leido: 'Leído',
};
const marketLabel = value => MARKET_STATES[value] ?? value ?? '—';
const marketBadge = value => `<span class="badge">${esc(marketLabel(value))}</span>`;
const marketField = (label, control) => `<label class="field"><span>${esc(label)}</span>${control}</label>`;
const marketInput = (name, attrs = '', value = '') => `<input name="${esc(name)}" value="${esc(value)}" ${attrs}>`;
const marketOptions = (items, selected = '') => items.map(([key,label]) =>
  `<option value="${esc(key)}" ${key === selected ? 'selected' : ''}>${esc(label)}</option>`).join('');
const marketSelect = (name, options, selected = '', attrs = '') => `<select name="${esc(name)}" ${attrs}>${marketOptions(options,selected)}</select>`;
const marketNote = (name = 'detail', max = 1500) => `<textarea name="${esc(name)}" maxlength="${max}" rows="3"></textarea>`;
const marketButton = (label, type = 'primary') => `<button class="btn ${type}" type="submit">${esc(label)}</button>`;

async function marketRows(query) {
  const { data,error } = await query;
  if (error) throw appError(error.message);
  return data;
}

const marketAction = (action,key,payload,requestId=crypto.randomUUID()) => rpc('market_action', {
  p_action: action, p_key: key || null, p_payload: payload, p_request_id: requestId,
});

async function uploadMarketMedia(file, actor, orderId, kind) {
  const extension = { 'image/jpeg':'jpg','image/png':'png','image/webp':'webp','application/pdf':'pdf' }[file.type];
  if (!extension || file.size>5*1024*1024 || (kind!=='documento' && extension==='pdf')) {
    throw new Error('Elige un archivo permitido de hasta 5 MB.');
  }
  const path=`${actor}/${orderId || kind}/${crypto.randomUUID()}.${extension}`;
  const { error }=await sb.storage.from('market-media').upload(path,file);
  if (error) throw new Error('No pudimos adjuntar el archivo.');
  return path;
}

function marketTimeline(items) {
  return items.length ? `<ol class="market-timeline">${items.map(item => `<li><strong>${esc(marketLabel(item.title ?? item.state))}</strong>
    <small>${esc(fdate(item.created_at ?? item.at))}</small>${item.detail ? `<p>${esc(item.detail)}</p>` : ''}</li>`).join('')}</ol>` :
    '<p class="note">El historial se actualizará cuando cambie el pedido.</p>';
}
