# Presencia de la IA en SofIA — en todas partes (Task 12, diseño del usuario)

> Regla de nombre (2026-12-12, pedido del usuario): **SofIA ya contiene las siglas IA**; nunca escribir "SofIA IA" (redundante). Correcto: "SofIA" a secas, "Asistente SofIA", "Preguntar a SofIA", "IA de SofIA".

Fecha: 2026-12-11 · Estado: concepto aprobado por el usuario, implementación en Task 12 (tras cerrar Tasks 9+10).

## Idea central (palabras del usuario)
- "La idea es que tengas un cuerpo mas grande OpenCode con un SO que se vaya adaptando a ti; por eso quiero que SofIA sea tu impulso."
- "Que tengas un espacio en cada carpeta, programa y en el escritorio en el cual podamos interactuar contigo."

Interpretación de diseño: **SofIA es el cuerpo** (escritorio, Shell, carpetas, apps); **OpenCode es la mente/constructor residente** que lo adapta y lo hace crecer; **el usuario manda** (confirma todo cambio). No es un chatbot aparte: es una presencia interactiva en cada superficie del sistema.

## Superficies de interacción (las 3 pedidas)

### 1. Escritorio
- Widget/panel residente "SofIA" en la Shell (avatar/logo + chat + acciones rápidas).
- Conoce el contexto del escritorio: iconos, fondo, widgets, hora.
- Acciones rápidas contextuales: organizar descargas/escritorio (con confirmación), cambiar fondo/tema, crear acceso/app.

### 2. Cada carpeta (Dolphin)
- Menú contextual de carpeta/archivo: **"SofIA ▸"** con acciones según el elemento:
  - Carpeta: resumir contenido, organizar aquí, buscar por lenguaje natural ("encuentra la factura de luz"), cambiar icono/color, crear app/acceso desde aquí.
  - Archivo: resumir (hover/selección), abrir con…, mover/renombrar propuesto, crear acceso PWA/app.
- Mecanismo v1 (verificable en spike): servicemenus KIO de usuario (`~/.local/share/kio/servicemenus/`) que invocan al puente de SofIA (sofia-launch) con la ruta como argv seguro; el agente trabaja con `cwd` = esa carpeta.
- Seguridad: el agente solo propone (ops JSON); mover/renombrar requiere confirmación con diff; snapshot previo.

### 3. Cada programa
- **Apps propias de SofIA** (Notas, Calculadora, Reloj, futuras creadas): botón/panel lateral "IA de SofIA" con contexto de la app: p. ej. en Notas resumir/reescribir el texto; en Calculadora explicar el error.
- **Apps del sistema** (LibreOffice, Firefox…): no se inyecta código en ellas; presencia vía atajo global (p. ej. `Meta+IA`/panel) que abre el asistente con contexto del sitio (carpeta actual si viene de Dolphin, selección/portapapeles si el usuario lo adjunta).
- Fase 2: voz (micrófono → texto) y lectura de ventana activa vía KWin más profunda, solo con permiso explícito.

## Bucles de auto-construcción (investigación 2026-12-11, ya cerrada)
- Personalizar: carpeta verde (`.directory` + `kwriteconfig5`), escritorio oscuro/minimalista (`plasma-apply-colorscheme/desktoptheme`), dock y fondo vía `~/.config/sofia/shell.json` + `plasma-apply-wallpaperimage`.
- Crear: app QML de 1 archivo desde plantilla SDK `/usr/share/sofia/sdk/` + `.desktop` de usuario + icono; PWA vía `pwa_gen.py`; carpeta de accesos. El lanzador ya fusiona `~/.local/share/applications` en runtime.
- Crecer: skills en `~/.config/opencode/skills/`; exportar/importar apps, skills y temas como zip con vista previa y snapshot.
- Seguridad (cadena obligatoria): propuesta ops JSON → diff → confirmación → snapshot en `~/.local/share/sofia/snapshots/` → aplicar vía puente → deshacer. Agente sin escritura ni shell directas; negó `.ssh/.gnupg/*.env`; `/usr` y `/etc` intocables. Sin clave API/red: degrada a lo local ya shipped (resumen primeras líneas + búsqueda local).

