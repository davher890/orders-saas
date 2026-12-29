# API del personal

Contrato entre `api/` y la app del personal en `app/`. Las reglas comunes (JSON, importes, fechas, forma de los errores) están en [api.md](api.md). Si cambia, se actualiza aquí en el mismo cambio.

## Acceso

- El personal entra con correo y contraseña a través de la API, que usa Supabase Auth. La app nunca llama a Supabase.
- Todas las rutas llevan `Authorization: Bearer <access_token>` y `X-Merchant-Id` con el local elegido.
- **Tener cuenta en Supabase no da acceso.** En cada petición se comprueba que la persona es personal activo del local indicado. De ahí sale su rol, nunca de la petición.
- La API valida la clave con Supabase y puede guardar el resultado hasta 60 segundos. Desactivar a alguien en `staff_members` surte efecto al momento.
- Todas las respuestas llevan `Cache-Control: no-store`.
- Un recurso de otro local responde igual que uno que no existe: `404`.

| Rol | Puede |
|---|---|
| `station` | Ver y preparar las colas de cocina y barra |
| `waiter` | Turno, avisos, mesas, y ver y preparar la cola de barra |
| `manager` | Todo lo anterior, y completar o liberar avisos de otros |

Entrar, renovar la clave, salir, crear cuenta y elegir local están en [api-panel.md](api-panel.md).

### `GET /v1/staff/me`
`200` con `StaffMember`:

```json
{
  "id": "uuid", "name": "Camarera de prueba", "role": "waiter",
  "merchant_name": "Bar La Gaviota Inventada", "currency": "EUR",
  "on_shift_since": "2026-12-23T20:30:00Z"
}
```

