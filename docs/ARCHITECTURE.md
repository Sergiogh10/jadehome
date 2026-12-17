# JadeHome — Arquitectura

## 1. Visión general

```
┌──────────────────────────────────────────────┐
│  App JadeHome (SwiftUI · iOS 26, macOS fase 9) │
│  ┌──────────┐  ┌───────────┐  ┌────────────┐   │
│  │ Features │→ │ JadeCore  │→ │  JadeAPI   │   │
│  │ (vistas) │  │ SwiftData │  │ (generado) │   │
│  └──────────┘  │ + Sync    │  └─────┬──────┘   │
│       ↑        └───────────┘        │          │
│    JadeUI                           │ HTTPS    │
└─────────────────────────────────────┼──────────┘
                                      │ JWT + clave de app
                                      ▼
        https://jh-api.viajesukiyo.com  (Hostinger · Node.js)
┌──────────────────────────────────────────────┐
│  Fastify: routes → services → repos (ámbito)  │
│        │                       │              │
│        ▼                       ▼              │
│  MySQL «jadehome»        Carpeta privada de   │
│  (127.0.0.1:3306)        archivos (fuera de   │
│                          public_html)         │
└──────────────────────────────────────────────┘
```

Principios:

- **Offline primero.** La app funciona siempre contra su base local (SwiftData). El servidor es el punto de encuentro entre los dos iPhone y la copia de seguridad.
- **El servidor manda en la privacidad.** La app no recibe nunca datos que su usuario no puede ver. No se filtra en el cliente.
- **Contrato único.** `contract/openapi.yaml` define cada endpoint. El cliente Swift se genera a partir de él.

## 2. Restricciones del entorno

| Restricción | Consecuencia en el diseño |
|---|---|
| Apple ID gratuito + SideStore | La app se firma cada 7 días (SideStore la renueva). Máximo 3 apps instaladas por dispositivo (SideStore ocupa una) y 10 App IDs por semana. |
| Sin cuenta de pago | **Sin notificaciones push, sin iCloud, sin Sign in with Apple.** Las extensiones (widgets, Share Extension) y los App Groups se verifican en la fase 0; si no funcionan, quedan fuera hasta que haya cuenta de pago. |
| iOS solo permite una VPN activa | SideStore usa LocalDevVPN para renovar. No se puede depender de otra VPN (Tailscale, WireGuard) para llegar al servidor. |
| Hosting web compartido de Hostinger | Solo Node.js o PHP. Sin procesos propios ni binarios: **ninguna dependencia nativa** en el servidor. Límite de 3 GB por base de datos y conexiones MySQL limitadas. |
| Notificaciones locales | iOS permite como máximo 64 notificaciones locales pendientes por app. Hay que reprogramarlas en ventana deslizante. |

## 3. App Apple

### 3.1 Proyecto

- Un único proyecto Xcode, `JadeHome`, con un target multiplataforma. En la v1 solo se compila para iPhone; iPad y Mac se activan en la fase 9.
- Bundle ID base: `com.sergiogarciaheras.jadehome`. SideStore puede añadirle un sufijo al firmar; la app no debe depender del bundle ID exacto.
- Despliegue mínimo: **iOS 26**.

### 3.2 Paquetes locales (Swift Package Manager)

| Paquete | Contenido | Depende de |
|---|---|---|
| `JadeUI` | Tokens (color, tipografía, forma, movimiento), componentes del «Lenguaje vivo v2», iconos, parches, mapa | — |
| `JadeCore` | Modelos `@Model` de SwiftData, repositorios, motor de sync, bandeja de salida, dinero (`Money`), fechas y recurrencias, programador de notificaciones, sesión y Face ID | `JadeAPI` |
| `JadeAPI` | Cliente HTTP generado con `swift-openapi-generator` desde `contract/openapi.yaml` | — |

Las pantallas viven en el target de la app, agrupadas por área: `Features/Home`, `Features/Personal/Finance`, `Features/Family/Finance`, `Features/Family/Wishes`, `Features/Home/Pantry`, `Features/Travel`, etc. Cada área usa `JadeUI` para la interfaz y `JadeCore` para los datos.

