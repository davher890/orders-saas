# App

Proyecto Flutter con dos entradas:

- `lib/main_customer.dart`: web del cliente, que se abre desde el QR de la mesa en `/t/{qr_token}`. Para ponerla en marcha, ver el [README principal](../README.md#ponerlo-en-marcha).
- `lib/main.dart`: personal, en Android, iOS y web. Por ahora solo comprueba si la API responde: `flutter run -d chrome --web-port 8080`.

`lib/customer/` es solo del cliente y `lib/shared/` es de los dos. El código del personal nunca importa `lib/customer/`, ni al revés.

## Web del cliente

- **Estado:** todo está en `customer_controller.dart`: carta, carrito, envío y mesa.
- **Envío:** la clave del móvil y la petición exacta se guardan en localStorage antes del primer intento. Los reintentos mandan los mismos datos con la misma clave. A los 15 minutos, pregunta antes de seguir.
- **Aspecto:** colores, letra y tamaños están en `lib/shared/theme.dart`. `web/index.html` repite algunos colores para el mensaje de carga.
- **Privacidad:** la dirección de la mesa contiene el código del QR. Por eso `web/index.html` y `web/_headers` (lo lee Cloudflare) piden no indexar y no enviar `Referer`. `web/robots.txt` no debe bloquear nada, o los buscadores no verían el `noindex`.

## Compilar y publicar

```bash
flutter build web --release --no-web-resources-cdn -t lib/main_customer.dart \
  -o build/web_customer --dart-define=API_URL=https://...
```

- **`--no-web-resources-cdn`:** sirve el motor gráfico desde nuestro dominio y no desde gstatic.com. Ahorra una conexión y no envía a Google la IP del cliente. Para comprobarlo, `build/web_customer/index.html` debe contener `"useLocalCanvasKit":true`.
- **Alojamiento:** cualquier ruta sin archivo debe devolver `index.html`, y el origen de la web debe estar en `ALLOWED_ORIGINS` de la API.
- **Caché del navegador:** dejar la de Cloudflare por defecto, que comprueba cada archivo en cada visita. No marcar archivos como `immutable`: su nombre no cambia entre versiones. `--web-content-hash` (Flutter 3.50) lo cambia en `main.dart.js` y `assets/`, pero no en `canvaskit/`. Antes de usarlo con `immutable`, un archivo que falte debe devolver 404 y no `index.html`, o el navegador podría guardar el equivocado durante un año.

## Fuentes

`assets/fonts/` tiene Roboto, del SDK de Flutter, reducida a caracteres latinos. Sin ella, Flutter la descarga de Google antes de mostrar texto. Un carácter que no esté, como un emoji en una nota, todavía hace que descargue una fuente de fonts.gstatic.com.

Se generaron así, igual para `Roboto-Bold.ttf`:

```bash
hb-subset --no-hinting --layout-features+=tnum --output-file=assets/fonts/Roboto-Regular.ttf \
  --unicodes="U+0020-007E,U+00A0-017F,U+2010-2015,U+2018-201F,U+2022,U+2026,U+2039,U+203A,U+20AC,U+2122,U+2212" \
  <flutter>/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf
```
