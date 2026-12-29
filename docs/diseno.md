# Diseño: pedidos por QR para hostelería

Estado: **aprobado** el 23 de diciembre de 2026.

Los tiempos, límites y objetivos marcados con (*) son valores iniciales propuestos. Se ajustarán con las pruebas.

## 1. Alcance

El objetivo es validar la idea en locales con terraza: primero en uno y, cuando aguante un fin de semana real, en 3 a 5.

**Dentro**
- Web del cliente, que se abre al escanear el QR, en español e inglés: carta, alérgenos, agotados, pedido, estado y petición de cuenta.
- App del camarero instalada en Android o iPhone: avisos, mesas y cobro.
- Pantalla web para cocina y barra.
- Panel web del local: carta, mesas, QR, personal y pedidos.
- App del personal y panel en español e inglés. El idioma se elige en cada dispositivo, empieza en español y es también el de sus avisos. Lo que escribe el local no se traduce ahí.
- Varios locales con datos aislados.

**Fuera**
- Pago online, conexión con el TPV y tickets fiscales. La cuenta oficial la emite el TPV.
- Impresoras de comandas y zonas por camarero.
- Menú del día con elección de platos y precios distintos por zona.
- División de la cuenta en la app: la resuelve el camarero al cobrar.
- Pedidos introducidos por el camarero: siguen yendo directamente al TPV.

## 2. Decisiones principales

| Tema | Decisión | Motivo |
|---|---|---|
| Pedidos falsos | Un camarero confirma el primer pedido de cada mesa | Comprueba la presencia sin pedir permisos ni registro |
| Bebida y comida | El estado va en cada artículo | La bebida no espera a la cocina |
| Aviso de entrega | Se envía cuando el artículo está listo | Evita viajes y avisos inútiles |
| Reparto de avisos | A todo el personal en turno; el primero que acepta se lo queda | No hay que gestionar zonas |
| TPV | El camarero pasa todo una vez, al pedir la cuenta | Reduce el doble trabajo |
| Teléfonos | Android o iPhone, uno por camarero en turno. Mejor si son del local | Controlamos sonido, batería y permisos |
| Fuera de horario | Sin camareros en turno, la carta se ve pero no se puede pedir | Evita pedidos que nadie atiende |
| Pausa de pedidos | Cualquiera del personal, por 10, 20, 30 o 60 minutos (*); se reanudan solos | Da un respiro a la cocina sin que nadie tenga que acordarse |

## 3. Flujos por rol

### Cliente
1. Escanea el QR y ve la carta. Todavía no se crea nada en la base de datos.
2. Elige productos y opciones, y envía. Si la mesa está libre, se abre una sesión pendiente y ve «Un camarero confirmará tu pedido».
3. Una vez confirmada, sus siguientes pedidos van directos a cocina y barra.
4. Ve el pedido común de la mesa y el estado de cada artículo.
5. Puede cancelar un artículo pedido desde su móvil mientras nadie haya empezado a prepararlo.
6. Pide la cuenta y elige tarjeta o efectivo.

### Camarero
1. Inicia sesión y activa su turno.
2. Recibe un aviso, lo acepta y desaparece para los demás.
3. Según el aviso: confirma o rechaza la mesa, lleva los artículos listos, o cobra.
4. Para cobrar, ve un resumen agrupado por producto (lo calcula la app con el detalle de la mesa), lo pasa al TPV, lleva la cuenta y cierra la mesa. Si pagan por separado, la app calcula el reparto por personas o por artículos (acordado el 27 de diciembre de 2026). Lo ya pagado se apunta solo en ese móvil: no hay cobros en la base de datos.

### Cocina y barra
1. Cada tablet muestra solo los artículos de su puesto, por orden de llegada, con mesa, opciones y notas.
2. Un toque marca «Preparando» y otro «Listo». También se puede marcar un pedido entero.
3. Puede marcar un producto como agotado.

