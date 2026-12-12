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
  (hoy: 1.501.102.080 bytes, sha256
  `17f251511f8a7736fe91c7eb6def889eceeb567d1bce239b1eee0f42b5ff7d42`).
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

## 5. La IA de SofIA (panel)

Abrí el panel de IA con el botón **IA** del dock (o el icono SofIA del
escritorio). El flujo es siempre **proponer → revisar → aplicar**:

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

## 10. Límites honestos de v1

- **Waydroid: fase 2.** No viene en v1; no hay Android ejecutándose dentro.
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
