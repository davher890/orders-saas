# API de baja de correos

Para quien prepara un envío de correos a bares. La app no la usa. Los correos no salen de la API: aquí solo se crean los enlaces de baja y se guarda quién la ha pedido.

Un enlace de baja no da permiso para escribir a quien no lo ha dado.

## Preparar un envío
1. Justo antes de enviar, pide los enlaces de todos los destinatarios.
2. No escribas a quien salga en `unsubscribed`, y márcalo como «Baja» en todas las listas en las que esté.
3. Pon en cada correo el enlace de su destinatario, y de nadie más.

Si alguien responde «no me escribas más», pide un enlace para su dirección, ábrelo y pulsa el botón.

## Reglas comunes de las rutas internas
- Clave en `Authorization: Bearer <EMAIL_LINKS_KEY>`. Cómo crearla: [api/README.md](../api/README.md#baja-de-correos).
- 30 peticiones por minuto como máximo desde una misma dirección IP.

| Error | Cuándo |
|---|---|
| `400 invalid_request` | Alguna dirección está mal escrita, o hay más de 100. No se crea ningún enlace |
| `401 invalid_key` | Falta la clave o no es esa |
| `429 too_many_requests` | Demasiadas peticiones; reintentar al minuto |
| `503 email_links_disabled` | El Worker no tiene la clave |
| `503 try_again` | Fallo temporal de la base de datos; se puede reintentar |

## `POST /v1/internal/email-links`
```json
{ "emails": ["bar@example.com", "otro@example.com"] }
```
De 1 a 100 direcciones. Se guardan en minúsculas y las repetidas cuentan una vez.

Respuesta `200`:
```json
{
  "links": [{ "email": "bar@example.com", "url": "https://…/unsubscribe/<código>" }],
  "unsubscribed": ["otro@example.com"]
}
```
Cada llamada crea enlaces nuevos, y los anteriores siguen sirviendo. El código solo se ve en esta respuesta: la base de datos guarda su SHA-256.

## `GET /v1/internal/email-unsubscribes`
Todas las bajas, de la más antigua a la más reciente:
```json
{ "unsubscribed": [{ "email": "otro@example.com", "unsubscribed_at": "2026-12-29T09:00:00.000Z" }] }
```

## `/unsubscribe/{código}`
Página en HTML, sin clave ni sesión. No muestra la dirección de correo.

- `GET`: muestra el botón «Dejar de recibir correos». No guarda nada, porque los antivirus y algunos programas de correo abren los enlaces por su cuenta.
- `POST`: guarda la baja de esa dirección. Repetirlo conserva la primera fecha. No mira el cuerpo, así que sirve también para la baja en un clic de `List-Unsubscribe-Post` (RFC 8058).
- `404` si el código no existe o está incompleto.

La baja vale para la dirección, no para un envío, y la API no tiene forma de deshacerla.
