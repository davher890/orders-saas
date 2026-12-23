# Pedidos por QR para hostelería

El cliente escanea el QR de su mesa, ve la carta en el navegador, pide y sigue el pedido común de la mesa. Un camarero confirma el primer pedido antes de que se prepare nada.

## Estado

En desarrollo, en la fase 1 del [diseño](docs/diseno.md). No hay nada desplegado.

**Funciona, en local**
- Carta de la mesa con opciones, alérgenos y agotados.
- Carrito y envío del pedido. Con mala cobertura se reintenta solo, sin duplicarlo.
- Pedido común de la mesa, con el estado de cada artículo, desde varios móviles.

**Todavía no**
- App del personal: confirmar mesas, cocina, barra, servir y cerrar. Es la siguiente PR; hasta entonces, un pedido se queda «Por confirmar».
- Notificaciones al personal.
- Límites de uso, cancelaciones, petición de cuenta, panel del local e inglés en la web.

**Aviso:** la primera carga de la web del cliente tarda unos 15,5 s a 1,6 Mbit/s, y el objetivo es menos de 5 s. Se medirá en una terraza real antes del piloto.

## Estructura

| Carpeta | Contenido |
|---|---|
| [`api/`](api/README.md) | API en TypeScript y Hono, sobre Cloudflare Workers |
| [`app/`](app/README.md) | Flutter: web del cliente y app del personal |
| `supabase/` | Migraciones y datos de ejemplo |
| `scripts/` | Base de datos local |
| `docs/` | [Diseño](docs/diseno.md) y [contrato de la API](docs/api.md) |

## Requisitos

- Node.js 22.19 o posterior.
- Flutter 3.50 y Chrome.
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
   El puerto debe ser el 8080: es el único origen que admite la API en local.
4. Abre en ese navegador una mesa de prueba:

| Mesa | Enlace |
|---|---|
| Terraza 1 | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000001> |
| Terraza 2 | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000002> |
| Terraza 3 | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000003> |
| Mesa 1 de otro local, sin personal en turno: no admite pedidos | <http://localhost:8080/t/a0000000-0000-4000-8000-000000000004> |

Para simular un segundo móvil, abre la misma mesa en una ventana privada y pulsa «Mesa» y «Ver el pedido de la mesa».

`scripts/dev-db.sh stop` detiene la base de datos y `scripts/dev-db.sh reset` la borra y la crea de nuevo.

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

- **Base de datos:** aplicar la migración en Supabase. Solo se ha aplicado en local.
- **Hyperdrive:** crear la configuración con la caché desactivada y poner su `id` en `api/wrangler.jsonc`. Ver [api/README.md](api/README.md#hyperdrive).
- **`ALLOWED_ORIGINS`**, en `api/wrangler.jsonc`: orígenes web que admite la API, separados por comas.
- **Web del cliente:** compilarla con la dirección real de la API y servirla de forma que cualquier ruta sin archivo devuelva `index.html`. Ver [app/README.md](app/README.md#compilar-y-publicar). Falta elegir y configurar el alojamiento.
