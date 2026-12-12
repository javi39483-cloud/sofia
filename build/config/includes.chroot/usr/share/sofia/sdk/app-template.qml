import QtQuick 2.15
import QtQuick.Window 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

// Sofia SDK · Plantilla de app de 1 archivo (Task 12).
// Copiala a ~/.local/share/sofia/apps/<tu-app>.qml, cambia titulo y
// contenido, y crea su .desktop de usuario (ver recipe.md). Se lanza
// con el host sofia-shell: /usr/bin/sofia-shell <este-archivo.qml>
// Tokens visuales: sofiaBlue #388CF8, violet #7A3FF2, card #1F2739,
// ventana sin marco, esquinas r24 (igual que Notas/Calculadora).
// Persistencia: bridge.writeTextFile con debounce (patron de Notas).
Window {
    id: root
    visible: true
    width: 640
    height: 500
    x: Screen.width / 2 - width / 2
    y: Screen.height / 2 - height / 2
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "MiApp"

    readonly property color sofiaBlue: "#388CF8"
    readonly property color sofiaViolet: "#7A3FF2"
    readonly property color inkText: "#FFFFFF"
    readonly property color subText: "#B8C2D9"
    readonly property color faintText: "#8FA0BE"
    readonly property color cardColor: "#1F2739"
    readonly property color cardBorder: "#2B364E"

    property string dataPath: ""
    property string statusText: "Sin guardar"
    property bool loading: true

    function bridgeOk() {
        return typeof bridge !== "undefined" && bridge;
    }

    function resolvePath() {
        if (bridgeOk() && typeof bridge.documentsDir === "function")
            return bridge.documentsDir() + "/miapp.txt";
        var home = (bridgeOk() && typeof bridge.homeDir === "function")
                 ? bridge.homeDir() : "";
        return home !== "" ? home + "/Documentos/miapp.txt" : "";
    }

    function saveNow() {
        if (loading || dataPath === "") return;
        if (bridgeOk() && typeof bridge.writeTextFile === "function") {
            var ok = bridge.writeTextFile(dataPath, area.text);
            statusText = ok ? "Guardada · " + dataPath : "No se pudo guardar";
        } else {
            statusText = "Sin guardado (sin bridge)";
        }
    }

    function loadNow() {
        dataPath = resolvePath();
        loading = true;
        if (bridgeOk() && typeof bridge.readTextFile === "function" &&
            dataPath !== "") {
            var t = bridge.readTextFile(dataPath);
            if (t !== "") area.text = t;
        }
        loading = false;
        statusText = dataPath !== "" ? dataPath : "Ruta no disponible";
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
                        text: "MiApp"; color: root.inkText
                        font.pixelSize: 22; font.bold: true; font.family: "Sans Serif"
                    }
                    Text {
                        text: "Plantilla Sofia SDK — personalizala"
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
                        text: "×"; color: root.inkText; font.pixelSize: 20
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

                TextArea {
                    id: area
                    anchors.fill: parent; anchors.margins: 16
                    color: root.inkText
                    font.pixelSize: 16; font.family: "Sans Serif"
                    wrapMode: TextEdit.Wrap
                    placeholderText: "Escribe aqui tu contenido…"
                    placeholderTextColor: root.faintText
                    selectByMouse: true
                    background: Rectangle { color: "transparent" }
                    onTextChanged: {
                        if (!root.loading) {
                            root.statusText = "Escribiendo…";
                            saveTimer.restart();
                        }
                    }
                    Keys.onEscapePressed: root.closeAndSave()
                }
            }

            Text {
                Layout.fillWidth: true
                text: root.statusText
                color: root.faintText; font.pixelSize: 12; font.family: "Sans Serif"
                maximumLineCount: 1; elide: Text.ElideMiddle
            }
        }
    }

    Component.onCompleted: {
        root.loadNow();
        area.forceActiveFocus();
    }
}
