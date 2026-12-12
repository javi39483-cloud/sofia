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
    height: 656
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

    readonly property color sofiaBlue: "#388CF8"
    readonly property color sofiaViolet: "#7A3FF2"
    readonly property color inkText: "#FFFFFF"
    readonly property color subText: "#B8C2D9"
    readonly property color faintText: "#8FA0BE"
    readonly property color cardColor: "#1F2739"
    readonly property color cardBorder: "#2B364E"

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
        var q = search.text.toLowerCase();
        var out = [];
        for (var i = 0; i < allApps.length; i++) {
            var a = allApps[i];
            var hay = (a.id + " " + a.name + " " + (a.name_es ? a.name_es : "")).toLowerCase();
            if (q === "" || hay.indexOf(q) >= 0) out.push(a);
        }
        filtered = out;
        grid.currentIndex = out.length > 0 ? 0 : -1;
    }

    function launchCurrent() {
        if (filtered.length === 0 || grid.currentIndex < 0) return;
        var a = filtered[Math.min(grid.currentIndex, filtered.length - 1)];
        bridge.launchApp(a.id);
        Qt.quit();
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

    function updateFileRouting() {
        var q = search.text;
        var show = filesOnly || (q.trim() !== "" &&
                     (looksLikeFileQuery(q) || filtered.length === 0));
        filesActive = show;
        if (show) fileTimer.restart(); else fileResults = [];
    }

    // Extractive local summary: first lines of a text file, labelled
    // honestly. Real OpenCode summarisation lands in Task 12.
    function openSummary(file) {
        summaryTitle = file.name;
        var lower = file.name.toLowerCase();
        var exts = [".txt", ".md", ".log", ".json", ".py", ".sh", ".csv",
                    ".ini", ".conf", ".js", ".c", ".cpp", ".h", ".html"];
        var ok = false;
        for (var i = 0; i < exts.length; i++)
            if (lower.indexOf(exts[i], lower.length - exts[i].length) >= 0) ok = true;
        if (!ok) {
            summaryBody = "Vista previa no disponible para este formato.\nEl resumen con IA llegar\u00e1 en la Task 12 (OpenCode).";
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
                        + "El resumen con IA llegar\u00e1 en la Task 12 (OpenCode).";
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
            statusLine.text = "Modelo cargado: " + d.count + " aplicaciones (apps.json).";
        } catch (e) {
            statusLine.text = "apps.json no se pudo interpretar: " + e;
        }
        applyFilter();
    }

    Shortcut {
        sequences: ["Esc"]
        context: Qt.WindowShortcut
        onActivated: Qt.quit()
    }

    Timer {
        id: fileTimer
        interval: 450; running: false; repeat: false
        onTriggered: root.runFileSearch(root.extractCoreTerm(search.text))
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
        loadApps();
        loadOsRelease();
        bridge.refreshStates();
        search.forceActiveFocus();
    }

    Rectangle {
        id: shellCard
        anchors.fill: parent
        radius: 24
        color: "#E8171E2E"
        border.color: "#33FFFFFF"
        border.width: 1
        clip: true

        // ---- Gradient header band (SofIA identity) ----
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 104
            gradient: Gradient {
                GradientStop { position: 0.0; color: root.sofiaBlue }
                GradientStop { position: 1.0; color: root.sofiaViolet }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 16

            // ---- Header: brand, clock/date widget, close ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 16

                Rectangle {
                    Layout.preferredWidth: 48; Layout.preferredHeight: 48; radius: 16
                    color: "#FFFFFF"
                    border.color: "#59FFFFFF"; border.width: 2
                    Text {
                        anchors.centerIn: parent
                        text: "S"; color: root.sofiaViolet; font.pixelSize: 26; font.bold: true
                        font.family: "Sans Serif"
                    }
                }

                ColumnLayout {
                    spacing: 4
                    Text {
                        text: "SofIA"; color: root.inkText
                        font.pixelSize: 24; font.bold: true; font.family: "Sans Serif"
                    }
                    Text {
                        text: "Aplicaciones y ajustes r\u00e1pidos"
                        color: "#E8EEFF"; font.pixelSize: 13; font.family: "Sans Serif"
                    }
                }

                Item { Layout.fillWidth: true }

                ColumnLayout {
                    spacing: 4
                    Text {
                        Layout.alignment: Qt.AlignRight
                        text: root.clockText; color: root.inkText
                        font.pixelSize: 26; font.bold: true; font.family: "Sans Serif"
                    }
                    Text {
                        Layout.alignment: Qt.AlignRight
                        text: root.dateText; color: "#E8EEFF"
                        font.pixelSize: 12; font.family: "Sans Serif"
                    }
                }

                Rectangle {
                    id: closeBtn
                    Layout.preferredWidth: 44; Layout.preferredHeight: 44; radius: 16
                    color: closeMouse.pressed ? "#66FFFFFF" : (closeMouse.containsMouse ? "#4DFFFFFF" : "#26FFFFFF")
                    border.color: closeBtn.activeFocus ? "#6AA6FF" : "#59FFFFFF"
                    border.width: closeBtn.activeFocus ? 2 : 1
                    activeFocusOnTab: true
                    Text {
                        anchors.centerIn: parent
                        text: "\u00d7"; color: root.inkText; font.pixelSize: 22
                        font.family: "Sans Serif"
                    }
                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Qt.quit()
                    }
                    Keys.onReturnPressed: Qt.quit()
                    Keys.onEnterPressed: Qt.quit()
                }
            }

            // ---- Segmented page switch ----
            Rectangle {
                Layout.preferredWidth: 532; Layout.preferredHeight: 44; radius: 16
                color: "#151C2B"; border.color: root.cardBorder; border.width: 1

                Rectangle {
                    x: root.page === "apps" ? 4 : (root.page === "quick" ? 180 : 356)
                    y: 4; width: 172; height: 36; radius: 12
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: root.sofiaBlue }
                        GradientStop { position: 1.0; color: root.sofiaViolet }
                    }
                    Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                }
                Row {
                    anchors.fill: parent
                    Item {
                        width: 176; height: 44
                        Text {
                            anchors.centerIn: parent; text: "Aplicaciones"
                            color: root.page === "apps" ? "white" : root.subText
                            font.pixelSize: 15; font.bold: root.page === "apps"
                            font.family: "Sans Serif"
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.page = "apps"; search.forceActiveFocus(); }
                        }
                    }
                    Item {
                        width: 176; height: 44
                        Text {
                            anchors.centerIn: parent; text: "Panel r\u00e1pido"
                            color: root.page === "quick" ? "white" : root.subText
                            font.pixelSize: 15; font.bold: root.page === "quick"
                            font.family: "Sans Serif"
                        }
                        MouseArea {
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.page = "quick"; bridge.refreshStates(); }
                        }
                    }
                    Item {
                        width: 176; height: 44
                        Text {
                            anchors.centerIn: parent; text: "Acerca de"
                            color: root.page === "about" ? "white" : root.subText
                            font.pixelSize: 15; font.bold: root.page === "about"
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

                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 52; radius: 20
                        color: "#283044"
                        border.color: search.activeFocus ? root.sofiaBlue : "#1F2A3D"
                        border.width: search.activeFocus ? 2 : 1
                        Text {
                            x: 16; anchors.verticalCenter: parent.verticalCenter
                            text: "Buscar:"; color: root.faintText
                            font.pixelSize: 14; font.family: "Sans Serif"
                        }
                        TextField {
                            id: search
                            anchors.fill: parent
                            anchors.leftMargin: 84; anchors.rightMargin: 16
                            verticalAlignment: Text.AlignVCenter
                            background: Rectangle { color: "transparent" }
                            color: root.inkText
                            font.pixelSize: 16; font.family: "Sans Serif"
                            placeholderText: "Buscar apps o archivos\u2026 (ej.: spot, mi documento presupuesto)"
                            placeholderTextColor: root.faintText
                            selectByMouse: true
                            onTextChanged: { root.applyFilter(); root.updateFileRouting(); }
                            onAccepted: root.launchCurrent()
                            Keys.onEscapePressed: Qt.quit()
                            Keys.onDownPressed: {
                                if (root.filtered.length > 0) grid.forceActiveFocus();
                            }
                        }
                    }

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

                    GridView {
                        id: grid
                        visible: !root.filesOnly
                        Layout.fillWidth: true; Layout.fillHeight: true
                        cellWidth: 136; cellHeight: 134
                        clip: true
                        model: root.filtered
                        currentIndex: 0
                        focus: false
                        preferredHighlightBegin: 8
                        highlightMoveDuration: 120

                        delegate: Item {
                            width: 136; height: 134
                            property var appData: modelData

                            Rectangle {
                                anchors.centerIn: parent
                                width: 120; height: 118; radius: 18
                                color: (GridView.isCurrentItem && grid.activeFocus) ? "#2A3B66"
                                      : (tileMouse.containsMouse ? "#26324A" : "#1F2739")
                                border.color: GridView.isCurrentItem ? "#6AA6FF" : "#2B364E"
                                border.width: GridView.isCurrentItem ? 2 : 1
                                scale: tileMouse.pressed ? 0.97 : 1.0
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                                Column {
                                    anchors.centerIn: parent; width: 104; spacing: 8

                                    Rectangle {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: 56; height: 56; radius: 16
                                        color: "#24365E"

                                        Image {
                                            id: appIcon
                                            anchors.centerIn: parent
                                            width: 44; height: 44
                                            fillMode: Image.PreserveAspectFit
                                            source: appData.icon !== "" ? ("image://icon/" + appData.icon) : ""
                                            onStatusChanged: {
                                                if (status === Image.Error && appData.icon !== "") {
                                                    if (source.toString().indexOf("image://icon/") === 0)
                                                        source = "file:///usr/share/icons/hicolor/48x48/apps/" + appData.icon + ".png";
                                                }
                                            }
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            visible: appIcon.status === Image.Error
                                            text: root.displayName(appData).charAt(0)
                                            color: "white"; font.pixelSize: 24; font.bold: true
                                            font.family: "Sans Serif"
                                        }
                                    }

                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: 104
                                        text: root.displayName(appData)
                                        color: root.inkText; font.pixelSize: 13
                                        font.family: "Sans Serif"
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.Wrap; maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: tileMouse
                                    anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: { grid.currentIndex = index; grid.forceActiveFocus(); }
                                    onClicked: {
                                        grid.currentIndex = index;
                                        bridge.launchApp(appData.id);
                                        Qt.quit();
                                    }
                                }
                            }
                        }

                        Keys.onReturnPressed: root.launchCurrent()
                        Keys.onEnterPressed: root.launchCurrent()
                        Keys.onEscapePressed: Qt.quit()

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

            // ---- Page: quick panel (only verified real toggles) ----
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: root.page === "quick"

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 16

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
                    text: "\u2191\u2193\u2190\u2192 Moverse \u00b7 Enter Abrir \u00b7 Esc Cerrar"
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
                            text: "Resumen autom\u00e1tico local (primeras l\u00edneas; archivos de m\u00e1s de 1 MiB no se cargan). Sin IA generativa todav\u00eda: el resumen real con OpenCode llega en la Task 12."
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
                            text: "Por ahora es una agrupaci\u00f3n autom\u00e1tica local por reglas (determinista). La organizaci\u00f3n con IA real, con OpenCode, llega en la Task 12."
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
