# Pedidos por QR para hostelería

El cliente escanea el QR de su mesa, ve la carta en el navegador, pide y sigue el pedido común de la mesa. Un camarero confirma el primer pedido antes de que se prepare nada. Después, cocina y barra lo preparan, y el camarero lo sirve y cierra la mesa.

## Estado

En desarrollo, en la fase 1 del [diseño](docs/diseno.md). Desplegado para pruebas en [Cloudflare](#desplegar-en-cloudflare) desde el 25 de diciembre de 2026.

**Funciona, en local**
- Portada pública en `/`: qué hace la app, precio y contacto.
- Enlace para dejar de recibir correos comerciales, en `/unsubscribe/…`.
- Carta de la mesa con fotos, opciones, alérgenos y agotados, en español o en inglés.
- Cuenta (lo elegido antes de enviarlo) y envío del pedido. Con mala cobertura se reintenta solo, sin duplicarlo.
- Pedido común de la mesa, con el estado de cada artículo, desde varios móviles.
- Pedir la cuenta desde el móvil, con tarjeta o en efectivo. Cobra el camarero.
- App del personal, con correo y contraseña, en español o en inglés:
  - Camarero: turno, avisos, confirmar o rechazar mesas, cambiar un grupo de mesa, preparar bebidas, servir, dividir la cuenta, cobrar y cerrar.
  - Cocina y barra: cola de pedidos, «Empezar» y «Listo».
  - Encargado: todo lo anterior, y terminar o liberar avisos de otras personas.
  - Avisos con el móvil bloqueado, desde la web y sin instalar nada de una tienda. Se repiten si nadie los acepta y, a los 2 minutos, llegan también a los encargados.
- Panel del local, para el encargado:
  - Crear una cuenta con correo, nombre y contraseña, y crear o elegir bar. Una persona puede tener varios.
  - Mesas, de una en una o varias a la vez, con su QR para imprimir. Se pueden retirar y se puede renovar el QR.
  - Carta: secciones, productos, opciones, alérgenos, orden, agotados, fotos y textos en inglés.
  - Personal: enlaces de invitación, que sirven una vez y caducan a los 7 días, puestos y bajas.
  - Pedidos en curso, e historial con quién confirmó y quién cerró cada mesa.
  - Enlace para reseñas en Google, que se ofrece al cliente al cerrar su mesa.
  - Divisa del local: euro, dólar estadounidense, peso mexicano, colombiano, chileno o argentino, o sol peruano. Se cambia con todas las mesas cerradas y no convierte los precios.
  - Estadísticas por día: ventas, mesas, media por mesa, esperas, horas y lo más pedido. Quien lleva varios locales los ve juntos.

**Todavía no**
- Conexión en vivo: la app del personal consulta cada 5 segundos.
- Avisos con el móvil bloqueado en las apps de Android e iOS: solo llegan a la web.
- Recuperar la contraseña y verificar el correo.
- Límites de uso en los pedidos y que el cliente cancele desde su móvil.
- Aviso legal de la portada, con los datos del titular. Hace falta antes de promocionarla.

**Sin comprobar:**
- Los avisos en un móvil real: que lleguen y suenen con la pantalla bloqueada, en Android y en iPhone.
- La app en un móvil real, y la versión de iOS, que no se ha compilado. En Android solo se ha compilado.
- Escanear un QR impreso en papel.

**Aviso:** la primera carga de la web del cliente tarda unos 15,5 s a 1,6 Mbit/s, y el objetivo es menos de 5 s. Se medirá en una terraza real antes del piloto.

## Estructura

| Carpeta | Contenido |
|---|---|
| [`api/`](api/README.md) | API en TypeScript y Hono, sobre Cloudflare Workers |
| [`app/`](app/README.md) | Flutter: web del cliente y app del personal. La portada, en HTML, está en `app/web/landing.html` |
| `supabase/` | Migraciones y datos de ejemplo |
| `scripts/` | Base de datos local, cuentas simuladas y usuarios de prueba |
| `docs/` | [Diseño](docs/diseno.md) y contrato de la API: [cliente](docs/api.md), [cuentas y panel](docs/api-panel.md), [personal](docs/api-personal.md) y [baja de correos](docs/api-correos.md). [Manual](docs/manual.md) para enseñar a los bares. [Oferta](docs/oferta/oferta.md) comercial, también en [PDF](docs/oferta/oferta.pdf) |

## Requisitos

- Node.js 22.19 o posterior.
- Flutter 3.50 y Chrome.
- PostgreSQL 13 o posterior, solo los programas: el script crea su propio servidor. Los busca en `/Library/PostgreSQL/13/bin`; para otra ruta, define `PG_BIN`. Solo se ha probado con la 13.

En local no hace falta Supabase. Para usarlo con `npm run dev`, ver [api/README.md](api/README.md#conectar-con-supabase).

## Ponerlo en marcha

Desde la raíz del repositorio:

1. Base de datos, con datos de ejemplo:
   ```bash
   scripts/dev-db.sh start
   ```
2. API, en `http://localhost:8787`:
   ```bash
   cd api
   npm ci
   npm run dev:local
   ```
   Las cuentas se guardan en este ordenador, sin usar Supabase. **No uses `npm run dev` para probar el alta:** crearía cuentas reales en el proyecto de `api/.dev.vars`. Ver [api/README.md](api/README.md#qué-orden-usar).
3. Web, en otra terminal:
   ```bash
   cd app
   flutter run -d chrome --web-port 8080
   ```

Hay una sola web:

- `/`: portada. Quien ya tiene la sesión del personal iniciada pasa directo a la app. Con `flutter run` no se ve: `/` lleva a `/login`.
- `/login`: entrada del personal, en local <http://localhost:8080/login>. La dirección anterior, `/entrar`, redirige aquí.
- `/t/…`: carta de una mesa. El cliente llega desde el QR.

Usa el puerto 8080: en local, la API no admite otro.

### Probar con tu propio bar

En <http://localhost:8080/login>:

1. Pulsa «Crear cuenta». Sirve cualquier correo, aunque no exista, y una contraseña de 8 caracteres o más.
2. Crea tu bar. El resumen indica lo que falta para recibir pedidos.
3. Crea las mesas y la carta: primero una sección y después sus productos.
4. Pulsa «Empezar turno». Si nadie está en turno, los clientes no pueden pedir.
5. En «Mesas y QR», abre el QR de una mesa y copia su enlace. Ábrelo en otra ventana y pide.
6. De vuelta en el panel, confirma la mesa en «Avisos».

Para añadir un camarero, crea una invitación en «Personal» y abre el enlace en una ventana privada.

### Probar con los datos de ejemplo

Todos entran en <http://localhost:8080/login> con la contraseña `local-only`, que solo sirve con `npm run dev:local`:

| Correo | Puesto |
|---|---|
| `orders-camarera@example.com` | Camarera, ya en turno |
| `orders-camarero@example.com` | Camarero, fuera de turno. También es encargado del otro local: al entrar se elige bar |
| `orders-encargada@example.com` | Encargada, fuera de turno |
| `orders-tablet@example.com` | Cocina y barra: al entrar se elige la pantalla |
| `orders-otro-camarero@example.com` | Camarero del otro local, fuera de turno |
| `orders-otra-tablet@example.com` | Cocina y barra del otro local |

Mesas de prueba, para entrar como cliente:

| Mesa | Enlace |
|---|---|
| Terraza 1 | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000001> |
| Terraza 2 | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000002> |
| Terraza 3 | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000003> |
| Mesa 1 del otro local, sin nadie en turno: no admite pedidos | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000004> |

**Recorrido de prueba:** pide comida y bebida en Terraza 1, acepta el aviso y confirma la mesa como camarera, marca «Listo» en Cocina y en Barra con la tablet, sirve los dos avisos y cierra la mesa.

Las ventanas de un mismo navegador comparten la sesión. Para tener a la vez camarera y tablet, abre <http://localhost:8080/login> en una ventana privada para la segunda. Para simular un segundo móvil de cliente, abre la misma mesa en una ventana privada y pulsa «Mesa» y «Ver el pedido de la mesa».

### Probar los avisos con el móvil bloqueado

1. Crea las claves, una sola vez, desde la raíz: `node scripts/push-keys.mjs local`. Reinicia la API.
2. Entra como camarera en Chrome y, en «Avisos», pulsa «Activar avisos» y después «Probar aviso». Llega a los 5 segundos. Usa los servidores de Google, así que hace falta internet.
3. Pide desde Terraza 1 y no aceptes el aviso: se repite a los 30 y a los 60 segundos.

Sin las claves, la app no ofrece los avisos y lo demás funciona igual. Cómo funcionan: [api/README.md](api/README.md#avisos-en-el-móvil).

### Base de datos local

- `scripts/dev-db.sh start` la pone en marcha, aplica las migraciones nuevas sin borrar nada y restaura los datos de ejemplo, con solo la camarera en turno.
- `scripts/dev-db.sh stop` la detiene.
- `scripts/dev-db.sh reset` la borra, con las cuentas creadas, y la crea de nuevo. Hace falta si `start` avisa de que ha cambiado una migración ya aplicada.

### Con un proyecto de Supabase

Es opcional, para probar el acceso real del personal con `npm run dev`:

1. Crea `api/.dev.vars`, que git ignora, con los datos del proyecto:
   ```bash
   SUPABASE_URL=https://<proyecto>.supabase.co
   SUPABASE_ANON_KEY=<clave publicable>
   SUPABASE_SERVICE_ROLE_KEY=<clave secreta, solo para el paso 2>
   ```
2. Crea los seis usuarios de prueba en Supabase Auth y reinicia la API:
   ```bash
   node scripts/dev-auth-users.mjs
   ```
   Las contraseñas se generan al azar y se guardan en `.dev-staff-users.json`, que git ignora. Repetirlo no cambia nada. Para cambiar las contraseñas, añade `--new-passwords`. Solo toca esos seis usuarios, así que sirve un proyecto con otros.

### En un móvil Android

Con el móvil por USB, `adb reverse` hace que su `localhost` llegue a este ordenador:

```bash
adb reverse tcp:8787 tcp:8787   # API
adb reverse tcp:8080 tcp:8080   # Web
```

La web del cliente se abre en el Chrome del móvil con los mismos enlaces. Para instalar la app del personal, ejecuta `flutter run` en `app/`. Más detalles en [app/README.md](app/README.md#en-un-móvil-android-contra-la-api-local).

## Comprobaciones

```bash
# En api/, con la base de datos en marcha
npm run typecheck
npm test

# En app/
dart format --set-exit-if-changed lib test
flutter analyze
flutter test
```

## Desplegar en Cloudflare

Un solo Worker, `orders-api`, publica la web y la API en la misma dirección: `/v1/...` es la API, `/unsubscribe/...` es la página de baja de correos, `/` es la portada y el resto, la app. Es el entorno `production` de [`api/wrangler.jsonc`](api/wrangler.jsonc).

**Una sola vez, antes del primer despliegue**

1. Instalar el schema en Supabase. Ver [api/README.md](api/README.md#conectar-con-supabase).
2. Crear Hyperdrive y poner su `id` en `env.production` de `api/wrangler.jsonc`. Hecho el 25 de diciembre de 2026. Ver [api/README.md](api/README.md#hyperdrive).
3. En Cloudflare, conectar el repositorio con estos valores:

   | Campo | Valor |
   |---|---|
   | Nombre | `orders-api` |
   | Directorio raíz | `api` |
   | Build command | `npm run build:web` |
   | Deploy command | `npx wrangler deploy --env production` |
   | Despliegue de otras ramas | Desactivado: usarían la base de datos real |

4. Guardar `SUPABASE_URL` y `SUPABASE_ANON_KEY` como secretos del Worker. Nunca `SUPABASE_SERVICE_ROLE_KEY`.

5. Crear las claves de los avisos y guardar en git la pública. Ver [api/README.md](api/README.md#avisos-en-el-móvil). Sin ellas, todo funciona menos los avisos con el móvil bloqueado.

Desde entonces, cada cambio en `main` se publica solo, así que una migración nueva se aplica en Supabase antes de fusionar su PR. Desde un ordenador se hace con `npm run deploy`, en `api/`.

`npm run build:web` descarga Flutter si no está instalado. La versión está en `scripts/build-web.sh`. Al cambiar la de desarrollo, cámbiala también ahí.

## Antes del piloto

- **Supabase:** un proyecto propio. El actual lo comparte otra aplicación.
- **Cuentas:**
  - El alta necesita que el proyecto no exija verificar el correo. Si lo exige, responde `503`.
  - Verificar el correo y poder recuperar la contraseña.
  - Otra forma de guardar la sesión en la web, que hoy va sin cifrar en el navegador.
- **Códigos QR:** imprimir los definitivos desde la web publicada, con su dirección definitiva. Si cambia la dirección, dejan de servir.
