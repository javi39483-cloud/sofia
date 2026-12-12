# Sofia — Diseño

**Nombre del sistema (2026-12-09, pedido del usuario):** **Sofia** (by Gemini). Reemplaza el nombre provisional “Genesis” en arranque (GRUB/Plymouth), escritorio, “Acerca de” y documentación visible al usuario. El nombre de carpeta del proyecto (`E:\genesis`) se mantiene como interno por compatibilidad de builds en curso; el producto visible es Sofia.

- **Fecha:** 2026-12-08
- **Estado:** Aprobado por el usuario (Secciones 1–4 de la sesión de brainstorming)
- **Plataforma objetivo v1:** PC x86_64, arranque desde USB (UEFI), sin modificar Windows

## 1. Contexto y decisión clave

No existe todavía ningún proyecto Genesis en la carpeta del usuario. El pedido original —un sistema operativo multiplataforma instalable en cualquier dispositivo y arquitectura— se descompone en subproyectos porque mezcla varios sistemas independientes. Además:

- iOS y Windows son sistemas **cerrados** (código y licencias propietarias): no pueden copiarse ni mezclarse tal cual.
- **Ningún sistema se instala en “cualquier dispositivo”**: el iPhone está bloqueado por Apple, y cada teléfono o placa necesita su propio soporte de hardware (controladores).
- La vía viable es construir **Genesis** sobre una base libre (Linux), con una interfaz unificada inspirada en iOS, Android y Windows, y portarlo a otros aparatos por etapas.

### Descomposición en subproyectos

1. **Genesis v1 (este diseño):** sistema vivo por USB para PC x86_64, con persistencia.
2. Fase 2: instalador dual-boot junto a Windows, puerto ARM64 (Raspberry Pi 5 / Orange Pi 5), compatibilidad Android/Windows y Gestor de Drivers (ver 4.1).
3. Fase 3: *launcher* Genesis para Android (reutiliza la interfaz, no reemplaza Android).
4. Fases posteriores: otros dispositivos con soporte de hardware por placa.

## 2. Arquitectura y componentes

- **Base:** Debian 12 estable en imagen *live* x86_64 (UEFI) con partición de **persistencia** en el mismo USB. La persistencia v1 guarda el directorio `/home` del usuario (archivos y ajustes); no incluye persistencia de paquetes del sistema instalados.
- **Controladores:** el kernel Linux aporta soporte real de hardware de la PC (red/WiFi, sonido, video Mesa/OpenGL).
- **Ventanas:** KWin/Wayland (motor de ventanas de KDE sin el escritorio KDE por defecto), con shim y kernel firmados de Debian para convivir mejor con Secure Boot.
- **Genesis Shell (propio, Qt 6 / QML):**
  - Dock inferior estilo iOS: apps fijadas, indicadores de apps abiertas y acceso a todas las aplicaciones.
  - Menú Inicio estilo Windows: buscador de apps/archivos/ajustes, lista de aplicaciones y acciones de energía (suspender, reiniciar, apagar).
  - Widgets de escritorio estilo Android: hora, clima y fotos.
  - Panel rápido estilo Android: notificaciones y ajustes rápidos (WiFi, sonido, brillo, modo noche), accesible desde la zona del reloj.
  - Tema visual único “Genesis”, idioma español por defecto.
- **Apps básicas v1:** Archivos, Ajustes, Fotos, Reloj, Calculadora y Notas, propias y simples, más Firefox como navegador.

### Flujo de arranque

USB → GRUB (UEFI) → kernel Linux → sistema vivo + persistencia → KWin → Genesis Shell → escritorio.

### 2.1 Rendimiento gráfico adaptativo (bonito en equipo básico, mejor en equipo potente)

Principio: Genesis debe verse bien y fluir en un equipo básico, y escalar solo si el hardware lo permite. El nivel se detecta automáticamente al arrancar (RAM + GPU) y el usuario puede forzarlo en Ajustes → Apariencia → Rendimiento (Auto / Básica / Equilibrada / Alta).

