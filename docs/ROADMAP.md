# JadeHome — Hoja de ruta

Cada fase termina con algo que Sergio y Helena pueden usar de verdad en sus iPhone. No se empieza una fase sin cerrar la anterior.

**Fase actual:** 1 — Cimientos (código, despliegue y cuenta propietaria hechos; la prueba con el segundo iPhone se aplaza por decisión de Sergio)

Criterio general de «hecho» para cualquier módulo:
- Funciona sin conexión y sincroniza entre los dos iPhone.
- Tiene estados vacío, carga, error, sin conexión y modo oscuro (`docs/DESIGN_TOKENS.md` §6).
- Cumple la lista de comprobación de `docs/PRIVACY.md` §11.
- Tiene tests de servicios y de privacidad en el servidor, y de lógica en `JadeCore`.
- Se ha probado instalado con SideStore en un iPhone real.

---

## Fase 0 — Prueba técnica

Objetivo: confirmar que todas las piezas del entorno gratuito funcionan antes de escribir la app de verdad.

Leyenda: `[x]` hecho y verificado · `[~]` código listo y verificado en simulador o en local, **pendiente de probar en el dispositivo o en Hostinger** (lo hace Sergio) · `[ ]` pendiente.

- [x] App mínima «Hola, Jade» en SwiftUI para iOS 26, con las tres tipografías y un `JadeCard` pulsable. *Verificada en simulador (iPhone 18 Pro): fuentes registradas, tarjeta con hundimiento, `/health` contra la API local.* *Probada también en iPhone (2026-12-15).*
- [x] `scripts/build-ipa.sh` genera el IPA (`build/JadeHome.ipa`, y `--app-group` → `JadeHome-appgroup.ipa`). *Comprobado el contenido: app + widget + Share Extension, fuentes, Info.plist de Release.*
- [x] Instalada en **los dos** iPhone, cada uno con su Apple ID gratuito. *Con iloader (Import IPA), 2026-12-15. Con SideStore directo no se pudo: falta LocalDevVPN.*
- [x] Icono de la app: gato de jade facetado (`apple/Design/AppIcon-origen-1254.png`, catálogo `AppIcon`). *Verificado en simulador, 2026-12-15.*
- [ ] Comprobar que SideStore la renueva sola pasados unos días. *Caducan ~2026-12-22. LocalDevVPN retirada de la App Store: SideStore no puede renovar. Intento en curso: AltServer en el Mac (bloqueado por límite de intentos de Apple ID; reintentar tras unas horas). Plan B: reinstalar con iloader cada 7 días. Ver ARCHITECTURE §7.*
- [x] Comprobar con la cuenta gratuita: **App Group + widget sencillo** y **Share Extension**. *Widget y Share funcionan, App Group NO (probadas las dos IPAs). Decisión: aparcados hasta que hagan falta; fuera de la IPA. Ver §7.*
- [x] Notificación local programada que llega con la app cerrada. *Probada en el iPhone de Sergio (2026-12-15).*
- [x] Face ID desde la app instalada con SideStore. *Probado en el iPhone de Sergio (2026-12-15).*
- [x] Base de datos `jadehome` y usuario propio creados en Hostinger (`u370886562_jadehome` / `u370886562_jadehm`, 3 GB).
- [x] Web Node.js en `jh-api.viajesukiyo.com` con SSL, desplegada desde GitHub (`Sergiogh10/jadehome`, rama `main`, despliegue automático), con `/health` respondiendo.
- [x] La API conecta a MySQL en `127.0.0.1` con Drizzle. *Verificado en producción: `/health` con la clave de cliente devuelve `db: up`; y en local con MySQL 8 en Docker (19 tests).*
- [x] Encontrar una carpeta con permisos de escritura **fuera** de la carpeta de despliegue para `FILES_DIR`, y comprobar que sobrevive a un redespliegue. *`/home/u370886562/jadehome-files` (modo 700). Comprobado: un archivo marcador sobrevivió a un redespliegue completo. Falta añadir `FILES_DIR` a las variables de entorno cuando se use (fase 1).*
- [x] Comprobar si el plan permite cron para el `mysqldump` nocturno. *Sí: una tarea de prueba cada minuto se ejecutó y se borró. `mysqldump` y `gzip` están en `/usr/bin`. Pendiente (fase 1): crear la tarea real con un script en el home y credenciales en un archivo `~/.my.cnf` de modo 600.*
- [x] El iPhone llama a `/health` por HTTPS desde datos móviles. *Confirmado por Sergio, 2026-12-15.*

