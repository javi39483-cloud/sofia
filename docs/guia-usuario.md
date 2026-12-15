# Guía de usuario — Genesis / SofIA v1

Genesis (SofIA) es un sistema **vivo por USB** para PC x86_64 con UEFI:
arranca desde el USB, no instala nada en el disco y **no toca Windows**.
Tu PC sigue arrancando Windows normalmente cuando el USB no está enchufado.

Lee esta guía de principio a fin la primera vez. Lo que está marcado como
**límite honesto** es lo que v1 todavía no hace: no es un error tuyo.

## 1. Crear el USB (una sola vez)

Necesitás:

- Un USB de **16 GB o más** (el script, sin él, funciona pero queda justo).
- La ISO: `build\genesis.iso` en esta carpeta del proyecto
  (hoy: 1.523.744.768 bytes, sha256
  `3ccac6d1ef6016915d3e8783200b2dd50e4d82045c5c47fe3c6294f763df361e`).
- **Ventoy ya instalado en ese USB** (una vez). Este script **no** instala
  Ventoy ni formatea: descarga Ventoy desde ventoy.net, ejecutá
  `Ventoy2Disk.exe` sobre **ese** USB y seguí.

⚠️ Ventoy2Disk **borra** el USB. Verificá que la letra sea el USB correcto.

Después, desde PowerShell en la carpeta del proyecto:

```powershell
cd E:\genesis\installer-windows
# Primero, sin escribir nada (muestra el plan completo):
powershell -ExecutionPolicy Bypass -File .\crear-usb-genesis.ps1 -DriveLetter <LETRA> -DryRun
# Después, de verdad:
powershell -ExecutionPolicy Bypass -File .\crear-usb-genesis.ps1 -DriveLetter <LETRA>
```

`<LETRA>` es la letra del USB en Windows (ej.: `E`). El script:

1. Verifica que la letra sea un USB extraíble y **no** el disco del sistema
   (si no, aborta sin escribir nada).
2. Te pide escribir **`BORRAR`** literal para confirmar. Sin esa palabra no
   escribe nada.
3. Copia `genesis.iso` al USB, crea `persistence.img` (8 GB por defecto,
   solo tu carpeta personal) y escribe `ventoy.json`.

**Cuidado FAT32:** un archivo en FAT32 no puede superar 4 GiB. Si tu USB
quedó en FAT32, `persistence.img` debe ser de 2 o 3 GB
(`-PersistenceGB 2`) o prepará el USB con Ventoy en exFAT/NTFS (lo habitual).
El script te avisa antes de escribir.

## 2. Primer arranque

1. Apagá la PC, enchufá el USB, encendé y abrí el **menú de arranque UEFI**
   (habitualmente F12, F11, F8 o Esc según la marca; mirá el cartel de la
   BIOS al encender).
2. Elegí el USB (puede decir el modelo del USB o “UEFI: …”). En Ventoy,
   elegí `genesis.iso`.
3. Puede aparecer el logo de SofIA (pantalla de carga) y luego el menú GRUB.
   Entrá con la primera opción (SofIA / iniciar).

**Secure Boot:** la ISO usa shim/kernel firmados de Debian, pero en algunos
equipos puede pedir **desactivar Secure Boot** en la BIOS/UEFI para arrancar.
Si el USB ni siquiera aparece o rebota a Windows, revisá eso primero.

### El asistente de primera vez (solo en la entrada “Instalar”)

Si arrancás desde la entrada de instalación, aparece el asistente
“Instalar SofIA”. Te pide:

- **Usuario** (nombre de cuenta, sin espacios).
- **Clave** (dos veces, para confirmar).
- **Idioma** y **zona horaria**.

La clave se guarda en el sistema vivo mientras la PC está encendida. **Si
apagás la PC en modo live sin persistencia, la cuenta creada por el
asistente se pierde** (ver §3): al próximo arranque el asistente vuelve a
ofrecerse. No es un bug: en v1 el modo live no instala a disco; la cuenta
en sí no persiste, aunque el contenido de su carpeta personal sí puede
quedar en la persistencia del USB (§3). Guardá tu clave en papel si la vas
a necesitar en la misma sesión.

