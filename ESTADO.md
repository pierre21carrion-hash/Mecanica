# Estado del piloto A Punto

## Fase 4

El registro, el ingreso y la recuperación usan Supabase Auth. La pantalla de recuperación conserva su sesión en memoria y pide confirmar la contraseña. El cliente ve sus pedidos y el profesional sus trabajos asignados. Las postulaciones nuevas se reciben desde `/postular.html`, con cuenta opcional. Cuando se envían desde una cuenta, el titular puede ver su estado en Mi espacio.

La bandeja de Postulaciones de Operaciones permite a un administrador revisar los datos y registrar su decisión. Aprobar la revisión no cambia el rol ni publica un perfil. Se conservan las pantallas de solicitudes, profesionales, precios, zonas, soporte y reclamos.

Permisos probados en PostgreSQL local: titular y administrador en postulaciones, bloqueo a otros clientes y a staff, rechazo de escritura directa, revisión auditada, aislamiento de pedidos por dueño y asignación, y acceso privado a documentos y fotos. El navegador usa un servidor simulado para Auth. La entrega real del correo, las redirecciones alojadas y Realtime siguen pendientes de verificación.

## Fase 3

Urgencia, agenda y cotización aceptan contacto sin cuenta. La agenda reserva un cupo real y revalida el importe al confirmar. La cotización exige descripción y foto; el cliente ve «Precio por confirmar» mientras operaciones revisa. La foto y el pedido se guardan en la misma transacción, y repetir el envío con el mismo ID conserva la referencia. Al fallar el catálogo, el formulario de ayuda conserva lo que se escribió y prepara el texto para WhatsApp.

El seguimiento requiere referencia más clave privada, y muestra fecha, profesional cuando se asigna, importe inicial y total cuando aplican. La foto enviada, el contacto y la dirección quedan fuera de la respuesta. El acceso a la foto se limita a operaciones. Las decisiones sobre asignación, precio de la cotización y garantía siguen a cargo de A Punto.

Verificación local con PostgreSQL 16 aislado y esquemas mínimos de Supabase. Se aplicaron las migraciones, se probaron las reglas de pedidos, fotos, rechazo de claves incorrectas y acceso por rol. El navegador usa Auth y Realtime simulados. Queda pendiente verificar Supabase alojado, disponibilidad de profesionales y el número oficial de WhatsApp. Fase 4 sigue pendiente.

## Fase 2

La rama `fase-2-buscador` parte de `16cbb31`. La búsqueda y sus sugerencias siguen disponibles durante una caída del catálogo. Las cinco categorías se muestran como temas para consultar. Solo los servicios aprobados en la configuración presentan precio y contratación en la interfaz. Cuando falta un servicio concreto, la portada puede mostrar alternativas claramente identificadas.

Pruebas reproducibles con `npm test`, `npm run build` y `node tests/browser-smoke.mjs`. La última requiere Playwright y Edge, o un canal instalado mediante `BROWSER_CHANNEL`. El smoke test simula Supabase por defecto.

Verificado en Edge a 360 px con lecturas del catálogo real: 24 consultas en las variantes con y sin tildes, enlaces compartidos, sugerencias, navegación, preguntas frecuentes y sin desbordamiento horizontal. La prueba simuló una caída del catálogo y verificó que Buscar conserva el texto. Se verificó el HTTP 404 local y la construcción de un enlace de WhatsApp con un número de prueba.

Pendiente de validación en una vista previa autorizada: WhatsApp oficial, disponibilidad y precios, configuración de Supabase, integración de la página 404 con Vercel y los flujos completos del pedido. La Fase 3 cubre los tres pedidos sin cuenta, seguimiento y WhatsApp. La Fase 4 cubre postulación, cuentas y panel. La Fase 5 cubre confianza, documentación y verificación integral.

**Estado de lanzamiento:** pendiente. La búsqueda local no acredita que el piloto esté listo para clientes reales.