Hecho además en el repositorio: monorepo con la estructura de `CLAUDE.md`, `docker-compose.yml` con MySQL 8.4, `contract/openapi.yaml` con `/health` y `npm run contract:check`.

**Hecho cuando:** las dos apps de prueba están en los iPhone, hablan con la API y sabemos qué funciona y qué no con la cuenta gratuita.

## Fase 1 — Cimientos

- [x] Monorepo con la estructura de `CLAUDE.md`, `.gitignore`, licencias de fuentes.
- [x] `JadeUI`: tokens completos, `JadePressableStyle`, `JadeCard`, `JadeButton`, `ScopeToggle`, `JadeTabBar`, `FigureView`, estados de pantalla.
- [x] `contract/openapi.yaml` con auth, `/me`, `/sync/*`; cliente `JadeAPI` generado; `npm run contract:check`. (`/files` pasa a la fase que sube el primer archivo.)
- [x] Servidor: auth completa (login, refresh, logout, invitaciones, código de recuperación, bloqueo por intentos), `create-owner`, rate limit, cabecera de cliente, `noindex`.
- [x] Motor de sync (push, pull, conflictos, revocaciones, tombstones) probado con **una** entidad de prueba.
- [x] `JadeCore`: sesión en el Llavero, Face ID, velo en segundo plano, bandeja de salida, `Money`, formateadores es-ES, programador de notificaciones.
- [x] App: onboarding (bienvenida en 3 pasos, login, aceptar invitación, elegir módulos), barra de navegación con las 5 áreas vacías, Ajustes básicos (perfil, apariencia, ocultar importes, sesiones, cerrar sesión).
- [x] Tests de privacidad genéricos del repositorio base.

**Hecho cuando:** Helena acepta la invitación desde su iPhone, los dos ven la familia y un cambio de prueba aparece en el otro iPhone.

### Estado al cerrar el código de la Fase 1 (2026-12-15)

**Hecho y verificado en local**
- Servidor: 66 tests (auth, recuperación, sesiones, sync, privacidad, migraciones, límite de peticiones), `typecheck`, `lint`, `contract:check` y `npm audit --omit=dev` limpios.
- `JadeCore`: 28 tests (dinero, Llavero, bloqueo, recordatorios, motor de sync con conflictos y revocaciones). `JadeUI`: 6 tests. `JadeAPI`: 7 tests (middleware y fechas).
- App probada en el simulador contra la API local: login, perfil, familia, bajada y subida de `tags`, actividad, Ajustes y bloqueo.
- Revisión de seguridad hecha a mano (la habilidad `security-review` no arrancó sin `origin/HEAD`): sin hallazgos bloqueantes.

**Estado de producción (2026-12-16):** API desplegada con el commit `24ef9f5`, migración aplicada y cuenta propietaria creada con `create-owner`. Probado en local con dos cuentas: cada una ve lo familiar y solo lo suyo personal, y la actividad solo recoge lo familiar.

**Pendiente para dar la fase por cerrada (lo hace Sergio)**
1. Poner `JWT_SECRET` (hexadecimal, 32 bytes) en las variables de entorno de Hostinger **antes** de desplegar: la API no arranca sin él.
2. Autorizar el push a `main` (redespliega Hostinger y aplica las migraciones al arrancar).
3. Ejecutar `npm run create-owner` por SSH (la contraseña se pide por terminal).
4. Instalar la IPA nueva en los dos iPhone, aceptar la invitación de Helena y comprobar que una etiqueta familiar creada en uno aparece en el otro.

**Notas de diseño que quedan anotadas**
- El bloqueo por 5 intentos permite que alguien bloquee la cuenta durante 15 min (compromiso aceptado en una app de dos personas).
- El `familyId` del token no se revalida en cada petición: si algún día se pudiera expulsar a alguien de la familia, hay que revocar sus sesiones en ese mismo momento.
- El Llavero sobrevive a reinstalar la app: tras reinstalar, la sesión sigue ahí hasta cerrar sesión o caducar.
- La app en depuración acepta `JH_TEST_EMAIL`/`JH_TEST_PASSWORD` como variables de entorno del proceso; no existe en Release.