Cancelar el asistente (Cancelar/Esc) no escribe nada: seguís como usuario
vivo invitado.

## 3. Persistencia: qué se guarda y qué no

El USB lleva una imagen `persistence.img` (etiqueta `persistence`). Al
arrancar, el sistema guarda **solo `/home`** (tu carpeta personal):

**Sí persiste entre arranques desde el mismo USB**

- Tus archivos: Documentos, Descargas, Imágenes, Escritorio, etc.
- Ajustes de tus programas guardados en tu carpeta (`~/.config`, …).
- Lanzadores que creaste (por ejemplo, webs guardadas como apps PWA en
  `~/.local/share/applications/`).

**No persiste**

- Programas instalados con `apt` (viven en la memoria/overlay temporal y
  se pierden al apagar).
- Claves WiFi del sistema y ajustes del sistema fuera de `/home`.
- **La cuenta del asistente** en modo live (`/etc/passwd` y el marcador
  de instalación viven en el overlay): el asistente se vuelve a ofrecer
  hasta que exista un instalador a disco. El contenido de la carpeta de
  esa cuenta sí queda si hay persistencia.

Apagar bien (menú de apagar/reiniciar del escritorio) hace `sync` antes de
apagar. **No arranques el USB a la fuerza**: si sacás el USB en uso, lo que
no se haya guardado en la persistencia se pierde.

## 4. El escritorio

Al entrar ves el escritorio Genesis:

- **4 iconos** en el escritorio: SofIA (IA), Mi PC (Archivos), Navegador
  (Firefox) y Papelera.
- **Dock** abajo: accesos a tus apps (Archivos, Ajustes, Fotos, Reloj,
  Calculadora, Notas, navegador, tiendas, IA…).
- **Shell de SofIA**: el panel Lan/Inicio con buscador de apps y archivos,
  la lista de apps y el **panel rápido** (WiFi, sonido/brillo y estados:
  sin red, cargando, etc.).

Apps incluidas que podés abrir desde el dock o buscándolas:

- **Archivos** (administrador de archivos), **Ajustes** (ajustes del
  sistema), **Fotos** (galería), **Reloj**, **Calculadora**, **Notas**.
- **Firefox** para navegar.

**Las 3 vistas del sistema (TV, Hogar y Clásico):**

- Al entrar, la pantalla de bienvenida te deja elegir el modo y tu
  elección queda guardada (por ejemplo, Modo TV).
- **TV** y **Hogar** ocupan toda la pantalla, con la barra inferior
  de SofIA en lugar del panel de Plasma; **Clásico** es el escritorio
  Plasma de siempre, con su panel.
- Para cambiar de vista: **Ctrl+Alt+V** (cicla entre las vistas) o
  el botón **«Cambiar vista»**.
- Si cerrás la ventana de SofIA (la ✕ de la barra superior) estando
  en TV, volvés a **Clásico** (sin pantalla negra); desde ahí,
  Ctrl+Alt+V te devuelve a TV con su barra.

## 5. La IA de SofIA (panel)

Abrí el panel de IA con el botón **IA** del dock (o el icono SofIA del
escritorio). También podés buscar «IA de SofIA» en el menú de apps:
abre la Shell directo en este panel. El flujo es siempre **proponer → revisar → aplicar**:

1. Escribí tu pedido en el campo de texto, por ejemplo:
   *“pon la carpeta Descargas en verde”* o *“creá un archivo notas.txt con …”*.
   También podés indicar la **carpeta de contexto** (por defecto, tu
   carpeta personal).
2. Tocá **Proponer**. La IA responde con una **propuesta** (lista de
   operaciones) y un **diff** (vista previa de los cambios). Nada se aplica
   todavía.
3. Revisá el diff y tocá **Aplicar**. El sistema guarda una **copia previa
   (snapshot)** antes de tocar nada.
4. Si no te gusta, tocá **Deshacer última acción**: revierte el último
   cambio aplicado desde su snapshot.

**Enseñarle e imitar tareas**

