# SofIA Inicio — pantalla principal fusión iOS + Android (prototipo)

Estado: **solo staging.** Nada en `E:\genesis\build\config` fue escrito; todo vive en
`E:\genesis\design\sofia-home-fusion\`. Sin builds, QEMU ni git. La Shell TV existente
no se toca: esta es la superficie de todos los días, en ventana, y el Modo TV sigue
siendo la superficie de pantalla completa para el sillón.

Fecha: 12 de diciembre de 2026. Pedido del usuario: «la pantalla principal quiero que
sea una mezcla entre iOS y Android».

Entregables en esta carpeta:

| Archivo | Rol |
|---|---|
| `prototype-home.html` | Mock interactivo con **bienvenida «Decisión al ingresar» como estado inicial** (paso 1: elegir modo; paso 2: elegir tema; `?welcome=0` la saltea): grilla squircle paginada (2 páginas, puntos, flechas y botones), At-a-Glance, píldora viva, widgets, búsqueda que filtra, dock con puntos de ejecución, Panel de control (tecla C, con fila «Pantalla principal y tema» que reabre la bienvenida), Biblioteca por clusters, **galería de temas con 6 temas conmutables en vivo + crear tema demo (tecla T)**, 3 fondos que proponen el acento, niveles Básica/Equilibrada/Alta |
| `prototype-welcome.png` | 1280×800, bienvenida paso 1 (elegir modo), foco en «Hogar iOS + Android» |
| `prototype-welcome-theme.png` | 1280×800, bienvenida paso 2 (elegir tema) con Océano Profundo en vista previa |
| `prototype-theme-gallery.png` | 1280×800, nivel Alta, vista Temas con Océano Profundo en vista previa |
| `prototype-theme-oceano.png` | 1280×800, tema Océano Profundo aplicado en Inicio (iconos redondos, dock sólido) |
| `prototype-home.png` | 1280×800, nivel Alta, página 1, foco en Terminal |
| `prototype-home-page2.png` | 1280×800, nivel Alta, página 2, foco en Escritorio |
| `prototype-controlcenter.png` | 1280×800, nivel Alta, Panel de control abierto |
| `prototype-basic.png` | 1280×800, `?tier=basic`, superficies planas sin blur |
| `prototype-biblioteca.png` | 1280×800, nivel Alta, vista Biblioteca (extra) |
| `capture.py` | Capturas Playwright/Chromium re-ejecutables (mismo patrón que `sofia-shell-tvos/capture.py`) |
| `prototype-*-small.jpg` | Copias 560×350 para la autocrítica visual de §10 |

Herramientas: Playwright (Python) + Chromium headless, viewport 1280×800. Las
capturas se manejaron por parámetros de URL (`?tier=`, `?page=2`, `?cc=1`, `?lib=1`)
y por la misma API `window.SofiaHome.setFocus/setPage` que usa el teclado.

Skills aplicadas (cargadas esta sesión):

- **impeccable**: auditoría del incumbente primero (§1), preservar tokens y verdad del
  producto, verificar en el tamaño de envío (1280×800), una autocrítica visual con
  iteración (§10). El brief manda: mezcla iOS+Android, Modo TV intacto.
- **frontend-design** (systematic, Module C): el sistema existente gana. Tokens
  `#388CF8/#7A3FF2/#FF5F9E`, superficies `#1F2739/#2B364E`, etiquetas en español,
  glifos propios del prototipo TV y el conjunto de apps real se heredan; lo nuevo es
  la estructura de Inicio.
- **apple-design**: respuesta al tocar (contraste al bajar, aplicar al soltar),
  resorte/movimiento interrumpible para el cambio de página y el Panel, consistencia
  espacial (el Panel nace de las burbujas de arriba a la derecha y vuelve ahí),
  materiales translúcidos solo como capa funcional y por nivel gráfico, tipografía
  con seguimiento por tamaño, caminos de movimiento reducido y transparencia reducida.
- **animate** (principios de Emil Kowalski): puerta de entrada primero. Mover el foco
  por teclado es de alta frecuencia, así que su movimiento es rápido y apenas visible
  (§9); el cambio de página y el Panel son ocasionales y sí reciben movimiento con
  propósito (feedback + consistencia espacial). Solo `transform`/`opacity`, curvas
  fuertes de salida, nunca `ease-in`.

Frase de escena (fuerza el diseño): una persona trabajando en un escritorio con
monitor cerca, luz ambiente normal, mouse y teclado a mano, abre Inicio en ventana
encima de su escritorio y en un vistazo quiere saber la hora y el día, qué está
sonando o abierto, y cómo llegar a cualquier app sin pensar. Densidad de escritorio,
no de TV a 3 metros.

Regla de nombre cumplida: ningún texto visible usa la forma redundante de la marca;
la palabra del producto aparece solo como «SofIA».

## 1. Auditoría del incumbente (medida en `main.qml` / `main.cpp`, solo lectura)

- **Páginas actuales, en orden** (segmented, `main.qml` ~1540–1626, 6 pestañas de
  143 px): `Aplicaciones | Escritorio | Ejecución | Panel rápido | SofIA | Acerca de`.
  Ancho total 860 px dentro de la ventana de 920×740. Inicio se suma como página
  nueva (§6), no reemplaza ninguna.
- **Arranque de hoy**: `tvHomePref=true` por defecto (`main.qml:82`, `main.cpp:970`).
  El wrapper pasa `--tv-home` y, solo si la preferencia está en verdadero, la Shell
  arranca a pantalla completa en Modo TV (`tvHomeStartTimer`, `main.qml:1420-1421`).
  Preferencia persistida en `~/.config/sofia/shell.json` como `{"tvHome": bool}`
  (`main.cpp:117-129`); la lectura tolera ausencia (verdadero por defecto).
- **Nivel gráfico**: `perfTier` string (`basic|balanced|high`, defecto `balanced`)
  viene del bridge (`bridge.perfTier`, detección por RAM/GPU en `main.cpp:1116`).
  La propuesta reutiliza ese puente tal cual (§8).
- **Toggles reales verificados hoy** (página Panel rápido, `main.qml:2539` en
  adelante): Sonido (`bridge.toggleMute()`, estados `muteState/muted`) y WiFi
  (`bridge.toggleWifi()` vía nmcli, `wifiState/wifiOn`). **No hay** bridge de
  Bluetooth, brillo, No molestar ni estado de medios (MPRIS): esos controles en el
  mock aparecen atenuados o marcados demo, y en el producto solo se muestran con
  señal real (§6, lista de puentes a agregar).
- **Ejecución**: `bridge.listWindows()` ya alimenta la página Ejecución
  (`refreshWindows()`). Los puntos del dock y el widget «En ejecución» reutilizan
  esa misma fuente, sin inventar otra.
- **Almacenamiento**: `bridge.homeStorage()` ya devuelve usados/libres de `/home`
  (`refreshStorage()`). El widget de Inicio reutiliza ese texto; los valores del
  mock están marcados demo.
- **Escritorio**: crear carpeta/documento/nota/acceso web ya existe
  (`activateDeskBar()`, diálogos de Escritorio). En Inicio, «Escritorio» es un
  squircle de la página 2 y la página sigue a un toque en el segmented.
- **Fondo actual**: `deskWallpaperPath` con `bridge.listWallpapers()` y aplicación
  por `sofiaAiApply` (op `wallpaperimage`). El acento derivado del fondo (§2, fila
  Material You) se calcula al aplicar el fondo, no en cada frame.

## 2. Tabla de rasgos: receta de la fusión

Inspiración, no copia: ningún logo, marca ni asset propietario aparece. Los glifos
son propios (mismo trazo SVG del prototipo TV).

