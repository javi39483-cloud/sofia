import QtQuick 2.15
import QtQuick.Window 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

// Sofia Calculadora (Task 6/7): own basic calculator. Launched through
// the proven sofia-shell QML host (/usr/bin/sofia-shell <this file>),
// so the bridge context property exists but is unused here. Keyboard:
// digits, +, -, *, /, ., Enter/= equal, Backspace, Esc clear.
Window {
    id: root
    visible: true
    width: 420
    height: 580
    x: Screen.width / 2 - width / 2
    y: Screen.height / 2 - height / 2
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "Calculadora"

    readonly property color sofiaBlue: "#388CF8"
    readonly property color sofiaViolet: "#7A3FF2"
    readonly property color inkText: "#FFFFFF"
    readonly property color subText: "#B8C2D9"
    readonly property color faintText: "#8FA0BE"
    readonly property color cardColor: "#1F2739"
    readonly property color cardBorder: "#2B364E"

    property string entry: "0"
    property double acc: 0
    property string op: ""
    property bool fresh: true
    property bool error: false
    property string exprLine: ""

    function sym(o) {
        if (o === "+") return "+";
        if (o === "-") return "\u2212";
        if (o === "*") return "\u00d7";
        if (o === "/") return "\u00f7";
        return o;
    }

    function fmt(n) {
        return String(Math.round(n * 1e10) / 1e10);
    }

    function setError(msg) {
        error = true;
        entry = "Error";
        exprLine = msg;
        op = "";
        fresh = true;
    }

    function compute(a, o, b) {
        if (o === "+") return a + b;
        if (o === "-") return a - b;
        if (o === "*") return a * b;
        if (o === "/") {
            if (b === 0) { setError("Divisi\u00f3n por cero no permitida"); return NaN; }
            return a / b;
        }
        return b;
    }

    function pressDigit(d) {
        if (error) clearAll();
        if (fresh || entry === "0") { entry = d; fresh = false; }
        else if (entry.replace("-", "").replace(".", "").length < 12) entry += d;
    }

    function pressDot() {
        if (error) clearAll();
        if (fresh) { entry = "0."; fresh = false; }
        else if (entry.indexOf(".") < 0) entry += ".";
    }

    function pressOp(o) {
        if (error) return;
        var v = parseFloat(entry);
        if (op !== "" && !fresh) {
            var r = compute(acc, op, v);
            if (error) return;
            acc = r;
            entry = fmt(r);
        } else {
            acc = v;
        }
        op = o;
        fresh = true;
        exprLine = fmt(acc) + " " + sym(o);
    }

    function pressEquals() {
        if (error || op === "") return;
        var v = parseFloat(entry);
        var r = compute(acc, op, v);
        if (error) return;
        exprLine = fmt(acc) + " " + sym(op) + " " + fmt(v) + " =";
        entry = fmt(r);
        acc = r;
        op = "";
        fresh = true;
    }

    function pressBack() {
        if (error) { clearAll(); return; }
        if (fresh) return;
        entry = entry.slice(0, -1);
        if (entry === "" || entry === "-") entry = "0";
    }

    function clearAll() {
        entry = "0"; acc = 0; op = ""; fresh = true; error = false; exprLine = "";
    }

    function pressNegate() {
        if (error || entry === "0") return;
        entry = entry.charAt(0) === "-" ? entry.slice(1) : "-" + entry;
    }

    function pressKey(lbl) {
        if (lbl >= "0" && lbl <= "9") pressDigit(lbl);
        else if (lbl === ".") pressDot();
        else if (lbl === "+") pressOp("+");
        else if (lbl === "\u2212") pressOp("-");
        else if (lbl === "\u00d7") pressOp("*");
        else if (lbl === "\u00f7") pressOp("/");
        else if (lbl === "=") pressEquals();
        else if (lbl === "C") clearAll();
        else if (lbl === "\u00b1") pressNegate();
        else if (lbl === "\u232b") pressBack();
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
                    text: "Calculadora"; color: root.inkText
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

            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 112; radius: 20
                color: "#151C2B"
                border.color: root.error ? "#FF8A94" : root.cardBorder
                border.width: root.error ? 2 : 1
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 16; spacing: 8
                    Text {
                        Layout.fillWidth: true
                        text: root.exprLine !== "" ? root.exprLine : " "
                        color: root.faintText; font.pixelSize: 14
                        font.family: "Sans Serif"
                        horizontalAlignment: Text.AlignRight
                        maximumLineCount: 1; elide: Text.ElideLeft
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.entry
                        color: root.error ? "#FF8A94" : root.inkText
                        font.pixelSize: 44; font.bold: true; font.family: "Sans Serif"
                        horizontalAlignment: Text.AlignRight
                        maximumLineCount: 1; elide: Text.ElideLeft
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true; Layout.fillHeight: true
                columns: 4; rowSpacing: 8; columnSpacing: 8

                Repeater {
                    model: ["C", "\u232b", "\u00f7", "\u00d7",
                            "7", "8", "9", "\u2212",
                            "4", "5", "6", "+",
                            "1", "2", "3", "=",
                            "0", ".", "\u00b1"]
                    delegate: Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        Layout.columnSpan: modelData === "0" ? 2 : 1
                        radius: 18
                        scale: btnMouse.pressed ? 0.96 : 1.0
                        Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                        readonly property bool isOp: (modelData === "\u00f7" || modelData === "\u00d7" ||
                                                      modelData === "\u2212" || modelData === "+")
                        readonly property bool isEq: modelData === "="
                        readonly property bool isClear: (modelData === "C" || modelData === "\u232b")
                        gradient: (isOp || isEq) ? opGrad : null
                        color: (isOp || isEq) ? "transparent"
                             : (isClear ? "#3A2430" : "#283044")
                        border.color: root.cardBorder; border.width: 1
                        Gradient {
                            id: opGrad
                            GradientStop { position: 0.0; color: root.sofiaBlue }
                            GradientStop { position: 1.0; color: root.sofiaViolet }
                        }
                        Rectangle {
                            anchors.fill: parent; radius: 18
                            color: btnMouse.pressed ? "#33FFFFFF" : (btnMouse.containsMouse ? "#26FFFFFF" : "transparent")
                        }
                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            color: isClear ? "#FFB3BA" : "white"
                            font.pixelSize: 24; font.bold: true; font.family: "Sans Serif"
                        }
                        MouseArea {
                            id: btnMouse
                            anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.pressKey(modelData)
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                text: "Teclado: n\u00fameros, + \u2212 * /, Enter igual, Esc borrar"
                color: root.faintText; font.pixelSize: 12; font.family: "Sans Serif"
                horizontalAlignment: Text.AlignHCenter
                maximumLineCount: 1; elide: Text.ElideRight
            }
        }
    }

    Item {
        id: focusGrab
        anchors.fill: parent
        focus: true
        Keys.onPressed: {
            var k = event.key;
            if (k >= Qt.Key_0 && k <= Qt.Key_9) {
                root.pressDigit(String(k - Qt.Key_0));
                event.accepted = true;
            } else if (k === Qt.Key_Plus ||
                       (k === Qt.Key_Equal && (event.modifiers & Qt.ShiftModifier))) {
                root.pressOp("+"); event.accepted = true;
            } else if (k === Qt.Key_Minus) {
                root.pressOp("-"); event.accepted = true;
            } else if (k === Qt.Key_Asterisk) {
                root.pressOp("*"); event.accepted = true;
            } else if (k === Qt.Key_Slash) {
                root.pressOp("/"); event.accepted = true;
            } else if (k === Qt.Key_Period || k === Qt.Key_Comma) {
                root.pressDot(); event.accepted = true;
            } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Equal) {
                root.pressEquals(); event.accepted = true;
            } else if (k === Qt.Key_Backspace) {
                root.pressBack(); event.accepted = true;
            } else if (k === Qt.Key_Escape) {
                root.clearAll(); event.accepted = true;
            }
        }
    }

    Component.onCompleted: focusGrab.forceActiveFocus()
}
