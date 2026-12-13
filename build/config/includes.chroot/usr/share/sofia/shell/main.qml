import QtQuick 2.15
import QtQuick.Window 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

// Sofia Shell (Task 5 foundation): own Qt5/QML launcher window.
// Reads /usr/share/sofia/apps.json (Task 4 model), launches through the
// bridge (`sofia-launch <id>` argv, no shell). Desktop/Kickoff/panel are
// untouched: this window only appears when invoked (Kickoff /
// applications menu entry "Sofia Shell"), Esc / close button exits it
// back to the desktop. (Meta+S was removed in Task 6/7: khotkeys is
// absent from the image, so the binding silently did nothing.)
Window {
    id: root
    visible: true
    width: 920
    height: 740
    x: Screen.width / 2 - width / 2
    y: Screen.height / 2 - height / 2
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    title: "SofIA"

    property var allApps: []
    property var filtered: []
    property string page: "apps"
    property string clockText: "--:--"
    property string dateText: ""
    property string prettyName: "SofIA"
    property string versionLine: ""
    property bool filesOnly: false
    property bool filesActive: false
    property var fileResults: []
    property bool summaryVisible: false
    property string summaryTitle: ""
    property string summaryBody: ""
    property bool organizeConfirmVisible: false
    // ---- SofIA (Task 12) ----
    property string iaStatusText: "Comprobando OpenCode residente…"
    property bool iaBusy: false
    property string iaOpsJson: ""
    property string iaDiffText: ""
    property string iaResultText: ""
    property string iaPackText: ""
    property bool iaPackPlanShown: false
    property string iaPackPlannedPath: ""
    property string iaTeachText: "Flujo: Empezar a enseñar, hacé la tarea una vez, Terminar y crear habilidad. Nada se guarda sin tu Guardar."
    property bool iaTeachPending: false
    // ---- tvOS shell integration (2026-12-12) ----
    property var shelfApps: []
    property string focusZone: "search"
    property bool tvMode: false
    property string perfTier: "balanced"
    property color glowTint: "#388CF8"
    property real glowX: 0
    property real glowY: 0
    property string focusReadoutText: ""
    // ---- Escritorio + Ejecución (build2) ----
    property string deskIconSize: "mediano"
    property string deskSort: "nombre"
    property var deskEntries: []
    property var deskDirPaths: ({})
    property string deskWallpaperPath: "/usr/share/wallpapers/sofia/contents/images/1920x1080.png"
    property string deskStatusText: ""
    property int deskBarIndex: 0
    property bool deskMenuVisible: false
    property string deskMenuKind: ""
    property int deskMenuX: 0
    property int deskMenuY: 0
    property var deskMenuEntry: null
    property string deskSubMenu: ""
    property var deskMenuItemsList: []
    property bool deskDialogVisible: false
    property string deskDialogMode: ""
    property string deskDialogTitle: ""
    property string deskDialogBody: ""
    property string deskDialogPrimaryText: "Crear"
    property string deskDialogTargetPath: ""
    property var runningWindows: []
    property string homeStorageText: "Sin datos de disco"
    property real homeStorageRatio: 0
    property bool tvHomePref: true

    readonly property color sofiaBlue: "#388CF8"
    readonly property color sofiaViolet: "#7A3FF2"
    readonly property color inkText: "#FFFFFF"
    readonly property color subText: "#B8C2D9"
    readonly property color faintText: "#8FA0BE"
    readonly property color cardColor: "#1F2739"
    readonly property color cardBorder: "#2B364E"
    readonly property color focusRing: "#6AA6FF"
    readonly property color focusedCard: "#2A3B66"
    readonly property color sofiaPink: "#FF5F9E"
    readonly property bool tierBasic: perfTier === "basic"
    readonly property bool tierHigh: perfTier === "high"

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    function refreshClock() {
        var dias = ["domingo", "lunes", "martes", "mi\u00e9rcoles", "jueves", "viernes", "s\u00e1bado"];
        var meses = ["enero", "febrero", "marzo", "abril", "mayo", "junio",
                     "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"];
        var d = new Date();
        clockText = pad2(d.getHours()) + ":" + pad2(d.getMinutes());
        dateText = dias[d.getDay()] + " " + d.getDate() + " de " + meses[d.getMonth()];
    }

    Timer {
        interval: 1000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.refreshClock()
    }

    function displayName(a) {
        return (a.name_es && a.name_es !== "") ? a.name_es : a.name;
    }

    function applyFilter() {
        var q = topBar.searchField.text.toLowerCase();
        var out = [];
        for (var i = 0; i < allApps.length; i++) {
            var a = allApps[i];
            var hay = (a.id + " " + a.name + " " + (a.name_es ? a.name_es : "")).toLowerCase();
            if (q === "" || hay.indexOf(q) >= 0) out.push(a);
        }
        filtered = out;
        grid.currentIndex = out.length > 0 ? 0 : -1;
        if (topBar.searchField.activeFocus) focusZone = "search";
        updateFocusReadout();
    }

    function launchCurrent() {
        if (filtered.length === 0 || grid.currentIndex < 0) return;
        var a = filtered[Math.min(grid.currentIndex, filtered.length - 1)];
        bridge.launchApp(a.id);
        Qt.quit();
    }

    // ---- tvOS focus road: search (TopBar) -> shelf -> grid ----
    // One explicit road driven by roadItem Keys (and by the search
    // field Down key). GridView/ListView keep currentIndex in sync;
    // mouse hover sets the same zone+index, so pointer and keys
    // never disagree. Focus is visible at all times: search border,
    // or the focused card scale+ring+bold label.
    function shelfVisible() {
        return page === "apps" && !filesOnly && shelfApps.length > 0 &&
               topBar.searchField.text.trim() === "";
    }

    function gridCols() {
        return Math.max(1, Math.floor(grid.width / Math.max(1, grid.cellWidth)));
    }

    function accentFor(a) {
        if (!a) return "#388CF8";
        if (a.aGlow) return a.aGlow;
        var id = (a.id ? a.id : "").toLowerCase();
        if (id.indexOf("calculadora") >= 0) return "#388CF8";
        if (id.indexOf("notas") >= 0) return "#7A3FF2";
        if (id.indexOf("reloj") >= 0) return "#FF5F9E";
        if (id.indexOf("archivos") >= 0) return "#388CF8";
        if (id.indexOf("ajustes") >= 0) return "#7A3FF2";
        if (id.indexOf("fotos") >= 0) return "#FF5F9E";
        var n = displayName(a).toLowerCase();
        if (n.indexOf("calcul") >= 0) return "#388CF8";
        if (n.indexOf("nota") >= 0) return "#7A3FF2";
        if (n.indexOf("reloj") >= 0) return "#FF5F9E";
        if (n.indexOf("archivo") >= 0) return "#388CF8";
        if (n.indexOf("ajuste") >= 0) return "#7A3FF2";
        if (n.indexOf("foto") >= 0) return "#FF5F9E";
        return "#388CF8";
    }

    function updateFocusReadout() {
        var t = "";
        if (page === "desk") {
            if (focusZone === "desk" && deskEntries.length > 0 &&
                deskGrid.currentIndex >= 0 && deskGrid.currentIndex < deskEntries.length)
                t = "Foco: " + deskEntries[deskGrid.currentIndex].name;
            else if (focusZone === "deskbar")
                t = "Foco: " + ["Carpeta", "Documento", "Nota", "Acceso web"][Math.max(0, Math.min(3, deskBarIndex))];
        } else if (page === "ejec") {
            if (runningWindows.length > 0 && ejecList.currentIndex >= 0 && ejecList.currentIndex < runningWindows.length)
                t = "Foco: " + runningWindows[ejecList.currentIndex].title;
        } else if (page === "apps") {
            if (focusZone === "shelf" && shelfApps.length > 0 &&
                shelfRow.currentIndex >= 0 && shelfRow.currentIndex < shelfApps.length)
                t = "Foco: " + displayName(shelfApps[shelfRow.currentIndex]);
            else if (focusZone === "grid" && filtered.length > 0 && grid.currentIndex >= 0)
                t = "Foco: " + displayName(filtered[Math.min(grid.currentIndex, filtered.length - 1)]);
            else if (focusZone === "search")
                t = "Foco: buscar";
        }
        focusReadoutText = t;
    }

    function updateGlow() {
        if (page !== "apps") return;
        var item = null;
        var tint = "#388CF8";
        if (focusZone === "shelf" && shelfApps.length > 0 && shelfRow.currentItem) {
            item = shelfRow.currentItem;
            tint = accentFor(shelfApps[Math.max(0, Math.min(shelfRow.currentIndex, shelfApps.length - 1))]);
        } else if (focusZone === "grid" && filtered.length > 0 && grid.currentItem) {
            item = grid.currentItem;
            tint = accentFor(filtered[Math.max(0, Math.min(grid.currentIndex, filtered.length - 1))]);
        }
        if (!item) return;
        var c = item.mapToItem(shellCard, item.width / 2, item.height / 2);
        glowX = c.x - 360;
        glowY = c.y - 360;
        glowTint = tint;
    }

    function focusSearch() {
        focusZone = "search";
        topBar.searchField.forceActiveFocus();
        updateFocusReadout();
    }

    function setRoadZone(zone) {
        focusZone = zone;
        roadItem.forceActiveFocus();
        updateFocusReadout();
        glowTimer.restart();
    }

    function moveFocus(dx, dy) {
        if (page === "desk") { moveDeskFocus(dx, dy); return; }
        if (page === "ejec") { moveEjecFocus(dx, dy); return; }
        if (page !== "apps") return;
        if (dy < 0) {
            if (focusZone === "grid") {
                var cols = gridCols();
                var row = Math.floor(grid.currentIndex / cols);
                if (row === 0) {
                    if (shelfVisible()) {
                        shelfRow.currentIndex = Math.max(0, Math.min(grid.currentIndex, shelfApps.length - 1));
                        shelfRow.ensureVisible(shelfRow.currentIndex);
                        setRoadZone("shelf");
                    } else {
                        focusSearch();
                    }
                } else {
                    grid.currentIndex = grid.currentIndex - cols;
                    grid.positionViewAtIndex(grid.currentIndex, GridView.Contain);
                    setRoadZone("grid");
                }
            } else if (focusZone === "shelf") {
                focusSearch();
            }
            return;
        }
        if (dy > 0) {
            if (focusZone === "search") {
                if (shelfVisible()) {
                    if (shelfRow.currentIndex < 0 || shelfRow.currentIndex >= shelfApps.length)
                        shelfRow.currentIndex = 0;
                    shelfRow.ensureVisible(shelfRow.currentIndex);
                    setRoadZone("shelf");
                } else if (filtered.length > 0) {
                    if (grid.currentIndex < 0) grid.currentIndex = 0;
                    setRoadZone("grid");
                }
            } else if (focusZone === "shelf") {
                if (filtered.length > 0) {
                    grid.currentIndex = Math.max(0, Math.min(shelfRow.currentIndex, filtered.length - 1));
                    grid.positionViewAtIndex(grid.currentIndex, GridView.Contain);
                    setRoadZone("grid");
                }
            } else if (focusZone === "grid") {
                var cols2 = gridCols();
                var nxt = grid.currentIndex + cols2;
                if (nxt > filtered.length - 1) nxt = filtered.length - 1;
                if (nxt >= 0 && filtered.length > 0) {
                    grid.currentIndex = nxt;
                    grid.positionViewAtIndex(nxt, GridView.Contain);
                    setRoadZone("grid");
                }
            }
            return;
        }
        if (dx !== 0) {
            if (focusZone === "shelf") {
                var ns = shelfRow.currentIndex + dx;
                if (ns < 0) ns = 0;
                if (ns > shelfApps.length - 1) ns = shelfApps.length - 1;
                shelfRow.currentIndex = ns;
                shelfRow.ensureVisible(ns);
                setRoadZone("shelf");
            } else if (focusZone === "grid") {
                var cols3 = gridCols();
                var ng = grid.currentIndex + dx;
                var rowStart = Math.floor(grid.currentIndex / cols3) * cols3;
                var rowEnd = Math.min(rowStart + cols3 - 1, filtered.length - 1);
                if (ng < rowStart) ng = rowStart;
                if (ng > rowEnd) ng = rowEnd;
                if (ng >= 0 && filtered.length > 0) {
                    grid.currentIndex = ng;
                    grid.positionViewAtIndex(ng, GridView.Contain);
                    setRoadZone("grid");
                }
            }
            return;
        }
    }

    function openFocused() {
        if (page === "desk") {
            if (focusZone === "deskbar") {
                activateDeskBar(deskBarIndex);
            } else if (deskEntries.length > 0 && deskGrid.currentIndex >= 0) {
                openDeskEntry(deskEntries[Math.max(0, Math.min(deskGrid.currentIndex, deskEntries.length - 1))]);
            }
            return;
        }
        if (page === "ejec") {
            if (runningWindows.length > 0 && ejecList.currentIndex >= 0 && ejecList.currentIndex < runningWindows.length)
                bridge.activateWindow(runningWindows[ejecList.currentIndex].id);
            return;
        }
        if (page !== "apps") return;
        if (focusZone === "shelf" && shelfApps.length > 0 &&
            shelfRow.currentIndex >= 0 && shelfRow.currentIndex < shelfApps.length) {
            bridge.launchApp(shelfApps[shelfRow.currentIndex].id);
            Qt.quit();
        } else if (focusZone === "grid") {
            launchCurrent();
        }
    }

    // Esc sequence: close overlays -> clear search -> exit Modo TV
    // -> back to search/sections -> quit. One WindowShortcut calls
    // this (proven incumbent Esc path); no other Esc handler quits.
    function handleEscape() {
        if (summaryVisible) { summaryVisible = false; return; }
        if (organizeConfirmVisible) { organizeConfirmVisible = false; return; }
        if (deskDialogVisible) { deskDialogVisible = false; return; }
        if (deskMenuVisible) { closeDeskMenus(); return; }
        if (page === "apps" && topBar.searchField.activeFocus && topBar.searchField.text !== "") {
            topBar.searchField.text = "";
            return;
        }
        if (tvMode) { toggleTv(); return; }
        if (page === "apps" && focusZone !== "search") { focusSearch(); return; }
        if (page !== "apps") { page = "apps"; focusSearch(); return; }
        Qt.quit();
    }

    function toggleTv() {
        tvMode = !tvMode;
        if (tvMode) root.showFullScreen(); else root.showNormal();
        glowTimer.restart();
    }

    // ---- Escritorio + Ejecución (build2) ----
    function fmtBytes(n) {
        if (n >= 1073741824) return (n / 1073741824).toFixed(1).replace(".", ",") + " GB";
        if (n >= 1048576) return (n / 1048576).toFixed(1).replace(".", ",") + " MB";
        if (n >= 1024) return Math.round(n / 1024) + " KB";
        return n + " B";
    }

    function fmtDate(ms) {
        var d = new Date(ms);
        return pad2(d.getDate()) + "/" + pad2(d.getMonth() + 1) + "/" + d.getFullYear()
               + " " + pad2(d.getHours()) + ":" + pad2(d.getMinutes());
    }

    function refreshDeskDirs() {
        try { deskDirPaths = JSON.parse(bridge.deskDirs()); }
        catch (e) { deskDirPaths = {}; }
    }

    function refreshStorage() {
        try {
            var st = JSON.parse(bridge.homeStorage());
            if (st.ok) {
                var tot = st.totalBytes, free = st.freeBytes;
                homeStorageRatio = tot > 0 ? Math.max(0, Math.min(1, (tot - free) / tot)) : 0;
                homeStorageText = "Disco /home: " + fmtBytes(tot - free) + " usados de "
                                  + fmtBytes(tot) + " (" + fmtBytes(free) + " libres)";
            } else {
                homeStorageText = "Sin datos de disco"; homeStorageRatio = 0;
            }
        } catch (e) { homeStorageText = "Sin datos de disco"; homeStorageRatio = 0; }
    }

    function refreshWindows() {
        try {
            runningWindows = JSON.parse(bridge.listWindows());
            if (ejecList.currentIndex >= runningWindows.length)
                ejecList.currentIndex = Math.max(-1, runningWindows.length - 1);
        } catch (e) { runningWindows = []; }
        updateFocusReadout();
    }

    function deskIconNameFor(e) {
        if (e.icon && e.icon !== "") return e.icon;
        if (e.isDir) return "folder";
        var ext = e.ext ? e.ext : "";
        if (ext === "txt" || ext === "md") return "text-x-generic";
        if (ext === "png" || ext === "jpg" || ext === "jpeg" || ext === "gif" || ext === "webp") return "image-x-generic";
        if (ext === "mp3" || ext === "wav" || ext === "flac" || ext === "ogg") return "audio-x-generic";
        if (ext === "mp4" || ext === "mkv" || ext === "webm" || ext === "avi") return "video-x-generic";
        if (ext === "pdf") return "application-pdf";
        if (ext === "exe" || ext === "msi") return "application-x-executable";
        if (e.isDesktop) return "application-x-executable";
        return "unknown";
    }

    function deskIconSourceFor(e) {
        var ic = deskIconNameFor(e);
        if (ic.indexOf("/") === 0) return "file://" + ic;
        return "image://icon/" + ic;
    }

    function refreshDesk() {
        refreshDeskDirs();
        var d = deskDirPaths;
        var fixed = [
            { kind: "home", name: "Este equipo", path: d.home ? d.home : "", isDir: true, icon: "computer" },
            { kind: "trash", name: "Papelera", path: "trash:/", isDir: true, icon: "user-trash" },
            { kind: "folder", name: "Documentos", path: d.documentos ? d.documentos : "", isDir: true, icon: "folder-documents" },
            { kind: "folder", name: "Descargas", path: d.descargas ? d.descargas : "", isDir: true, icon: "folder-downloads" },
            { kind: "folder", name: "Imágenes", path: d.imagenes ? d.imagenes : "", isDir: true, icon: "folder-pictures" },
            { kind: "folder", name: "Música", path: d.musica ? d.musica : "", isDir: true, icon: "folder-music" },
            { kind: "folder", name: "Videos", path: d.videos ? d.videos : "", isDir: true, icon: "folder-videos" }
        ];
        var rest = [];
        try {
            var dyn = JSON.parse(bridge.listDir("escritorio", 200));
            var entries = dyn.entries ? dyn.entries : [];
            for (var i = 0; i < entries.length; i++) {
                var e = entries[i];
                rest.push({ kind: e.isDesktop ? "desktop" : (e.isDir ? "folder" : "file"),
                            name: e.name, path: e.path, isDir: e.isDir, size: e.size,
                            mtimeMs: e.mtimeMs, isDesktop: e.isDesktop, ext: e.ext, icon: e.icon });
            }
        } catch (e2) { }
        try {
            var rec = JSON.parse(bridge.listRecentDocs(3));
            for (var j = 0; j < rec.length; j++) {
                var dup = false;
                for (var k = 0; k < rest.length; k++)
                    if (rest[k].path === rec[j].path) dup = true;
                if (!dup) {
                    var nm = rec[j].name;
                    var dot = nm.lastIndexOf(".");
                    rest.push({ kind: "file", name: nm, path: rec[j].path, isDir: false,
                                size: rec[j].size, mtimeMs: rec[j].mtimeMs, isDesktop: false,
                                ext: dot >= 0 ? nm.substring(dot + 1).toLowerCase() : "", icon: "" });
                }
            }
        } catch (e3) { }
        if (deskSort === "reciente") {
            rest.sort(function(a, b) { return (b.mtimeMs || 0) - (a.mtimeMs || 0); });
        } else {
            rest.sort(function(a, b) {
                var na = a.name.toLowerCase(), nb = b.name.toLowerCase();
                return na < nb ? -1 : (na > nb ? 1 : 0);
            });
        }
        deskEntries = fixed.concat(rest);
        if (deskGrid.currentIndex >= deskEntries.length)
            deskGrid.currentIndex = Math.max(-1, deskEntries.length - 1);
        updateFocusReadout();
    }

    function openDeskEntry(e) {
        if (!e) return;
        if (e.kind === "home") {
            bridge.openInDolphin(e.path);
        } else if (e.kind === "trash") {
            bridge.launchApp("sofia-trash");
        } else if (e.kind === "folder") {
            bridge.openInDolphin(e.path);
        } else if (e.kind === "desktop") {
            var home = deskDirPaths.home ? deskDirPaths.home : "";
            var deskRoot = home + "/Escritorio";
            if (e.path.indexOf(deskRoot) === 0) {
                bridge.openLocalFile(e.path);
            } else {
                var fid = e.path.substring(e.path.lastIndexOf("/") + 1);
                if (fid.toLowerCase().indexOf(".desktop") === fid.length - 8)
                    fid = fid.substring(0, fid.length - 8);
                bridge.launchApp(fid);
            }
        } else {
            bridge.openLocalFile(e.path);
        }
    }

    function deskCols() {
        return Math.max(1, Math.floor(deskGrid.width / Math.max(1, deskGrid.cellWidth)));
    }

    function moveDeskFocus(dx, dy) {
        var cols = deskCols();
        if (dy < 0) {
            if (focusZone === "deskbar") {
                focusZone = "desk";
            } else if (focusZone === "desk") {
                var row = Math.floor(deskGrid.currentIndex / cols);
                if (row > 0) deskGrid.currentIndex -= cols;
            }
        } else if (dy > 0) {
            if (focusZone === "desk" && deskEntries.length > 0) {
                var row2 = Math.floor(deskGrid.currentIndex / cols);
                var lastRow = Math.floor((deskEntries.length - 1) / cols);
                if (row2 >= lastRow)
                    focusZone = "deskbar";
                else
                    deskGrid.currentIndex = Math.min(deskGrid.currentIndex + cols, deskEntries.length - 1);
            }
        } else if (dx !== 0) {
            if (focusZone === "deskbar") {
                deskBarIndex = Math.max(0, Math.min(3, deskBarIndex + dx));
            } else if (focusZone === "desk" && deskEntries.length > 0) {
                var ng = deskGrid.currentIndex + dx;
                var rowStart = Math.floor(deskGrid.currentIndex / cols) * cols;
                var rowEnd = Math.min(rowStart + cols - 1, deskEntries.length - 1);
                if (ng < rowStart) ng = rowStart;
                if (ng > rowEnd) ng = rowEnd;
                if (ng >= 0) deskGrid.currentIndex = ng;
            }
        }
        if (focusZone === "desk" && deskEntries.length > 0 && deskGrid.currentIndex >= 0)
            deskGrid.positionViewAtIndex(deskGrid.currentIndex, GridView.Contain);
        setRoadZone(focusZone);
    }

    function moveEjecFocus(dx, dy) {
        if (dy !== 0 && runningWindows.length > 0) {
            var n = ejecList.currentIndex + dy;
            if (n < 0) n = 0;
            if (n > runningWindows.length - 1) n = runningWindows.length - 1;
            ejecList.currentIndex = n;
            ejecList.positionViewAtIndex(n, ListView.Contain);
        }
        setRoadZone("ejec");
    }

    function activateDeskBar(i) {
        if (i === 0) openDeskDialog("createFolder", null);
        else if (i === 1) openDeskDialog("createDoc", null);
        else if (i === 2) {
            bridge.launchApp("sofia-notas");
            deskStatusText = "Notas abierta: sigue viva en Ejecución.";
        } else if (i === 3) openDeskDialog("createWeb", null);
    }

    function gotoIaPreset() {
        page = "ia";
        iaReqField.text = "Creame una app que…";
        iaFocusTimer.restart();
    }

    function closeDeskMenus() {
        deskMenuVisible = false;
        deskSubMenu = "";
    }

    function openDeskSurfaceMenu(x, y) {
        deskMenuKind = "surface";
        deskMenuEntry = null;
        deskMenuX = x; deskMenuY = y;
        deskSubMenu = "";
        deskMenuItemsList = buildDeskMenuItems();
        deskMenuVisible = true;
    }

    function openDeskIconMenu(e, x, y) {
        deskMenuKind = "icon";
        deskMenuEntry = e;
        deskMenuX = x; deskMenuY = y;
        deskSubMenu = "";
        deskMenuItemsList = buildDeskMenuItems();
        deskMenuVisible = true;
    }

    function buildDeskMenuItems() {
        if (deskSubMenu === "wallpaper") {
            var items = [{ label: "‹ Volver", action: "submenu-back", enabled: true }];
            try {
                var wps = JSON.parse(bridge.listWallpapers());
                for (var i = 0; i < wps.length; i++) {
                    items.push({ label: wps[i].name, action: "wallpaper", path: wps[i].path,
                                 enabled: true, checked: wps[i].path === deskWallpaperPath });
                }
            } catch (e) { }
            if (items.length === 1)
                items.push({ label: "(sin fondos disponibles)", action: "noop", enabled: false });
            return items;
        }
        if (deskSubMenu === "openwith") {
            var e2 = deskMenuEntry;
            var its = [{ label: "‹ Volver", action: "submenu-back", enabled: true },
                       { label: "Aplicación predeterminada", action: "open-default", enabled: true }];
            if (e2 && e2.isDir)
                its.push({ label: "Dolphin", action: "open-dolphin", enabled: true });
            if (e2 && !e2.isDir)
                its.push({ label: "Editor de texto (Kate)", action: "open-kate", enabled: true });
            if (e2 && e2.name.toLowerCase().indexOf(".exe") === e2.name.length - 4)
                its.push({ label: "Wine (programa Windows)", action: "open-wine", enabled: true });
            return its;
        }
        if (deskMenuKind === "icon") {
            var en = deskMenuEntry;
            return [
                { label: "Abrir", action: "open", enabled: true },
                { label: "Abrir con ▸", action: "submenu-openwith", enabled: true },
                { label: "Renombrar…", action: "rename", enabled: !!en },
                { label: "Enviar a la papelera", action: "trash", enabled: !!en },
                { label: "Propiedades", action: "properties", enabled: !!en }
            ];
        }
        var gioOk = true;
        try {
            if (typeof bridge !== "undefined" && bridge && typeof bridge.gioAvailable === "boolean")
                gioOk = bridge.gioAvailable;
        } catch (e3) { }
        return [
            { label: "Nuevo ▸ Carpeta", action: "nuevo-carpeta", enabled: true },
            { label: "Nuevo ▸ Documento de texto", action: "nuevo-doc", enabled: true },
            { label: "Nuevo ▸ Nota", action: "nuevo-nota", enabled: true },
            { label: "Nuevo ▸ Acceso web", action: "nuevo-web", enabled: true },
            { label: "Nuevo ▸ Documento de Writer", action: "nuevo-writer", enabled: true },
            { label: "Nuevo ▸ Hoja de cálculo", action: "nuevo-calc", enabled: true },
            { label: "Nuevo ▸ Presentación", action: "nuevo-impress", enabled: true },
            { label: "Nuevo ▸ Crear app con IA", action: "nuevo-ia", enabled: true },
            { label: "Ordenar por nombre", action: "sort-nombre", enabled: true, checked: deskSort === "nombre" },
            { label: "Ordenar por más reciente", action: "sort-reciente", enabled: true, checked: deskSort === "reciente" },
            { label: "Actualizar", action: "refresh", enabled: true },
            { label: "Cambiar fondo ▸", action: "submenu-wallpaper", enabled: true },
            { label: "Vaciar papelera", action: "empty-trash", enabled: gioOk }
        ];
    }

    function deskMenuAction(action, itemPath) {
        var entry = deskMenuEntry;
        if (action === "noop") return;
        if (action === "submenu-back") {
            deskSubMenu = "";
            deskMenuItemsList = buildDeskMenuItems();
            return;
        }
        if (action === "submenu-wallpaper") {
            deskSubMenu = "wallpaper";
            deskMenuItemsList = buildDeskMenuItems();
            return;
        }
        if (action === "submenu-openwith") {
            deskSubMenu = "openwith";
            deskMenuItemsList = buildDeskMenuItems();
            return;
        }
        if (action === "wallpaper") {
            var ops = { ops: [{ op: "plasma_apply", tool: "wallpaperimage", arg: itemPath }] };
            try {
                var r = JSON.parse(bridge.sofiaAiApply(JSON.stringify(ops)));
                if (r.ok) {
                    deskWallpaperPath = itemPath;
                    deskStatusText = "Fondo cambiado.";
                } else {
                    deskStatusText = "No se pudo cambiar el fondo: " + (r.error ? r.error : "error");
                }
            } catch (e) { deskStatusText = "No se pudo cambiar el fondo (" + e + ")."; }
            closeDeskMenus();
            return;
        }
        if (action === "open" || action === "open-default") {
            closeDeskMenus();
            openDeskEntry(entry);
            return;
        }
        if (action === "open-dolphin") {
            closeDeskMenus();
            if (entry) bridge.openInDolphin(entry.path);
            return;
        }
        if (action === "open-kate") {
            closeDeskMenus();
            if (entry) bridge.openWithPath(entry.path, "kate");
            return;
        }
        if (action === "open-wine") {
            closeDeskMenus();
            if (entry) bridge.openWithPath(entry.path, "wine");
            return;
        }
        if (action === "rename") {
            closeDeskMenus();
            openDeskDialog("rename", entry);
            return;
        }
        if (action === "trash") {
            closeDeskMenus();
            if (entry) {
                try {
                    var tr = JSON.parse(bridge.trashPath(entry.path));
                    deskStatusText = tr.ok ? ("«" + entry.name + "» enviado a la Papelera (recuperable desde Papelera).")
                                           : ("No se pudo: " + (tr.error ? tr.error : "error"));
                } catch (e2) { deskStatusText = "No se pudo enviar a la papelera (" + e2 + ")."; }
                refreshDesk();
            }
            return;
        }
        if (action === "properties") {
            closeDeskMenus();
            openDeskDialog("properties", entry);
            return;
        }
        if (action === "nuevo-carpeta") { closeDeskMenus(); openDeskDialog("createFolder", null); return; }
        if (action === "nuevo-doc") { closeDeskMenus(); openDeskDialog("createDoc", null); return; }
        if (action === "nuevo-web") { closeDeskMenus(); openDeskDialog("createWeb", null); return; }
        if (action === "nuevo-nota") {
            closeDeskMenus();
            bridge.launchApp("sofia-notas");
            deskStatusText = "Notas abierta: sigue viva en Ejecución.";
            return;
        }
        if (action === "nuevo-writer") { closeDeskMenus(); bridge.launchOffice("writer"); deskStatusText = "Writer abierto (documento nuevo, sin guardar)."; return; }
        if (action === "nuevo-calc") { closeDeskMenus(); bridge.launchOffice("calc"); deskStatusText = "Hoja de cálculo abierta (sin guardar)."; return; }
        if (action === "nuevo-impress") { closeDeskMenus(); bridge.launchOffice("impress"); deskStatusText = "Presentación abierta (sin guardar)."; return; }
        if (action === "nuevo-ia") { closeDeskMenus(); gotoIaPreset(); return; }
        if (action === "sort-nombre") { deskSort = "nombre"; refreshDesk(); closeDeskMenus(); return; }
        if (action === "sort-reciente") { deskSort = "reciente"; refreshDesk(); closeDeskMenus(); return; }
        if (action === "refresh") { refreshDesk(); refreshWindows(); refreshStorage(); closeDeskMenus(); return; }
        if (action === "empty-trash") { closeDeskMenus(); openDeskDialog("confirmEmptyTrash", null); return; }
        closeDeskMenus();
    }

    function openDeskDialog(mode, entry) {
        deskDialogMode = mode;
        deskDialogTargetPath = entry ? entry.path : "";
        deskField1.text = "";
        deskField2.text = "";
        if (mode === "createFolder") {
            deskDialogTitle = "Nueva carpeta";
            deskDialogBody = "Se crea en tu Escritorio.";
            deskDialogPrimaryText = "Crear carpeta";
            deskField1.text = "Nueva carpeta";
        } else if (mode === "createDoc") {
            deskDialogTitle = "Documento de texto nuevo";
            deskDialogBody = "Se crea en tu Escritorio y se abre en el editor.";
            deskDialogPrimaryText = "Crear documento";
            deskField1.text = "Sin titulo";
        } else if (mode === "createWeb") {
            deskDialogTitle = "Acceso web nuevo";
            deskDialogBody = "Crea un acceso web (PWA) en Documentos, con icono propio.";
            deskDialogPrimaryText = "Crear acceso web";
            deskField2.text = "https://";
        } else if (mode === "rename") {
            deskDialogTitle = "Renombrar";
            deskDialogBody = entry ? entry.name : "";
            deskDialogPrimaryText = "Renombrar";
            deskField1.text = entry ? entry.name : "";
        } else if (mode === "confirmTrash" || mode === "confirmDelete") {
            deskDialogTitle = "Enviar a la papelera";
            deskDialogBody = "«" + (entry ? entry.name : "") + "» va a la Papelera (podés recuperarlo desde Papelera/Dolphin). No se borra.";
            deskDialogPrimaryText = "Enviar a la papelera";
        } else if (mode === "confirmEmptyTrash") {
            deskDialogTitle = "Vaciar papelera";
            deskDialogBody = "Se borran definitivamente los archivos de la Papelera. Esto no se puede deshacer.";
            deskDialogPrimaryText = "Vaciar papelera";
        } else if (mode === "properties") {
            deskDialogTitle = "Propiedades";
            deskDialogPrimaryText = "Cerrar";
            var body = "";
            try {
                var st = JSON.parse(bridge.statPath(entry.path));
                if (st.ok) {
                    body = "Nombre: " + st.name + "\nUbicación: " + st.path
                           + "\nTipo: " + st.type
                           + "\nTamaño: " + (st.isDir ? "—" : fmtBytes(st.size))
                           + "\nModificado: " + fmtDate(st.mtimeMs);
                } else {
                    body = "No se pudo leer: " + (st.error ? st.error : "error");
                }
            } catch (e) { body = "No se pudo leer (" + e + ")."; }
            deskDialogBody = body;
        }
        deskDialogVisible = true;
    }

    function activateDeskDialogConfirm() {
        var mode = deskDialogMode;
        if (mode === "properties") { deskDialogVisible = false; return; }
        if (mode === "createFolder") {
            try {
                var r = JSON.parse(bridge.createFolder("escritorio", deskField1.text));
                if (r.ok) {
                    deskDialogVisible = false;
                    deskStatusText = "Carpeta creada: " + r.path;
                    refreshDesk();
                } else deskStatusText = "No se pudo crear: " + (r.error ? r.error : "error");
            } catch (e) { deskStatusText = "No se pudo crear la carpeta (" + e + ")."; }
            return;
        }
        if (mode === "createDoc") {
            try {
                var r2 = JSON.parse(bridge.createTextDoc("escritorio", deskField1.text));
                if (r2.ok) {
                    deskDialogVisible = false;
                    deskStatusText = "Documento creado: " + r2.path;
                    refreshDesk();
                    bridge.openLocalFile(r2.path);
                } else deskStatusText = "No se pudo crear: " + (r2.error ? r2.error : "error");
            } catch (e2) { deskStatusText = "No se pudo crear el documento (" + e2 + ")."; }
            return;
        }
        if (mode === "createWeb") {
            var nm = deskField1.text.trim();
            var url = deskField2.text.trim();
            if (nm === "" || url === "") {
                deskStatusText = "Falta nombre o URL del acceso web.";
                return;
            }
            var ops = { ops: [{ op: "run_helper", name: "pwa_gen",
                                args: { name: nm, url: url, out_dir: "Documentos" } }] };
            try {
                var r3 = JSON.parse(bridge.sofiaAiApply(JSON.stringify(ops)));
                if (r3.ok) {
                    deskDialogVisible = false;
                    deskStatusText = "Acceso web creado ✓ (en Documentos).";
                    refreshDesk();
                } else deskStatusText = "No se pudo crear el acceso web: " + (r3.error ? r3.error : "error");
            } catch (e3) { deskStatusText = "No se pudo crear el acceso web (" + e3 + ")."; }
            return;
        }
        if (mode === "rename") {
            try {
                var r4 = JSON.parse(bridge.renamePath(deskDialogTargetPath, deskField1.text));
                if (r4.ok) {
                    deskDialogVisible = false;
                    deskStatusText = "Renombrado: " + r4.path;
                    refreshDesk();
                } else deskStatusText = "No se pudo renombrar: " + (r4.error ? r4.error : "error");
            } catch (e4) { deskStatusText = "No se pudo renombrar (" + e4 + ")."; }
            return;
        }
        if (mode === "confirmTrash" || mode === "confirmDelete") {
            try {
                var r5 = JSON.parse(bridge.trashPath(deskDialogTargetPath));
                deskDialogVisible = false;
                deskStatusText = r5.ok ? "Enviado a la Papelera (recuperable desde Papelera)."
                                       : "No se pudo: " + (r5.error ? r5.error : "error");
            } catch (e5) { deskStatusText = "No se pudo enviar a la papelera (" + e5 + ")."; }
            refreshDesk();
            return;
        }
        if (mode === "confirmEmptyTrash") {
            try {
                var r6 = JSON.parse(bridge.emptyTrash());
                deskDialogVisible = false;
                deskStatusText = r6.ok ? "Papelera vaciada ✓" : ("No se pudo vaciar: " + (r6.error ? r6.error : "error"));
            } catch (e6) { deskStatusText = "No se pudo vaciar la papelera (" + e6 + ")."; }
            return;
        }
        deskDialogVisible = false;
    }

    // ---- Local file search (honest local scan, no AI claims) ----
    // Natural-language-ish routing: Spanish file-intent phrases (or a
    // query with no app matches) also search files under the home dir.
    function looksLikeFileQuery(q) {
        var s = q.toLowerCase();
        var kw = ["busca", "encuentra", "mi archivo", "mis archivos",
                  "documento", "foto", "imagen", "descarga", "carpeta",
                  "donde esta", "d\u00f3nde est\u00e1", "quiero ver", "abrir mi"];
        for (var i = 0; i < kw.length; i++)
            if (s.indexOf(kw[i]) >= 0) return true;
        return false;
    }

    function extractCoreTerm(q) {
        var s = q.toLowerCase().trim();
        var prefixes = ["busca mi", "busca el", "busca la", "busca",
                        "encuentra mi", "encuentra el", "encuentra",
                        "donde esta mi", "donde esta", "quiero ver mi",
                        "abrir mi", "mi ", "mis "];
        for (var i = 0; i < prefixes.length; i++) {
            if (s.indexOf(prefixes[i]) === 0) {
                s = s.substring(prefixes[i].length).trim();
                break;
            }
        }
        if (s === "") return q.trim();
        var parts = s.split(/\s+/);
        if (parts.length === 1) return s;
        var best = parts[0];
        for (var j = 1; j < parts.length; j++)
            if (parts[j].length > best.length) best = parts[j];
        return best.length >= 3 ? best : s;
    }

    // Async bridge search (Task 6/7): startFileSearch kicks off find(1)
    // in the C++ host; results land in onFileSearchFinished below. The
    // UI never blocks on the scan (3.5s timeout kill in the host). No
    // HTTP fallback: the shipped binary always exposes the bridge.
    function runFileSearch(qry) {
        var q = qry.trim();
        if (q === "") { fileResults = []; return; }
        if (typeof bridge !== "undefined" && bridge &&
            typeof bridge.startFileSearch === "function") {
            bridge.startFileSearch(q);
        } else { fileResults = []; }
    }

    Connections {
        target: (typeof bridge !== "undefined" ? bridge : null)
        onFileSearchFinished: {
            try { root.fileResults = JSON.parse(json); }
            catch (e) { root.fileResults = []; }
        }
    }

    // ---- SofIA: honest status, propose (async), apply, undo ----
    function refreshIaStatus() {
        // NOTE: no typeof-method guard here — direct call in try/catch
        // (a typeof guard misfired in the guest boot1 and hid a working
        // bridge; honest error text comes from the catch).
        if (typeof bridge === "undefined" || !bridge) {
            iaStatusText = "Puente IA no disponible en este host.";
            return;
        }
        try {
            var s = JSON.parse(bridge.sofiaAiStatus());
            if (!s.binaryPresent) {
                iaStatusText = "OpenCode no está instalado en esta imagen: la IA generativa no está disponible; quedan la búsqueda local y el resumen local.";
                return;
            }
            var line = "OpenCode " + (s.version !== "" ? s.version : "") + " residente ✓";
            if (s.modelConfigured && s.model !== "")
                line += " · Modelo configurado: " + s.model;
            else if (s.keyPresent || s.authStorePresent)
                line += " · Clave/sesión presente (el modelo por defecto se elige solo)";
            else
                line += " · Sin clave cargada: con red responde el modelo gratuito por defecto de OpenCode; sin red, nada (honesto).";
            iaStatusText = line;
        } catch (e) {
            iaStatusText = "No se pudo leer el estado de OpenCode (" + e + "). Si ves esto, el binario de la Shell no coincide con el QML: reinstala la imagen.";
        }
    }

    function proposeIa() {
        if (iaBusy) return;
        var req = iaReqField.text.trim();
        if (req === "") { iaResultText = "Escribí un pedido primero (ej.: pon la carpeta Descargas en verde)."; return; }
        if (typeof bridge === "undefined" || !bridge) {
            iaResultText = "Puente IA no disponible en este host.";
            return;
        }
        iaBusy = true;
        iaOpsJson = "";
        iaDiffText = "";
        iaResultText = "SofIA está pensando… (hasta 2 minutos; si no hay clave/red puede fallar honestamente y queda lo local).";
        try {
            bridge.sofiaAiPropose(req, iaCtxField.text.trim());
        } catch (e) {
            iaBusy = false;
            iaResultText = "No se pudo lanzar la propuesta IA: " + e;
        }
    }

    function applyIa() {
        if (iaOpsJson === "") { iaResultText = "No hay propuesta para aplicar. Pedí un cambio con Proponer."; return; }
        if (typeof bridge === "undefined" || !bridge) {
            iaResultText = "Puente IA no disponible en este host.";
            return;
        }
        try {
            var r = JSON.parse(bridge.sofiaAiApply(iaOpsJson));
            if (r.ok) {
                iaResultText = "Aplicado ✓ Snapshot: " + r.snapshot + " (Deshacer arriba revierte).";
                iaOpsJson = "";
            } else {
                iaResultText = "No se pudo aplicar: " + (r.error ? r.error : JSON.stringify(r).slice(0, 400));
            }
        } catch (e) {
            iaResultText = "Error al aplicar: " + e;
        }
    }

    function undoIa() {
        if (typeof bridge === "undefined" || !bridge) {
            iaResultText = "Puente IA no disponible en este host.";
            return;
        }
        try {
            var r = JSON.parse(bridge.sofiaAiUndoLast());
            if (r.ok && r.notes)
                iaResultText = "Deshecho ✓ " + r.notes.join(" · ");
            else
                iaResultText = "Nada para deshacer o falló: " + (r.error ? r.error : "");
        } catch (e) {
            iaResultText = "Error al deshacer: " + e;
        }
    }

    function cancelIa() {
        iaOpsJson = "";
        iaDiffText = "";
        iaReqField.text = "";
        iaResultText = "Cancelado. No se aplicó nada.";
    }

    function packPlanIa() {
        var p = iaPackField.text.trim();
        if (p === "") { iaPackText = "Indicá la ruta del .sofia-pack.zip."; return; }
        if (typeof bridge === "undefined" || !bridge) {
            iaPackText = "Importador no disponible en este host.";
            return;
        }
        try {
            var r = JSON.parse(bridge.sofiaPackPlan(p));
            if (!r.ok) { iaPackText = "Plan rechazado: " + (r.error ? r.error : "?"); iaPackPlanShown = false; return; }
            iaPackPlanShown = true;
            iaPackPlannedPath = p;
            var lines = ["Plan del pack (nada aplicado todavia):"];
            for (var i = 0; i < (r.skills_plan || []).length; i++)
                lines.push("· skill " + r.skills_plan[i].id + " -> " + r.skills_plan[i].action);
            for (var j = 0; j < (r.mcp_plan || []).length; j++)
                lines.push("· MCP " + r.mcp_plan[j].name + ": " + r.mcp_plan[j].permission + (r.mcp_plan[j].portable ? "" : " (" + r.mcp_plan[j].reason + ")"));
            var pl = r.plugins_inactive || [];
            for (var k2 = 0; k2 < pl.length; k2++)
                lines.push("· plugin " + pl[k2].name + ": NO se activa (queda listado)");
            lines.push("Si te convence, toca Importar pack.");
            iaPackText = lines.join("\n");
        } catch (e) {
            iaPackText = "Error al leer el plan: " + e;
        }
    }

    function packImportIa() {
        var p = iaPackField.text.trim();
        if (!iaPackPlanShown || iaPackPlannedPath !== p) { packPlanIa(); return; }
        try {
            var r = JSON.parse(bridge.sofiaPackImport(p));
            if (r.applied)
                iaPackText = "Pack importado ✓ Snapshot: " + r.snapshot + "\n" + (r.notes || []).join("\n");
            else
                iaPackText = "Importacion rechazada: " + (r.error ? r.error : JSON.stringify(r).slice(0, 400));
            iaPackPlanShown = false;
        } catch (e) {
            iaPackText = "Error al importar: " + e;
        }
    }

    // ---- Teach-by-example: deterministic, preview before saving ----
    function teachStartIa() {
        if (typeof bridge === "undefined" || !bridge) { iaTeachText = "Puente no disponible en este host."; return; }
        try {
            var r = JSON.parse(bridge.sofiaTeachStart());
            iaTeachPending = false;
            iaTeachText = r.ok ? ("Enseñanza empezada (base: " + r.files + " archivos en " + r.dirs + " carpetas). "
                                   + "Ahora hacé la tarea (Dolphin/apps) y toca Terminar y crear habilidad.")
                                 : ("No se pudo empezar: " + (r.error ? r.error : "?"));
        } catch (e) { iaTeachText = "Error al empezar a enseñar: " + e; }
    }

    function teachStopIa() {
        if (typeof bridge === "undefined" || !bridge) { iaTeachText = "Puente no disponible en este host."; return; }
        try {
            var r = JSON.parse(bridge.sofiaTeachStop(iaTeachNameField.text.trim()));
            if (r.ok) {
                iaTeachPending = true;
                iaDiffText = r.skill_text || "";
                iaTeachSkillField.text = r.skill_id;
                iaTeachText = "Vista previa de «" + r.skill_id + "» (contexto original: " + r.context_rel
                              + "). Nada guardado todavía: revisá el texto y toca Guardar habilidad para activarla.";
            } else {
                iaTeachText = "No se pudo crear la habilidad: " + (r.error ? r.error : "?");
            }
        } catch (e) { iaTeachText = "Error al terminar la enseñanza: " + e; }
    }

    function teachSaveIa() {
        if (typeof bridge === "undefined" || !bridge) { iaTeachText = "Puente no disponible en este host."; return; }
        try {
            var r = JSON.parse(bridge.sofiaTeachSave());
            if (r.ok) {
                iaTeachPending = false;
                iaTeachText = "Habilidad guardada ✓ " + r.skill_dir + " — ya podés imitarla en otra carpeta.";
            } else {
                iaTeachText = "No se pudo guardar: " + (r.error ? r.error : "?");
            }
        } catch (e) { iaTeachText = "Error al guardar la habilidad: " + e; }
    }

    function teachImitateIa() {
        if (typeof bridge === "undefined" || !bridge) { iaResultText = "Puente no disponible en este host."; return; }
        var skill = iaTeachSkillField.text.trim();
        if (skill === "") { iaResultText = "Indicá qué habilidad imitar (ej.: ensenada-organiza-facturas)."; return; }
        try {
            var r = JSON.parse(bridge.sofiaTeachImitate(skill, iaCtxField.text.trim()));
            if (r.ok) {
                iaOpsJson = JSON.stringify({ops: r.ops});
                iaDiffText = r.diff || "";
                iaResultText = "Imitación de «" + skill + "» lista en el diff: revisá y toca Aplicar (o Deshacer después).";
            } else {
                iaResultText = "No se pudo imitar: " + (r.error ? r.error : JSON.stringify(r.errors || "?").slice(0, 400));
            }
        } catch (e) { iaResultText = "Error al imitar: " + e; }
    }

    function refreshTeachListIa() {
        if (typeof bridge === "undefined" || !bridge) return;
        try {
            var r = JSON.parse(bridge.sofiaTeachList());
            if (r.ok && r.skills && r.skills.length > 0 && iaTeachSkillField.text === "")
                iaTeachSkillField.text = r.skills[0].skill_id;
        } catch (e) { }
    }

    Connections {
        target: (typeof bridge !== "undefined" ? bridge : null)
        onSofiaAiProposalFinished: {
            root.iaBusy = false;
            try {
                var r = JSON.parse(json);
                if (r.ok) {
                    root.iaOpsJson = JSON.stringify({ops: r.ops});
                    root.iaDiffText = r.diffText || "";
                    root.iaResultText = "Propuesta lista: revisa el diff y toca Aplicar (o Deshacer despues).";
                } else {
                    root.iaOpsJson = "";
                    root.iaDiffText = "";
                    var extra = "";
                    if (r.raw)
                        extra = "\nRespuesta del agente: " + String(r.raw).slice(0, 600);
                    if (r.validationErrors)
                        extra = "\nValidacion: " + JSON.stringify(r.validationErrors).slice(0, 400);
                    root.iaResultText = (r.error ? r.error : "Sin propuesta valida.") + extra;
                }
            } catch (e) {
                root.iaOpsJson = "";
                root.iaResultText = "Respuesta IA no interpretable: " + e;
            }
        }
    }

    function updateFileRouting() {
        var q = topBar.searchField.text;
        var show = filesOnly || (q.trim() !== "" &&
                     (looksLikeFileQuery(q) || filtered.length === 0));
        filesActive = show;
        if (show) fileTimer.restart(); else fileResults = [];
    }

    // Extractive local summary: first lines of a text file, labelled
    // honestly; generative summary lives in the SofIA panel.
    function openSummary(file) {
        summaryTitle = file.name;
        var lower = file.name.toLowerCase();
        var exts = [".txt", ".md", ".log", ".json", ".py", ".sh", ".csv",
                    ".ini", ".conf", ".js", ".c", ".cpp", ".h", ".html"];
        var ok = false;
        for (var i = 0; i < exts.length; i++)
            if (lower.indexOf(exts[i], lower.length - exts[i].length) >= 0) ok = true;
        if (!ok) {
            summaryBody = "Vista previa no disponible para este formato.\nResumen con IA en el panel SofIA.";
            summaryVisible = true;
            return;
        }
        // Size cap (Task 6/7): never load a whole huge file into the UI.
        // bridge.fileSize checks bytes on disk first; refuse > 1 MiB
        // honestly instead of reading everything synchronously.
        var maxBytes = 1048576;
        var fsize = -1;
        if (typeof bridge !== "undefined" && bridge &&
            typeof bridge.fileSize === "function")
            fsize = bridge.fileSize(file.path);
        if (fsize > maxBytes) {
            summaryBody = "Archivo demasiado grande para el resumen local ("
                        + (fsize / 1048576).toFixed(1) + " MiB > 1 MiB).\n"
                        + "Resumen con IA en el panel SofIA.";
            summaryVisible = true;
            return;
        }
        var fileUrl = file.path;
        if (typeof bridge !== "undefined" && bridge &&
            typeof bridge.localFileUrl === "function")
            fileUrl = bridge.localFileUrl(file.path);
        var x = new XMLHttpRequest();
        x.open("GET", fileUrl, false);
        x.send();
        if ((x.status === 200 || x.status === 0) && x.responseText &&
            x.responseText.length > maxBytes) {
            summaryBody = "Archivo demasiado grande para el resumen local (> 1 MiB).";
            summaryVisible = true;
            return;
        }
        if ((x.status === 200 || x.status === 0) && x.responseText) {
            var lines = x.responseText.split("\n");
            var head = [];
            for (var j = 0; j < lines.length && head.length < 12; j++) {
                if (lines[j].trim() !== "") head.push(lines[j]);
            }
            summaryBody = head.length > 0 ? head.join("\n")
                                          : "(archivo sin l\u00edneas de texto)";
        } else {
            summaryBody = "No se pudo leer este archivo.";
        }
        summaryVisible = true;
    }

    function buildShelfApps() {
        var defs = [
            { ids: ["sofia-calculadora", "calculadora"], names: ["calculadora"],
              desc: "Cuentas rápidas", aTop: "#388CF8", aMid: "#1E5296", aBot: "#101C33", aGlow: "#388CF8" },
            { ids: ["sofia-notas", "notas"], names: ["notas"],
              desc: "Escribir y guardar", aTop: "#7A3FF2", aMid: "#4620A0", aBot: "#140F2E", aGlow: "#7A3FF2" },
            { ids: ["sofia-reloj", "reloj"], names: ["reloj"],
              desc: "Hora y alarmas", aTop: "#FF5F9E", aMid: "#9C2F5E", aBot: "#1D1126", aGlow: "#FF5F9E" },
            { ids: ["sofia-archivos", "archivos", "org.kde.dolphin"], names: ["archivos"],
              desc: "Tus carpetas", aTop: "#2F7FE0", aMid: "#1B4E86", aBot: "#0F1C30", aGlow: "#388CF8" },
            { ids: ["sofia-ajustes", "ajustes"], names: ["ajustes"],
              desc: "Sistema y pantalla", aTop: "#8B5CF6", aMid: "#4E2A8F", aBot: "#16102E", aGlow: "#7A3FF2" },
            { ids: ["sofia-fotos", "fotos"], names: ["fotos"],
              desc: "Tus imágenes", aTop: "#F45B9B", aMid: "#96295A", aBot: "#1E1128", aGlow: "#FF5F9E" }
        ];
        var out = [];
        for (var d = 0; d < defs.length; d++) {
            var def = defs[d];
            var found = null;
            for (var i = 0; i < allApps.length && !found; i++) {
                var a = allApps[i];
                for (var k = 0; k < def.ids.length; k++) {
                    if (a.id === def.ids[k] || a.id.indexOf(def.ids[k]) >= 0) { found = a; break; }
                }
            }
            if (!found) {
                for (var i2 = 0; i2 < allApps.length && !found; i2++) {
                    var b = allApps[i2];
                    var nm = displayName(b).toLowerCase();
                    for (var k2 = 0; k2 < def.names.length; k2++) {
                        if (nm.indexOf(def.names[k2]) >= 0) { found = b; break; }
                    }
                }
            }
            if (found) {
                out.push({ id: found.id, name: found.name, name_es: found.name_es,
                           icon: found.icon, desc: def.desc,
                           aTop: def.aTop, aMid: def.aMid, aBot: def.aBot, aGlow: def.aGlow });
            }
        }
        return out;
    }

    function loadApps() {
        var x = new XMLHttpRequest();
        x.open("GET", "file:///usr/share/sofia/apps.json", false);
        x.send();
        if (x.status !== 200 && x.status !== 0) {
            statusLine.text = "No se pudo leer el modelo de aplicaciones.";
            return;
        }
        try {
            var d = JSON.parse(x.responseText);
            var arr = d.apps.slice();
            arr.sort(function(a, b) {
                var na = displayName(a).toLowerCase();
                var nb = displayName(b).toLowerCase();
                return na < nb ? -1 : (na > nb ? 1 : 0);
            });
            allApps = arr;
            shelfApps = buildShelfApps();
            statusLine.text = "Modelo cargado: " + d.count + " aplicaciones (apps.json).";
        } catch (e) {
            statusLine.text = "apps.json no se pudo interpretar: " + e;
        }
        applyFilter();
    }

    Shortcut {
        sequences: ["Esc"]
        context: Qt.WindowShortcut
        onActivated: root.handleEscape()
    }

    Shortcut {
        sequences: ["/"]
        context: Qt.WindowShortcut
        enabled: root.page === "apps" && root.focusZone !== "search"
        onActivated: root.focusSearch()
    }

    Shortcut {
        sequences: ["F11"]
        context: Qt.WindowShortcut
        onActivated: root.toggleTv()
    }

    Shortcut {
        sequences: ["Alt+1"]
        context: Qt.WindowShortcut
        onActivated: { root.page = "apps"; root.focusSearch(); }
    }
    Shortcut {
        sequences: ["Alt+2"]
        context: Qt.WindowShortcut
        onActivated: { root.page = "desk"; }
    }
    Shortcut {
        sequences: ["Alt+3"]
        context: Qt.WindowShortcut
        onActivated: { root.page = "ejec"; }
    }
    Shortcut {
        sequences: ["Alt+4"]
        context: Qt.WindowShortcut
        onActivated: { root.page = "quick"; bridge.refreshStates(); }
    }
    Shortcut {
        sequences: ["Alt+5"]
        context: Qt.WindowShortcut
        onActivated: { root.page = "ia"; root.refreshIaStatus(); }
    }
    Shortcut {
        sequences: ["Alt+6"]
        context: Qt.WindowShortcut
        onActivated: { root.page = "about"; }
    }

    Timer {
        id: glowTimer
        interval: 170; running: false; repeat: false
        onTriggered: root.updateGlow()
    }

    Timer {
        interval: 450; running: true; repeat: false
        onTriggered: root.updateGlow()
    }

    Timer {
        id: winTimer
        interval: 1000; running: true; repeat: true
        onTriggered: if (root.page === "desk" || root.page === "ejec") root.refreshWindows()
    }

    Timer {
        id: storageTimer
        interval: 30000; running: root.page === "desk"; repeat: true
        onTriggered: root.refreshStorage()
    }

    Timer {
        id: iaFocusTimer
        interval: 80; running: false; repeat: false
        onTriggered: iaReqField.forceActiveFocus()
    }

    Timer {
        id: tvHomeStartTimer
        interval: 350; running: false; repeat: false
        onTriggered: {
            if (!root.tvMode) {
                root.tvMode = true;
                root.showFullScreen();
            }
        }
    }

    Timer {
        id: fileTimer
        interval: 450; running: false; repeat: false
        onTriggered: root.runFileSearch(root.extractCoreTerm(topBar.searchField.text))
    }

    function loadOsRelease() {
        var x = new XMLHttpRequest();
        x.open("GET", "file:///etc/os-release", false);
        x.send();
        if (x.status !== 200 && x.status !== 0) return;
        var lines = x.responseText.split("\n");
        var versionId = "";
        for (var i = 0; i < lines.length; i++) {
            var ln = lines[i];
            if (ln.indexOf("PRETTY_NAME=") === 0)
                prettyName = ln.substring(12).replace(/^"|"$/g, "");
            else if (ln.indexOf("VERSION_ID=") === 0)
                versionId = ln.substring(11).replace(/^"|"$/g, "");
        }
        versionLine = versionId !== "" ? ("Versi\u00f3n " + versionId + " \u00b7 SofIA")
                                       : "SofIA";
    }

    Component.onCompleted: {
        // Perf tier: bridge property from SOFIA_PERF_TIER env or
        // RAM auto-detect in the C++ host (see main.cpp).
        if (typeof bridge !== "undefined" && bridge &&
            typeof bridge.perfTier === "string" && bridge.perfTier !== "")
            perfTier = bridge.perfTier;
        if (typeof bridge !== "undefined" && bridge &&
            typeof bridge.tvHome === "boolean")
            tvHomePref = bridge.tvHome;
        loadApps();
        loadOsRelease();
        bridge.refreshStates();
        // Task 12: servicemenu / Notas preset (--ia-context/--ia-preset).
        if (typeof bridge !== "undefined" && bridge) {
            if (typeof bridge.iaContext === "string" && bridge.iaContext !== "") {
                page = "ia";
                iaCtxField.text = bridge.iaContext;
                if (typeof bridge.iaPreset === "string" && bridge.iaPreset !== "")
                    iaReqField.text = bridge.iaPreset;
            } else if (typeof bridge.homeDir === "function") {
                iaCtxField.text = bridge.homeDir();
            }
            if (typeof bridge.documentsDir === "function")
                iaPackField.text = bridge.documentsDir() + "/sofia-ia-pack.zip";
        }
        refreshIaStatus();
        refreshTeachListIa();
        if (page === "ia") iaReqField.forceActiveFocus();
        else topBar.searchField.forceActiveFocus();
        glowTimer.restart();
        if (typeof bridge !== "undefined" && bridge && bridge.tvHomeRequested && tvHomePref)
            tvHomeStartTimer.restart();
    }

    onWidthChanged: glowTimer.restart()
    onHeightChanged: glowTimer.restart()

    onPageChanged: {
        if (page === "desk") {
            refreshDesk(); refreshWindows(); refreshStorage();
            setRoadZone("desk");
        } else if (page === "ejec") {
            refreshWindows();
            setRoadZone("ejec");
        }
        updateFocusReadout();
    }

    Rectangle {
        id: shellCard
        anchors.fill: parent
        radius: root.tvMode ? 0 : 24
        color: "#E8171E2E"
        border.color: "#33FFFFFF"
        border.width: 1
        clip: true

        // ---- Deep ambient background (fills the shell; the old
        // 104px header strip is gone, brand gradient lives in the
        // shelf cards, segmented pill and tile-S accents) ----
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#131B30" }
                GradientStop { position: 0.55; color: "#0E1527" }
                GradientStop { position: 1.0; color: "#17102E" }
            }
        }

        // ---- Ambient glow following focus (one quad, tier-gated) ----
        AmbientGlow {
            id: ambientGlow
            x: root.glowX
            y: root.glowY
            tier: root.perfTier
            tint: root.glowTint
            active: root.page === "apps" && root.focusZone !== "search"
        }

        // ---- Focus-road catcher (keyboard only; no MouseArea, so
        // mouse events pass through to the cards below) ----
        FocusScope {
            id: roadItem
            anchors.fill: parent
            z: 5
            focus: true
            Keys.onUpPressed: root.moveFocus(0, -1)
            Keys.onDownPressed: root.moveFocus(0, 1)
            Keys.onLeftPressed: root.moveFocus(-1, 0)
            Keys.onRightPressed: root.moveFocus(1, 0)
            Keys.onReturnPressed: root.openFocused()
            Keys.onEnterPressed: root.openFocused()
            Keys.onPressed: {
                if (event.text === "/" && root.page === "apps") {
                    root.focusSearch();
                    event.accepted = true;
                    return;
                }
                if (root.page === "desk") {
                    if (event.key === Qt.Key_Menu ||
                        (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                        if (root.focusZone === "desk" && root.deskEntries.length > 0) {
                            var e = root.deskEntries[Math.max(0, Math.min(deskGrid.currentIndex, root.deskEntries.length - 1))];
                            var it = deskGrid.currentItem;
                            var pt = it ? it.mapToItem(deskSurface, it.width / 2, it.height / 2) : Qt.point(40, 40);
                            root.openDeskIconMenu(e, pt.x, pt.y);
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Delete && root.focusZone === "desk") {
                        var e2 = root.deskEntries[deskGrid.currentIndex];
                        if (e2 && (e2.kind === "file" || e2.kind === "folder" || e2.kind === "desktop"))
                            root.openDeskDialog("confirmDelete", e2);
                        event.accepted = true;
                    }
                } else if (root.page === "ejec" && root.focusZone === "ejec") {
                    var w = root.runningWindows[ejecList.currentIndex];
                    if (w && (event.text === "m" || event.text === "M")) {
                        bridge.minimizeWindow(w.id);
                        event.accepted = true;
                    } else if (w && (event.text === "c" || event.text === "C")) {
                        bridge.closeWindow(w.id);
                        event.accepted = true;
                    }
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 16

            // ---- TopBar: tile-S, brand, search pill, clock, Modo TV, close ----
            TopBar {
                id: topBar
                Layout.fillWidth: true
                clockText: root.clockText
                dateText: root.dateText
                tvMode: root.tvMode
                onSearchDown: root.moveFocus(0, 1)
                onTvToggled: root.toggleTv()
                onCloseClicked: Qt.quit()
            }

            Connections {
                target: topBar.searchField
                function onTextChanged() { root.applyFilter(); root.updateFileRouting(); }
                function onAccepted() { root.launchCurrent(); }
            }

            // ---- Segmented page switch (6 pages) ----
            Rectangle {
                Layout.preferredWidth: 860; Layout.preferredHeight: 44; radius: 16
                color: "#151C2B"; border.color: root.cardBorder; border.width: 1

                Rectangle {
                    x: root.page === "apps" ? 4 : (root.page === "desk" ? 147 : (root.page === "ejec" ? 290 : (root.page === "quick" ? 433 : (root.page === "ia" ? 576 : 719))))
                    y: 4; width: 139; height: 36; radius: 12
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: root.sofiaBlue }
                        GradientStop { position: 1.0; color: root.sofiaViolet }
                    }
                    Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                }
                Row {
                    anchors.fill: parent
                    Item {
                        width: 143; height: 44
                        Text {
                            anchors.centerIn: parent; text: "Aplicaciones"
                            color: root.page === "apps" ? "white" : root.subText
                            font.pixelSize: 14; font.bold: root.page === "apps"
                            font.family: "Sans Serif"
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.page = "apps"; root.focusSearch(); }
                        }
                    }
                    Item {
                        width: 143; height: 44
                        Text {
                            anchors.centerIn: parent; text: "Escritorio"
                            color: root.page === "desk" ? "white" : root.subText
                            font.pixelSize: 14; font.bold: root.page === "desk"
                            font.family: "Sans Serif"
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.page = "desk"; }
                        }
                    }
                    Item {
                        width: 143; height: 44
                        Text {
                            anchors.centerIn: parent; text: "Ejecución"
                            color: root.page === "ejec" ? "white" : root.subText
                            font.pixelSize: 14; font.bold: root.page === "ejec"
                            font.family: "Sans Serif"
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.page = "ejec"; }
                        }
                    }
                    Item {
                        width: 143; height: 44
                        Text {
                            anchors.centerIn: parent; text: "Panel rápido"
                            color: root.page === "quick" ? "white" : root.subText
                            font.pixelSize: 14; font.bold: root.page === "quick"
                            font.family: "Sans Serif"
                        }
                        MouseArea {
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.page = "quick"; bridge.refreshStates(); }
                        }
                    }
                    Item {
                        width: 143; height: 44
                        Text {
                            anchors.centerIn: parent; text: "SofIA"
                            color: root.page === "ia" ? "white" : root.subText
                            font.pixelSize: 14; font.bold: root.page === "ia"
                            font.family: "Sans Serif"
                        }
                        MouseArea {
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.page = "ia"; root.refreshIaStatus(); }
                        }
                    }
                    Item {
                        width: 143; height: 44
                        Text {
                            anchors.centerIn: parent; text: "Acerca de"
                            color: root.page === "about" ? "white" : root.subText
                            font.pixelSize: 14; font.bold: root.page === "about"
                            font.family: "Sans Serif"
                        }
                        MouseArea {
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.page = "about"; }
                        }
                    }
                }
            }

            // ---- Page: applications ----
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: root.page === "apps"

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 16

                    // ---- Honest local actions row ----
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 150; Layout.preferredHeight: 36; radius: 18
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: root.sofiaBlue }
                                GradientStop { position: 1.0; color: root.sofiaViolet }
                            }
                            border.color: root.cardBorder; border.width: 1
                            Rectangle {
                                anchors.fill: parent; radius: 18
                                color: root.filesOnly ? "transparent" : "#D91F2739"
                            }
                            Rectangle {
                                anchors.fill: parent; radius: 18
                                color: filesChipMouse.pressed ? "#33FFFFFF" : (filesChipMouse.containsMouse ? "#26FFFFFF" : "transparent")
                            }
                            Text {
                                anchors.centerIn: parent
                                text: root.filesOnly ? "Solo archivos: s\u00ed" : "Solo archivos"
                                color: "white"; font.pixelSize: 13; font.bold: root.filesOnly
                                font.family: "Sans Serif"
                            }
                            MouseArea {
                                id: filesChipMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.filesOnly = !root.filesOnly;
                                    root.updateFileRouting();
                                }
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 252; Layout.preferredHeight: 36; radius: 18
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: root.sofiaBlue }
                                GradientStop { position: 1.0; color: root.sofiaViolet }
                            }
                            Rectangle {
                                anchors.fill: parent; radius: 18
                                color: organizeBtnMouse.pressed ? "#33FFFFFF" : (organizeBtnMouse.containsMouse ? "#26FFFFFF" : "transparent")
                            }
                            Text {
                                anchors.centerIn: parent
                                text: "Ordenar escritorio con IA"
                                color: "white"; font.pixelSize: 13; font.bold: true
                                font.family: "Sans Serif"
                            }
                            MouseArea {
                                id: organizeBtnMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.organizeConfirmVisible = true
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 170; Layout.preferredHeight: 36; radius: 18
                            color: "#1F2739"
                            border.color: root.cardBorder; border.width: 1
                            Rectangle {
                                anchors.fill: parent; radius: 18
                                color: geminiBtnMouse.pressed ? "#33FFFFFF" : (geminiBtnMouse.containsMouse ? "#26324A" : "transparent")
                            }
                            Text {
                                anchors.centerIn: parent
                                text: "IA \u00b7 Gemini (web)"
                                color: root.inkText; font.pixelSize: 13; font.family: "Sans Serif"
                            }
                            MouseArea {
                                id: geminiBtnMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: { bridge.launchApp("sofia-gemini"); Qt.quit(); }
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }

                    // ---- Shelf: Sugeridas (hidden while searching) ----
                    Text {
                        visible: root.shelfVisible()
                        text: "Sugeridas"; color: root.faintText
                        font.pixelSize: 13; font.bold: true; font.family: "Sans Serif"
                    }
                    ShelfRow {
                        id: shelfRow
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.tvMode ? 172 : 144
                        visible: root.shelfVisible()
                        apps: root.shelfApps
                        tier: root.perfTier
                        tvMode: root.tvMode
                        active: root.focusZone === "shelf"
                        onAppHovered: {
                            root.focusZone = "shelf";
                            shelfRow.currentIndex = idx;
                            if (!topBar.searchField.activeFocus) roadItem.forceActiveFocus();
                            root.updateFocusReadout();
                            glowTimer.restart();
                        }
                        onAppActivated: {
                            bridge.launchApp(app.id);
                            Qt.quit();
                        }
                        Connections {
                            target: shelfRow
                            function onCurrentIndexChanged() {
                                root.updateFocusReadout();
                                glowTimer.restart();
                            }
                            function onContentMoved() { glowTimer.restart(); }
                            function onDownKey() { root.moveFocus(0, 1); }
                            function onUpKey() { root.moveFocus(0, -1); }
                            function onEnterKey() { root.openFocused(); }
                        }
                    }

                    GridView {
                        id: grid
                        visible: !root.filesOnly
                        Layout.fillWidth: true; Layout.fillHeight: true
                        cellWidth: root.tvMode ? 208 : 180
                        cellHeight: root.tvMode ? 204 : 176
                        clip: true
                        model: root.filtered
                        currentIndex: 0
                        focus: false
                        activeFocusOnTab: false
                        preferredHighlightBegin: 8
                        highlightMoveDuration: 120
                        onCurrentIndexChanged: {
                            if (activeFocus) root.focusZone = "grid";
                            root.updateFocusReadout();
                            glowTimer.restart();
                        }
                        onContentXChanged: glowTimer.restart()
                        onContentYChanged: glowTimer.restart()

                        delegate: Item {
                            width: grid.cellWidth; height: grid.cellHeight

                            FocusCard {
                                anchors.centerIn: parent
                                width: root.tvMode ? 192 : 164
                                height: root.tvMode ? 188 : 160
                                variant: "grid"
                                appName: root.displayName(modelData)
                                iconName: modelData.icon ? modelData.icon : ""
                                focused: root.focusZone === "grid" && GridView.isCurrentItem
                                tier: root.perfTier
                                tvMode: root.tvMode
                                onHovered: {
                                    root.focusZone = "grid";
                                    grid.currentIndex = index;
                                    if (!topBar.searchField.activeFocus) roadItem.forceActiveFocus();
                                    root.updateFocusReadout();
                                    glowTimer.restart();
                                }
                                onActivated: {
                                    grid.currentIndex = index;
                                    bridge.launchApp(modelData.id);
                                    Qt.quit();
                                }
                            }
                        }

                        Keys.onReturnPressed: root.openFocused()
                        Keys.onEnterPressed: root.openFocused()
                        Keys.onUpPressed: {
                            if (Math.floor(grid.currentIndex / root.gridCols()) === 0)
                                root.moveFocus(0, -1);
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: root.filtered.length === 0 && !root.filesActive
                            text: "Sin resultados. Prueba con \u00abspot\u00bb o \u00abdolphin\u00bb."
                            color: root.subText; font.pixelSize: 16; font.family: "Sans Serif"
                        }
                    }

                    // ---- Local file results (real find scan, labelled) ----
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.filesActive ? 212 : 0
                        visible: root.filesActive
                        radius: 20
                        color: root.cardColor; border.color: root.cardBorder; border.width: 1
                        clip: true

                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 16; spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Text {
                                    text: "Archivos"; color: root.inkText
                                    font.pixelSize: 16; font.bold: true; font.family: "Sans Serif"
                                }
                                Text {
                                    text: root.fileResults.length + " resultado(s)"
                                    color: root.subText; font.pixelSize: 12; font.family: "Sans Serif"
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: "b\u00fasqueda local en tu carpeta personal"
                                    color: root.faintText; font.pixelSize: 11; font.family: "Sans Serif"
                                }
                            }

                            ListView {
                                Layout.fillWidth: true; Layout.fillHeight: true
                                clip: true
                                activeFocusOnTab: false
                                model: root.fileResults
                                delegate: Rectangle {
                                    width: parent.width; height: 44; radius: 12
                                    color: fileRowMouse.containsMouse ? "#26324A" : "transparent"

                                    MouseArea {
                                        id: fileRowMouse
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (typeof bridge !== "undefined" && bridge &&
                                                typeof bridge.openLocalFile === "function")
                                                bridge.openLocalFile(modelData.path);
                                        }
                                    }

                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                                        spacing: 8

                                        Rectangle {
                                            Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 10
                                            color: "#24365E"
                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData.name.charAt(0)
                                                color: "white"; font.pixelSize: 15; font.bold: true
                                                font.family: "Sans Serif"
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 0
                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.name; color: root.inkText
                                                font.pixelSize: 14; font.family: "Sans Serif"
                                                elide: Text.ElideMiddle
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.path; color: root.faintText
                                                font.pixelSize: 11; font.family: "Sans Serif"
                                                elide: Text.ElideMiddle
                                            }
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 84; Layout.preferredHeight: 30; radius: 15
                                            gradient: Gradient {
                                                GradientStop { position: 0.0; color: root.sofiaBlue }
                                                GradientStop { position: 1.0; color: root.sofiaViolet }
                                            }
                                            Rectangle {
                                                anchors.fill: parent; radius: 15
                                                color: resumenBtnMouse.containsMouse ? "#26FFFFFF" : "transparent"
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                text: "Resumen"
                                                color: "white"; font.pixelSize: 12; font.bold: true
                                                font.family: "Sans Serif"
                                            }
                                            MouseArea {
                                                id: resumenBtnMouse
                                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: root.openSummary(modelData)
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                visible: root.fileResults.length === 0
                                text: "Sin archivos para esta b\u00fasqueda."
                                color: root.subText; font.pixelSize: 13; font.family: "Sans Serif"
                            }
                        }
                    }
                }
            }

            // ---- Page: Escritorio (Windows-like desktop surface) ----
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: root.page === "desk"

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 10

                    // Top widgets strip (honest data only)
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 60; radius: 16
                        color: root.cardColor; border.color: root.cardBorder; border.width: 1
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16; anchors.rightMargin: 16
                            spacing: 16
                            ColumnLayout {
                                spacing: 0
                                Text {
                                    text: root.clockText; color: root.inkText
                                    font.pixelSize: 20; font.bold: true; font.family: "Sans Serif"
                                }
                                Text {
                                    text: root.dateText; color: root.subText
                                    font.pixelSize: 11; font.family: "Sans Serif"
                                }
                            }
                            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 36; color: root.cardBorder }
                            ColumnLayout {
                                spacing: 3
                                Text {
                                    text: root.homeStorageText; color: root.subText
                                    font.pixelSize: 11; font.family: "Sans Serif"
                                }
                                Rectangle {
                                    Layout.preferredWidth: 170; Layout.preferredHeight: 9; radius: 4
                                    color: "#151C2B"
                                    Rectangle {
                                        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                                        width: parent.width * root.homeStorageRatio; radius: 4
                                        color: root.sofiaBlue
                                    }
                                }
                            }
                            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 36; color: root.cardBorder }
                            Text {
                                text: "Sin reproducción"; color: root.subText
                                font.pixelSize: 12; font.family: "Sans Serif"
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: "Tamaño:"; color: root.faintText
                                font.pixelSize: 11; font.family: "Sans Serif"
                            }
                            Row {
                                spacing: 4
                                Repeater {
                                    model: [{ label: "Grande", key: "grande" },
                                            { label: "Mediano", key: "mediano" },
                                            { label: "Pequeño", key: "pequeno" }]
                                    delegate: Rectangle {
                                        width: 78; height: 30; radius: 15
                                        color: root.deskIconSize === modelData.key ? "#388CF8" : "#283044"
                                        border.color: root.deskIconSize === modelData.key ? "#388CF8" : "#2B364E"
                                        border.width: 1
                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.label
                                            color: root.deskIconSize === modelData.key ? "white" : "#B8C2D9"
                                            font.pixelSize: 11; font.bold: root.deskIconSize === modelData.key
                                            font.family: "Sans Serif"
                                        }
                                        MouseArea {
                                            anchors.fill: parent; hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.deskIconSize = modelData.key
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Surface: wallpaper + icon grid + context menus
                    Rectangle {
                        id: deskSurface
                        Layout.fillWidth: true; Layout.fillHeight: true
                        radius: 20; clip: true
                        border.color: root.cardBorder; border.width: 1
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#16233F" }
                            GradientStop { position: 0.55; color: "#0E1527" }
                            GradientStop { position: 1.0; color: "#17102E" }
                        }

                        Image {
                            anchors.fill: parent
                            fillMode: Image.PreserveAspectCrop
                            source: root.deskWallpaperPath !== "" ? ("file://" + root.deskWallpaperPath) : ""
                            onStatusChanged: { if (status === Image.Error) root.deskWallpaperPath = ""; }
                        }
                        Rectangle {
                            anchors.fill: parent
                            color: Qt.rgba(6 / 255, 10 / 255, 20 / 255, 0.45)
                        }
                        GridView {
                            id: deskGrid
                            anchors.fill: parent; anchors.margins: 12
                            clip: true
                            cellWidth: ((root.deskIconSize === "grande" ? 156 : (root.deskIconSize === "pequeno" ? 108 : 132)) + (root.tvMode ? 24 : 0))
                            cellHeight: ((root.deskIconSize === "grande" ? 152 : (root.deskIconSize === "pequeno" ? 106 : 128)) + (root.tvMode ? 24 : 0))
                            model: root.deskEntries
                            currentIndex: 0
                            activeFocusOnTab: false
                            onCurrentIndexChanged: {
                                if (activeFocus) root.focusZone = "desk";
                                root.updateFocusReadout();
                            }
                            Keys.onReturnPressed: root.openFocused()
                            Keys.onEnterPressed: root.openFocused()
                            Keys.onDownPressed: {
                                var cols = root.deskCols();
                                var lastRow = Math.floor(Math.max(0, root.deskEntries.length - 1) / cols);
                                if (Math.floor(deskGrid.currentIndex / cols) >= lastRow)
                                    root.moveFocus(0, 1);
                            }
                            Keys.onUpPressed: {
                                if (Math.floor(deskGrid.currentIndex / root.deskCols()) === 0)
                                    root.moveFocus(0, -1);
                            }

                            delegate: Item {
                                id: deskCell
                                width: deskGrid.cellWidth; height: deskGrid.cellHeight
                                property var entryData: modelData
                                readonly property bool cellFocused: root.focusZone === "desk" && GridView.isCurrentItem

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width - 10; height: parent.height - 12; radius: 14
                                    color: parent.cellFocused ? "#2A3B66" : "transparent"
                                    border.color: parent.cellFocused ? "#6AA6FF" : "transparent"
                                    border.width: parent.cellFocused ? 2 : 1
                                    scale: iconMouse.pressed ? 0.97 : (parent.cellFocused ? (root.tierBasic ? 1.02 : 1.06) : 1.0)
                                    Behavior on scale {
                                        NumberAnimation {
                                            duration: iconMouse.pressed ? 120 : (root.tierBasic ? 0 : 180)
                                            easing.type: Easing.OutCubic
                                        }
                                    }

                                    Column {
                                        anchors.centerIn: parent
                                        width: parent.width - 8
                                        spacing: 6

                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: root.deskIconSize === "grande" ? 54 : (root.deskIconSize === "pequeno" ? 34 : 44)
                                            height: width
                                            radius: 12
                                            color: "transparent"

                                            Image {
                                                id: deskIconImg
                                                anchors.centerIn: parent
                                                width: parent.width; height: parent.height
                                                fillMode: Image.PreserveAspectFit
                                                source: root.deskIconSourceFor(deskCell.entryData)
                                                onStatusChanged: {
                                                    if (status === Image.Error) {
                                                        if (source.toString().indexOf("image://icon/") === 0) {
                                                            var ic = root.deskIconNameFor(deskCell.entryData);
                                                            source = "file:///usr/share/icons/hicolor/48x48/apps/" + ic + ".png";
                                                        }
                                                    }
                                                }
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                visible: deskIconImg.status === Image.Error
                                                text: deskCell.entryData.name.charAt(0)
                                                color: "white"; font.pixelSize: 26; font.bold: true
                                                font.family: "Sans Serif"
                                            }
                                        }

                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: Math.min(parent.width, deskLabelText.implicitWidth + 16)
                                            height: deskLabelText.implicitHeight + 8
                                            radius: 8
                                            color: deskCell.cellFocused ? "#CC2A3B66" : "#99060A18"
                                            Text {
                                                id: deskLabelText
                                                anchors.centerIn: parent
                                                width: parent.width - 12
                                                text: deskCell.entryData.name
                                                color: "white"
                                                font.pixelSize: 12
                                                font.bold: deskCell.cellFocused
                                                font.family: "Sans Serif"
                                                horizontalAlignment: Text.AlignHCenter
                                                wrapMode: Text.Wrap; maximumLineCount: 2
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: iconMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: Qt.PointingHandCursor
                                        onEntered: {
                                            root.focusZone = "desk";
                                            deskGrid.currentIndex = index;
                                            if (!topBar.searchField.activeFocus) roadItem.forceActiveFocus();
                                            root.updateFocusReadout();
                                        }
                                        onClicked: function(mouse) {
                                            root.focusZone = "desk";
                                            deskGrid.currentIndex = index;
                                            if (mouse.button === Qt.RightButton) {
                                                var pt = iconMouse.mapToItem(deskSurface, mouse.x, mouse.y);
                                                root.openDeskIconMenu(entryData, pt.x, pt.y);
                                            }
                                        }
                                        onDoubleClicked: root.openDeskEntry(entryData)
                                    }
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: root.deskEntries.length === 0
                                text: "El Escritorio está vacío."
                                color: "white"; font.pixelSize: 15; font.family: "Sans Serif"
                            }
                        }

                        // Right-click overlay (above grid): empty area
                        // opens the surface menu; clicks on icons are
                        // propagated down to the delegate handlers.
                        MouseArea {
                            anchors.fill: parent
                            z: 30
                            acceptedButtons: Qt.RightButton
                            propagateComposedEvents: true
                            onPressed: function(mouse) {
                                if (mouse.button !== Qt.RightButton) return;
                                var cpos = deskGrid.contentItem.mapFromItem(deskGrid, mouse.x, mouse.y);
                                var child = deskGrid.contentItem.childAt(cpos.x, cpos.y);
                                if (child) {
                                    mouse.accepted = false;
                                } else {
                                    root.openDeskSurfaceMenu(mouse.x, mouse.y);
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            z: 40
                            visible: root.deskMenuVisible
                            onClicked: root.closeDeskMenus()
                        }

                        Rectangle {
                            id: deskMenuPanel
                            z: 50
                            x: Math.max(8, Math.min(root.deskMenuX, deskSurface.width - width - 8))
                            y: Math.max(8, Math.min(root.deskMenuY, deskSurface.height - height - 8))
                            width: 292
                            height: deskMenuColumn.implicitHeight + 16
                            radius: 14
                            color: "#1F2739"
                            border.color: "#6AA6FF"; border.width: 1
                            visible: root.deskMenuVisible

                            Column {
                                id: deskMenuColumn
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 8
                                spacing: 2
                                Repeater {
                                    model: root.deskMenuItemsList
                                    delegate: Rectangle {
                                        width: parent.width; height: 36; radius: 10
                                        color: menuMouse.containsMouse && modelData.enabled !== false ? "#26324A" : "transparent"
                                        opacity: modelData.enabled === false ? 0.45 : 1.0
                                        Text {
                                            anchors.left: parent.left; anchors.leftMargin: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.label
                                            color: "white"; font.pixelSize: 13; font.family: "Sans Serif"
                                        }
                                        Text {
                                            anchors.right: parent.right; anchors.rightMargin: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: modelData.checked === true
                                            text: "✓"; color: "#6AA6FF"
                                            font.pixelSize: 14; font.bold: true; font.family: "Sans Serif"
                                        }
                                        MouseArea {
                                            id: menuMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: modelData.enabled !== false
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.deskMenuAction(modelData.action, modelData.path ? modelData.path : "")
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        visible: root.deskStatusText !== ""
                        Layout.fillWidth: true
                        text: root.deskStatusText
                        color: root.subText; font.pixelSize: 12; font.family: "Sans Serif"
                        elide: Text.ElideRight; maximumLineCount: 1
                    }

                    // Bottom create bar (always visible)
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 52; radius: 16
                        color: root.cardColor; border.color: root.cardBorder; border.width: 1
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12; anchors.rightMargin: 12
                            spacing: 10
                            Repeater {
                                model: ["+ Carpeta", "+ Documento", "+ Nota", "+ Acceso web"]
                                delegate: Rectangle {
                                    Layout.preferredWidth: 150; Layout.preferredHeight: 36; radius: 18
                                    readonly property bool barFocused: root.focusZone === "deskbar" && root.deskBarIndex === index
                                    color: barFocused ? "#2A3B66" : "#283044"
                                    border.color: barFocused ? "#6AA6FF" : "#2B364E"
                                    border.width: barFocused ? 2 : 1
                                    scale: barMouse.pressed ? 0.97 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData
                                        color: "white"
                                        font.pixelSize: 13; font.bold: barFocused
                                        font.family: "Sans Serif"
                                    }
                                    MouseArea {
                                        id: barMouse
                                        anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onEntered: {
                                            root.focusZone = "deskbar";
                                            root.deskBarIndex = index;
                                            if (!topBar.searchField.activeFocus) roadItem.forceActiveFocus();
                                            root.updateFocusReadout();
                                        }
                                        onClicked: root.activateDeskBar(index)
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: "Enter abre · clic derecho: menú Nuevo"
                                color: root.faintText; font.pixelSize: 11; font.family: "Sans Serif"
                            }
                        }
                    }

                    // Task strip (running apps, minimized stay alive)
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 54; radius: 16
                        color: root.cardColor; border.color: root.cardBorder; border.width: 1
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12; anchors.rightMargin: 12
                            spacing: 10
                            Text {
                                text: "Ejecución"; color: root.inkText
                                font.pixelSize: 13; font.bold: true; font.family: "Sans Serif"
                            }
                            ListView {
                                id: deskTaskList
                                activeFocusOnTab: false
                                Layout.fillWidth: true; Layout.preferredHeight: 38
                                orientation: ListView.Horizontal
                                spacing: 8; clip: true
                                model: root.runningWindows
                                delegate: Rectangle {
                                    width: Math.min(230, taskTitleText.implicitWidth + 70)
                                    height: 38; radius: 19
                                    color: taskChipMouse.containsMouse ? "#26324A" : "#283044"
                                    border.color: "#2B364E"; border.width: 1
                                    opacity: modelData.minimized ? 0.6 : 1.0
                                    Row {
                                        anchors.fill: parent; anchors.margins: 7
                                        spacing: 8
                                        Rectangle {
                                            width: 24; height: 24; radius: 8
                                            color: "#388CF8"
                                            Text {
                                                anchors.centerIn: parent
                                                text: (modelData.app && modelData.app !== "") ? modelData.app.charAt(0).toUpperCase() : modelData.title.charAt(0).toUpperCase()
                                                color: "white"; font.pixelSize: 12; font.bold: true
                                                font.family: "Sans Serif"
                                            }
                                        }
                                        Column {
                                            spacing: 0
                                            Text {
                                                id: taskTitleText
                                                text: modelData.title
                                                color: "white"; font.pixelSize: 11; font.bold: true
                                                font.family: "Sans Serif"
                                                elide: Text.ElideRight; maximumLineCount: 1
                                            }
                                            Text {
                                                visible: modelData.minimized
                                                text: "Minimizada"
                                                color: "#8FA0BE"; font.pixelSize: 9; font.family: "Sans Serif"
                                            }
                                        }
                                    }
                                    MouseArea {
                                        id: taskChipMouse
                                        anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: bridge.activateWindow(modelData.id)
                                    }
                                }
                            }
                            Text {
                                visible: root.runningWindows.length === 0
                                text: "Sin programas en ejecución"
                                color: root.faintText; font.pixelSize: 12; font.family: "Sans Serif"
                            }
                        }
                    }
                }
            }

            // ---- Page: Ejecución (running tasks stay alive) ----
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: root.page === "ejec"

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 10

                    Text {
                        text: "Ejecución"; color: root.inkText
                        font.pixelSize: 20; font.bold: true; font.family: "Sans Serif"
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "Minimizar no cierra el programa: sigue vivo y aparece acá, marcado Minimizada. Solo Cerrar lo termina."
                        color: root.subText; font.pixelSize: 12; font.family: "Sans Serif"
                        wrapMode: Text.Wrap
                    }

                    ListView {
                        id: ejecList
                        Layout.fillWidth: true; Layout.fillHeight: true
                        clip: true; spacing: 8
                        model: root.runningWindows
                        currentIndex: 0
                        activeFocusOnTab: false
                        onCurrentIndexChanged: {
                            if (activeFocus) root.focusZone = "ejec";
                            root.updateFocusReadout();
                        }
                        Keys.onReturnPressed: root.openFocused()
                        Keys.onEnterPressed: root.openFocused()
                        Keys.onPressed: {
                            var w = root.runningWindows[ejecList.currentIndex];
                            if (!w) return;
                            if (event.text === "m" || event.text === "M") {
                                bridge.minimizeWindow(w.id); event.accepted = true;
                            } else if (event.text === "c" || event.text === "C") {
                                bridge.closeWindow(w.id); event.accepted = true;
                            }
                        }

                        delegate: Rectangle {
                            width: parent.width; height: 58; radius: 14
                            readonly property bool rowFocused: root.focusZone === "ejec" && ListView.isCurrentItem
                            color: rowFocused ? "#2A3B66" : "#1F2739"
                            border.color: rowFocused ? "#6AA6FF" : "#2B364E"
                            border.width: rowFocused ? 2 : 1

                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true
                                onEntered: {
                                    root.focusZone = "ejec";
                                    ejecList.currentIndex = index;
                                    if (!topBar.searchField.activeFocus) roadItem.forceActiveFocus();
                                    root.updateFocusReadout();
                                }
                                onClicked: {
                                    root.focusZone = "ejec";
                                    ejecList.currentIndex = index;
                                }
                            }

                            RowLayout {
                                anchors.fill: parent; anchors.margins: 12
                                spacing: 10
                                Rectangle {
                                    Layout.preferredWidth: 36; Layout.preferredHeight: 36; radius: 11
                                    color: "#24365E"
                                    Text {
                                        anchors.centerIn: parent
                                        text: (modelData.app && modelData.app !== "") ? modelData.app.charAt(0).toUpperCase() : modelData.title.charAt(0).toUpperCase()
                                        color: "white"; font.pixelSize: 16; font.bold: true
                                        font.family: "Sans Serif"
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 0
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: modelData.title
                                        color: root.inkText
                                        font.pixelSize: 14; font.bold: rowFocused
                                        font.family: "Sans Serif"
                                        elide: Text.ElideRight; maximumLineCount: 1
                                    }
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: (modelData.app !== "" ? modelData.app : "app") + " · pid " + modelData.pid + (modelData.minimized ? " · Minimizada" : "")
                                        color: root.faintText; font.pixelSize: 11; font.family: "Sans Serif"
                                        elide: Text.ElideRight; maximumLineCount: 1
                                    }
                                }
                                Rectangle {
                                    Layout.preferredWidth: 104; Layout.preferredHeight: 36; radius: 18
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: root.sofiaBlue }
                                        GradientStop { position: 1.0; color: root.sofiaViolet }
                                    }
                                    Text {
                                        anchors.centerIn: parent; text: "Restaurar"
                                        color: "white"; font.pixelSize: 12; font.bold: true
                                        font.family: "Sans Serif"
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: bridge.activateWindow(modelData.id)
                                    }
                                }
                                Rectangle {
                                    Layout.preferredWidth: 92; Layout.preferredHeight: 36; radius: 18
                                    color: "#283044"; border.color: root.cardBorder; border.width: 1
                                    Text {
                                        anchors.centerIn: parent; text: "Minimizar"
                                        color: root.inkText; font.pixelSize: 12; font.family: "Sans Serif"
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: bridge.minimizeWindow(modelData.id)
                                    }
                                }
                                Rectangle {
                                    Layout.preferredWidth: 76; Layout.preferredHeight: 36; radius: 18
                                    color: "#283044"; border.color: root.cardBorder; border.width: 1
                                    Text {
                                        anchors.centerIn: parent; text: "Cerrar"
                                        color: root.inkText; font.pixelSize: 12; font.family: "Sans Serif"
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: bridge.closeWindow(modelData.id)
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        visible: root.runningWindows.length === 0
                        Layout.alignment: Qt.AlignHCenter
                        text: "Sin programas en ejecución"
                        color: root.subText; font.pixelSize: 15; font.family: "Sans Serif"
                    }
                }
            }

            // ---- Page: quick panel (only verified real toggles) ----
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: root.page === "quick"

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 12

                    ColumnLayout {
                        spacing: 4

                    Text {
                        text: "Panel r\u00e1pido"; color: root.inkText
                        font.pixelSize: 20; font.bold: true; font.family: "Sans Serif"
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "Estado real del sistema, le\u00eddo en este momento."
                        color: root.subText; font.pixelSize: 13; font.family: "Sans Serif"
                        wrapMode: Text.Wrap
                    }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 16

                        // Sound toggle (pactl)
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 204; radius: 20
                            color: root.cardColor; border.color: root.cardBorder; border.width: 1

                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 16; spacing: 8

                                Rectangle {
                                    Layout.preferredWidth: 40; Layout.preferredHeight: 40; radius: 12
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: root.sofiaBlue }
                                        GradientStop { position: 1.0; color: root.sofiaViolet }
                                    }
                                    Text {
                                        anchors.centerIn: parent; text: "So"
                                        color: "white"; font.pixelSize: 15; font.bold: true
                                        font.family: "Sans Serif"
                                    }
                                }
                                Text {
                                    text: "Sonido"; color: root.inkText
                                    font.pixelSize: 18; font.bold: true; font.family: "Sans Serif"
                                }
                                Text {
                                    text: bridge.muteState; color: root.subText
                                    font.pixelSize: 14; font.family: "Sans Serif"
                                }
                                Rectangle {
                                    id: soundBtnRect
                                    Layout.fillWidth: true; Layout.preferredHeight: 44; radius: 16
                                    activeFocusOnTab: true
                                    border.color: soundBtnRect.activeFocus ? "#FFFFFF" : "transparent"
                                    border.width: soundBtnRect.activeFocus ? 2 : 0
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: root.sofiaBlue }
                                        GradientStop { position: 1.0; color: root.sofiaViolet }
                                    }
                                    Rectangle {
                                        anchors.fill: parent; radius: 16
                                        color: soundBtnMouse.pressed ? "#33FFFFFF" : (soundBtnMouse.containsMouse ? "#26FFFFFF" : "transparent")
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        text: bridge.muted ? "Activar sonido" : "Silenciar"
                                        color: "white"; font.pixelSize: 15; font.bold: true
                                        font.family: "Sans Serif"
                                    }
                                    MouseArea {
                                        id: soundBtnMouse
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: bridge.toggleMute()
                                    }
                                    Keys.onReturnPressed: bridge.toggleMute()
                                    Keys.onEnterPressed: bridge.toggleMute()
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "pactl \u00b7 salida de audio"
                                    color: root.faintText; font.pixelSize: 11; font.family: "Sans Serif"
                                    maximumLineCount: 1; elide: Text.ElideRight
                                }
                            }
                        }

                        // WiFi toggle (nmcli)
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 204; radius: 20
                            color: root.cardColor; border.color: root.cardBorder; border.width: 1

                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 16; spacing: 8

                                Rectangle {
                                    Layout.preferredWidth: 40; Layout.preferredHeight: 40; radius: 12
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: root.sofiaBlue }
                                        GradientStop { position: 1.0; color: root.sofiaViolet }
                                    }
                                    Text {
                                        anchors.centerIn: parent; text: "Wi"
                                        color: "white"; font.pixelSize: 15; font.bold: true
                                        font.family: "Sans Serif"
                                    }
                                }
                                Text {
                                    text: "WiFi"; color: root.inkText
                                    font.pixelSize: 18; font.bold: true; font.family: "Sans Serif"
                                }
                                Text {
                                    text: bridge.wifiState; color: root.subText
                                    font.pixelSize: 14; font.family: "Sans Serif"
                                }
                                Rectangle {
                                    id: wifiBtnRect
                                    Layout.fillWidth: true; Layout.preferredHeight: 44; radius: 16
                                    activeFocusOnTab: true
                                    border.color: wifiBtnRect.activeFocus ? "#FFFFFF" : "transparent"
                                    border.width: wifiBtnRect.activeFocus ? 2 : 0
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: root.sofiaBlue }
                                        GradientStop { position: 1.0; color: root.sofiaViolet }
                                    }
                                    Rectangle {
                                        anchors.fill: parent; radius: 16
                                        color: wifiBtnMouse.pressed ? "#33FFFFFF" : (wifiBtnMouse.containsMouse ? "#26FFFFFF" : "transparent")
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        text: bridge.wifiOn ? "Desactivar WiFi" : "Activar WiFi"
                                        color: "white"; font.pixelSize: 15; font.bold: true
                                        font.family: "Sans Serif"
                                    }
                                    MouseArea {
                                        id: wifiBtnMouse
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: bridge.toggleWifi()
                                    }
                                    Keys.onReturnPressed: bridge.toggleWifi()
                                    Keys.onEnterPressed: bridge.toggleWifi()
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "nmcli \u00b7 radio wifi"
                                    color: root.faintText; font.pixelSize: 11; font.family: "Sans Serif"
                                    maximumLineCount: 1; elide: Text.ElideRight
                                }
                            }
                        }
                    }

                    // Modo TV al iniciar (persistent pref, shell.json)
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 84; radius: 20
                        color: root.cardColor; border.color: root.cardBorder; border.width: 1

                        RowLayout {
                            anchors.fill: parent; anchors.margins: 16; spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                Text {
                                    text: "Al iniciar"; color: root.inkText
                                    font.pixelSize: 16; font.bold: true; font.family: "Sans Serif"
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "Modo TV al iniciar abre la Shell en pantalla completa al entrar. Escritorio clásico abre en ventana: el escritorio de siempre queda debajo, como respaldo."
                                    color: root.subText; font.pixelSize: 12; font.family: "Sans Serif"
                                    wrapMode: Text.Wrap
                                }
                            }
                            Rectangle {
                                Layout.preferredWidth: 224; Layout.preferredHeight: 42; radius: 16
                                color: root.tvHomePref ? "#388CF8" : "#283044"
                                border.color: root.tvHomePref ? "#388CF8" : root.cardBorder; border.width: 1
                                scale: tvHomeBtnMouse.pressed ? 0.97 : 1.0
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                Text {
                                    anchors.centerIn: parent
                                    text: root.tvHomePref ? "Modo TV al iniciar: Sí" : "Modo TV al iniciar: No"
                                    color: "white"; font.pixelSize: 13; font.bold: root.tvHomePref
                                    font.family: "Sans Serif"
                                }
                                MouseArea {
                                    id: tvHomeBtnMouse
                                    anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        var nv = !root.tvHomePref;
                                        if (bridge.setTvHomePref(nv)) {
                                            root.tvHomePref = nv;
                                            if (nv) {
                                                if (!root.tvMode) { root.tvMode = true; root.showFullScreen(); }
                                            } else if (root.tvMode) {
                                                root.tvMode = false; root.showNormal();
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Clock + media line (same source text as desktop tile)
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 124; radius: 20
                        color: "#1B2436"; border.color: root.cardBorder; border.width: 1

                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 16; spacing: 8

                            Text {
                                text: "Reloj y medios"; color: root.inkText
                                font.pixelSize: 16; font.bold: true; font.family: "Sans Serif"
                            }
                            Text {
                                text: root.clockText + " \u00b7 " + root.dateText
                                color: "#D7DEEB"; font.pixelSize: 15; font.family: "Sans Serif"
                            }
                            Text {
                                text: "Sin reproducci\u00f3n \u00b7 Abre Spotify o YouTube"
                                color: root.subText; font.pixelSize: 14; font.family: "Sans Serif"
                            }
                            Text {
                                text: "La misma l\u00ednea que muestra el widget del escritorio."
                                color: root.faintText; font.pixelSize: 11; font.family: "Sans Serif"
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: "Brillo y modo noche no aparecen: esta imagen no trae brightnessctl ni backlight verificable en la VM, y el modo noche no tiene una v\u00eda verificada. Sin controles muertos."
                        color: root.faintText; font.pixelSize: 12; font.family: "Sans Serif"
                        wrapMode: Text.Wrap
                    }

                    Item { Layout.fillHeight: true }
                }
            }

            // ---- Page: SofIA (Task 12) ----
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: root.page === "ia"

                Flickable {
                    anchors.fill: parent
                    clip: true
                    contentHeight: iaColumn.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                ColumnLayout {
                    id: iaColumn
                    width: parent.width
                    spacing: 6

                    Text {
                        text: "SofIA"; color: root.inkText
                        font.pixelSize: 20; font.bold: true; font.family: "Sans Serif"
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "Tu asistente: propone, confirmas, deshaces. OpenCode residente propone cambios como operaciones (ops JSON); vos ves el diff, hay snapshot previo. Sin clave/red: mensaje honesto y queda lo local (busqueda y resumen local)."
                        color: root.subText; font.pixelSize: 12; font.family: "Sans Serif"
                        wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.iaStatusText; color: root.faintText
                        font.pixelSize: 12; font.family: "Sans Serif"
                        wrapMode: Text.Wrap
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Text {
                            text: "Contexto:"; color: root.faintText
                            font.pixelSize: 13; font.family: "Sans Serif"
                        }
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 38; radius: 14
                            color: "#283044"
                            border.color: iaCtxField.activeFocus ? root.sofiaBlue : "#1F2A3D"
                            border.width: iaCtxField.activeFocus ? 2 : 1
                            TextField {
                                id: iaCtxField
                                anchors.fill: parent
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                verticalAlignment: Text.AlignVCenter
                                background: Rectangle { color: "transparent" }
                                color: root.inkText; font.pixelSize: 13; font.family: "Sans Serif"
                                placeholderText: "Carpeta de trabajo (ej.: ~/Documentos)"
                                placeholderTextColor: root.faintText
                                selectByMouse: true
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 44; radius: 16
                            color: "#283044"
                            border.color: iaReqField.activeFocus ? root.sofiaBlue : "#1F2A3D"
                            border.width: iaReqField.activeFocus ? 2 : 1
                            TextField {
                                id: iaReqField
                                anchors.fill: parent
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                verticalAlignment: Text.AlignVCenter
                                background: Rectangle { color: "transparent" }
                                color: root.inkText; font.pixelSize: 14; font.family: "Sans Serif"
                                placeholderText: "Pedi un cambio… (ej.: pon la carpeta Descargas en verde)"
                                placeholderTextColor: root.faintText
                                selectByMouse: true
                                onAccepted: root.proposeIa()
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 132; Layout.preferredHeight: 44; radius: 16
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: root.sofiaBlue }
                                GradientStop { position: 1.0; color: root.sofiaViolet }
                            }
                            border.color: root.cardBorder; border.width: 1
                            Rectangle {
                                anchors.fill: parent; radius: 16
                                color: proposeMouse.containsMouse && !root.iaBusy ? "#26FFFFFF" : "transparent"
                            }
                            Text {
                                anchors.centerIn: parent
                                text: root.iaBusy ? "Pensando…" : "Proponer"
                                color: "white"; font.pixelSize: 14; font.bold: true
                                font.family: "Sans Serif"
                            }
                            MouseArea {
                                id: proposeMouse
                                anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.proposeIa()
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 44; radius: 14
                        color: "#151C2B"; border.color: root.cardBorder; border.width: 1
                        clip: true
                        Flickable {
                            anchors.fill: parent; anchors.margins: 10
                            contentHeight: iaDiffTextItem.height
                            clip: true
                            Text {
                                id: iaDiffTextItem
                                width: parent.width
                                text: root.iaDiffText !== "" ? root.iaDiffText : "(sin propuesta todavia: la lista de operaciones del agente aparecera aqui para tu confirmacion)"
                                color: root.iaDiffText !== "" ? "#D7DEEB" : root.faintText
                                font.pixelSize: 12; font.family: "Monospace"
                                wrapMode: Text.Wrap
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.iaResultText
                        color: root.subText; font.pixelSize: 12; font.family: "Sans Serif"
                        wrapMode: Text.Wrap; maximumLineCount: 4; elide: Text.ElideRight
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Rectangle {
                            Layout.preferredWidth: 130; Layout.preferredHeight: 38; radius: 14
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: root.sofiaBlue }
                                GradientStop { position: 1.0; color: root.sofiaViolet }
                            }
                            border.color: root.cardBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent; text: "Aplicar"; color: "white"
                                font.pixelSize: 13; font.bold: true; font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.applyIa()
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 130; Layout.preferredHeight: 38; radius: 14
                            color: "#283044"; border.color: root.cardBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent; text: "Cancelar"; color: root.inkText
                                font.pixelSize: 13; font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.cancelIa()
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 210; Layout.preferredHeight: 38; radius: 14
                            color: "#1F2739"; border.color: root.cardBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent; text: "Deshacer ultima accion"; color: root.inkText
                                font.pixelSize: 13; font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.undoIa()
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }

                    Text {
                        text: "Enseñarle una tarea a SofIA"; color: root.inkText
                        font.pixelSize: 14; font.bold: true; font.family: "Sans Serif"
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 14
                            color: "#283044"
                            border.color: iaTeachNameField.activeFocus ? root.sofiaBlue : "#1F2A3D"
                            border.width: iaTeachNameField.activeFocus ? 2 : 1
                            TextField {
                                id: iaTeachNameField
                                anchors.fill: parent
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                verticalAlignment: Text.AlignVCenter
                                background: Rectangle { color: "transparent" }
                                color: root.inkText; font.pixelSize: 13; font.family: "Sans Serif"
                                placeholderText: "Nombre de la habilidad (ej.: organiza facturas)"
                                placeholderTextColor: root.faintText
                                selectByMouse: true
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 150; Layout.preferredHeight: 34; radius: 14
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: root.sofiaBlue }
                                GradientStop { position: 1.0; color: root.sofiaViolet }
                            }
                            border.color: root.cardBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent; text: "Empezar a enseñar"; color: "white"
                                font.pixelSize: 12; font.bold: true; font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.teachStartIa()
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 180; Layout.preferredHeight: 34; radius: 14
                            color: "#283044"; border.color: root.cardBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent; text: "Terminar y crear"; color: root.inkText
                                font.pixelSize: 12; font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.teachStopIa()
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 14
                            color: "#283044"
                            border.color: iaTeachSkillField.activeFocus ? root.sofiaBlue : "#1F2A3D"
                            border.width: iaTeachSkillField.activeFocus ? 2 : 1
                            TextField {
                                id: iaTeachSkillField
                                anchors.fill: parent
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                verticalAlignment: Text.AlignVCenter
                                background: Rectangle { color: "transparent" }
                                color: root.inkText; font.pixelSize: 13; font.family: "Sans Serif"
                                placeholderText: "ensenada-organiza-facturas (imitá en la carpeta de Contexto, arriba)"
                                placeholderTextColor: root.faintText
                                selectByMouse: true
                                onAccepted: root.teachImitateIa()
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 140; Layout.preferredHeight: 34; radius: 14
                            color: "#1F2739"; border.color: root.cardBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent; text: "Guardar habilidad"; color: root.inkText
                                font.pixelSize: 12; font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.teachSaveIa()
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 150; Layout.preferredHeight: 34; radius: 14
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: root.sofiaBlue }
                                GradientStop { position: 1.0; color: root.sofiaViolet }
                            }
                            border.color: root.cardBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent; text: "Imitar habilidad"; color: "white"
                                font.pixelSize: 12; font.bold: true; font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.teachImitateIa()
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.iaTeachText
                        color: root.faintText; font.pixelSize: 11; font.family: "Sans Serif"
                        wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                    }

                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 1
                        color: root.cardBorder
                    }

                    Text {
                        text: "Pack de IA de SofIA"; color: root.inkText
                        font.pixelSize: 14; font.bold: true; font.family: "Sans Serif"
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Rectangle {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredHeight: 38; radius: 14
                            color: "#283044"
                            border.color: iaPackField.activeFocus ? root.sofiaBlue : "#1F2A3D"
                            border.width: iaPackField.activeFocus ? 2 : 1
                            TextField {
                                id: iaPackField
                                anchors.fill: parent
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                verticalAlignment: Text.AlignVCenter
                                background: Rectangle { color: "transparent" }
                                color: root.inkText; font.pixelSize: 13; font.family: "Sans Serif"
                                placeholderText: "~/Documentos/sofia-ia-pack.zip"
                                placeholderTextColor: root.faintText
                                selectByMouse: true
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 118; Layout.preferredHeight: 38; radius: 14
                            color: "#283044"; border.color: root.cardBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent; text: "Ver plan pack"; color: root.inkText
                                font.pixelSize: 13; font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.packPlanIa()
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 138; Layout.preferredHeight: 38; radius: 14
                            color: "#1F2739"; border.color: root.cardBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent; text: "Importar mi pack"; color: root.inkText
                                font.pixelSize: 13; font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.packImportIa()
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.iaPackText
                        color: root.faintText; font.pixelSize: 11; font.family: "Monospace"
                        wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                    }
                    }
                }
            }

            // ---- Page: about SofIA ----
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: root.page === "about"

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 16

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 112; Layout.preferredHeight: 112; radius: 28
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: root.sofiaBlue }
                            GradientStop { position: 1.0; color: root.sofiaViolet }
                        }
                        border.color: "#59FFFFFF"; border.width: 2
                        Text {
                            anchors.centerIn: parent
                            text: "S"; color: "white"; font.pixelSize: 58; font.bold: true
                            font.family: "Sans Serif"
                        }
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "SofIA"; color: root.inkText
                        font.pixelSize: 44; font.bold: true; font.family: "Sans Serif"
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "sistema operativo"; color: root.subText
                        font.pixelSize: 16; font.family: "Sans Serif"
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.prettyName; color: root.inkText
                        font.pixelSize: 18; font.bold: true; font.family: "Sans Serif"
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.versionLine; color: root.subText
                        font.pixelSize: 14; font.family: "Sans Serif"
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Base Linux/Debian \u00b7 KDE Plasma"; color: root.subText
                        font.pixelSize: 14; font.family: "Sans Serif"
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Creado por Marlon Xavier Castro"; color: root.subText
                        font.pixelSize: 13; font.family: "Sans Serif"
                    }
                }
            }

            // ---- Footer: keyboard hints + model status ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 16

                Text {
                    Layout.minimumWidth: 0
                    text: "\u2191\u2193\u2190\u2192 Moverse \u00b7 Enter Abrir \u00b7 / Buscar \u00b7 Alt+1-6 · F11 Modo TV · Esc Salir"
                    color: root.faintText; font.pixelSize: 12; font.family: "Sans Serif"
                    elide: Text.ElideRight
                }
                Text {
                    text: root.focusReadoutText
                    color: root.faintText; font.pixelSize: 12; font.family: "Sans Serif"
                }
                Item { Layout.fillWidth: true }
                Text {
                    id: statusLine
                    text: root.filtered.length + " de " + root.allApps.length + " aplicaciones"
                    color: root.faintText; font.pixelSize: 12; font.family: "Sans Serif"
                }
            }
        }

        // ---- Overlay: Escritorio dialogs (create/rename/trash/properties) ----
        Item {
            anchors.fill: parent
            visible: root.deskDialogVisible
            z: 60
            onVisibleChanged: {
                if (visible && deskField1.visible) {
                    deskField1.forceActiveFocus();
                    deskField1.selectAll();
                } else if (!visible) {
                    roadItem.forceActiveFocus();
                }
            }

            Rectangle {
                anchors.fill: parent; color: "#99000000"
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.deskDialogVisible = false
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: 560
                height: root.deskDialogMode === "properties" ? 380 : (root.deskDialogMode === "createWeb" ? 310 : 260)
                radius: 20
                color: "#1F2739"; border.color: "#6AA6FF"; border.width: 1

                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 20; spacing: 12

                    Text {
                        text: root.deskDialogTitle; color: root.inkText
                        font.pixelSize: 18; font.bold: true; font.family: "Sans Serif"
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: root.deskDialogBody !== ""
                        text: root.deskDialogBody
                        color: root.subText; font.pixelSize: 13; font.family: "Sans Serif"
                        wrapMode: Text.Wrap
                    }
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 42; radius: 14
                        visible: root.deskDialogMode === "createFolder" || root.deskDialogMode === "createDoc" ||
                                 root.deskDialogMode === "createWeb" || root.deskDialogMode === "rename"
                        color: "#283044"
                        border.color: deskField1.activeFocus ? root.sofiaBlue : "#1F2A3D"
                        border.width: deskField1.activeFocus ? 2 : 1
                        TextField {
                            id: deskField1
                            anchors.fill: parent
                            anchors.leftMargin: 12; anchors.rightMargin: 12
                            verticalAlignment: Text.AlignVCenter
                            background: Rectangle { color: "transparent" }
                            color: root.inkText; font.pixelSize: 14; font.family: "Sans Serif"
                            placeholderText: "Nombre…"
                            placeholderTextColor: root.faintText
                            selectByMouse: true
                            Keys.onReturnPressed: root.activateDeskDialogConfirm()
                            Keys.onEnterPressed: root.activateDeskDialogConfirm()
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 42; radius: 14
                        visible: root.deskDialogMode === "createWeb"
                        color: "#283044"
                        border.color: deskField2.activeFocus ? root.sofiaBlue : "#1F2A3D"
                        border.width: deskField2.activeFocus ? 2 : 1
                        TextField {
                            id: deskField2
                            anchors.fill: parent
                            anchors.leftMargin: 12; anchors.rightMargin: 12
                            verticalAlignment: Text.AlignVCenter
                            background: Rectangle { color: "transparent" }
                            color: root.inkText; font.pixelSize: 14; font.family: "Sans Serif"
                            placeholderText: "https://…"
                            placeholderTextColor: root.faintText
                            selectByMouse: true
                            Keys.onReturnPressed: root.activateDeskDialogConfirm()
                            Keys.onEnterPressed: root.activateDeskDialogConfirm()
                        }
                    }

                    Item { Layout.fillHeight: true }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 16
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            Layout.preferredWidth: 130; Layout.preferredHeight: 42; radius: 16
                            visible: root.deskDialogMode !== "properties"
                            color: "#283044"; border.color: root.cardBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: "Cancelar"; color: root.inkText
                                font.pixelSize: 14; font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: root.deskDialogVisible = false
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 210; Layout.preferredHeight: 42; radius: 16
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: root.sofiaBlue }
                                GradientStop { position: 1.0; color: root.sofiaViolet }
                            }
                            Text {
                                anchors.centerIn: parent
                                text: root.deskDialogPrimaryText; color: "white"
                                font.pixelSize: 14; font.bold: true; font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: root.activateDeskDialogConfirm()
                            }
                        }
                    }
                }
            }
        }

            // ---- Overlay: local extractive summary ----
        Item {
            anchors.fill: parent
            visible: root.summaryVisible
                z: 20

                Rectangle {
                    anchors.fill: parent; color: "#99000000"
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.summaryVisible = false
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 560; height: 380; radius: 20
                    color: "#1F2739"; border.color: "#6AA6FF"; border.width: 1

                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 20; spacing: 16

                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Text {
                                Layout.fillWidth: true
                                text: root.summaryTitle; color: root.inkText
                                font.pixelSize: 17; font.bold: true; font.family: "Sans Serif"
                                elide: Text.ElideMiddle
                            }
                            Rectangle {
                                Layout.preferredWidth: 36; Layout.preferredHeight: 36; radius: 12
                                color: summaryCloseMouse.containsMouse ? "#4DFFFFFF" : "#26FFFFFF"
                                border.color: "#59FFFFFF"; border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: "\u00d7"; color: "white"; font.pixelSize: 18
                                    font.family: "Sans Serif"
                                }
                                MouseArea {
                                    id: summaryCloseMouse
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.summaryVisible = false
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; radius: 12
                            color: "#151C2B"; clip: true
                            Text {
                                anchors.fill: parent; anchors.margins: 12
                                text: root.summaryBody; color: "#D7DEEB"
                                font.pixelSize: 13; font.family: "Monospace"
                                wrapMode: Text.Wrap; elide: Text.ElideRight
                                verticalAlignment: Text.AlignTop
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: "Resumen autom\u00e1tico local (primeras l\u00edneas; archivos de m\u00e1s de 1 MiB no se cargan). Resumen y acciones con IA en el panel SofIA."
                            color: root.faintText; font.pixelSize: 11; font.family: "Sans Serif"
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }

            // ---- Overlay: confirm desktop organization ----
        Item {
            anchors.fill: parent
            visible: root.organizeConfirmVisible
                z: 21

                Rectangle {
                    anchors.fill: parent; color: "#99000000"
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.organizeConfirmVisible = false
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 540; height: 300; radius: 20
                    color: "#1F2739"; border.color: "#6AA6FF"; border.width: 1

                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 24; spacing: 16

                        Text {
                            text: "Ordenar escritorio con IA"; color: root.inkText
                            font.pixelSize: 20; font.bold: true; font.family: "Sans Serif"
                        }
                        Text {
                            Layout.fillWidth: true
                            text: "Se agrupar\u00e1n los accesos del escritorio por categor\u00eda en carpetas (Red, Oficina, Sistema, Utilidades...)."
                            color: root.subText; font.pixelSize: 14; font.family: "Sans Serif"
                            wrapMode: Text.Wrap
                        }
                        Text {
                            Layout.fillWidth: true
                            text: "Por ahora es una agrupaci\u00f3n autom\u00e1tica local por reglas (determinista). La IA de SofIA organiza desde su panel: describ\u00eds el cambio y confirm\u00e1s antes de aplicar."
                            color: root.faintText; font.pixelSize: 13; font.family: "Sans Serif"
                            wrapMode: Text.Wrap
                        }

                        Item { Layout.fillHeight: true }

                        RowLayout {
                            Layout.fillWidth: true; spacing: 16
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                Layout.preferredWidth: 130; Layout.preferredHeight: 42; radius: 16
                                color: "#283044"; border.color: root.cardBorder; border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: "Cancelar"; color: root.inkText
                                    font.pixelSize: 15; font.family: "Sans Serif"
                                }
                                MouseArea {
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.organizeConfirmVisible = false
                                }
                            }
                            Rectangle {
                                Layout.preferredWidth: 150; Layout.preferredHeight: 42; radius: 16
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: root.sofiaBlue }
                                    GradientStop { position: 1.0; color: root.sofiaViolet }
                                }
                                Rectangle {
                                    anchors.fill: parent; radius: 16
                                    color: organizeYesMouse.containsMouse ? "#26FFFFFF" : "transparent"
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: "Ordenar"; color: "white"
                                    font.pixelSize: 15; font.bold: true; font.family: "Sans Serif"
                                }
                                MouseArea {
                                    id: organizeYesMouse
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.organizeConfirmVisible = false;
                                        bridge.launchApp("sofia-organize-desktop");
                                    }
                                }
                            }
                        }
                    }
                }
            }

    }
}
