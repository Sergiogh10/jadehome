# JadeHome — Instrucciones para Claude Code

JadeHome es una app **privada** de gestión personal y familiar para dos personas: Sergio y Helena (y su gata Jade). No se publica en la App Store, no tiene usuarios externos y nunca los tendrá.

Antes de tocar código, lee los documentos de `docs/` que afecten a la tarea:

| Documento | Cuándo leerlo |
|---|---|
| `docs/ARCHITECTURE.md` | Siempre al empezar una fase o crear una pieza nueva |
| `docs/DATA_MODEL.md` | Cualquier cambio en tablas, modelos SwiftData o contrato |
| `docs/PRIVACY.md` | Cualquier endpoint, consulta, notificación, búsqueda o actividad |
| `docs/DESIGN_TOKENS.md` | Cualquier vista o componente de interfaz |
| `docs/ROADMAP.md` | Para saber en qué fase estamos y qué cuenta como «hecho» |

El diseño visual de referencia está en el lienzo de Claude Design «JadeHome» (45 pantallas). Si una pantalla del lienzo contradice el brief original, **manda el lienzo**.

---

## Stack (decidido, no cambiar sin preguntar)

- **App:** Swift 6, SwiftUI, SwiftData, Swift Charts, VisionKit, LocalAuthentication. **iOS 26 mínimo**. macOS 26 se activa en la fase 9 desde el mismo proyecto.
- **API:** Node.js LTS + TypeScript estricto + Fastify + Drizzle ORM + `mysql2` + Zod.
- **Base de datos:** MySQL en Hostinger (hosting web compartido), base `jadehome`.
- **Contrato:** `contract/openapi.yaml` (OpenAPI 3.1) es la **fuente de verdad** entre app y API.
- **Distribución:** SideStore con Apple ID gratuito. Sin App Store, sin TestFlight, sin cuenta de desarrollador de pago.

## Estructura del repositorio

```
jadehome/
├── CLAUDE.md
├── docs/
├── contract/openapi.yaml
├── server/                  # API Node + TypeScript
│   ├── src/{routes,services,repos,db,auth,sync,files,lib}
│   ├── drizzle/             # migraciones
│   └── test/
├── apple/
│   ├── JadeHome.xcodeproj
│   ├── JadeHome/            # target de la app (Features/<Área>/...)
│   └── Packages/
│       ├── JadeUI/          # tokens y componentes del «Lenguaje vivo v2»
│       ├── JadeCore/        # modelos, repositorios, motor de sync, formato
│       └── JadeAPI/         # cliente generado con swift-openapi-generator
└── scripts/                 # build-ipa.sh, backup, seed, utilidades
```

## Comandos

```bash
# Servidor
cd server && npm run dev            # API local en :3000 (MySQL local con Docker)
npm run test                        # Vitest
npm run typecheck && npm run lint
npm run db:generate && npm run db:migrate
npm run contract:check              # valida que las rutas cumplen openapi.yaml

# App
cd apple && xcodebuild -scheme JadeHome -destination 'platform=iOS Simulator,name=iPhone 17' test
./scripts/build-ipa.sh              # genera JadeHome.ipa para instalar con SideStore
```

Si un comando no existe todavía, créalo en la fase que toque en vez de improvisar otro nombre.

---

## Reglas que nunca se rompen

1. **Privacidad primero.** Cada registro tiene `scope` (`personal` | `family`) y `owner_id`. La API filtra **siempre** en la capa de repositorios; ninguna ruta consulta tablas directamente. Lee `docs/PRIVACY.md` antes de escribir una sola consulta.
2. **Regalos secretos.** `gift_reservations` solo la ve quien reserva. Nunca aparece en actividad, búsqueda, notificaciones, contadores ni respuestas de sync del destinatario. Hay tests obligatorios para esto.
3. **Contrato primero.** Un cambio de API empieza en `contract/openapi.yaml`. Después se regenera el cliente Swift y se adaptan las rutas. Nunca al revés.
4. **Sin dependencias nativas en el servidor.** Hostinger compartido compila en sus máquinas: nada de `argon2`, `bcrypt`, `sharp`, Prisma ni binarios. Usa `node:crypto` (scrypt, AES-256-GCM) y librerías JS puras.
5. **Sin inteligencia artificial.** Ni asistentes, ni LLM, ni sugerencias generadas. Solo reglas, cálculos y automatizaciones convencionales.
6. **Sin calendario independiente.** Las fechas viven en el centro de recordatorios.
7. **Sin integraciones externas no definidas.** Nada de conexiones bancarias, APIs de productos por código de barras ni servicios de terceros.
8. **Sin secretos en el repo.** Credenciales en variables de entorno de Hostinger (servidor) y en el Llavero (app). `.env` está en `.gitignore`.
9. **Sin competición entre integrantes.** Nada de puntos, rankings ni marcadores en tareas o viajes.

## Formato regional

Español de España (`es_ES`), euro, sistema métrico, semana que empieza en lunes, formato de 24 h. Todo el texto de la interfaz en español, en String Catalog. Datos de ejemplo realistas, nunca Lorem Ipsum. El dinero se guarda como **céntimos enteros** (`BIGINT` / `Int64`) y se muestra con `Decimal`.

## Convenciones de código

**Swift**
- Concurrencia estricta de Swift 6. `@Observable` para el estado de las vistas, `@Query` de SwiftData para leer datos locales.
- Las vistas no escriben en SwiftData directamente: llaman a un repositorio de `JadeCore`, que guarda y encola el cambio en la bandeja de salida de sync.
- Componentes visuales siempre desde `JadeUI`. Ningún color, radio o sombra escrito a mano en una vista.
- Tests con Swift Testing para `JadeCore` (sync, dinero, privacidad, recurrencias).

**TypeScript**
- `strict: true`, sin `any`. Zod valida toda entrada.
- Capas: `routes` (HTTP) → `services` (reglas) → `repos` (Drizzle con filtro de ámbito). Las rutas no importan Drizzle.
- Errores con un formato único `{ error: { code, message } }`, mensajes en español.
- Vitest para unidades e integración contra un MySQL de pruebas.

## Cómo trabajar

1. Mira en `docs/ROADMAP.md` la fase actual y su criterio de «hecho».
2. Si el repositorio usa **ECC (Everything Claude Code)**, sigue su flujo: planificar → tests primero → implementar → revisión de código → revisión de seguridad. La revisión de seguridad es obligatoria en todo lo que toque auth, sync, archivos o privacidad.
3. Trabaja por incrementos pequeños y verificables. Un módulo no está terminado hasta que tiene estados vacío, carga, error y sin conexión (ver `docs/DESIGN_TOKENS.md`).
4. Si algo de los documentos es ambiguo o choca con la realidad (por ejemplo, un límite de Hostinger o de la cuenta gratuita de Apple), **para y pregunta** en vez de inventar una solución.
5. Al cerrar una fase, actualiza `docs/ROADMAP.md` con lo hecho y lo pendiente.
