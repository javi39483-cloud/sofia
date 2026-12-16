import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

// TopBar (minimal): tile-S avatar + "SofIA" + subtitle, centred
// search pill (filter behavior unchanged, owned by the caller via
// the searchField alias), live clock/date, Modo TV toggle, close.
// Clock logic stays in the caller (clockText/dateText properties).
RowLayout {
    id: barRoot

    property string clockText: "--:--"
    property string dateText: ""
    property bool tvMode: false
    property color accentColor: "#388CF8"
    property bool showControlButton: false
    property alias searchField: searchFieldInner

    signal searchDown
    signal tvToggled
    signal closeClicked
    signal controlToggled
    signal viewCycleRequested

    spacing: 16

    // Tile-S avatar (incumbent)
    Rectangle {
        Layout.preferredWidth: 48; Layout.preferredHeight: 48; radius: 16
        color: "#FFFFFF"
        border.color: "#59FFFFFF"; border.width: 2
        Text {
            anchors.centerIn: parent
            text: "S"; color: "#7A3FF2"; font.pixelSize: 26; font.bold: true
            font.family: "Sans Serif"
        }
    }

    ColumnLayout {
        spacing: 2
        Text {
            text: "SofIA"; color: "#FFFFFF"
            font.pixelSize: 22; font.bold: true; font.family: "Sans Serif"
        }
        Text {
            text: "Aplicaciones y ajustes rápidos"
            color: "#E8EEFF"; font.pixelSize: 12; font.family: "Sans Serif"
        }
    }

    // Search pill (moved from the apps page; Down enters the
    // focus road, text changes are handled by the caller).
    Rectangle {
        Layout.fillWidth: true; Layout.preferredHeight: 46; radius: 23
        color: "#283044"
        border.color: searchFieldInner.activeFocus ? barRoot.accentColor : "#1F2A3D"
        border.width: searchFieldInner.activeFocus ? 2 : 1
        Text {
            x: 16; anchors.verticalCenter: parent.verticalCenter
            text: "Buscar:"; color: "#8FA0BE"
            font.pixelSize: 14; font.family: "Sans Serif"
        }
        TextField {
            id: searchFieldInner
            anchors.fill: parent
            anchors.leftMargin: 84; anchors.rightMargin: 16
            verticalAlignment: Text.AlignVCenter
            background: Rectangle { color: "transparent" }
            color: "#FFFFFF"
            font.pixelSize: 15; font.family: "Sans Serif"
            placeholderText: "Buscar apps o archivos\u2026 (ej.: spot, mi documento presupuesto)"
            placeholderTextColor: "#8FA0BE"
            selectByMouse: true
            Keys.onDownPressed: barRoot.searchDown()
        }
    }

    // Live clock/date (incumbent logic lives in the caller)
    ColumnLayout {
        spacing: 2
        Text {
            Layout.alignment: Qt.AlignRight
            text: barRoot.clockText; color: "#FFFFFF"
            font.pixelSize: 24; font.bold: true; font.family: "Sans Serif"
        }
        Text {
            Layout.alignment: Qt.AlignRight
            text: barRoot.dateText; color: "#E8EEFF"
            font.pixelSize: 12; font.family: "Sans Serif"
        }
    }

    // Control Center toggle (Inicio only; key C does the same)
    Rectangle {
        Layout.preferredWidth: 92; Layout.preferredHeight: 38; radius: 19
        visible: barRoot.showControlButton
        color: "#151C2B"
        border.color: "#2B364E"
        border.width: 1
        Text {
            anchors.centerIn: parent
            text: "Panel"
            color: "#B8C2D9"
            font.pixelSize: 13; font.family: "Sans Serif"
        }
        MouseArea {
            anchors.fill: parent; hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: barRoot.controlToggled()
        }
    }

    // Quick view change (TV -> Fusion -> Classic cycle; Ctrl+Alt+V
    // does the same from anywhere, including the classic desktop)
    Rectangle {
        Layout.preferredWidth: 124; Layout.preferredHeight: 38; radius: 19
        color: "#151C2B"
        border.color: "#2B364E"
        border.width: 1
        Rectangle {
            anchors.fill: parent; radius: 19
            color: viewMouse.pressed ? "#33FFFFFF" : (viewMouse.containsMouse ? "#26FFFFFF" : "transparent")
        }
        Text {
            anchors.centerIn: parent
            text: "Cambiar vista"
            color: "#E8EEFF"
            font.pixelSize: 13; font.bold: true
            font.family: "Sans Serif"
        }
        MouseArea {
            id: viewMouse
            anchors.fill: parent; hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: barRoot.viewCycleRequested()
        }
    }

    // Modo TV toggle (explicit fullscreen, never automatic)
    Rectangle {
        Layout.preferredWidth: 104; Layout.preferredHeight: 38; radius: 19
        color: barRoot.tvMode ? barRoot.accentColor : "#151C2B"
        border.color: barRoot.tvMode ? barRoot.accentColor : "#2B364E"
        border.width: 1
        Rectangle {
            anchors.fill: parent; radius: 19
            color: tvMouse.pressed ? "#33FFFFFF" : (tvMouse.containsMouse ? "#26FFFFFF" : "transparent")
        }
        Text {
            anchors.centerIn: parent
            text: "Modo TV"
            color: barRoot.tvMode ? "white" : "#B8C2D9"
            font.pixelSize: 13; font.bold: barRoot.tvMode
            font.family: "Sans Serif"
        }
        MouseArea {
            id: tvMouse
            anchors.fill: parent; hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: barRoot.tvToggled()
        }
    }

    // Close — windowed Shell only. In TV/Fusion desktop modes this
    // IS the operating system desktop, so it gets no close button
    // (live-demo defect 2026-12-15: a desktop must not offer exit).
    // Opacity/enabled instead of visible: hiding a layout child at
    // the fullscreen-flip instant churned relayout during the mode
    // transition (bisect 2026-12-16); fade-out is layout-stable.
    Rectangle {
        id: closeBtn
        opacity: barRoot.tvMode ? 0 : 1
        enabled: !barRoot.tvMode
        Layout.preferredWidth: 44; Layout.preferredHeight: 44; radius: 16
        color: closeMouse.pressed ? "#66FFFFFF" : (closeMouse.containsMouse ? "#4DFFFFFF" : "#26FFFFFF")
        border.color: closeBtn.activeFocus ? "#6AA6FF" : "#59FFFFFF"
        border.width: closeBtn.activeFocus ? 2 : 1
        activeFocusOnTab: true
        Text {
            anchors.centerIn: parent
            text: "\u00d7"; color: "#FFFFFF"; font.pixelSize: 22
            font.family: "Sans Serif"
        }
        MouseArea {
            id: closeMouse
            anchors.fill: parent; hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: barRoot.closeClicked()
        }
        Keys.onReturnPressed: barRoot.closeClicked()
        Keys.onEnterPressed: barRoot.closeClicked()
    }
}
