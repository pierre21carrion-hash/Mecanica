# Arquitectura de A Punto

- `/` muestra portada, catálogo, búsqueda, pedido y seguimiento. `catalog-search.js` conoce los temas y sinónimos del piloto. Los registros y el precio provienen de Supabase. `PILOT_SERVICE_IDS` limita la oferta que muestra la interfaz.
- `/workspace.html` usa Supabase Auth y muestra vistas según el rol. `/admin.html` es el panel de operaciones. `/restablecer.html` es el destino de recuperación. El build genera `404.html` y la configuración pública.
- `/api/orders` valida la petición HTTP y delega el pedido a PostgreSQL. Las migraciones mantienen catálogo, zonas, perfiles, profesionales, pedidos y actividad. La separación por dueño y asignación depende de las políticas y funciones SQL.
- El seguimiento recibe referencia y clave. La comparación utiliza un hash registrado en el esquema privado y la respuesta se limita a los datos de seguimiento. La Fase 3 amplía el flujo y la Fase 4 verifica permisos y postulación.
