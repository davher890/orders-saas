# App

Proyecto Flutter con dos entradas:

- `lib/main_customer.dart`: web del cliente, que se abre desde el QR de la mesa en `/t/{qr_token}`. Para ponerla en marcha, ver el [README principal](../README.md#ponerlo-en-marcha).
- `lib/main.dart`: personal, en Android, iOS y web. En el navegador: `flutter run -d chrome --web-port 8081`.

`lib/customer/` es solo del cliente y `lib/shared/` es de los dos. El código del personal nunca importa `lib/customer/`, ni al revés.

## Web del cliente

- **Estado:** todo está en `customer_controller.dart`: carta, carrito, envío y mesa.
- **Envío:** la clave del móvil y la petición exacta se guardan en localStorage antes del primer intento. Los reintentos mandan los mismos datos con la misma clave. A los 15 minutos, pregunta antes de seguir.
- **Aspecto:** colores, letra y tamaños están en `lib/shared/theme.dart`. `web/index.html` repite algunos colores para el mensaje de carga.
- **Privacidad:** la dirección de la mesa contiene el código del QR. Por eso `web/index.html` y `web/_headers` (lo lee Cloudflare) piden no indexar y no enviar `Referer`. `web/robots.txt` no debe bloquear nada, o los buscadores no verían el `noindex`.

## App del personal

- **Estado:** `staff_controller.dart` reúne turno, avisos y mesas; `station_queue.dart`, la cola de cocina o barra. Cada lista es un `Feed` (`feed.dart`): consulta cada 5 segundos solo si está a la vista, nunca dos veces a la vez, y descarta lo que se pidió antes de la última acción.
- **Sesión:** `staff_session.dart` renueva la clave una sola vez aunque fallen varias peticiones. Perder la conexión no cierra la sesión. Se guarda cifrada en Android y en el llavero en iOS. En la web va en localStorage sin cifrar: usa solo navegadores del local.
- **«Listo» y «Entregado»:** esperan 5 segundos por si hay que deshacerlos, porque la API no permite volver atrás (`undo_window.dart`). Se envían antes si se cambia de pantalla, se cierra la sesión o la app pasa a segundo plano. «Entregado», también antes de terminar el turno; si no llega, el turno sigue abierto.
- **Avisos:** suenan y vibran solo con la app abierta. En el navegador, solo después de tocar la página una vez; en iPhone, el navegador no vibra. La pantalla no se apaga en las tablets de cocina y barra (en la web hace falta HTTPS o localhost).
- **Código nativo:** sonido, vibración y pantalla encendida están en `MainActivity.kt` y `AppDelegate.swift`.

### En un móvil Android, contra la API local

Con la depuración USB activada y el móvil conectado, o con el emulador en marcha:

```bash
adb reverse tcp:8787 tcp:8787
flutter run
```

`adb reverse` hace que `localhost:8787` del móvil llegue a la API de este ordenador. Se pierde al desconectar el móvil. Todavía no se ha probado en un móvil real.

En el emulador también vale `flutter run --dart-define=API_URL=http://10.0.2.2:8787`.

Android e iOS no aplican sus reglas de HTTP sin cifrar a las conexiones de Flutter. Por eso lo comprueba la app: una versión `release` para móvil sin `API_URL` con `https://` no se conecta y lo dice en pantalla.

```bash
flutter build apk --release --dart-define=API_URL=https://...
```

## Compilar y publicar

La web del personal se compila igual, con `-t lib/main.dart -o build/web_staff`. La del cliente:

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
