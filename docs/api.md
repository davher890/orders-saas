# API del cliente

Contrato entre `api/` y `app/`. Si cambia, se actualiza aquí en el mismo cambio.

## Reglas comunes
- JSON en `snake_case`. Importes en céntimos enteros. Fechas en ISO 8601 con zona horaria.
- `currency` es la divisa del local: `EUR`, `USD`, `MXN`, `COP`, `CLP`, `ARS` o `PEN`. Los importes van en centésimas en **todas**, también en `CLP` y `COP`, que se usan sin decimales: 1000 pesos son `100000`. Si falta, porque la respuesta es de una versión anterior de la API, es `EUR`.
- El móvil genera una clave por cada `qr_token`: 32 bytes aleatorios en base64url sin relleno (43 caracteres). La guarda antes del primer envío y la manda en `Authorization: Bearer <clave>`, nunca en la URL. La API solo guarda su SHA-256.
- Tras un `410`, el móvil descarta la clave y genera otra.
- Los errores tienen la forma `{ "error": "<código>" }`, con datos adicionales si se indica.
- `Name` es `{ "es": string, "en": string | null }`.

## `GET /v1/t/{qr_token}/menu`
Sin clave. `Cache-Control: public, max-age=30`.

```json
{
  "merchant": { "name": "Bar La Gaviota Inventada", "currency": "EUR" },
  "table": { "label": "Terraza 1" },
  "accepting_orders": true,
  "orders_paused_until": null,
  "sections": [{
    "id": "uuid", "name": { "es": "Bebidas", "en": "Drinks" },
    "products": [{
      "id": "uuid", "name": { "es": "Café", "en": "Coffee" },
      "description": { "es": null, "en": null },
      "category": "drink", "price_cents": 150,
      "allergens": ["milk"], "is_available": true, "photo_id": null,
      "option_groups": [{
        "id": "uuid", "name": { "es": "Tipo", "en": "Type" },
        "min_choices": 1, "max_choices": 1,
        "options": [{
          "id": "uuid", "name": { "es": "Solo", "en": "Espresso" },
          "price_delta_cents": 0, "allergens": [], "is_available": true
        }]
      }]
    }]
  }]
}
```

Solo incluye secciones y productos activos, por posición. Los agotados aparecen con `is_available: false`. Las secciones sin productos se omiten.

`accepting_orders` es `false` si no hay camarero ni encargado en turno, o si el personal ha pausado los pedidos. En ese segundo caso, `orders_paused_until` dice hasta cuándo.

Los alérgenos de una opción se suman a los del producto cuando se elige.

Lo que el bar no ha traducido llega con `en: null`, y la web lo muestra en español. Los pedidos guardan siempre los nombres en español; la web los traduce con la carta.

## `GET /v1/photos/{photo_id}`
Sin clave. Devuelve la foto de un producto en JPEG, de 150 KB como máximo, o `404 photo_not_found`. `Cache-Control: public, max-age=31536000, immutable`: al cambiar la foto cambia su identificador.

Cloudflare guarda en su red lo que la API marca como público, que son la carta y las fotos. El resto de respuestas lleva `no-store`.

## `POST /v1/t/{qr_token}/orders`
Con clave. Crea la sesión pendiente o se une a la activa.

```json
{
  "client_request_id": "uuid",
  "expected_total_cents": 500,
  "currency": "EUR",
  "items": [
    { "product_id": "uuid", "quantity": 2, "option_ids": ["uuid"], "notes": "Sin hielo" }
  ]
}
```

- De 1 a 30 líneas, cantidad de 1 a 20, y notas de hasta 200 caracteres. `option_ids` y `notes` son opcionales.
- Las notas se recortan, y el límite cuenta caracteres Unicode. No se admiten campos desconocidos, opciones repetidas ni cuerpos de más de 64 KB.
- `expected_total_cents` es el total de este pedido, no el de la mesa.
- `currency` es opcional: la de la carta que ha visto el cliente. Si ya no es la del local, `409 menu_changed`. Sin ella, el pedido se acepta como antes.
- El orden de `items` se conserva.
- Respuesta: `201` si se crea y `200` si es un reintento, con `{ "order_id": "uuid", "view": SessionView }`. Un reintento devuelve el pedido original aunque la sesión ya esté cerrada.

## `POST /v1/t/{qr_token}/join`
Con clave y sin cuerpo. Une el móvil a la sesión activa. Repetirlo no tiene efecto. Responde `200` con `SessionView`, o `404 no_active_session`.

