// Los valores públicos se generan desde el entorno al compilar el sitio.
const CONFIG = Object.freeze({
  URL: '',
  KEY: '',
  SUPPORT_WHATSAPP: '',
  DEFAULT_COMMISSION_PERCENT: 18,
  ...window.A_PUNTO_CONFIG,
});
