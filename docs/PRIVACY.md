# JadeHome — Privacidad y seguridad

Este documento es **normativo**: cualquier código que lo contradiga es un error, aunque funcione.

## 1. Modelo de amenazas

Protegemos frente a:

1. **Personas de internet.** Nadie sin cuenta debe poder leer ni escribir nada, ni saber qué hay detrás de la API.
2. **El otro integrante.** Sergio no puede ver el espacio personal de Helena, ni Helena el de Sergio. Tampoco por accidente: contadores, búsquedas, notificaciones o la actividad no pueden filtrar nada.
3. **El destinatario de un regalo.** No puede descubrir que su deseo está reservado o comprado.
4. **Un iPhone perdido o desbloqueado.** Face ID para abrir, velo en el selector de apps, tokens en el Llavero.
5. **Una copia de la base de datos.** Los campos más sensibles están cifrados y las contraseñas, con hash.

No protegemos frente a un atacante con control total del servidor de Hostinger, salvo que se active el cifrado de extremo a extremo (§9).

## 2. Ámbitos

| Ámbito | Quién lo ve | Quién lo edita | Icono en la interfaz |
|---|---|---|---|
| `personal` | Solo `owner_id` | Solo `owner_id` | Candado |
| `family` | Los dos miembros de la familia | Los dos (salvo excepciones abajo) | Dos personas |

El color nunca va solo: siempre icono más texto («Personal · privado», «Familia · compartido»).

### Excepciones de edición en el ámbito familiar

- `wishes`: solo el dueño del deseo puede editarlo o borrarlo. El otro solo lo ve.
- `plan_favorites`, `comparison_votes`, `dream_destination_prefs`: cada uno solo crea o borra los suyos.
- `fam_contributions`: cada uno registra las suyas; el otro puede verlas pero no editarlas.
- `activity_events`: solo los escribe el servidor.

## 3. Cómo se aplica en el servidor

1. Toda consulta pasa por un repositorio que recibe un `Viewer { userId, familyId }`.
2. El filtro base de lectura es siempre:
   ```sql
   family_id = :familyId AND (scope = 'family' OR owner_id = :userId) AND deleted_at IS NULL
   ```
   Con las reglas adicionales de cada tabla (por ejemplo, `gift_reservations` añade `giver_id = :userId`).
3. En escritura, el servidor ignora `owner_id` y `family_id` que vengan del cliente y los toma del token.
4. Un registro `personal` nunca puede pasar a `family` ni al revés salvo por su dueño. Si cambia de ámbito, el otro usuario lo recibe en `revoked` en el siguiente pull.
5. `entity_links` solo se devuelve si el usuario ve los dos extremos.
6. Los cálculos familiares (saldos, liquidaciones, presupuestos) **no leen nunca** tablas con `scope = personal`.

### Tests obligatorios (servidor)

Para **cada** tabla sincronizable existe un test que comprueba que:
- Helena no recibe en `/sync/pull` registros personales de Sergio, y viceversa.
- Un `push` de Helena sobre un registro personal de Sergio devuelve `403` y no cambia nada.
- Un `push` que intenta poner `owner_id` de otro usuario se ignora.

## 4. Regalos secretos

Escenario: Sergio reserva el deseo «Cámara Fujifilm» de Helena.

1. Se crea una fila en `gift_reservations` con `scope = personal`, `owner_id = giver_id = Sergio`.
2. La fila del deseo **no cambia**: ni `version`, ni `updated_at`, ni `server_seq`. Helena no recibe ningún cambio en su próximo pull.
3. La reserva **nunca** genera `activity_events`.
4. Los recordatorios del regalo son `reminders` con `is_secret = true` y `scope = personal`. Solo se programan en los dispositivos de Sergio.
5. El buscador de Helena no puede devolver nada de `gift_reservations`.
6. Ningún contador que vea Helena (deseos, gastos familiares, presupuestos) incluye datos de la reserva.
7. Si Sergio registra el precio real como gasto, ese gasto va a su espacio **personal** por defecto. Si lo pone como gasto familiar, la app le avisa de que Helena verá ese movimiento y le sugiere una descripción neutra («Regalo»).
8. Si Helena borra el deseo, Sergio conserva su reserva con el aviso «El deseo ya no está en su lista».
9. Si Helena marca el deseo como «ya lo tengo», la reserva de Sergio muestra un aviso; Helena no ve nada.
10. Si los dos se reservan regalos mutuamente, cada uno solo ve las suyas.

La sección privada «Regalos pendientes de entregar» lista las reservas del usuario actual.

### Tests obligatorios (regalos)

- Reservar, marcar como comprado y fijar fecha no cambia el `server_seq` del deseo.
- El pull de Helena después de cada paso devuelve exactamente lo mismo que antes.
- `activity_events` no tiene ninguna fila relacionada con `gift_reservations`.
- La búsqueda de Helena por el nombre del deseo devuelve el deseo y nada más.

## 5. Actividad, notificaciones y búsqueda

**Centro de actividad**
- Solo eventos de registros con `scope = family`.
- Nunca de: `gift_reservations`, `reminders` secretos, registros personales, inicios de sesión o cambios de ajustes.
- `summary` se redacta en el servidor sin importes de finanzas personales. Ejemplo: «Helena ha marcado 6 productos como comprados».

**Notificaciones**
- Locales, programadas por cada dispositivo con sus propios datos.
- El texto de una notificación nunca incluye importes si «ocultar importes» está activo.
- En la pantalla bloqueada se usa la vista previa genérica de iOS para avisos de finanzas («Tienes un aviso de JadeHome»).

