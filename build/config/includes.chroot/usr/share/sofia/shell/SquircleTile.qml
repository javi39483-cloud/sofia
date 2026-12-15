import QtQuick 2.15

// SquircleTile: Inicio grid/dock tile. The coloured squircle takes
// its radius from the theme iconShape factor (squircle .27 / circle
// .50 / square .14, already scaled by radiusScale in the tokens);
// focused = white ring + scale + bold label (Basic: ring+bold,
// scale 1.04, no halo). Press sinks to 0.95 on pointer-down and
// confirms on release, like the incumbent cards.
Item {
    id: tileRoot

    property string appName: ""
    property string iconName: ""
    property color tileColor: "#388CF8"
    property color accentColor: "#388CF8"
    property bool focused: false
    property bool running: false
    property bool showLabel: true
    property string tier: "balanced"
    property real radiusFactor: 0.27
    property real labelScale: 1.0
    property real tileSize: 68
    property string glyphText: ""

    readonly property bool tierBasic: tier === "basic"
    readonly property real focusScale: tierBasic ? 1.04 : 1.08

    signal hovered
    signal activated

    Accessible.role: Accessible.Button
    Accessible.name: appName + (running ? ", en ejecución" : "")

    width: tileSize + 20
    height: tileSize + (showLabel ? 26 : 4)

    // Focused-only halo (High tier, this tile only).
    Rectangle {
        anchors.centerIn: tileVisual
        width: tileRoot.tileSize + 10
        height: tileRoot.tileSize + 10
        radius: (tileRoot.tileSize + 10) * tileRoot.radiusFactor
        color: "transparent"
        border.color: tileRoot.accentColor
        border.width: 2
        opacity: 0.45
        visible: tileRoot.focused && tileRoot.tier === "high"
    }

    Item {
        id: tileVisual
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: tileRoot.tileSize
        height: tileRoot.tileSize
        scale: tileMouse.pressed ? 0.95 : (tileRoot.focused ? tileRoot.focusScale : 1.0)
        Behavior on scale {
            NumberAnimation {
                duration: tileRoot.tierBasic ? 0 : 150
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: parent.width * tileRoot.radiusFactor
            color: tileRoot.tileColor
            border.color: tileRoot.focused ? "#FFFFFF" : "#33FFFFFF"
            border.width: tileRoot.focused ? 2.5 : 1
            gradient: tileRoot.tierBasic ? null : tileGradient
            Gradient {
                id: tileGradient
                GradientStop { position: 0.0; color: tileRoot.tileColor }
                GradientStop { position: 1.0; color: Qt.darker(tileRoot.tileColor, 1.35) }
            }
        }

        Image {
            id: tileIcon
            anchors.centerIn: parent
            width: parent.width * 0.62
            height: parent.width * 0.62
            fillMode: Image.PreserveAspectFit
            source: tileRoot.iconName !== "" ? ("image://icon/" + tileRoot.iconName) : ""
            onStatusChanged: {
                if (status === Image.Error && tileRoot.iconName !== "") {
                    if (source.toString().indexOf("image://icon/") === 0)
                        source = "file:///usr/share/icons/hicolor/48x48/apps/" + tileRoot.iconName + ".png";
                }
            }
        }
        Text {
            anchors.centerIn: parent
            visible: tileIcon.status === Image.Error
            text: tileRoot.glyphText !== "" ? tileRoot.glyphText
                                            : tileRoot.appName.charAt(0)
            color: "white"
            font.pixelSize: parent.width * 0.42
            font.bold: true
            font.family: "Sans Serif"
        }

        // Running dot on the bottom rim of the squircle.
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -3
            width: 7; height: 7; radius: 3.5
            color: "#FFFFFF"
            border.color: "#66000000"; border.width: 1
            visible: tileRoot.running
        }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: tileVisual.bottom
        anchors.topMargin: 5
        width: tileRoot.width
        text: tileRoot.appName
        visible: tileRoot.showLabel
        color: "white"
        font.pixelSize: Math.round(13 * tileRoot.labelScale)
        font.bold: tileRoot.focused
        font.family: "Sans Serif"
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        maximumLineCount: 1
        style: Text.Outline
        styleColor: "#80000000"
    }

    MouseArea {
        id: tileMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: tileRoot.hovered()
        onClicked: tileRoot.activated()
    }
}