## Fase 2 — Lo de cada día

- [ ] Lista de la compra: varias listas, supermercados, categorías, modo supermercado a una mano, marcar con un toque, quién añadió y quién compró, productos habituales, historial.
  - *Hecho (2026-12-16):* sync por entidades, tablas `stores/products/shopping_lists/shopping_items`, listas, supermercado con orden de pasillos, categorías, marcar con un toque con quién lo cogió, habituales, modo supermercado (lienzo `ShopMobile`), probado de extremo a extremo en el simulador.
  - *Pendiente:* pantalla de historial (el repositorio ya lo da), editor del orden de pasillos de un supermercado, edición de cantidad/precio de un artículo.
- [ ] Despensa: ubicaciones, seguimiento exacto y simple, controles rápidos, caducidades, agotados, regla de reposición, escáner de código de barras (catálogo propio).
  - *Hecho (2026-12-16):* tablas `pantry_*`, existencias con seguimiento exacto (− / +) y simple (Hay / Poco / Agotado), caducidades y contadores de «caducan pronto» y «agotados», regla de reposición en el servidor (sin duplicar), lector de códigos con VisionKit contra el catálogo propio (entrada manual donde no hay cámara).
  - *Pendiente:* añadir/editar ubicaciones, fijar la caducidad desde la ficha, historial de movimientos en pantalla, probar el escáner en un iPhone real (el simulador no tiene cámara).
- [x] Comando `confirm_purchase` (despensa + gasto familiar básico, aunque las finanzas completas lleguen en la fase 5). *(2026-12-16: atómico e idempotente; el gasto vive solo en `purchases` hasta la fase 5; una compra personal solo la ve quien pagó. «Terminar compra» del modo supermercado ya lo usa.)*
- [x] Tareas del hogar: asignación, turnos alternos, recurrencias, subtareas, vistas Hoy / Semana / Por persona / Por estancia.
  - *Hecho (2026-12-16):* `rooms`, `task_lists`, `tasks` y `task_completions` (ámbito personal o familiar; el historial hereda el de su tarea y el servidor lo exige). Recurrencias RRULE (diaria, semanal con días, mensual, anual), siguiente fecha calculada desde hoy, turno alterno entre dos personas, subtareas que se reinician en cada vuelta. Completar una familiar deja «ha completado…» en la actividad; una personal, nada.
  - *Pendiente:* editor de estancias y listas de tareas, elegir días concretos en la repetición semanal desde la hoja, recordatorios locales de vencimiento (van con el centro de recordatorios).
- [x] Jade: perfil, acciones rápidas («Ha comido», medicación, cuidado), última acción con quién y cuándo, recordatorios, peso.
  - *Hecho (2026-12-16):* `pets`, `pet_events` y `pet_schedules` (siempre familiares); ficha, registro rápido con «Deshacer» (comida, medicación, arenero, cepillado), última acción con quién y cuándo, comidas de hoy, peso con gráfica y tendencia, vacunas/desparasitación/veterinario con próxima fecha. Lo registrado deja «ha anotado…» en la actividad.
  - *Pendiente:* recordatorios locales de medicación y de próximas fechas (centro de recordatorios), editar la ficha y las rutinas, foto, microchip y seguro (llegan con Documentos y Seguros), gasto de Jade (fase 5).
- [x] Inicio: saludo, bloques de compra, tareas, Jade y actividad reciente; personalizar y reordenar bloques.
  - *Hecho (2026-12-16):* «Tu día» con lo de hoy y lo atrasado, tarjetas de Compra, Despensa, Tareas y Jade (con «Ha comido» en un toque), actividad reciente, y «Personalizar Inicio» (ocultar y reordenar; solo en este iPhone). Las tarjetas respetan los módulos activos.
  - *Pendiente:* bloques de fases posteriores (finanzas, viajes, menú, casa, objetivo común) y el aviso/campana de novedades.