- **Básica (mínimo v1: x86_64 UEFI, 2 GB RAM):** sin blur ni transparencias animadas, animaciones del shell reducidas, fondo estático, efectos de KWin desactivados, render por GPU si existe o software (llvmpipe) como garantía.
- **Equilibrada (4–8 GB RAM):** blur ligera, animaciones estándar.
- **Alta (8 GB+ y GPU dedicada):** efectos completos.
- **Siempre:** Wayland + KWin (compositor eficiente, sin X11), drivers Mesa libres, tope de 60 fps en el shell, nada de procesos residentes pesados. Objetivos medibles en la Task 11 del plan: arranque < 30 s y shell en reposo < 300 MB en VM de 2 GB. Por debajo del mínimo (2 GB) no se garantiza arranque.

### 2.2 Capa de inteligencia artificial: OpenCode como base principal

Genesis se construye y se opera con IA: **OpenCode** (el agente de código abierto con el que se está ejecutando este plan) es la base principal de la capa de IA, no un accesorio.

- **En el desarrollo:** todo el proyecto se construye con subagentes OpenCode por tarea (este flujo), y el instalador/CI de Genesis usa OpenCode para generar, probar y documentar.
- **Dentro de Genesis — IA en todo el sistema (2026-12-11, pedido del usuario):** la IA no es una app aparte: está **integrada en toda la Shell** para ayudar a optimizar el uso diario, con OpenCode como motor (skills/conectores/plugins del usuario):
  - **Organizar:** un comando/acción “Ordenar escritorio con IA” que agrupa/renombra accesos y carpetas automáticamente (con vista previa y confirmación antes de mover nada).
  - **Buscar:** búsqueda en lenguaje natural en archivos/documentos de toda la computadora desde el menú/buscador (“busca mi contrato de marzo”) — índice local, sin subir archivos a la nube.
  - **Resumir al pasar el ratón:** al posar el cursor sobre un documento, vista previa con resumen corto automático (extracción local; si requiere modelo en la nube, solo con la clave del usuario y aviso claro).
  - **Asistencia general:** Terminal IA en dock/menú para pedir tareas del sistema (“instala esto”, “¿por qué no hay sonido?”) **siempre con confirmación** para acciones destructivas o de red; diagnósticos del sistema explicados en criollo.
  - **Privacidad:** sin telemetría por defecto; modelos en la nube solo con la clave API que el usuario cargue; modo local/sin red limita la IA a comandos, búsqueda local y diagnóstico del sistema. Todo con permisos visibles (qué puede hacer la IA, registro de acciones).
- **Privacidad:** sin telemetría por defecto; los modelos en la nube solo funcionan con la clave API que el usuario cargue; modo local/sin red limita Genesis AI a comandos y diagnóstico del sistema.
- **Alcance honesto:** OpenCode es la capa de agente sobre Linux; no reemplaza kernel ni drivers. Al empaquetarla se fija versión y se verifica su suma de verificación (licencia abierta de OpenCode).

### 2.3 Enfoque visual: fusión nueva y elegante (Windows + iOS + Android)

Pedido del usuario (2026-12-09): el escritorio NO debe verse viejo ni apagado; debe sentirse nuevo, elegante y mejorado, fusionando lo mejor de los tres sistemas:

