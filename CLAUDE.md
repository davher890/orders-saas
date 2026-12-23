# Pedidos por QR para hostelería

Diseño completo: [docs/diseno.md](docs/diseno.md). Aprobado el 23 de diciembre de 2026. Avanzar fase a fase, sin adelantar trabajo de las siguientes.

## Estructura
- `api/`: TypeScript y Hono en Cloudflare Workers. Es lo único que se conecta a Supabase.
- `app/`: Flutter para web, Android e iOS. `lib/main.dart` es el personal y `lib/main_customer.dart`, el cliente. Ninguno importa código del otro; lo común va en `lib/shared/`.
- `supabase/migrations/`: base de datos, schema `orders`.

## Comandos
- `api/`: `npm run dev`, `npm run typecheck`, `npm test`.
- `app/`: `flutter analyze`, `flutter test`, `flutter run -d chrome --web-port 8080 -t lib/main_customer.dart`.

## Decisiones que no se deben romper
- El primer pedido de una mesa lo confirma un camarero. Hasta entonces, cocina y barra no lo ven.
- Una mesa tiene como máximo una sesión sin cerrar. El acceso del móvil pertenece a la sesión.
- El estado va en cada artículo, no en el pedido.
- Los avisos al personal son filas de `service_tasks`. La notificación push es solo un medio de entrega.
- Aceptar un aviso es una actualización condicionada a `status = 'open'`.
- Todo pedido lleva un `client_request_id` generado en el móvil. Reintentar nunca duplica.
- El servidor recalcula precios y disponibilidad. Nunca se fía del cliente.
- El front solo habla con la API, nunca con Supabase. RLS sigue activado y sin políticas.
- La API toma `merchant_id` de la sesión, nunca de la petición, y filtra por él en cada consulta.
- Fuera del piloto: pago online, TPV, tickets fiscales, impresoras, zonas y menú del día.

## Convenciones
- Código, base de datos, API y comentarios en inglés. Documentación y conversación en español.
- Importes en céntimos enteros, con sufijo `_cents`. Fechas en `timestamptz`.
- Toda tabla de un comercio lleva `merchant_id`, clave foránea compuesta y RLS activado.
- Textos de la carta en `_es` (obligatorio) y `_en` (opcional).
- Una migración ya aplicada en Supabase no se edita: se crea otra.
- Cada fase termina con las pruebas descritas en el diseño.
