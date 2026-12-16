import QtQuick 2.15
import QtQuick.Controls 2.15

// WelcomeChooser (DESIGN SS12): first-entry decision surface.
// Step 1 picks homeMode (tv|fusion|classic), step 2 picks a theme
// with instant preview; nothing is persisted until finished()
// fires (the root writes homeMode+theme+welcomeSeen atomically).
// Esc: step 2 -> step 1; step 1 cancels only on reopen (first run
// has no way back before deciding). Keyboard is routed here by the
// root (moveKey/confirmKey/escapeKey) while visible.
Item {
    id: welRoot

    property var themesList: []
    property string currentMode: "fusion"
    property string currentThemeId: "amanecer-sofia"
    property string tier: "balanced"
    property color accentColor: "#388CF8"
    property real radiusFactor: 0.27
    property real fontScale: 1.0
    property bool firstRun: true

    property int step: 1
    property int selModeIdx: 1
    property int selThemeIdx: 0
    property string chosenMode: "fusion"
    property var chosenTheme: null

    readonly property var modes: [
        { id: "tv", title: "Modo TV",
          sub: "Pantalla completa tipo televisión",
          desc: "Al entrar, la Shell abre a pantalla completa en la estantería grande, como hoy con el Modo TV al iniciar.",
          badge: "" },
        { id: "fusion", title: "Hogar iOS + Android",
          sub: "Inicio fusionado",
          desc: "Al entrar, pantalla completa en Inicio: grilla paginada, dock y Panel de control. Esc baja a la ventana.",
          badge: "Recomendado para el escritorio" },
        { id: "classic", title: "Escritorio clásico",
          sub: "El de siempre",
          desc: "La Shell no se abre al entrar: queda el escritorio clásico y la Shell se abre a pedido, en ventana.",
          badge: "" }
    ]

    signal finished(string mode, string themeId)
    signal cancelled
    signal previewTheme(var theme)

    function modeTitle(id) {
        for (var i = 0; i < modes.length; i++) {
            if (modes[i].id === id) return modes[i].title
        }
        return id
    }

    function openWith(mode, themeId, isFirstRun) {
        firstRun = isFirstRun
        chosenMode = mode
        selModeIdx = 1
        for (var i = 0; i < modes.length; i++) {
            if (modes[i].id === mode) selModeIdx = i
        }
        selThemeIdx = 0
        chosenTheme = null
        for (var t = 0; t < themesList.length; t++) {
            if (themesList[t].id === themeId) {
                selThemeIdx = t
                chosenTheme = themesList[t]
            }
        }
        // First run (nothing decided): step 1 first. Reopen starts at
        // step 1 too, with current values preselected. A saved mode
        // without welcomeSeen (distributor preset) starts at step 2.
        step = (!isFirstRun && welRoot._presetThemeOnly) ? 2 : 1
        if (step === 2 && chosenTheme !== null)
            previewTheme(chosenTheme)
    }
    property bool _presetThemeOnly: false

    function selectMode(idx) {
        selModeIdx = Math.max(0, Math.min(modes.length - 1, idx))
        chosenMode = modes[selModeIdx].id
    }

    function selectTheme(idx) {
        if (themesList.length === 0) return
        selThemeIdx = Math.max(0, Math.min(themesList.length - 1, idx))
        chosenTheme = themesList[selThemeIdx]
        previewTheme(chosenTheme)
    }

    function moveKey(dx, dy) {
        if (step === 1) {
            if (dx !== 0) selectMode(selModeIdx + dx)
            else if (dy !== 0) selectMode(selModeIdx + dy)
        } else {
            if (dx !== 0) selectTheme(selThemeIdx + dx)
            else if (dy !== 0) selectTheme(selThemeIdx + dy)
            themeListView.currentIndex = selThemeIdx
        }
    }

    function confirmKey() {
        if (step === 1) {
            step = 2
            if (chosenTheme === null && themesList.length > 0)
                selectTheme(selThemeIdx)
        } else {
            var tid = chosenTheme !== null ? chosenTheme.id : currentThemeId
            finished(chosenMode, tid)
        }
    }

    // Returns true when the key was consumed here.
    function escapeKey() {
        if (step === 2) {
            step = 1
            return true
        }
        if (!firstRun) {
            cancelled()
            return true
        }
        return true  // first run: no way back before deciding
    }

    anchors.fill: parent
    z: 60

    Rectangle {
        anchors.fill: parent
        color: "#0B1220"
        opacity: 0.92
    }

    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 880)
        spacing: 18

        Text {
            width: parent.width
            text: step === 1 ? "¿Cómo quieres tu pantalla principal?"
                             : "Elige tu tema"
            color: "white"
            font.pixelSize: Math.round(26 * welRoot.fontScale)
            font.bold: true
            font.family: "Sans Serif"
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
        Text {
            width: parent.width
            visible: step === 1
            text: "Se guarda una sola vez. Después podés cambiarlo cuando quieras desde el Panel rápido."
            color: "#B8C2D9"
            font.pixelSize: Math.round(13 * welRoot.fontScale)
            font.family: "Sans Serif"
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: chipText.implicitWidth + 28
            height: 30
            radius: 15
            color: "#283044"
            border.color: "#2B364E"; border.width: 1
            visible: step === 2
            Text {
                id: chipText
                anchors.centerIn: parent
                text: "Modo elegido: " + welRoot.modeTitle(welRoot.chosenMode)
                      + " · podés cambiarlo con Atrás"
                color: "#E8EEFF"
                font.pixelSize: Math.round(12 * welRoot.fontScale)
                font.family: "Sans Serif"
            }
        }

        // ---- Step 1: mode cards ----
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 16
            visible: welRoot.step === 1

            Repeater {
                model: welRoot.modes
                delegate: Rectangle {
                    width: 260; height: 252; radius: 22
                    color: "#1B2436"
                    border.color: index === welRoot.selModeIdx ? "#FFFFFF" : "#2B364E"
                    border.width: index === welRoot.selModeIdx ? 2.5 : 1
                    scale: index === welRoot.selModeIdx ? 1.03 : 1.0
                    Behavior on scale {
                        NumberAnimation {
                            duration: welRoot.tier === "basic" ? 0 : 160
                            easing.type: Easing.OutCubic
                        }
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.title + ", " + modelData.sub
                                     + (modelData.badge !== "" ? ", " + modelData.badge : "")

                    Column {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        // Thumbnail per mode (pure rectangles, no images)
                        Rectangle {
                            width: parent.width; height: 96; radius: 14
                            clip: true
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#2F7FE0" }
                                GradientStop { position: 0.6; color: "#7A3FF2" }
                                GradientStop { position: 1.0; color: "#FF5F9E" }
                            }
                            visible: modelData.id === "tv"
                            Row {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 10
                                Repeater {
                                    model: 2
                                    Rectangle {
                                        width: 86; height: 62; radius: 14
                                        color: "#D91F2739"
                                        border.color: "#33FFFFFF"; border.width: 1
                                    }
                                }
                            }
                        }
                        Rectangle {
                            width: parent.width; height: 96; radius: 14
                            clip: true
                            color: "#16214A"
                            visible: modelData.id === "fusion"
                            Grid {
                                anchors.centerIn: parent
                                columns: 4; spacing: 8
                                Repeater {
                                    model: 8
                                    Rectangle {
                                        width: 30; height: 30
                                        radius: 30 * welRoot.radiusFactor
                                        color: ["#388CF8", "#7A3FF2", "#FF5F9E", "#2DBE8A",
                                                "#FF8A3D", "#1FB6D8", "#5A4BD1", "#2F7FE0"][index]
                                    }
                                }
                            }
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 6
                                width: 120; height: 16; radius: 8
                                color: "#D9FFFFFF"
                            }
                        }
                        Rectangle {
                            width: parent.width; height: 96; radius: 14
                            clip: true
                            color: "#1E5296"
                            visible: modelData.id === "classic"
                            Rectangle {
                                x: 18; y: 14; width: 34; height: 34; radius: 8
                                color: "#388CF8"
                            }
                            Rectangle {
                                x: 62; y: 14; width: 34; height: 34; radius: 8
                                color: "#FF5F9E"
                            }
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width; height: 18
                                color: "#101C33"
                            }
                        }

                        Text {
                            width: parent.width
                            text: modelData.title
                            color: "white"
                            font.pixelSize: Math.round(17 * welRoot.fontScale)
                            font.bold: true
                            font.family: "Sans Serif"
                            wrapMode: Text.Wrap
                        }
                        Text {
                            width: parent.width
                            text: modelData.sub
                            color: "#E8EEFF"
                            font.pixelSize: Math.round(12 * welRoot.fontScale)
                            font.family: "Sans Serif"
                            wrapMode: Text.Wrap
                        }
                        Text {
                            width: parent.width
                            text: modelData.desc
                            color: "#B8C2D9"
                            font.pixelSize: Math.round(12 * welRoot.fontScale)
                            font.family: "Sans Serif"
                            wrapMode: Text.Wrap
                        }
                        Rectangle {
                            width: badgeTxt.implicitWidth + 20
                            height: 24
                            radius: 12
                            color: welRoot.accentColor
                            visible: modelData.badge !== ""
                            Text {
                                id: badgeTxt
                                anchors.centerIn: parent
                                text: modelData.badge
                                color: "white"
                                font.pixelSize: 11; font.bold: true
                                font.family: "Sans Serif"
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: welRoot.selectMode(index)
                        onClicked: {
                            welRoot.selectMode(index)
                            welRoot.confirmKey()
                        }
                    }
                }
            }
        }

        // ---- Step 2: theme gallery ----
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 14
            visible: welRoot.step === 2

            ListView {
                id: themeListView
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width, 760)
                height: 168
                orientation: ListView.Horizontal
                spacing: 14
                clip: true
                ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded; height: 12; minimumSize: 0.18; anchors.bottom: parent.bottom; anchors.bottomMargin: 2; background: Rectangle { implicitHeight: 12; radius: 6; color: "#1B2436" } contentItem: Rectangle { implicitHeight: 8; radius: 4; color: parent.pressed ? "#FFFFFF" : "#5A6E96" } }
                model: welRoot.themesList
                currentIndex: welRoot.selThemeIdx
                boundsBehavior: Flickable.StopAtBounds
                delegate: ThemeCard {
                    themeObj: modelData
                    selected: index === welRoot.selThemeIdx
                    applied: modelData.id === welRoot.currentThemeId
                    tier: welRoot.tier
                    fontScale: welRoot.fontScale
                    onHovered: welRoot.selectTheme(index)
                    onClicked: welRoot.selectTheme(index)
                }
                onCurrentIndexChanged: {
                    if (currentIndex !== welRoot.selThemeIdx)
                        welRoot.selectTheme(currentIndex)
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: welRoot.themesList.length === 0
                text: "No hay temas disponibles en este equipo; se usará Amanecer SofIA."
                color: "#B8C2D9"; font.pixelSize: 13; font.family: "Sans Serif"
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 12
                Rectangle {
                    width: 150; height: 46; radius: 16
                    color: "transparent"
                    border.color: "#2B364E"; border.width: 1
                    Text {
                        anchors.centerIn: parent
                        text: "Atrás"
                        color: "#E8EEFF"; font.pixelSize: 14; font.bold: true
                        font.family: "Sans Serif"
                    }
                    MouseArea {
                        anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: welRoot.step = 1
                    }
                }
                Rectangle {
                    width: 190; height: 46; radius: 16
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: welRoot.accentColor }
                        GradientStop { position: 1.0; color: "#7A3FF2" }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: "Continuar"
                        color: "white"; font.pixelSize: 15; font.bold: true
                        font.family: "Sans Serif"
                    }
                    MouseArea {
                        anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: welRoot.confirmKey()
                    }
                }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Enter confirma · Esc vuelve · tocar una tarjeta la previsualiza"
                color: "#8FA0BE"; font.pixelSize: 11; font.family: "Sans Serif"
            }
        }
    }
}
