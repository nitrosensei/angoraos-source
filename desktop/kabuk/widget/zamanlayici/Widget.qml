import QtQuick
import Angora
import AngoraWidget

// Zamanlayıcı / Pomodoro. Durum örneğin ayarında tek anahtarda tutulur (panel kapanıp açılınca, kabuk yeniden
// başlayınca da sürer):  durum = { sure: ms, bitis: ms (çalışırken), kalan: ms (duraklatılınca), calisiyor, tur, sayac }
// Süre dolunca bildirim gönderilir; Pomodoro'da odak ↔ mola sırayla gelir.
WidgetKutu {
    id: w
    dolgu: kucuk ? 14 : 16
    readonly property bool pomodoro: ayar.mod === "pomodoro"
    readonly property int odakDk: ayar.odak || 25
    readonly property int molaDk: ayar.mola || 5
    readonly property var d: ayar.durum || ({})
    readonly property string tur: pomodoro ? (d.tur === "mola" ? "mola" : "odak") : "zamanlayici"
    readonly property real sure: pomodoro ? (tur === "mola" ? molaDk : odakDk) * 60000 : (d.sure || 25 * 60000)
    readonly property bool calisiyor: !!d.calisiyor && d.bitis > 0
    readonly property bool duraklatildi: !calisiyor && d.kalan > 0 && d.kalan < sure
    readonly property bool bos: !calisiyor && !duraklatildi
    readonly property color renk: tur === "mola" ? "#30D158" : "#FF9F0A"
    property real simdi: Date.now()
    readonly property real kalan: calisiyor ? Math.max(0, d.bitis - simdi) : (duraklatildi ? d.kalan : sure)
    readonly property real oran: sure > 0 ? kalan / sure : 0

    Timer { interval: 250; repeat: true; running: w.calisiyor && w.gorunur; triggeredOnStart: true; onTriggered: w.simdi = Date.now() }
    // Panel kapalıyken de süre dolunca haber ver (saniyede bir hafif denetim)
    Timer {
        interval: 1000; repeat: true
        running: w.calisiyor && !w.onizleme
        triggeredOnStart: true
        onTriggered: if (Date.now() >= w.d.bitis) w.bitti()
    }
    function durumYaz(y) { ayarla("durum", y) }
    function baslat() {
        var y = Object.assign({}, d)
        y.sure = pomodoro ? sure : (d.sure || sure)
        y.bitis = Date.now() + (duraklatildi ? d.kalan : sure)
        y.kalan = 0; y.calisiyor = true
        durumYaz(y)
    }
    function duraklat() {
        var y = Object.assign({}, d)
        y.kalan = Math.max(0, d.bitis - Date.now()); y.bitis = 0; y.calisiyor = false
        durumYaz(y)
    }
    function sifirla() {
        var y = Object.assign({}, d)
        y.bitis = 0; y.kalan = 0; y.calisiyor = false
        durumYaz(y)
    }
    function sec(dk) { var y = Object.assign({}, d); y.sure = dk * 60000; y.bitis = 0; y.kalan = 0; y.calisiyor = false; durumYaz(y) }
    function bitti() {
        // Aynı örnek birden çok yerde çiziliyorsa (galeri) yalnız ilki bildirir: durum zaten kapandıysa çık
        var g = ayar.durum || {}
        if (!g.calisiyor || g.bitis > Date.now() + 300) return
        var y = Object.assign({}, g)
        y.bitis = 0; y.kalan = 0; y.calisiyor = false
        if (pomodoro) {
            if (tur === "odak") { y.tur = "mola"; y.sayac = (g.sayac || 0) + 1; bildir("Odak süresi bitti", molaDk + " dakika mola verin.", "alarm-clock") }
            else { y.tur = "odak"; bildir("Mola bitti", "Yeni odak turuna hazırsınız.", "alarm-clock") }
        } else bildir("Zamanlayıcı", "Süre doldu (" + sureYazi(sure) + ").", "alarm-clock")
        durumYaz(y)
    }
    function saatYazi(ms) {
        var s = Math.ceil(ms / 1000), sa = Math.floor(s / 3600), dk = Math.floor(s % 3600 / 60), sn = s % 60
        return (sa > 0 ? sa + ":" + (dk < 10 ? "0" : "") : "") + dk + ":" + (sn < 10 ? "0" : "") + sn
    }
    function sureYazi(ms) { var dk = Math.round(ms / 60000); return dk >= 60 ? (dk / 60).toLocaleString(tr, "f", dk % 60 ? 1 : 0) + " saat" : dk + " dk" }
    readonly property string baslik: pomodoro ? (tur === "mola" ? "Mola" : "Odak") : "Zamanlayıcı"
    readonly property string bitisYazi: calisiyor ? "Bitiş " + Qt.formatTime(new Date(d.bitis), "HH:mm") : duraklatildi ? "Duraklatıldı" : "Hazır"

    WBaslik {
        id: ust
        simge: w.tur === "mola" ? 0xF0176 : 0xF051B
        yazi: w.baslik; renk: w.renk
        sag: w.pomodoro && (w.d.sayac || 0) > 0 ? w.d.sayac + ". tur" : ""
        width: w.orta ? halka.width : parent.width
        visible: w.kucuk
    }

    // Halka + kalan süre
    Halka {
        id: halka
        width: w.kucuk ? 88 : parent.height; height: width
        anchors.bottom: parent.bottom
        deger: w.oran
        kalinlik: w.kucuk ? 7 : 9
        renk: w.renk
        iz: Qt.rgba(w.renk.r, w.renk.g, w.renk.b, 0.22)
        Behavior on deger { enabled: !w.calisiyor; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
        Column {
            anchors.centerIn: parent
            WYazi { anchors.horizontalCenter: parent.horizontalCenter; text: w.saatYazi(w.kalan)
                    boyut: w.kucuk ? (w.kalan >= 3600000 ? 15 : 19) : (w.kalan >= 3600000 ? 22 : 28); kalinlik: Font.DemiBold }
            WYazi { visible: !w.kucuk && w.pomodoro; anchors.horizontalCenter: parent.horizontalCenter; text: w.baslik; tur: 2; boyut: 12
                    color: w.renk; kalinlik: Font.DemiBold }
        }
    }

    // Küçük: sağda düğmeler alt alta
    Column {
        visible: w.kucuk
        anchors.right: parent.right; anchors.verticalCenter: halka.verticalCenter
        spacing: 10
        WDugme { kod: w.calisiyor ? 0xF03E4 : 0xF040A; zemin: w.renk; renk: "white"; simgeBoyut: 18
                 onTik: w.calisiyor ? w.duraklat() : w.baslat() }
        WDugme { kod: 0xF0450; zemin: w.dolgu2; simgeBoyut: 16; visible: !w.bos; onTik: w.sifirla() }
        WDugme { visible: w.bos && !w.pomodoro; zemin: w.dolgu2; simgeBoyut: 14; kod: 0; width: 36; height: 36
                 onTik: { var l = [5, 15, 25, 45, 60], dk = Math.round(w.sure / 60000), i = l.indexOf(dk); w.sec(l[(i + 1) % l.length]) }
                 Column { anchors.centerIn: parent; spacing: -3
                     WYazi { anchors.horizontalCenter: parent.horizontalCenter; text: Math.round(w.sure / 60000); boyut: 12; kalinlik: Font.Bold }
                     WYazi { anchors.horizontalCenter: parent.horizontalCenter; text: "dk"; boyut: 9; tur: 2 } } }
    }

    // Orta: sağda başlık, bitiş saati, hazır süreler, düğmeler
    Column {
        visible: !w.kucuk
        anchors.left: halka.right; anchors.leftMargin: 20; anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        Column {
            width: parent.width
            WBaslik { simge: w.tur === "mola" ? 0xF0176 : 0xF051B; yazi: w.pomodoro ? "Pomodoro" : "Zamanlayıcı"; renk: w.renk
                      sag: w.pomodoro && (w.d.sayac || 0) > 0 ? w.d.sayac + " tur" : "" }
            WYazi { width: parent.width; text: w.bitisYazi; tur: 2; boyut: 13; topPadding: 2 }
        }
        Row {
            visible: !w.pomodoro
            spacing: 6
            Repeater {
                model: [5, 15, 25, 45]
                delegate: Rectangle {
                    required property int modelData
                    readonly property bool secili: Math.round(w.sure / 60000) === modelData
                    width: 38; height: 26; radius: 13
                    color: secili ? Qt.rgba(w.renk.r, w.renk.g, w.renk.b, 0.25) : w.dolgu2
                    opacity: w.bos ? 1 : 0.4
                    WYazi { anchors.centerIn: parent; text: parent.modelData; boyut: 12; kalinlik: Font.DemiBold
                            color: parent.secili ? w.renk : w.metin }
                    MouseArea { anchors.fill: parent; enabled: w.bos; cursorShape: Qt.PointingHandCursor; onClicked: w.sec(parent.modelData) }
                }
            }
        }
        WYazi { visible: w.pomodoro; text: w.odakDk + " dk odak · " + w.molaDk + " dk mola"; tur: 2; boyut: 12 }
        Row {
            spacing: 10
            WDugme { width: 38; height: 38; kod: w.calisiyor ? 0xF03E4 : 0xF040A; zemin: w.renk; renk: "white"; simgeBoyut: 20
                     onTik: w.calisiyor ? w.duraklat() : w.baslat() }
            WDugme { width: 38; height: 38; kod: 0xF0450; zemin: w.dolgu2; simgeBoyut: 18; opacity: w.bos ? 0.35 : 1
                     onTik: if (!w.bos) w.sifirla() }
        }
    }
}
