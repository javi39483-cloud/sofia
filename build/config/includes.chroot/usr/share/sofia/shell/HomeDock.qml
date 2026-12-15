import QtQuick 2.15

// HomeDock: frosted dock fixed at the bottom of Inicio (DESIGN
// SS2/SS3). Five pinned apps (built by the caller from the apps
// model) + Panel + Modo TV + Grande. A white dot marks each pinned
// app that is already open (runningWindows cross-check done by the
// caller-supplied runningFor/windowForid functions). Tier gating:
// Basic = flat solid #1F2739, no shadow item; Balanced = static
// scrim; High = scrim + one soft shadow rectangle + accent rim.
Item {
    id: dockRoot

    property var dockApps: []
    property var runningWindows: []
    property string tier: "balanced"
    property color accentColor: "#388CF8"
    property real radiusFactor: 0.27
    property string dockStyle: "glass"
    property real widgetOpacity: 0.88
    property real fontScale: 1.0
    property var runningFor: null
    property var windowForId: null

    readonly property bool tierBasic: tier === "basic"
    readonly property real dockOpacity: tierBasic ? 1.0
        : (dockStyle === "solid" ? 1.0 : widgetOpacity)
    readonly property real iconSize: 54

    signal appActivated(var app)
    signal appWindowActivated(var win)
    signal panelToggled
    signal tvToggled
    signal grandeToggled

    width: dockRow.implicitWidth + 36
    height: 78

    function isRunning(a) {
        return runningFor !== null ? runningFor(a) : false
    }
    function winFor(a) {
        return windowForId !== null ? windowForId(a) : null
    }
    function activateApp(a) {
        var w = winFor(a)
        if (w !== null && w !== undefined)
            appWindowActivated(w)
        else
            appActivated(a)
    }

    // High-tier only shadow (one rectangle, never per-icon).
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 6
        radius: 30
        color: "#000000"
        opacity: 0.35
        visible: dockRoot.tier === "high" && !dockRoot.tierBasic
    }

    Rectangle {
        anchors.fill: parent
        radius: 30
        color: Qt.rgba(31 / 255, 39 / 255, 57 / 255, dockRoot.dockOpacity)
        border.color: dockRoot.tier === "high" ? dockRoot.accentColor : "#33FFFFFF"
        border.width: 1
    }

    Row {
        id: dockRow
        anchors.centerIn: parent
        spacing: 14

        Repeater {
            model: dockRoot.dockApps
            delegate: SquircleTile {
                appName: modelData.name_es && modelData.name_es !== ""
                         ? modelData.name_es : modelData.name
                iconName: modelData.icon ? modelData.icon : ""
                tileColor: "#2F7FE0"
                accentColor: dockRoot.accentColor
                tier: dockRoot.tier
                radiusFactor: dockRoot.radiusFactor
                showLabel: false
                tileSize: dockRoot.iconSize
                running: dockRoot.isRunning(modelData)
                onActivated: dockRoot.activateApp(modelData)
            }
        }

        Rectangle {
            width: 1; height: 44
            anchors.verticalCenter: parent.verticalCenter
            color: "#33FFFFFF"
            visible: dockRoot.dockApps.length > 0
        }

        // Panel (opens the ControlCenter overlay)
        Item {
            width: dockRoot.iconSize + 20
            height: dockRoot.iconSize + 4
            Accessible.role: Accessible.Button
            Accessible.name: "Panel de control"
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                width: dockRoot.iconSize; height: dockRoot.iconSize
                radius: width * dockRoot.radiusFactor
                color: "#2B364E"
                border.color: "#33FFFFFF"; border.width: 1
                Grid {
                    anchors.centerIn: parent
                    columns: 2; spacing: 4
                    Repeater {
                        model: 4
                        Rectangle {
                            width: 11; height: 11; radius: 3
                            color: "#FFFFFF"
                        }
                    }
                }
            }
            MouseArea {
                anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: dockRoot.panelToggled()
            }
        }

        // Modo TV (fullscreen TV surface)
        Item {
            width: dockRoot.iconSize + 20
            height: dockRoot.iconSize + 4
            Accessible.role: Accessible.Button
            Accessible.name: "Modo TV"
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                width: dockRoot.iconSize; height: dockRoot.iconSize
                radius: width * dockRoot.radiusFactor
                color: "#2B364E"
                border.color: "#33FFFFFF"; border.width: 1
                Rectangle {
                    anchors.centerIn: parent
                    width: 26; height: 18; radius: 4
                    color: "transparent"
                    border.color: "#FFFFFF"; border.width: 2
                    Rectangle {
                        anchors.centerIn: parent
                        width: 0; height: 0
                        color: "transparent"
                        visible: false
                    }
                    Text {
                        anchors.centerIn: parent
                        text: "\u25b6"
                        color: "#FFFFFF"; font.pixelSize: 10
                        font.family: "Sans Serif"
                    }
                }
            }
            MouseArea {
                anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: dockRoot.tvToggled()
            }
        }

        // Grande (toggle fullscreen staying on Inicio)
        Item {
            width: dockRoot.iconSize + 20
            height: dockRoot.iconSize + 4
            Accessible.role: Accessible.Button
            Accessible.name: "Grande, pantalla completa"
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                width: dockRoot.iconSize; height: dockRoot.iconSize
                radius: width * dockRoot.radiusFactor
                color: "#2B364E"
                border.color: "#33FFFFFF"; border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: "\u2197"
                    color: "#FFFFFF"; font.pixelSize: 22; font.bold: true
                    font.family: "Sans Serif"
                }
            }
            MouseArea {
                anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: dockRoot.grandeToggled()
            }
        }
    }
}
