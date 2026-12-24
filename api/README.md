# API

Contrato de las rutas: [cliente](../docs/api.md) y [personal](../docs/api-personal.md). Para ponerla en marcha, ver el [README principal](../README.md#ponerlo-en-marcha).

## Acceso del personal
Las rutas del cliente funcionan sin configurar nada. Las del personal necesitan un proyecto de Supabase Auth. Crea `api/.dev.vars`, que git ignora:
```bash
SUPABASE_URL=https://<proyecto>.supabase.co
SUPABASE_ANON_KEY=<clave publicable>
SUPABASE_SERVICE_ROLE_KEY=<clave secreta>
```
Al desplegar, las dos se guardan con `npx wrangler secret put <NOMBRE>`. El Worker solo recibe esas dos, aunque el archivo tenga más: la clave secreta es solo para `scripts/dev-auth-users.mjs`, que crea los usuarios de prueba. Sin las dos primeras, la API arranca y el acceso del personal responde `500`.

Una ruta nueva del personal se añade siempre con `addStaffRoute`, en `src/staff/routes.ts`: comprueba la clave, busca a la persona y su local, y exige el rol. Una prueba falla si alguna ruta no lo hace.

## Pruebas
`npm test` necesita la base de datos local en marcha. Cada archivo de pruebas crea su propia base de datos `orders_test_*` y la borra al terminar. Nunca usan `orders_dev` ni llaman a Supabase: `test/supabase-stub.ts` lo sustituye.

## Hyperdrive
El `id` de `wrangler.jsonc` es provisional. Antes del primer despliegue hay que crear la configuración **sin caché de consultas** y poner su `id`:
```bash
npx wrangler hyperdrive create orders-api --connection-string="<cadena de conexión>" --caching-disabled
```
La caché viene activada por defecto y devolvería sesiones, turnos y precios antiguos.
