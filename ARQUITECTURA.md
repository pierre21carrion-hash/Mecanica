# Arquitectura de A Punto

- `/` muestra portada, catálogo, búsqueda, pedido y seguimiento. `catalog-search.js` conoce los temas y sinónimos del piloto. Los registros y el precio provienen de Supabase. `PILOT_SERVICE_IDS` limita la oferta que muestra la interfaz.
- `/workspace.html` usa Supabase Auth y muestra vistas según el rol. `/admin.html` es el panel de operaciones. `/restablecer.html` es el destino de recuperación. El build genera `404.html` y la configuración pública.
- `/api/orders` limita el tamaño HTTP y delega el pedido a PostgreSQL. `market_submit_intake` conserva la reserva y validación de precio existentes, y guarda horario preferido, importe inicial y foto privada en la misma transacción. Las escrituras repetidas usan el ID de solicitud. La separación por dueño y asignación depende de las políticas y funciones SQL.
- El seguimiento recibe referencia y clave. PostgreSQL compara el hash del token y devuelve una proyección con estado, profesional asignado e importes. El detalle de operaciones usa una función separada que comprueba el rol antes de devolver la foto privada.