### Encargado
1. Configura carta, mesas, QR y personal.
2. Recibe los avisos que nadie atiende.
3. Puede hacer todo lo que hace un camarero.

## 4. Estados

### Sesión de mesa

```mermaid
stateDiagram-v2
    [*] --> pending: primer pedido
    pending --> open: el camarero confirma
    pending --> closed: el camarero rechaza
    open --> bill_requested: piden la cuenta
    bill_requested --> open: vuelven a pedir
    open --> closed: el camarero cierra
    bill_requested --> closed: cobrado
```

- Cada mesa tiene como máximo una sesión sin cerrar. Lo garantiza la base de datos.
- Mientras está `pending`, cocina y barra no ven sus artículos.
- Si piden algo más después de la cuenta, la sesión vuelve a `open`, se borra la forma de pago y se cancela el aviso de cobro.
- Al cerrar con artículos sin servir, la app pide confirmación y los cancela.
- Las mesas sin actividad durante 3 horas (*) se muestran al camarero para que las revise. Nunca se cierran solas.

### Artículo

```mermaid
stateDiagram-v2
    [*] --> pending: enviado
    pending --> preparing: empieza cocina o barra
    preparing --> ready: terminado
    ready --> served: entregado
    pending --> cancelled: cliente o personal
    preparing --> cancelled: solo personal
    ready --> cancelled: solo personal
```

El pedido no tiene estado propio. Una línea con cantidad 2 avanza completa. El personal puede cancelar solo algunas de sus unidades: pasan a otra línea cancelada.

### Aviso al personal

`open` → `claimed` → `done`, o `cancelled`. Un aviso aceptado puede devolverse a `open`.

Tipos: `confirm_session` (confirmar mesa), `deliver` (llevar artículos) y `bill` (cobrar).

## 5. Cómo se resuelve cada problema

**Pedidos falsos.** Quien pida desde fuera a una mesa vacía crea una sesión pendiente que el camarero rechaza, y nada llega a cocina. Además, hay límites por dispositivo, IP y mesa, y el QR se puede renovar.

> Riesgo que permanece: alguien con una foto del QR puede pedir a una mesa que **ya está ocupada y confirmada**. La app marca los pedidos del primer uso de cada móvil. Si ocurre en el piloto, exigiremos confirmar el primer pedido de cada móvil nuevo.

**Clientes sucesivos.** El acceso del móvil pertenece a una sesión, no a la mesa. Al cerrarla, deja de servir. Volver a pedir exige una sesión nueva y otra confirmación.

**Varios móviles.** Todos se unen a la misma sesión y ven el pedido común. Si dos hacen el primer pedido a la vez, la base de datos crea una sola sesión y el segundo se une a ella.

**Avisos perdidos.** El aviso existe en la base de datos, no solo como notificación. Mientras nadie lo acepta:

| Tiempo (*) | Acción |
|---|---|
| 0 s | Notificación con sonido a todos los que están en turno |
| 30 s | Se repite |
| 60 s | Se repite |
| 2 min | Se avisa también a los encargados, aunque no estén en turno. Destacarlo en cocina y barra está pendiente |

Después se repite cada 2 minutos (*) y deja de sonar a los 30 (acordado el 28 de diciembre de 2026). El aviso sigue en la lista. Un aviso aceptado pero sin terminar en 5 minutos (*) vuelve a quedar libre. Al abrir la app o recuperar la conexión, se carga siempre la lista completa.

**Dos camareros.** Aceptar es una única actualización condicionada a que el aviso siga `open`. Solo una puede ganar; el otro ve quién lo ha aceptado.

**Pedidos duplicados.** El móvil genera el identificador del pedido y su clave de acceso antes de enviar, y los guarda. Un reintento devuelve el pedido ya creado.

**Cambios.** Un cambio es cancelar y pedir de nuevo. Cuando empieza la preparación, solo el personal puede cancelar. Si el cliente cancela a la vez que cocina empieza, gana la primera operación y la otra recibe el estado actual.

## 6. Modelo de datos