- [x] Creación rápida para producto y tarea. *(El «+» de Inicio; el producto va a la primera lista activa y crea «Compra» si no hay ninguna. Gasto, deseo y nota llegarán con sus módulos.)*
- [x] Centro de actividad familiar. *(Pantalla propia agrupada por día, con caché local persistente que se borra al cerrar sesión. Solo recibe lo familiar que ya filtra el servidor.)*

**Estado de la fase 2 (2026-12-16):** todo funciona de extremo a extremo en local (servidor + simulador). Quedan sin marcar «Lista de la compra» y «Despensa» por los flecos que cada una lista como *Pendiente*; ninguno bloquea el uso diario. **No está desplegado**: los commits de la fase siguen solo en local a la espera de aprobar el push (que redespliega Hostinger).

**Revisión de seguridad de la fase 2 (manual, sync y privacidad):**
- Correcto: `owner_id` y `family_id` salen del token; un registro personal ajeno da 403 sin revelar nada (lectura, edición y borrado, con test por tabla nueva); solo el dueño cambia el ámbito; pasar a personal revoca al otro integrante; la actividad solo se genera para registros familiares y la caché local se borra al cerrar sesión; `purchases` solo la escribe el servidor; entradas validadas con Zod y relaciones comprobadas dentro de la familia.
- Corregido: `Recurrencia.siguiente` podía no terminar con fechas absurdas (ahora tiene tope y test).
- Aceptado (confianza entre los dos integrantes): quien anota puede poner a la otra persona como autora de una acción de Jade o de una finalización; el centro de actividad usa siempre al autor real (el token). Una tarea puede apuntarse a sí misma como padre y desaparecería de las vistas; solo afecta a quien lo hace.
- Higiene de la fase 1: la contraseña de la base de datos de producción se cambió el 2026-12-16 y se actualizó `DATABASE_URL` en Hostinger.

## Fase 3 — Cocina

Decisiones y plan en `docs/PHASE3_PLAN.md`.

- [x] Recetario con ingredientes enlazados a productos, ajuste de comensales. *(2026-12-16)*
  - *Hecho:* `recipes`, `recipe_ingredients` y `recipe_steps` (siempre familiares). Lista con búsqueda por nombre, categoría o ingrediente (sin tildes ni mayúsculas) y favoritas; ficha del lienzo `RecipeMobile` con valoración, tiempos, dificultad, comensales (escala las cantidades) y disponibilidad de cada ingrediente según la despensa (hay / queda poco / falta / sin comprobar); editor con ingredientes y pasos con temporizador opcional. Cada ingrediente se enlaza por nombre con el catálogo de productos y, si no existe, lo crea. «Añadir los N que faltan a la compra» resta lo que hay en casa (misma unidad) y no duplica.
  - *Pendiente:* **fotos** (`cover_attachment_id`, `recipe_images`): dependen del módulo de archivos (`/files` sigue siendo un esqueleto); la ficha usa un icono. Reordenar ingredientes y pasos arrastrando; importar recetas (regla 7: no hay servicios externos).
- [x] Menú semanal (lunes a domingo) con momentos configurables y disponibilidad de ingredientes según la despensa. *(2026-12-16)*
  - *Hecho:* `meal_slots` y `meal_plan_entries`. Semana de lunes a domingo con navegación, momentos activables y propios (Desayuno apagado, Comida y Cena por defecto), receta o texto libre («Cena fuera»), comensales por comida, etiqueta «Faltan N» / «✓ En casa» / «Cocinada».
  - *Pendiente:* arrastrar entre días (en móvil se elige el día desde el hueco, como indica el lienzo), vista de escritorio del lienzo `MealPlanDesktop` (Fase 9), borrar o reordenar momentos, enlazar «Cena fuera» con un plan en pareja (Fase 6). El servidor no impide dos comidas en el mismo hueco si dos iPhone lo crean a la vez; la app enseña la primera.
- [x] Comandos `generate_shopping_from_plan` y `cook_meal` (corrección de cantidades antes de descontar). *(2026-12-16)*
  - *Hecho:* ambos atómicos y con la familia bloqueada. `cook_meal` recibe las cantidades **ya corregidas** (la app propone ingredientes × comensales frente a la despensa y la persona ajusta), nunca deja la existencia por debajo de cero, es idempotente por comida, deja movimientos `cooked` con referencia a la comida, repone si algo queda agotado y escribe «ha cocinado…» en la actividad. `generate_shopping_from_plan` suma las comidas sin cocinar del rango (máximo 31 días), resta la despensa cuando puede comparar (misma unidad o nivel), salta los ingredientes sin producto enlazado y es idempotente (sube un artículo abierto a lo que falta, nunca lo baja ni lo duplica). 21 tests nuevos, incluidos los de otra familia y todo-o-nada.
  - *Pendiente:* conversión entre unidades (g↔kg, ml↔l): hoy, con unidades distintas, no se descuenta ni se compra «a ojo».
