import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

// InicioPage: the fusion home surface (DESIGN SS3/SS6). Layout top
// to bottom: At-a-Glance + live pill + bubbles space, widgets row
// (real media/storage/windows state), view switch (Inicio /
// Biblioteca / Temas), paged squircle grid (12 per page: 4x3 in a
// window, 5 cols on a big screen), page dots, Pixel-style search
// pill ABOVE the dock (white always, contrast on any wallpaper),
// frosted dock. The ControlCenter overlay floats from the top
// right. Tier gating comes from the caller tokens: Basic never
// instantiates the wallpaper image (flat gradient), Balanced uses
// a static scrim, High adds the accent rim/glow on the single
// focused tile (handled inside SquircleTile).
Item {
    id: homeRoot

    property var inicioApps: []
    property var allApps: []
    property var runningWindows: []
    property var themesList: []
    property string tier: "balanced"
    property color accentColor: "#388CF8"
    property color accent2Color: "#7A3FF2"
    property var shelfStops: ["#388CF8", "#7A3FF2", "#FF5F9E"]
    property real radiusFactor: 0.27
    property string dockStyle: "glass"
    property real widgetOpacity: 0.88
    property real fontScale: 1.0
    property string clockText: "--:--"
    property string dateText: ""
    property string searchText: ""
    property string storageText: "Sin datos de disco"
    property real storageRatio: 0
    property string wallpaperPath: ""
    property bool bigScreen: false
    property bool controlCenterOpen: false
    property bool wifiOn: false
    property bool muted: false
    property string wifiState: "Sin datos"
    property string muteState: "Sin datos"
    property bool tvActive: false
    property real iconScale: 1.0
    property bool clockWidgetVisible: true
    property bool storageWidgetVisible: true
    property bool mediaWidgetVisible: true
    property string appliedThemeId: "amanecer-sofia"
    property string appliedThemeName: "Amanecer SofIA"
    property string weatherCity: "Buenos Aires"
    property string weatherText: "Clima: sin datos"

    property string view: "grid"
    property int pageIdx: 0
    property int focusIdx: 0
    property int themeIdx: 0
    property var pages: []
    property var dockAppsList: []

    readonly property bool tierBasic: tier === "basic"
    readonly property int pageSize: 12
    readonly property int cols: bigScreen ? 5 : 4
    readonly property real tilePx: (bigScreen ? 84 : 66) * iconScale
    readonly property color scrimColor: tierBasic ? "#1F2739"
        : Qt.rgba(31 / 255, 39 / 255, 57 / 255,
                  dockStyle === "solid" ? 1.0 : widgetOpacity)

    signal appActivated(var app)
    signal appWindowActivated(var win)
    signal shortcutActivated(string id)
    signal panelToggleRequested
    signal tvToggleRequested
    signal grandeToggleRequested
    signal searchPillRequested
    signal iaRequested
    signal wifiToggleRequested
    signal soundToggleRequested
    signal themePreviewRequested(var theme)
    signal themeApplyRequested(var theme)
    signal welcomeRequested

    function displayOf(a) {
        return (a.name_es && a.name_es !== "") ? a.name_es : (a.name || "")
    }

    function refreshWeather() {
        if (typeof bridge === "undefined" || !bridge
                || typeof bridge.weatherNow !== "function") {
            weatherText = "Clima: sin datos";
            return;
        }
        try {
            var r = JSON.parse(bridge.weatherNow(weatherCity));
            if (r && r.ok)
                weatherText = r.area + ": " + r.temp + "° (sensación " + r.feels + "°) " + r.desc + " · Humedad " + r.humidity + "%";
            else
                weatherText = "Clima: sin datos";
        } catch (e) { weatherText = "Clima: sin datos"; }
    }

    function saveWeather() {
        if (weatherCityField.text !== "") weatherCity = weatherCityField.text;
        if (typeof bridge !== "undefined" && bridge
                && typeof bridge.setPrefValue === "function") {
            try { bridge.setPrefValue("weatherCity", weatherCity); } catch (e) { }
        }
        refreshWeather();
    }

    function tileColorFor(a) {
        if (a && a.tileColor) return a.tileColor
        var id = a && a.id ? a.id : ""
        if (id.indexOf("inicio-desk") >= 0) return "#2F7FE0"
        if (id.indexOf("inicio-ejec") >= 0) return "#5A4BD1"
        if (id.indexOf("inicio-quick") >= 0) return "#2DBE8A"
        if (id.indexOf("inicio-ia") >= 0) return "#7A3FF2"
        var palette = ["#388CF8", "#7A3FF2", "#FF5F9E", "#1FB6D8",
                       "#FF8A3D", "#2DBE8A", "#5A4BD1", "#2F7FE0"]
        var h = 0
        for (var i = 0; i < id.length; i++) h += id.charCodeAt(i)
        return palette[h % palette.length]
    }

    function glyphFor(a) {
        if (!a) return ""
        if (a.id === "inicio-desk") return "E"
        if (a.id === "inicio-ejec") return "▶"
        if (a.id === "inicio-quick") return "P"
        if (a.id === "inicio-ia") return "S"
        return ""
    }

    function runningWindowFor(a) {
        if (!a || !a.id || a.id.indexOf("inicio-") === 0) return null
        var nm = displayOf(a).toLowerCase()
        var idLow = (a.id || "").toLowerCase()
        for (var i = 0; i < runningWindows.length; i++) {
            var w = runningWindows[i]
            var wa = (w.app || "").toLowerCase()
            var wt = (w.title || "").toLowerCase()
            if (wa !== "" && (idLow.indexOf(wa) >= 0 || wa.indexOf(idLow) >= 0))
                return w
            if (nm !== "" && wt.indexOf(nm) >= 0) return w
            if (wa !== "" && nm.indexOf(wa) >= 0) return w
        }
        return null
    }

    function isRunning(a) {
        return runningWindowFor(a) !== null
    }

    function focusApp() {
        if (view !== "grid") return null
        if (focusIdx < 0 || focusIdx >= inicioApps.length) return null
        return inicioApps[focusIdx]
    }

    function rebuildPages() {
        var out = []
        var cur = []
        for (var i = 0; i < inicioApps.length; i++) {
            cur.push(inicioApps[i])
            if (cur.length >= pageSize) {
                out.push(cur)
                cur = []
            }
        }
        if (cur.length > 0 || out.length === 0) out.push(cur)
        pages = out
        if (pageIdx > out.length - 1) pageIdx = Math.max(0, out.length - 1)
        if (focusIdx > inicioApps.length - 1)
            focusIdx = Math.max(0, inicioApps.length - 1)
        syncPageView()
    }

    function syncPageView() {
        if (gridList.currentIndex !== pageIdx)
            gridList.currentIndex = pageIdx
    }

    function goToPage(p) {
        var np = Math.max(0, Math.min(pages.length - 1, p))
        pageIdx = np
        syncPageView()
        // Land focus on the first tile of the new page.
        var start = np * pageSize
        if (focusIdx < start || focusIdx >= start + pageSize)
            focusIdx = Math.min(start, Math.max(0, inicioApps.length - 1))
    }

    function moveKey(dx, dy) {
        if (view === "themes") {
            if (dx !== 0) selectTheme(themeIdx + dx)
            else if (dy !== 0) selectTheme(themeIdx + dy)
            return
        }
        if (view !== "grid" || inicioApps.length === 0) return
        var n = inicioApps.length
        var idx = Math.max(0, Math.min(n - 1, focusIdx))
        if (dy > 0) {
            var down = idx + cols
            var pageStart = pageIdx * pageSize
            var pageEnd = Math.min(pageStart + pageSize - 1, n - 1)
            idx = down > pageEnd ? pageEnd : down
        } else if (dy < 0) {
            var up = idx - cols
            var pageStart2 = pageIdx * pageSize
            idx = up < pageStart2 ? pageStart2 : up
        } else if (dx !== 0) {
            idx = Math.max(0, Math.min(n - 1, idx + dx))
        }
        focusIdx = idx
        var np = Math.floor(idx / pageSize)
        if (np !== pageIdx) {
            pageIdx = np
            syncPageView()
        }
    }

    function openFocused() {
        if (view === "themes") {
            if (themesList.length > 0)
                themeApplyRequested(themesList[themeIdx])
            return
        }
        if (view !== "grid") return
        var a = focusApp()
        if (!a) return
        if (a.id && a.id.indexOf("inicio-") === 0)
            shortcutActivated(a.id)
        else
            appActivated(a)
    }

    function selectTheme(idx) {
        if (themesList.length === 0) return
        themeIdx = Math.max(0, Math.min(themesList.length - 1, idx))
        themePreviewRequested(themesList[themeIdx])
    }

    function buildDock() {
        var wanted = [
            { keys: ["dolphin", "archivos", "files"] },
            { keys: ["firefox"] },
            { keys: ["notas", "note"] },
            { keys: ["musica", "music", "spotify"] },
            { keys: ["fotos", "photo", "gwenview", "eog"] }
        ]
        var out = []
        var used = []
        for (var wd = 0; wd < wanted.length; wd++) {
            var found = null
            for (var i = 0; i < allApps.length && !found; i++) {
                var a = allApps[i]
                var hay = ((a.id || "") + " " + (a.name || "") + " "
                           + (a.name_es || "")).toLowerCase()
                var taken = false
                for (var u = 0; u < used.length; u++) {
                    if (used[u] === a) { taken = true; break }
                }
                if (taken) continue
                for (var k = 0; k < wanted[wd].keys.length; k++) {
                    if (hay.indexOf(wanted[wd].keys[k]) >= 0) { found = a; break }
                }
            }
            if (found) {
                out.push(found)
                used.push(found)
            }
        }
        dockAppsList = out
    }

    function findAppByKeys(keys) {
        for (var i = 0; i < allApps.length; i++) {
            var a = allApps[i]
            var hay = ((a.id || "") + " " + (a.name || "") + " "
                       + (a.name_es || "")).toLowerCase()
            for (var k = 0; k < keys.length; k++) {
                if (hay.indexOf(keys[k]) >= 0) return a
            }
        }
        return null
    }

    onInicioAppsChanged: rebuildPages()
    onAllAppsChanged: buildDock()
    Component.onCompleted: {
        rebuildPages()
        buildDock()
        if (typeof bridge !== "undefined" && bridge
                && typeof bridge.prefValue === "function") {
            try {
                var wc = bridge.prefValue("weatherCity");
                if (wc) weatherCity = wc;
            } catch (e) { }
        }
        weatherCityField.text = weatherCity
        refreshWeather()
    }

    Timer {
        interval: 30 * 60 * 1000; running: true; repeat: true
        onTriggered: homeRoot.refreshWeather()
    }

    // Mouse wheel pages the app grid (live-demo defect 2026-12-15:
    // "no baja en la pantalla principal" — the paged grid had no
    // wheel affordance at all). NoButton MouseArea sits behind the
    // tiles; unaccepted wheel events propagate up to it.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: {
            if (homeRoot.view !== "grid" || homeRoot.pages.length === 0)
                return;
            if (wheel.angleDelta.y < 0)
                homeRoot.pageIdx = Math.min(homeRoot.pages.length - 1,
                                            homeRoot.pageIdx + 1);
            else if (wheel.angleDelta.y > 0)
                homeRoot.pageIdx = Math.max(0, homeRoot.pageIdx - 1);
            wheel.accepted = true;
        }
    }

    // ---- Background: flat gradient always; wallpaper image only
    // above Basic (DESIGN SS8: Basic keeps a static gradient). ----
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: homeRoot.shelfStops.length > 0
                       ? Qt.darker(homeRoot.shelfStops[0], 1.6) : "#131B30"
            }
            GradientStop {
                position: 0.55
                color: homeRoot.shelfStops.length > 1
                       ? Qt.darker(homeRoot.shelfStops[1], 1.8) : "#0E1527"
            }
            GradientStop {
                position: 1.0
                color: homeRoot.shelfStops.length > 2
                       ? Qt.darker(homeRoot.shelfStops[2], 1.8) : "#17102E"
            }
        }
    }
    Image {
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        source: (!homeRoot.tierBasic && homeRoot.wallpaperPath !== "")
                ? ("file://" + homeRoot.wallpaperPath) : ""
        visible: status === Image.Ready
    }
    Rectangle {
        anchors.fill: parent
        color: "#0B1220"
        opacity: homeRoot.tierBasic ? 0.35 : 0.45
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        // ---- At-a-Glance + live pill ----
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                visible: homeRoot.clockWidgetVisible
                spacing: 1
                Text {
                    text: homeRoot.dateText
                    color: "white"
                    font.pixelSize: Math.round(18 * homeRoot.fontScale)
                    font.bold: true
                    font.family: "Sans Serif"
                }
                Text {
                    text: homeRoot.clockText
                    color: "white"
                    font.pixelSize: Math.round(27 * homeRoot.fontScale)
                    font.bold: true
                    font.family: "Sans Serif"
                }
                Text {
                    text: homeRoot.weatherText
                    color: "#B8C2D9"
                    font.pixelSize: 12
                    font.family: "Sans Serif"
                    elide: Text.ElideRight; maximumLineCount: 1
                }
                RowLayout {
                    spacing: 6
                    Rectangle {
                        Layout.preferredWidth: 180; Layout.preferredHeight: 30; radius: 10
                        color: "#1B2436"
                        border.color: "#2B364E"; border.width: 1
                        TextField {
                            id: weatherCityField
                            anchors.fill: parent
                            anchors.leftMargin: 10; anchors.rightMargin: 10
                            verticalAlignment: Text.AlignVCenter
                            background: Rectangle { color: "transparent" }
                            color: "white"; font.pixelSize: 12; font.family: "Sans Serif"
                            placeholderText: "Ciudad para el clima"
                            placeholderTextColor: "#8FA0BE"
                            selectByMouse: true
                            onAccepted: homeRoot.saveWeather()
                        }
                    }
                    Rectangle {
                        Layout.preferredWidth: 76; Layout.preferredHeight: 30; radius: 10
                        color: "#283044"
                        border.color: "#2B364E"; border.width: 1
                        Text {
                            anchors.centerIn: parent; text: "Guardar"
                            color: "white"; font.pixelSize: 12; font.bold: true
                            font.family: "Sans Serif"
                        }
                        MouseArea {
                            anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: homeRoot.saveWeather()
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Live pill: honest static text (no media bridge in v1).
            Rectangle {
                Layout.preferredWidth: 360
                Layout.preferredHeight: 40
                radius: 20
                color: "#0D1424"
                border.color: homeRoot.accentColor
                border.width: 1
                opacity: 0.92
                Text {
                    anchors.centerIn: parent
                    text: "Sin reproducción · abrí Música"
                    color: "white"
                    font.pixelSize: Math.round(13 * homeRoot.fontScale)
                    font.family: "Sans Serif"
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var m = homeRoot.findAppByKeys(["musica", "music", "spotify", "video", "reproductor"])
                        if (m !== null) homeRoot.appActivated(m)
                        else homeRoot.shortcutActivated("inicio-music")
                    }
                }
            }

            Item { Layout.fillWidth: true }
        }

        // ---- Widgets row (real state only) ----
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: homeRoot.bigScreen ? 104 : 88
            spacing: 12

            Rectangle {
                visible: homeRoot.mediaWidgetVisible
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 22
                color: homeRoot.scrimColor
                border.color: "#33FFFFFF"; border.width: 1
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 14; spacing: 4
                    Text {
                        text: "Música"
                        color: "white"; font.pixelSize: 15; font.bold: true
                        font.family: "Sans Serif"
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "Sin reproducción · abrí Música"
                        color: "#B8C2D9"; font.pixelSize: 12
                        font.family: "Sans Serif"
                        elide: Text.ElideRight; maximumLineCount: 1
                    }
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var m2 = homeRoot.findAppByKeys(["musica", "music", "spotify"])
                        if (m2 !== null) homeRoot.appActivated(m2)
                        else homeRoot.shortcutActivated("inicio-music")
                    }
                }
            }

            Rectangle {
                visible: homeRoot.storageWidgetVisible
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 22
                color: homeRoot.scrimColor
                border.color: "#33FFFFFF"; border.width: 1
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 14; spacing: 6
                    Text {
                        text: "Almacenamiento"
                        color: "white"; font.pixelSize: 15; font.bold: true
                        font.family: "Sans Serif"
                    }
                    Text {
                        Layout.fillWidth: true
                        text: homeRoot.storageText
                        color: "#B8C2D9"; font.pixelSize: 12
                        font.family: "Sans Serif"
                        elide: Text.ElideRight; maximumLineCount: 1
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 8
                        radius: 4
                        color: "#283044"
                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: parent.width * homeRoot.storageRatio
                            radius: 4
                            color: homeRoot.accentColor
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 22
                color: homeRoot.scrimColor
                border.color: "#33FFFFFF"; border.width: 1
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 14; spacing: 4
                    Text {
                        text: "En ejecución"
                        color: "white"; font.pixelSize: 15; font.bold: true
                        font.family: "Sans Serif"
                    }
                    Text {
                        Layout.fillWidth: true
                        text: homeRoot.runningWindows.length === 0
                              ? "Nada abierto ahora"
                              : (homeRoot.runningWindows.length
                                 + (homeRoot.runningWindows.length === 1
                                    ? " ventana abierta" : " ventanas abiertas"))
                        color: "#B8C2D9"; font.pixelSize: 12
                        font.family: "Sans Serif"
                        elide: Text.ElideRight; maximumLineCount: 1
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: homeRoot.runningWindows.length > 0
                        text: homeRoot.runningWindows.length > 0
                              ? homeRoot.runningWindows[0].title : ""
                        color: "#8FA0BE"; font.pixelSize: 11
                        font.family: "Sans Serif"
                        elide: Text.ElideRight; maximumLineCount: 1
                    }
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: homeRoot.shortcutActivated("inicio-ejec")
                }
            }
        }

        // ---- View switch ----
        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "INICIO"
                color: "#B8C2D9"
                font.pixelSize: Math.round(12 * homeRoot.fontScale)
                font.bold: true
                font.family: "Sans Serif"
            }
            Item { Layout.fillWidth: true }
            Rectangle {
                Layout.preferredWidth: 300
                Layout.preferredHeight: 34
                radius: 17
                color: "#151C2B"
                border.color: "#2B364E"; border.width: 1
                Rectangle {
                    x: homeRoot.view === "grid" ? 3
                        : (homeRoot.view === "library" ? 101 : 199)
                    y: 3; width: 98; height: 28; radius: 14
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: homeRoot.accentColor }
                        GradientStop { position: 1.0; color: homeRoot.accent2Color }
                    }
                    Behavior on x {
                        NumberAnimation {
                            duration: homeRoot.tierBasic ? 0 : 160
                            easing.type: Easing.OutCubic
                        }
                    }
                }
                Row {
                    anchors.fill: parent
                    Repeater {
                        model: [
                            { id: "grid", label: "Inicio" },
                            { id: "library", label: "Biblioteca" },
                            { id: "themes", label: "Temas" }
                        ]
                        delegate: Item {
                            width: 100; height: 34
                            Text {
                                anchors.centerIn: parent
                                text: modelData.label
                                color: homeRoot.view === modelData.id ? "white" : "#B8C2D9"
                                font.pixelSize: 12
                                font.bold: homeRoot.view === modelData.id
                                font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: homeRoot.view = modelData.id
                            }
                        }
                    }
                }
            }
        }

        // ---- Paged grid / Biblioteca / Temas ----
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: gridList
                anchors.fill: parent
                orientation: ListView.Horizontal
                spacing: 0
                clip: true
                ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded; height: 12; minimumSize: 0.18; anchors.bottom: parent.bottom; anchors.bottomMargin: 2; background: Rectangle { implicitHeight: 12; radius: 6; color: "#1B2436" } contentItem: Rectangle { implicitHeight: 8; radius: 4; color: parent.pressed ? "#FFFFFF" : "#5A6E96" } }
                snapMode: ListView.SnapOneItem
                boundsBehavior: Flickable.StopAtBounds
                model: homeRoot.pages
                currentIndex: homeRoot.pageIdx
                visible: homeRoot.view === "grid"
                cacheBuffer: 200
                onCurrentIndexChanged: {
                    if (currentIndex !== homeRoot.pageIdx)
                        homeRoot.pageIdx = currentIndex
                }
                delegate: Item {
                    width: gridList.width
                    height: gridList.height
                    readonly property var pageApps: modelData
                    readonly property int pageNo: index
                    Flow {
                        anchors.fill: parent
                        spacing: 0
                        Repeater {
                            model: pageApps
                            delegate: Item {
                                width: gridList.width / homeRoot.cols
                                height: gridList.height / 3
                                readonly property int globalIdx: pageNo * homeRoot.pageSize + index
                                SquircleTile {
                                    anchors.centerIn: parent
                                    appName: homeRoot.displayOf(modelData)
                                    iconName: modelData.icon ? modelData.icon : ""
                                    glyphText: homeRoot.glyphFor(modelData)
                                    tileColor: homeRoot.tileColorFor(modelData)
                                    accentColor: homeRoot.accentColor
                                    tier: homeRoot.tier
                                    radiusFactor: homeRoot.radiusFactor
                                    labelScale: homeRoot.fontScale
                                    tileSize: homeRoot.tilePx
                                    focused: homeRoot.view === "grid"
                                             && globalIdx === homeRoot.focusIdx
                                    running: homeRoot.isRunning(modelData)
                                    onHovered: homeRoot.focusIdx = globalIdx
                                    onActivated: {
                                        homeRoot.focusIdx = globalIdx
                                        if (modelData.id && modelData.id.indexOf("inicio-") === 0)
                                            homeRoot.shortcutActivated(modelData.id)
                                        else
                                            homeRoot.appActivated(modelData)
                                    }
                                }
                            }
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: pageApps.length === 0
                        text: "Sin aplicaciones para mostrar."
                        color: "#B8C2D9"; font.pixelSize: 14
                        font.family: "Sans Serif"
                    }
                }
            }

            AppLibraryView {
                anchors.fill: parent
                visible: homeRoot.view === "library"
                apps: homeRoot.allApps
                tier: homeRoot.tier
                radiusFactor: homeRoot.radiusFactor
                fontScale: homeRoot.fontScale
                onAppActivated: homeRoot.appActivated(app)
            }

            Item {
                anchors.fill: parent
                visible: homeRoot.view === "themes"

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 10

                    Text {
                        Layout.fillWidth: true
                        text: "Tema aplicado: " + homeRoot.appliedThemeName
                              + " · tocar o moverse previsualiza; Enter aplica."
                        color: "#B8C2D9"; font.pixelSize: 13
                        font.family: "Sans Serif"
                        wrapMode: Text.Wrap
                    }

                    ListView {
                        id: themeStrip
                        Layout.fillWidth: true
                        Layout.preferredHeight: 168
                        orientation: ListView.Horizontal
                        spacing: 14
                        clip: true
                        ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded; height: 12; minimumSize: 0.18; anchors.bottom: parent.bottom; anchors.bottomMargin: 2; background: Rectangle { implicitHeight: 12; radius: 6; color: "#1B2436" } contentItem: Rectangle { implicitHeight: 8; radius: 4; color: parent.pressed ? "#FFFFFF" : "#5A6E96" } }
                        boundsBehavior: Flickable.StopAtBounds
                        model: homeRoot.themesList
                        currentIndex: homeRoot.themeIdx
                        delegate: ThemeCard {
                            themeObj: modelData
                            selected: index === homeRoot.themeIdx
                            applied: modelData.id === homeRoot.appliedThemeId
                            tier: homeRoot.tier
                            fontScale: homeRoot.fontScale
                            onHovered: homeRoot.selectTheme(index)
                            onClicked: homeRoot.selectTheme(index)
                        }
                        onCurrentIndexChanged: {
                            if (currentIndex !== homeRoot.themeIdx)
                                homeRoot.selectTheme(currentIndex)
                        }
                    }

                    RowLayout {
                        spacing: 10
                        Rectangle {
                            Layout.preferredWidth: 170
                            Layout.preferredHeight: 42
                            radius: 14
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: homeRoot.accentColor }
                                GradientStop { position: 1.0; color: homeRoot.accent2Color }
                            }
                            Text {
                                anchors.centerIn: parent
                                text: "Aplicar tema"
                                color: "white"; font.pixelSize: 14; font.bold: true
                                font.family: "Sans Serif"
                            }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (homeRoot.themesList.length > 0)
                                        homeRoot.themeApplyRequested(
                                            homeRoot.themesList[homeRoot.themeIdx])
                                }
                            }
                        }
                        Text {
                            text: "Crear uno nuevo: pedilo en SofIA («creá un tema…»)."
                            color: "#8FA0BE"; font.pixelSize: 12
                            font.family: "Sans Serif"
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
            }
        }

        // ---- Page dots + arrows ----
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            visible: homeRoot.view === "grid"
            spacing: 10

            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                width: 34; height: 24; radius: 12
                color: "#283044"; border.color: "#2B364E"; border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: "‹"; color: "white"; font.pixelSize: 18
                    font.family: "Sans Serif"
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: homeRoot.goToPage(homeRoot.pageIdx - 1)
                }
            }
            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: 8
                Repeater {
                    model: homeRoot.pages.length
                    delegate: Rectangle {
                        width: index === homeRoot.pageIdx ? 22 : 9
                        height: 9; radius: 4.5
                        anchors.verticalCenter: parent.verticalCenter
                        color: index === homeRoot.pageIdx
                               ? homeRoot.accentColor : "#5A6B8A"
                        Behavior on width {
                            NumberAnimation {
                                duration: homeRoot.tierBasic ? 0 : 160
                                easing.type: Easing.OutCubic
                            }
                        }
                        Accessible.name: "Página " + (index + 1) + " de " + homeRoot.pages.length
                        MouseArea {
                            anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: homeRoot.goToPage(index)
                        }
                    }
                }
            }
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                width: 34; height: 24; radius: 12
                color: "#283044"; border.color: "#2B364E"; border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: "›"; color: "white"; font.pixelSize: 18
                    font.family: "Sans Serif"
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: homeRoot.goToPage(homeRoot.pageIdx + 1)
                }
            }
        }

        // ---- Search pill (shared TopBar field; this pill focuses it) ----
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Math.min(parent.width - 40, 680)
            Layout.preferredHeight: 48
            radius: 24
            color: "#FFFFFF"
            border.color: homeRoot.accentColor; border.width: 1
            Text {
                anchors.left: parent.left
                anchors.leftMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                text: homeRoot.searchText !== ""
                      ? homeRoot.searchText : "Buscar apps o archivos…"
                color: homeRoot.searchText !== "" ? "#16214A" : "#5A6B8A"
                font.pixelSize: 14
                font.family: "Sans Serif"
                elide: Text.ElideRight
                width: parent.width - 220
            }
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: chipLabel.implicitWidth + 24
                height: 32; radius: 16
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: homeRoot.accentColor }
                    GradientStop { position: 1.0; color: homeRoot.accent2Color }
                }
                Text {
                    id: chipLabel
                    anchors.centerIn: parent
                    text: "Preguntale a SofIA"
                    color: "white"; font.pixelSize: 12; font.bold: true
                    font.family: "Sans Serif"
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: homeRoot.iaRequested()
                }
            }
            MouseArea {
                anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: homeRoot.searchPillRequested()
            }
        }

        // ---- Dock ----
        HomeDock {
            Layout.alignment: Qt.AlignHCenter
            dockApps: homeRoot.dockAppsList
            runningWindows: homeRoot.runningWindows
            tier: homeRoot.tier
            accentColor: homeRoot.accentColor
            radiusFactor: homeRoot.radiusFactor
            dockStyle: homeRoot.dockStyle
            widgetOpacity: homeRoot.widgetOpacity
            fontScale: homeRoot.fontScale
            runningFor: homeRoot.isRunning
            windowForId: homeRoot.runningWindowFor
            onAppActivated: homeRoot.appActivated(app)
            onAppWindowActivated: homeRoot.appWindowActivated(win)
            onPanelToggled: homeRoot.panelToggleRequested()
            onTvToggled: homeRoot.tvToggleRequested()
            onGrandeToggled: homeRoot.grandeToggleRequested()
        }
    }

    // ---- Control Center overlay (non-modal, top-right origin) ----
    ControlCenter {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 10
        anchors.rightMargin: 10
        z: 40
        visible: homeRoot.controlCenterOpen
        tier: homeRoot.tier
        accentColor: homeRoot.accentColor
        wifiOn: homeRoot.wifiOn
        muted: homeRoot.muted
        wifiState: homeRoot.wifiState
        muteState: homeRoot.muteState
        tvActive: homeRoot.tvActive
        fontScale: homeRoot.fontScale
        onWifiToggled: homeRoot.wifiToggleRequested()
        onSoundToggled: homeRoot.soundToggleRequested()
        onTvToggled: homeRoot.tvToggleRequested()
        onIaOpened: homeRoot.iaRequested()
        onThemeOpened: {
            homeRoot.view = "themes"
            homeRoot.panelToggleRequested()
        }
        onWelcomeOpened: homeRoot.welcomeRequested()
        onCloseRequested: homeRoot.panelToggleRequested()
    }
}
