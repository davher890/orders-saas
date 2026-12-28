# API de cuentas y panel

Contrato entre `api/` y la app del personal en `app/` para entrar, elegir local y administrarlo. Las reglas comunes están en [api.md](api.md), y el trabajo en sala, cocina y barra, en [api-personal.md](api-personal.md). Si cambia, se actualiza aquí en el mismo cambio.

## Cómo se indica el local

- Las rutas `/v1/auth/...`, `/v1/account...` y `/v1/invitations/...` no llevan local.
- **Todas** las de `/v1/staff/...` y `/v1/manager/...` llevan la cabecera `X-Merchant-Id`. En cada petición, la API comprueba que la persona es personal activo de ese local y toma de ahí su rol.
- `403 not_staff`: no pertenece a ese local, o no existe. La app vuelve a la elección de local y recarga la cuenta.
- `400 invalid_request`: falta la cabecera o no es un UUID.
- Orden de los errores: `401`, después `400` y después `403`.
- Las rutas de `/v1/manager/...` son solo para `manager`: `403 forbidden` para los demás.

## Cuenta

`Account`:

```json
{
  "name": "Marta",
  "merchants": [{ "id": "uuid", "name": "Bar La Gaviota Inventada", "role": "manager" }]
}
```

`name` es `null` si la cuenta existe en Supabase pero aún no nos ha dado su nombre. La app lo pide antes de seguir.

| Método y ruta | Petición | Respuesta |
|---|---|---|
| `POST /v1/auth/sign-up` | `{ "email", "name", "password" }` | `200` como `login` |
| `POST /v1/auth/login` | `{ "email", "password" }` | `200` `{ "access_token", "refresh_token", "expires_in", "account": Account }` |
| `POST /v1/auth/refresh` | `{ "refresh_token" }` | `200` como `login` |
| `POST /v1/auth/logout` | | `204` |
| `GET /v1/account` | | `200` `Account` |
| `PUT /v1/account` | `{ "name" }` | `200` `Account` |
| `POST /v1/account/merchants` | `{ "id", "name" }` | `200` `{ "id", "name", "role": "manager" }` |

- Intentos por minuto: 5 de entrar por cada dirección de internet y correo, 5 altas por dirección y 30 en total por dirección, contando también las consultas de invitaciones y códigos. Después, `429 too_many_requests`. Cloudflare los cuenta en cada una de sus ubicaciones, así que el límite es aproximado.
- `login`, `refresh` y `logout` sustituyen a los de `/v1/staff/...`, con sus mismas reglas y errores, salvo que ya no exigen pertenecer a un local.
- Contraseña de 8 caracteres a 72 bytes. Nombre de 1 a 60.
- Alta: `409 email_taken` si el correo ya tiene cuenta, también de la otra aplicación: debe entrar con su contraseña. `400 weak_password` si es demasiado larga o Supabase la rechaza. Si se perdió la respuesta de un alta, repetirla puede dar `email_taken`: basta con entrar con esa contraseña.
- Si la cuenta se crea pero falla guardar el nombre, el alta responde igualmente `200` con `name: null`.
- Crear local: el `id` lo genera la app, y repetir la petición no crea otro. Quien lo crea es su encargado. Errores: `409 name_required`, `409 request_conflict`. No hay límite de locales por cuenta.

## Invitaciones

| Método y ruta | Quién | Petición y respuesta |
|---|---|---|
| `GET /v1/manager/invitations` | Encargado | `{ "invitations": [{ "id", "role", "created_at", "expires_at", "created_by_name" }] }`, solo las que sirven |
| `POST /v1/manager/invitations` | Encargado | `{ "role" }` → `{ "id", "role", "token", "expires_at" }` |
| `DELETE /v1/manager/invitations/{id}` | Encargado | `204`, también si se repite. `409 invitation_used` |
| `POST /v1/invitations/lookup` | Cualquiera, sin entrar | `{ "token" }` → `{ "merchant_name", "role", "expires_at" }` |
| `POST /v1/invitations/accept` | Con cuenta y nombre | `{ "token" }` → `{ "id", "name", "role" }` del local |

