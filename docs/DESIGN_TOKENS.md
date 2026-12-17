# JadeHome — Tokens de diseño («Lenguaje vivo v2»)

Fuente: lienzo de Claude Design «JadeHome», tableros «Lenguaje vivo v2 · vigente», «Modo oscuro v2 · reglas y tokens» y «Estados». Si este documento y el lienzo no coinciden, **manda el lienzo**; avisa para actualizar este documento.

> El brief original pedía SF Pro. La v2 del diseño usa Bricolage Grotesque + Inter + Newsreader, y es la vigente.

La idea en una frase: **bloques de color con contorno grafito, sombras desplazadas que se hunden al pulsar, cifras enormes y costuras de parche.** Divertido sin perder el orden.

---

## 1. Color

### 1.1 Superficies y texto

| Token | Claro | Oscuro | Uso |
|---|---|---|---|
| `bg` | `#F4F1E8` | `#0F1311` | Fondo de pantalla |
| `surface` | `#FFFDF8` | `#1A201D` | Tarjetas |
| `outline` | `#1D2420` | `#3A4540` | Contorno de 2 pt |
| `shadow` | `#1D2420` | `#000000` | Sombra desplazada |
| `text` | `#1D2420` | `#EEF0EA` | Texto principal |
| `textSecondary` | `#5C5A52` | `#A3AAA2` | Texto secundario, etiquetas |
| `textTertiary` | `#44443E` | `#C3C8C0` | Texto de apoyo |
| `dataPanel` | `#1D2420` | `#070908` | Paneles de datos oscuros |
| `ink` | `#1D2420` | `#1D2420` | Texto sobre bloques de color (**no cambia en oscuro**) |
| `cream` | `#FFF7E6` | `#FFF7E6` | Texto sobre jade profundo y paneles |

### 1.2 Bloques de color

| Token | Claro | Oscuro | Uso principal |
|---|---|---|---|
| `lime` (Lima jade) | `#CDEB9B` | `#C2E28C` | Acción principal, logros, pestaña activa |
| `jadeDeep` (Jade profundo) | `#244C3D` | `#1E3B30` | Identidad, espacio personal/privado |
| `sage` (Salvia) | `#A8BDA9` | `#93AA95` | Alimentación (compra, despensa, recetas) |
| `sand` (Arena) | `#E8DCC4` | `#D1C5AE`* | Hogar y Jade |
| `terracotta` | `#F0B89E` | `#DFA58B` | Viajes |
| `rose` (Rosa) | `#E9BFCB` | `#D3A8B5` | Deseos y planes |
| `petrol` (Petróleo) | `#B4CEDA` | `#9CB8C5` | Familia |
| `sun` (Sol) | `#F2C85B` | `#DDB44A`* | Avisos, insignias |

\* Valores derivados con la regla del lienzo (bajar un 10–12 % de luz). Confirmar con el lienzo antes de cerrar la fase 1.

`lime` pulsado en claro: `#B5D98A`.

### 1.3 Colores por módulo

| Área / módulo | Bloque |
|---|---|
| Inicio, acciones, logros | `lime` |
| Personal, finanzas personales | `jadeDeep` |
| Familia, finanzas familiares | `petrol` |
| Compra, despensa, recetas, menú | `sage` |
| Casa, tareas, Jade | `sand` |
| Viajes, pasaporte | `terracotta` |
| Deseos, regalos, planes | `rose` |
| Recordatorios, avisos | `sun` |

### 1.4 Reglas

- El texto sobre un bloque de color es **siempre** `ink` (contraste ≥ 7:1), también en modo oscuro.
- Las tarjetas claras encima de un bloque de color siguen siendo claras en modo oscuro.
- Los parches **no cambian de color** en modo oscuro: son bordados reales.
- El color nunca comunica algo por sí solo: siempre acompañado de icono o texto.
- Estados semánticos: éxito = `lime` + icono de check; aviso = `sun` + icono de exclamación; error = `terracotta` + icono + texto explícito. No hay rojo saturado.