| Rasgo iOS | Rasgo Android | Decisión de fusión SofIA | Mecanismo QML (Qt5) | Nivel |
|---|---|---|---|---|
| Grilla squircle paginada con puntos | Cajón de apps con pestañas | **Páginas de squircle** de 12 apps (4×3 en ventana), puntos abajo, flechas y teclado en los bordes. Es la página «Inicio» nueva; Aplicaciones (celdas grandes de la Shell TV) sigue intacta. | `InicioPage.qml` con `ListView` horizontal paginado (`snapMode`, `currentIndex=homePage`) o `GridView` con `currentIndex` por página; delegado `SquircleTile.qml` (variante por color, glifo propio). Puntos enlazados a `currentIndex`. | Todos (el resorte del cambio de página solo Balanced/Alta) |
| Dock translúcido abajo, sin magnificación | Barra de favoritos siempre visible | **Dock cristal** fijo: 5 fijadas + separador + Panel + Modo TV + Grande. Sin magnificación al pasar el mouse (eso es de escritorio con puntero lejos; acá el foco ya agranda). Punto blanco = programa abierto (fuente: Ejecución). Insignia solo con conteo real; en el mock va marcada demo. | `HomeDock.qml`: `Row` de delegados sobre `Rectangle` con `layer`/blur estático; puntos desde `runningWindows` cruzadas por id de app. | Básica: fondo plano `#1F2739`, sin blur ni sombra |
| Centro de control de cristal, burbujas de conectividad | Ajustes rápidos en azulejos | **Panel de control** que baja desde las burbujas superiores (WiFi/Sonido/Panel). Burbujas grandes WiFi, Sonido, Bluetooth, No molestar, Modo TV y acceso al panel SofIA; debajo, deslizadores solo si hay bridge real. Lo que no tiene señal real hoy se renderiza atenuado y deshabilitado, nunca como toggle falso. | `ControlCenter.qml` superpuesto (no modal bloqueante), `transform-origin` en las burbujas; tiles reutilizan `bridge.toggleWifi()/toggleMute()`; el resto, puentes nuevos (§6). Apertura con tecla C además del toque. | Básica: superficie sólida, sin blur; Balanced: blur estático; Alta: blur + saturación |
| Biblioteca de apps autoagrupada | Cajón con pestañas por categoría | **Vista Biblioteca**: clusters fijos por categoría (Oficina, Multimedia, Sistema, Web y lugares) con mini-squircles. Reglas deterministas por id de app (sin IA en v1; «ordenar con IA» ya vive en el panel SofIA con confirmación). | `AppLibraryView.qml`: modelo de clusters derivado de `allApps` + tabla de categorías en `apps.json` o constante QML; mini-delegados no enfocables por teclado en v1 (se abren con Enter desde el cluster enfocado… ver §4). | Todos; Básica sin blur |
| Widgets grandes redondeados sobre el fondo | Widgets redondeados de colores del tema | **Fila de 3 widgets** arriba de la grilla: Música (estado honesto), Almacenamiento (`/home` real) y En ejecución (conteo real). En v1 no hay widgets de terceros ni redimensionables. | Widgets como `Rectangle` radio 22 con texto del bridge (`homeStorageText`, `runningWindows.length`, estado de medios §6); altura fija, sin `layer` en Básica. | Todos (cristal solo Balanced/Alta) |
| Actividad en vivo en píldora (Dynamic Island) | — | **Píldora viva** centrada arriba: muestra solo estados reales. Sin reproducción = «Sin reproducción · abrí Música» (honesto); sonando (si hay MPRIS) = tema + ecualizador animado. Nunca muestra «escuchando» si no hay micrófono activo capturado por el sistema. | `LivePill.qml`: píldora oscura; estado desde `bridge.mediaState()` (puente nuevo, §6) o, sin puente, texto estático honesto. Animación de barras solo si suena de verdad. | Todos; la animación de barras se apaga con movimiento reducido |
| Toque con resorte al presionar | — | Squircle y tiles del dock se hunden al **bajar** (0.95) y confirman al soltar; el cambio de página usa resorte críticamente amortiguado cuando hay arrastre, y desplazamiento corto con salida fuerte cuando viene de teclado/botón. | `Behavior on scale` (patrón incumbente 120 ms `OutCubic`) + `SpringAnimation` (spring 3, damping 0.9) solo para el arrastre de página. | Básica: sin escala, solo anillo + negrita |
| De un vistazo arriba (fecha/hora grande) | **At-a-Glance**: fecha, hora y clima arriba a la izquierda | **At-a-Glance** a la izquierda: día y fecha en 19 px, hora grande tabular, y el clima como ranura honesta: «Clima: sin datos» hasta que haya fuente real (widget de clima de la spec §2.3 ya promete ese estado vacío). Nada de temperatura inventada. | `Text` enlazados a `clockText/dateText` (lógica incumbente `refreshClock()`); clima desde puente futuro o constante «sin datos». | Todos |
| Spotlight (búsqueda del sistema) | **Píldora de búsqueda** siempre visible | **Píldora de búsqueda ABAJO, sobre el dock** (decisión y justificación en §3): filtra apps al instante y, con intención de archivo, reutiliza la búsqueda local que ya existe. Atajo `/` como hoy. | Reutiliza `topBar.searchField`/`applyFilter()`/`runFileSearch()` de la Shell: en Inicio la píldora es el mismo campo, reubicado; chip «Preguntale a SofIA» enlaza a `page="ia"`. | Todos (siempre blanca y opaca: contraste garantizado sobre cualquier fondo) |
| — | Cajón de apps (deslizar/arriba o botón) | El botón **Biblioteca** (segmented chico Inicio/Biblioteca) + la página 2 cumplen ese rol sin gesto obligatorio en v1. El gesto de deslizar hacia arriba para abrir queda para v2 (§4). | Segmented local de `InicioPage`; el gesto, si llega, cuelga del mismo `ListView`. | Todos |
| — | Ajustes rápidos en fila (tiles) | Dentro del Panel: fila de tiles WiFi/Sonido/Modo TV/SofIA con estado real; Bluetooth/No molestar/Brillo quedan fuera hasta tener puente. Brillo y volumen como deslizadores solo con bridge (el producto hoy no lo tiene: en el mock se ven pero están rotulados demo). | Tiles del `ControlCenter.qml` (§6). | Todos |
| — | **Material You**: el acento sale del fondo | **Acento derivado del fondo**: `--accent` tiñe burbujas activas, píldora viva, punto de página, segmento seleccionado, deslizadores y foco. Base por defecto: el azul SofIA. Elegir un fondo **propone** el acento derivado y recién se fija al aplicar el tema (§11): el mock lo hace con sus 3 muestras de fondo. | Propiedad `accentColor` en la raíz (color QML); extracción única al aplicar tema/fondo (PIL/imagen escalada en el host, resultado cacheado en `shell.json`). | Todos (en Básica solo cambia el acento, §11.6) |
| Notificaciones e insignias | Insignias de puntos | Insignia numérica solo si hay fuente real de pendientes (hoy no hay). En v1 el dock muestra **puntos de ejecución** (reales) y ninguna insignia inventada; la insignia del mock va rotulada demo. | Campo pendiente en el modelo de apps a futuro; v1: sin insignias. | Todos |
| Papelera/contenido | — | Sin equivalente en Inicio v1: Papelera y crear elementos viven en Escritorio (accesible desde Inicio). | — | — |

## 3. Especificación de layout (de arriba hacia abajo)

Ventana 920×740 (la de la Shell hoy); pantalla completa reutiliza la misma página
con métricas grandes (§7 de la Shell TV: un solo componente, dos tamaños).