- En **“Enseñarle una tarea a SofIA”**: tocá **Empezar a enseñar**, hacé la
  tarea una vez con tus apps (por ejemplo, ordenar archivos en Dolphin),
  **Terminar y crear habilidad**, revisá la vista previa y **Guardar
  habilidad**. Nada se guarda sin tu Guardar.
- Después, **Imitar habilidad** repite esa receta en otra carpeta (la que
  pongas en Contexto): genera el diff, lo revisás y aplicás igual que antes.

**Pack de skills/MCPs**

El panel permite **exportar/importar un pack** (`.zip`) con tus skills,
agentes y definiciones MCP de OpenCode para llevarlas entre equipos:
secreto redactado siempre, plan previo antes de importar, snapshot, y MCPs
nuevos quedan con permiso “preguntar” (los no portables no se fusionan).

**Sin clave**

- **Sin clave API tuya**, SofIA usa el **modelo gratuito por defecto con
  red** (si hay internet). Sin red y sin clave, la propuesta falla con un
  mensaje honesto y no aplica nada.
- **Con tu clave** (la configurás vos en OpenCode), usa el modelo de tu
  proveedor. Tu clave nunca viene incluida en la ISO.

**Nota de hardware (SSE4.2):** el binario de IA (OpenCode/Bun) requiere
CPU con **SSE4.2**. En una PC vieja sin SSE4.2 el panel puede no arrancar
aunque el resto del sistema sí. En la VM de pruebas se usa `-cpu host`.

## 6. Tiendas de apps

- **Discover** (tienda de KDE) y **Software** (GNOME) abren el catálogo
  (con red): podés buscar e instalar apps. **Flathub** aparece como origen
  en esas tiendas.
- Lo que instalés desde ahí en la sesión live **no persiste** al apagar si
  fue con `apt`/sistema (ver §3); las apps de usuario en tu carpeta sí
  pueden quedar. Para tener algo fijo, guardá webs como apps PWA (§7) o
  dejá tus archivos en `/home`.

## 7. WiFi, sonido y brillo

- **WiFi:** panel rápido → WiFi, o Ajustes → Conexiones. Si no hay WiFi,
  usá cable de red: con cable la IA gratuita y las tiendas funcionan igual.
- **Sonido:** panel rápido → volumen; subí el volumen y elegí la salida
  (parlantes/auriculares) en Ajustes → Audio. Probá parlantes y micrófono.
- **Brillo:** teclas de brillo de tu teclado, o el control del panel rápido.
  En escritorio: `brightnessctl -m` muestra el nivel.

## 8. iOS bridge: inspector y generador PWA

Genesis **no ejecuta apps de iOS**. Lo que sí hace:

- **Inspector (.ipa):** dictamina sobre el paquete **sin ejecutarlo**:
  qué es, qué arquitectura trae y si es viable como web. En terminal
  (Konsole):
  `python3 /usr/share/sofia/tools/ios_compat.py analyze MiApp.ipa`
  (en el proyecto: `python compat/ios/ios_compat.py analyze <app.ipa>`).
- **Generador PWA (web):** convierte una web en una “app” del escritorio:
  `python3 /usr/share/sofia/tools/pwa_gen.py YouTube https://www.youtube.com`
  crea el lanzador en tu carpeta de aplicaciones (y por eso **sí persiste**
  con el USB, porque vive en `/home`).

## 9. Programas de Windows: doble clic = Wine

Los programas de Windows (`.exe` y paquetes `.msi`) se abren con **doble
clic** en Archivos (Dolphin) o en el escritorio: se ejecutan automáticamente
con **Wine**, sin terminal. También podés elegirlos con clic derecho →
**Abrir con** → “Wine (programa Windows)” (o “Wine (instalador Windows)”
para un `.msi`).

- La **primera vez** que abras un programa, Wine crea tu prefijo (carpeta
  en tu usuario) y puede tardar entre 20 segundos y 1 minuto; si aparece
  algún cartel de instalación de componentes, leelo y cerralo/cancelalo.
- **Límite honesto:** la imagen trae Wine de **64 bits**: los programas de
  Windows de 32 bits **no abren** (Wine muestra un error). No todos los
  programas de 64 bits funcionan: si uno falla, el error es del programa
  con Wine, no de tu archivo.

