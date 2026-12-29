# API

Contrato de las rutas: [cliente](../docs/api.md), [cuentas y panel](../docs/api-panel.md), [personal](../docs/api-personal.md) y [baja de correos](../docs/api-correos.md). Para ponerla en marcha, ver el [README principal](../README.md#ponerlo-en-marcha).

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
- Los seis usuarios de prueba entran con la contraseña `local-only`, que solo sirve aquí.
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
Al desplegar, las dos primeras se guardan como secretos: `npx wrangler secret put <NOMBRE> --env production`. El Worker solo recibe esas dos, las claves de los avisos y la de los correos, aunque el archivo tenga más: la clave secreta es solo para `scripts/dev-auth-users.mjs`, que crea los usuarios de prueba. Sin las dos primeras, la API arranca y el acceso del personal responde `500`.

Una ruta nueva se añade siempre con una de estas dos funciones de `src/auth/access.ts`. Una prueba falla si alguna no está en su lista:
- `addStaffRoute`, para `/v1/staff/...` y `/v1/manager/...`: comprueba la clave, que la persona trabaja en el local de `X-Merchant-Id`, y su rol.
- `addAccountRoute`, para quien ha entrado y puede no tener local: solo comprueba la clave.

Un cambio hecho desde el panel usa además `asManager`, en `src/manager/lock.ts`, que bloquea el local y vuelve a comprobar el rol.

## Avisos en el móvil
Los avisos libres llegan al móvil del personal como notificación (Web Push), también con el móvil bloqueado. El código está en `src/push/`, y las rutas, en [api-personal.md](../docs/api-personal.md#avisos-en-el-móvil).

- **Envío:** cada local tiene un Durable Object (`MerchantAlerts`, en `src/worker.ts`) que envía a la hora exacta. Un cron revisa cada minuto lo que se haya perdido. Los dos reservan el aviso con la misma actualización condicionada, así que no se repite.
- **Una ruta nueva que pueda dejar libre un aviso** lleva `opensTasks: true`. Si se olvida, el aviso sale con el cron, hasta un minuto tarde.
- **Sin claves** no se envía nada y la app no los ofrece. Lo demás funciona igual.

Claves, desde la raíz:
```bash
node scripts/push-keys.mjs local        # las guarda en api/.dev.vars
node scripts/push-keys.mjs production   # la privada, como secreto en Cloudflare; la pública, en wrangler.jsonc
```
La segunda se ejecuta una vez, con la sesión de Cloudflare iniciada, y después se guarda en git `wrangler.jsonc` y se publica. Con claves nuevas, cada móvil tiene que volver a activar los avisos.

Antes de publicar este código, que es lo que ocurre al fusionarlo en `main`, aplica su migración (`20261228140000_add_push_alerts.sql`): sin ella fallan «Listo» y devolver un aviso. Lo mismo con la del idioma de los avisos (`20261229100000_add_device_language.sql`): sin ella no se envía ninguno ni se pueden activar.

En local, los avisos funcionan con `npm run dev:local`, pero el cron no salta solo: `curl http://localhost:8787/cdn-cgi/local/scheduled`.

## Baja de correos
Los correos comerciales no los envía la API: solo crea los enlaces de baja y guarda quién la ha pedido. El código está en `src/emails/`, y cómo usarlo al preparar un envío, en [api-correos.md](../docs/api-correos.md).

Las dos rutas internas necesitan la clave `EMAIL_LINKS_KEY`. Se crea una vez, en `api/`, con la sesión de Cloudflare iniciada. Se guarda en `.dev.vars`, para quien prepare los envíos desde este ordenador, y como secreto en Cloudflare:
```bash
KEY=$(openssl rand -hex 32) && printf '\nEMAIL_LINKS_KEY=%s\n' "$KEY" >> .dev.vars && printf %s "$KEY" | npx wrangler secret put EMAIL_LINKS_KEY --env production
```
Sin ella, esas rutas responden `503` y lo demás funciona igual, también los enlaces ya enviados.

Antes de publicar este código, aplica su migración (`20261229120000_add_email_links.sql`): sin ella fallan estas rutas y la página de baja, y nada más.

## Pruebas
`npm test` necesita la base de datos local en marcha. Cada archivo de pruebas crea su propia base de datos `orders_test_*` y la borra al terminar. Nunca usan `orders_dev` ni llaman a Supabase: `test/supabase-stub.ts` lo sustituye. Tampoco envían notificaciones de verdad: `test/push-support.ts` hace de servicio de los navegadores y descifra lo que recibe.

## Hyperdrive
Guarda las conexiones con Supabase del Worker publicado. Se crea una vez, en `api/`, con la sesión de Cloudflare iniciada (`npx wrangler login`):
```bash
npx wrangler hyperdrive create orders --caching-disabled --origin-connection-limit 5 --connection-string="$(sed -n 's/^ORDERS_DATABASE_URL=\([^?]*\).*/\1/p' .dev.vars)"
```
Escribe el `id` que devuelve en `env.production.hyperdrive` de `wrangler.jsonc`. No es secreto.

- **Sin caché:** viene activada por defecto y devolvería sesiones, turnos y precios antiguos.
- **5 conexiones:** es el mínimo. El límite del proyecto de Supabase se comparte con otra aplicación.
- **Conexión:** usa el «Session pooler» porque la directa de Supabase solo admite IPv6 en los planes sin el complemento de IPv4.
