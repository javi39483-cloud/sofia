import QtQuick 2.15
import QtQuick.Controls 2.15

// AppLibraryView: auto clusters by category (DESIGN SS2/SS4).
// Deterministic keyword rules over the apps model categories/id/
// name (no AI in v1). Clusters render mini squircles; click or
// Enter-from-cluster opens the app (keyboard focus inside a
// cluster is v1.1, declared in the design doc).
Item {
    id: libRoot

    property var apps: []
    property string tier: "balanced"
    property real radiusFactor: 0.27
    property real fontScale: 1.0
    property var clustersModel: []

    signal appActivated(var app)

    function appHay(a) {
        var cats = "";
        if (a.categories) {
            for (var c = 0; c < a.categories.length; c++)
                cats += " " + a.categories[c];
        }
        return ((a.id || "") + " " + (a.name || "") + " "
                + (a.name_es || "") + cats).toLowerCase();
    }

    function rebuildClusters() {
        var defs = [
            { title: "Oficina", keys: ["office", "word", "writer", "calc",
                                        "impress", "notas", "note", "document",
                                        "spread", "present", "pdf", "correo",
                                        "mail", "lectura", "visor"] },
            { title: "Multimedia", keys: ["audio", "video", "music", "música",
                                           "musica", "photo", "foto", "image",
                                           "imagen", "play", "spotify"] },
            { title: "Web y lugares", keys: ["web", "browser", "navegador",
                                              "firefox", "network", "chat",
                                              "mensaj", "folder", "carpeta",
                                              "file"] }
        ];
        var grouped = [];
        var used = [];
        var d, i, k;
        for (d = 0; d < defs.length; d++) {
            var members = [];
            for (i = 0; i < apps.length; i++) {
                var hay = appHay(apps[i]);
                var hit = false;
                for (k = 0; k < defs[d].keys.length; k++) {
                    if (hay.indexOf(defs[d].keys[k]) >= 0) { hit = true; break; }
                }
                if (hit) { members.push(apps[i]); used.push(apps[i]); }
            }
            grouped.push({ title: defs[d].title, members: members });
        }
        // Sistema: settings/system-y, then whatever is left -> Otros.
        var sistema = [];
        var otros = [];
        for (i = 0; i < apps.length; i++) {
            var a = apps[i];
            var taken = false;
            for (k = 0; k < used.length; k++) {
                if (used[k] === a) { taken = true; break; }
            }
            if (taken) continue;
            var hay2 = appHay(a);
            if (hay2.indexOf("sistema") >= 0 || hay2.indexOf("ajuste") >= 0
                || hay2.indexOf("setting") >= 0 || hay2.indexOf("system") >= 0
                || hay2.indexOf("util") >= 0 || hay2.indexOf("herramienta") >= 0)
                sistema.push(a);
            else
                otros.push(a);
        }
        grouped.push({ title: "Sistema", members: sistema });
        grouped.push({ title: "Otros", members: otros });
        var out = [];
        for (d = 0; d < grouped.length; d++) {
            if (grouped[d].members.length > 0) out.push(grouped[d]);
        }
        clustersModel = out;
    }

    onAppsChanged: rebuildClusters()
    Component.onCompleted: rebuildClusters()

    Flickable {
        anchors.fill: parent
        clip: true
        contentHeight: libColumn.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded; width: 12; minimumSize: 0.18; anchors.right: parent.right; anchors.rightMargin: 2; background: Rectangle { implicitWidth: 12; radius: 6; color: "#1B2436" } contentItem: Rectangle { implicitWidth: 8; radius: 4; color: parent.pressed ? "#FFFFFF" : "#5A6E96" } }

        Column {
            id: libColumn
            width: parent.width
            spacing: 18

            Text {
                visible: libRoot.apps.length === 0
                text: "Sin aplicaciones en el modelo todavía."
                color: "#B8C2D9"; font.pixelSize: 14; font.family: "Sans Serif"
            }

            Repeater {
                model: libRoot.clustersModel
                delegate: Column {
                    width: libColumn.width
                    spacing: 8
                    Text {
                        text: modelData.title
                        color: "#FFFFFF"
                        font.pixelSize: Math.round(15 * libRoot.fontScale)
                        font.bold: true
                        font.family: "Sans Serif"
                    }
                    Flow {
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: modelData.members
                            delegate: SquircleTile {
                                appName: modelData.name_es && modelData.name_es !== ""
                                         ? modelData.name_es : modelData.name
                                iconName: modelData.icon ? modelData.icon : ""
                                tileColor: "#2F7FE0"
                                tier: libRoot.tier
                                radiusFactor: libRoot.radiusFactor
                                labelScale: libRoot.fontScale
                                tileSize: 48
                                onActivated: libRoot.appActivated(modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