- [x] Modo cocina paso a paso con botones grandes, temporizadores y pantalla siempre encendida. *(2026-12-16)*
  - *Hecho:* pantalla del lienzo `CookMode` (comensales, progreso, paso gigante, ingredientes del paso con cantidades escaladas, temporizador de un toque, «¡Listo! Descontar»). `isIdleTimerDisabled` mientras está abierto. Los temporizadores guardan la hora de fin (siguen bien con la pantalla apagada) y programan un aviso local genérico («Temporizador de cocina»), que no revela nada en la pantalla bloqueada. «Cocinar ahora» desde una receta la apunta en el hueco libre de hoy para poder descontar; si hoy no queda hueco, no pisa lo planificado.
  - *Pendiente:* probar los avisos y la pantalla encendida en un iPhone real (el simulador no apaga la pantalla). Los ingredientes de cada paso salen de coincidir palabras del texto con los nombres (sin IA): un paso que no nombra ningún ingrediente no muestra chips.
- [x] Bloque «Menú del día» en Inicio. *(Comida y Cena de hoy con su estado, «Añadir lo que falta a la compra» y enlace al menú; respeta el módulo «Despensa y recetas» y se puede ocultar y reordenar.)*

**Estado de la fase 3 (2026-12-16):** todo funciona de extremo a extremo en local (servidor + simulador): receta → menú → «Faltan 2» → cocinar paso a paso con temporizador → corregir cantidades → despensa descontada y comida marcada. Tests: servidor 125 (13 archivos), JadeCore 81. **No está desplegado**: los commits de la fase siguen solo en local a la espera de aprobar el push. La migración `0005_fase3_cocina` se aplica sola al arrancar la API.

**Revisión de seguridad de la fase 3 (manual, comandos atómicos y privacidad):**
- Correcto: todo es familiar y toda consulta de los comandos filtra por `family_id`; `owner_id` y `family_id` salen del token; relaciones (receta, producto, momento) comprobadas dentro de la familia al sincronizar; los comandos bloquean la fila de la familia, son todo o nada y rechazan ids de otra familia con 403 sin revelar si existen; entradas validadas con Zod (cantidades acotadas, máximo 100 líneas, rango de 31 días); la compra generada se acota a un máximo por artículo; la actividad solo lleva el nombre de la receta y quién cocinó. No se toca ningún dato personal ni `gift_reservations`.
- Aceptado (confianza entre los dos integrantes): cualquiera de los dos puede marcar una comida como cocinada o editarla por sync sin pasar por el comando (en ese caso no descuenta despensa).

## Fase 4 — Finanzas personales

Decisión previa tomada: **sin cifrado de extremo a extremo**; cifrado de campos en servidor (`docs/PRIVACY.md` §9, `docs/PHASE4_PLAN.md`).

- [x] Cuentas de todos los tipos, movimientos, transferencias, ajustes de saldo. *(saldo siempre calculado, nunca guardado)*
- [~] Categorías y subcategorías. **Pendiente:** etiquetas en movimientos y adjuntos (no existe `/files` todavía).
- [x] Movimientos recurrentes (la app los crea al abrir; id determinista por regla y fecha, sin duplicados entre iPhone; modo «solo avisar»).
- [x] Presupuestos mensuales y anuales (con arrastre opcional).
- [x] Objetivos de ahorro con aportaciones y celebración al cumplirlos.
- [x] Patrimonio neto, valoraciones de inversiones, evolución mensual (12 meses) y por años, ingresos/gastos (6 meses) y donut del gasto con Swift Charts.
- [~] Suscripciones: renovaciones, pruebas, historial de precios, avisos en la app y notificación local genérica (sin nombres ni importes), pantalla según `SubsMobile`. **Pendiente:** suscripciones **familiares** (el servidor ya las admite; la app solo crea personales hasta la fase 5) y ver la pantalla con datos en simulador o dispositivo.
- [x] Bloque de resumen financiero en Inicio con ocultación de importes.
- [~] Creación rápida de gasto desde «+». El selector Personal / Familia muestra «Familia: próximamente» hasta la fase 5.