---

## 2. Tipografía

Tres familias incluidas en la app (licencia SIL Open Font License, registradas en `Info.plist`):

| Familia | Pesos | Uso |
|---|---|---|
| **Bricolage Grotesque** | 500, 700, 800 | Titulares y **cifras** |
| **Inter** | 400, 500, 600, 700 | Texto, formularios, tablas, etiquetas |
| **Newsreader** itálica | 400 | Solo momentos emocionales (pasaporte, logros, regalos) |

### Escala (en pt; tamaños del lienzo de escritorio adaptados a iPhone)

| Token | Familia | Peso | Tamaño / interlineado | Extra |
|---|---|---|---|---|
| `display` | Bricolage | 800 | 56 / 56 (escritorio 88/88) | tracking −3 % |
| `figureXL` | Bricolage | 800 | 56 / 56 | cifras tabulares |
| `figureL` | Bricolage | 800 | 40 / 44 | cifras tabulares |
| `title1` | Bricolage | 800 | 28 / 32 | |
| `title2` | Bricolage | 700 | 22 / 26 | |
| `title3` | Bricolage | 700 | 18 / 22 | |
| `body` | Inter | 400 | 16 / 24 | |
| `bodyStrong` | Inter | 600 | 16 / 24 | |
| `callout` | Inter | 500 | 15 / 22 | |
| `footnote` | Inter | 400 | 13 / 18 | |
| `label` | Inter | 700 | 12 / 16 | mayúsculas, tracking +8 % |
| `emotional` | Newsreader itálica | 400 | 24 / 28 | |

- Todas las cifras usan `monospacedDigit()` (cifras tabulares).
- Importe con decimales pequeños: la parte entera en `figureXL`, «,15 €» a la mitad de tamaño.
- **Dynamic Type obligatorio:** `Font.custom(_:size:relativeTo:)` con el estilo de sistema equivalente.

---

## 3. Forma y profundidad

| Token | Valor |
|---|---|
| `borderWidth` | 2 pt |
| `radiusCard` | 22 pt |
| `radiusLarge` | 26 pt (bloques destacados de Inicio) |
| `radiusButton` | 16 pt |
| `radiusSegmented` | 18 pt (contenedor) / 13 pt (segmento) |
| `radiusTabBar` | 28 pt |
| `radiusChip` | 999 (cápsula) |
| `shadowOffsetCard` | 0, 5 pt, sin desenfoque |
| `shadowOffsetButton` | 0, 4 pt, sin desenfoque |
| `buttonHeight` | 52 pt |
| `minTapTarget` | 44 × 44 pt |

### Estado pulsado

La tarjeta o el botón **baja 4 pt** y la sombra pasa de 5 pt a 1 pt. Esta es la firma del sistema: implementarla una sola vez como `ButtonStyle` (`JadePressableStyle`) en `JadeUI` y usarla en todo lo pulsable.

### Costura de parche

Borde discontinuo de 2 pt en `lime` sobre `jadeDeep`, radio 16. **Solo** para momentos emocionales: viajes, logros, regalos y objetivos cumplidos. Nunca en formularios ni tablas.

### Tarjeta carpeta

Para el archivo familiar: pestaña superior de 120 × 26 pt pegada a una tarjeta con radio `0 18 18 18`, mismo contorno y sombra.

### Espaciado

Escala de 4 pt: `4, 8, 12, 16, 20, 24, 28, 32, 40, 56, 72`. Margen lateral en iPhone: 20 pt. Separación entre tarjetas: 16 pt.

---

## 4. Componentes base de `JadeUI`

