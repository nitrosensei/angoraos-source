import QtQuick
import Angora
import AngoraWidget

// Fotoğraflar (iPhone'daki gibi): öne çıkanlar, geçmişte bugün (anılar), bir klasör ya da seçilen fotoğraflar.
// Fotoğraf belirlenen aralıkla değişir; yüz varsa kırpma yüzü ortalar; dokununca fotoğraf açılır.
WidgetKutu {
    id: w
    readonly property string mod: ayar.mod || "one-cikanlar"
    readonly property bool eksik: (mod === "klasor" && !ayar.klasor) || (mod === "secilen" && !(ayar.fotolar && ayar.fotolar.length))
    readonly property var secenek: mod === "secilen" ? { mod: mod, dosyalar: ayar.fotolar || [] }
                                 : mod === "klasor" ? { mod: mod, klasor: ayar.klasor || "" } : { mod: mod }
    readonly property var d: eksik ? ({}) : veri("fotolar", secenek)
    readonly property var liste: d.fotolar || []
    readonly property bool yuklendi: d.fotolar !== undefined
    yenileme: 5 * 60000
    dolgu: 0

    property date simdi: new Date()
    Timer { interval: 60000; running: w.gorunur; repeat: true; onTriggered: w.simdi = new Date() }
    readonly property real aralik: ayar.degisim === "15dk" ? 900000 : ayar.degisim === "gunluk" ? 86400000 : 3600000
    // Her örnek farklı fotoğrafla başlasın (kimlikten tohum)
    readonly property int tohum: { var h = 7, s = kimlik || "x"; for (var i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) % 100003; return h }
    readonly property int sira: liste.length ? (Math.floor((simdi.getTime() - simdi.getTimezoneOffset() * 60000) / aralik) + tohum) % liste.length : 0
    function foto(n) { return liste.length ? liste[(sira + n) % liste.length] : null }
    readonly property var ana: foto(0)
    zemin: ana ? "#1C1C1E" : "transparent"
    koyuZemin: !!ana

    function tarihYazi(f) {
        if (!f || !f.tarih) return ""
        var t = new Date(f.tarih)
        return t.toLocaleDateString(tr, kucuk ? "d MMM yyyy" : "d MMMM yyyy")
    }

    component Kare: Foto {
        id: kf
        property var f
        yol: f ? f.yol : ""
        readonly property var o: f && w.gorunur ? w.veri("odak", { yol: f.yol }) : ({})
        odakX: o.x !== undefined ? o.x : 0.5
        odakY: o.y !== undefined ? o.y : 0.4
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (kf.f) w.ac(kf.f.yol) }
    }

    // ── Fotoğraf(lar) ──
    Kare {
        id: anaKare
        visible: !!w.ana
        width: w.cokBuyuk && w.liste.length >= 3 ? Math.round(parent.width * 0.62) : parent.width
        height: parent.height
        f: w.ana
    }
    Column {
        visible: w.cokBuyuk && w.liste.length >= 3
        anchors.left: anaKare.right; anchors.leftMargin: 2; anchors.right: parent.right
        height: parent.height
        spacing: 2
        Kare { width: parent.width; height: (parent.height - 2) / 2; f: w.cokBuyuk ? w.foto(1) : null }
        Kare { width: parent.width; height: (parent.height - 2) / 2; f: w.cokBuyuk ? w.foto(2) : null }
    }

    // ── Alt yazı: anı ya da tarih ──
    Rectangle {
        visible: !!w.ana && (w.ana.yil > 0 || w.ayar.tarih !== false)
        width: anaKare.width; height: Math.min(parent.height * 0.5, 80); anchors.bottom: parent.bottom
        gradient: Gradient { GradientStop { position: 0; color: "#00000000" } GradientStop { position: 1; color: "#8C000000" } }
        Column {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.margins: w.kucuk ? 12 : 16
            spacing: 0
            WYazi { visible: !!w.ana && w.ana.yil > 0; width: parent.width; color: "white"; boyut: w.kucuk ? 15 : 17; kalinlik: Font.Bold
                    text: w.ana && w.ana.yil > 0 ? (w.ana.yil === 1 ? "1 yıl önce bugün" : w.ana.yil + " yıl önce bugün") : "" }
            WYazi { visible: w.ayar.tarih !== false || (!!w.ana && w.ana.yil > 0); width: parent.width; color: "#E6FFFFFF"
                    boyut: 12; kalinlik: Font.DemiBold; text: w.tarihYazi(w.ana) }
        }
    }

    // ── Boş durumlar ──
    Item {
        visible: !w.ana
        anchors.fill: parent; anchors.margins: 14
        Bos {
            simge: 0xF02F9
            yazi: w.mod === "klasor" && w.eksik ? "Gösterilecek bir klasör seçin"
                 : w.mod === "secilen" && w.eksik ? "Widget'ta görmek istediğiniz fotoğrafları seçin"
                 : !w.yuklendi ? "Yükleniyor…"
                 : w.mod === "anilar" ? "Geçmiş yıllarda bu hafta çekilmiş fotoğraf yok"
                 : w.mod === "klasor" ? "Bu klasörde fotoğraf yok"
                 : "Resimler klasörünüzde henüz fotoğraf yok"
            eylem: !w.yuklendi && !w.eksik ? "" : w.mod === "anilar" ? "Öne Çıkanları Göster" : w.mod === "klasor" ? "Klasör Seç" : "Fotoğraf Seç"
            onTik: { if (w.mod === "anilar") w.ayarla("mod", "one-cikanlar"); else w.duzenle() }
        }
    }
}