**Revisión de seguridad (manual, 4A–4D):** las 13 entidades financieras sincronizan con `actividad: "nunca"` (nada en el centro de actividad); toda relación (cuenta, categoría, regla, objetivo, suscripción…) exige el mismo ámbito y que sea visible para quien escribe (403 si no); Helena no ve nada personal de Sergio (tests de privacidad en `server/test/finanzas.test.ts`); no hay notificaciones ni logs con importes.

**Sync tras actualizar la app:** una versión antigua ignoraba los tipos que no conocía y avanzaba el cursor, así que no llegaban al actualizar. Ahora el cursor vuelve a 0 cuando cambia el conjunto de tipos conocidos.

**Diferido / a vigilar:** cifrado de IBAN (aún no hay utilidad de cifrado de campos), adjuntos, caso límite de categorías de partida duplicadas si dos iPhone arrancan sin conexión a la vez, comprobar en el iPhone que las notificaciones de renovación llegan, pruebas de editores en dispositivo (el simulador no permite teclear). Nada de la fase 4 está desplegado todavía: la migración `0006`–`0008` se aplicará al arrancar la API tras el push.

## Fase 5 — Finanzas familiares

Decisión de Sergio (2026-12-17): **no hay «quién debe a quién»**. Se retiran los repartos, las liquidaciones y el saldo entre los dos.

- [x] Cuentas comunes, gastos e ingresos familiares, con «Dinero común» en el área Familia.
- [x] Aportaciones (cada persona edita solo las suyas) con lo aportado en el mes; opcionalmente, la salida privada en una cuenta propia.
- [x] Hipoteca y préstamos comunes, seguros y suministros, con el coste fijo al mes.
- [x] Presupuestos, objetivos y recurrentes familiares.
- [x] Ningún cálculo familiar lee datos personales (servidor: cuentas comunes obligatorias; app: cada pantalla filtra por ámbito). Tests en `server/test/comun.test.ts` y `ComunTests.swift`.
- [ ] Pendiente: número de póliza y referencia de contrato (necesitan el cifrado de campos), (las suscripciones familiares y la edición de préstamos ya están).
- [ ] Pendiente: probar en los dos iPhone.

**Revisión de seguridad (manual):** `fam_*` es siempre familiar; aportar o crear un préstamo sobre una cuenta personal devuelve 403; editar o borrar la aportación del otro devuelve 403; sin actividad ni notificaciones con importes. Desplegar el servidor **antes** de instalar la app nueva (uno antiguo rechaza los tipos `fam_*` y la sincronización se detiene). Las dos personas deben actualizar: una app antigua mezclaría las cuentas comunes en «Mis finanzas».

## Fase 6 — Deseos, regalos y planes

- [x] Lista de deseos de cada uno (productos y experiencias) en cuadrícula, lista y detalle. *(2026-12-17)*
  - *Hecho (fotos y enlaces):* una foto por deseo (subida con sesión a `FILES_DIR`, descarga bajo demanda, funciona sin conexión y sube después) y enlace visible en tarjeta, ficha y formulario.
  - *Pendiente:* el servidor no borra del disco las fotos quitadas; las copias de seguridad deben incluir `FILES_DIR`; probar una subida real en producción.
- [x] Regalos secretos completos con todos los tests de `docs/PRIVACY.md` §4. *(2026-12-17)*
  - *Pendiente:* apuntar el precio real como gasto desde el regalo (hoy se guarda solo en la reserva, así que no puede acabar en las finanzas comunes).
- [x] Sección privada «Regalos pendientes de entregar». *(2026-12-17; aparece solo junto a la lista de la otra persona. Aviso local la víspera a las 20:00, con texto que no menciona regalos.)*
- [x] Planes en pareja con favoritos, coincidencias, colecciones, filtros y «¿Qué hacemos hoy?» con la animación del dado. *(2026-12-17)*
  - *Pendiente:* enlazar «Cena fuera» del menú con un plan; enlace web en el formulario del plan.