La fuente de verdad son las [migraciones](../supabase/migrations/). Todo está en el schema `orders`.

```mermaid
erDiagram
    merchants ||--o{ staff_members : emplea
    accounts ||--o{ staff_members : pertenece
    merchants ||--o{ staff_invitations : invita
    staff_members ||--o{ staff_devices : usa
    merchants ||--o{ dining_tables : tiene
    merchants ||--o{ menu_sections : tiene
    menu_sections ||--o{ products : agrupa
    products ||--o{ option_groups : ofrece
    option_groups ||--o{ options : contiene
    dining_tables ||--o{ table_sessions : recibe
    table_sessions ||--o{ session_guests : une
    table_sessions ||--o{ orders : incluye
    session_guests ||--o{ orders : envia
    orders ||--o{ order_items : contiene
    products ||--o{ order_items : origina
    order_items ||--o{ order_item_options : detalla
    table_sessions ||--o{ service_tasks : genera
    service_tasks ||--o{ order_items : entrega
```

| Tabla | Contenido |
|---|---|
| `merchants` | Comercio, su divisa y hasta cuándo tiene pausados los pedidos |
| `accounts` | Nombre visible de cada cuenta |
| `staff_invitations` | Enlaces para unirse al personal |
| `staff_members` | Personal: rol, si está activo y si está en turno |
| `staff_devices` | Teléfonos que reciben avisos |
| `dining_tables` | Mesas y código del QR |
| `menu_sections`, `products` | Carta, precios, alérgenos y disponibilidad |
| `option_groups`, `options` | Opciones con o sin suplemento |
| `table_sessions` | Estancia de un grupo en una mesa |
| `session_guests` | Móviles unidos a una sesión, sin datos personales |
| `orders` | Cada envío desde un móvil |
| `order_items`, `order_item_options` | Artículos con precio y opciones copiados al pedir |
| `service_tasks` | Avisos al personal |

Reglas:
- `merchant_id` está en todas las tablas de un comercio, y las claves foráneas impiden mezclar comercios.
- Los importes son enteros en céntimos e incluyen impuestos. `unit_price_cents` ya incluye los suplementos.
- Cada comercio tiene una divisa (acordado el 28 de diciembre de 2026): `EUR`, por defecto, `USD`, `MXN`, `COP`, `CLP`, `ARS` o `PEN`. Los importes son centésimas en todas, también en `CLP` y `COP`, cuyos precios se escriben sin decimales.
- Cambiar la divisa no convierte nada: la carta y el historial conservan los números y se ven en la nueva. Solo se puede con todas las mesas cerradas.
- `category` dice qué es el producto y `station` dónde se prepara.
- Los alérgenos son obligatorios. Una lista vacía significa «declarado sin alérgenos».
- Los productos, secciones y mesas se retiran, no se borran. Los grupos de opciones sí se borran, porque cada pedido guarda su copia.

## 7. Permisos

| Acción | Cliente | Puesto (`station`) | Camarero | Encargado |
|---|:-:|:-:|:-:|:-:|
| Ver la carta | Sí | Sí | Sí | Sí |
| Pedir y pedir la cuenta | Su sesión | No | No | No |
| Cancelar un artículo `pending` | Los de su móvil | Sí | Sí | Sí |
| Cancelar un artículo empezado | No | Sí | Sí | Sí |
| Preparar artículos de cocina | No | Sí | No | Sí |
| Preparar artículos de barra | No | Sí | Sí | Sí |
| Marcar agotados | No | Sí | Sí | Sí |
| Aceptar avisos, confirmar y cerrar mesas | No | No | Sí | Sí |
| Editar carta, mesas, personal y divisa | No | No | No | Sí |

