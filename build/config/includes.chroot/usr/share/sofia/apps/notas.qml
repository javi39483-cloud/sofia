import QtQuick 2.15
import QtQuick.Window 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

// Sofia Notas (Task 6/7): single-note editor. Launched through the
// sofia-shell QML host; persistence uses the bridge file helpers
// (readTextFile/writeTextFile, home-confined) on the XDG Documents
// dir: <Documents>/notas.txt ("~/Documentos/notas.txt" in es_ES).
// Saves are debounced (800ms after typing stops) and also flushed
// on Esc/close. Restored on open.
Window {
    id: root
    visible: true
    width: 640
    height: 500
    x: Screen.width / 2 - width / 2
    y: Screen.height / 2 - height / 2
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "Notas"

    readonly property color sofiaBlue: "#388CF8"
    readonly property color sofiaViolet: "#7A3FF2"
    readonly property color inkText: "#FFFFFF"
    readonly property color subText: "#B8C2D9"
    readonly property color faintText: "#8FA0BE"
    readonly property color cardColor: "#1F2739"
    readonly property color cardBorder: "#2B364E"

    property string notePath: ""
    property string statusText: "Sin guardar"
    property bool loading: true

    function bridgeOk() {
        return typeof bridge !== "undefined" && bridge;
    }

    function resolvePath() {
        if (bridgeOk() && typeof bridge.documentsDir === "function")
            return bridge.documentsDir() + "/notas.txt";
        var home = (bridgeOk() && typeof bridge.homeDir === "function")
                 ? bridge.homeDir() : "";
        return home !== "" ? home + "/Documentos/notas.txt" : "";
    }

    function saveNow() {
        if (loading || notePath === "") return;
        if (bridgeOk() && typeof bridge.writeTextFile === "function") {
            var ok = bridge.writeTextFile(notePath, area.text);
            statusText = ok ? "Guardada \u00b7 " + notePath : "No se pudo guardar";
        } else {
            statusText = "Sin guardado (sin bridge)";
        }
    }

    function loadNow() {
        notePath = resolvePath();
        loading = true;
        if (bridgeOk() && typeof bridge.readTextFile === "function" &&
            notePath !== "") {
            var t = bridge.readTextFile(notePath);
            if (t !== "") area.text = t;
        }
        loading = false;
        statusText = notePath !== "" ? notePath : "Ruta no disponible";
    }

    Timer {
        id: saveTimer
        interval: 800; running: false; repeat: false
        onTriggered: root.saveNow()
    }

    function closeAndSave() {
        root.saveNow();
        Qt.quit();
    }

    // Task 12: open the Shell IA panel with this note as context.
    // Full text if <= 2000 chars; honest truncation note otherwise.
    function openIa() {
        root.saveNow();
        var txt = area.text;
        var preset = "";
        if (txt.length <= 2000) {
            preset = "Resume y mejora esta nota:\n" + txt;
        } else {
            preset = "Resume esta nota (recortada a los primeros 2000 caracteres):\n" + txt.substring(0, 2000);
            root.statusText = "Nota larga: se envian los primeros 2000 caracteres a SofIA.";
        }
        if (bridgeOk() && typeof bridge.openIaPanel === "function" &&
            typeof bridge.documentsDir === "function") {
            bridge.openIaPanel(bridge.documentsDir(), preset);
        }
        root.closeAndSave();
    }

    Rectangle {
        anchors.fill: parent
        radius: 24
        color: "#F2171E2E"
        border.color: "#33FFFFFF"
        border.width: 1
        clip: true

        Rectangle {
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            height: 64
            gradient: Gradient {
                GradientStop { position: 0.0; color: root.sofiaBlue }
                GradientStop { position: 1.0; color: root.sofiaViolet }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 16

            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                ColumnLayout {
                    spacing: 0
                    Text {
                        text: "Notas"; color: root.inkText
                        font.pixelSize: 22; font.bold: true; font.family: "Sans Serif"
                    }
                    Text {
                        text: "Una nota, guardada sola"
                        color: "#E8EEFF"; font.pixelSize: 12; font.family: "Sans Serif"
                    }
                }
                Item { Layout.fillWidth: true }
                Rectangle {
                    Layout.preferredWidth: 40; Layout.preferredHeight: 40; radius: 16
                    color: closeMouse.pressed ? "#66FFFFFF" : (closeMouse.containsMouse ? "#4DFFFFFF" : "#26FFFFFF")
                    border.color: "#59FFFFFF"; border.width: 1
                    Text {
                        anchors.centerIn: parent
                        text: "\u00d7"; color: root.inkText; font.pixelSize: 20
                        font.family: "Sans Serif"
                    }
                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.closeAndSave()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true; Layout.fillHeight: true; radius: 20
                color: "#151C2B"
                border.color: area.activeFocus ? root.sofiaBlue : root.cardBorder
                border.width: area.activeFocus ? 2 : 1
                clip: true

                TextArea {
                    id: area
                    anchors.fill: parent; anchors.margins: 16
                    color: root.inkText
                    font.pixelSize: 16; font.family: "Sans Serif"
                    wrapMode: TextEdit.Wrap
                    placeholderText: "Escribe aqu\u00ed tu nota\u2026"
                    placeholderTextColor: root.faintText
                    selectByMouse: true
                    background: Rectangle { color: "transparent" }
                    onTextChanged: {
                        if (!root.loading) {
                            root.statusText = "Escribiendo\u2026";
                            saveTimer.restart();
                        }
                    }
                    Keys.onEscapePressed: root.closeAndSave()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                Text {
                    Layout.fillWidth: true
                    text: root.statusText
                    color: root.faintText; font.pixelSize: 12; font.family: "Sans Serif"
                    maximumLineCount: 1; elide: Text.ElideMiddle
                }
                Rectangle {
                    Layout.preferredWidth: 170; Layout.preferredHeight: 34; radius: 14
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: root.sofiaBlue }
                        GradientStop { position: 1.0; color: root.sofiaViolet }
                    }
                    border.color: root.cardBorder; border.width: 1
                    Text {
                        anchors.centerIn: parent
                        text: "Preguntar a SofIA"; color: "white"
                        font.pixelSize: 13; font.bold: true; font.family: "Sans Serif"
                    }
                    MouseArea {
                        id: iaBtnMouse
                        anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openIa()
                    }
                }
                Text {
                    text: "Esc cerrar y guardar"
                    color: root.faintText; font.pixelSize: 12; font.family: "Sans Serif"
                }
            }
        }
    }

    Component.onCompleted: {
        root.loadNow();
        area.forceActiveFocus();
    }
}