**Búsqueda**
- Se hace en local, sobre SwiftData, que ya solo contiene lo que el usuario puede ver. Por eso no puede devolver datos ajenos.

## 6. Autenticación

- **Registro cerrado.** La cuenta de Sergio se crea con `npm run create-owner` en el servidor. Helena entra con una invitación: código de 8 caracteres, un solo uso, 48 horas, guardado con hash. No existe ruta de registro abierta.
- **Contraseñas:** mínimo 12 caracteres, hash con scrypt (`N=2^17, r=8, p=1`) y sal aleatoria.
- **Tokens:** access token JWT (HS256, 15 minutos); refresh token opaco de 32 bytes, guardado con hash, rotado en cada uso, 30 días, uno por dispositivo. Si un refresh token revocado se reutiliza, se revocan todos los de ese usuario.
- **Bloqueo:** 5 intentos fallidos → cuenta bloqueada 15 minutos. Límite global de 60 peticiones por minuto por IP en `/auth/*`.
- **Recuperación de acceso:** sin email automático. Al crear la cuenta se muestra **una sola vez** un código de recuperación de 24 caracteres, que cada uno guarda en su gestor de contraseñas (en el servidor se guarda con hash). Con ese código se puede poner una contraseña nueva. El otro miembro **no** puede restablecer tu contraseña, porque eso le daría acceso a tu espacio personal. Como último recurso existe un script de servidor; usarlo cierra todas las sesiones de esa cuenta y queda registrado.
- **Sesiones:** Ajustes muestra los dispositivos con sesión abierta y permite cerrarlos.

## 7. Superficie pública

- Sin cabecera `X-JH-Client` correcta, todas las rutas excepto `/health` responden `404` (no `401`), para no confirmar que existe una API.
- `robots.txt` con `Disallow: /` y cabecera `X-Robots-Tag: noindex, nofollow`.
- Sin web, sin documentación pública de la API, sin listado de rutas.
- `@fastify/helmet`, HSTS, CORS cerrado (la app no lo necesita).
- Los errores nunca devuelven trazas ni consultas SQL.
- MySQL sin acceso remoto.

> La clave `X-JH-Client` va dentro de la app y no es un secreto fuerte: solo filtra el ruido de bots. La protección real es la autenticación.

## 8. Cifrado

| Qué | Dónde | Cómo |
|---|---|---|
| Tráfico | Red | HTTPS (TLS de Hostinger) |
| Contraseñas | MySQL | scrypt |
| Campos `_enc` (IBAN, pólizas, microchip, localizadores, números de serie) | MySQL | AES-256-GCM, clave `FIELD_ENCRYPTION_KEY` en variables de entorno |
| Archivos de documentos sensibles | Disco del servidor | AES-256-GCM |
| Tokens | iPhone | Llavero, `ThisDeviceOnly` |
| Base local | iPhone | Protección de datos de iOS (`NSFileProtectionComplete`) |

La clave de cifrado se guarda también fuera de Hostinger (en el gestor de contraseñas de Sergio). Sin ella, las copias de seguridad no sirven.

## 9. Cifrado de extremo a extremo del espacio personal: descartado (2026-12-16)

**Decisión de Sergio antes de la fase 4: NO se activa.** Las finanzas personales usan HTTPS, el filtro de ámbito en los repositorios y cifrado de campos en servidor (`_enc`, AES-256-GCM) para lo más sensible (IBAN). Motivos: el servidor puede calcular (presupuestos, patrimonio, recurrencias), la cuenta se puede recuperar si se pierde un móvil y no hay riesgo de perder datos por perder una clave. Se puede reabrir más adelante: el modelo ya lo permite. Si se activara:
- Cada usuario genera en su iPhone una clave que no sale del dispositivo (con copia en el Llavero y una frase de recuperación).
- Los registros `personal` se envían como `payload_enc` opaco; el servidor solo ve `id`, `owner_id`, `scope`, `version`, `server_seq` y fechas técnicas.
- Los cálculos de finanzas personales se hacen solo en el iPhone.
- **Riesgo:** perder la clave y la frase de recuperación supone perder los datos personales.

El modelo de datos ya lo permite: basta con añadir `payload_enc` y vaciar los demás campos en las tablas personales.

## 10. Exportación y borrado

- `GET /export` devuelve todo lo que el usuario puede ver (sus datos personales y los familiares), más sus archivos, en un ZIP.
- Borrar una cuenta elimina sus datos personales y sus reservas de regalos. Los datos familiares se quedan en la familia y pasan a mostrar «Antiguo miembro».

## 11. Comprobación antes de cerrar cada fase

- [x] Las finanzas privadas no aparecen en ningún espacio compartido. *(Fase 1: aún no existen; el filtro de ámbito está probado con `tags`.)*
- [x] Los regalos secretos no se pueden revelar por actividad, notificación, búsqueda, contador ni sync. *(Fase 1: probado que lo personal no genera actividad ni llega por sync; `gift_reservations` llega en su fase con sus propios tests.)*
- [x] Ninguna ruta nueva lee datos sin `Viewer`.
- [x] Ningún log contiene emails, importes, contraseñas ni tokens. *(Sin log de peticiones; los errores solo registran el código.)*
- [x] Los nuevos campos sensibles están cifrados. *(Contraseñas y códigos solo como hash; no hay campos `_enc` todavía.)*
- [x] Los tests de privacidad de las tablas nuevas existen y pasan.