- **Cliente:** nunca accede a la base de datos. Habla con la API usando la clave de su sesión, de la que solo se guarda el hash.
- **Personal:** inicia sesión a través de la API, que usa Supabase Auth. En cada petición, la API comprueba la sesión, el rol y el comercio.
- **Base de datos:** solo se conecta la API. RLS está activado sin políticas, así que cualquier otro acceso queda bloqueado.
- **Aislamiento:** para el personal, la app indica el comercio y la API comprueba en cada petición que esa persona trabaja en él. Para el cliente, sale del QR o de su sesión. Las claves foráneas impiden además mezclar comercios al guardar. Habrá pruebas de acceso cruzado en todas las rutas.
- **Altas de comercios:** cualquiera puede crear una cuenta y su propio local, del que queda como encargado. Ver «Entrada al panel».
- **Varios locales:** una persona puede pertenecer a varios. La app indica en cada petición con cuál trabaja y la API comprueba siempre que tiene acceso.

## 8. Arquitectura

```mermaid
flowchart LR
    C[Web del cliente, Flutter] --> API[API, Cloudflare Worker]
    S[App del personal, Flutter: Android, iOS y web] <--> API
    API --> DB[(Supabase Postgres, UE)]
    API --> AU[Supabase Auth]
    API <--> DO[Durable Object por local]
    DO -. WebSocket, pendiente .-> S
    DO --> F[Web Push: servicio de avisos del navegador]
    F --> S
```

El front nunca se conecta a Supabase: todas las peticiones pasan por la API.

Un solo Worker publica la web y la API en la misma dirección. `/v1/...` es la API y el resto, la web.

| Carpeta | Contenido | Tecnología |
|---|---|---|
| `api/` | API, tiempo real y avisos | TypeScript y Hono en Cloudflare Workers |
| `app/` | Cliente y personal | Flutter para web, Android e iOS |
| `supabase/` | Migraciones | SQL |

| Necesidad de la API | Elección |
|---|---|
| Validación | Zod |
| Acceso a Postgres | Drizzle a través de Hyperdrive |
| Tiempo real y reenvío de avisos | Un Durable Object por local, con alarmas y, más adelante, WebSockets |
| Notificaciones | Web Push, desde la web y sin Firebase (acordado el 28 de diciembre de 2026). Las apps de Android e iOS no las reciben por ahora |

Hay **una sola web**, con una única dirección (acordado el 24 de diciembre de 2026):
- `/t/{qr_token}`: cliente, sin registro. Es a donde lleva el QR.
- `/`: portada pública, en HTML (acordado el 27 de diciembre de 2026). Quien tiene la sesión del personal iniciada pasa a `/login`.
- `/login`: personal y panel, con acceso por correo y contraseña, o por QR para quien no tiene correo (`/enter`). Antes era `/entrar`, que sigue redirigiendo: la usan marcadores, apps ya instaladas y avisos ya enviados.

La parte del cliente y la del personal se descargan por separado, según la dirección, para que el cliente no cargue el código del personal. En Android e iOS solo está la app del personal.

**Mala cobertura del cliente**
- Flutter Web descarga su motor gráfico antes de mostrar nada. La base, aún sin pantallas, ocupa unos 2,7 MB comprimidos en Chrome y 3,5 MB en otros navegadores. A 1 Mbit/s son más de 20 segundos la primera vez.
- Medido el 23 de diciembre de 2026 con la carta terminada y conexión simulada, primera visita: unos 15,5 s a 1,6 Mbit/s y 60 s a 400 kbit/s. En visitas posteriores, cerca de 1 s a 1,6 Mbit/s.
- Para reducir el impacto: mensaje de carga inmediato, archivos guardados en el móvil para las siguientes visitas, y fotos pequeñas que se piden solo al acercarse a ellas, después de la carta.
- La fase 1 mide la carga en una terraza real. Si el percentil 75 supera 5 segundos (*), se propondrá rehacer solo la web del cliente en HTML ligero. La API no cambiaría.
- Fotos de la carta (acordadas el 27 de diciembre de 2026): una por producto, reducida en el navegador del encargado a 720 px y 150 KB como máximo. Se guardan en `product_photos`, en nuestra base de datos, y Cloudflare las conserva en su red para no leerlas cada vez.
- La carta se guarda en la red de Cloudflare durante 30 segundos (*). La API vuelve a comprobar precio y disponibilidad al pedir.
- La cuenta (lo elegido, aún sin enviar) y los envíos pendientes se guardan en el móvil. El botón distingue entre «Enviando», «Recibido» y «Sin conexión, reintentando».

