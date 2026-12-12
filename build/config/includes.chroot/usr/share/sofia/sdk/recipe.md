# Sofia SDK · Recetas pedido → ops JSON (Task 12)

El agente residente devuelve SOLO ops JSON (ver la skill
`/etc/opencode/skills/sofia-build-app/SKILL.md`). El motor
`/usr/share/sofia/tools/sofia_ops.py` valida, snapshot y aplica.
Nunca pidas shell ni escribas archivos directo: devuelve ops.

## Tabla pedido → ops

| Pedido del usuario | Ops a devolver |
|---|---|
| "pon la carpeta Descargas en verde" | `run_helper make_icon {dest: ~/.local/share/sofia/icons/folder-verde-<carpeta>.png, color: "verde", letter: <inicial>}` + `kwriteconfig {file: <carpeta>/.directory, group: "Desktop Entry", key: "Icon", value: <dest>}` |
| "escritorio oscuro" | `plasma_apply {tool: "colorscheme", arg: "BreezeDark"}` (+ opcional `desktoptheme` si pide otro tema) |
| "fondo atardecer" | `run_helper make_wallpaper {dest: ~/.local/share/sofia/wallpapers/atardecer.png, colors: ["#FF8C42", "#7A3FF2"]}` + `plasma_apply {tool: "wallpaperimage", arg: <dest>}` |
| "mueve el dock abajo / cambia el dock" | `sofia_config {patch: {"dock": {"position": "bottom"}}}` (fusiona `~/.config/sofia/shell.json`) |
| "crea una app de gastos" | `write_file` en `~/.local/share/sofia/apps/<app>.qml` (copia de `app-template.qml` con título/contenido nuevos, ≤32768 bytes) + icono `make_icon` + `write_file` del `.desktop` en `~/.local/share/applications/sofia-<app>.desktop` (`Exec=/usr/bin/sofia-shell <qml>`, `Icon=<png>`) |
| "hazme acceso a YouTube" | `run_helper pwa_gen {name, url}` |
| "crea carpeta X" | `mkdir {path: ~/Documentos/X}` |

## Crear una app a mano (sin agente)

1. Copia `app-template.qml` a `~/.local/share/sofia/apps/<app>.qml` y personaliza título/contenido.
2. Genera un icono con `make_icon` (o reutiliza uno de `/usr/share/icons/hicolor/48x48/apps/`).
3. Crea `~/.local/share/applications/sofia-<app>.desktop`:

```
[Desktop Entry]
Type=Application
Version=1.0
Name=<app>
Exec=/usr/bin/sofia-shell /home/<usuario>/.local/share/sofia/apps/<app>.qml
Icon=<ruta-al-icono>
Categories=Utility;
Terminal=false
```

La Shell fusiona `~/.local/share/applications` en runtime: aparece en el buscador sin reiniciar.

## Enseñar una tarea e imitarla (determinista, sin agente)

En el panel de SofIA: **Empezar a enseñar** captura el estado de las carpetas permitidas; hacés la tarea una vez (Dolphin/apps); **Terminar y crear habilidad** calcula el diff y lo generaliza (`{{CARPETA}}`, `{{HOME}}`) a una skill de usuario `~/.config/opencode/skills/ensenada-<slug>/` + `receta.json` (la ves antes de guardar). **Imitar** instancia la receta en la carpeta elegida y pasa por validar → diff → confirmar → snapshot → aplicar → deshacer. Nunca se aplica sola. La generalización es determinista en `sofia_ops.py`; el agente no interviene en v1.

## Reglas

- Rutas solo bajo la carpeta personal; nunca `/usr`, `/etc`, `kdeglobals`, `.ssh`, `.gnupg` ni `*.env`.
- `write_file` ≤ 32768 bytes por archivo.
- Cada propuesta se muestra como diff y el usuario confirma antes de aplicar; siempre hay snapshot y "Deshacer ultima accion".
