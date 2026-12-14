# Decisiones del piloto

1. Mantener las pantallas y el estilo actual. Implementar búsqueda y solicitudes sobre sus puntos de entrada existentes.
2. Asociar expresiones del cliente con IDs del catálogo existente para evitar promesas falsas y confusiones entre oficios. Duchas eléctricas, televisores y cortinas presentan alternativas cuando corresponda.
3. Pedir aprobación explícita de cada servicio publicado en el piloto. Los registros encontrados antes de esa aprobación figuran con disponibilidad y precio por confirmar.
4. Mantener el buscador operativo durante fallos remotos. Las sugerencias locales orientan y los resultados señalan si no se puede comprobar la disponibilidad.
5. Guardar una foto JPEG pequeña por solicitud en la misma transacción que crea el pedido. Así un reintento conserva la referencia y la foto y un envío fallido no deja archivos huérfanos.
6. Mostrar el importe de los trabajos inciertos como pendiente hasta que operaciones registre un ajuste de precio. Los pedidos regulares conservan el importe inicial calculado por PostgreSQL.
7. Separar la revisión de una postulación de la asignación del rol profesional. Una postulación de invitado no se vincula por coincidencia de teléfono. Los envíos repetidos reciben la misma respuesta genérica y no crean otra postulación pendiente.
8. Mantener los datos operativos y los textos aprobables en un archivo público editable. Los campos vacíos se muestran como pendientes. Una prueba con configuración simulada comprueba la aplicación local y queda separada de la autorización del piloto.