## 9b. Apps de Android: doble clic en un `.apk` = Waydroid

Los paquetes de Android (`.apk`) se instalan con **doble clic** en
Archivos (Dolphin): se instalan dentro de **Waydroid**, el contenedor
oficial de Android sobre Linux, sin terminal. También podés elegirlos
con clic derecho → **Abrir con** → “Android (Waydroid)”.

- **La primera vez** baja las imágenes oficiales de Android
  (aprox. 1 GB, con red): aparece un cartel de progreso (lo podés
  cancelar con el botón del diálogo) y puede tardar varios minutos.
  Es una sola vez por sesión/instalación: las imágenes bajan de los
  servidores oficiales del proyecto Waydroid (`ota.waydro.id`).
- **Sin Google:** las imágenes son las oficiales “vanilla” basadas en
  LineageOS, **sin apps de Google, sin Play Store** y sin inicio de
  sesión de Google. Las apps que exigen Play Integrity / servicios de
  Google **no van a andar** (límite honesto, ver §10): no hay forma
  legítima de engañar eso y Genesis no lo intenta.
- **Instalá `.apk` solo de fuentes oficiales o confiables** (por
  ejemplo, F-Droid): un `.apk` ejecuta código de Android completo
  dentro del contenedor.
- **Bundles `.apks`/`.apkm`/`.xapk`:** doble clic igual; se
  instalan la base y los splits juntos. Si un bundle no trae
  `base.apk`, SofIA lo rechaza con un mensaje honesto.
- **Asistente inicial de Android (una sola vez):** al primer inicio
  dentro del contenedor puede aparecer el asistente de configuración
  de Android. Se pasa con **Start → Skip (copiar datos) → Set up as
  new → Skip (actualizaciones) → No thanks (pantalla de bloqueo) →
  Skip → See all apps**. No pide cuenta de Google (las imágenes
  vanilla no traen servicios de Google): todos los pasos de cuenta
  se saltan.
- Al terminar, la app aparece en el menú de aplicaciones (sección
  Waydroid) y se abre sola la primera vez. Si una app solo trae
  código para ARM (muchas apps en PCs x86_64), puede no ejecutar:
  buscá la versión con `x86_64` o sin código nativo.
- **Ventana anidada en X11:** Genesis abre el escritorio en X11; ahí
  las apps de Android aparecen dentro de una ventana extra
  (“Waydroid”) que el propio sistema crea para conectarlas. En una
  sesión Wayland van directo, sin ventana extra.
- **Persistencia:** las imágenes y las apps de Android viven fuera de
  tu carpeta personal (en `/var/lib/waydroid`). En el **USB live**
  eso significa que **al apagar se pierden**: la próxima vez hay que
  volver a bajar las imágenes (doble clic en el `.apk` lo hace solo).
  En una instalación a disco sí quedan entre arranques.
- Apagar Waydroid: menú de aplicaciones → Waydroid, o en terminal
  `waydroid session stop`. Comando útil: `waydroid app list` muestra
  lo instalado.
- A diferencia de WSA-Next, SofIA no incluye Play Store; usa
  F-Droid o tus APKs.
- **Perfiles de teclado para juegos (futuro):** editor tipo
  Ctrl+Shift+K guardado por app en
  `~/.local/share/sofia/keymaps/<pkg>.json` — diseño pendiente
  (no está en v1).

## 9c. Echo sin Alexa (opcional): tu Echo como satélite de voz local

Genesis trae las herramientas para convertir un Echo compatible en un satélite de voz de **Home Assistant** (proyecto abierto `echo-dot-assist`, MIT): le quitás Alexa/Amazon y le ponés tu asistente (Claude o ChatGPT) a través de tu Home Assistant, con los micrófonos y la palabra de activación del propio Echo.

