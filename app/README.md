# App

Una sola web para todos, con una única entrada, `lib/main.dart`:

- `/t/{qr_token}`: cliente. Es a donde lleva el QR de la mesa.
- `/login` y cualquier otra dirección: personal. En la web publicada, `/` es la portada (`web/landing.html`), que no usa Flutter; con `flutter run` y en el móvil, `/` lleva a `/login`. La dirección anterior, `/entrar`, sigue llevando a `/login`: la usan marcadores, webs instaladas y avisos ya enviados.

```bash
flutter run -d chrome --web-port 8080
```

`lib/start_web.dart` mira la dirección y descarga solo la parte que hace falta. En Android e iOS (`lib/start_phone.dart`) solo está la app del personal.

`lib/customer/` es solo del cliente y `lib/shared/` es de los dos. El código del personal nunca importa `lib/customer/`, ni al revés.

## Web del cliente

- **Estado:** todo está en `customer_controller.dart`: carta, carrito, envío y mesa.
- **Envío:** la clave del móvil y la petición exacta se guardan en localStorage antes del primer intento. Los reintentos mandan los mismos datos con la misma clave. A los 15 minutos, pregunta antes de seguir.
- **Aspecto:** colores, letra y tamaños están en `lib/shared/theme.dart`. El rojo vermut es para la marca y los enlaces, nunca para avisar: `test/theme_test.dart` comprueba el contraste. Si cambias un color, cámbialo también en `web/index.html`, `web/manifest.json`, `scripts/make-icons.swift` (los iconos) y las pantallas de inicio de `android/` e `ios/`.
- **Privacidad:** la dirección de la mesa contiene el código del QR. Por eso `web/index.html` y `web/_headers` (lo lee Cloudflare) piden no indexar y no enviar `Referer`. Solo la portada (`/` y `/landing/`) se puede indexar. `web/robots.txt` no debe bloquear nada, o los buscadores no verían el `noindex`.

## Portada

`web/landing.html` y `web/landing/` son la página pública de presentación: HTML y CSS, sin nada de fuera. Quien tiene una sesión del personal guardada en ese navegador pasa directo a `/login`: un script al principio de la página comprueba que existe, con la clave de `StaffSession.storageKey`. Si cambia una, hay que cambiar la otra; `test/landing_test.dart` lo comprueba.

Las letras son Fraunces y Source Sans 3, tal como las sirve Google Fonts, con su licencia OFL al lado.

## App del personal

- **Entrada:** `entry.dart` decide qué se ve antes de trabajar: entrar, crear cuenta, dar el nombre, aceptar una invitación o elegir bar. Al entrar en un bar crea un `MerchantAccess`, que añade `X-Merchant-Id` a cada petición, y un `StaffController`. Al cambiar de bar se tiran los dos: lo que llegue tarde del anterior no se muestra.
- **Bar elegido:** no va en la dirección. Se recuerda en el dispositivo y, en el navegador, también en cada pestaña.
- **Estado:** `staff_controller.dart` reúne turno, avisos y mesas; `station_queue.dart`, la cola de cocina o barra. Cada lista es un `Feed` (`feed.dart`): consulta cada 5 segundos solo si está a la vista, nunca dos veces a la vez, y descarta lo que se pidió antes de la última acción.
- **Sesión:** `staff_session.dart` renueva la clave una sola vez aunque fallen varias peticiones. Perder la conexión no cierra la sesión. Se guarda cifrada en Android y en el llavero en iOS. En la web va en localStorage sin cifrar: usa solo navegadores del local.
- **Idioma:** español o inglés, guardado en el dispositivo aparte del idioma del cliente (`chosen_language.dart`). Los textos se escriben con `tr(es, en)` al construir la pantalla; si se guardan, como `LocalText`. `test/staff/untranslated_test.dart` falla si alguno se queda sin traducir.
- **«Listo» y «Entregado»:** esperan 5 segundos por si hay que deshacerlos, porque la API no permite volver atrás (`undo_window.dart`). Se envían antes si se cambia de pantalla, se cierra la sesión o la app pasa a segundo plano. «Entregado», también antes de terminar el turno; si no llega, el turno sigue abierto.
- **Avisos con la app abierta:** suenan y vibran al consultar la lista. En el navegador, solo después de tocar la página una vez; en iPhone, el navegador no vibra. La pantalla no se apaga en las tablets de cocina y barra (en la web hace falta HTTPS o localhost).
- **Avisos con el móvil bloqueado:** solo en la web. `push_alerts.dart` pide permiso, registra el móvil en la API y lo da de baja al cerrar sesión; `web/push-sw.js` enseña el aviso. En iPhone hace falta abrir la web desde la pantalla de inicio. Si la API no tiene clave (`public_key` nula), no aparece nada.
- **`web/index.html` no usa `flutter_bootstrap_js`:** registraría en cada visita un service worker de Flutter que ocuparía el lugar de `push-sw.js`, y los avisos dejarían de llegar.
- **Código nativo:** sonido, vibración, pantalla encendida, compartir e imprimir están en `MainActivity.kt` y `AppDelegate.swift`.