- [x] Creación rápida de deseo y plan. *(2026-12-17, desde el «+» de Inicio.)*

**Estado de la fase 6 (2026-12-17):** probado en el simulador contra la API local: ver el deseo de la otra persona, reservarlo en secreto, verlo en pendientes, lista de planes y dado. **No probado a mano:** formularios de deseo y plan (el simulador no escribe texto), seguimiento del regalo, colecciones y entrega de avisos. **Desplegado el 2026-12-17** (commit `8cef164`; migraciones hasta `0011_fase6_fotos` aplicadas y `FILES_DIR` presente en el panel). **Pendiente:** instalar la IPA nueva en los dos iPhone y probar allí.

**Revisión de seguridad de la fase 6 (manual, privacidad de regalos):**
- Correcto: `gift_reservations` tiene ámbito personal fijado por el servidor y sin actividad; el destinatario no la recibe por sync, no puede leerla, editarla ni borrarla (403), y reservar no cambia el deseo (ni su versión). No se puede reservar un deseo propio ni de otra familia. Solo la persona dueña edita su deseo y su favorito. Los enlaces solo admiten `http`/`https`. Los avisos usan texto genérico y se borran al cerrar sesión, junto con los datos locales.
- Fotos: sesión obligatoria antes de leer el cuerpo, solo JPEG (comprobado por sus primeros bytes), id validado como UUID (sin rutas), otra familia recibe 404/403 y solo se ponen fotos propias en deseos propios. Los metadatos se quitan en el iPhone, no en el servidor.
- A tener en cuenta: la protección de la reserva en el iPhone de quien regala es la de la app (Face ID); quien use ese iPhone desbloqueado la ve.

## Fase 7 — Viajes y pasaporte

- [x] Datos de países incluidos en la app (ISO, nombre en español, continente) y GeoJSON Natural Earth 1:50M. *(2026-12-17, en local. Natural Earth 1:50M, dominio público, reducido a `JadeCore/Resources/mundo.json`: solo contornos y código ISO.)*
- [x] Mapa del mundo (`MapaView`) con proyección Equal Earth, selección de país, zoom y modos juntos, cada uno y soñados (el próximo se marca encima). *(2026-12-17, en local. En modo «cada uno», Escocia cuenta como Reino Unido.)*
- [x] Parches y medallas: los 10 parches del lienzo dibujados en SwiftUI, otros 18 y las 12 medallas convertidos del lienzo (`ParchesPaises`, `MedallasLogros`) a `JadeUI/Resources/lienzo.json`, y plantilla para el resto de países; estados digitales y físicos; vitrina, vista mochila y ficha de país. *(2026-12-17, en local.)*
- [x] Animación de parche desbloqueado. *(2026-12-17, en local: al apuntar un país nuevo o terminar un viaje; respeta «Reducir movimiento».)*
- [~] Logros automáticos y manuales. *(2026-12-17, en local: 5 automáticos y 7 manuales.)*
- [~] Viajes: ficha, itinerario, reservas, equipaje, presupuesto y gastos, experiencias pendientes. *(2026-12-17, en local.)*
- [~] Destinos soñados con preferencias y coincidencias. *(2026-12-17, en local, con zona, prioridad, época, presupuesto y notas.)*
- [~] Registro de países visitados antes de la app. *(2026-12-17, en local.)*

**Estado de la entrega 1, pasaporte (2026-12-17):** tests del servidor (165) y de `JadeCore` (125) en verde; en el simulador contra la API local, apuntar una visita, coser el parche, soñar un país y ver la sincronización. **No probado a mano:** logros manuales, mochila, lista de soñados, «solo yo / solo la otra persona», fecha de visita y quitar. **Sin desplegar.**
**Estado de la entrega 2, viajes (2026-12-17):** tests del servidor (167) y de `JadeCore` (128) en verde; en el simulador, crear un viaje, añadir una reserva (localizador cifrado en la base de datos) y marcarlo como terminado. **No probado a mano:** itinerario, añadir equipaje, experiencias, enlazar gastos, editar y borrar. **Antes de desplegar hay que definir `FIELD_ENCRYPTION_KEY` en Hostinger:** sin ella, una reserva con localizador bloquea la sincronización de ese iPhone. **Sin desplegar.**