- Abrí **«Preparar Echo (sin Alexa)»** en el grid de apps (o corré `sofia-echo-prep` en una terminal). La primera vez descarga el proyecto oficial y ejecuta su instalador guiado, que te va diciendo cuándo enchufar el cable.
- Necesitás: un Echo de los modelos compatibles (Dot 2.ª/3.ª, Echo 2.ª, Show 5/8, Input; el Dot 3 debe ser el modelo D9N29T con firmware 6574.1), **Home Assistant 2026.8 o posterior** corriendo en tu casa con un asistente de voz creado, y paciencia: el desbloqueo de cada modelo se hace a mano siguiendo su hilo (el instalador te lleva).
- **Aviso serio:** el desbloqueo borra el Echo y, si sale mal, puede dejarlo inservible. No lo configures con la app de Alexa ni lo conectes a tu wifi antes (si se actualiza, puede que ya no se pueda desbloquear). Leé la guía del proyecto antes de empezar.
- Genesis no incluye Home Assistant ni ninguna clave: tu asistente (Claude/ChatGPT) se configura en tu Home Assistant, con tu cuenta.

> Nota de roadmap: el explorador rápido **rustyfiles** todavía no tiene versión para Linux (su puerto está en desarrollo). Cuando upstream publique build para Linux, se integra como app de Archivos.
>
> Referencia (no instalada): la plantilla `Donohue/alexa` (2016) es un tutorial «Hello World» para crear skills propias de Alexa en AWS Lambda — sirve como ejemplo si algún día querés un skill tuyo en la nube de Amazon, pero no es un asistente para correr adentro de Genesis, y va contra la ruta local de este apartado (sin Amazon).

## 9d. Análisis SofIA: resumí, entrevistá y estudiá documentos

Abrí **«Análisis SofIA»** en el grid de apps (o corré `sofia-analisis`):
levanta un servidor local en `127.0.0.1:8787` y abre la página en el
navegador. Todo corre en tu máquina; el servidor solo reenvía tu pedido
a tu proveedor.

- **Tu clave, tu proveedor:** elegí DeepSeek, OpenAI o Personalizado
  (URL base y modelo editables) y pegá tu API key. La configuración se
  guarda solo en el navegador (localStorage); el servidor local no la
  guarda y la ISO no trae ninguna clave.
- **El documento:** podés pegar texto o cargar archivos de texto
  (`.txt`, `.md`, `.html`, `.json`, `.csv`) con el selector. Para un
  PDF, pegá su texto en el cuadro (la página no carga PDFs
  directamente).
- **Modos:** Resumen, Entrevista (Anfitrión, Invitado y Experto),
  Preguntas y respuestas, y Estudio (ideas clave + preguntas de
  repaso). Después podés hacer preguntas de seguimiento sobre el
  mismo documento.
- **Resultado:** tocá **Descargar .md** para guardar el análisis como
  archivo Markdown (`analisis-sofia.md`).

## 10. Límites honestos de v1

- **Android (Waydroid):** sin apps de Google ni Play Integrity
  (§9b); en el USB live las imágenes y apps no persisten al apagar.
  **Wine:** solo programas de Windows de 64 bits (§9); los de 32 bits no
  abren.
- **Sin Play Integrity:** las apps Android que exigen Play Integrity no
  están en v1 (y Waydroid tampoco).
- **Cuenta del asistente no persiste en live** (§2–§3).
- **OpenCode funciona con TU clave** (o con el modelo gratuito con red);
  la ISO no trae ninguna clave.
- **Gráficas NVIDIA:** soporte limitado en v1 (driver libre Nouveau);
  Intel/AMD con Mesa tienen mejor cobertura.
- **Persistencia parcial:** solo `/home`.
- Apps de iOS: **solo inspector + PWA web**, nunca ejecución nativa.

## 11. Problemas típicos

- **Pantalla negra tras GRUB:** esperá unos segundos (el logo tarda); si
  sigue, probá de nuevo y anotá qué ves en `docs/checklist-hardware.md`.
  En hardware real, una GPU dedicada caprichosa puede necesitar otro
  controlador (fuera de v1).
- **Sin WiFi:** probá cable de red; el resto del sistema anda igual sin red,
  salvo tiendas e IA gratuita.
- **El USB no arranca:** revisá menú UEFI correcto, Ventoy con la ISO en la
  raíz, y Secure Boot (§2).
- **Se perdió lo que instalé:** es el comportamiento live sin persistencia
  de paquetes (§3); dejá tus archivos en tu carpeta personal.
