'use strict';

const applicationForm = $('#apply-form');
const applicationStatus = $('#apply-status');

function applicationHelp() {
  $('#apply-help').innerHTML = supportContact('Hola, necesito ayuda para postular como profesional en A Punto.');
}

async function startApplication() {
  if (!await ready) {
    applicationStatus.textContent = 'Por ahora no podemos recibir postulaciones en línea.';
    applicationHelp();
    return;
  }
  const [categories, zones] = await Promise.all([
    sb.from('categories').select('id,name').eq('active',true).order('name'),
    sb.from('service_zones').select('id,name').eq('active',true).order('name'),
  ]);
  if (categories.error || zones.error || !categories.data?.length || !zones.data?.length) {
    applicationStatus.textContent = 'Por ahora no podemos consultar oficios y sectores.';
    applicationHelp();
    return;
  }
  for (const entry of categories.data) applicationForm.elements.category_id.add(new Option(entry.name,entry.id));
  for (const entry of zones.data) applicationForm.elements.zone_id.add(new Option(entry.name,entry.id));
  applicationStatus.textContent = '';
  applicationForm.hidden = false;
}

applicationForm.addEventListener('submit', async event => {
  event.preventDefault();
  const payload = Object.fromEntries(new FormData(applicationForm));
  payload.accepted_rules = applicationForm.elements.accepted_rules.checked;
  payload.whatsapp = wa(payload.whatsapp);
  if (!/^5939[0-9]{8}$/.test(payload.whatsapp)) {
    applicationStatus.textContent = 'Escribe un número móvil ecuatoriano para contactarte por WhatsApp.';
    applicationForm.elements.whatsapp.focus();
    return;
  }
  const button = applicationForm.querySelector('[type="submit"]');
  button.disabled = true;
  applicationStatus.textContent = 'Enviando tu postulación…';
  try {
    const result = await rpc('market_apply_professional',{p_details:payload});
    if (result?.received !== true) throw appError('service_unavailable');
    applicationForm.reset();
    applicationForm.hidden = true;
    applicationStatus.textContent = 'Recibimos tu envío. Si tu postulación sigue pendiente, el equipo la revisará y se comunicará contigo.';
    applicationStatus.tabIndex = -1;
    applicationStatus.focus();
  } catch (error) {
    applicationStatus.textContent = error.code === 'validation_failed'
      ? 'Revisa los campos de la postulación y vuelve a enviar.'
      : 'Por ahora no pudimos enviar tu postulación. Tus datos siguen en este formulario.';
    applicationHelp();
  } finally {
    button.disabled = false;
  }
});

startApplication().catch(() => {
  applicationStatus.textContent = 'Por ahora no podemos recibir postulaciones en línea.';
  applicationHelp();
});
