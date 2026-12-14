import QtQuick
import Angora

// Her widget'ın kök öğesi. Ev sahibi (Bildirim Merkezi, Bugün, Masaüstü, galeri) `yuva`yı verir; widget
// boyut / ayar / görünürlük bilgisini buradan okur, veriyi veri() ile ister. Ölçüler Apple'ın taban
// ölçüleridir (küçük 158×158); ev sahibi gerektiği kadar ölçekler. Zemin verilmezse ev sahibinin cam
// malzemesi görünür (masaüstünde duvar kâğıdının bulanığı). Ayrıntı: docs/widget.md
Item {
    id: k
    readonly property bool widgetKutu: true

    // ── Ev sahibinden ─────────────────────────────────────────
    property var yuva: null
    readonly property string boyut: yuva && yuva.boyut ? yuva.boyut : "k"
    readonly property var ayar: yuva && yuva.ayar ? yuva.ayar : ({})
    readonly property bool gorunur: yuva ? yuva.gorunur !== false : true
    readonly property bool onizleme: !!(yuva && yuva.onizleme)
    readonly property string hedef: yuva && yuva.hedef ? yuva.hedef : ""
    readonly property bool arkaplanda: !!(yuva && yuva.arkaplanda)   // masaüstünde bir uygulama önde: daha seyrek yenile
    readonly property string kimlik: yuva && yuva.kimlik ? yuva.kimlik : ""
    readonly property bool kucuk: boyut === "k"
    readonly property bool orta: boyut === "o"
    readonly property bool buyuk: boyut === "b" || boyut === "cb"
    readonly property bool cokBuyuk: boyut === "cb"

    // ── Görünüm ──────────────────────────────────────────────
    property color zemin: "transparent"
    property Gradient zeminGradyan: null
    property bool koyuZemin: false            // fotoğraf / renkli zemin: yazılar beyaz
    property bool acikZemin: false            // açık renkli zemin (ör. not kâğıdı): yazılar koyu
    readonly property bool koyu: koyuZemin || (!acikZemin && Tema.koyu)
    readonly property color metin: koyu ? "#FFFFFF" : "#1D1D1F"
    readonly property color metin2: koyu ? "#99EBEBF5" : "#993C3C43"
    readonly property color metin3: koyu ? "#4DEBEBF5" : "#4D3C3C43"
    readonly property color ayrac: koyu ? "#26FFFFFF" : "#1A3C3C43"
    readonly property color dolgu2: koyu ? "#1FFFFFFF" : "#0F000000"   // iç kutu / iz zemini
    property color vurgu: Tema.vurgu
    property int dolgu: 16
    readonly property string yazi: Tema.yazi

    readonly property var tabanlar: ({ k: [158, 158], o: [338, 158], b: [338, 354], cb: [718, 354] })
    width: (tabanlar[boyut] || tabanlar.k)[0]
    height: (tabanlar[boyut] || tabanlar.k)[1]

    // Qt 6.8: rengi saydam Rectangle gradyanı çizmiyor; gradyan varken opak taban renk ver
    Rectangle { anchors.fill: parent; color: k.zeminGradyan ? "white" : k.zemin; gradient: k.zeminGradyan; visible: k.zeminGradyan !== null || k.zemin.a > 0 }
    default property alias icerik: govde.data
    Item { id: govde; anchors.fill: parent; anchors.margins: k.dolgu }

    // ── Veri ─────────────────────────────────────────────────
    // veri("hava", {enlem, boylam}) → son veri ({} = henüz yok). Görünürken bayatsa arka planda yenilenir.
    property int yenileme: 60000
    property int tik: 0
    Timer { interval: Math.max(1000, k.yenileme) * (k.arkaplanda ? 6 : 1); running: k.gorunur && k.visible; repeat: true; onTriggered: k.tik++ }
    // Ertelenir: gorunur ilk kez bir bağlamanın içinde hesaplanınca aynı bağlamayı yeniden tetiklemesin
    function _tikla() { tik++ }
    onGorunurChanged: if (gorunur) Qt.callLater(_tikla)
    function veri(kaynak, secenek) {
        if (typeof Sistem === "undefined" || !Sistem.widget) return ({})
        var _ = k.tik + Sistem.widget.surum
        var a = k.gorunur && k.visible ? Sistem.widget.iste(kaynak, secenek || {}) : Sistem.widget.anahtar(kaynak, secenek || {})
        return Sistem.widget.al(a) || ({})
    }
    function hataVar(kaynak, secenek) {
        var _ = Sistem.widget.surum
        return Sistem.widget.hatali(Sistem.widget.anahtar(kaynak, secenek || {}))
    }

    // ── Eylemler ─────────────────────────────────────────────
    function ayarla(ad, deger) { if (yuva && yuva.ayarla) yuva.ayarla(ad, deger) }
    // "Widget'ı Düzenle" sayfasını açar (boş durumdaki "Konum seç", "Fotoğraf seç" gibi eylemler için)
    function duzenle() { if (!onizleme && yuva && yuva.duzenle) yuva.duzenle() }
    // Uygulama kimliği (angora-ayarlar), dosya yolu ya da adres açar; açılır paneli kapatır.
    function ac(hedef) {
        if (onizleme || !hedef) return
        if (String(hedef).indexOf("/") >= 0 || String(hedef).indexOf(":") >= 0) Sistem.ac(hedef)
        else Sistem.baslat(hedef)
        if (yuva && yuva.kapat) yuva.kapat()
    }
    function bildir(baslik, govde, simge) { if (yuva && yuva.bildir) yuva.bildir(baslik, govde, simge || "") }

    // ── Biçim yardımcıları ───────────────────────────────────
    readonly property var tr: Qt.locale("tr_TR")
    function sayi(d, basamak) {
        if (d === undefined || d === null || isNaN(d)) return "—"
        return Number(d).toLocaleString(tr, "f", basamak === undefined ? 0 : basamak)
    }
    function derece(d) { return d === undefined || d === null ? "—" : Math.round(d) + "°" }
    function yuzde(d) { return d === undefined || d === null ? "—" : (d > 0 ? "+" : d < 0 ? "−" : "") + "%" + Math.abs(d).toLocaleString(tr, "f", 2) }
    function bayt(b) { return Tema.boyutYazi(b || 0) }
    function hiz(b) { return Tema.boyutYazi(b || 0) + "/sn" }
    function onceYazi(ms) {
        var s = Math.max(0, Math.floor((Date.now() - ms) / 1000))
        if (s < 60) return "şimdi"
        if (s < 3600) return Math.floor(s / 60) + " dk önce"
        if (s < 86400) return Math.floor(s / 3600) + " sa önce"
        var g = Math.floor(s / 86400)
        return g === 1 ? "dün" : g + " gün önce"
    }
}
