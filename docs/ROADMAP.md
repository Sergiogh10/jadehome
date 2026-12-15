# JadeHome — Hoja de ruta

Cada fase termina con algo que Sergio y Helena pueden usar de verdad en sus iPhone. No se empieza una fase sin cerrar la anterior.

**Fase actual:** 0 — Prueba técnica (código listo; faltan las pruebas en dispositivo y en Hostinger)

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

- [ ] Monorepo con la estructura de `CLAUDE.md`, `.gitignore`, licencias de fuentes.
- [ ] `JadeUI`: tokens completos, `JadePressableStyle`, `JadeCard`, `JadeButton`, `ScopeToggle`, `JadeTabBar`, `FigureView`, estados de pantalla.
- [ ] `contract/openapi.yaml` con auth, `/me`, `/sync/*`, `/files`; cliente `JadeAPI` generado; `npm run contract:check`.
- [ ] Servidor: auth completa (login, refresh, logout, invitaciones, código de recuperación, bloqueo por intentos), `create-owner`, rate limit, cabecera de cliente, `noindex`.
- [ ] Motor de sync (push, pull, conflictos, revocaciones, tombstones) probado con **una** entidad de prueba.
- [ ] `JadeCore`: sesión en el Llavero, Face ID, velo en segundo plano, bandeja de salida, `Money`, formateadores es-ES, programador de notificaciones.
- [ ] App: onboarding (bienvenida en 3 pasos, login, aceptar invitación, elegir módulos), barra de navegación con las 5 áreas vacías, Ajustes básicos (perfil, apariencia, ocultar importes, sesiones, cerrar sesión).
- [ ] Tests de privacidad genéricos del repositorio base.

**Hecho cuando:** Helena acepta la invitación desde su iPhone, los dos ven la familia y un cambio de prueba aparece en el otro iPhone.

## Fase 2 — Lo de cada día

- [ ] Lista de la compra: varias listas, supermercados, categorías, modo supermercado a una mano, marcar con un toque, quién añadió y quién compró, productos habituales, historial.
- [ ] Despensa: ubicaciones, seguimiento exacto y simple, controles rápidos, caducidades, agotados, regla de reposición, escáner de código de barras (catálogo propio).
- [ ] Comando `confirm_purchase` (despensa + gasto familiar básico, aunque las finanzas completas lleguen en la fase 5).
- [ ] Tareas del hogar: asignación, turnos alternos, recurrencias, subtareas, vistas Hoy / Semana / Por persona / Por estancia.
- [ ] Jade: perfil, acciones rápidas («Ha comido», medicación, cuidado), última acción con quién y cuándo, recordatorios, peso.
- [ ] Inicio: saludo, bloques de compra, tareas, Jade y actividad reciente; personalizar y reordenar bloques.
- [ ] Creación rápida para producto y tarea.
- [ ] Centro de actividad familiar.

## Fase 3 — Cocina

- [ ] Recetario con ingredientes enlazados a productos, ajuste de comensales, fotos.
- [ ] Menú semanal (lunes a domingo) con momentos configurables y disponibilidad de ingredientes según la despensa.
- [ ] Comandos `generate_shopping_from_plan` y `cook_meal` (corrección de cantidades antes de descontar).
- [ ] Modo cocina paso a paso con botones grandes, temporizadores y pantalla siempre encendida.
- [ ] Bloque «Menú del día» en Inicio.

## Fase 4 — Finanzas personales

Antes de empezar: **decidir el cifrado de extremo a extremo** (`docs/PRIVACY.md` §9).

- [ ] Cuentas de todos los tipos, movimientos, transferencias, ajustes de saldo.
- [ ] Categorías y subcategorías, etiquetas, adjuntos.
- [ ] Movimientos recurrentes.
- [ ] Presupuestos mensuales y anuales.
- [ ] Objetivos de ahorro con aportaciones y celebración al cumplirlos.
- [ ] Patrimonio neto, valoraciones de inversiones, evolución mensual y anual con Swift Charts.
- [ ] Suscripciones (personales y familiares): renovaciones, pruebas, historial de precios, avisos.
- [ ] Bloque de resumen financiero en Inicio con ocultación de importes.
- [ ] Creación rápida de gasto con selector Personal / Familia.

## Fase 5 — Finanzas familiares

- [ ] Cuentas comunes, gastos compartidos, ingresos familiares.
- [ ] Reglas de reparto (50/50, 60/40, porcentaje, fijo, por gasto).
- [ ] Aportaciones y saldo entre los dos, liquidaciones.
- [ ] Hipoteca y préstamos comunes, seguros, suministros.
- [ ] Presupuestos y objetivos familiares.
- [ ] Verificar de nuevo que ningún cálculo familiar lee datos personales.

## Fase 6 — Deseos, regalos y planes

- [ ] Lista de deseos de cada uno (productos y experiencias) en cuadrícula, lista y detalle.
- [ ] Regalos secretos completos con todos los tests de `docs/PRIVACY.md` §4.
- [ ] Sección privada «Regalos pendientes de entregar».
- [ ] Planes en pareja con favoritos, coincidencias, colecciones, filtros y «¿Qué hacemos hoy?» con la animación del dado.
- [ ] Creación rápida de deseo y plan.

## Fase 7 — Viajes y pasaporte

- [ ] Datos de países incluidos en la app (ISO, nombre en español, continente) y GeoJSON Natural Earth 1:50M.
- [ ] `WorldMapView` con proyección Equal Earth, selección de país y modos (juntos, individual, próximos, deseados).
- [ ] Parches: SVG de los 8 países del lienzo y plantilla para el resto; estados digitales y físicos; vitrina, vista mochila y ficha de país.
- [ ] Animación de parche desbloqueado.
- [ ] Logros automáticos y manuales.
- [ ] Viajes: ficha, itinerario, reservas, equipaje, presupuesto y gastos, experiencias pendientes.
- [ ] Destinos soñados con preferencias y coincidencias.
- [ ] Registro de países visitados antes de la app.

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