## Spike previo a implementar (WSL, sin hornear)
Sintaxis `--help` de `plasma-apply-wallpaperimage/colorscheme`; `kreadconfig5` y borrado de claves; `Icon=<ruta absoluta>` en `.directory` y refresco en Dolphin; que `external_directory: deny` no bloquee skills/instrucciones del sistema; refresco del modelo de apps en la Shell al crear app de usuario.

## Tu ecosistema OpenCode viaja a SofIA (pedido del usuario, 2026-12-11)
"Que lleves todos los códigos, MCP, skills y habilidades que yo vaya colocando en mi OpenCode."

### Qué viaja (paquete "Pack IA de SofIA" que el usuario genera desde SU OpenCode)
- **Skills**: carpetas `SKILL.md` (de `~/.config/opencode/skills/`, `~/.claude/skills/`, `~/.agents/skills/` según origen) → destino `~/.config/opencode/skills/` en SofIA (persisten en el USB con la persistencia /home).
- **Agentes/comandos propios**: definiciones de agentes y comandos del `opencode.json` del usuario → se fusionan en la config de USUARIO de SofIA (`~/.config/opencode/`), nunca pisando la policy de sistema `/etc/opencode/` (los agentes `sofia-*` siguen sin shell/edición directa).
- **MCP servers**: las DEFINICIONES (comando local o URL remota, variables) se importan fusionadas; cada servidor nuevo queda en permiso "ask" hasta que el usuario lo autoriza por servidor. Advertencias honestas: un MCP con binario/ruta de Windows no corre en Linux → se importa solo si su comando es portable (`npx`/`uvx`/binario Linux) o remoto (URL); el importador marca lo no portable en vez de romper en silencio.
- **Plugins**: NO viajan activos. Un plugin es código que se ejecuta; por defecto quedan denegados (`plugin.use: deny` en la policy ya diseñada) y solo se activan si el usuario los autoriza expresamente tras ver el aviso. El pack los lista como "disponibles para activar".

### Qué NO viaja (seguridad)
- **Claves y secretos**: ningún API key, token ni `.env` sale del OpenCode del usuario hacia el pack (el importador los redacta/bloquea y avisa). En SofIA, el usuario pone SU clave una vez en su agente residente.
- Nada se instala en el sistema: todo va al espacio de usuario (`~/.config/opencode/`), con snapshot previo e importador que muestra diff (qué skills/MCPs nuevos entrarían) antes de confirmar.

### Herramientas a crear en Task 12
1. **Exportador en el host del usuario** (en el repo, `installer-windows/`): lee su config de OpenCode y genera `sofia-ia-pack.zip` + `manifest.json` (lista de skills/agentes/MCPs/plugins incluidos, con secretos redactados). Nunca incluye claves.
2. **Importador en SofIA** (Shell/Dolphin, "IA de SofIA → Importar mi pack"): valida el zip (anti zip-slip), muestra el diff, snapshot, fusiona skills/agentes/MCPs, marca no-portables, deja plugins en "por activar".
3. **Crecimiento continuo**: lo que el usuario agregue mañana a SU OpenCode se re-exporta y re-importa igual; lo que cree dentro de SofIA persiste en su USB y también se puede re-exportar como pack para llevarlo a otro OpenCode (ida y vuelta).

## Código abierto, apoyo mutuo y red gratuita de distribución (pedido del usuario, 2026-12-11)
"Al ser de código abierto y de apoyo mutuo, lo que los demás quieran compartir compártelo en alguna red gratuita… para que los demás puedan conseguirlo… formar líneas de código que permitan instalar."

### Principios
- **Código abierto**: SofIA se publica con licencia libre compatible con su base Debian (los componentes del sistema conservan sus licencias; plantillas SDK, skills y packs de la comunidad se recomiendan bajo licencias libres permissive/atribución). Todo el formato de pack (`.sofiaapp.zip`, `manifest.json`, catálogo `index.json`) es una **especificación abierta** documentada: cualquiera puede crear, compartir e instalar sin permiso de nadie.
- **Apoyo mutuo**: quien comparte recibe mejoras; el catálogo acepta aportes de cualquier persona (apps, skills, temas, recetas de instalación), con revisión visible (README del pack, diff antes de instalar, snapshot + deshacer ya diseñados).