- `token` solo se devuelve al crearla. La app forma el enlace `<web>/invite#<token>`: lo que va tras `#` no llega a ningún servidor.
- Caduca a los 7 días y sirve una vez. Deja de servir si quien la creó ya no es encargado.
- Repetir `accept` quien ya la usó da `200`, salvo que haya dejado el local después.
- Errores: `404 invitation_not_found` en `lookup`, sea cual sea el motivo, y en `accept` si no existe; `410 invitation_invalid` en `accept` si ya no sirve; `409 already_member` (el enlace no se gasta); `409 name_required`; `409 too_many_invitations` al llegar a 50 pendientes.

## Personal sin correo

Quien no tiene cuenta entra con un código que le enseña el encargado en un QR. Su móvil genera una clave propia y la usa como token en lugar del de Supabase.

| Método y ruta | Quién | Petición y respuesta |
|---|---|---|
| `POST /v1/manager/staff` | Encargado | `{ "id", "name", "role" }` → `StaffEntry`. El `id` lo genera la app; `role` no puede ser `manager` |
| `POST /v1/manager/staff/{id}/access` | Encargado | `{ "code", "expires_at" }`. Anula el acceso anterior de esa persona |
| `POST /v1/access/lookup` | Cualquiera, sin entrar | `{ "code" }` → `{ "merchant_name", "name", "role", "has_alerts" }`. No gasta el código. `has_alerts` indica si hay [avisos en el móvil](api-personal.md#avisos-en-el-móvil) |
| `POST /v1/access/redeem` | Cualquiera, sin entrar | `{ "code", "key" }` → `{ "account": Account }` |

- `key` es `qr_` y 32 bytes aleatorios en base64url. Después va en `Authorization: Bearer`. Ni `code` ni `key` se guardan: solo su SHA-256.
- La app forma el enlace `<web>/enter#<code>`. Caduca a las 24 horas y sirve una vez. Repetir `redeem` con la misma `key` es un reintento.
- La clave no se renueva ni caduca. Termina al crear otro código, desactivar a la persona, dejar el local o cerrar sesión: desde entonces, `401 session_expired`.
- Con una clave solo se llega a su local. `GET /v1/account` y `logout` funcionan; las demás rutas de cuenta dan `403 account_required`.
- Errores: `404 access_not_found`, sea cual sea el motivo; `409 has_account`; `409 staff_inactive`; `409 request_conflict`. Pasar a `manager` a quien no tiene cuenta da `409 account_required`.
- `StaffEntry.access`: `null` si tiene cuenta; si no, `none`, `pending` (código sin usar) o `active`.

## Local

`PUT /v1/manager/merchant` con `{ "name" }` → `200` `{ "id", "name" }`. Nombre de 1 a 80 caracteres.

`GET /v1/manager/merchant` → `200` `{ "name", "google_review_url", "currency" }`.

`PUT /v1/manager/merchant/review-url` con `{ "google_review_url" }` → `200` con lo mismo. Es un enlace `https` de Google (`g.page`, `maps.app.goo.gl`, `share.google` o `google.*`) de hasta 500 caracteres, o `null` para no pedir reseñas.

`PUT /v1/manager/merchant/currency` con `{ "currency" }` → `200` con lo mismo. Es una de las [divisas admitidas](api.md#reglas-comunes): con otra, `400 invalid_request`.

- No convierte nada: la carta y el historial conservan los números y se muestran en la nueva.
- `409 tables_open` si hay alguna mesa con una sesión sin cerrar, también por confirmar. Poner la que ya tiene responde siempre `200`, así que repetir es seguro.

## Mesas

`ManagedTable`: `{ "id", "label", "qr_token", "is_active", "session_status": "pending" | "open" | "bill_requested" | null }`

| Método y ruta | Petición | Respuesta |
|---|---|---|
| `GET /v1/manager/tables` | | `{ "tables": [ManagedTable] }`, en orden natural e incluidas las retiradas |
| `POST /v1/manager/tables` | `{ "labels": ["Terraza 1"] }`, de 1 a 100 | `{ "created": [ManagedTable], "existing": ["Terraza 1"] }` |
| `PUT /v1/manager/tables/{id}` | `{ "label" }` | `ManagedTable` |
| `POST /v1/manager/tables/{id}/retire` | | `ManagedTable` |
| `POST /v1/manager/tables/{id}/restore` | | `ManagedTable` |
| `POST /v1/manager/tables/{id}/renew-qr` | `{ "current_qr_token" }` | `ManagedTable` |

- Nombre de 1 a 40 caracteres, único entre las mesas activas: `409 label_taken`.
- `409 table_in_use`: no se puede retirar una mesa con una sesión sin cerrar.
- `409 too_many_tables`: máximo 200 activas, también al restaurar.
- Restaurar conserva el QR, así que el impreso vuelve a servir.
- Si `current_qr_token` ya no es el vigente, `renew-qr` no cambia nada y devuelve el actual.
- Renovar el QR deja sin efecto el impreso al momento. Los clientes sentados siguen viendo su pedido, pero para volver a pedir deben escanear el nuevo. La app lo avisa.
- El enlace del QR es `<web>/t/<qr_token>`. Cliente y personal comparten la misma web.

## Carta

`GET /v1/manager/menu`:

```json
{
  "currency": "EUR",
  "sections": [{
    "id": "uuid", "name": "Bebidas", "name_en": "Drinks", "is_active": true,
    "products": [{
      "id": "uuid", "version": 3, "name": "Café", "description": null,
      "name_en": "Coffee", "description_en": null, "photo_id": null,
      "category": "drink", "station": "bar", "price_cents": 150,
      "allergens": [], "is_available": true, "is_active": true,
      "option_groups": [{
        "id": "uuid", "name": "Tipo", "name_en": "Type", "min_choices": 1, "max_choices": 1,
        "options": [{ "id": "uuid", "name": "Solo", "name_en": null, "price_delta_cents": 0, "allergens": [], "is_available": true }]
      }]
    }]
  }]
}
```

Incluye lo retirado (`is_active: false`) y lo agotado (`is_available: false`). Los textos en inglés terminan en `_en` y son `null` si faltan.

| Método y ruta | Petición | Respuesta |
|---|---|---|
| `PUT /v1/manager/sections/{id}` | `{ "name" }`. Crea o cambia el nombre | `{ "id" }` |
| `POST /v1/manager/sections/{id}/retire` y `/restore` | | `{ "id" }` |
| `PUT /v1/manager/sections/order` | `{ "ids" }`, todas las activas | `204` |
| `PUT /v1/manager/products/{id}` | `ProductInput`. Crea o edita | `{ "id", "version" }` |
| `POST /v1/manager/products/{id}/retire` y `/restore` | | `{ "id" }` |
| `PUT /v1/manager/sections/{id}/products/order` | `{ "ids" }`, todos los activos de la sección | `204` |
| `PUT /v1/manager/products/{id}/availability` | `{ "is_available" }` | `204` |
| `PUT /v1/manager/options/{id}/availability` | `{ "is_available" }` | `204` |
| `PUT /v1/manager/sections/{id}/english` | `{ "name_en" }` | `{ "id" }` |
| `PUT /v1/manager/products/{id}/english` | `ProductEnglish` | `{ "id" }` |
| `PUT /v1/manager/products/{id}/photo` | `{ "id", "image" }`. Pone o cambia la foto | `{ "photo_id" }` |
| `DELETE /v1/manager/products/{id}/photo` | | `204` |

`ProductInput`:

```json
{
  "version": null,
  "section_id": "uuid", "name": "Café", "description": null,
  "category": "drink", "station": "bar", "currency": "EUR", "price_cents": 150, "allergens": [],
  "option_groups": [{
    "id": "uuid", "name": "Tipo", "min_choices": 1, "max_choices": 1,
    "options": [{ "id": "uuid", "name": "Solo", "price_delta_cents": 0, "allergens": [] }]
  }]
}
```

- Los identificadores nuevos los genera la app. Repetir una creación no duplica nada.
- El producto y sus opciones se guardan juntos: lo que no se envía de `option_groups` se borra. Los pedidos anteriores conservan sus datos.
- `version` es `null` al crear y la que se leyó al editar. Si otra persona lo guardó antes, `409 product_changed`: la app recarga sin perder lo escrito. `version` y `description` se envían siempre, aunque sean `null`.
- `currency` es opcional: la divisa en la que se escribieron los precios. Si ya no es la del local, `409 currency_changed` y no se guarda nada.
- `category` es `food`, `drink` u `other`; `station`, `kitchen` o `bar`.
- `allergens` es obligatorio en productos y opciones. Una lista vacía declara que no tiene.
- Cambiar de sección lleva el producto al final de la nueva.
- Retirar una sección oculta sus productos; al restaurarla vuelven. Lo restaurado queda al final.
- `409 menu_changed` al ordenar si la lista no coincide con la actual: la app recarga.
- Guardar un producto no cambia si está agotado, ni él ni las opciones que ya tenía.
- Límites: nombres de 1 a 80 caracteres, descripción hasta 500, precio y suplementos según la divisa, 10 grupos por producto y 30 opciones por grupo, con `min_choices` ≤ `max_choices` ≤ número de opciones. `409 too_many_sections` (50) y `409 too_many_products` (500), contando lo retirado.
- Precio máximo de un producto o suplemento, en unidades: 1000 en `EUR` y `USD`, 5000 en `PEN`, 20 000 en `MXN`, 1 000 000 en `CLP`, 2 000 000 en `ARS` y 5 000 000 en `COP`. En `CLP` y `COP` no se admiten decimales: `price_cents` y `price_delta_cents` son múltiplos de 100.
- El precio más los suplementos más caros que se pueden elegir a la vez no puede pasar de 2 147 483 647 céntimos.
- Incumplir cualquiera de esos límites da `400 invalid_request`. Lo guardado antes de cambiar de divisa no se toca, pero para volver a guardarlo debe cumplirlos.
- Otros errores: `404 section_not_found`, `404 product_not_found`, `404 option_not_found`, `409 request_conflict` si un identificador ya es de otra cosa. Una opción no puede pasar a otro grupo con el mismo identificador.

`ProductEnglish`:

```json
{
  "version": 3, "name_en": "Coffee", "description_en": null,
  "option_groups": [{ "id": "uuid", "name_en": "Type" }],
  "options": [{ "id": "uuid", "name_en": "Espresso" }]
}
```

- Un texto vacío o `null` deja el de español.
- `version` es la que se tradujo. Si otra persona ha guardado el producto después, `409 product_changed`. Traducir no cambia la versión.
- Los grupos y opciones que no se envían se quedan como estaban.
- Al cambiar un texto en español se borra su traducción, para no mostrar algo que ya no corresponde.

Fotos:
- La app genera `id`, igual en cada reintento. Un cambio de foto lleva otro. `409 request_conflict` si ya es de otro producto.
- `image` es un JPEG de 150 KB como máximo, en base64. La app la reduce antes de enviarla, y así quita también el lugar y la fecha que guardan las cámaras.

## Personal

`StaffEntry`: `{ "id", "name", "role", "is_active", "on_shift_since", "claimed_tasks": 0, "me": boolean }`

| Método y ruta | Petición | Respuesta |
|---|---|---|
| `GET /v1/manager/staff` | | `{ "staff": [StaffEntry] }`, primero los activos |
| `PUT /v1/manager/staff/{id}` | `{ "role", "is_active" }` | `StaffEntry` |
| `POST /v1/staff/leave` | Cualquier rol | `204` |

- `409 last_manager`: un local nunca se queda sin encargado activo.
- Desactivar, dejar el local o pasar a `station` termina el turno y deja libres sus avisos aceptados.
- Repetir `leave` da `403 not_staff`, porque ya no pertenece al local.
- `404 staff_not_found`.

## Pedidos

### `GET /v1/manager/orders/active`
`{ "server_time", "currency", "sessions": [OrderSession] }`, de la más antigua a la más reciente.

### `GET /v1/manager/orders/history?day=2026-12-24&cursor=…`
`{ "currency", "sessions": [OrderSession], "next_cursor": string | null }`, de la última cerrada a la primera, de 30 en 30. `day` es opcional, en hora de España, y se refiere al día en que se **cerró** la mesa. `cursor` se envía tal como se recibió.

`OrderSession`:

```json
{
  "id": "uuid", "status": "closed", "table_label": "Terraza 1",
  "created_at": "…", "confirmed_at": "…", "confirmed_by_name": "Marta",
  "closed_at": "…", "closed_by_name": "Marta", "rejected": false,
  "total_cents": 2450,
  "items": [{
    "id": "uuid", "order_id": "uuid", "ordered_at": "…", "served_at": "…",
    "name": "Café", "station": "bar", "quantity": 2, "unit_price_cents": 150,
    "status": "served", "notes": null,
    "options": [{ "group_name": "Tipo", "name": "Solo", "price_delta_cents": 0 }]
  }]
}
```

- `total_cents` excluye lo cancelado, que sí aparece en `items`.
- `rejected` indica que se rechazó sin llegar a confirmarse.
- Los nombres son `null` si no se conocen o la cuenta se borró. Una mesa con otro nombre aparece con el actual.
- El total es orientativo: el ticket oficial lo emite el TPV.

## Estadísticas

### `GET /v1/manager/stats?day=2026-12-24`
Cómo va un día en el local de `X-Merchant-Id`. `day` es opcional, en hora de España; por defecto, hoy. Quien lleva varios locales hace una petición por cada uno: la API comprueba en todas que es su encargado.

```json
{
  "server_time": "…", "merchant_name": "Bar Uno", "currency": "EUR", "day": "2026-12-24",
  "tables": 12, "rejected_tables": 1, "sales_cents": 24500,
  "units": 63, "cancelled_units": 2,
  "confirm_seconds": 95, "kitchen_seconds": 840, "bar_seconds": 260,
  "hours": [{ "hour": 13, "sales_cents": 8200 }],
  "top_products": [{ "name": "Café", "quantity": 14, "sales_cents": 2100 }],
  "week_ago": { "tables": 10, "sales_cents": 21000 },
  "now": { "tables": 3, "unconfirmed": 1, "sales_cents": 5400, "on_shift": 2, "late_tasks": 0 }
}
```

- Cuenta las mesas **cerradas** ese día, igual que el historial. Las rechazadas solo suman en `rejected_tables`, y lo cancelado solo en `cancelled_units`.
- `confirm_seconds` va del primer pedido a la confirmación. `kitchen_seconds` y `bar_seconds`, de pedir (o de confirmar la mesa, si fue después) a servir. Son medias por mesa y por artículo, y `null` si no hay datos.
- `hours` usa la hora en que se pidió y omite las que no tienen ventas. `top_products` son los 5 más pedidos.
- `week_ago` es el mismo día de la semana anterior. Si `day` es hoy, solo hasta esta misma hora.
- `now` es la situación actual y es `null` si `day` no es hoy. `sales_cents` es lo pedido en mesas confirmadas sin cerrar, que no está en el total del día. `late_tasks` cuenta los avisos que se retrasan: 2 minutos para confirmar y 3 para el resto.
- Solo incluye lo pedido con el QR. Los importes son orientativos.