| Zona | Ventana 920×740 | Pantalla completa |
|---|---|---|
| Marco | Ventana con radio 24 (como hoy), fondo = wallpaper del usuario con veladura/escrima oscura suave para garantizar contraste del texto. En Básica, degradado estático sin imagen. | Sin marco ni radio; el wallpaper llena la pantalla con la misma veladura. |
| 1. At-a-Glance + píldora viva + burbujas | Izquierda: fecha 19 px, hora 24 px tabular, clima-ranura 12,5 px. Centro: píldora viva (máx. 360 px). Derecha: burbujas WiFi/Sonido/Panel de 42 px, avatar, cerrar ×. Alto total ≈ 84 px con aire. | Igual, con aire lateral mayor; la píldora viva se centra en el ancho completo. |
| 2. Widgets | Fila de 3 (1,35 : 1 : 1), alto 88 px, radio 22: Música, Almacenamiento, En ejecución. | Alto 104 px; textos +2 px. |
| 3. Título de vista + conmutador | «INICIO» en versalitas tenues + segmented chico Inicio/Biblioteca a la derecha. | Igual. |
| 4. Grilla paginada | **4 columnas × 3 filas = 12 por página**, squircle 68 px (radio 27 %), etiqueta 12,5 px debajo, celdas con aire ≥ 20 px entre filas para que el foco escalado no toque vecinos. 2 páginas. En el prototipo (ventana más ancha) se ven 6×2: misma cantidad por página, otras proporciones de captura. | 5 columnas, squircle 84 px, etiqueta 14 px; 2 páginas visibles con el mismo total de apps empacado. |
| 5. Puntos de página | Dos puntos centrados (activo = pastilla ancha), botones de flecha laterales cuando hay página vecina, y ayuda de teclado (←/→ cruza de página en el borde). | Igual. |
| 6. Píldora de búsqueda | Abajo, sobre el dock: alto 48 px, radio 24, siempre blanca opaca. Justificación: (a) arriba ya están At-a-Glance y la píldora viva, que son de lectura pasiva, y la búsqueda compite con ellas; (b) abajo queda a un toque del dock y de la grilla, que es donde el usuario ya está mirando al terminar de explorar; (c) en pantalla completa mantiene la misma posición, memoria muscular única; (d) el atajo `/` no cambia. El chip «Preguntale a SofIA» abre el panel SofIA. | Igual, ancho máximo 720 px centrado. |
| 7. Dock | Cristal, radio 30, 5 fijadas de 60 px + Panel + Modo TV + Grande. Punto de ejecución bajo cada icono abierto. | Iconos de 72 px; mismo orden. |
| 8. Sistema (no visible en producto) | El segmented de 6 páginas más «Inicio» primero (7 pestañas, §6). La barra de ayuda/teclas del HTML es andamiaje del prototipo. | El segmented se oculta en pantalla completa (queda el botón Grande/Modo TV para salir). |

El Panel de control flota anclado a las burbujas de arriba a la derecha (ancho
≈ 392 px en el prototipo, ≈ 360 px en ventana), con origen de escala en la burbuja
que lo abrió: entra y sale por el mismo camino (consistencia espacial).

## 4. Interacción (qué es v1 y qué es después, sin prometer de más)

| Acción | Cómo | Alcance |
|---|---|---|
| Moverse por la grilla | Flechas del teclado (←/→ arriba/abajo recorren; en el borde lateral cruzan de página), mouse (pasar el mouse enfoca, igual que en la Shell TV), toques en botones ‹ › y en los puntos | **v1** |
| Abrir una app | Enter sobre el foco o clic/toque (confirmar al soltar; hundir al bajar) | **v1** |
| Cambiar de página | Arrastrar la grilla (ListView con snap en v1), botones, puntos, ←/→ en el borde | **v1** (el arrastre con inercia es lo simple; el resorte con velocidad heredada llega con el mismo ListView) |
| Buscar | Escribir en la píldora (filtra apps al instante; intención de archivo reutiliza la búsqueda local existente) o tecla `/` | **v1** |
| Abrir/cerrar el Panel | Botón Panel del dock, burbuja de controles, tecla **C**; cierra con Esc, con el mismo botón o tocando el fondo. En el Panel, cada tile con bridge real alterna su estado y el toast confirma | **v1** para WiFi/Sonido/Modo TV/SofIA; Bluetooth/No molestar/Brillo solo cuando exista bridge |
| Píldora viva | Tocar abre Música (o pausa si suena, vía MPRIS cuando exista) | **v1 simple** (abrir Música); pausa real depende del puente de medios |
| Modo TV desde Inicio | Botón Modo TV del dock o tile del Panel: abre la Shell TV a pantalla completa (la superficie que el usuario ya ama) | **v1** reutilizando `toggleTv()` |
| Biblioteca | Conmutador Inicio/Biblioteca; en Biblioteca, Enter/clic en un cluster abre la carpeta de apps agrupada | **v1** (apertura simple); navegación por teclado dentro del cluster, v1.1 |
| Sacudida de iconos (long-press para mover/borrar) | Exige modo edición, arrastrar entre páginas, papelera y persistencia de orden | **después (v2)**, declarado: en v1 no hay reordenar ni borrar desde Inicio |
| Gesto de deslizar arriba para el cajón | Compite con el arrastre de páginas; se decide con uso real | **después (v2)** |
| Widgets redimensionables o de terceros | Requiere sistema de providers | **después**; v1 son los 3 widgets propios con datos reales |
| Insignias numéricas | Requiere fuente real de pendientes | **después**; v1 solo puntos de ejecución |

Secuencia Esc en Inicio (misma filosofía que la Shell hoy): cierra el Panel →
limpia la búsqueda → sale de pantalla completa → vuelve al foco de búsqueda →
sale. Ningún Esc mata la ventana de golpe.

## 5. Modelo de preferencia: `homeMode ∈ {tv, fusion, classic}`

Hoy: `tvHome: bool` (defecto verdadero). Propuesta:

```json
// ~/.config/sofia/shell.json (después)
{ "homeMode": "fusion" }
```

- **Migración (sin sorpresas)**: si existe `tvHome` y no `homeMode`:
  `tvHome=true → "tv"`, `tvHome=false → "classic"`. Quien hoy entra a pantalla
  completa en Modo TV sigue entrando igual; quien lo apagó sigue en ventana sobre
  el escritorio clásico. La clave vieja se sigue leyendo en transición (alias de
  solo lectura) y se deja de escribir.
- **Semántica**: `tv` = al entrar, pantalla completa en la Shell TV;
  `fusion` = al entrar, pantalla completa en la página Inicio (decisión y
  justificación en §12.5; Esc baja a ventana y el escritorio queda debajo);
  `classic` = no abrir ninguna Shell al entrar (el escritorio de siempre manda; la
  Shell se abre a pedido, en ventana).
- **CLI del wrapper** (espejo de `--tv-home` actual, `main.cpp:1365`):
  `--tv-home` (equivale a pedir `tv`), `--fusion-home`, `--classic-home`.
  El lanzador de autostart elige el flag según `homeMode` guardado; un flag
  explícito gana sobre la preferencia.
- **Defecto: lo decide la persona al ingresar** (§12, «Decisión al ingresar»). Ya
  no hay defecto enterrado para instalaciones nuevas: sin preferencias, la Shell
  abre la bienvenida y el usuario elige modo y tema; recién ahí se escriben
  `homeMode`, `theme` y `welcomeSeen:true`. La migración de §5 sigue preservando
  `tv`/`classic` a quienes ya tienen `tvHome` (y les marca la bienvenida como ya
  decidida en silencio: nunca se los molesta dos veces por lo mismo). El selector
  de 3 vías («Al iniciar: Modo TV / Inicio / Escritorio clásico») del Panel rápido
  (§6) queda como camino de cambio sin pasar por la bienvenida.
- Puente C++ nuevo: propiedad `homeMode` (string) + `homeModeRequested` (bool,
  espejo de `tvHomeRequested`) + `setHomeModePref(string)`. En QML, `homeModePref`
  string; el timer de arranque actual (`tvHomeStartTimer`) se generaliza: si el
  modo pedido es `tv`, pantalla completa TV; si es `fusion`, pantalla completa en la
  página `inicio`; si es `classic`, no mostrar (el wrapper ni siquiera lanza).

## 6. Mapa de integración QML (para quien implemente; nada ejecutado acá)

Componentes nuevos al lado de `main.qml`:

- `InicioPage.qml` — la página completa (§3): fondo wallpaper con veladura,
  At-a-Glance,widgets, grilla paginada o Biblioteca, píldora de búsqueda y dock.
  Visible cuando `root.page === "inicio"`.
- `SquircleTile.qml` — delegado de la grilla y del dock: squircle de color por app
  (campo `color` en el modelo; degradado suave del mismo tono), glifo propio,
  etiqueta debajo, punto de ejecución, foco (anillo blanco + escala + negrita),
  hundido al presionar. Variante mini para clusters.
- `HomeDock.qml` — cristal fijo; fijadas desde el modelo (defecto: Archivos,
  Firefox, Notas, Música, Fotos) + Panel + Modo TV + Grande.
- `ControlCenter.qml` — Panel superpuesto (§2): tiles de conexión y deslizadores.
  Recibe estados por propiedades enlazadas a los puentes reales; los tiles sin
  bridge se instancian atenuados/deshabilitados o no se instancian.
- `LivePill.qml` — píldora viva (§2). Sin puente de medios, texto honesto estático.
- `AppLibraryView.qml` — clusters (§2/§4).

Regiones de `main.qml`:

1. **Segmented (~1540)**: se agrega «Inicio» primero (7 pestañas). Ancho por
   pestaña 860/7 ≈ 122 px: «Panel rápido» y «Aplicaciones» entran en una línea a
   13 px; si no, se acorta a «Panel» solo en ventana mínima. `page="inicio"` es el
   defecto al abrir en modo `fusion`.
2. **Página Inicio nueva** (Item visible `page === "inicio"`, entre el segmented y
   la página de Aplicaciones): contiene `InicioPage.qml`. En pantalla completa se
   muestra igual que Aplicaciones con métricas grandes (reutiliza `tvMode` como
   «Grande» de Inicio, distinto del Modo TV de Aplicaciones).
3. **Foco**: el camino de foco (`moveFocus()` raíz) suma la zona `inicio`: píldora
   de búsqueda → widgets (solo lectura, saltables con ↓ rápido) → grilla → puntos.
   Izquierda/derecha en el borde cambian de página. `/` enfoca la píldora inferior;
   `C` abre/cierra el Panel. El foco nunca queda invisible: anillo + escala en el
   squircle (§8).
4. **Panel rápido (~2539)**: el botón Sí/No de «Modo TV al iniciar» se reemplaza
   por el selector de 3 vías `homeMode` (§5), y se suma el selector compacto de
   tema («Tema: <nombre>») que abre la galería de §11. Los tiles de
   Sonido/WiFi quedan como están (son la fuente del Panel de Inicio).
5. **Esc (handleEscape ~334)**: primer paso nuevo, cerrar el Panel de Inicio.

Puentes a agregar o reutilizar (lista para el implementador):

- Reutilizar sin cambios: `perfTier`, `listWindows()` (puntos y widget En ejecución),
  `homeStorage()` (widget Almacenamiento), `toggleWifi()/wifiOn`, `toggleMute()/muted`,
  `listWallpapers()` + aplicación de fondo, búsqueda local (`startFileSearch`).
- Nuevo, preferencia (§5): `homeMode`, `homeModeRequested`, `setHomeModePref(s)`
  con migración desde `tvHome`.
- Nuevo, acento y temas (§11): `wallpaperAccent()` — al aplicar un fondo, el host
  escala la imagen a 64×64, promedia los píxeles saturados y guarda el dominante en
  `shell.json` (`accent`); QML lo expone como `accentColor`. Sin imagen legible:
  azul SofIA `#388CF8`. Cálculo único al aplicar, nunca por frame. (En el prototipo
  esa extracción se simula con 3 fondos demo que proponen el acento hasta Aplicar.)
- Nuevo, solo si se quieren esas burbujas en v1: `bluetoothState/toggleBluetooth()`
  (lectura real de BlueZ; si no hay adaptador, tile ausente — no atenuado falso),
  brillo (solo si el equipo expone control; si no, sin deslizador), No molestar
  (solo con inhibidor de notificaciones real). Recomendación: v1 muestra solo
  WiFi, Sonido, Modo TV y SofIA; el resto entra cuando haya puente verificado,
  igual que el Panel rápido actual.
- Nuevo, opcional v1.1: `mediaState()` (MPRIS: título, artista, reproduciendo) para
  que la píldora viva y el widget Música muestren algo real. Sin él, ambos dicen
  «Sin reproducción» y eso es la verdad.

## 7. Accesibilidad

- **Etiquetas**: 12,5 px en ventana (14 px en completa), blancas sobre veladura
  oscura sobre el wallpaper; el implementador debe verificar ≥ 4,5:1 contra el
  fondo más claro esperado (la veladura es el mecanismo: subirla si un fondo claro
  lava el texto). La píldora de búsqueda es siempre blanca opaca (texto oscuro
  `#16214A` sobre blanco, contraste alto garantizado en cualquier fondo).
- **Foco nunca es solo color**: anillo blanco de 2,5 px sobre el squircle + escala
  1,08 + etiqueta en negrita. En Básica queda anillo + negrita (escala 1,04).
- **Texto grande del sistema**: las etiquetas de squircle deben escalar y la
  grilla refluir por columnas (celda calculada desde la métrica de etiqueta, no
  constante fija), para que «Visor de documentos» a texto grande no se corte.
- **Lector de pantalla**: cada squircle expone `Accessible.name` (nombre + «en
  ejecución» si aplica, igual que el `focusReadoutText` incumbente); los puntos de
  página anuncian «Página 1 de 2»; el Panel de control es un grupo con nombre y
  cada tile anuncia nombre y estado («WiFi, activada»).
- **Teclado completo**: flechas, Enter, `/` buscar, `C` Panel, Esc por capas (§4).
  Ninguna acción exige mouse.
- **Movimiento reducido**: sin cambio de página animado (salto con fundido ≤150 ms),
  sin ecualizador, sin escala de foco. **Transparencia reducida**: cristal y Panel
  pasan a superficies sólidas `#1F2739` (mismo camino que Básica).
- **Blanco sobre acento**: texto blanco sobre el azul `#388CF8` es 3,35:1 (solo
  gráficos/texto grande). Las burbujas activas llevan glifo blanco grande, correcto;
  ningún texto chico blanco debe ir sobre el acento sin oscurecerlo primero
  (misma regla que la Shell TV §6 de su DESIGN).

## 8. Degradación por nivel gráfico (spec §2.1, puente `perfTier` existente)

Presupuestos de la spec: Básica = 2 GB RAM mínimo, sin blur ni transparencias
animadas, fondo estático; Equilibrada = 4–8 GB, blur ligera; Alta = 8 GB+ GPU
dedicada, efectos completos. Siempre: tope 60 fps en la Shell, nada pesado residente.

| Efecto | Básica | Equilibrada | Alta |
|---|---|---|---|
| Fondo | Degradado estático derivado del acento, sin imagen | Wallpaper + veladura | Wallpaper + veladura |
| Dock / widgets / Panel | Superficies planas `#1F2739`, sin blur, sin sombra | Blur estático chico + fundido | Blur + saturación, sombra suave |
| Foco en squircle | Anillo + negrita, escala 1,04 | Escala 1,08 + anillo | Escala 1,08 + anillo + halo de acento en el tile enfocado (uno solo) |
| Cambio de página | Fundido ≤150 ms | Desplazamiento 240 ms salida fuerte | Resorte críticamente amortiguado con arrastre |
| Píldora viva | Texto estático | Texto estático | Barras de ecualizador si suena de verdad |
| Sombras de squircle | Ninguna (no instanciar layers) | Sombra suave solo en enfocado | Sombra + halo en enfocado |

Regla de costo: a lo sumo **un** layer de blur/sombra por superficie flotante (dock,
Panel) y el halo solo en el tile enfocado; nunca 12. La captura `?tier=basic`
verifica este camino en el prototipo.

## 9. Movimiento (puerta de animate + principios Apple)

| Movimiento | Propósito | Herramienta y valores | Frecuencia |
|---|---|---|---|
| Foco en grilla (escala + anillo) | Indicación de estado | CSS `cubic-bezier(.23,1,.32,1)` 160 ms; QML `Behavior scale` `OutCubic` (patrón incumbente). Arranca del valor en pantalla si se re-dispara. | Alta (teclas): casi imperceptible |
| Hundido al presionar (squircle, dock, tiles) | Feedback en el momento del contacto | Escala 0,95 en pointer-down, 120 ms; confirma al soltar | Alta |
| Cambio de página | Consistencia espacial (hacia dónde fui) | 280–340 ms salida fuerte (botón/tecla); resorte damping 1.0, respuesta 0,35 s si viene de arrastre con velocidad (la velocidad se hereda, sin pared) | Ocasional |
| Panel de control | Aparece desde su origen (burbujas) | Escala 0,95→1 + fundido, origen en la burbuja, 240 ms salida fuerte; sale por el mismo camino | Ocasional |
| Píldora viva (barras) | Estado (está sonando) | Alternancia 0,9 s solo con reproducción real; sin sonido, quieta | Continua pero pasiva |
| Entrada de la ventana | — | Fundido ≤150 ms; sin zoom (es de todos los días) | Alta: casi nada |

Nunca: `ease-in`, `scale(0)`, animar `width/height`, reiniciar el foco desde 1.0 si
ya está a mitad de camino (siempre desde el valor visible), animar el lanzamiento
de la app (el incumbente abre y sale al instante, y así queda).