### 3.3 Navegación

- Barra inferior flotante propia (no `TabView` estándar) con cinco destinos: **Inicio, Personal, Familia, Hogar, Viajes**.
- Un `NavigationStack` por pestaña. Hojas (`sheet`) para creación rápida y formularios.
- La pestaña Familia es una portada con un resumen de cada módulo compartido (dinero común, próximos cobros, deseos de la otra persona, planes y «Hoy en casa»). Solo lee datos familiares y **nunca** consulta `gift_reservations`.
- Las pantallas de dinero se navegan **por valor** (`RutaFinanzas` + `destinosFinanzas()` en la raíz de cada pestaña). Con `NavigationLink { Pantalla() }` desde una pantalla ya apilada, «Dinero común» entraba en un bucle de `body` y la app se congelaba. No mezclar ambos estilos en la misma cadena: la pantalla siguiente se apila por debajo.
- Botón global de creación rápida (gasto, producto, tarea, deseo, plan, documento, recordatorio).
- Accesos globales en la cabecera: buscador, recordatorios, perfil/ajustes.
- Enlaces internos con el esquema `jadehome://` para saltar entre módulos relacionados y desde notificaciones.

### 3.4 Estado y datos

- **Lectura:** las vistas leen con `@Query` de SwiftData.
- **Escritura:** las vistas llaman a repositorios de `JadeCore` (`ShoppingRepository.add(...)`). El repositorio guarda en SwiftData, incrementa `localVersion` y añade una entrada a la **bandeja de salida** (`Outbox`).
- Estado de pantalla con `@Observable`. Nada de lógica de negocio en las vistas.
- `Money`: valor en céntimos (`Int64`), formateado con `Decimal` y `Locale(identifier: "es_ES")`.

### 3.5 Sesión y bloqueo

