import QtQuick 2.15
import QtQuick.Window 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

// Sofia Reloj (Task 6/7): own clock window (live local time, Spanish
// date). Launched through the sofia-shell QML host; no bridge use.
Window {
    id: root
    visible: true
    width: 480
    height: 340
    x: Screen.width / 2 - width / 2
    y: Screen.height / 2 - height / 2
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "Reloj"

    readonly property color sofiaBlue: "#388CF8"
    readonly property color sofiaViolet: "#7A3FF2"
    readonly property color inkText: "#FFFFFF"
    readonly property color subText: "#B8C2D9"
    readonly property color faintText: "#8FA0BE"

    property string timeText: "--:--:--"
    property string dateText: ""

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    function refreshClock() {
        var dias = ["domingo", "lunes", "martes", "mi\u00e9rcoles", "jueves", "viernes", "s\u00e1bado"];
        var meses = ["enero", "febrero", "marzo", "abril", "mayo", "junio",
                     "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"];
        var d = new Date();
        timeText = pad2(d.getHours()) + ":" + pad2(d.getMinutes()) + ":" + pad2(d.getSeconds());
        dateText = dias[d.getDay()] + " " + d.getDate() + " de " + meses[d.getMonth()] + " de " + d.getFullYear();
    }

    Timer {
        interval: 500; running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.refreshClock()
    }

    Shortcut {
        sequences: ["Esc"]
        context: Qt.WindowShortcut
        onActivated: Qt.quit()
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
                spacing: 12
                Text {
                    text: "Reloj"; color: root.inkText
                    font.pixelSize: 22; font.bold: true; font.family: "Sans Serif"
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
                        onClicked: Qt.quit()
                    }
                }
            }

            Item { Layout.fillWidth: true; Layout.fillHeight: true }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: root.timeText; color: root.inkText
                font.pixelSize: 64; font.bold: true; font.family: "Sans Serif"
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: root.dateText; color: root.subText
                font.pixelSize: 20; font.family: "Sans Serif"
            }

            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 180; Layout.preferredHeight: 4; radius: 2
                gradient: Gradient {
                    GradientStop { position: 0.0; color: root.sofiaBlue }
                    GradientStop { position: 1.0; color: root.sofiaViolet }
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "Hora local \u00b7 SofIA"
                color: root.faintText; font.pixelSize: 12; font.family: "Sans Serif"
            }

            Item { Layout.fillWidth: true; Layout.fillHeight: true }
        }
    }

    Component.onCompleted: root.refreshClock()
}
