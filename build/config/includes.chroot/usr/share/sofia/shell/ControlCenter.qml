import QtQuick 2.15

// ControlCenter: overlay anchored to the top-right bubbles (DESIGN
// SS2/SS6). Only tiles with a real bridge signal act: WiFi
// (toggleWifi/wifiOn) and Sonido (toggleMute/muted) reuse the Panel
// rápido paths; Modo TV, SofIA and Tema navigate. Brillo has no
// bridge in this image (no brightnessctl/backlight verified), so
// its tile is honestly disabled -- never a fake toggle.
Rectangle {
    id: ccRoot

    property string tier: "balanced"
    property color accentColor: "#388CF8"
    property bool wifiOn: false
    property bool muted: false
    property string wifiState: "Sin datos"
    property string muteState: "Sin datos"
    property bool tvActive: false
    property real fontScale: 1.0

    readonly property bool tierBasic: tier === "basic"

    signal wifiToggled
    signal soundToggled
    signal tvToggled
    signal iaOpened
    signal themeOpened
    signal welcomeOpened
    signal closeRequested

    Accessible.role: Accessible.Group
    Accessible.name: "Panel de control"

    width: 372
    radius: 24
    // Basic and solid docks stay flat/opaque; Balanced is a static
    // scrim; High adds an accent rim. No shader blur item is
    // instantiated on any tier (cost rule, DESIGN SS8).
    color: tierBasic ? "#1F2739" : "#E01F2739"
    border.color: tier === "high" ? ccRoot.accentColor : "#33FFFFFF"
    border.width: 1
    opacity: visible ? 1 : 0
    Behavior on opacity {
        NumberAnimation {
            duration: ccRoot.tierBasic ? 0 : 160
            easing.type: Easing.OutCubic
        }
    }

    implicitHeight: ccColumn.implicitHeight + 32

    Column {
        id: ccColumn
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        Item {
            width: parent.width
            height: 26
            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Panel de control"
                color: "white"
                font.pixelSize: Math.round(17 * ccRoot.fontScale)
                font.bold: true
                font.family: "Sans Serif"
            }
            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "\u00d7"
                color: "#B8C2D9"; font.pixelSize: 20; font.family: "Sans Serif"
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ccRoot.closeRequested()
                }
            }
        }

        Grid {
            columns: 3
            spacing: 10

            // WiFi (real: nmcli via bridge)
            Rectangle {
                width: 104; height: 86; radius: 18
                color: ccRoot.wifiOn ? ccRoot.accentColor : "#283044"
                border.color: "#2B364E"; border.width: 1
                Accessible.role: Accessible.Button
                Accessible.name: "WiFi, " + ccRoot.wifiState
                Column {
                    anchors.fill: parent; anchors.margins: 10; spacing: 4
                    Text { text: "Wi"; color: "white"; font.pixelSize: 20; font.bold: true; font.family: "Sans Serif" }
                    Text { text: "WiFi"; color: "white"; font.pixelSize: 13; font.bold: true; font.family: "Sans Serif" }
                    Text {
                        text: ccRoot.wifiOn ? "Activada" : "Desactivada"
                        color: "#E8EEFF"; font.pixelSize: 11; font.family: "Sans Serif"
                    }
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ccRoot.wifiToggled()
                }
            }

            // Sonido (real: pactl via bridge)
            Rectangle {
                width: 104; height: 86; radius: 18
                color: !ccRoot.muted ? ccRoot.accentColor : "#283044"
                border.color: "#2B364E"; border.width: 1
                Accessible.role: Accessible.Button
                Accessible.name: "Sonido, " + ccRoot.muteState
                Column {
                    anchors.fill: parent; anchors.margins: 10; spacing: 4
                    Text { text: "So"; color: "white"; font.pixelSize: 20; font.bold: true; font.family: "Sans Serif" }
                    Text { text: "Sonido"; color: "white"; font.pixelSize: 13; font.bold: true; font.family: "Sans Serif" }
                    Text {
                        text: ccRoot.muted ? "Silenciado" : "Activado"
                        color: "#E8EEFF"; font.pixelSize: 11; font.family: "Sans Serif"
                    }
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ccRoot.soundToggled()
                }
            }

            // Brillo: no bridge in this image -> disabled, honest.
            Rectangle {
                width: 104; height: 86; radius: 18
                color: "#283044"
                border.color: "#2B364E"; border.width: 1
                opacity: 0.55
                Accessible.role: Accessible.Button
                Accessible.name: "Brillo, no disponible en este equipo"
                Column {
                    anchors.fill: parent; anchors.margins: 10; spacing: 4
                    Text { text: "\u2600"; color: "#B8C2D9"; font.pixelSize: 20; font.bold: true; font.family: "Sans Serif" }
                    Text { text: "Brillo"; color: "#B8C2D9"; font.pixelSize: 13; font.bold: true; font.family: "Sans Serif" }
                    Text { text: "No disponible"; color: "#8FA0BE"; font.pixelSize: 11; font.family: "Sans Serif" }
                }
            }

            // Modo TV (real: toggleTv in the root)
            Rectangle {
                width: 104; height: 86; radius: 18
                color: ccRoot.tvActive ? ccRoot.accentColor : "#283044"
                border.color: "#2B364E"; border.width: 1
                Accessible.role: Accessible.Button
                Accessible.name: "Modo TV"
                Column {
                    anchors.fill: parent; anchors.margins: 10; spacing: 4
                    Text { text: "TV"; color: "white"; font.pixelSize: 20; font.bold: true; font.family: "Sans Serif" }
                    Text { text: "Modo TV"; color: "white"; font.pixelSize: 13; font.bold: true; font.family: "Sans Serif" }
                    Text {
                        text: ccRoot.tvActive ? "Pantalla completa" : "Ir"
                        color: "#E8EEFF"; font.pixelSize: 11; font.family: "Sans Serif"
                    }
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ccRoot.tvToggled()
                }
            }

            // SofIA (real: ia page)
            Rectangle {
                width: 104; height: 86; radius: 18
                color: "#283044"
                border.color: "#2B364E"; border.width: 1
                Accessible.role: Accessible.Button
                Accessible.name: "SofIA, asistente"
                Column {
                    anchors.fill: parent; anchors.margins: 10; spacing: 4
                    Text { text: "S"; color: "#7A3FF2"; font.pixelSize: 20; font.bold: true; font.family: "Sans Serif" }
                    Text { text: "SofIA"; color: "white"; font.pixelSize: 13; font.bold: true; font.family: "Sans Serif" }
                    Text { text: "Asistente"; color: "#B8C2D9"; font.pixelSize: 11; font.family: "Sans Serif" }
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ccRoot.iaOpened()
                }
            }

            // Tema (real: Temas view of Inicio)
            Rectangle {
                width: 104; height: 86; radius: 18
                color: "#283044"
                border.color: "#2B364E"; border.width: 1
                Accessible.role: Accessible.Button
                Accessible.name: "Tema"
                Column {
                    anchors.fill: parent; anchors.margins: 10; spacing: 4
                    Text { text: "\u25d0"; color: "white"; font.pixelSize: 20; font.bold: true; font.family: "Sans Serif" }
                    Text { text: "Tema"; color: "white"; font.pixelSize: 13; font.bold: true; font.family: "Sans Serif" }
                    Text { text: "Cambiar"; color: "#B8C2D9"; font.pixelSize: 11; font.family: "Sans Serif" }
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ccRoot.themeOpened()
                }
            }
        }

        Text {
            width: parent.width
            text: "WiFi y Sonido tienen señal real. El brillo no está disponible en esta imagen: sin señal verificable no se muestra como control."
            color: "#8FA0BE"; font.pixelSize: 11; font.family: "Sans Serif"
            wrapMode: Text.Wrap
        }

        Rectangle {
            width: parent.width; height: 44; radius: 14
            color: "#283044"; border.color: "#2B364E"; border.width: 1
            Row {
                anchors.fill: parent; anchors.margins: 12; spacing: 8
                Text {
                    text: "Pantalla principal y tema"
                    color: "white"; font.pixelSize: 13; font.bold: true
                    font.family: "Sans Serif"
                }
                Text {
                    text: "Elegir de nuevo"
                    color: "#B8C2D9"; font.pixelSize: 12; font.family: "Sans Serif"
                }
            }
            MouseArea {
                anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: ccRoot.welcomeOpened()
            }
        }
    }
}