| Componente | Notas |
|---|---|
| `JadeCard` | `surface` o bloque de color, contorno, sombra, pulsable opcional |
| `JadeButton` | Variantes `primary` (lime), `dark` (ink + cream), `secondary` (surface) |
| `ScopeToggle` | Control segmentado «Personal · privado» / «Familia · compartido», con candado y dos personas |
| `JadeTabBar` | Barra flotante oscura (`ink`), 5 botones de 52 pt, activo en `lime`; por debajo, un velo difuminado hasta el borde de la pantalla |
| `FigureView` | Cifra grande con decimales pequeños; respeta «ocultar importes» |
| `DataPanel` | Panel oscuro con cifra en `lime`, línea y barras (Swift Charts) |
| `GaugeView` | Medidor semicircular (presupuestos, reformas) |
| `ScopeBadge` | Candado / dos personas + texto |
| `PatchView` | Parche bordado por país; estados `unlocked`, `locked`, `wished`, `next`, `physicalHave`, `physicalPending` |
| `WorldMapView` | Mapa Equal Earth con estados por país |
| `FolderCard` | Tarjeta carpeta del archivo |
| `EmptyState`, `LoadingState`, `ErrorState`, `OfflineBanner`, `ConflictBanner` | Ver §6 |
| `QuantityStepper`, `MoneyField`, `JadeDatePicker` | Formularios |
| `JadeToast` | Confirmaciones breves |

Iconos: trazo de 1,9 pt, extremos redondeados, en una rejilla de 24 pt, como en el lienzo. Usar SF Symbols con peso equivalente (`.medium`) cuando exista un símbolo parecido; si no, el path del lienzo como `Shape`.

---

## 5. Movimiento

| Animación | Especificación |
|---|---|
| Rebote al marcar | Muelle de 350 ms: la casilla se hunde, se rellena y suelta una chispa de hilo |
| Pulsar tarjeta | 120 ms, desplazamiento de 4 pt |
| Parche cosido | El parche gira 8°, cae en la mochila y la costura se dibuja en 600 ms |
| Dado de planes («¿Qué hacemos hoy?») | Las tarjetas se barajan 3 vueltas y frenan con un rebote suave |
| Cambio Personal ↔ Familia | Fundido cruzado del fondo de cabecera de 250 ms |
| Gráficas | Las barras y líneas crecen desde la base en 400 ms |
| **Reducir movimiento** | Todo pasa a fundidos de 120 ms. Nada gira ni rebota |

Hápticos: `.success` al completar, `.impact(.light)` al pulsar tarjetas, `.selection` en controles segmentados.

---

## 6. Estados de pantalla

Cada pantalla con datos implementa:

| Estado | Comportamiento |
|---|---|
| **Vacío** | Ilustración sencilla con un parche o icono, una frase y un botón para crear el primer elemento |
| **Carga** | Esqueleto con la forma de las tarjetas (no spinners a pantalla completa) |
| **Error** | Tarjeta `terracotta` con icono, mensaje claro y «Reintentar» |
| **Sin conexión** | Banda superior «Sin conexión · tus cambios se guardan y se enviarán luego». La app sigue funcionando |
| **Pendiente de sync** | Icono discreto de nube con flecha en los elementos no enviados |
| **Conflicto de edición** | `ConflictBanner` con las dos versiones y botones «Quedarme con la mía» / «Usar la otra» |
| **Bloqueado** | Pantalla de Face ID con fondo `jadeDeep` |
| **Importes ocultos** | `•••• €` con el mismo tamaño tipográfico |
| **Acción destructiva** | Diálogo de confirmación que nombra lo que se borra |

---

## 7. Accesibilidad

- WCAG 2.2 AA como mínimo; texto sobre bloques ≥ 7:1.
- Etiquetas de VoiceOver en todos los botones de icono y en las gráficas (`accessibilityLabel` con el dato resumido, como en el lienzo: «Tasa de ahorro al alza en los últimos 6 meses»).
- Dynamic Type hasta `accessibility3` sin cortar texto. Las cifras gigantes pueden reducirse con `minimumScaleFactor(0.6)`.
- Respetar `accessibilityReduceMotion`, `accessibilityReduceTransparency` y `colorSchemeContrast`.