## 10. Autocrítica visual (por captura, vistas)

Vi copias reducidas 560×350 de cada captura (las originales 1280×800 son los
entregables). Hubo iteración después de la primera mirada; lo corregido va marcado.

**`prototype-home.png` (Alta, página 1, foco en Terminal).**
Veredicto: **PASA con notas.** Se lee fusión sin ser copia de ninguno: At-a-Glance
arriba a la izquierda (Android), píldora viva centrada (iOS), squircle de color con
etiqueta debajo sobre el fondo (iOS), widgets de cristal (Android), píldora de
búsqueda blanca **abajo** (Android/Pixel) y dock de cristal con puntos de ejecución
(iOS), todo con la identidad SofIA (degradado azul→violeta, glifos propios, español).
Densidad mucho mayor que el Modo TV (12 apps por página contra tarjetas de 164 px):
la diferencia entre superficies se lee al instante. Notas e iteraciones: (1)
*corregido:* el anillo de foco era un rectángulo grande alrededor de todo el botón
y recortaba la etiqueta de Terminal; ahora el anillo va sobre el squircle solo.
(2) *corregido:* la zona de grilla quedó más baja que su contenido y la fila 2
tapaba las etiquetas de la fila 1; se bajaron widgets (88 px), dock (60 px) y
squircle (74 px) hasta que el presupuesto vertical cierra en 800 px de alto.
(3) *corregido:* el punto de «en ejecución» caía sobre la etiqueta; ahora vive en
el borde inferior del squircle. (4) Los widgets quedan con aire abajo (la fila se
estira a la altura del widget de Música); aceptable, pero el implementador debería
centrar el contenido de la fila completa. (5) La insignia «1» de Ajustes es demo y
así está rotulada en el Panel de control y en §2 (en producto no hay fuente real).

**`prototype-home-page2.png` (Alta, página 2, foco en Escritorio).**
Veredicto: **PASA.** La segunda página se siente parte del mismo hogar: mismas
métricas, «Escritorio», «Ejecución» y «Panel rápido» como squircle (puertas a las
páginas que ya existen) y «Crear con SofIA» como acceso al panel. El punto activo
de página se distingue. Nota: «Crear con SofIA» reusa el glifo de nota; en producto
merece el tile degradado con la S (como el avatar de la Shell), detalle menor.

**`prototype-controlcenter.png` (Alta, Panel abierto).**
Veredicto: **PASA con notas.** El Panel se lee como Centro de control de cristal
anclado arriba a la derecha, con burbujas grandes y deslizadores; cubre parte de
los widgets sin tapar la grilla (correcto para una capa no bloqueante). Honestidad
visible: Bluetooth dice «Sin señal» y está atenuado; el pie aclara qué tiene bridge
real hoy (WiFi, Sonido) y qué no. Notas: (1) los tiles Bluetooth/No molestar quedan
con texto de contraste bajo por el estado deshabilitado, intencional pero el
implementador debe mantenerlos legibles como «no disponible» (≥4,5:1 sobre su
fondo o rotular «no disponible en este equipo»); (2) el Panel tapa el widget de
Almacenamiento: en producto, al abrirse desde las burbujas la compilación es la
misma, aceptado por diseño (es una capa, se cierra con Esc).

**`prototype-basic.png` (`?tier=basic`, foco en Terminal).**
Veredicto: **PASA.** Sin blur en ningún lado: dock y widgets planos `#1F2739`,
burbujas sin tinte de acento activo visible como texto (los glifos WiFi/Sonido van
planos), píldora de búsqueda sigue blanca (contraste intacto), foco = anillo +
negrita. Se lee más austero, no roto, que es el punto de §2.1 («bonito en equipo
básico»). El fondo pasa a degradado estático, sin imagen.

**`prototype-biblioteca.png` (extra, Alta, vista Biblioteca).**
Veredicto: **PASA con nota.** Los 4 clusters agrupan bien y los mini-squircle se
leen por color. Nota: queda aire grande entre los clusters y la búsqueda a esta
altura de ventana; en producto conviene sumar una fila «Recientes» cuando haya
fuente real de recientes (Escritorio ya lee recientes del sistema) o estirar los
clusters, para que la vista no se sienta vacía.

**`prototype-theme-gallery.png` (Alta, vista Temas, Océano en vista previa).**
Veredicto: **PASA con notas.** La galería se lee como estantería de temas: franja
superior con los `shelfStops` (anticipa la Shell TV), nombre/autor/descripción,
muestras de forma en los colores del tema y distintivo «Aplicado»/«Vista previa».
Tocar convierte al instante (en la captura ya se ve el dock sólido y los iconos
redondos de Océano detrás de la vista previa) y Aplicar/Deshacer quedan a la vista.
Notas e iteración: (1) *corregido:* las tarjetas nacían con el fondo nativo claro
del botón y el texto blanco se lavaba; ahora la tarjeta tiene fondo oscuro propio
y la franja de stops manda. (2) Las muestras de forma son bloques de color sin
letra a propósito: muestran la silueta (redondo/cuadrado/squircle), que es lo que
el tema cambia. (3) La fila de controles (nombre demo + Crear + Deshacer +
Aplicar) es andamiaje del mock: en producto va el pedido en lenguaje natural al
panel SofIA (§11.5) y estos botones se simplifican a Aplicar/Deshacer.

**`prototype-theme-oceano.png` (Alta, Océano Profundo aplicado).**
Veredicto: **PASA.** La transformación es visible sin leer el toast: iconos
perfectamente redondos en grilla y dock (verificado a tamaño completo: radio
50 %), fondo azul petróleo oscuro, burbujas y acentos en cian, dock sólido sin
blur. Es el mismo Inicio con otra ropa, que es exactamente «multitemas»: la
estructura y los datos no cambian, cambia la piel en las tres superficies (§11).
Nota: los colores por app se conservan (cada squircle sigue siendo reconocible);
un tema con `iconTint` podría teñirlos, pero por defecto se respeta la identidad
por app.

**`prototype-welcome.png` (bienvenida paso 1, «¿Cómo quieres tu pantalla principal?»).**
Veredicto: **PASA con notas.** Las tres tarjetas se entienden sin leer: estantería
degradada con huecos de tarjetas (Modo TV), grilla de squircle de color con píldora
de dock (Hogar), iconos de escritorio con barra inferior (clásico). El foco inicial
cae en «Hogar iOS + Android» con anillo blanco + escala y distintivo
«Recomendado para el escritorio»: es recomendación visible, no decisión escondida,
porque el foco se mueve con ←/→ y Enter recién confirma. Notas: (1) la miniatura
del Hogar deja ver la píldora del dock sobre la segunda fila (es una miniatura,
aceptable); (2) el fondo borroso del Inicio detrás comunica «esto es antes de
entrar» sin tapar la lectura; (3) el texto de cada tarjeta nombra el
comportamiento exacto (pantalla completa, Esc vuelve a la ventana, sin Shell al
entrar), para que la elección sea informada.

**`prototype-welcome-theme.png` (bienvenida paso 2, «Elige tu tema»).**
Veredicto: **PASA.** Las tarjetas reutilizan el lenguaje de la galería (§11) en
formato compacto: franja de stops, nombre, muestras de forma; la elegida se
previsualiza al instante en toda la superficie (en la captura, Océano ya cambió
fondo, acento y formas detrás de la bienvenida) y «Continuar» es el único botón
primario. Iteración hecha: (1) *corregido:* la franja de stops se colapsaba (el
botón no era flex) y la selección no seguía a la vista previa disparada por
API; ahora la banda se ve y la tarjeta seleccionada es la que está en preview.
(2) El chip «Modo elegido: Hogar iOS + Android · podés cambiarlo con Atrás» hace
visible el estado entre pasos sin obligar a retroceder para confirmarlo.
Verificado por teclado en el prototipo: ←/→ entre modos y temas, Enter confirma
el paso, Esc en el paso 2 vuelve al paso 1, y al terminar se entra al modo elegido
(fusión a pantalla completa en el mock, clásico con aviso de cierre).

