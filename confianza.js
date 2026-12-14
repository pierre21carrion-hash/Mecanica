'use strict';

const trustStatus = document.querySelector('#estado-condiciones');
const phone = window.A_PUNTO_CONFIG?.SUPPORT_WHATSAPP;

if (/^593(?:[2-7]\d{7}|9\d{8})$/.test(phone ?? '')) {
  const link = document.querySelector('#condiciones-whatsapp');
  link.href = `https://wa.me/${phone}?text=${encodeURIComponent('Hola, necesito información sobre las condiciones del servicio de A Punto.')}`;
  link.hidden = false;
  document.querySelector('#condiciones-sin-whatsapp').hidden = true;
}

async function showTrustContent() {
  const response = await fetch('/confianza.json');
  if (!response.ok) throw new Error('trust_content_unavailable');
  const content = await response.json();
  const fields = [...document.querySelectorAll('[data-copy]')];
  let pending = false;
  for (const field of fields) {
    const value = content[field.dataset.copy];
    if (typeof value === 'string' && value.trim()) field.textContent = value.trim();
    else pending = true;
  }
  trustStatus.textContent = pending ? 'Algunas condiciones del piloto todavía están pendientes de publicación.' : '';
}

showTrustContent().catch(() => {
  trustStatus.textContent = 'Por ahora no pudimos cargar las condiciones del servicio.';
});
