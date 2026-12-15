import QtQuick 2.15

// ThemeCard: one card for the welcome theme gallery, the Inicio
// Temas view and the quick panel theme row (DESIGN SS11.4/SS12.7).
// Top band = the pack shelfStops; shape samples preview the
// iconShape silhouette; "Aplicado" vs "Vista previa" badge.
Rectangle {
    id: cardRoot

    property var themeObj: ({})
    property bool selected: false
    property bool applied: false
    property string tier: "balanced"
    property real fontScale: 1.0

    readonly property var stops: (themeObj && themeObj.shelfStops)
                                 ? themeObj.shelfStops : []
    readonly property string shapeName: themeObj ? (themeObj.iconShape || "squircle") : "squircle"
    readonly property real shapeFactor: shapeName === "circle" ? 0.50
                                        : (shapeName === "square" ? 0.14 : 0.27)

    signal clicked(var theme)
    signal hovered(var theme)

    Accessible.role: Accessible.Button
    Accessible.name: (themeObj && themeObj.name_es ? themeObj.name_es : "")
                     + (applied ? ", aplicado" : (selected ? ", en vista previa" : ""))

    width: 232
    height: 152
    radius: 18
    color: "#1B2436"
    border.color: selected ? "#FFFFFF" : "#2B364E"
    border.width: selected ? 2 : 1
    scale: selected ? 1.03 : 1.0
    Behavior on scale {
        NumberAnimation {
            duration: tier === "basic" ? 0 : 160
            easing.type: Easing.OutCubic
        }
    }

    Column {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            width: parent.width
            height: 42
            radius: 18
            clip: true
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0.0
                    color: cardRoot.stops.length > 0 ? cardRoot.stops[0] : "#388CF8"
                }
                GradientStop {
                    position: 0.55
                    color: cardRoot.stops.length > 1 ? cardRoot.stops[1] : "#7A3FF2"
                }
                GradientStop {
                    position: 1.0
                    color: cardRoot.stops.length > 2 ? cardRoot.stops[2] : "#FF5F9E"
                }
            }
        }

        Column {
            x: 14
            y: -30
            width: parent.width - 28
            spacing: 3

            Text {
                width: parent.width
                text: themeObj && themeObj.name_es ? themeObj.name_es : ""
                color: "white"
                font.pixelSize: Math.round(16 * cardRoot.fontScale)
                font.bold: true
                font.family: "Sans Serif"
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Text {
                width: parent.width
                text: ((themeObj && themeObj.author ? themeObj.author : "")
                       + (themeObj && themeObj.version ? (" · v" + themeObj.version) : ""))
                color: "#D7DEEB"
                font.pixelSize: Math.round(11 * cardRoot.fontScale)
                font.family: "Sans Serif"
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Text {
                width: parent.width
                text: themeObj && themeObj.description_es ? themeObj.description_es : ""
                color: "#B8C2D9"
                font.pixelSize: Math.round(11 * cardRoot.fontScale)
                font.family: "Sans Serif"
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
    }

    Row {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: 14
        anchors.bottomMargin: 12
        spacing: 7
        Repeater {
            model: 3
            Rectangle {
                width: 24; height: 24
                radius: 24 * cardRoot.shapeFactor
                color: cardRoot.stops.length > index ? cardRoot.stops[index] : "#388CF8"
            }
        }
    }

    Rectangle {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 12
        anchors.bottomMargin: 12
        width: badgeText.implicitWidth + 18
        height: 22
        radius: 11
        color: cardRoot.applied ? "#388CF8" : "#283044"
        border.color: cardRoot.applied ? "#388CF8" : "#2B364E"
        border.width: 1
        visible: cardRoot.applied || cardRoot.selected
        Text {
            id: badgeText
            anchors.centerIn: parent
            text: cardRoot.applied ? "Aplicado" : "Vista previa"
            color: "white"
            font.pixelSize: 10
            font.bold: true
            font.family: "Sans Serif"
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: cardRoot.hovered(cardRoot.themeObj)
        onClicked: cardRoot.clicked(cardRoot.themeObj)
    }
}
