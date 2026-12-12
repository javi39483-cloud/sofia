# Sofia Shell (Task 5 foundation)

Own Qt5/QML launcher window shipped in the image. It coexists with the
proven Plasma 5.27 desktop: no autostart, no panel/Kickoff replacement.

- Launch: Kickoff / applications menu entry "Sofia Shell"
  (`/usr/share/applications/sofia-shell.desktop`, Exec=/usr/bin/sofia-shell).
  There is NO global shortcut: the Meta+S skel entry was removed in
  Task 6/7 because khotkeys is absent from the image (the binding
  silently did nothing in every Task 5 boot). The menu entry is the
  invocation path.
- Autostart: NONE by default. `/etc/sofia/shell-enabled` is the opt-in
  flag file reserved for a future autostart design; it is absent in
  this image and nothing reads it yet, so boot reaches the normal
  desktop untouched (verified: task5-desktop.png).
- Model: reads `/usr/share/sofia/apps.json` (Task 4 generator, 27 apps
  in the Task 4 image; this entry adds sofia-shell itself).
  Search filters by id/name/name_es; Enter or click launches through
  the bridge: `sofia-launch <id>` argv array, no shell.
- Quick panel toggles shipped (each one proven in the VM):
  Sonido (`pactl set-sink-mute @DEFAULT_SINK@ toggle`, read back with
  `pactl get-sink-mute`; accepts es "Mute: si/no" and en yes/no) and
  WiFi (`nmcli radio wifi on|off`, read back with `nmcli radio wifi`;
  `nmcli radio wifi toggle` is invalid in bookworm NM).
  Omitted honestly: brightness (no brightnessctl in image, no
  /sys/class/backlight device in the VM), night mode (no verified
  mechanism), notifications (no verifiable source wired this round).
- Widgets host in-shell: local clock/date (Spanish names hardcoded)
  plus the media line "Sin reproduccion - Abre Spotify o YouTube",
  the same text source as the desktop media tile
  (org.kde.plasma.mediacontroller CompactRepresentation). The desktop
  tile itself is not duplicated or replaced.
- Host binary: `main.cpp` in this directory, compiled by hook
  0997-sofia-shell.hook.chroot inside the bookworm chroot with
  build-time g++/qtbase5-dev/qtdeclarative5-dev, which are purged in
  the same hook. Runtime deps are the Qt5 libraries Plasma already
  ships (libQt5Qml 5.15.8). No Qt6.
- Keyboard: arrows move in the grid, Enter opens the highlighted app,
  Esc closes the shell back to the desktop. Focus rings: search border
  turns Sofia blue when focused, current grid tile gets a 2px border.
- Local file search: the search box also routes file-like queries
  (Spanish intent phrases, zero app matches, or the "Solo archivos"
  chip) to a real `find` scan of the home directory via
  bridge.startFileSearch (async QProcess, JSON via the
  fileSearchFinished signal, 3.5s timeout kill, hidden top-level
  trees pruned with a `-prune` expression, glob metacharacters in
  the query escaped), shown under an "Archivos" heading. File rows
  open via bridge.openLocalFile (QUrl::fromLocalFile in the host, so
  spaces/'#' in paths are safe); their "Resumen" button shows the
  first lines of text files labelled "Resumen automático local"
  (extractive, not generative AI) and refuses files over 1 MiB
  (bridge.fileSize checked before any read).
- "Ordenar escritorio con IA": opens a confirm dialog, then launches
  sofia-organize-desktop (local deterministic grouping of ~/Desktop
  launchers into category folders). Honestly rule-based today; real
  OpenCode organisation/summarisation arrives in Task 12. The
  "IA · Gemini (web)" button launches the existing sofia-gemini web app.
- About ("Acerca de" segment): SofIA-branded page with large tile-S
  logo, SofIA wordmark, "sistema operativo", PRETTY_NAME/VERSION_ID read
  live from /etc/os-release, "Base Linux/Debian · KDE Plasma" and
  "Creado por Marlon Xavier Castro". Header is a Sofia blue->violet
  gradient band with a white tile-S logo; toggle buttons lighten on
  hover. (Polish verified in VM 2026-12-11 via /tmp QML on the Task 5
  ISO binary; tree ready for the next authorized ISO rebuild.)
