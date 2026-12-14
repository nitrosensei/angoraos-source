import QtQuick
import Angora

// Denetim Merkezi'ndeki "Ev" karosu: başlık Ev uygulamasını açar, altında en çok dört
// sık kullanılan sahne/aygıt yuvarlak düğme olarak durur. Yalnız onaysız açılıp kapanabilen
// türler gösterilir (kilit, garaj kapısı, alarm Denetim Merkezi'nden tetiklenmez).
// Bir ev bağlı değilse görünmez.
Rectangle {
    id: e
    signal acIstendi
    readonly property var tamamTurler: ["sahne", "betik", "dugme", "isik", "anahtar", "fan", "medya"]
    property var ogeler: []
    function tazele() {
        var y = Ev.yapi || {}, l = [], kaynak = (y.favoriSahneler || []).concat(y.favoriler || [])
        for (var i = 0; i < kaynak.length && l.length < 4; i++) {
            var d = Ev.karo(kaynak[i])
            if (d && d.kimlik && e.tamamTurler.indexOf(d.tur) >= 0 && !d.yanitYok) l.push(d)
        }
        ogeler = l
    }
    Component.onCompleted: tazele()
    Connections {
        target: Ev
        function onYapiDegisti() { e.tazele() }
        function onKarolarDegisti(l) {
            for (var i = 0; i < e.ogeler.length; i++)
                if (l.length === 0 || l.indexOf(e.ogeler[i].kimlik) >= 0) { e.tazele(); return }
        }
    }
    readonly property string evAdi: (Ev.etkinEv || {}).ad || ""

    visible: (Ev.evler || []).length > 0
    height: visible ? (ogeler.length ? 118 : 52) : 0
    radius: 12
    color: Tema.koyu ? "#40FFFFFF" : "#B3FFFFFF"

    Item {
        id: baslik
        width: parent.width; height: 44
        Rectangle { x: 10; y: 8; width: 30; height: 30; radius: 15; color: "#FF9F0A"
                    Simge { anchors.centerIn: parent; kod: Ev.ik.ev; boyut: 16; color: "white" } }
        Column {
            x: 48; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 74
            Text { text: "Ev"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
            Text { text: Ev.durum === "bagli" ? e.evAdi : Ev.durumYazi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                   width: parent.width; elide: Text.ElideRight }
        }
        Simge { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                kod: Ev.ik.ileri; boyut: 14; color: Tema.metin3 }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: e.acIstendi() }
    }
    Row {
        visible: e.ogeler.length > 0
        x: 10; y: 48; spacing: (parent.width - 20 - 4 * 56) / 3
        Repeater {
            model: e.ogeler
            Column {
                id: o
                required property var modelData
                width: 56; spacing: 4
                readonly property bool sahneMi: ["sahne", "betik", "dugme"].indexOf(modelData.tur) >= 0
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 44; height: 44; radius: 22
                    color: o.modelData.acik ? (o.modelData.renk || Tema.vurgu) : (Tema.koyu ? "#4A4A4E" : "#D8D8DC")
                    scale: ma.pressed ? 0.92 : 1
                    Behavior on scale { NumberAnimation { duration: 90 } }
                    Behavior on color { ColorAnimation { duration: 160 } }
                    Simge { anchors.centerIn: parent; kod: o.modelData.simge || Ev.ik.ev; boyut: 20
                            color: o.modelData.acik ? "white" : Tema.metin }
                    MouseArea { id: ma; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Ev.dokun(o.modelData.kimlik) }
                }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                       text: o.modelData.ad || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 10 }
            }
        }
    }
}
