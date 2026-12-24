# Pedidos por QR para hostelería

El cliente escanea el QR de su mesa, ve la carta en el navegador, pide y sigue el pedido común de la mesa. Un camarero confirma el primer pedido antes de que se prepare nada. Después, cocina y barra lo preparan, y el camarero lo sirve y cierra la mesa.

## Estado

En desarrollo, en la fase 1 del [diseño](docs/diseno.md). No hay nada desplegado.

**Funciona, en local**
- Carta de la mesa con opciones, alérgenos y agotados.
- Carrito y envío del pedido. Con mala cobertura se reintenta solo, sin duplicarlo.
- Pedido común de la mesa, con el estado de cada artículo, desde varios móviles.
- App del personal, con correo y contraseña:
  - Camarero: turno, avisos, confirmar o rechazar mesas, preparar bebidas, servir y cerrar.
  - Cocina y barra: cola de pedidos, «Empezar» y «Listo».
  - Encargado: todo lo anterior, y terminar o liberar avisos de otras personas.

**Todavía no**
- Notificaciones: la app del personal consulta cada 5 segundos y solo avisa si está abierta.
- Panel del local: alta de cuentas, elegir bar, mesas y carta. Es la siguiente PR; hasta entonces, los datos se cargan con SQL.
- Límites de uso, cancelar artículos sueltos, petición de cuenta e inglés en la web.

**Sin comprobar:** la app en un móvil real, y la versión de iOS, que no se ha compilado. En Android solo se ha compilado.

**Aviso:** la primera carga de la web del cliente tarda unos 15,5 s a 1,6 Mbit/s, y el objetivo es menos de 5 s. Se medirá en una terraza real antes del piloto.

## Estructura

| Carpeta | Contenido |
|---|---|
| [`api/`](api/README.md) | API en TypeScript y Hono, sobre Cloudflare Workers |
| [`app/`](app/README.md) | Flutter: web del cliente y app del personal |
| `supabase/` | Migraciones y datos de ejemplo |
| `scripts/` | Base de datos local y usuarios de prueba |
| `docs/` | [Diseño](docs/diseno.md) y contrato de la API: [cliente](docs/api.md) y [personal](docs/api-personal.md) |

## Requisitos

- Node.js 22.19 o posterior.
- Flutter 3.50 y Chrome.
- Un proyecto de Supabase, solo para el acceso del personal. La web del cliente funciona sin él.
- PostgreSQL 13 o posterior, solo los programas: el script crea su propio servidor. Los busca en `/Library/PostgreSQL/13/bin`; para otra ruta, define `PG_BIN`. Solo se ha probado con la 13.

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
   npm run dev
   ```
3. Web del cliente, en otra terminal:
   ```bash
   cd app
   flutter run -d chrome --web-port 8080 -t lib/main_customer.dart
   ```
   Usa ese puerto: en local, la API solo admite el 8080 y el 8081.
4. Abre en ese navegador una mesa de prueba:

| Mesa | Enlace |
|---|---|
| Terraza 1 | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000001> |
| Terraza 2 | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000002> |
| Terraza 3 | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000003> |
| Mesa 1 de otro local, sin personal en turno: no admite pedidos | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000004> |

Para simular un segundo móvil, abre la misma mesa en una ventana privada y pulsa «Mesa» y «Ver el pedido de la mesa».

`scripts/dev-db.sh stop` detiene la base de datos y `scripts/dev-db.sh reset` la borra y la crea de nuevo.

Si la base de datos es anterior a esta versión, `start` se detiene y pide `reset`: la migración ha cambiado.

### Personal: camarero, cocina y barra

1. Crea `api/.dev.vars`, que git ignora, con los datos de tu proyecto de Supabase:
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
3. Web del personal, en otra terminal:
   ```bash
   cd app
   flutter run -d chrome --web-port 8081 -t lib/main.dart
   ```
4. Entra con uno de estos correos y su contraseña:

| Correo | Puesto |
|---|---|
| `orders-camarera@example.com` | Camarera, ya en turno |
| `orders-camarero@example.com` | Camarero, fuera de turno |
| `orders-encargada@example.com` | Encargada, fuera de turno |
| `orders-tablet@example.com` | Cocina y barra: al entrar se elige la pantalla |
| `orders-otro-camarero@example.com` | Camarero de otro local |
| `orders-otra-tablet@example.com` | Cocina y barra de otro local |

Las ventanas de un mismo navegador comparten la sesión. Para tener a la vez camarera y tablet, abre <http://localhost:8081> en una ventana privada para la segunda.

**Recorrido de prueba:** pide comida y bebida en Terraza 1, acepta el aviso y confirma la mesa como camarera, marca «Listo» en Cocina y en Barra con la tablet, sirve los dos avisos y cierra la mesa.

Si nadie está en turno, los clientes no pueden pedir. `scripts/dev-db.sh start` vuelve a dejar en turno solo a la camarera.

### En un móvil Android

Con el móvil por USB, `adb reverse` hace que su `localhost` llegue a este ordenador:

```bash
adb reverse tcp:8787 tcp:8787   # API
adb reverse tcp:8080 tcp:8080   # Web del cliente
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

## Antes de desplegar

- **Base de datos:** aplicar la migración en Supabase. Solo se ha aplicado en local. Los datos de ejemplo son solo para desarrollo.
- **Hyperdrive:** crear la configuración con la caché desactivada y poner su `id` en `api/wrangler.jsonc`. Ver [api/README.md](api/README.md#hyperdrive).
- **`ALLOWED_ORIGINS`**, en `api/wrangler.jsonc`: orígenes web que admite la API, separados por comas.
- **`SUPABASE_URL` y `SUPABASE_ANON_KEY`:** guardarlas con `npx wrangler secret put`. Ver [api/README.md](api/README.md#acceso-del-personal).
- **Acceso del personal**, antes del piloto: proyecto de Supabase propio, límite de intentos en `/v1/staff/login` y otra forma de guardar la sesión en la web, que hoy va sin cifrar en el navegador.
- **Webs del cliente y del personal:** compilarlas con la dirección real de la API y servirlas de forma que cualquier ruta sin archivo devuelva `index.html`. Ver [app/README.md](app/README.md#compilar-y-publicar). Falta elegir y configurar el alojamiento.