- **Windows (menú Inicio):** botón/menú Inicio con buscador de apps y accesos rápidos, panel inferior con reloj y bandeja, ventanas con esquinas suaves.
- **iOS (dock + iconos):** dock inferior translúcido tipo macOS/iOS con iconos grandes, redondeados y coloridos; iconos estilo iOS (pack propio Genesis, colores vivos, squircle) en escritorio y menú.
- **Android (widgets):** widgets de escritorio (hora, clima, fotos, reproductor) fáciles de ver de un vistazo; panel rápido de ajustes (WiFi, brillo, sonido) deslizable estilo Android.
- **Sistema visual único Genesis:** fondo animado/gradiente moderno (nunca negro plano), tipografía limpia, acentos de color vibrantes pero legibles, temas claro y oscuro, animaciones suaves a 60 fps (con nivel Básica que las reduce en equipo básico, §2.1). Nada de aspecto grisáceo de escritorio antiguo: iconos con color, sombras suaves y widgets vivos desde el primer arranque.
- **Entrada futurista (pedido 2026-12-09):** pantalla de bienvenida/arranque con gradiente vivo y piezas que se unen tipo rompecabezas (ligera, sin servicios pesados; Plymouth solo si no penaliza el arranque medido).
- **Interacción clásica:** doble clic para abrir carpetas/apps (no clic simple); todo lo básico en Ajustes: idioma/teclado (es por defecto, sin popups de error), red/WiFi, sonido, pantalla/brillo, usuarios, fecha/hora y zona horaria.
- **IA visible:** acceso destacado a Gemini/OpenCode como asistente del sistema (brillo/IA), siempre con confirmación para acciones delicadas (§2.2).
- **Marca Sofia y arranque tipo iOS (2026-12-09):** tras el menú GRUB, pantalla completa simple con fondo gradiente/color suave, logo Sofia centrado (formas geométricas propias + texto “Sofia”, libre de copyright: sin marcas de Apple/Google/Microsoft), spinner sutil y fundido al escritorio; sin volcado de consola (quiet splash + tema Plymouth Sofia ligero; en nivel Básica, logo estático). Misma marca consistente en GRUB, login SDDM (“Acerca de Sofia”: versión/build, “Sofia by Gemini” sobre Linux/Debian/KDE) y asistente de instalación. El splash nunca bloquea: ante cualquier fallo, fundido directo al login/escritorio.

- **Primer arranque:** asistente de bienvenida en español (idioma, usuario/contraseña locales que viven en el USB, WiFi opcional que se puede saltar).
- **Escritorio:** widgets de hora/clima y fotos; iconos de archivos a un lado; dock inferior con apps fijadas y abiertas; vista de ventanas (cuadrícula tipo Android) para cambiar entre ventanas.
- **Menú Inicio:** buscador de aplicaciones, archivos y ajustes; lista completa de apps; botones suspender/reiniciar/apagar.
- **Panel rápido:** notificaciones y ajustes rápidos (WiFi, sonido, brillo, modo noche).
- **Archivos:** Inicio, Documentos, Imágenes, Descargas y volúmenes USB.
- **Ajustes:** Red/WiFi, Pantalla y brillo, Sonido, Apariencia Genesis (acento/fondo), Cuentas locales y Acerca de Genesis (versión/build).
- **Fotos:** carpetas de imágenes de la persistencia y medios USB.

### Estados a cubrir

- **Sin conexión:** el widget de clima muestra “Sin conexión”; los ajustes rápidos siguen funcionando.
- **Carpetas vacías:** mensaje amable “Todavía no hay archivos…”, sin pantallas rotas.
- **USB sin persistencia o retirado:** aviso claro de modo de solo lectura / cambios no guardados.
- **Primera vez:** el asistente crea la cuenta en la persistencia antes de entrar al escritorio.

## 4. Alcance v1, exclusiones y ruta multiarquitectura

### Incluye v1

- USB vivo UEFI x86_64 con persistencia en el mismo USB; Windows queda intacto.
- Genesis Shell completa y apps básicas listadas arriba, más Firefox.
- Español por defecto.
- Creador de USB desde Windows (PowerShell) e imagen ISO.

### Excluye v1 (fases posteriores)

- Ejecutar programas de Windows, APK de Android o apps de iOS de forma nativa en la v1 (ver compatibilidad por fases en 4.1).
- Instalar junto a Windows (dual boot) o reemplazarlo.
- iPhone u otros teléfonos como sistema completo.
- Tienda propia, pagos o sincronización en la nube.
- Persistencia de paquetes del sistema (solo `/home`).

### 4.1 Compatibilidad de aplicaciones y drivers (por fases)

Requisito agregado en la revisión de esta spec: que Genesis permita usar aplicaciones de Windows, Android e iOS, drivers incluidos. Formulación viable y honesta:

**Requisito del usuario (2026-12-09): “instalar cualquier aplicación/programa/software de Windows, Android, iOS, etc., incluyendo web y apps de TV (LG/Samsung), para ser universal”. Formulación concreta y honesta de ese requisito:**