**Envío de avisos**
- Al guardar un aviso, la API avisa al Durable Object del local, que lo envía como notificación. El envío por WebSocket está pendiente.
- El Durable Object programa alarmas para repetirlo y escalarlo mientras siga libre.
- Una tarea programada cada minuto revisa la base de datos, por si el primer envío falló.

**Si falla internet en el local,** las pantallas muestran un aviso visible de «Sin conexión» y el local vuelve a tomar nota a mano. No habrá modo sin conexión en el piloto.

## 9. API y tiempo real

### Rutas del cliente

El cliente envía su clave en la cabecera `Authorization`, nunca en la URL.

| Método y ruta | Uso |
|---|---|
| `GET /v1/t/{qr_token}/menu` | Carta de la mesa |
| `POST /v1/t/{qr_token}/orders` | Crear pedido; abre la sesión o se une a ella |
| `POST /v1/t/{qr_token}/join` | Unirse a la sesión activa para ver el pedido común |
| `GET /v1/session` | Estado, artículos y total |
| `POST /v1/items/{id}/cancel` | Cancelar un artículo propio |
| `POST /v1/session/bill` | Pedir la cuenta: `card` o `cash` |

Ejemplo de creación de pedido:

```json
{
  "client_request_id": "uuid",
  "items": [
    { "product_id": "uuid", "quantity": 2, "option_ids": ["uuid"], "notes": "Sin hielo" }
  ],
  "expected_total_cents": 500,
  "currency": "EUR"
}
```

| Error | Qué ve el cliente |
|---|---|
| `409 menu_changed` | El producto, precio o divisa que ha cambiado, para que confirme de nuevo |
| `409 item_already_started` | Ya se está preparando; debe hablar con el camarero |
| `410 session_closed` | La mesa se ha cerrado; debe escanear de nuevo |
| `423 not_accepting_orders` | El local no acepta pedidos por QR ahora |
| `429 too_many_requests` | Debe esperar |

### Rutas del personal

Las de acceso, turno, avisos, mesas, cocina y barra están detalladas en [api-personal.md](api-personal.md), y las de cuentas y panel, en [api-panel.md](api-panel.md). En fases posteriores se añaden:

| Método y ruta | Uso |
|---|---|
| `PUT /v1/staff/products/{id}/availability` | Marcar como agotado |
| `GET /v1/staff/live` | WebSocket con los cambios del local |

Cada cambio de estado es una transacción condicionada al estado anterior.

Al marcar artículos como listos, se unen al aviso de entrega libre de su mesa y puesto, o crean uno nuevo. Si un aviso devuelto coincide con otro libre, se fusionan.

### Tiempo real

| Quién | Escucha | Respaldo |
|---|---|---|
| Cocina y barra | Cambios en artículos y sesiones, por WebSocket | Recarga completa al reconectar y cada 30 s (*) |
| Camarero | Cambios en avisos, artículos y sesiones, por WebSocket | Notificación, y recarga al abrir o reconectar |
| Cliente | Consulta `GET /v1/session` cada 10 s (*) con la página visible | Botón de actualizar |

Un evento solo indica que algo ha cambiado. La base de datos siempre tiene la versión correcta.

## 10. Pantallas

**Cliente:** carta, con comida y bebida separadas · producto y opciones · cuenta (lo elegido, sin enviar) · mesa (artículos, estado y total) · pedir la cuenta · sesión cerrada.

**Camarero:** inicio de sesión · avisos (principal, con turno y conexión visibles) · mesas · detalle de mesa · resumen para el TPV.

