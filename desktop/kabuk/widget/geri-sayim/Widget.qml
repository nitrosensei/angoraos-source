import QtQuick
import Angora
import AngoraWidget

// Geri Sayım: seçilen güne kalan gün (bir günden azsa saat). "Her yıl yinele" açıksa geçen tarih bir
// sonraki yıla taşınır. Tarih seçilmemişse "Tarih Seç" ile ayar sayfası açılır.
WidgetKutu {
    id: w
    property date simdi: new Date()
    Timer { interval: 60000; running: w.gorunur; repeat: true; triggeredOnStart: true; onTriggered: w.simdi = new Date() }
    readonly property var parca: /^(\d{4})-(\d{2})-(\d{2})$/.exec(ayar.tarih || "")
    readonly property bool var_: !!parca
    readonly property date hedefGun: {
        if (!parca) return new Date(0)
        var d = new Date(+parca[1], +parca[2] - 1, +parca[3])
        if (ayar.yillik === true) {
            var bugun = new Date(simdi.getFullYear(), simdi.getMonth(), simdi.getDate())
            d = new Date(simdi.getFullYear(), +parca[2] - 1, +parca[3])
            if (d < bugun) d = new Date(simdi.getFullYear() + 1, +parca[2] - 1, +parca[3])
        }
        return d
    }
    readonly property int gun: Math.round((hedefGun - new Date(simdi.getFullYear(), simdi.getMonth(), simdi.getDate())) / 86400000)
    readonly property int saat: Math.max(0, Math.ceil((hedefGun - simdi) / 3600000))
    readonly property string buyukYazi: gun === 0 ? "Bugün" : String(Math.abs(gun))
    readonly property string altYazi: gun === 0 ? "" : gun > 0 ? (gun === 1 ? "gün kaldı · yarın" : "gün kaldı") : "gün önceydi"
    readonly property string ayrinti: {
        var a = Math.abs(gun)
        if (a < 14) return ""
        var h = Math.floor(a / 7), g = a % 7
        return h + " hafta" + (g ? " " + g + " gün" : "")
    }
    readonly property color renk: ayar.renk || "#FF375F"

    zeminGradyan: Gradient {
        GradientStop { position: 0; color: w.var_ ? Qt.lighter(w.renk, 1.12) : "transparent" }
        GradientStop { position: 1; color: w.var_ ? Qt.darker(w.renk, 1.35) : "transparent" }
    }
    koyuZemin: var_

    Bos { visible: !w.var_; simge: 0xF051F; yazi: "Neye geri sayalım?"; eylem: "Tarih Seç"; onTik: w.duzenle() }

    WSimge { visible: w.var_; kod: parseInt(w.ayar.simge || "F09D3", 16); boyut: 22; color: "white" }
    WYazi {
        visible: w.var_ && !w.kucuk
        anchors.right: parent.right
        text: w.hedefGun.toLocaleDateString(w.tr, "d MMMM yyyy, dddd"); boyut: 12; color: "#D9FFFFFF"
    }
    Column {
        visible: w.var_
        anchors.bottom: parent.bottom
        width: parent.width
        spacing: 0
        Row {
            spacing: 6
            WYazi { id: sayi; text: w.buyukYazi; boyut: w.gun === 0 ? 34 : (w.kucuk ? 46 : 52); kalinlik: Font.DemiBold; color: "white" }
            WYazi { anchors.baseline: sayi.baseline; visible: !w.kucuk && w.altYazi !== ""; text: w.altYazi; boyut: 15; kalinlik: Font.DemiBold; color: "#E6FFFFFF" }
        }
        WYazi { visible: w.kucuk && w.altYazi !== ""; text: w.altYazi; boyut: 12; kalinlik: Font.DemiBold; color: "#E6FFFFFF" }
        WYazi { width: parent.width; text: (w.ayar.baslik || "Geri sayım") + (w.ayrinti && !w.kucuk ? " · " + w.ayrinti : "")
                boyut: w.kucuk ? 13 : 14; kalinlik: Font.DemiBold; color: "white"; topPadding: 2
                wrapMode: Text.Wrap; maximumLineCount: w.kucuk ? 2 : 1 }
    }
}