- **Linux (v1, ya en imagen):** apps `.deb` (Debian) + **Flatpak/Flathub** vía Discover, GNOME Software y Dolphin (inode/directory por defecto); Firefox/Chromium como navegador; PWA instalables desde el navegador.
- **Windows (Fase 2, implementar):** runtime **Wine/Proton** (PlayOnLinux/Bottles) para abrir `.exe`/`.msi` con doble clic. **Concreto:** “muchas apps Windows sí; las que dependen de drivers de kernel de Windows, anti-cheat o servicios del sistema, no — ningún sistema Linux puede ejecutarlas”.
- **Android (Fase 2, implementar):** subsistema **Waydroid** (“Espacio Android Genesis”) para instalar/abrir `.apk`. **Concreto:** sin Google Play con licencia oficial; apps solo-ARM en PC x86_64 pueden fallar/ir lentas; DRM/servicios de Google pueden no funcionar. Tienda libre equivalente cuando aplique: F-Droid (dentro de Waydroid).
- **iOS (sin cambio, límite físico/legal):** las `.ipa` **no se ejecutan** en Genesis (Mach-O firmado/cifrado por Apple + frameworks propietarios; romper la firma es ilícito y aun así faltaría todo iOS). Alternativa Genesis: **web/PWA** del mismo servicio, equivalente Android/Linux, o reimplementación. El inspector `compat/ios/ios_compat.py` ya dictamina esto por app.
- **TV LG/Samsung (concreto):** sus sistemas cerrados (webOS/Tizen) no se emulan; Genesis sí reproduce su **contenido**: Kodi (IPTV/add-ons legales), navegador y PWA de los servicios oficiales (YouTube, Netflix, Prime Video, Disney+, etc. según disponibilidad web del proveedor).
- **Universal, en una frase honesta:** Genesis instala y corre todo lo ejecutable en un Linux moderno (nativo, Windows vía Wine, Android vía Waydroid, web/PWA y streaming de TV); lo firm only-Apple y lo atado a drivers/servicios propietarios queda fuera por límite técnico/legal, no por falta de implementación.

**Seguridades Google/Microsoft (requisito 2026-12-09, implementación legítima):** Genesis NO falsifica firmas ni suplantaciones (spoofing de Play Integrity/firma de código = falsificación de identidad de terceros, fuera de alcance). Lo implementable y legítimo es:
- **Google (Android/Web):** servicios Google reales dentro del Espacio Android (Waydroid con componentes GApps cuando el usuario los aporta lícitamente) para que Play Integrity/Play Protect evalúe el entorno real; en web, WebAuthn/passkeys y OAuth del navegador Firefox/Chromium con perfiles reales. Genesis nunca parcha ni simula veredictos de integridad.
- **Microsoft (Windows/Web):** EXE firmados se ejecutan vía Wine/Proton respetando su firma Authenticode (no se re-firma ni se omite); Secure Boot/TPM del host (UEFI) se respeta en el arranque vivo (shim/kernel firmados Debian) y **no** se desactiva por defecto; servicios Microsoft (cuenta, Office web, OneDrive) vía navegador/PWA con sesión real del usuario.
- **Genesis propio:** actualizaciones y paquetes `.deb` firmados en el repo Genesis (clave pública verificable), `fs-verity`/hashes en el instalador USB, y permisos por app (Flatpak sandbox/Waydroid) — la seguridad **de Genesis** se construye, no se falsifica la de terceros.

- **Linux (v1, camino principal):** apps nativas `.deb` y Flatpak, instalables desde Archivos y una Tienda Genesis (catálogo por defecto Flathub/Debian).
- **Android (Fase 2):** subsistema **Waydroid** integrado como “Espacio Android Genesis” para instalar APK y abrirlos desde Archivos. Límites: no incluye Google Play con licencia oficial; las apps solo-ARM en PC x86_64 pueden fallar o ir lentas; apps con DRM o dependientes de servicios de Google pueden no funcionar.
- **Windows (Fase 2):** runtime **Wine/Proton** preinstalado; abrir un `.exe`/`.msi` lo ejecuta con ese runtime. Límites: **no garantiza cualquier app** — fallan las que dependen de drivers de Windows, anti-cheat, servicios del sistema o instaladores con drivers de kernel.
- **iOS:** **no es posible ejecutar apps `.ipa`** (firmadas/cifradas por Apple y atadas a sus frameworks; no existe emulador legítimo). Genesis sí permite instalar sitios web como apps web (PWA/accesos con icono propio).
- **Drivers (Fase 2, “Gestor de Drivers Genesis”):** detecta el hardware (PCI/USB) e instala automáticamente los drivers y firmware **de Linux**: red/WiFi, video (Mesa y NVIDIA privativo vía DKMS), sonido, Bluetooth e impresoras/escáner genéricos (CUPS/SANE). Los drivers `.exe` de Windows **no** se ejecutan en un kernel Linux. Si un dispositivo no tiene driver Linux, el gestor lo marca como “Sin soporte Linux” y muestra una guía, sin inventar compatibilidad.
- **Seguridad:** toda app o driver fuera del catálogo por defecto mostrará un aviso de fuente desconocida antes de instalar.