`currency` es la [divisa del local](api.md#reglas-comunes). La llevan todas las respuestas con importes.

## `PUT /v1/staff/shift`
`{ "on_shift": true }`. Solo `waiter` y `manager`. Responde `200` con `{ "on_shift_since": string | null, "released_tasks": 0 }`.

Terminar el turno deja libres los avisos aceptados y no terminados. Repetir la petición no tiene efecto.

## `PUT /v1/staff/orders-pause`
`{ "minutes": 20 }`, de 0 a 120. Todos los roles. Responde `200` con `{ "orders_paused_until": string | null }`.

- Los clientes ven la carta, pero no pueden pedir hasta esa hora: `423 not_accepting_orders`. Lo ya pedido sigue igual.
- Se cuenta desde ahora: repetirlo cambia la hora de fin. Con `0` se reanudan los pedidos.
- Al llegar la hora se reanudan solos.
- La hora también va en `orders_paused_until` de `GET /v1/staff/tasks` y de `GET /v1/staff/stations/{station}/items`: `null` si no hay pausa.

## Avisos
Solo `waiter` y `manager`. Verlos no exige estar en turno; aceptarlos, sí.

### `GET /v1/staff/tasks`

```json
{
  "server_time": "2026-12-23T20:31:00Z",
  "currency": "EUR",
  "orders_paused_until": null,
  "tasks": [{
    "id": "uuid", "kind": "deliver", "station": "bar", "status": "open",
    "session_id": "uuid", "table_label": "Terraza 1",
    "created_at": "2026-12-23T20:30:00Z",
    "claimed_by": null,
    "payment_method": null, "total_cents": null,
    "items": [{ "id": "uuid", "name": "Café", "quantity": 2, "options": ["Solo"], "notes": null, "first_order_of_new_phone": false }]
  }]
}
```

- `kind` es `confirm_session`, `deliver` o `bill` (piden la cuenta). `station` solo tiene valor en `deliver`.
- `payment_method` (`card` o `cash`) y `total_cents` solo tienen valor en `bill`, que no lleva `items`. Se termina cerrando la mesa y se cancela si vuelven a pedir.
- `status` es `open` o `claimed`. `claimed_by` es `{ "id", "name", "me": boolean }` o `null`. `name` es `null` si se borró la cuenta.
- `items` son los artículos por confirmar o por llevar. `first_order_of_new_phone` significa lo mismo que en el detalle de la mesa; en `confirm_session` siempre es `false`.
- Del más antiguo al más reciente. La antigüedad se calcula con `server_time`, no con el reloj del móvil.

### `POST /v1/staff/tasks/{id}/claim`
`200` con el aviso y sus artículos en ese momento, y `currency`. Repetirlo quien ya lo tiene también da `200`.
Errores: `409 already_claimed` con `claimed_by: { "id", "name" }`, `409 task_finished`, `409 not_on_shift`, `404 task_not_found`. El turno se comprueba primero.

### `POST /v1/staff/tasks/{id}/release`
`200` con `{ "task_id" }`. Si ya había otra entrega libre de la misma mesa y puesto, se unen y devuelve el identificador de la que queda. Liberar un aviso que ya está libre, o cancelado porque se cerró la mesa, da `200`.
Errores: `409 claimed_by_other` (salvo encargado), `409 task_finished`, `404 task_not_found`.

### `POST /v1/staff/tasks/{id}/complete`
Solo entregas. Sus artículos pasan a `served`. `200` con `{ "task_id" }`, también si ya estaba terminada.
Errores: `409 not_claimed`, `409 claimed_by_other` (salvo encargado), `409 task_finished` si se canceló, `409 wrong_kind` en `confirm_session` y `bill`, `404 task_not_found`.

## Avisos en el móvil
Un aviso libre se envía como notificación a los móviles que la tengan activada: al momento, a los 30 s, a los 60 s, a los 2 min y después cada 2 min, hasta los 28. La reciben los `waiter` y `manager` en turno y, desde los 2 min, también los `manager` fuera de turno. Se detiene cuando alguien acepta el aviso, y empieza de nuevo si queda libre otra vez o si se le une un plato.

La notificación solo es una ayuda: la lista de avisos es la de `GET /v1/staff/tasks`. Lleva la mesa, qué hacer y el nombre del local, nunca notas, productos ni importes.

Solo `waiter` y `manager`, menos `remove`, que admite todos los roles.

### `GET /v1/staff/push`
`200` con `{ "public_key": string | null }`, la clave para suscribir el navegador. Con `null`, los avisos no están configurados y la app no los ofrece.

### `PUT /v1/staff/push`
`{ "endpoint", "p256dh", "auth", "language"? }`. Los tres primeros, tal como los da el navegador, en base64url sin `=`. `204`. Activa los avisos de este local en este móvil; repetirlo actualiza las claves y el idioma.

- `language` es `es` o `en`: el idioma en que se escriben los avisos de este móvil. Si falta, `es`, aunque antes fuera otro. Vale para todos los locales de esa persona en este móvil, así que al cambiar de idioma basta con repetir la petición en el local actual.
- Si antes usaba el móvil otra persona, deja de recibir ahí los suyos, en todos sus locales.
- Se desactivan solos al dejar el local, al ser desactivado, con un código nuevo o al salir sin cuenta.
- `400 invalid_request` si están mal formados, `language` es otro o `endpoint` no es de Google, Apple, Mozilla o Microsoft.

### `POST /v1/staff/push/remove`
`{ "endpoint" }`. `204`, también si no estaba. Solo para este local.

### `POST /v1/staff/push/test`
`{ "endpoint" }`. Envía un aviso de prueba a ese móvil a los 5 s, para dar tiempo a bloquearlo, si es de quien lo pide y está activado en este local. Sale aunque el móvil corte la conexión.

`200` con `{ "sent": boolean }`: `true` si el servicio del navegador lo ha aceptado. Responde después de enviarlo, normalmente en algo más de 5 s y como mucho en unos 15; si no hay nada que enviar, al momento. `429 too_many_requests` con más de 5 por minuto.

### Contenido
```json
{
  "web_push": 8030,
  "notification": {
    "title": "Terraza 8", "body": "Llevar de cocina · espera 2 min · Taberna La Alpargata Verde",
    "lang": "es", "dir": "ltr", "tag": "<id del aviso>", "renotify": true,
    "navigate": "https://…/login", "silent": false
  }
}
```
El texto y `lang` van en el idioma de cada móvil; los nombres de la mesa y del local no cambian.

| `es` | `en` |
|---|---|
| Confirmar mesa | Table to confirm |
| Llevar de cocina | Pick up from the kitchen |
| Llevar de barra | Pick up from the bar |
| Piden la cuenta | Bill requested |
| espera 30 s, espera 2 min | waiting 30 s, waiting 2 min |
| Aviso de prueba: Los avisos llegan a este móvil | Test alert: Alerts reach this phone |

`body` empieza por qué hacer. Las repeticiones añaden cuánto espera el cliente. Al final va siempre el nombre del local, recortado si pasa de 80 caracteres. `tag` es `test` en el de prueba.

## Mesas
Solo `waiter` y `manager`.

### `GET /v1/staff/tables`

```json
{
  "server_time": "…",
  "currency": "EUR",
  "tables": [{
    "id": "uuid", "label": "Terraza 1",
    "session": {
      "id": "uuid", "status": "open", "payment_method": null, "created_at": "…", "opened_at": "…", "last_order_at": "…",
      "counts": { "pending": 1, "preparing": 0, "ready": 2, "served": 3 },
      "total_cents": 2450,
      "has_new_phone_order": false,
      "waiting_tasks": 1
    }
  }]
}
```

`session` es `null` si la mesa está libre. Orden natural por nombre: «Terraza 2» antes que «Terraza 10». `waiting_tasks` cuenta los avisos sin terminar.

### `GET /v1/staff/sessions/{id}`

```json
{
  "server_time": "…",
  "currency": "EUR",
  "session": { "id": "uuid", "status": "open", "payment_method": null, "table_label": "Terraza 1", "created_at": "…", "opened_at": "…", "closed_at": null },
  "items": [{
    "id": "uuid", "order_id": "uuid", "ordered_at": "…",
    "name": "Café", "category": "drink", "station": "bar", "quantity": 2,
    "unit_price_cents": 150, "status": "pending", "notes": null,
    "options": [{ "group_name": "Tipo", "name": "Solo", "price_delta_cents": 0 }],
    "first_order_of_new_phone": false
  }],
  "total_cents": 300
}
```

`first_order_of_new_phone` marca el primer pedido de un móvil que se unió con la mesa ya confirmada, por si alguien pide desde fuera. No se apaga; en cambio, `has_new_phone_order` de la lista de mesas se apaga cuando ese pedido se sirve o se cancela.

`total_cents` excluye los cancelados, que sí aparecen en `items`.

### `POST /v1/staff/sessions/{id}/confirm`
Abre la mesa y termina su aviso, lo haya aceptado quien lo haya aceptado. `200` con `{ "status": "open" }`, también si ya estaba abierta. `409 session_closed`, `404 session_not_found`.

### `POST /v1/staff/sessions/{id}/reject`
Solo mesas `pending`. Cierra la sesión y cancela sus artículos. `200` con `{ "status": "closed" }`, también si ya estaba rechazada. `409 not_pending` si ya se confirmó.

### `POST /v1/staff/sessions/{id}/move`
`{ "table_id": "uuid" }`. Pasa el grupo a una mesa libre, con sus pedidos, avisos y móviles. `200` con `{ "table_label": "Terraza 2" }`, también si ya estaba en ella.

- Vale con la mesa por confirmar, abierta o con la cuenta pedida. No junta dos grupos.
- Errores: `409 table_in_use` si está ocupada, `404 table_not_found` si no existe o está retirada, `409 session_closed` y `404 session_not_found`.

### `POST /v1/staff/sessions/{id}/close`
`{ "cancel_item_ids": ["uuid"] }`, opcional. `200` con `{ "status": "closed" }`, también si ya estaba cerrada.

- Si queda algún artículo sin servir que no está en la lista: `409 unserved_items` con `items: [{ "id", "name", "quantity", "status" }]`. La app los muestra y, si el camarero acepta, repite con esos identificadores. También puede enviar desde el principio los que ya ha mostrado.
- Si entra un pedido mientras decide, se rechaza otra vez con la lista nueva. Así nada se cancela sin que lo haya visto.
- `409 not_confirmed` si la mesa sigue `pending`: hay que confirmarla o rechazarla.

### `POST /v1/staff/items/cancel`
`{ "item_id": "uuid", "remaining": 0 }`. Deja `remaining` unidades del artículo y cancela el resto; `0` lo cancela entero. `200` con `{ "id", "remaining" }`.

- Se indica lo que debe quedar, no lo que se quita: repetir, o que dos personas quiten lo mismo a la vez, no descuenta dos veces.
- Las unidades canceladas de una línea que sigue viva pasan a otra línea `cancelled`, con sus opciones y su nota. Así las ven el cliente, el historial y las estadísticas.
- Si la entrega se queda sin nada que llevar, su aviso se cancela, aunque alguien lo haya aceptado.
- También sirve en mesas sin confirmar, que siguen pendientes de confirmar.
- `409 already_served` si ya se ha servido, `409 item_changed` si quedan menos unidades de las indicadas, `409 session_closed`, `404 item_not_found`.

## Cocina y barra

### `GET /v1/staff/stations/{station}/items`
`station` es `kitchen` o `bar`. Un `waiter` solo puede ver `bar`: `403 forbidden` en otro caso.

```json
{
  "server_time": "…",
  "orders_paused_until": null,
  "items": [{
    "id": "uuid", "order_id": "uuid", "session_id": "uuid", "table_label": "Terraza 1",
    "arrived_at": "…", "status": "pending", "name": "Café", "quantity": 2,
    "options": [{ "group_name": "Tipo", "name": "Solo" }], "notes": null
  }]
}
```

- Solo mesas confirmadas. Del más antiguo al más reciente según la llegada al puesto.
- Incluye los `ready` hasta que se sirven.

### `POST /v1/staff/items/start` y `POST /v1/staff/items/ready`
`{ "item_ids": ["uuid"] }`, de 1 a 100. `200` con `{ "items": [{ "id", "status" }] }` y el estado actual de cada uno.

- Se puede pasar de `pending` a `ready` directamente.
- Los que ya habían avanzado no cambian, así que repetir es seguro. Un artículo cancelado vuelve como `cancelled`.
- La respuesta sigue el orden enviado, sin repetidos.
- `404 item_not_found` (también si la mesa no está confirmada) o `403 forbidden` rechazan la petición entera.

## Errores comunes

| Código | Cuándo |
|---|---|
| `400 invalid_request` | Datos mal formados |
| `401 session_expired` | Falta la clave, no es válida o ha caducado: la app la renueva una vez y repite |
| `403 not_staff` | La cuenta no es personal activo de ese local |
| `403 forbidden` | El rol no permite esa acción |
| `503 try_again` | Fallo temporal de la base de datos o de Supabase; se puede reintentar |

Todas las acciones se pueden repetir sin efecto doble.
