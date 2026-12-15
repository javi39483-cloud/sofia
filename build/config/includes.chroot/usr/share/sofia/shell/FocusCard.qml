import QtQuick 2.15

// FocusCard (tvOS shell integration): one card for both the shelf
// (variant "wide") and the app grid (variant "grid"). Focus is a
// single state shared by keyboard, mouse hover and press: scale +
// 2px #6AA6FF ring + bold label. Basic tier: scale 1.02, no shadow
// item visible, no glow. The fake shadow rectangle is visible only
// on the focused card and only above Basic (at most one at a time).
Item {
    id: cardRoot

    property string variant: "grid"
    property string appName: ""
    property string appDesc: ""
    property string iconName: ""
    property color accentTop: "#388CF8"
    property color accentMid: "#1E5296"
    property color accentBot: "#101C33"
    property color accentGlow: "#388CF8"
    property bool focused: false
    property string tier: "balanced"
    property bool tvMode: false
    // Theme tokens (fusion themes): radiusScale scales card radii,
    // iconRadiusFactor (squircle .27/circle .50/square .14 x scale)
    // rounds the grid icon chip, accentRing replaces the focus ring.
    property real radiusScale: 1.0
    property real iconRadiusFactor: 0.27
    property color accentRing: "#6AA6FF"

    readonly property bool isWide: variant === "wide"
    readonly property real focusScale: tier === "basic" ? 1.02 : 1.06
    readonly property int cardRadius: Math.round(20 * radiusScale)

    signal hovered
    signal activated

    Accessible.role: Accessible.Button
    Accessible.name: appName

    scale: cardMouse.pressed ? 0.97 : (focused ? focusScale : 1.0)
    Behavior on scale {
        NumberAnimation {
            duration: cardMouse.pressed ? 120 : (cardRoot.tier === "basic" ? 0 : 180)
            easing.type: Easing.OutCubic
        }
    }

    // Focused-only soft shadow (plain rectangle, no layer/shader).
    // Visible on at most one card at any moment.
    Rectangle {
        id: shadowRect
        anchors.fill: parent
        anchors.topMargin: 10
        radius: cardRoot.cardRadius
        color: "#000000"
        opacity: 0.35
        visible: cardRoot.focused && cardRoot.tier !== "basic"
    }

    // ---- Grid variant background ----
    Rectangle {
        anchors.fill: parent
        radius: cardRoot.cardRadius
        visible: !cardRoot.isWide
        color: cardRoot.focused ? "#2A3B66" : "#1F2739"
        border.color: cardRoot.focused ? cardRoot.accentRing : "#2B364E"
        border.width: cardRoot.focused ? 2 : 1
    }

    // ---- Wide (shelf) variant background ----
    // Gradient bright at top, darkened bottom stop; plus a bottom
    // scrim behind the label block so small white text sits on a
    // near-dark stop (contrast >= 4.5:1, verified in staging notes).
    // Basic tier flattens to a solid darkened accent (no gradient).
    Rectangle {
        id: wideBg
        anchors.fill: parent
        radius: cardRoot.cardRadius
        visible: cardRoot.isWide
        clip: true
        color: cardRoot.accentBot
        border.color: cardRoot.focused ? cardRoot.accentRing : "#33FFFFFF"
        border.width: cardRoot.focused ? 2 : 1
        gradient: cardRoot.tier === "basic" ? null : wideGradient

        Gradient {
            id: wideGradient
            GradientStop { position: 0.0; color: cardRoot.accentTop }
            GradientStop { position: 0.55; color: cardRoot.accentMid }
            GradientStop { position: 1.0; color: cardRoot.accentBot }
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: parent.height * 0.62
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(4 / 255, 7 / 255, 16 / 255, 0) }
                GradientStop { position: 1.0; color: Qt.rgba(4 / 255, 7 / 255, 16 / 255, 0.90) }
            }
        }

        // Glyph chip (dark chip, own icon inside)
        Rectangle {
            x: 14; y: 14
            width: 52; height: 52; radius: 16
            color: "#66060A18"
            Image {
                id: wideIcon
                anchors.centerIn: parent
                width: 36; height: 36
                fillMode: Image.PreserveAspectFit
                source: cardRoot.iconName !== "" ? ("image://icon/" + cardRoot.iconName) : ""
                onStatusChanged: {
                    if (status === Image.Error && cardRoot.iconName !== "") {
                        if (source.toString().indexOf("image://icon/") === 0)
                            source = "file:///usr/share/icons/hicolor/48x48/apps/" + cardRoot.iconName + ".png";
                    }
                }
            }
            Text {
                anchors.centerIn: parent
                visible: wideIcon.status === Image.Error
                text: cardRoot.appName.charAt(0)
                color: "white"; font.pixelSize: 22; font.bold: true
                font.family: "Sans Serif"
            }
        }

        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.bottomMargin: 12
            spacing: 2
            Text {
                width: parent.width
                text: cardRoot.appName
                color: "white"
                font.pixelSize: 18; font.bold: true; font.family: "Sans Serif"
                elide: Text.ElideRight; maximumLineCount: 1
            }
            Text {
                width: parent.width
                text: cardRoot.appDesc
                color: "#F2F5FF"
                font.pixelSize: 13; font.family: "Sans Serif"
                elide: Text.ElideRight; maximumLineCount: 1
            }
        }
    }

    // ---- Grid content ----
    Column {
        anchors.centerIn: parent
        width: parent.width - 16
        spacing: cardRoot.tvMode ? 12 : 10
        visible: !cardRoot.isWide

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: cardRoot.tvMode ? 72 : 64
            height: cardRoot.tvMode ? 72 : 64
            radius: (cardRoot.tvMode ? 72 : 64) * cardRoot.iconRadiusFactor
            color: "#24365E"

            Image {
                id: gridIcon
                anchors.centerIn: parent
                width: cardRoot.tvMode ? 56 : 48
                height: cardRoot.tvMode ? 56 : 48
                fillMode: Image.PreserveAspectFit
                source: cardRoot.iconName !== "" ? ("image://icon/" + cardRoot.iconName) : ""
                onStatusChanged: {
                    if (status === Image.Error && cardRoot.iconName !== "") {
                        if (source.toString().indexOf("image://icon/") === 0)
                            source = "file:///usr/share/icons/hicolor/48x48/apps/" + cardRoot.iconName + ".png";
                    }
                }
            }
            Text {
                anchors.centerIn: parent
                visible: gridIcon.status === Image.Error
                text: cardRoot.appName.charAt(0)
                color: "white"; font.pixelSize: 26; font.bold: true
                font.family: "Sans Serif"
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            text: cardRoot.appName
            color: "white"
            font.pixelSize: cardRoot.focused ? (cardRoot.tvMode ? 17 : 16) : (cardRoot.tvMode ? 15 : 14)
            font.bold: cardRoot.focused
            font.family: "Sans Serif"
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap; maximumLineCount: 2
            elide: Text.ElideRight
        }
    }

    MouseArea {
        id: cardMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: cardRoot.hovered()
        onClicked: cardRoot.activated()
    }
}
