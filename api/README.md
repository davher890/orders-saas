# API

Contrato de las rutas: [cliente](../docs/api.md), [cuentas y panel](../docs/api-panel.md) y [personal](../docs/api-personal.md). Para ponerla en marcha, ver el [README principal](../README.md#ponerlo-en-marcha).

## Qué orden usar
| Orden | Cuentas y base de datos |
|---|---|
| `npm run dev` | Las del proyecto de Supabase de `api/.dev.vars`. Lo que se hace queda guardado allí |
| `npm run dev:local` | En este ordenador. No puede llegar a Supabase ni necesita `api/.dev.vars` |

### Conectar con Supabase
1. En `api/.dev.vars`, añade `SUPABASE_DB_URL` con la cadena «Session pooler» del panel de Supabase («Connect»), con la contraseña de la base de datos.
2. Desde la raíz, mira qué falta, sin cambiar nada: `node scripts/supabase-db.mjs check`.
3. Instala el schema `orders`: `node scripts/supabase-db.mjs apply`. Crea también el usuario `orders_api`, que solo accede a ese schema, y guarda su conexión en `ORDERS_DATABASE_URL`.
4. `npm run dev`.

Sin la contraseña de la base de datos, la primera instalación se puede hacer a mano: `node scripts/supabase-db.mjs sql` escribe un archivo para el «SQL Editor» de Supabase, y `node scripts/supabase-db.mjs connect <servidor>` guarda después la conexión. Cada migración nueva también se puede aplicar así: `node scripts/supabase-db.mjs sql <archivo de la migración>`. Aplícala antes de publicar el código que la necesita.

`SUPABASE_DB_URL` solo la usa ese script: puedes borrarla después y volver a ponerla para aplicar otra migración.

Con `npm run dev:local`:
- Los seis usuarios de prueba entran con la contraseña `solo-en-local`, que solo sirve aquí.
- Las cuentas nuevas se guardan en `.dev-db/auth-users.json` y siguen ahí al reiniciar. `scripts/dev-db.sh reset` las borra. Al reiniciar hay que volver a entrar.
- La contraseña `12345678` se rechaza por débil, para poder ver ese error.
- Necesita la base de datos en marcha (`scripts/dev-db.sh start`) y no funciona con ninguna otra.
- Para otro puerto: `npm run dev:local -- --port 8790`.

El sustituto de Supabase está en `scripts/local-auth/`, y las pruebas usan la misma base. El alta en Supabase necesita que el proyecto no exija verificar el correo; si lo exige, responde `503`.

## Acceso del personal
Las rutas del cliente funcionan sin configurar nada, y con `npm run dev:local`, también las del personal. Para usar un proyecto de Supabase con `npm run dev`, crea `api/.dev.vars`, que git ignora:
```bash
SUPABASE_URL=https://<proyecto>.supabase.co
SUPABASE_ANON_KEY=<clave publicable>
SUPABASE_SERVICE_ROLE_KEY=<clave secreta>
```
Al desplegar, las dos primeras se guardan como secretos: `npx wrangler secret put <NOMBRE> --env production`. El Worker solo recibe esas dos, aunque el archivo tenga más: la clave secreta es solo para `scripts/dev-auth-users.mjs`, que crea los usuarios de prueba. Sin las dos primeras, la API arranca y el acceso del personal responde `500`.

Una ruta nueva se añade siempre con una de estas dos funciones de `src/auth/access.ts`. Una prueba falla si alguna no está en su lista:
- `addStaffRoute`, para `/v1/staff/...` y `/v1/manager/...`: comprueba la clave, que la persona trabaja en el local de `X-Merchant-Id`, y su rol.
- `addAccountRoute`, para quien ha entrado y puede no tener local: solo comprueba la clave.

Un cambio hecho desde el panel usa además `asManager`, en `src/manager/lock.ts`, que bloquea el local y vuelve a comprobar el rol.

## Pruebas
`npm test` necesita la base de datos local en marcha. Cada archivo de pruebas crea su propia base de datos `orders_test_*` y la borra al terminar. Nunca usan `orders_dev` ni llaman a Supabase: `test/supabase-stub.ts` lo sustituye.

## Hyperdrive
Guarda las conexiones con Supabase del Worker publicado. Se crea una vez, en `api/`, con la sesión de Cloudflare iniciada (`npx wrangler login`):
```bash
npx wrangler hyperdrive create orders --caching-disabled --origin-connection-limit 5 --connection-string="$(sed -n 's/^ORDERS_DATABASE_URL=\([^?]*\).*/\1/p' .dev.vars)"
```
Escribe el `id` que devuelve en `env.production.hyperdrive` de `wrangler.jsonc`. No es secreto.

- **Sin caché:** viene activada por defecto y devolvería sesiones, turnos y precios antiguos.
- **5 conexiones:** es el mínimo. El límite del proyecto de Supabase se comparte con otra aplicación.
- **Conexión:** usa el «Session pooler» porque la directa de Supabase solo admite IPv6 en los planes sin el complemento de IPv4.
