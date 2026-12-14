'use strict';

const phone = window.A_PUNTO_CONFIG?.SUPPORT_WHATSAPP;
if (/^593(?:[2-7]\d{7}|9\d{8})$/.test(phone ?? '')) {
  const link = document.querySelector('#help');
  link.href = `https://wa.me/${phone}?text=${encodeURIComponent('Hola, necesito ayuda con A Punto.')}`;
  link.hidden = false;
  document.querySelector('#no-help').hidden = true;
}
