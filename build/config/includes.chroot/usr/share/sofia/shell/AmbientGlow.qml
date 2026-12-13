import QtQuick 2.15

// AmbientGlow: one radial halo quad behind the content, centred on
// the focused card, tinted with the focused app accent. Plain
// Canvas radial gradient (no layer/shader items), repainted only
// when the tint changes. Tier gating: Basic absent (visible false,
// nothing rasterised), Balanced static faint (opacity 0.18, travel
// duration 0), High animated travel (300ms) + colour follow.
Item {
    id: glowRoot

    property color tint: "#388CF8"
    property string tier: "balanced"
    property bool active: false

    width: 720
    height: 720
    visible: active && tier !== "basic"
    opacity: tier === "high" ? 0.78 : 0.18

    Behavior on x {
        NumberAnimation {
            duration: glowRoot.tier === "high" ? 300 : 0
            easing.type: Easing.OutCubic
        }
    }
    Behavior on y {
        NumberAnimation {
            duration: glowRoot.tier === "high" ? 300 : 0
            easing.type: Easing.OutCubic
        }
    }

    onTintChanged: glowCanvas.requestPaint()

    Canvas {
        id: glowCanvas
        anchors.fill: parent
        onPaint: {
            var ctx = getContext("2d");
            ctx.resetTransform();
            ctx.clearRect(0, 0, width, height);
            var grad = ctx.createRadialGradient(width / 2, height / 2, 0,
                                                 width / 2, height / 2, width / 2);
            var c = glowRoot.tint;
            grad.addColorStop(0, Qt.rgba(c.r, c.g, c.b, 0.85));
            grad.addColorStop(0.35, Qt.rgba(c.r, c.g, c.b, 0.38));
            grad.addColorStop(0.7, Qt.rgba(c.r, c.g, c.b, 0.12));
            grad.addColorStop(1, Qt.rgba(c.r, c.g, c.b, 0));
            ctx.fillStyle = grad;
            ctx.fillRect(0, 0, width, height);
        }
        Component.onCompleted: requestPaint()
    }
}