¿Copia de iOS o de Android? No: la píldora de búsqueda abajo + At-a-Glance +
widgets con datos del sistema + squircle paginados con puntos es una mezcla con
centro propio, y el fondo degradado con acento derivado del fondo es el pegamento
SofIA. ¿Genérico? El dock con Panel/Modo TV/Grande, el chip «Preguntale a SofIA»
en la búsqueda y los puntos de Ejecución son específicos de este producto.

No pude verificar: render QML de nada de esto (staging prohíbe escribir producto y
compilar), rendimiento del blur en llvmpipe con 2 GB, lectura a distancia real de
monitor, salida de lector de pantalla en la Shell verdadera, ni la extracción de
acento desde un wallpaper real (en el mock son 3 fondos preparados). El camino de
teclado del prototipo sí se ejercitó (flechas, Enter, `/`, `C`, Esc) por la misma
API que usan las capturas.

## 11. Sistema de temas (multitemas): una capa para las tres superficies

Pedido del usuario: «así podremos tener multitemas». Un **tema** es un pack de datos
que tiñe a la vez la estantería del Modo TV, la página Inicio de esta propuesta y,
donde es factible, el escritorio clásico (wallpaper y acento de la Shell; el tema
de Plasma/Dolphin no se promete en v1, §11.4). Cambiar de tema nunca cambia
estructura, datos ni apps: cambia fondo, acento, forma de icono, estilo de dock,
opacidad de widgets y stops de la estantería.

### 11.1 Modelo: el pack de tema

Carpeta (o zip con la misma estructura adentro):

```
<id>/
  manifest.json      ← único archivo obligatorio
  wallpaper.jpg      ← opcional (foto o degradado generado)
  icons/<app>.svg    ← opcional, sobrescritos de glifo propios y saneados
```

`manifest.json` (los campos sin «?» son obligatorios; validación estricta §11.7):

| Campo | Tipo | Sentido |
|---|---|---|
| `id` | string slug | Identidad estable; es lo que guarda la preferencia (`theme:"<id>"`) |
| `name_es`, `author`, `version` | strings | Nombre visible en español, autor, versión del pack |
| `wallpaper?` | string \| null | Ruta dentro del pack (`"wallpaper.jpg"`); si falta, degradado desde los stops |
| `accentSeed` | hex `#RRGGBB` | Semilla del acento (tono Material You); si hereda del fondo, `null` + derivación §11.3 |
| `iconShape` | `squircle\|circle\|square` | Forma de squircle/dock/clusters en Inicio y de tarjetas en la Shell TV |
| `iconTint?` | hex \| null | Tinte uniforme opcional; por defecto cada app conserva su color (§10, tema Océano) |
| `dockStyle` | `glass\|solid\|floating` | Cristal con blur, sólido plano o flotante elevado |
| `widgetOpacity` | 0..1 | Opacidad de widgets/dock cristal (en Básica se ignora: superficies opacas) |
| `shelfStops` | `[hex, hex, hex]` | Los 3 colores de la estantería «Sugeridas» del Modo TV (familia del degradado de marca) |
| `radiusScale` | 0,8..1,2 | Escala global de radios (tarjetas, tiles, píldoras) |
| `fontScale?` | 0,9..1,15 | Escala tipográfica solo dentro de la Shell (Inicio + Modo TV), defecto 1 |

Ubicaciones: integrados en `/usr/share/sofia/themes/<id>/` (siempre disponibles sin
red), creados/importados en `~/.local/share/sofia/themes/<id>/`.

### 11.2 Temas integrados propuestos (degradados propios, nombres en español)

| Tema (`id`) | Acento / stops | Forma · Dock | Fondo |
|---|---|---|---|
| **Amanecer SofIA** (`amanecer-sofia`, defecto) | `#388CF8` / `#7A3FF2` / `#FF5F9E` | squircle · glass | Azul→violeta de la marca (el actual) |
| **Océano Profundo** (`oceano-profundo`) | `#1FB6D8` / `#0B6FA4` / `#14457E` | **circle** · solid | Azul petróleo oscuro |
| **Bosque Sereno** (`bosque-sereno`) | `#2DBE8A` / `#1FA97A` / `#388CF8` | squircle · floating | Verde azulado sereno |
| **Noche Estrellada** (`noche-estrellada`) | `#9B7BFF` / `#5A4BD1` / `#FF8FB0` | **square** · glass | Índigo profundo |
| **Caramelo** (`caramelo`) | `#FF8FB0` / `#FF6B9D` / `#FF8A3D` | circle · floating | Rosa suave (pastel) |
| **Minimal Grafito** (`minimal-grafito`) | `#A8B3C7` / `#6B7686` / `#3E4654` | square · solid | Grises quietos |

En el prototipo los 6 funcionan en vivo (galería de §11.4): fondo, acento, forma
de icono (`border-radius` 27 %/50 %/14 %), estilo de dock y opacidad de widgets
cambian al instante; la franja superior de cada tarjeta son sus `shelfStops`.

### 11.3 Acento dinámico desde el wallpaper (semilla derivada)

La semilla puede venir fija en el manifiesto o **derivarse del fondo**: al aplicar
tema (o fondo suelto), el host escala la imagen a 64×64, promedia los píxeles
saturados y guarda el dominante como `accent` en `shell.json` (cálculo único,
nunca por frame; PIL en el helper de §11.7). De la semilla, el helper deriva la
paleta tonal (acento, acento2, acento suave para chips) y QML solo consume colores
ya resueltos. **Amarre con las muestras del prototipo**: elegir un fondo (en
Escritorio o en la galería) **propone** el acento derivado y lo previsualiza al
instante, pero recién se fija al tocar **Aplicar**; si el tema trae `accentSeed`
propio, una opción «Heredar del fondo» lo reemplaza por el derivado. Así el gesto
de cambiar el fondo nunca pinta solo media interfaz.

### 11.4 Galería de temas y alcance por superficie

- **En Inicio**: tercera vista del conmutador chico —Inicio | Biblioteca | **Temas**—
  (ya implementada en el prototipo; tecla **T**). Estantería horizontal de tarjetas:
  franja `shelfStops`, nombre, autor, descripción de una línea, muestras de forma y
  distintivo «Aplicado» / «Vista previa».
- **En Panel rápido**: selector compacto «Tema: <nombre>» que abre la misma galería
  (y la misma preview), para quien vive en la Shell ventana clásica.
- **Interacción**: clic/toque o ←/→ = **vista previa instantánea** que transforma
  las tres superficies a la vista; **Aplicar** guarda `theme:"<id>"` en
  `shell.json` tomando antes un snapshot (mismo patrón de seguridad que las ops del
  panel SofIA: nada se aplica sin red de vuelta) y habilita **Deshacer**, que vuelve
  al tema anterior. Enter aplica; Esc cierra capas sin deshacer la preview (la
  preview sin Aplicar se descarta sola al salir de la galería).
- **Integrados siempre offline**: los 6 de §11.2 viajan en la imagen; sin red la
  galería funciona igual.

| Superficie | Qué consume del tema | Qué NO cambia en v1 |
|---|---|---|
| Inicio (fusión) | Todo: wallpaper, acento, forma, dock, opacidad, radios, escala tipográfica | Estructura, widgets disponibles, datos |
| Modo TV (Shell TV) | `shelfStops` en la estantería «Sugeridas», tinte de foco y glow desde el acento2, radio de tarjetas desde `iconShape`/`radiusScale`, fondo ambiental desde stops oscurecidos | Métricas de sillón, camino de foco, conjunto de apps |
| Escritorio clásico | **Factible hoy**: wallpaper (op `wallpaperimage` existente) y `accent` para las ventanas de la Shell | Esquema de color de Plasma/Kickoff/Dolphin (tema KDE es otro pack, fuera de v1) |

### 11.5 Crear tu tema (con el panel SofIA) e importar/exportar

- **Crear**: un pedido en lenguaje natural en el panel SofIA —«crea un tema océano
  oscuro con iconos redondos»— pasa por el flujo de ops ya existente (proponer →
  ver diff → aplicar con snapshot). La op crea
  `~/.local/share/sofia/themes/<slug>/` con `manifest.json` válido y, si hace
  falta fondo, un degradado generado por el ayudante de wallpapers (misma familia
  que genera los assets de arranque) o la foto que el usuario indique; el acento se
  deriva de ese fondo (§11.3). El tema nuevo **aparece en la galería en vista
  previa, sin aplicarse**: recién Aplicar lo fija. El botón «Crear tema con SofIA
  (demo)» del prototipo simula exactamente eso (verificado: crea la tarjeta
  `oceano-oscuro-demo`, la previsualiza en círculo/sólido, Aplicar y Deshacer
  funcionan).
