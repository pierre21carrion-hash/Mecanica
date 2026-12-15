# A Punto · Servicios a domicilio en Quito

Para revisar el piloto, instala Node.js 24, ejecuta `npm ci` y después `npm run dev`. La portada, la búsqueda y la página 404 abren en `http://127.0.0.1:3000` incluso sin Supabase. El estado y las 14 comprobaciones están en [ESTADO.md](ESTADO.md).

### Completar la información del piloto

- Edita [confianza.json](confianza.json) y vuelve a compilar. La ruta `/confianza.html` muestra el texto de cada campo. Un valor `null` deja visible el estado pendiente en español. El archivo es público y solo debe contener información autorizada para publicación.
- Completa con datos confirmados quién responde por A Punto, RUC, domicilio, cobertura, horario, condiciones y plazo de la garantía, cancelación y reprogramación, atención de reclamos, términos y aviso de privacidad. Revisa el alcance, los destinatarios y la retención de datos con el responsable antes de aceptar clientes. [Protección de datos personales en Ecuador](https://www.registrospublicos.gob.ec/marco-legal-protege-tus-datos/) · [Ley Orgánica de Defensa del Consumidor](https://www.produccion.gob.ec/wp-content/uploads/2025/03/LEY-ORGANICA-DE-DEFENSA-DEL-CONSUMIDOR_2022_02_11.pdf)
- Configura `PILOT_SERVICE_IDS` con los servicios revisados. Compara esos IDs con las filas activas, sus precios y la disponibilidad de profesionales verificados. `SUPPORT_WHATSAPP` habilita un enlace opcional de atención.
- Repite las pruebas en una vista previa autorizada. Comprueba correo de alta y recuperación, la agenda, el seguimiento y el 404 desde Vercel.

### Configuración de la vista previa del piloto

1. En un Supabase de pruebas activo, verifica las migraciones y habilita el Data API para `public`. Mantén `market_private` fuera de los esquemas expuestos.
2. En Authentication → URL Configuration, añade la URL de prueba y su ruta `/restablecer.html` a las redirecciones permitidas.
3. En Vercel → proyecto de pruebas → Settings → Environment Variables, selecciona **Preview**. Define `SUPABASE_URL` y `SUPABASE_ANON_KEY` del Supabase de pruebas. Usa la clave pública Publishable o anon. Si quieres mostrar el enlace de apoyo por WhatsApp, define `SUPPORT_WHATSAPP` con el número en formato `593`. Usa `.env.local` para la configuración equivalente en tu equipo.
4. Define en `PILOT_SERVICE_IDS` los IDs de servicios con persona disponible, zona y precio revisados, separados por comas. Vacío muestra servicios reconocidos para consulta y reserva su contratación en la interfaz. Esta variable es pública y controla la presentación del catálogo.
5. Con aprobación de Pierre, despliega la rama de trabajo como Preview. Comprueba allí el arranque, las rutas desconocidas y los flujos con cuentas y pedidos de prueba con `SUPPORT_WHATSAPP` vacío.

Marketplace de oficios y servicios profesionales a domicilio en el Distrito Metropolitano de Quito. Evoluciona el prototipo Auto Asistencia e incluye reserva directa, propuestas comparables, emergencias, visitas técnicas y proyectos. El catálogo inicial reúne 41 oficios y 169 servicios de vehículos, hogar, construcción, técnicos especializados, tecnología y consultoría.

**Pagos: fuera del alcance de esta fase**. Los importes, comisiones y ganancias son estimaciones. Operaciones mantiene las banderas de cobro interno/manual y el cliente coordina el pago con el profesional.

## Arquitectura y accesos

### Fichas de servicios y profesionales

- Desde **Operaciones → Servicios**, edita **Qué se puede hacer** y **Qué queda fuera** con una tarea por línea. Cada servicio activo tiene una ficha compartible en `/?detalle=ID`.
- En **Operaciones → Profesionales**, carga la biografía, años de experiencia, referencias autorizadas y el enlace HTTPS directo de la foto. Elige los servicios concretos y los sectores. Guarda como borrador o marca **Publicar ficha**. El enlace `/?perfil=UUID` abre la página pública.
- El directorio de cada servicio muestra los profesionales publicados que lo tienen seleccionado y cumplen el requisito de acreditación del servicio. El puntaje sale de reseñas publicadas de trabajos pagados. Los datos de contacto y cuenta se quedan en operaciones.
- Aplica `20261214221000_catalog_profiles.sql` antes de servir estas fichas. Ejecuta `supabase/tests/catalog_profiles.sql` en la base de pruebas. Para volver atrás, sirve la versión anterior de la web y conserva los campos de fichas. Si además debes restaurar el directorio anterior, recupera la definición de `market_private.public_directory(text,text,uuid)` de la migración `20261127000003_operaciones_marketplace.sql` en una nueva migración.

### Catálogo de muestra y borrado de fichas

Aplica `20261214223000_example_worker_profiles.sql` en la base que corresponda. Para local o Preview, ejecuta [supabase/catalog-examples.sql](supabase/catalog-examples.sql) únicamente en una base aislada y define `A_PUNTO_CATALOG_EXAMPLES=1`. La vista tiene cinco servicios por categoría y 25 trabajadores ficticios vinculados. Las reservas de muestra están cerradas y se muestran iniciales para los perfiles sin foto. Para regresar al catálogo operativo, quita la variable y vuelve a desplegar.

En **Operaciones → Profesionales → Borrar todas las fichas**, solo una cuenta administradora puede escribir **BORRAR FICHAS** para confirmar. La acción elimina los trabajadores ficticios y vacía y retira las fichas públicas operativas, incluidos los enlaces a fotos, biografías y referencias. Conserva los registros internos, las cuentas, los pedidos y los archivos de origen. La base registra la identidad de quien borró las fichas y los totales afectados. Los ejemplos pueden volver a cargarse con el archivo de muestra. Las fichas reales se recuperan desde un respaldo o se vuelven a cargar a mano. La prueba `supabase/tests/example_worker_profiles.sql` revierte sus cambios al terminar.

HTML, CSS y JavaScript sirven el catálogo, el espacio de cuenta y operaciones. Node.js empaqueta el sitio para Vercel. `/api/orders` conserva el contrato de creación y delega precios, descuentos, permisos y reservas a PostgreSQL. Supabase Auth identifica la cuenta. RLS controla filas y archivos. Realtime notifica cambios en pedidos y actividad.

La portada pública adapta la estructura visual de [Autofix, de codewithsadee](https://github.com/codewithsadee/autofix/tree/5e3d48052a9298d1664bea02e9f129e7fa77b9d6), con los textos, la fotografía y los flujos de A Punto.

| Rol | Pantalla y alcance |
| --- | --- |
| Invitado | `/` para buscar, consultar perfiles y pedir una emergencia. El seguimiento requiere referencia y clave privada. |
| Cliente | `/workspace.html` para pedidos propios, propuestas, chat, extras, reseñas, soporte y datos guardados. |
| Profesional | `/workspace.html` para solicitudes de su oficio, agenda, tarifas, portafolio, equipos e importes estimados. |
| Staff | `/admin.html` para cola, asignaciones, estados internos, indicadores, soporte y moderación. |
| Admin | `/admin.html` con catálogo, verificación, zonas, políticas, cupones y liquidación interna, además de las funciones de staff. |

[`market_activity`](supabase/migrations/20261127000003_operaciones_marketplace.sql) agrupa actividades por tipo, titular, destinatario y pedido. Las acciones pasan por `market_action`, que valida el rol, el pedido, el estado y la clave de idempotencia. Los archivos se guardan en el bucket privado `market-media`. Las fotos publicadas del portafolio pueden abrirse con enlaces temporales, y los documentos de verificación requieren acceso del titular o de operaciones.

## Arranque local con Supabase

1. Instala Node.js 24, la CLI de Supabase y un motor de contenedores compatible con Docker. Desde esta carpeta, ejecuta:

   ```sh
   npm ci
   supabase init
   ```

   Ejecuta `supabase init` solo si aún no existe `supabase/config.jsonc` o `supabase/config.toml`. En la sección `auth` del archivo generado, configura `site_url` como `http://127.0.0.1:3000` y añade a `additional_redirect_urls` tanto `http://127.0.0.1:3000/` como `http://127.0.0.1:3000/restablecer.html`.

2. Arranca Supabase y consulta la configuración local:

   ```sh
   supabase start
   supabase status
   cp .env.example .env.local
   ```

   El arranque aplica las migraciones de `supabase/migrations/` en una base local nueva. Copia la URL del API y la clave **Publishable** (o **anon** en una versión anterior) a `SUPABASE_URL` y `SUPABASE_ANON_KEY` en `.env.local`. Opcionalmente configura `SUPPORT_WHATSAPP` con tu número ecuatoriano, incluido `593`. La clave de servicio no se usa.

3. Inicia el sitio y abre [A Punto en local](http://127.0.0.1:3000).

   ```sh
   npm run dev
   ```

4. Prueba urgencia, agenda y cotización con foto como invitado. Conserva la referencia y la clave privada. Para agendar necesitas al menos un proveedor de prueba elegible con un horario libre. Para cotizar debes habilitar un servicio con modalidad `cotizacion`. Si quieres probar la confirmación de correo de una cuenta, usa la bandeja de prueba Mailpit que muestra `supabase status`.

5. Crea una cuenta distinta para operar. En el SQL Editor de Supabase Studio, reemplaza el correo y ejecuta:

   ```sql
   update public.profiles as p
   set role = 'admin'
   from auth.users as u
   where p.id = u.id and lower(u.email) = lower('cambia-este-correo@example.com');
   ```

   Comprueba que se actualizó una fila. Con esa cuenta abre [Operaciones](http://127.0.0.1:3000/admin.html). Usa `staff` en el mismo SQL para una cuenta que solo gestione pedidos. Para probar `provider`, asigna ese rol a otra cuenta y vincula su UUID desde la ficha del profesional.

## Supabase alojado y Vercel

### Base vacía

1. En un proyecto Supabase de pruebas, ejecuta [supabase.sql](supabase.sql) una vez desde SQL Editor. Contiene todas las migraciones, en orden. Como alternativa, con la CLI inicializada, enlaza el proyecto de pruebas y ejecuta `supabase db push` para registrar las migraciones. Elige un solo método. [Flujo oficial de migraciones](https://supabase.com/docs/guides/deployment/database-migrations).
2. Verifica que el Data API esté habilitado y exponga `public`. Conserva `market_private` fuera de las listas de esquemas expuestos y rutas de búsqueda adicionales. El SQL incluye permisos explícitos y añade `public.orders` a la publicación `supabase_realtime`.
3. En **Authentication → URL Configuration**, define como **Site URL** el dominio del sitio. Agrega URLs completas para la raíz y `/restablecer.html` de cada entorno autorizado. Para desarrollo con este proyecto, agrega `http://127.0.0.1:3000/` y `http://127.0.0.1:3000/restablecer.html`. Los pedidos de invitado usan la clave pública mediante la operación de pedidos. Mantén desactivado **Anonymous Sign-Ins** en Supabase Auth, ya que el flujo no crea usuarios anónimos.
4. En Vercel, selecciona **Other** y la carpeta raíz del proyecto. Define `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPPORT_WHATSAPP` y `DEFAULT_COMMISSION_PERCENT` por entorno. Apunta Preview a una base de pruebas. `vercel.json` construye y sirve `dist`, y monta `/api/orders` en Node.js. Para publicar desde el repositorio de GitHub, aplica los cambios a una rama de ese repositorio y despliega un Preview antes de promoverlo. [Configuración de compilación en Vercel](https://vercel.com/docs/builds/configure-a-build).
5. Crea la cuenta administradora con el SQL de arranque local. Si quieres personalizar el correo de recuperación, copia [email-restablecer.html](email-restablecer.html) en **Authentication → Emails → Reset Password**.

### Base existente de Auto Asistencia

1. Respalda la base y practica la actualización en una copia. Verifica filas y precios de `profiles`, `services` y `orders`, así como cualquier modificación de esquema hecha fuera de los SQL del repositorio.
2. Prepara el nuevo sitio en Preview con la copia de Supabase. Si ya tiene la versión marketplace de A Punto (`20261127000001`), aplica los SQL desde `20261127000002`, en orden. Si todavía tiene el esquema original o auditado de Auto Asistencia, aplica desde [20261127000001_marketplace.sql](supabase/migrations/20261127000001_marketplace.sql), en orden. `supabase/legacy/` conserva las migraciones históricas. Si usas la CLI, coteja `supabase migration list` contra las versiones y objetos realmente aplicados antes de empujar. [Reconciliar el historial de migraciones](https://supabase.com/docs/guides/deployment/database-migrations).
3. Verifica pedidos antiguos y nuevos en Preview. Para el corte en la base activa, pausa la recepción de pedidos durante la actualización. Aplica la migración y publica de inmediato la versión nueva. Las escrituras directas del sitio anterior pierden acceso al aplicar la migración.
4. Comprueba emergencias, citas y panel antes de reanudar pedidos. Si el corte falla, conserva las escrituras suspendidas y corrige hacia adelante. Una restauración a partir del respaldo requiere conciliar los pedidos que llegaran después del respaldo.

Se conservan referencias, contactos, estados, servicios y precio histórico. El panel muestra los importes históricos disponibles. Cuando falta la comisión, la operación puede registrar importes y profesional antes de autorizar un pago. Las citas antiguas sin profesional reservado bloquean su categoría durante 90 minutos mientras se asignan.

### Comisión global

El valor inicial en PostgreSQL es `18 %`. Para personalizarlo, define `DEFAULT_COMMISSION_PERCENT` en `.env.local`, ejecuta el comando y pega la sentencia que imprime en el SQL Editor del entorno correspondiente:

```sh
npm run -s commission:sql
```

En el sitio, `config.js` consume solo valores públicos generados en `dist/runtime-config.js`. Las solicitudes nuevas resuelven la comisión por servicio, categoría y valor global, en ese orden. Las asignaciones y ajustes conservan ese porcentaje. Las solicitudes del contrato anterior conservan su regla histórica de comisión por profesional. El panel **Políticas y comisiones** muestra y permite editar la tasa global.

## Demostración local

Con la pila local iniciada y las migraciones aplicadas, configura `A_PUNTO_DEMO=1` y la URL y clave pública **locales** en `.env.local`. Ejecuta `npm run demo:seed` seguido de `npm run dev`, y abre `/demo.html`. El seed consulta `supabase status`, crea cuentas de prueba con Supabase Auth y aplica `supabase/demo.sql` mediante `psql`. Repetirlo conserva las cuentas y los ejemplos. Se incluyen dos profesionales accesibles, cliente, staff, admin, 45 fichas de profesionales demo, reseñas y 15 pedidos con estados distintos. Las fichas usan iniciales como avatar. Las cuentas de muestra y el selector están pensados para Supabase local.

- **Comparar propuestas.** Selecciona Cliente, abre **Mi espacio** y el pedido `DEMO-003`. Elige una de las propuestas. Cambia a Profesional para continuar el trabajo asignado.
- **Aprobar materiales.** Abre `DEMO-009` como Cliente y aprueba o rechaza el extra. El importe y la comisión se recalculan en PostgreSQL.
- **Simular un despacho.** Selecciona Administrador, abre `DEMO-001` en el simulador y avanza hasta **En camino**. Mueve la posición y genera un mensaje. Consulta el mapa y el chat desde la cuenta Cliente.
- **Mostrar operaciones.** Abre `/admin.html` con Staff o Admin. El selector muestra roles reales de Supabase. El simulador solo admite cuentas admin registradas en el seed y pedidos de muestra.

## Reglas del prototipo

- **Precio.** Total equivale al importe base vigente, menos el cupón activo, más recargos y extras aceptados. La tarifa por hora cotiza la primera hora y la duración estimada define la reserva. La comisión se descuenta del total. Una cotización desactualizada pide revisar el importe vigente. Cada profesional puede fijar una tarifa base de reserva directa dentro del rango del servicio.
- **Citas.** Las reservas toman plazas por duración y profesional. La cuadrícula de inicio va de lunes a sábado, entre las 08:00 y las 17:00 de Quito, con cierre a las 18:30 y horizonte de 30 días. El horario semanal y los bloqueos del profesional reducen las plazas ofrecidas. Una recurrencia guarda la frecuencia y reserva la siguiente visita cuando el cliente confirma fecha y hora.
- **Emergencias.** El invitado registra nombre, teléfono y dirección. El GPS es opcional. La referencia y una clave aleatoria permiten consultar el estado y total sin mostrar la dirección ni el contacto. El servidor limita solicitudes nuevas por teléfono o cuenta en ventanas de 20 minutos.
- **Pagos.** Los estados son registros operativos. `staff` puede autorizar y `admin` puede registrar la liquidación y el reembolso. La liquidación requiere un pedido completado con profesional asignado. Los ajustes financieros y las reasignaciones se bloquean al autorizar el pago.
- **Acceso.** Clientes ven sus pedidos. Un profesional vinculado ve sus pedidos asignados y su ficha. `staff` y `admin` ven la cola de operaciones. Solo `admin` edita el catálogo y los profesionales. La gestión de roles se hace desde SQL con acceso de propietario.

## Máquina de estados y matching

`status` conserva los estados del prototipo anterior. `flow_status` guarda el estado detallado. La máquina se aplica al flujo de cliente y profesional, y la RPC anterior conserva las acciones de operaciones compatibles.

| Estado anterior | Estado detallado |
| --- | --- |
| `nuevo` | `solicitado`, `buscando_profesional`, `propuestas_recibidas` |
| `confirmado` | `asignado`, `aceptado` |
| `en_camino` | `en_camino` |
| `en_proceso` | `en_sitio`, `en_progreso`, `pendiente_aprobacion_extras` |
| `completado` | `completado`, `calificado` |
| `cancelado` | `cancelado`, `rechazado`, `expirado` |

`en_disputa` conserva el último estado operativo mientras se resuelve el caso. La selección de una propuesta cierra las demás. Una emergencia difunde por rondas ordenadas por disponibilidad, acreditación, sector y distancia o calificación. El primer profesional elegible que acepta gana la asignación en una transacción. La bandeja, el espacio del cliente y la consulta privada activan el avance de rondas al vencer una oferta. Si Supabase Cron está habilitado al migrar, `apunto_emergency_rounds` también procesa rondas cada minuto con las pantallas cerradas. Si lo habilitas después, registra el trabajo desde SQL Editor. [Configurar Supabase Cron](https://supabase.com/docs/guides/cron/quickstart)

```sql
select cron.schedule('apunto_emergency_rounds', '* * * * *', 'select market_private.advance_dispatch_rounds()');
```

## Verificación

```sh
npm test
npm run build
node scripts/sync-sql.mjs --check
node tests/check-public-secrets.mjs
```

Para ejecutar las pruebas de PostgreSQL en la base local de Supabase ya migrada, copia la URL local de base de datos que muestra `supabase status` y úsala en la terminal. Las pruebas revierten sus datos.

```sh
psql -X -v ON_ERROR_STOP=1 'postgresql://postgres:postgres@127.0.0.1:54322/postgres' -f supabase/tests/marketplace.sql
psql -X -v ON_ERROR_STOP=1 'postgresql://postgres:postgres@127.0.0.1:54322/postgres' -f supabase/tests/marketplace_workflows.sql
psql -X -v ON_ERROR_STOP=1 'postgresql://postgres:postgres@127.0.0.1:54322/postgres' -f supabase/tests/guest_intake.sql
```

La prueba de navegador se ejecuta con `node tests/browser-smoke.mjs` después de compilar, con Playwright disponible. `PLAYWRIGHT_MODULE` permite indicar un módulo instalado fuera del proyecto y `BROWSER_CHANNEL` selecciona el navegador (Edge por defecto). La prueba usa respuestas de Auth y Realtime simuladas. Para ejecutar los tres pedidos de invitado contra PostgreSQL, usa `APUNTO_BROWSER_PG=1` y apunta `PGHOST`, `PGPORT`, `PGDATABASE` y `PGUSER` a una base local desechable, migrada y con un profesional elegible de plomería. Este recorrido guarda pedidos y una foto de prueba. Nunca apuntes a producción.

`node tests/public-browser.mjs` arranca el servidor de desarrollo y prueba confianza, menú móvil, la salida de urgencia sin conexión y el HTTP 404. El número de WhatsApp de esta prueba se inyecta solo en el navegador. `node tests/check-public-secrets.mjs` revisa patrones conocidos de credenciales en archivos versionables y en `dist`.

### Migración de pedidos sin cuenta

La migración `20261214201936_guest_orders_with_photo.sql` habilita la nueva operación de pedido y una tabla privada para el horario, el importe inicial y una foto JPEG de hasta 256 KiB. El navegador reduce la foto antes de enviarla. Operaciones puede consultarla desde el detalle del pedido. La consulta por referencia y clave devuelve el estado y los importes permitidos. Para actualizar una base existente de pruebas, aplica la migración nueva en orden antes de probar el frontend nuevo.

Para volver atrás, revierte el frontend y utiliza la función anterior de pedidos. Deja la migración aplicada para conservar fotos, claves y pedidos que ya entraron. Si se requiere retirar la operación nueva, revoca su ejecución por separado tras reconciliar los pedidos. Eliminar la tabla borraría las fotos y no forma parte del rollback.

### Postulaciones y permisos

Aplica `20261214203439_professional_applications.sql` después de las migraciones anteriores en tu base de pruebas. Entra a `/postular.html` para enviar una postulación. Para asociarla a una cuenta, inicia sesión antes de enviarla. La bandeja **Postulaciones** de `/admin.html` requiere rol `admin`. La decisión de revisión queda registrada con fecha y revisor. El alta del perfil profesional se gestiona por separado después de verificar al postulante.

Ejecuta `psql -X -v ON_ERROR_STOP=1 '<URL de PostgreSQL local>' -f supabase/tests/professional_applications.sql` para comprobar acceso por rol, titular y estado de revisión. Ejecuta también `marketplace.sql`, `marketplace_workflows.sql` y `guest_intake.sql`. La prueba de navegador comprende las pantallas de cuenta con respuestas Auth simuladas. Prueba el correo real con Mailpit en una instalación local de Supabase y agrega `/restablecer.html` a los destinos permitidos de cada entorno.

Para retroceder el frontend, conserva la tabla de postulaciones. Si retiras el formulario, deshabilita la ejecución del RPC de envío con una migración posterior aprobada. Conserva los registros y el historial de revisión.

### Cotizaciones gestionadas y extras de invitado

Aplica `20261214205023_managed_quotes_guest_extras.sql` después de pedidos de invitado y postulaciones. El equipo de operaciones recibe las cotizaciones sin asignar. Los profesionales solo consultan sus trabajos y las ofertas de urgencia dirigidas. Los clientes conservan acceso a sus propuestas anteriores.

Para un trabajo en progreso, el profesional asignado adjunta una foto JPEG reducida, el motivo y el precio del extra. El cliente invitado abre la foto desde Seguimiento y aprueba o rechaza con su referencia y clave. La base valida pedido y precio, registra la decisión y añade el importe una sola vez. Prueba el flujo con `supabase/tests/guest_extras.sql` y la prueba de navegador contra PostgreSQL local.

Antes de promover en Vercel, verifica el historial real del Supabase del proyecto, aplica solo las migraciones faltantes y prueba en una vista previa. Confirma que `PILOT_SERVICE_IDS` esté configurado. Para revertir la web usa el despliegue anterior. Conserva la tabla de fotos, los pedidos y las decisiones ya registradas.

### Agenda de operaciones

En `/admin.html` abre **Agenda** para ver siete días desde la fecha elegida y filtrar por profesional. Para una solicitud sin cita, abre **Solicitudes**, guarda la asignación a un profesional activo con cuenta y usa **Programar visita**. Desde un pedido ya agendado puedes usar **Reprogramar visita** mientras esté recibido o confirmado y pendiente de cobro. Las urgencias en curso se coordinan en **Solicitudes**. Los horarios son de Quito.

La agenda del profesional y el seguimiento del invitado leen la cita del pedido. El sistema comprueba cobertura, jornada, bloqueos, disponibilidad y cambios simultáneos antes de guardar. Registra el cambio y genera la notificación interna. WhatsApp agrega un enlace de ayuda cuando se configura.

Aplica `20261214212000_operations_appointments.sql` antes de servir esta versión. Ejecuta `supabase/tests/operations_appointments.sql` con `psql -v ON_ERROR_STOP=1` en una base de pruebas con las migraciones aplicadas. Para retroceder, vuelve al frontend anterior y conserva las citas guardadas. Si hace falta retirar la escritura nueva, elimina el trigger `orders_check_appointment_reassignment` de `public.orders`, el RPC `public.market_schedule_visit(uuid,timestamptz,timestamptz)` y ambas funciones nuevas de `market_private` en una migración posterior.

Regenera el archivo acumulado con `npm run sql:sync` al añadir una migración.

## Antes de producción

Reemplaza los equipos demo con profesionales verificados, calendarios y zonas reales. Añade controles de abuso distribuidos y verificación del contacto para las RPC públicas, además de métricas y alertas para caídas y pedidos atascados. Integra un proveedor de pagos con conciliación, eventos autenticados y contabilidad de reembolsos. Prueba Auth por correo, Realtime y recuperación en un Supabase alojado de pruebas. Define retención y borrado de teléfonos, direcciones y coordenadas.