**Cocina y barra:** elegir puesto · cola de artículos · agotados.

**Panel:** carta y opciones · mesas y QR para imprimir · personal · pedidos en curso e historial.

Criterios comunes: botones grandes, uso con una mano para el camarero, contraste para leer al sol, y estados que no dependan solo del color.

## 11. Riesgos

| Riesgo | Respuesta |
|---|---|
| **El doble registro en el TPV cansa al personal** | Un único resumen ordenado por producto; medir el tiempo y los errores |
| **La web del cliente tarda en abrir por el peso de Flutter** | Medirla en la fase 1, con un límite acordado para cambiar de tecnología |
| Un error en la API expone datos de otro local | Un único punto que comprueba el acceso al comercio y pruebas de acceso cruzado |
| La revisión de Apple retrasa iOS | Repartir la app del piloto con TestFlight y pedir la cuenta de Apple cuanto antes |
| Un iPhone en silencio no suena con los avisos | Comprobar el modo silencio al iniciar turno, usar vibración y escalar al encargado |
| El camarero tarda en confirmar la primera ronda | Avisos repetidos y encargado; medir la espera |
| Android silencia los avisos | Modelo de móvil probado, batería sin restricciones y prueba de sonido al iniciar turno |
| Cocina olvida marcar «Listo» | Un solo toque, pedido entero y aviso de artículos antiguos |
| Mezcla de pedidos por QR y de palabra | El resumen indica que solo incluye los pedidos por QR |
| Cambio de mesa del grupo | El camarero lo pasa a una mesa libre, con sus pedidos, avisos y móviles |
| Alérgenos incorrectos | Campo obligatorio, revisión por el local y mensaje de consultar al personal |
| Poca adopción por los clientes | QR visible, y el camarero sigue atendiendo como siempre |
| Protección de datos | No se piden datos al cliente; hay que documentar los del personal y revisar las notas libres |

Antes del piloto conviene que un asesor revise alérgenos, protección de datos e idioma obligatorio de la carta según la comunidad autónoma.

### Estadísticas del dueño

Para quien no puede estar en todos sus locales. En un mismo día ve lo cobrado en cada uno, lo que está abierto ahora, los avisos con retraso y si no hay nadie en turno. La app pregunta por cada local por separado, así que la API comprueba en cada petición que es su encargado. Los totales coinciden con el historial y son orientativos: solo incluyen lo pedido con el QR.

## 12. Métricas del piloto

| Métrica | Objetivo inicial (*) |
|---|---|
| Mesas que piden por QR, según recuento del local | 30 % |
| Mesas por QR con un segundo pedido | 40 % |
| Tiempo hasta confirmar la mesa, percentil 90 | Menos de 2 min |
| Tiempo desde «Listo» hasta entregado, percentil 90 | Menos de 3 min |
| Avisos que llegan al encargado | Menos del 5 % |
| Pedidos perdidos o duplicados | 0 |
| Carga de la carta, percentil 75 | Menos de 5 s |
| Sesiones rechazadas por falsas | Menos del 2 % |
| Tiempo para pasar una mesa al TPV | Menos de 1 min |
| Locales que quieren seguir y pagar | Al menos 2 de 3 |

La última decide si la idea queda validada. El tiempo del TPV se cronometra en el local; el resto sale de los datos o de preguntas al local.

## 13. Plan por fases

**Orden acordado el 23 de diciembre de 2026.** El panel del local se adelanta a las notificaciones:
1. Pedido del cliente (hecho).
2. Trabajo del personal, con consulta cada 5 segundos (hecho).
3. Panel del local (fase 4) (hecho).
4. Notificaciones con el móvil bloqueado (hecho el 28 de diciembre de 2026, sin probar en móviles reales) y conexión en vivo, que completan la fase 1.
5. Fases 2, 3, 5 y 6.

### Fase 1. Recorrido completo
Escanear, pedir, confirmar, preparar, avisar, servir y cerrar, con un local y una carta cargados por nosotros. Incluye permisos, protección contra duplicados y aceptación única. También mide la carga de la web del cliente.

