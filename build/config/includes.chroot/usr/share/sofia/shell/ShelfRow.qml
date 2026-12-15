import QtQuick 2.15

// ShelfRow ("Sugeridas"): horizontal row of large wide cards.
// Parallax: the whole list translates by a clamped +/-12px offset
// following shelf focus travel (220ms ease-out; off on Basic).
// A chevron at the right edge signals horizontal scroll.
Item {
    id: shelfRoot

    property var apps: []
    property string tier: "balanced"
    property bool tvMode: false
    property bool active: false
    // Theme tokens forwarded to FocusCard (fusion themes SS11.7).
    property color themeAccent: "#6AA6FF"
    property real radiusScale: 1.0
    property real iconRadiusFactor: 0.27
    property alias currentIndex: shelfList.currentIndex
    property alias currentItem: shelfList.currentItem
    property alias listView: shelfList

    readonly property real cardW: tvMode ? 260 : 224
    readonly property real cardH: tvMode ? 150 : 122
    readonly property int parallaxX: !active ? 0 : Math.max(-12, Math.min(12, (shelfList.currentIndex - 2) * 6))

    signal appActivated(var app)
    signal appHovered(int idx)
    signal contentMoved
    signal downKey
    signal upKey
    signal enterKey

    function ensureVisible(idx) {
        if (idx >= 0 && idx < apps.length)
            shelfList.positionViewAtIndex(idx, ListView.Contain);
    }

    ListView {
        id: shelfList
        anchors.fill: parent
        orientation: ListView.Horizontal
        spacing: 16
        clip: true
        model: shelfRoot.apps
        currentIndex: 0
        boundsBehavior: Flickable.StopAtBounds
        activeFocusOnTab: false
        cacheBuffer: 300
        highlightFollowsCurrentItem: true
        transform: Translate {
            x: shelfRoot.parallaxX
            Behavior on x {
                NumberAnimation {
                    duration: shelfRoot.tier === "basic" ? 0 : 220
                    easing.type: Easing.OutCubic
                }
            }
        }
        onContentXChanged: shelfRoot.contentMoved()
        Keys.onDownPressed: shelfRoot.downKey()
        Keys.onUpPressed: shelfRoot.upKey()
        Keys.onReturnPressed: shelfRoot.enterKey()
        Keys.onEnterPressed: shelfRoot.enterKey()

        delegate: Item {
            width: shelfRoot.cardW + 16
            height: shelfRoot.cardH + 20

            FocusCard {
                anchors.centerIn: parent
                width: shelfRoot.cardW
                height: shelfRoot.cardH
                variant: "wide"
                appName: modelData.title ? modelData.title : (modelData.name ? modelData.name : "")
                appDesc: modelData.desc ? modelData.desc : ""
                iconName: modelData.icon ? modelData.icon : ""
                accentTop: modelData.aTop ? modelData.aTop : "#388CF8"
                accentMid: modelData.aMid ? modelData.aMid : "#1E5296"
                accentBot: modelData.aBot ? modelData.aBot : "#101C33"
                accentGlow: modelData.aGlow ? modelData.aGlow : "#388CF8"
                focused: shelfRoot.active && ListView.isCurrentItem
                tier: shelfRoot.tier
                tvMode: shelfRoot.tvMode
                radiusScale: shelfRoot.radiusScale
                iconRadiusFactor: shelfRoot.iconRadiusFactor
                accentRing: shelfRoot.themeAccent
                onHovered: {
                    shelfList.currentIndex = index;
                    shelfRoot.appHovered(index);
                }
                onActivated: shelfRoot.appActivated(modelData)
            }
        }
    }

    // Right-edge scroll affordance
    Rectangle {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 34; height: 34; radius: 17
        color: "#E6171E2E"
        border.color: "#59FFFFFF"; border.width: 1
        visible: shelfRoot.apps.length > 1 &&
                 (shelfList.contentX + shelfList.width < shelfList.contentWidth - 6)
        Text {
            anchors.centerIn: parent
            text: "\u203a"; color: "white"
            font.pixelSize: 22; font.bold: true; font.family: "Sans Serif"
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                var nxt = Math.min(shelfRoot.apps.length - 1, shelfList.currentIndex + 1);
                shelfList.currentIndex = nxt;
                shelfRoot.ensureVisible(nxt);
                shelfRoot.appHovered(nxt);
            }
        }
    }
}
