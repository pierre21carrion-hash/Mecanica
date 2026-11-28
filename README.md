# A Punto · Servicios a domicilio en Quito

Prototipo de Auto Asistencia para agendar visitas o pedir asistencia urgente de mecánica, detailing, plomería, electricidad y contratistas. El cliente usa `/` y el equipo de operaciones usa `/admin.html`.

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

4. Prueba una emergencia como invitado y conserva el enlace privado de seguimiento. Para una cita, crea una cuenta e inicia sesión. Si está habilitada la confirmación de correo, usa la bandeja de prueba Mailpit que muestra `supabase status`.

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

1. En un proyecto Supabase de pruebas, ejecuta [supabase.sql](supabase.sql) una vez desde SQL Editor. Contiene las mismas dos migraciones, en orden. Como alternativa, con la CLI inicializada, enlaza el proyecto de pruebas y ejecuta `supabase db push` para registrar las migraciones. Elige un solo método. [Flujo oficial de migraciones](https://supabase.com/docs/guides/deployment/database-migrations).
2. Verifica que el Data API esté habilitado y exponga `public`. Conserva `market_private` fuera de las listas de esquemas expuestos y rutas de búsqueda adicionales. El SQL incluye permisos explícitos y añade `public.orders` a la publicación `supabase_realtime`.
3. En **Authentication → URL Configuration**, define como **Site URL** el dominio del sitio. Agrega URLs completas para la raíz y `/restablecer.html` de cada entorno autorizado. Para desarrollo con este proyecto, agrega `http://127.0.0.1:3000/` y `http://127.0.0.1:3000/restablecer.html`. El flujo de invitado acepta emergencias mediante la clave pública. Mantén desactivado **Anonymous Sign-Ins** en Supabase Auth para reservar las citas a cuentas registradas.
4. En Vercel, selecciona **Other** y la carpeta raíz del proyecto. Define `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPPORT_WHATSAPP` y `DEFAULT_COMMISSION_PERCENT` por entorno. Apunta Preview a una base de pruebas. `vercel.json` construye y sirve `dist`, y monta `/api/orders` en Node.js. Para publicar desde el repositorio de GitHub, aplica los cambios a una rama de ese repositorio y despliega un Preview antes de promoverlo. [Configuración de compilación en Vercel](https://vercel.com/docs/builds/configure-a-build).
5. Crea la cuenta administradora con el SQL de arranque local. Si quieres personalizar el correo de recuperación, copia [email-restablecer.html](email-restablecer.html) en **Authentication → Emails → Reset Password**.

### Base existente de Auto Asistencia

1. Respalda la base y practica la actualización en una copia. Verifica filas y precios de `profiles`, `services` y `orders`, así como cualquier modificación de esquema hecha fuera de los SQL del repositorio.
2. Prepara el nuevo sitio en Preview con la copia de Supabase. Aplica solo [20261127000001_marketplace.sql](supabase/migrations/20261127000001_marketplace.sql) si ya existen las tablas del esquema original o auditado. Los SQL de `supabase/legacy/` documentan el despliegue anterior. Si usas historial de migraciones de la CLI, coteja `supabase migration list` contra las versiones y objetos realmente aplicados antes de empujar. [Reconciliar el historial de migraciones](https://supabase.com/docs/guides/deployment/database-migrations).
3. Verifica pedidos antiguos y nuevos en Preview. Para el corte en la base activa, pausa la recepción de pedidos durante la actualización. Aplica la migración y publica de inmediato la versión nueva. Las escrituras directas del sitio anterior pierden acceso al aplicar la migración.
4. Comprueba emergencias, citas y panel antes de reanudar pedidos. Si el corte falla, conserva las escrituras suspendidas y corrige hacia adelante. Una restauración a partir del respaldo requiere conciliar los pedidos que llegaran después del respaldo.

Se conservan referencias, contactos, estados, servicios y precio histórico. El panel muestra los importes históricos disponibles. Cuando falta la comisión, la operación puede registrar importes y profesional antes de autorizar un pago. Las citas antiguas sin profesional reservado bloquean su categoría durante 90 minutos mientras se asignan.

### Comisión global

El valor inicial en PostgreSQL es `18 %`. Para personalizarlo, define `DEFAULT_COMMISSION_PERCENT` en `.env.local`, ejecuta el comando y pega la sentencia que imprime en el SQL Editor del entorno correspondiente:

```sh
npm run -s commission:sql
```

En el sitio, `config.js` consume solo una lista de valores públicos generados en `dist/runtime-config.js`. Al cotizar, PostgreSQL aplica la comisión del servicio, de la categoría o la global, en ese orden. En la asignación, la comisión específica del profesional tiene prioridad y solo cambia el reparto. El valor guardado en PostgreSQL es la referencia para los pedidos y las liquidaciones.

## Reglas del prototipo

- **Precio.** Subtotal y total equivalen al precio base más el recargo del catálogo. La tarifa por hora cotiza la primera hora y la duración estimada define la reserva. Operaciones puede ajustar base y recargos antes de autorizar el pago. La comisión se descuenta del total y el profesional recibe el resto. Al enviar una cotización desactualizada, el cliente debe revisar el importe vigente.
- **Citas.** Se reservan por duración y profesional. El prototipo usa horarios compartidos de lunes a sábado en `America/Guayaquil`, con inicios entre las 08:00 y las 17:00, cierre a las 18:30 y hasta 30 días de anticipación. Se reserva un profesional activo o verificado, y el equipo puede reasignarlo si hay disponibilidad. Los seis equipos iniciales son datos de demostración.
- **Emergencias.** El invitado registra nombre, teléfono y dirección. El GPS es opcional. La referencia y una clave aleatoria permiten consultar el estado y total sin mostrar la dirección ni el contacto. El servidor limita solicitudes nuevas por teléfono o cuenta en ventanas de 20 minutos.
- **Pagos.** Los estados son registros operativos. `staff` puede autorizar y `admin` puede registrar la liquidación y el reembolso. La liquidación requiere un pedido completado con profesional asignado. Los ajustes financieros y las reasignaciones se bloquean al autorizar el pago.
- **Acceso.** Clientes ven sus pedidos. Un profesional vinculado ve sus pedidos asignados y su ficha. `staff` y `admin` ven la cola de operaciones. Solo `admin` edita el catálogo y los profesionales. La gestión de roles se hace desde SQL con acceso de propietario.

## Verificación

```sh
npm test
npm run build
```

Para ejecutar las pruebas de PostgreSQL en la base local de Supabase ya migrada, copia la URL local de base de datos que muestra `supabase status` y úsala en la terminal. Las pruebas revierten sus datos.

```sh
psql -X -v ON_ERROR_STOP=1 'postgresql://postgres:postgres@127.0.0.1:54322/postgres' -f supabase/tests/marketplace.sql
```

En dos ventanas, completa una emergencia invitada y verifica que aparece en la cola de operaciones. Asigna un profesional, actualiza el estado y consulta con el enlace privado. Después agenda dos visitas que coincidan en hora y confirma que solo se aceptan si caben en profesionales distintos. Comprueba que el cliente autenticado ve únicamente sus pedidos y que una cuenta `staff` carece de acceso de edición al catálogo.

## Antes de producción

Reemplaza los equipos demo con profesionales verificados, calendarios y zonas reales. Añade controles de abuso distribuidos y verificación del contacto para las RPC públicas, además de métricas y alertas para caídas y pedidos atascados. Integra un proveedor de pagos con conciliación, eventos autenticados y contabilidad de reembolsos. Prueba Auth por correo, Realtime y recuperación en un Supabase alojado de pruebas. Define retención y borrado de teléfonos, direcciones y coordenadas.
