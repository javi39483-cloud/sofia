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
| "crea un tema océano oscuro con iconos redondos" | `run_helper make_wallpaper {dest: ~/.local/share/sofia/themes/<slug>/wallpaper.jpg, colors: ["#1FB6D8", "#14457E"]}` + `write_file` de `manifest.json` válido (esquema en «Crear un tema», abajo) en la misma carpeta. El tema aparece en la galería (Inicio → Temas / bienvenida) **en vista previa, sin aplicarse**; recién «Aplicar» lo fija, con snapshot previo |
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

## Crear un tema (multitemas, solo datos)

Un tema es un pack sin código: `~/.local/share/sofia/themes/<slug>/manifest.json` (obligatorio) + `wallpaper.jpg` opcional. Esquema estricto (lo valida `sofia_theme.py validate`): `id` slug `[a-z0-9-]`, `name_es`, `author`, `version` (textos), `wallpaper` (`"wallpaper.jpg"` o null), `accentSeed` `#RRGGBB` o null, `iconShape` (`squircle|circle|square`), `iconTint?` hex o null, `dockStyle` (`glass|solid|floating`), `widgetOpacity` 0..1, `shelfStops` (3 hex), `radiusScale` 0.8..1.2, `fontScale?` 0.9..1.15. El agente propone el pack por ops (`make_wallpaper` + `write_file` del manifest); la persona lo ve en vista previa en la galería y recién «Aplicar» lo consume (snapshot + `theme` en `shell.json` + wallpaper vía `plasma_apply wallpaperimage`). Importar/compartir: `sofia_theme.py import|export` (guarda zip-slip, allowlist sin ejecutables, topes 8 MB/25 MB). Integrados offline: los 6 de `/usr/share/sofia/themes/` (amanecer-sofia, oceano-profundo, bosque-sereno, noche-estrellada, caramelo, minimal-grafito).

## Reglas

- Rutas solo bajo la carpeta personal; nunca `/usr`, `/etc`, `kdeglobals`, `.ssh`, `.gnupg` ni `*.env`.
- `write_file` ≤ 32768 bytes por archivo.
- Cada propuesta se muestra como diff y el usuario confirma antes de aplicar; siempre hay snapshot y "Deshacer ultima accion".