- **Importar/exportar** (compartir con la comunidad): exportar = zip del pack
  (`.sofia-theme.zip`). Importar valida antes de instalar, con la misma seriedad
  que los packs del panel SofIA: manifiesto con esquema estricto, hex y enums
  válidos, topes de tamaño (wallpaper ≤ 8 MB, pack ≤ 25 MB), **guarda anti
  zip-slip** (se rechaza toda entrada absoluta, con `..` o symlink; nada sale de la
  carpeta destino), y **cero código ejecutable**: un tema es solo manifiesto,
  imagen y glifos SVG saneados (sin scripts ni recursos externos); cualquier otro
  archivo se rechaza. La validación muestra un resumen legible (nombre, autor,
  qué cambia) y recién con confirmación instala en la carpeta de usuario. Los
  integrados no se pueden borrar; los de usuario sí (quitar la carpeta).

### 11.6 Niveles gráficos con temas (spec §2.1)

| | Básica | Equilibrada | Alta |
|---|---|---|---|
| Qué aplica del tema | **Solo el acento** (y la forma de icono, que es geometría sin costo): burbujas, tiles, segmento, foco y muestras cambian de color; el fondo es degradado plano derivado del acento, sin imagen | Todo el tema con blur estático (dock no sólido se ve «congelado» en cristal simple) | Todo el tema completo, con halo de foco tintado |
| `widgetOpacity` / `dockStyle: glass` | Se ignoran: superficies opacas `#1F2739` siempre | Parcial (blur chico) | Pleno |
| `fontScale` | Aplica (es tipografía, no efectos) pero refluir la grilla sin animar | Aplica | Aplica |

En el prototipo, `?tier=basic` con un tema aplicado mantiene el intercambio de
acento/formas y apaga todo blur/transición (§8); la captura `prototype-basic.png`
es con el tema por defecto, y `?theme=oceano-profundo&tier=basic` da la misma
lectura sin desenfoque.

### 11.7 Mapa QML y helper (addendum para el implementador)

Puntos de consumo de tokens en la Shell (Inicio + Modo TV comparten raíz):

- **Raíz (`main.qml`)**: propiedades `themeId`, `accentColor`, `accent2Color`,
  `iconShape` (string) con `iconRadiusFactor` derivado (squircle .27 / circle .50 /
  square .14, × `radiusScale`), `dockStyle`, `widgetOpacity`, `shelfStops` (var de
  3 colores), `fontScale`. Se cargan al inicio desde `bridge.themeManifest()` (JSON
  ya validado y resuelto por el helper) y se refrescan ante `themeChanged`.
- **`FocusCard.qml` / `ShelfRow.qml` (Shell TV)**: radio de tarjeta desde
  `iconShape`; degradado de la estantería desde `shelfStops` **oscureciendo el stop
  inferior** como ya exige la regla de contraste de la Shell TV (texto blanco ≥4,5:1
  en la zona de la descripción: el helper valida stops y oscurece al derivar, no QML
  en caliente); glow tint = color del tile enfocado dentro de la familia de stops.
- **`SquircleTile.qml` / `HomeDock.qml` (Inicio)**: radio desde `iconShape`;
  `iconTint` tiñe glifos si viene puesto (saneado en el pack); el dock se monta por
  `dockStyle` (tres variantes de componente, nunca blur en Básica); widgets con
  opacidad `widgetOpacity`; `LivePill` y burbujas activas con `accentColor`.
- **`InicioPage.qml`**: `Image` de fondo con fuente = wallpaper del tema (o del
  usuario si el tema no trae) y degradado de respaldo si la imagen falta; veladura
  idéntica a §3 para proteger el contraste.
- **TopBar/segmentado**: pill seleccionada con degradado `accent→accent2`.
- **Escritorio clásico**: aplicar tema = op `wallpaperimage` existente +
  `shell.json accent`. Nada de Plasma en v1 (§11.4).
- **`tools/sofia_theme.py`** (helper nuevo, CLI con salida JSON como los helpers del
  bridge): `list` · `validate <dir|zip>` · `apply <id>` (escribe pref **y snapshot**
  previo, patrón ops) · `derive-accent <imagen>` · `create --from-prompt "<texto>"`
  (lo invoca la op del panel SofIA de §11.5) · `export <id> <zip>` · `import <zip>`
  (con guarda zip-slip y resumen de confirmación).
- **Preferencias**: en `shell.json` conviven, sin pisar claves viejas:
  `{"theme":"oceano-profundo","homeMode":"fusion","accent":"#1FB6D8","tvHome":true}`.
  Migración: sin `theme` → `amanecer-sofia`; con `tvHome` → la migración de §5 sigue
  igual (el tema es ortogonal a dónde se arranca); id desconocido o manifiesto roto
  → vuelve al integrado por defecto y lo dice en la línea de estado (honesto, sin
  pantalla rota).

## 12. Decisión al ingresar: bienvenida de primera vez

Decisión del usuario: el modo de pantalla principal y el tema los elige la persona
**al ingresar por primera vez**, en una superficie de bienvenida dentro de la Shell.
No hay defecto enterrado ni pregunta repetida: se muestra una sola vez (con
preferencias ausentes) y después nunca más, salvo que la persona la reabra.

### 12.1 Cuándo aparece (y cuándo jamás)

Aparece en `Component.onCompleted` **solo si** `shell.json` no tiene decisión
guardada, es decir: sin `homeMode` **y** sin la marca `welcomeSeen:true` (y sin la
clave legada `tvHome`, ver migración abajo). Casos:

| Estado de `shell.json` | Comportamiento |
|---|---|
| Sin claves (instalación nueva) | Bienvenida completa: paso 1 modo → paso 2 tema → entrar |
| `tvHome` legado, sin `homeMode` | Migración silenciosa (§5): `tvHome=true→tv`, `false→classic`, `theme→amanecer-sofia`, `welcomeSeen:true` sintética. **No se muestra** bienvenida: esa persona ya decidió con el toggle viejo |
| `homeMode` puesto (p. ej. por el distribuidor) pero sin `welcomeSeen` | Se respeta el modo y se muestra **solo el paso 2** (tema) una vez; al Continuar queda `welcomeSeen:true` |
| `welcomeSeen:true` (decidido) | Nunca aparece sola. Solo se reabre a pedido (§12.4) |

### 12.2 Paso 1: «¿Cómo quieres tu pantalla principal?»

Tres tarjetas grandes enfocables (flechas ←/→/↑/↓, Enter elige y sigue; el mouse
enfoca al pasar, igual que en el resto de la Shell), cada una con miniatura CSS
propia y una línea de comportamiento exacto:

| Tarjeta | Miniatura | Al elegirla y terminar (§12.4) |
|---|---|---|
| **Modo TV** — pantalla completa tipo televisión | Estantería degradada + fila de tarjetas | Shell a pantalla completa en la Shell TV (el comportamiento de hoy con `tvHome=true`) |
| **Hogar iOS + Android** — inicio fusionado *(foco inicial, distintivo «Recomendado para el escritorio»)* | Grilla de squircle de color + píldora de dock | Shell a pantalla completa en la página Inicio (§12.5) |
| **Escritorio clásico** — el de siempre | Iconos de escritorio + barra inferior | La Shell se cierra y queda el escritorio; se vuelve a abrir a pedido |

El foco inicial en «Hogar» es una recomendación visible (anillo + distintivo), no una
decisión tomada por la persona: nada se guarda hasta que confirma en el paso 2.

### 12.3 Paso 2: «Elige tu tema»

La misma galería de §11.4 en formato compacto (franja de stops, nombre, autor,
muestras de forma), con el chip «Modo elegido: … · podés cambiarlo con Atrás» siempre
visible. Tocar una tarjeta o moverse con ←/→ **previsualiza al instante** en toda la
superficie (fondo, acento, forma, dock); **Continuar** (o Enter con el botón
enfocado) fija tema y modo. Esc en el paso 2 vuelve al paso 1 sin guardar nada.

### 12.4 Al terminar: guardado atómico y entrada inmediata