### Ruta multiarquitectura (honesta)

- **Ahora:** x86_64 (PC).
- **Fase 2:** ARM64 en placas tipo Raspberry Pi 5 / Orange Pi 5 con la misma base Debian; cada placa necesita su paquete de soporte (kernel, árbol de dispositivos y drivers).
- **Fase 3:** launcher Genesis sobre Android, reutilizando la interfaz QML.
- El instalador debe detectar la arquitectura y mostrar un mensaje claro cuando un aparato todavía no sea compatible, en lugar de fallar a medias.

## 5. Construcción y pruebas

### Estructura del proyecto (en esta PC)

```
genesis/
  shell/               Genesis Shell (Qt/QML)
  apps/                Apps básicas Genesis
  config/              Tema Genesis y configuración KWin
  build/               Configuración live-build de Debian
  installer-windows/   Creador de USB para Windows (PowerShell)
  docs/                Guías del usuario
```

### Construcción

- La imagen se genera dentro de **WSL2 (Debian)** en esta misma PC con `live-build`, y produce la ISO más el USB con persistencia.
- Orden de construcción: 1) arranque vivo mínimo, 2) Genesis Shell sobre KWin, 3) apps básicas, 4) persistencia y creador de USB, 5) pulido de tema e idioma.

### Pruebas

1. **Máquina virtual** (QEMU/VirtualBox): arranque UEFI, persistencia entre reinicios.
2. **PC real desde USB:** sin escribir en el disco interno de Windows.
3. **Lista de hardware:** WiFi, sonido, pantalla/brillo, mouse y teclado.
4. **Pruebas de fallo:** arranque sin persistencia (aviso de solo lectura) y sin internet (widgets en estado vacío).

## 6. Criterios de éxito v1

- [ ] Arranca en esta PC desde USB sin tocar Windows.
- [ ] Los cambios (archivos/ajustes) sobreviventes persisten tras reiniciar desde el USB.
- [ ] Escritorio Genesis usable: dock, menú Inicio con búsqueda, widgets, panel rápido y cambio de ventanas.
- [ ] Apps básicas abren y funcionan: Archivos, Ajustes, Fotos, Reloj, Calculadora, Notas y Firefox.
- [ ] WiFi, sonido y brillo funcionan en el hardware real probado.
- [ ] Al apagar Genesis y encender normal, Windows arranca intacto.

## 7. Riesgos y limitaciones conocidas

- **Secure Boot:** se usan shim/kernel firmados de Debian; aun así puede requerir desactivar Secure Boot en algunos equipos.
- **Gráficas NVIDIA:** soporte limitado en v1 (driver libre Nouveau); Intel/AMD con Mesa tienen mejor cobertura.
- **Persistencia parcial:** solo se guarda `/home`; los programas del sistema no persisten en v1.
- **Drivers por dispositivo:** cada modelo de PC/placa exige su propio soporte; “cualquier arquitectura” es una ruta por etapas, no una promesa instantánea.
- **Dispositivos bloqueados:** iPhone no puede instalar sistemas alternativos por diseño de Apple.
- **Compatibilidad parcial:** Wine y Waydroid ejecutan muchas apps, pero no todas; lo que depende de drivers de Windows a nivel kernel (p. ej. anti-cheat) nunca correrá en Linux. Las apps de iOS no se ejecutan en Genesis (solo PWA/accesos web). Ver 4.1.

## 8. Próximo paso

El usuario revisa esta especificación. Si la aprueba, se crea el plan de implementación detallado (skill `writing-plans`) y recién entonces comienza la construcción.
