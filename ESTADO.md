# Estado del piloto A Punto

## Fichas del catálogo y del equipo

Cada servicio activo tiene una ficha propia con alcance editable y profesionales vinculados a ese servicio. Operaciones puede editar alcance. Administradores pueden guardar y publicar biografía, foto por URL HTTPS, experiencia, referencias autorizadas, sectores y servicios de cada profesional. El puntaje se calcula con reseñas publicadas de trabajos pagados. [Guía de fichas](README.md#fichas-de-servicios-y-profesionales).

Se comprobó el recorrido móvil de la ficha del servicio a la del profesional y el guardado de campos en el panel. La base local y la de vista previa aprobaron las pruebas de visibilidad, edición por rol, asignación por servicio y cálculo de la calificación.

## Agenda interna

Operaciones puede consultar siete días de citas, filtrar por profesional y abrir el pedido desde la agenda. Desde Solicitudes puede asignar a un profesional con cuenta y programar o mover la visita. El horario guardado aparece en el seguimiento del invitado y en la agenda del profesional. La base rechaza cruces y ediciones con datos desactualizados.

Las pruebas locales comprobaron el permiso de operaciones, el rechazo a un cliente al intentar programar, la visibilidad del profesional asignado y del invitado con clave, y el panel móvil con WhatsApp vacío.

## Correcciones posteriores a la Fase 5

- La bandeja de profesionales muestra trabajos asignados y ofertas de urgencia dirigidas a la cuenta. Se cerró el listado general de cotizaciones y la acción de ofertar desde él. Las propuestas históricas siguen disponibles para su titular.
- Un profesional asignado puede proponer un extra con foto, motivo y precio mientras el trabajo está en progreso. El invitado abre la foto y toma la decisión con su referencia y clave privada. El total solo cambia con la aceptación y los reintentos no duplican el extra.
- La base local aprobó [las pruebas de aislamiento y decisión](supabase/tests/guest_extras.sql). Producción sigue en el despliegue anterior. El Supabase conectado es A Punto · Demostración y no registra las migraciones de pedidos de invitado ni de postulaciones. En Vercel aún no están configurados `PILOT_SERVICE_IDS` ni `SUPPORT_WHATSAPP`. Activar esta rama con esa configuración dejaría la contratación sin servicios habilitados.

## Fase 5 — resultado del 14 de diciembre de 2026

**Veredicto: no listo para una prueba con clientes reales.** La revisión local cubrió los 14 criterios. Trece pasaron dentro del alcance local. El criterio 10 quedó parcial. El despliegue de prueba y los datos operativos siguen sin comprobarse.

| # | Criterio | Resultado y evidencia |
| --- | --- | --- |
| 1 | Compilación, arranque y pruebas | Pasó. Compilación, servidor local y 12 pruebas de Node. |
| 2 | Búsqueda por problema, con y sin tildes | Pasó. 24 consultas en ambas variantes contra el catálogo sembrado en PostgreSQL. Ducha eléctrica, televisor y cortinas muestran alternativas identificadas, sin afirmar disponibilidad. |
| 3 | Botones principales con acción o explicación | Pasó en Edge. Buscar funciona durante una caída. Servicios, agenda, urgencia, cotización, seguimiento, cuenta y postulación tienen destino o un estado explicado. |
| 4 | Urgencia y salida cuando falla el catálogo | Pasó. Edge creó el pedido en PostgreSQL. En la prueba sin conexión conservó los campos y generó un enlace de WhatsApp con configuración de prueba. |
| 5 | Agenda hasta resumen y confirmación | Pasó en Edge y PostgreSQL. Seleccionó hora, revisó importe y confirmó sin cuenta. |
| 6 | Cotización con foto y validación | Pasó. Se rechazó una cotización sin foto y una carga no JPEG en SQL. Edge guardó la foto y el pedido en PostgreSQL. |
| 7 | Seguimiento con clave correcta e incorrecta | Pasó en Edge y PostgreSQL. Una clave de otro pedido y una clave aleatoria no devolvieron datos. |
| 8 | Postulación queda pendiente | Pasó. Se recorrió el formulario en Edge con respuestas simuladas y se verificaron por separado el registro, la deduplicación y el estado pendiente en PostgreSQL. |
| 9 | Un cliente no lee pedidos ajenos | Pasó bajo los roles reales de PostgreSQL. |
| 10 | Profesional no ve trabajos sin asignar | Parcial al cerrar la Fase 5. La corrección posterior pasó localmente y conserva solo las ofertas de emergencia dirigidas. |
| 11 | Extras pendientes o rechazados quedan fuera del total | Pasó en PostgreSQL. El pedido mantuvo USD 22,50 con el extra pendiente y rechazado. Subió a USD 32,50 tras aceptar un extra de prueba de USD 10,00. |
| 12 | 404 en español con salidas a inicio y WhatsApp | Pasó localmente con estado HTTP 404 y número de prueba. En Vercel y con número oficial, no comprobado. |
| 13 | Vista móvil sin desbordamiento y menú navegable | Pasó en Edge a 360 y 390 px, con navegación, preguntas frecuentes y flujos principales. iPhone y Android físicos no comprobados. |
| 14 | Código y build público sin secretos o ejemplos presentados como reales | Pasó la revisión por patrones del código versionable y `dist`. El build de verificación excluye la demo y usa configuración local aislada. Los datos de una base alojada no se auditaron. |

La compilación no activó una vista previa. Las pruebas SQL usaron PostgreSQL 16 aislado con esquemas mínimos de Supabase. Edge usó ese PostgreSQL para pedidos y seguimiento, y respuestas simuladas para cuentas, Realtime y la interfaz de postulaciones. [Pruebas de roles y acceso](supabase/tests/marketplace.sql) · [Recorrido de navegador](tests/browser-smoke.mjs)

### Bloqueos antes de abrir el piloto

- Confirmar servicios autorizados, precios, profesionales, cobertura y horarios. Publicar el responsable y las condiciones aprobadas de garantía, cancelación, reclamos, privacidad y términos. Completar [confianza.json](confianza.json) y la [configuración de Preview](README.md).
- Probar correo, recuperación, 404 y agenda en una vista previa autorizada y repetir el recorrido desde un teléfono real. WhatsApp es un complemento opcional.

La cola de operaciones, el enlace de WhatsApp, la clasificación por palabras clave y el historial de actividad ya tienen soporte en el código. El envío automático de mensajes, recordatorios y solicitudes de reseña queda pendiente de integración y verificación.

## Fase 4

El registro, el ingreso y la recuperación usan Supabase Auth. La pantalla de recuperación conserva su sesión en memoria y pide confirmar la contraseña. El cliente ve sus pedidos y el profesional sus trabajos asignados. Las postulaciones nuevas se reciben desde `/postular.html`, con cuenta opcional. Cuando se envían desde una cuenta, el titular puede ver su estado en Mi espacio.

La bandeja de Postulaciones de Operaciones permite a un administrador revisar los datos y registrar su decisión. Aprobar la revisión no cambia el rol ni publica un perfil. Se conservan las pantallas de solicitudes, profesionales, precios, zonas, soporte y reclamos.

Permisos probados en PostgreSQL local: titular y administrador en postulaciones, bloqueo a otros clientes y a staff, rechazo de escritura directa, revisión auditada, aislamiento de pedidos por dueño y asignación, y acceso privado a documentos y fotos. El navegador usa un servidor simulado para Auth. La entrega real del correo, las redirecciones alojadas y Realtime siguen pendientes de verificación.

## Fase 3

Urgencia, agenda y cotización aceptan contacto sin cuenta. La agenda reserva un cupo real y revalida el importe al confirmar. La cotización exige descripción y foto; el cliente ve «Precio por confirmar» mientras operaciones revisa. La foto y el pedido se guardan en la misma transacción, y repetir el envío con el mismo ID conserva la referencia. Al fallar el catálogo, el formulario de ayuda conserva lo que se escribió y prepara el texto para WhatsApp.

El seguimiento requiere referencia más clave privada, y muestra fecha, profesional cuando se asigna, importe inicial y total cuando aplican. La foto enviada, el contacto y la dirección quedan fuera de la respuesta. El acceso a la foto se limita a operaciones. Las decisiones sobre asignación, precio de la cotización y garantía siguen a cargo de A Punto.

Verificación local con PostgreSQL 16 aislado y esquemas mínimos de Supabase. Se aplicaron las migraciones y se probaron las reglas de pedidos, fotos, rechazo de claves incorrectas y acceso por rol. El navegador usa Auth y Realtime simulados.

## Fase 2

La rama `fase-2-buscador` parte de `16cbb31`. La búsqueda y sus sugerencias siguen disponibles durante una caída del catálogo. Las cinco categorías se muestran como temas para consultar. Solo los servicios aprobados en la configuración presentan precio y contratación en la interfaz. Cuando falta un servicio concreto, la portada puede mostrar alternativas claramente identificadas.

Pruebas reproducibles con `npm test`, `npm run build` y `node tests/browser-smoke.mjs`. La última requiere Playwright y Edge, o un canal instalado mediante `BROWSER_CHANNEL`. El smoke test simula Supabase por defecto.

Verificado en Edge a 360 px con lecturas del catálogo real: 24 consultas en las variantes con y sin tildes, enlaces compartidos, sugerencias, navegación, preguntas frecuentes y sin desbordamiento horizontal. La prueba simuló una caída del catálogo y verificó que Buscar conserva el texto. Se verificó el HTTP 404 local y la construcción de un enlace de WhatsApp con un número de prueba.
