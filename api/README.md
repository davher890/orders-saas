# API

Contrato de las rutas: [docs/api.md](../docs/api.md). Para ponerla en marcha, ver el [README principal](../README.md#ponerlo-en-marcha).

## Pruebas
`npm test` necesita la base de datos local en marcha. Cada archivo de pruebas crea su propia base de datos `orders_test_*` y la borra al terminar. Nunca usan `orders_dev`.

## Hyperdrive
El `id` de `wrangler.jsonc` es provisional. Antes del primer despliegue hay que crear la configuración **sin caché de consultas** y poner su `id`:
```bash
npx wrangler hyperdrive create orders-api --connection-string="<cadena de conexión>" --caching-disabled
```
La caché viene activada por defecto y devolvería sesiones, turnos y precios antiguos.
