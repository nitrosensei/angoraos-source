import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Alt kenar: gezinti. Ayarlar > Gezinti (ayarlar.json "gezinti") üç biçim sunar, değişiklik anında uygulanır:
//   "hareket" (varsayılan, iPadOS): uygulamadayken ortada ince ev çizgisi
//       yukarı kaydır → ana ekran · yukarı kaydırıp bekle → uygulama değiştirici · çizgi boyunca sağa/sola → önceki
//       uygulama · ana ekranda yukarı kaydır → uygulama değiştirici
//   "uc"  üç düğme (Android): Geri · Ana Ekran · Son Uygulamalar ("gezinti_ters": Son Uygulamalar · Ana Ekran · Geri)
//   "iki" iki düğme: Geri + ev hapı (dokun → ana ekran, yukarı kaydır → değiştirici, yana kaydır → önceki uygulama)
// Geri: klavye açıksa klavyeyi indirir; değiştirici / Bildirim Merkezi / arama açıksa kapatır; uygulamada Alt+←
// gönderir (tarayıcılar ve Angora uygulamaları bir önceki sayfaya döner).
// Diğer ayarlar: "ev_cizgisi" (uygulamalarda ev çizgisini göster; gizliyken hareketler yine çalışır),
// "hareket_hassasiyet" ("dusuk" | "normal" | "yuksek": kaydırma eşikleri).
Window {
    id: w
    visible: true
    color: "transparent"
    readonly property string kip: ["uc", "iki"].indexOf(kabuk.a.gezinti) >= 0 ? kabuk.a.gezinti : "hareket"
    readonly property bool dugmeli: kip !== "hareket"
    // Dokunma alanı görünen şeritten yüksek (iPadOS gibi alt kenarın üstünden de yakalanır); ayrılan alan şerit kadar
    height: kabuk.altYukseklik + (dugmeli ? 0 : 16)
    title: "Angora Ev Çubuğu"
    LS.Window.layer: LS.Window.LayerTop
    LS.Window.anchors: LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: kabuk.altYukseklik
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-ev-cubugu"

    readonly property bool duz: kabuk.uygulamada
    // Eşik çarpanı: düşük hassasiyette daha uzun kaydırmak gerekir
    readonly property real kat: kabuk.a.hareket_hassasiyet === "dusuk" ? 1.4 : kabuk.a.hareket_hassasiyet === "yuksek" ? 0.65 : 1
    readonly property color simgeRenk: Tema.koyu || !duz ? "#F2FFFFFF" : "#E6000000"

    Rectangle {
        y: parent.height - kabuk.altYukseklik; width: parent.width; height: kabuk.altYukseklik
        color: Tema.koyu ? "#000000" : "#F2F2F7"
        opacity: w.duz ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tema.sure(220) } }
    }

    // ── Ortak eylemler ──
    function kartYakala() {
        // Değiştirici kartı için öndeki uygulamanın görüntüsü (uygulama hâlâ ekrandayken)
        if (kabuk.uygulamada) {
            var u = kabuk.pencereUygulamasi(kabuk.onPencere)
            Mobil.kartYakala(u ? u.id : kabuk.onPencere.uygulama)
        }
    }
    function geri() {
        var k = Mobil.klavye
        if (k && k.acik) k.goster(false)
        else if (kabuk.degistirici) kabuk.degistirici = false
        else if (kabuk.cekmece !== "") kabuk.cekmeceKapat()
        else if (kabuk.arama) kabuk.aramaKapat()
        else if (kabuk.uygulamada && k) k.tusGonder("alt+Left")
        kabuk.titret(8)
    }
    function anaEkran() { kabuk.eveDon(); kabuk.titret(8) }
    function sonUygulamalar() {
        if (kabuk.degistirici) { kabuk.degistirici = false; kabuk.titret(8); return }
        if (!kabuk.pencereler.length) return
        kabuk.degistiriciAc(); kabuk.titret(8)
    }
    function oncekiUygulama() { if (kabuk.pencereler.length > 1) { kabuk.pencereAc(kabuk.pencereler[1]); kabuk.titret(8) } }

    // ── Hareketler: ev çizgisi ──
    Rectangle {
        id: cizgi
        visible: !w.dugmeli
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: fa.yatayKayma * 0.4
        y: parent.height - 9 - Math.min(6, kabuk.evSurukle / 20)
        width: kabuk.genis ? 150 : 134; height: 5; radius: 2.5
        color: Tema.koyu ? "#F2FFFFFF" : "#E6000000"
        opacity: w.duz && !kabuk.degistirici && (kabuk.a.ev_cizgisi !== false || fa.pressed) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tema.sure(200) } }
    }

    MouseArea {
        id: fa
        enabled: !w.dugmeli
        anchors.fill: parent
        property real basX: 0
        property real basY: 0
        property real sonY: 0
        property real sonZaman: 0
        property real sonHareket: 0
        property real hiz: 0
        property real sonX: 0
        property real yatayHiz: 0
        property real yatayKayma: 0
        property bool yatay: false
        onPressed: (m) => {
            basX = m.x; basY = m.y; sonY = m.y; sonX = m.x; sonZaman = Date.now(); sonHareket = sonZaman; hiz = 0; yatayHiz = 0
            yatay = false; yatayKayma = 0
            w.kartYakala()
        }
        onPositionChanged: (m) => {
            var dy = basY - m.y, dx = m.x - basX, t = Date.now()
            // Hız (px/ms): son hareketlere ağırlık veren ortalama; yatay hız ayrıca tutulur
            if (t > sonZaman) {
                hiz = 0.5 * hiz + 0.5 * (sonY - m.y) / (t - sonZaman)
                yatayHiz = 0.5 * yatayHiz + 0.5 * (m.x - sonX) / (t - sonZaman)
            }
            if (Math.abs(m.y - sonY) > 2) sonHareket = t
            sonY = m.y; sonX = m.x; sonZaman = t
            if (!kabuk.evSurukleniyor && !yatay) {
                if (kabuk.uygulamada && Math.abs(dx) > 16 * w.kat && Math.abs(dx) > 1.5 * Math.abs(dy)) yatay = true
                else if (dy > 6 * w.kat) kabuk.evSurukleniyor = true
            }
            if (yatay) yatayKayma = dx
            if (kabuk.evSurukleniyor) { kabuk.evSurukle = Math.max(0, dy); kabuk.evYatay = dx; bekleme.restart() }
        }
        onReleased: {
            bekleme.stop()
            if (yatay) {
                // Önceki uygulamaya geç (iOS: ev çizgisi boyunca kaydırma); kısa ama hızlı fırlatma da yeter
                if (Math.abs(yatayKayma) > 60 * w.kat || Math.abs(yatayHiz) > 0.45 * w.kat) w.oncekiUygulama()
                yatay = false; yatayKayma = 0
                return
            }
            if (!kabuk.evSurukleniyor) return
            var dy = kabuk.evSurukle
            if (kabuk.degistirici) { }                                   // bekleyince zaten açıldı
            else if (!kabuk.uygulamada) { if (dy > 50 * w.kat && kabuk.pencereler.length) kabuk.degistiriciAc() }
            // Yukarıda bekleyip bırakma → değiştirici; kısa fırlatma ya da yeterli çekiş → ana ekran;
            // aşağı doğru bırakma ya da kısa çekiş → uygulamaya yaylanarak geri dön
            else if (hiz < -0.2) { }
            else if (Date.now() - sonHareket > 180 && dy > 60 * w.kat && hiz < 0.3) kabuk.degistiriciAc()
            else if (dy > 70 * w.kat || (hiz > 0.35 * w.kat && dy > 16 * w.kat)) kabuk.eveDon()
            kabuk.evSurukleniyor = false
            kabuk.evSurukle = 0
        }
        onCanceled: { bekleme.stop(); kabuk.evSurukleniyor = false; kabuk.evSurukle = 0; yatay = false; yatayKayma = 0 }
        // Güvenlik: bırakış olayı bir sebeple gelmezse (dokunuş başka yüzeye geçti) sürükleme yarım kalmasın
        Timer {
            interval: 700; repeat: true
            running: kabuk.evSurukleniyor
            onTriggered: if (!fa.pressed) { kabuk.evSurukleniyor = false; kabuk.evSurukle = 0 }
        }
        // Parmak yukarıda durursa değiştirici parmak kalkmadan açılır
        Timer {
            id: bekleme
            interval: 220
            onTriggered: if (kabuk.evSurukleniyor && kabuk.evSurukle > 60 * w.kat && kabuk.pencereler.length) { kabuk.degistiriciAc(); kabuk.titret(10) }
        }
    }

    // ── Düğmeli gezinti ──
    component NavDugme: Item {
        id: nd
        property string tur: ""                  // "geri" | "ev" | "son"
        property string ad: ""
        signal tiklandi()
        width: kabuk.genis ? 96 : 76; height: kabuk.altYukseklik
        Accessible.role: Accessible.Button
        Accessible.name: ad
        Rectangle {                              // basınca beliren yumuşak daire
            anchors.centerIn: parent
            width: 40; height: 40; radius: 20
            color: w.simgeRenk
            opacity: ndFa.pressed ? 0.16 : 0
            Behavior on opacity { NumberAnimation { duration: 120 } }
        }
        Canvas {                                 // Geri: içi boş üçgen
            visible: nd.tur === "geri"
            anchors.centerIn: parent
            width: 18; height: 18
            property color renk: w.simgeRenk
            onRenkChanged: requestPaint()
            onPaint: {
                var c = getContext("2d"); c.reset()
                c.strokeStyle = renk; c.lineWidth = 2; c.lineJoin = "round"
                c.beginPath(); c.moveTo(15, 2.5); c.lineTo(15, 15.5); c.lineTo(3, 9); c.closePath(); c.stroke()
            }
        }
        Rectangle {                              // Ana Ekran: halka
            visible: nd.tur === "ev"
            anchors.centerIn: parent
            width: 17; height: 17; radius: 8.5
            color: "transparent"; border.width: 2; border.color: w.simgeRenk
        }
        Rectangle {                              // Son Uygulamalar: yuvarlatılmış kare
            visible: nd.tur === "son"
            anchors.centerIn: parent
            width: 15; height: 15; radius: 3
            color: "transparent"; border.width: 2; border.color: w.simgeRenk
        }
        scale: ndFa.pressed ? 0.9 : 1
        Behavior on scale { NumberAnimation { duration: 90 } }
        MouseArea { id: ndFa; anchors.fill: parent; onClicked: nd.tiklandi() }
    }

    Row {
        visible: w.kip === "uc"
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - kabuk.altYukseklik
        spacing: kabuk.genis ? 64 : 24
        layoutDirection: kabuk.a.gezinti_ters === true ? Qt.RightToLeft : Qt.LeftToRight
        NavDugme { tur: "geri"; ad: "Geri"; onTiklandi: w.geri() }
        NavDugme { tur: "ev"; ad: "Ana Ekran"; onTiklandi: w.anaEkran() }
        NavDugme { tur: "son"; ad: "Son Uygulamalar"; onTiklandi: { w.kartYakala(); w.sonUygulamalar() } }
    }

    // İki düğme: Geri + ev hapı
    Item {
        visible: w.kip === "iki"
        anchors.fill: parent
        NavDugme {
            tur: "geri"; ad: "Geri"
            x: kabuk.a.gezinti_ters === true ? hap.x + hap.width + (kabuk.genis ? 48 : 20) : hap.x - width - (kabuk.genis ? 48 : 20)
            y: parent.height - kabuk.altYukseklik
            onTiklandi: w.geri()
        }
        Item {
            id: hap
            width: kabuk.genis ? 140 : 110; height: kabuk.altYukseklik
            x: (parent.width - width) / 2 + hapFa.kayma * 0.35
            y: parent.height - kabuk.altYukseklik
            Accessible.role: Accessible.Button
            Accessible.name: "Ana Ekran"
            Rectangle {
                anchors.centerIn: parent
                width: 56; height: 18; radius: 9
                color: "transparent"; border.width: 2; border.color: w.simgeRenk
                scale: hapFa.pressed ? 0.92 : 1
                Behavior on scale { NumberAnimation { duration: 90 } }
            }
            MouseArea {
                id: hapFa
                anchors.fill: parent
                property real basX: 0
                property real basY: 0
                property real kayma: 0
                property bool hareket: false
                onPressed: (m) => { basX = m.x; basY = m.y; kayma = 0; hareket = false; w.kartYakala() }
                onPositionChanged: (m) => {
                    var dx = m.x - basX, dy = basY - m.y
                    if (Math.abs(dx) > 12 * w.kat || dy > 12 * w.kat) hareket = true
                    if (Math.abs(dx) > Math.abs(dy)) kayma = dx
                }
                onReleased: (m) => {
                    var dx = m.x - basX, dy = basY - m.y
                    if (!hareket) w.anaEkran()
                    else if (dy > 30 * w.kat && dy > Math.abs(dx)) w.sonUygulamalar()
                    else if (Math.abs(dx) > 50 * w.kat) w.oncekiUygulama()
                    kayma = 0
                }
                onCanceled: kayma = 0
            }
        }
    }
}