### Panel de gestión

Está en `lib/staff/manager/` y solo lo ven los encargados. `manager_controller.dart` tiene sus datos y acciones, y `ui/`, las pantallas.

| Dirección | Pantalla |
|---|---|
| `/login`, `/sign-up` | Entrar y crear cuenta |
| `/invite#<token>` | Invitación. El token se quita de la barra al aceptarla o dejarla |
| `/merchants`, `/merchants/new` | Elegir y crear bar |
| `/tasks`, `/tables`, `/kitchen`, `/bar` | Servicio |
| `/manage` | Resumen, y lo que falta en un bar nuevo |
| `/manage/tables`, `/manage/staff` | Mesas y QR, y personal |
| `/manage/menu/<sección>/<producto>` | Carta. `new` en lugar del producto crea uno |
| `/manage/orders`, `/manage/orders/history?day=2026-12-24` | Pedidos en curso e historial |

- **Enlaces:** los QR y las invitaciones llevan a la misma dirección desde la que se abre el panel. En la app de Android e iOS, a la de `--dart-define=WEB_URL=https://...` (por defecto, `http://localhost:8080`). Mientras apunten a este ordenador, la app avisa. **Los QR definitivos se imprimen desde la web ya publicada:** uno impreso con otra dirección no sirve.
- **Imprimir:** `table_qr.dart` crea una página HTML y la imprime el navegador, Android o iOS.
- **Guardar un producto:** los identificadores se crean una vez por formulario, así que reintentar no duplica. Si otra persona lo ha guardado antes, se enseñan las diferencias y no se pierde lo escrito.
- **Falta:** recuperar la contraseña, verificar el correo y borrar la cuenta.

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

```bash
scripts/build-web.sh
```

Desde la raíz. Deja en `build/web` la web que se publica junto a la API. Ver [Desplegar en Cloudflare](../README.md#desplegar-en-cloudflare).

- **`API_URL` vacía:** la API está en la misma dirección que la web.
- **`--no-web-resources-cdn`:** sirve el motor gráfico desde nuestro dominio y no desde gstatic.com. Ahorra una conexión y no envía a Google la IP del cliente. Para comprobarlo, `build/web/index.html` debe contener `"useLocalCanvasKit":true`.
- **Alojamiento:** `/` devuelve la portada, `landing.html`, sin redirigir (`web/_redirects`). Cualquier otra ruta sin archivo devuelve `index.html`, que es la app (`api/wrangler.jsonc`).
- **Caché del navegador:** dejar la de Cloudflare por defecto, que comprueba cada archivo en cada visita. No marcar archivos como `immutable`: su nombre no cambia entre versiones. `--web-content-hash` (Flutter 3.50) lo cambia en `main.dart.js` y `assets/`, pero no en `canvaskit/`. Antes de usarlo con `immutable`, un archivo que falte debe devolver 404 y no `index.html`, o el navegador podría guardar el equivocado durante un año.

## Fuentes

`assets/fonts/` tiene Roboto, del SDK de Flutter, reducida a caracteres latinos. Sin ella, Flutter la descarga de Google antes de mostrar texto. Un carácter que no esté, como un emoji en una nota, todavía hace que descargue una fuente de fonts.gstatic.com.

Se generaron así, igual para `Roboto-Bold.ttf`:

```bash
hb-subset --no-hinting --layout-features+=tnum --output-file=assets/fonts/Roboto-Regular.ttf \
  --unicodes="U+0020-007E,U+00A0-017F,U+2010-2015,U+2018-201F,U+2022,U+2026,U+2039,U+203A,U+20AC,U+2122,U+2212" \
  <flutter>/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf
```
