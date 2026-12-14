import QtQuick
import Angora
import AngoraWidget

// Ağ: bağlantı (Wi‑Fi adı ve sinyal / Ethernet) ve anlık indirme–yükleme hızı, son bir dakikanın grafiği.
WidgetKutu {
    id: w
    yenileme: 2000
    readonly property var d: Sistem.durum
    readonly property var v: veri("sistem")
    readonly property bool olcum: v.indir !== undefined
    readonly property bool wifi: !!d.wifiAg
    readonly property bool bagli: !!d.agBagli || wifi || !!d.ethernet
    readonly property string ad: wifi ? d.wifiAg : d.ethernet ? "Ethernet" : bagli ? "Bağlı" : "Bağlantı yok"
    readonly property int simge: !bagli ? 0xF05AA : wifi ? 0xF05A9 : 0xF0200
    readonly property var gecmis: v.gecmis || {}
    function sinyal(g) { return g >= 70 ? "Güçlü sinyal" : g >= 40 ? "İyi sinyal" : "Zayıf sinyal" }

    WBaslik { id: bas; simge: w.simge; yazi: w.ad; renk: w.bagli ? "#0A84FF" : "#FF453A"
              sag: w.orta && w.wifi ? "%" + w.d.wifiGuc : "" }
    WYazi { id: alt; y: bas.height + 2; width: parent.width; tur: 2; boyut: 11
            text: !w.bagli ? "Ağ ayarlarını açmak için dokunun" : w.wifi ? w.sinyal(w.d.wifiGuc) : "Kablolu bağlantı" }

    // Hızlar
    Grid {
        id: hizlar
        y: w.kucuk ? alt.y + alt.height + 12 : alt.y + alt.height + 14
        columns: w.kucuk ? 1 : 2
        columnSpacing: 22; rowSpacing: 6
        Repeater {
            model: [["indir", 0xF0045, "#30D158", "İndirme"], ["yukle", 0xF005D, "#0A84FF", "Yükleme"]]
            delegate: Row {
                required property var modelData
                spacing: 6
                Rectangle { width: 22; height: 22; radius: 11; color: Qt.rgba(Qt.color(modelData[2]).r, Qt.color(modelData[2]).g, Qt.color(modelData[2]).b, 0.2)
                    anchors.verticalCenter: parent.verticalCenter
                    WSimge { anchors.centerIn: parent; kod: modelData[1]; boyut: 15; color: modelData[2] } }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    WYazi { text: w.olcum ? w.hiz(w.v[modelData[0]]) : "—"; boyut: w.kucuk ? 15 : 17; kalinlik: Font.DemiBold }
                    WYazi { visible: !w.kucuk; text: modelData[3]; tur: 2; boyut: 11 }
                }
            }
        }
    }
    // Grafik
    Item {
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.top: hizlar.bottom; anchors.topMargin: 10
        Cizgi { anchors.fill: parent; degerler: w.gecmis.indir || []; renk: "#30D158"; enAz: 0
                enCok: Math.max(1024, Math.max.apply(null, (w.gecmis.indir || [0]).concat(w.gecmis.yukle || [0]))) }
        Cizgi { anchors.fill: parent; degerler: w.gecmis.yukle || []; renk: "#0A84FF"; dolgu: false; enAz: 0
                enCok: Math.max(1024, Math.max.apply(null, (w.gecmis.indir || [0]).concat(w.gecmis.yukle || [0]))) }
    }
    MouseArea { anchors.fill: parent; enabled: !w.bagli; onClicked: Sistem.ayarlariAc("ag") }
}