### Red gratuita propuesta (costo $0)
1. **Repositorio público (GitHub o GitLab)** — código fuente completo, issues/discussions para apoyo mutuo, `CONTRIBUTING.md`, y **Releases** con el ISO de SofIA (1,38 GB, dentro del límite por archivo) + SHA256 firmado. Espejo adicional en **Internet Archive** (archive.org) para descarga libre permanente si un mirror cae.
2. **Catálogo comunitario estático (GitHub Pages)** — una página/`index.json` en el repo con los packs compartidos por la comunidad (nombre, autor, descripción, hash SHA256, URL de descarga). SofIA lo lee sin cuenta ni telemetría.
3. **Líneas de instalación ("fuentes") dentro de SofIA** — en *IA de SofIA → Tienda de la comunidad*, el usuario agrega líneas/fuentes con la dirección de un catálogo (oficial o de cualquier persona que publique el suyo). Desde ahí: explorar → ver diff/hash → instalar (snapshot + confirmar) → desinstalar. Sin fuentes = cero red, cero rastreo.
4. **Línea para Debian/Ubuntu (repo firmado)** — cuando existan paquetes `.deb` de SofIA: una sola línea estilo APT con clave firmada (`deb [signed-by=/etc/apt/keyrings/sofia.asc] https://… bookworm main`) que permite instalar/actualizar piezas de SofIA en cualquier Debian. El esqueleto de repo firmado ya existe en `E:\genesis\security\` (pendiente de publicar).
5. **Promoción gratuita** — kit listo: README con capturas, video demo corto, página del proyecto, anuncios en comunidades Linux/Debian (foros, r/linux, grupos), y etiqueta de release `sofia-v1.0.0`. Promocionar con honestidad (qué es, qué no es: sin Play Integrity ni trucos, IA con clave del usuario).

### Confianza (sin trampas)
- Catálogo oficial: packs con hash y firma del repo; la comunidad ve el autor y el origen.
- Catálogos de terceros: SofIA avisa "fuente no oficial", muestra cada archivo del pack antes de instalar, y los plugins (código ejecutable) siguen apagados hasta autorización expresa.
- Nadie necesita cuenta, pago ni registro para usar SofIA ni para compartir un pack.

### Bloqueo conocido
La publicación del repo público espera el **correo/identidad de git del usuario** (no inventarla). Al tenerla: primer commit + repo + Releases + página de catálogo en un solo paso, etiquetado `sofia-v1.0.0` tras la Task 11.

## Imitar tareas enseñadas por el usuario (pedido 2026-12-12)
"La habilidad de imitar una tarea que yo le asigne": el usuario enseña haciendo una vez, SofIA lo convierte en habilidad reutilizable y la imita donde se le pida.

- **Enseñar (v1 determinista, sin grabar teclas)**: botón "Enseñarle una tarea" captura el estado base de las carpetas permitidas; el usuario hace la tarea (en Dolphin o con una corrida asistida); al terminar, SofIA calcula el diff (creado/borrado/movido/modificado), lo generaliza con placeholders (`{{CARPETA}}`, `{{HOME}}`) y crea una skill en `~/.config/opencode/skills/ensenada-<slug>/` (+ `receta.json` de operaciones). El usuario ve la habilidad antes de guardarla/con nombre propio ("organiza facturas").
- **Imitar**: "Imita '<habilidad>' en <carpeta>" instancia la receta con el nuevo contexto y pasa por el mismo circuito de siempre: validar → diff → confirmar → snapshot → aplicar → deshacer. Nunca ejecuta sola.
- **Crece**: cada tarea enseñada queda como habilidad del usuario (persiste en el USB, exportable en su Pack IA). Fase 2: refinado por el agente del texto de la habilidad, grabación guiada paso a paso, imitaciones en cadena.

## Orden
Tasks 9+10 (persistencia + puente iOS) → spike Task 12 → implementación Task 12 → Task 8 (apps finales) → Task 11 (prueba VM + USB real, tag `sofia-v1.0.0`).