- Login con email y contraseña la primera vez. Los tokens se guardan en el **Llavero** (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
- **Face ID** (`LocalAuthentication`) al abrir la app y al volver tras más de 5 minutos en segundo plano (configurable).
- Al pasar a segundo plano se cubre la pantalla con un velo para que no se vean datos en el selector de apps.
- Interruptor global «ocultar importes», guardado por usuario, que sustituye cifras por `•••• €`.
- Documentos marcados como sensibles: piden Face ID otra vez para abrirse.

### 3.6 Notificaciones

- Solo **notificaciones locales** (`UNUserNotificationCenter`).
- El programador de `JadeCore` calcula todos los avisos futuros (recordatorios manuales, renovaciones, caducidades, cuidados de Jade, vacunas, reservas, regalos) y programa los **60 más próximos**. Se recalcula al abrir la app, tras cada sync y en la tarea de segundo plano.
- Los avisos de regalos secretos solo existen en el iPhone de quien regala.

### 3.7 Sincronización en segundo plano

- `BGAppRefreshTask` para sincronizar y reprogramar avisos cuando iOS lo permita.
- Sync al abrir la app, al volver a primer plano, al tirar para refrescar y tras cada cambio local (con un retardo de 2 s para agrupar cambios).

### 3.8 Funciones nativas

| Función | Tecnología |
|---|---|
| Gráficas | Swift Charts |
| Código de barras | `DataScannerViewController` (VisionKit). Solo busca en el catálogo propio, sin servicios externos |
| Escanear documentos | `VNDocumentCameraViewController` → PDF |
| Fotos | `PhotosPicker`; la miniatura se genera en el iPhone antes de subir |
| Mapa del mundo | GeoJSON de Natural Earth 1:50M incluido en la app, proyección Equal Earth implementada en Swift y dibujada con `Canvas`. Sin MapKit |
| Parches | SVG por país en el catálogo de recursos (vectorial) |
| Animaciones | SwiftUI con `.spring`; todo respeta `accessibilityReduceMotion` |
| Hápticos | `sensoryFeedback` al marcar, confirmar y desbloquear |

## 4. API (servidor)

### 4.1 Stack

- Node.js LTS, TypeScript estricto, **Fastify**.
- **Drizzle ORM** con `mysql2` (JS puro). Migraciones en `server/drizzle/`.
- **Zod** para validar entradas y variables de entorno.
- Hashing de contraseñas con **scrypt** (`node:crypto`). Cifrado de campos con **AES-256-GCM** (`node:crypto`).
- `@fastify/rate-limit`, `@fastify/helmet`, `@fastify/multipart`.
- Logs con `pino` (sin datos personales ni importes).

### 4.2 Capas

```
routes/      → HTTP: valida con Zod, saca el usuario del JWT, llama al servicio
services/    → reglas de negocio (repartos, stock, regalos, recurrencias)
repos/       → Drizzle. TODA consulta recibe un `Viewer` y aplica el filtro de ámbito
sync/        → push/pull, versiones, cursores, tombstones
auth/        → login, refresh, invitaciones, bloqueo por intentos
files/       → subida, descarga autenticada, borrado
```

Un `Viewer` es `{ userId, familyId }`. No existe ninguna función de repositorio que lea datos sin `Viewer`, salvo las de auth.

### 4.3 Endpoints principales

| Método | Ruta | Uso |
|---|---|---|
| POST | `/auth/login` | Email + contraseña → access token (15 min) + refresh token (30 días) |
| POST | `/auth/refresh` | Rota el refresh token |
| POST | `/auth/logout` | Revoca el refresh token del dispositivo |
| POST | `/auth/accept-invitation` | Código de invitación + datos → crea la cuenta de Helena |
| POST | `/auth/recover` | Código de recuperación + contraseña nueva (ver `docs/PRIVACY.md` §6) |
| POST | `/family/invitations` | Genera un código de un solo uso (48 h) |
| GET | `/me` | Perfil, familia, ajustes |
| POST | `/sync/push` | Envía cambios locales |
| GET | `/sync/pull?since=&limit=` | Recibe cambios visibles desde el cursor |
| PUT | `/files/:id` | Sube una foto JPEG en binario; el id lo pone el iPhone, así repetir es inocuo |
| GET | `/files/:id` | Descarga autenticada |
| GET | `/export` | Exportación completa de los datos del usuario (JSON + archivos) |
| GET | `/health` | Comprobación sin datos |

Casi toda la app funciona con `/sync/*`. Las rutas específicas solo se añaden cuando hay una operación que debe ser atómica en el servidor (por ejemplo, **confirmar una compra**: marca productos, suma stock en despensa y crea el gasto en una sola transacción). Esas operaciones se definen como «comandos» en el contrato: `POST /commands/<nombre>`.

### 4.4 Protocolo de sincronización

Cada registro sincronizable lleva: `id` (UUID v7 generado en el dispositivo), `version` (entero), `server_seq` (entero global), `updated_at`, `deleted_at`.

**Push**
```json
POST /sync/push
{ "changes": [ { "entity": "shopping_items", "id": "…", "op": "upsert",
                 "base_version": 3, "data": { … } } ] }
```
- El servidor comprueba permisos de escritura según `docs/PRIVACY.md`.
- Si `base_version` coincide con la del servidor: aplica, `version + 1`, nuevo `server_seq`.
- Si no coincide: devuelve `conflict` con la copia del servidor. La app fusiona por campos; si el mismo campo cambió en los dos lados, muestra el estado «Conflicto de edición» y deja elegir.
- Las operaciones `delete` marcan `deleted_at` (borrado lógico).

**Pull**
```json
GET /sync/pull?since=1842&limit=500
{ "changes": [ … ], "revoked": [ { "entity": "…", "id": "…" } ],
  "next": 2310, "has_more": false }
```
- Devuelve solo registros que el usuario puede ver, con `server_seq > since`.
- `revoked` lista registros que el usuario ya no puede ver (por ejemplo, si algo pasó de familiar a personal del otro). La app los borra en local.
- `server_seq` sale de una tabla `sync_sequence` con `AUTO_INCREMENT` dentro de la misma transacción.

**Archivos:** no viajan por sync. El registro `attachments` sí; el binario se sube y descarga aparte. La app descarga bajo demanda y guarda en caché.

### 4.5 Archivos

- Se guardan **fuera** de `public_html` y fuera de la carpeta de despliegue, por ejemplo `/home/<usuario>/jadehome-files/<aaaa>/<mm>/<uuid>`. La ruta exacta se valida en la fase 0.
- Nombre en disco = UUID, sin extensión del usuario. Tipo MIME comprobado al subir. Límite de 25 MB por archivo.
- *(2026-12-17)* De momento solo fotos JPEG familiares de hasta 8 MB. El iPhone las reduce a 1600 px y las vuelve a codificar (sin ubicación ni otros metadatos).
- Documentos marcados como sensibles: el binario se cifra con AES-256-GCM antes de escribirse en disco.

### 4.6 Seguridad

Detalle completo en `docs/PRIVACY.md`. Resumen:
- HTTPS obligatorio (SSL de Hostinger) y HSTS.
- Registro cerrado: la primera cuenta se crea con un script (`npm run create-owner`); la segunda, solo con invitación.
- Cabecera `X-JH-Client` con una clave de app; sin ella, `404`.
- Límite de peticiones por IP y bloqueo de cuenta tras 5 intentos fallidos durante 15 minutos.
- `robots.txt` con `Disallow: /` y cabecera `X-Robots-Tag: noindex`.
- MySQL sin acceso remoto; conexión en `127.0.0.1:3306`.

## 5. Despliegue

| Elemento | Valor |
|---|---|
| Dominio | `jh-api.viajesukiyo.com` (subdominio, SSL de Hostinger) |
| Tipo de web | Node.js en el mismo plan que `app.viajesukiyo.com` |
| Despliegue | Desde GitHub (rama `main`, carpeta `server/`) con el despliegue automático de Hostinger |
| Variables de entorno | Panel de Hostinger: `DATABASE_URL`, `JWT_SECRET`, `FIELD_ENCRYPTION_KEY`, `CLIENT_KEY`, `FILES_DIR`, `NODE_ENV` |
| Base de datos | `jadehome` en el mismo plan, usuario propio con permisos solo sobre esa base |
| Copias de seguridad | Copias de Hostinger + `mysqldump` nocturno por cron a una carpeta privada, guardando 14 días. La app puede exportar todo desde Ajustes |

### Particularidades de Hostinger (descubiertas en la fase 0)

- **El panel instala con `NODE_ENV=production`**, así que npm omite `devDependencies`. Por eso `typescript` y `@types/node` están en `dependencies` del servidor: sin ellos, `npm run build` falla con `tsc: command not found`.
- **Arranque con `lsnode.js` (LiteSpeed)**: carga `dist/index.js` con `require()`. El punto de entrada **no puede usar `await` de nivel superior** (da `ERR_REQUIRE_ASYNC_MODULE` y el dominio responde 503). El arranque va dentro de una función `main()`.
- **`PORT`**: no se define en el panel; Hostinger lo inyecta y el servidor usa 3000 si no existe.
- **Parada por inactividad**: `lsnode: no request in 300 seconds, exit` en los logs es normal; el proceso se levanta con la siguiente petición.
- **Variables de entorno**: guardar en el panel reinicia la app. Los valores se leen enmascarados. Para `CLIENT_KEY` se usa una clave hexadecimal (`openssl rand -hex 24`): con símbolos (base64) la comprobación falló.
- **Contraseña de MySQL** dentro de `DATABASE_URL`: solo letras y números, para no tener que codificarla en la URL.
- **Archivos fuera del despliegue**: `FILES_DIR=/home/u370886562/jadehome-files` (modo 700, mismo usuario que el proceso Node). Cada despliegue crea su carpeta en `domains/jh-api.viajesukiyo.com/hbuilds/versions/<id>` y la sustituye, pero esta carpeta queda intacta (comprobado con un redespliegue).
- **Cron**: el plan lo permite (se probó). El comando tiene un máximo de 255 caracteres, así que se usa un script en el home (`/bin/bash /home/u370886562/<script>.sh`), como las demás tareas de la cuenta. `mysqldump` y `gzip` están disponibles; las credenciales irán en un archivo `~/.my.cnf` de modo 600, nunca en la línea del cron.
- **La cuenta es compartida** con otros proyectos (WordPress, `app.viajesukiyo.com`, backups, otras tareas cron). JadeHome solo debe tocar `jadehome-files`, sus propios scripts y su carpeta de dominio.
- **Logs y estado del despliegue** se pueden consultar con el conector de Hostinger (`hosting_get-deployment`, `hosting_nodejs_runtime-logs`), de solo lectura.

### Entornos

- **Local:** MySQL 8 en Docker en el Mac, API en `localhost:3000`, app en el simulador apuntando a local (configuración `Debug`).
- **Producción:** Hostinger. La configuración `Release` apunta a `jh-api.viajesukiyo.com`.
- No hay entorno de pruebas intermedio.

## 6. Instalación en los iPhone

1. `scripts/build-ipa.sh` compila en modo `Release` y empaqueta `JadeHome.ipa`.
2. El IPA se pasa a cada iPhone por AirDrop o Archivos y se abre con SideStore.
3. Cada uno lo firma con su propio Apple ID gratuito.
4. SideStore renueva la firma antes de los 7 días mientras LocalDevVPN esté disponible.

Más adelante se puede publicar una fuente privada de SideStore para actualizaciones automáticas.

## 7. Decisiones pendientes

| Tema | Opciones | Cuándo decidir |
|---|---|---|
| Cifrado de extremo a extremo del espacio personal | **Decidido el 2026-12-16: No** (cifrado de campos en servidor; ver PRIVACY §9) | ~~Antes de la fase 4~~ |
| Widgets y Share Extension | Según el resultado de la fase 0 (ver más abajo) | Fin de la fase 0 |
| Cuenta de desarrollador de pago | Solo si las limitaciones de la cuenta gratuita molestan | Cuando haga falta |

### Resultado de la Fase 0 con la cuenta gratuita de Apple

Estado a 2026-12-15. «Por verificar» significa que el código está listo y falta probarlo instalado con SideStore en un iPhone; no se da por bueno hasta entonces.

| Pieza | Estado | Notas |
|---|---|---|
| App con fuentes propias, `JadeCard`, `/health` | Verificado en simulador | Las tres familias (variables) se registran con `UIAppFonts`. En Debug la app habla con `http://localhost:3000`; en Release, con `https://jh-api.viajesukiyo.com` |
| IPA sin firmar re-firmable por SideStore | Funciona | Instalada con iloader (Import IPA) en un iPhone. Desde SideStore no se pudo: ver LocalDevVPN |
| `/health` por datos móviles | Funciona | Confirmado por Sergio (2026-12-15) |
| Instalación en los dos iPhone | Funciona | Con iloader (Import IPA) |
| LocalDevVPN (renovación) | **Problema** | Apple la retiró de la App Store (lo dice el README de su autor, 2026-12). No está en la fuente de AltStore PAL. Compilarla exige la entitlement de VPN (cuenta de pago). La VPN de Cloudflare no sirve. Sin ella, SideStore no instala ni renueva desde el iPhone |
| Renovación vía AltStore Classic 2.3 «Remote AltServer» | No válida | También necesita LocalDevVPN (paso 3 de su guía) y un emparejamiento con ordenador |
| Renovación vía AltServer en el Mac | **Pendiente** | AltServer descargado e instalado (2026-12-15). Falta iniciar sesión con el Apple ID: bloqueado por límite de intentos de Apple. Requiere el Mac despierto y en el mismo Wi-Fi. Reintentar sin prisa |
| Plan B de renovación | Funciona | Reinstalar con iloader por cable cada 7 días (~5 min por iPhone) |
| Notificación local con app cerrada | Funciona | Probada en el iPhone de Sergio (2026-12-15) |
| Face ID | Funciona | Probado en el iPhone de Sergio (2026-12-15) |
| Widget (WidgetKit) | Funciona | Instalado y visible sin App Group. Consume un App ID adicional |
| Share Extension | Funciona | Se abre y muestra la hoja; sin App Group no puede pasar datos a la app. Consume un App ID adicional |
| Widget y Share Extension | **Aparcados** | Decisión 2026-12-15: no hacen falta ahora. Su código está en `apple/Aparcado/`, fuera del proyecto y de la IPA (un solo App ID). Se retoman con cuenta de pago o con un enlace propio `jadehome://` |
| App Group | **No funciona** | Ni con `JadeHome.ipa` ni con `JadeHome-appgroup.ipa` (ad hoc con entitlement), instaladas con iloader: la app dice «no disponible con esta firma». Decisión pendiente: widget y Share Extension sin datos compartidos |
| Renovación automática de SideStore | Por verificar | Hay que esperar a pasados unos días |
| App IDs | Por verificar | App + widget + Share = 3 App IDs por Apple ID (límite semanal de la cuenta gratuita) y 3 apps activas |

Qué hacer según el resultado:

- **Widget o Share Extension no se instalan**: quedan fuera de la v1 (sin ellas, el módulo de bandeja de entrada de la fase 8 se limita a la creación manual).
- **App Group no disponible**: el widget no puede leer los datos de la app; habría que descartarlo o ponerle datos estáticos hasta tener cuenta de pago.

---

## 8. Cómo quedó la Fase 1

**Servidor** (`server/src`): `routes` → `services` → `repos`. Las rutas no importan Drizzle. Cada consulta recibe un `Viewer { userId, familyId }` sacado del token; `owner_id` y `family_id` que envíe el cliente se ignoran.
- Auth: scrypt (N=2^17, r=8, p=1), JWT HS256 de 15 min con `node:crypto`, refresh opaco con rotación y detección de reutilización, `sid` estable por sesión (cerrar una sesión invalida su access token al instante), bloqueo tras 5 fallos, invitaciones de 8 caracteres (HMAC con `JWT_SECRET`, 48 h, un uso), código de recuperación de 24 caracteres.
- Sync: `POST /sync/push` es todo o nada (403 si algún cambio toca un registro personal ajeno o de otra familia); los conflictos de versión se devuelven por elemento con la copia del servidor. `GET /sync/pull` mezcla tres flujos (registros, revocaciones y actividad) ordenados por `server_seq`, con lápidas. Pasar un registro de familiar a personal genera una revocación para el otro integrante. `activity_events` solo se escribe desde el servidor y solo para registros familiares.
- `server_seq`: se bloquea la fila de la familia al empezar el push y cada secuencia sale de su propia fila en `sync_sequence`, así que no hay empates ni orden roto.
- Migraciones: `aplicarMigraciones` corre al arrancar con `GET_LOCK('jadehome_migraciones')`.

**App**: `JadeAPI` (cliente generado + `JHMiddleware`: cabecera `X-JH-Client`, token, renovación en 401), `JadeCore` (Llavero, `AppLock`, `Money`, SwiftData `Tag`/`OutboxEntry`/`SyncState`, `TagsRepository`, `SyncEngine`, `ReminderScheduler`), `JadeUI` (tokens y componentes). La app conecta `APIGateway` (único punto que traduce tipos generados) con el `SyncTransport` del motor.
- La bandeja de salida guarda un aviso por registro; el contenido se lee del registro al enviar, así que varias ediciones seguidas son un solo cambio.
- Si un registro cambia en los dos lados, no se pisa: queda marcado como conflicto y se ofrece «Quedarme con la mía» / «Usar la otra».
- Ojo con SwiftData: una propiedad de modelo no puede llamarse `entity` (choca con `NSManagedObject.entity`) y `@Attribute(.unique)` falló en `OutboxEntry`.