## Fase 8 — Casa, proyectos, archivo y recordatorios

- [ ] Nuestra casa: estancias, fotos, medidas, inspiración, bienes y garantías, contactos.
- [ ] Comparador de alternativas con votos de los dos.
- [ ] Proyectos familiares: lista, tablero Kanban, hitos, decisiones, gasto real enlazado.
- [ ] Archivo familiar: carpetas, listado, cuadrícula, previsualización, escaneo con cámara, documentos sensibles con Face ID.
- [ ] Centro de recordatorios: hoy, 7 días, mes, histórico; avisos derivados de todos los módulos.
- [ ] Buscador universal (local) y bandeja de entrada.
- [ ] Share Extension, si la fase 0 confirmó que funciona.

## Fase 9 — Mac (e iPad)

- [ ] Activar macOS 26 en el target; barra lateral contraíble por áreas y módulos.
- [ ] Vistas divididas, tablas con orden y filtros, acciones múltiples, atajos de teclado.
- [ ] Pantallas de escritorio del lienzo: Inicio, Finanzas, Menú semanal, Comparador, Mapa, Archivo, Proyectos.
- [ ] Firma para ejecutar en local con el Apple ID gratuito.
- [ ] iPad: maestro-detalle en vertical y horizontal (lienzo «iPad horizontal · Inicio» y «iPad vertical · Archivo»).

## Fase 10 — Pulido

- [ ] Revisión completa de accesibilidad (VoiceOver, Dynamic Type, contraste, reducir movimiento).
- [ ] Todas las microanimaciones de `docs/DESIGN_TOKENS.md` §5.
- [ ] Exportación completa y copia de seguridad desde Ajustes.
- [ ] Lista de comprobación final del brief (§30) revisada punto por punto.

---

## Registro de decisiones

| Fecha | Decisión |
|---|---|
| 2026-12-15 | Distribución gratuita con SideStore; sin cuenta de desarrollador de pago |
| 2026-12-15 | API en Node + TypeScript en el hosting compartido de Hostinger; Rust descartado (requiere VPS) |
| 2026-12-15 | Drizzle en lugar de Prisma, para no depender de binarios nativos en Hostinger |
| 2026-12-15 | API en `jh-api.viajesukiyo.com`, cerrada con registro por invitación |
| 2026-12-15 | iOS 26 mínimo; iPhone primero, Mac en la fase 9 |
| 2026-12-15 | El lienzo «Lenguaje vivo v2» sustituye a SF Pro por Bricolage Grotesque + Inter + Newsreader |
| 2026-12-15 | `/health` sin `X-JH-Client` responde solo `{"status":"ok"}`; con la clave correcta añade `db: up/down`. El resto de rutas sin cabecera dan 404 (`docs/PRIVACY.md` §7) |
| 2026-12-15 | Proyecto Xcode generado con XcodeGen desde `apple/project.yml` (el `.xcodeproj` se regenera) |
| 2026-12-15 | Fuentes como TTF variables de Google Fonts (OFL) en `apple/JadeHome/Resources/Fonts/`; pesos por `Font.weight` |
| 2026-12-15 | Extensiones (widget, Share) con App Group **opcional** en el IPA (`--app-group`), para no impedir la instalación si la firma gratuita no lo admite |
| 2026-12-15 | Fase 1: entidad de prueba del sync = `tags`; migraciones al arrancar la API con bloqueo `GET_LOCK` (el shell de Hostinger no ve las variables del panel) |
| 2026-12-15 | Fase 1: cada operación del motor de sync usa un `ModelContext` nuevo para no pisar ediciones recientes con copias antiguas |
| 2026-12-15 | Fase 1: cliente `JadeAPI` generado con swift-openapi-generator (plugin SPM) sobre un enlace simbólico a `contract/openapi.yaml` |
| 2026-12-16 | Fase 1: la instalación en el iPhone de Helena y la prueba de invitación real se aplazan hasta que la app esté terminada; mientras, se prueba solo con el iPhone de Sergio y con cuentas de prueba en local |
| 2026-12-16 | `create-owner` acepta los datos por variables de entorno (`JH_OWNER_*`) porque el prompt oculto de readline no funcionaba por SSH en Hostinger |
