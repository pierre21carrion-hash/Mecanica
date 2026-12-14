# Estado del piloto A Punto

## Fase 2

La rama `fase-2-buscador` parte de `16cbb31`. La búsqueda y sus sugerencias siguen disponibles durante una caída del catálogo. Las cinco categorías se muestran como temas para consultar. Solo los servicios aprobados en la configuración presentan precio y contratación en la interfaz. Cuando falta un servicio concreto, la portada puede mostrar alternativas claramente identificadas.

Pruebas reproducibles con `npm test`, `npm run build` y `node tests/browser-smoke.mjs`. La última requiere Playwright y Edge, o un canal instalado mediante `BROWSER_CHANNEL`. El smoke test simula Supabase por defecto.

Verificado en Edge a 360 px con lecturas del catálogo real: 24 consultas en las variantes con y sin tildes, enlaces compartidos, sugerencias, navegación, preguntas frecuentes y sin desbordamiento horizontal. La prueba simuló una caída del catálogo y verificó que Buscar conserva el texto. Se verificó el HTTP 404 local y la construcción de un enlace de WhatsApp con un número de prueba.

Pendiente de validación en una vista previa autorizada: WhatsApp oficial, disponibilidad y precios, configuración de Supabase, integración de la página 404 con Vercel y los flujos completos del pedido. La Fase 3 cubre los tres pedidos sin cuenta, seguimiento y WhatsApp. La Fase 4 cubre postulación, cuentas y panel. La Fase 5 cubre confianza, documentación y verificación integral.

**Estado de lanzamiento:** pendiente. La búsqueda local no acredita que el piloto esté listo para clientes reales.