**Se prueba:** con dos móviles de cliente, un Android y un iPhone de camarero y una tablet. Una bebida se sirve mientras la comida sigue en cocina. Repetir el mismo envío no duplica el pedido, y dos camareros no pueden quedarse el mismo aviso. Un usuario de otro local no ve nada.

### Fase 2. Fiabilidad
Reenvío y escalado de avisos, reintentos, recuperación de conexión, cancelaciones, agotados, cambio de mesa y límites de uso.

**Se prueba:** cortando la red en cada paso, dejando avisos sin atender y cancelando a la vez que cocina empieza.

### Fase 3. Cuenta
Petición de cuenta, tarjeta o efectivo, resumen para el TPV y cierre completo.

**Se prueba:** cobrando mesas con varios pedidos, cancelaciones y suplementos, y comparando el total con el TPV.

### Fase 4. Panel del local
Alta de cuentas y locales, invitaciones, carta, opciones, mesas, impresión de QR, personal, pedidos en curso e historial, e inglés en la web del cliente.

**Entrada al panel** (acordado el 23 de diciembre de 2026)
1. `/login`: acceso con correo y contraseña, y enlace para crear una cuenta. Las mesas de los clientes siguen en `/t/{qr_token}`.
2. Crear cuenta: correo, nombre de usuario y contraseña. Se entra al momento. El nombre es el que ven los compañeros y puede repetirse; se entra siempre con el correo.
3. Elegir local, entre los de esa persona. Si no tiene ninguno, se le ofrece crear uno. Con uno solo, camareros y tablets entran directamente.
4. Dentro del local, el encargado accede a Mesas y a Carta. En Carta crea las secciones y los productos de cada una.

**Personal:** el encargado genera un enlace de invitación con el puesto. Quien lo abre crea su cuenta o entra, y queda añadido. El enlace caduca a los 7 días y sirve una sola vez.

**Personal sin correo:** el encargado escribe su nombre y puesto y le enseña un QR, o le envía el enlace. El móvil que lo usa queda recordado. El código caduca a las 24 horas y sirve una vez; cada persona tiene un solo móvil, y dar otro QR deja fuera al anterior. Los encargados siguen necesitando una cuenta con correo. Se explica a los bares en el [manual](manual.md).

**Cuentas:** se guardan en un proyecto de Supabase compartido con otra aplicación. Quien ya tenga cuenta allí entra con su misma contraseña. El nombre de usuario se guarda en nuestra base de datos, y no se cambia ningún ajuste ni usuario ajeno.

**Antes del piloto:** verificar el correo de las cuentas nuevas, lo que requiere un servicio de envío. Los intentos de acceso y de alta ya están limitados.

**Apuntado para más adelante:** guardar un producto en borrador mientras no se conocen sus alérgenos, duplicar productos, poner un nombre a cada invitación y recuperar la contraseña.

**Se prueba:** una persona sin cuenta crea su local, sus mesas y su carta, invita a un camarero y recibe un pedido, sin nuestra ayuda.

### Fase 5. Piloto en un local
Métricas, registro de errores, copias de seguridad, guía de una página y formación.

**Se prueba:** primero un turno tranquilo y después un fin de semana completo. Se avanza con 0 pedidos perdidos y el visto bueno del personal.

### Fase 6. Ampliación a 3 a 5 locales
Correcciones del primer local y alta de los demás. Al final se decide si continuar, cambiar o parar.

## 14. Pendiente

Estos datos no bloquean la aprobación del diseño, pero sí el calendario:
- Quién lo desarrolla y qué experiencia tiene con Flutter y TypeScript.
- Fecha deseada del piloto y primer local.
- TPV que usa ese local.
- Identificador definitivo de la app. Ahora es `com.example.orders_app`, que no sirve para publicar.
- Cuentas de Cloudflare, Supabase, Google Play y Apple Developer.
