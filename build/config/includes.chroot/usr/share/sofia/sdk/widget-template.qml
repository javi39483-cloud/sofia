import QtQuick 2.15
import QtQuick.Layouts 1.15

// Sofia SDK · Plantilla de widget transparente estilo reloj (Task 12).
// Item suelto (sin ventana): la Shell lo coloca sobre el escritorio.
// Reloj grande + fecha, sin fondo (o fondo sutil opcional).
Item {
    id: root
    width: 340
    height: 150

    readonly property color inkText: "#FFFFFF"
    readonly property color subText: "#D7DEEB"

    property string clockText: "--:--"
    property string dateText: ""

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    function refreshClock() {
        var dias = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"];
        var meses = ["enero", "febrero", "marzo", "abril", "mayo", "junio",
                     "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"];
        var d = new Date();
        clockText = pad2(d.getHours()) + ":" + pad2(d.getMinutes());
        dateText = dias[d.getDay()] + " " + d.getDate() + " de " + meses[d.getMonth()];
    }

    Timer {
        interval: 1000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.refreshClock()
    }

    ColumnLayout {
        anchors.centerIn: parent
        spacing: 4

        Text {
            Layout.alignment: Qt.AlignHCenter
            text: root.clockText; color: root.inkText
            font.pixelSize: 64; font.bold: true; font.family: "Sans Serif"
            style: Text.Outline; styleColor: "#66000000"
        }
        Text {
            Layout.alignment: Qt.AlignHCenter
            text: root.dateText; color: root.subText
            font.pixelSize: 16; font.family: "Sans Serif"
            style: Text.Outline; styleColor: "#66000000"
        }
    }

    Component.onCompleted: root.refreshClock()
}