## `GET /v1/session`
Con clave. Responde `200` con `SessionView`, `404 session_not_found` si la clave no se ha usado, o `410 session_closed`. `Cache-Control: no-store`.

El `410` incluye `review_url`: el enlace para dejar una reseña en Google, o `null` si el bar no lo ha puesto o si la mesa se rechazó sin confirmarla.

## `POST /v1/session/bill`
Con clave. Cuerpo: `{ "payment_method": "card" | "cash" }`. Avisa al personal de que la mesa quiere pagar. No se paga nada en la app.

- Responde `200` con `SessionView`.
- Puede pedirla cualquier móvil de la mesa. Repetirlo solo cambia la forma de pago: nunca hay más de un aviso.
- Un pedido nuevo la anula: la sesión vuelve a `open`, `payment_method` a `null` y se cancela el aviso, aunque alguien lo haya aceptado. Reintentar un pedido anterior no la anula.
- Errores: `409 not_confirmed` si el camarero no ha confirmado la mesa, `404 session_not_found` y `410 session_closed`.

## `SessionView`

```json
{
  "session": {
    "id": "uuid", "status": "pending", "payment_method": null, "created_at": "2026-12-23T20:30:00Z",
    "merchant_name": "Bar La Gaviota Inventada", "currency": "EUR", "table_label": "Terraza 1"
  },
  "items": [{
    "id": "uuid", "order_id": "uuid", "product_id": "uuid", "name": { "es": "Café", "en": "Coffee" },
    "category": "drink", "quantity": 2, "unit_price_cents": 150, "status": "pending",
    "options": [{ "group_name": "Tipo", "name": "Solo", "price_delta_cents": 0 }],
    "notes": null, "mine": true, "created_at": "2026-12-23T20:30:00Z"
  }],
  "total_cents": 300
}
```

- `session.status`: `pending`, `open`, `bill_requested` o `closed`.
- `session.payment_method`: `card` o `cash` desde que piden la cuenta; `null` si no.
- `items[].status`: `pending`, `preparing`, `ready`, `served` o `cancelled`.
- Incluye los artículos de todos los móviles de la mesa. `mine` indica si los pidió este.
- `session.table_label` es la mesa actual del grupo: el personal puede haberlo cambiado de mesa. Sus móviles siguen usando el QR que escanearon, y lo que piden va a su sesión.
- `product_id`, `category` y las opciones sirven para repetir bebidas. El producto puede haber salido ya de la carta.
- `name.es` se copia al pedir; `name.en` es el nombre actual del producto. Las opciones elegidas solo están en español.
- `unit_price_cents` incluye los suplementos. `total_cents` excluye los cancelados.

## Errores

| Código | Cuándo |
|---|---|
| `400 invalid_request` | Datos mal formados o fuera de límites |
| `401 missing_token` | Falta la clave o no tiene el formato correcto |
| `404 table_not_found` | El QR no existe, se ha renovado o la mesa está inactiva |
| `409 menu_changed` | Ha cambiado la carta. Incluye `changes: [{ "product_id", "reason" }]` y `current_total_cents` (`null` si algo no se puede pedir) |
| `409 not_confirmed` | Se pide la cuenta de una mesa sin confirmar |
| `409 request_conflict` | Otro móvil ya usó ese `client_request_id` |
| `410 session_closed` | La sesión de esta clave está cerrada o es de otro local |
| `423 not_accepting_orders` | No hay camarero ni encargado en turno, o el personal ha pausado los pedidos. Reintentar un pedido ya creado sí responde `200` |
| `503 try_again` | Bloqueo temporal; se puede reintentar con los mismos datos |

`reason` es `unavailable`, `price_changed` u `options_changed`.

Sobre `menu_changed`:
- No se guarda nada, así que se puede reenviar con el mismo `client_request_id` cuando el cliente confirme.
- Si solo cambia el total y el pedido tiene varios productos distintos, `changes` está vacío: la API no puede saber cuál cambió.
- Si ha cambiado la divisa, `changes` también está vacío y `current_total_cents` es el total en la nueva, aunque el número sea el mismo. Si además hay algo que no se puede pedir, se responde solo con eso, como siempre.
- La carta puede estar guardada 30 segundos en el navegador. Para recargarla de verdad se añade un parámetro cualquiera a la URL.

Un `qr_token` que no es un UUID devuelve `400`, no `404`. El cliente ve lo mismo en ambos casos: QR no válido.