Un solo puente guarda todo junto (con el snapshot de seguridad de §11.7 antes de
tocar el archivo):

```json
// ~/.config/sofia/shell.json (después de Continuar)
{ "homeMode": "fusion", "theme": "oceano-profundo", "welcomeSeen": true }
```

y la Shell entra **de inmediato** al modo elegido, sin reiniciar: `tv` →
`showFullScreen()` en la Shell TV; `fusion` → pantalla completa en `page="inicio"`
(§12.5); `classic` → `Qt.quit()`, la ventana se cierra y el escritorio queda a la
vista. **Reapertura**: la fila «Pantalla principal y tema» del Panel rápido (en el
prototipo, tile al pie del Panel de control con subtítulo «Elegir de nuevo») vuelve
a mostrar la bienvenida con el modo/tema actuales como foco inicial; Esc la cierra
sin guardar y sin naggear. Borrar las claves (reset de usuario/soporte) es la única
otra puerta a verla de nuevo.

### 12.5 Autostart por modo: la fusión también entra a pantalla completa

Decisión de diseño (con justificación): el wrapper de autostart pasa `--tv-home`
solo en modo `tv`; en `fusion` pasa **`--fusion-home` y la Shell abre el Hogar a
pantalla completa**; en `classic` **no lanza la Shell al entrar**. La apertura manual
(desde el menú/Kickoff) siempre abre en ventana, sea cual sea el modo guardado.

Por qué fusión a pantalla completa y no en ventana: (1) la persona acaba de elegir
«esta es mi pantalla principal»: esconderla en una ventana sobre el escritorio
clásico contradice la elección y la deja tapada por cualquier ventana abierta;
(2) la Shell ya sabe hacer pantalla completa con salida por Esc (`tvMode`), así que
el costo es solo una página más en ese camino, no un mecanismo nuevo; (3) Esc en
fusión pantalla completa **baja a ventana primero** (secuencia §4: cierra capas →
limpia búsqueda → sale de pantalla completa → cierra), de modo que el escritorio
clásico queda siempre a un Esc de distancia y el botón «Grande» del dock alterna
sin perder el foco. Quien prefiera ventana permanente lo logra con un toque en
«Grande» al entrar; el defecto de arranque respeta lo que se eligió en la bienvenida.

### 12.6 Un solo lugar de decisión: el asistente de primer arranque no pregunta esto

El asistente de primera entrada (`genesis-firstboot`: idioma, usuario local, WiFi
opcional, ya especificado en §2.3 de la spec) **no debe** preguntar modo ni tema.
Recomendación de arquitectura: la bienvenida de la Shell es el **único** lugar de
esta decisión. Dos preguntas separadas por minutos (asistente y luego Shell) serían
doble fricción y dos fuentes de verdad sobre las mismas claves; en cambio, el orden
natural es: el asistente crea la cuenta y entra al sistema → la Shell (que igual se
abre o no según el autostart) muestra su bienvenida una sola vez → las preferencias
viven en un solo archivo (`shell.json`) con un solo escritor (el puente de la Shell).
Si algún día el asistente quisiera preseleccionar, que lo haga escribiendo
`homeMode`/`theme` con `welcomeSeen:true`… pero la recomendación es ni eso: dejar la
decisión donde se ve su resultado, con la superficie real delante.

### 12.7 Integración QML (notas para el implementador)

- **Componente nuevo `WelcomeChooser.qml`**: overlay a pantalla completa sobre
  `shellCard` (z por encima del Panel de control), dos pasos con tarjetas de modo
  (miniaturas como `Rectangle`/`Row`/`Grid` de ejemplo, sin imágenes) y tarjetas de
  tema reutilizando el delegado de la galería de §11 extraído como `ThemeCard.qml`
  (un solo componente para galería, Panel rápido y bienvenida). Foco propio:
  ←/→/↑/↓ mueven una selección visible (anillo + escala, misma regla §7), Enter
  confirma el paso, Esc retrocede/cierra sin guardar al reabrir; `Accessible`
  anuncia pregunta, opciones y estado («Hogar iOS + Android, recomendado»).
- **Puente**: `homeMode`/`theme` ya especificados (§5/§11.7) más
  `setHomeModePref(s)` (reemplaza/extiende `setTvHomePref`), `setThemePref(id)`
  (aplica con snapshot §11.7) y `applyWelcomePrefs(homeMode, theme)` **atómico**:
  escribe las tres claves de §12.4 con un snapshot previo y devuelve éxito/error
  honesto en la línea de estado. `welcomeSeen` se lee como propiedad del bridge.
- **Arranque (`main.qml` `Component.onCompleted` ~1390)**: orden nuevo: cargar
  prefs (con migración §5/§12.1) → si toca bienvenida, mostrarla antes de enfocar
  búsqueda; si no, el camino actual (`tvHomeRequested` y su timer, generalizado por
  modo: `tv` pantalla completa TV, `fusion` pantalla completa Inicio, `classic`
  ni siquiera se lanza desde el wrapper). El Esc de la bienvenida nunca cierra la
  Shell en la primera vez (no hay «atrás» antes de decidir): en reapertura sí
  cancela sin guardar.
- **Panel rápido (~2539)**: la fila «Pantalla principal y tema» (sobre el selector
  de §6) abre `WelcomeChooser` como overlay con los valores actuales preseleccionados;
  el selector de 3 vías sigue existiendo como cambio rápido sin bienvenida.

## 13. Preguntas abiertas para el usuario

1. **Defecto de arranque**: ¿`fusion` por defecto en instalaciones nuevas (con la
   migración que preserva `tv` a quien ya lo tiene), o preferís que el primer
   arranque pregunte entre Modo TV / Inicio / Escritorio clásico?
2. **Píldora de búsqueda abajo**: queda con el dock (justificación en §3). ¿La
   querés también/duplicada arriba como en la Shell TV actual, o una sola abajo?
3. **Fijadas del dock**: Archivos, Firefox, Notas, Música, Fotos por defecto.
   ¿Esas cinco, u otras? ¿Fijadas editables desde el menú contextual del squircle
   (v2) alcanza, o se necesita en v1?
4. **Burbujas sin bridge** (Bluetooth, No molestar, Brillo): ¿se muestran atenuadas
   «sin señal» como en el mock, o se ocultan hasta tener puente real? (Recomendación
   del §6: ocultar en v1 salvo WiFi/Sonido/Modo TV/SofIA.)
5. **Segmented de 7 pestañas** en 920 px: «Inicio» primero comprime «Panel rápido».
   ¿Aceptable a 13 px, o preferís que Inicio reemplace la pestaña Aplicaciones en
   ventana y Aplicaciones quede solo dentro de Modo TV?
6. **Temas (§11)**: ¿los 6 integrados alcanzan para v1, o sumamos alguno más
   (p. ej. uno claro de alto contraste para sol fuerte)? ¿El selector de tema en
   Panel rápido abre la galería completa o basta una fila compacta ahí?
7. **Importar temas (§11.5)**: ¿se instala el zip validado directo con el resumen
   de confirmación, o preferís lista de «comunidad» curada más adelante (con
   firma)? En v1 alcanza validación + sin código ejecutable.
8. **Arranque en fusión (§12.5)**: se recomienda Hogar a pantalla completa al entrar
   (Esc baja a ventana). ¿Confirmás, o preferís que al entrar abra en ventana como
   la Shell de hoy y la pantalla completa sea solo el botón «Grande»?
9. **Asistente de primer arranque (§12.6)**: se recomienda que no pregunte modo ni
   tema (único lugar: la bienvenida de la Shell). ¿Amigable ese orden —asistente
   crea la cuenta, Shell pregunta el hogar— o querés todo junto en un solo paso?

## 14. Índice de entregables

En `E:\genesis\design\sofia-home-fusion\`: `DESIGN.md` (este archivo),
`prototype-home.html`, `prototype-home.png`, `prototype-home-page2.png`,
`prototype-controlcenter.png`, `prototype-basic.png`, `prototype-biblioteca.png`,
`prototype-theme-gallery.png`, `prototype-theme-oceano.png`,
`prototype-welcome.png`, `prototype-welcome-theme.png`,
`capture.py`, `prototype-*-small.jpg` (copias para autocrítica). Cero escrituras
fuera de esta carpeta; `E:\genesis\build\config` se leyó solamente.
