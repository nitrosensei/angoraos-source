import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Etkinlik ekleme / düzenleme penceresi. ac(e): e bir etkinlik ya da yeni etkinlik taslağı (uyg.yeniEtkinlik).
// Tüm gün etkinliklerde bitiş günü dahil gösterilir (dosyada ertesi gün olarak saklanır, RFC 5545).
// Tekrarlanan bir etkinlikte kaydederken yalnız bu tarih mi, bundan sonrakiler mi diye sorulur (Ana.qml tekrarSoru).
C.Popup {
    id: d
    parent: C.Overlay.overlay
    property var e: ({})
    property bool yeni: true
    property date bas: new Date()
    property date bit: new Date()
    property bool tumGun: false
    property string tekrar: ""
    property string tekrarYazi: ""
    property int uyari: -1
    property string hata: ""
    readonly property bool salt: !!e.saltOkunur
    readonly property var uyarilar: [{ ad: "Yok", deger: -1 }, { ad: "Etkinlik zamanında", deger: 0 }, { ad: "5 dakika önce", deger: 5 },
        { ad: "10 dakika önce", deger: 10 }, { ad: "15 dakika önce", deger: 15 }, { ad: "30 dakika önce", deger: 30 },
        { ad: "1 saat önce", deger: 60 }, { ad: "2 saat önce", deger: 120 }, { ad: "1 gün önce", deger: 1440 }, { ad: "2 gün önce", deger: 2880 }]

    function ac(x) {
        e = x; yeni = !x.dosya; hata = ""
        tumGun = !!x.tumGun
        bas = new Date(x.bas)
        bit = tumGun ? uyg.gunEkle(uyg.gunBasi(new Date(x.bit)), -1) : new Date(x.bit)
        if (tumGun && bit < bas) bit = new Date(bas)
        tekrar = x.tekrar || ""; tekrarYazi = ""; uyari = x.uyari === undefined ? -1 : x.uyari
        if (!yeni) { var s = Takvim.etkinlik(x.takvim, x.dosya); if (s.tekrar !== undefined) { tekrar = s.tekrar; tekrarYazi = s.tekrarYazi; if (!x.tekrarli) uyari = s.uyari } }
        ilkTekrar = tekrar
        baslikAlan.text = x.baslik || ""; konumAlan.text = x.konum || ""; notAlan.text = x.not || ""
        var t = uyg.yazilabilir.map(function (k) { return k.kimlik }).indexOf(x.takvim || Takvim.varsayilanTakvim())
        takvimSec.currentIndex = Math.max(0, t)
        Qt.callLater(function () { tekrarSec.currentIndex = tekrarSec.bul(); uyariSec.currentIndex = uyariSec.bul() })
        open()
        Qt.callLater(function () { baslikAlan.forceActiveFocus(); if (yeni) baslikAlan.selectAll() })
    }
    function dakika(t) { return t.getHours() * 60 + t.getMinutes() }
    function saatAyarla(t, dk) { return new Date(t.getFullYear(), t.getMonth(), t.getDate(), Math.floor(dk / 60), dk % 60) }
    function basDegisti(yeniBas) {          // süre korunur (macOS gibi)
        var sure = bit.getTime() - bas.getTime()
        bas = yeniBas; bit = new Date(yeniBas.getTime() + Math.max(0, sure))
    }
    property string ilkTekrar: ""          // açılıştaki tekrar kuralı (değişti mi diye)
    function kaydet() {
        var b = bas, s = bit
        if (tumGun) { b = uyg.gunBasi(bas); s = uyg.gunEkle(uyg.gunBasi(bit), 1) }
        if (s.getTime() < b.getTime()) { hata = "Bitiş, başlangıçtan önce olamaz."; return }
        var veri = { takvim: String(takvimSec.currentValue || ""), eskiTakvim: e.takvim || "", dosya: e.dosya || "",
                     baslik: baslikAlan.text, konum: konumAlan.text, not: notAlan.text, tumGun: tumGun,
                     bas: b.getTime(), bit: s.getTime(), ozgunBas: e.tekrarli ? e.ozgunBas : 0, tekrar: tekrar, uyari: uyari }
        function yaz(kapsam) {
            veri.kapsam = kapsam
            var h = Takvim.kaydet(veri)
            if (h) { hata = h; return }
            close()
        }
        // Tekrarlanan etkinlik: yalnız bu tarih mi, bundan sonrakiler mi (macOS gibi). Kural ya da takvim değiştiyse
        // tek bir tarihe uygulanamaz.
        if (!yeni && e.tekrarli)
            uyg.tekrarSor(e, "Değişiklik", tekrar === ilkTekrar && veri.takvim === veri.eskiTakvim, yaz)
        else
            yaz("seri")
    }

    width: 470; padding: 0
    modal: true; dim: true
    x: (parent.width - width) / 2
    y: Math.max(20, (parent.height - height) / 2 - 20)
    closePolicy: C.Popup.CloseOnEscape
    C.Overlay.modal: Rectangle { color: "#40000000" }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 }
                        NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 160; easing.type: Easing.OutCubic } }
    background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }

    component Etiket: Text { width: 92; horizontalAlignment: Text.AlignRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                             anchors.verticalCenter: parent ? parent.verticalCenter : undefined }
    component SaatSecici: Secici {
        id: ss
        property date zaman
        signal secildiDk(int dk)
        width: 96
        readonly property int dk: zaman.getHours() * 60 + zaman.getMinutes()
        function iki(n) { return (n < 10 ? "0" : "") + n }
        secenekler: { var l = []; var var_ = false
                      for (var i = 0; i < 96; i++) { var m = i * 15; if (m === dk) var_ = true
                          l.push({ ad: iki(Math.floor(m / 60)) + ":" + iki(m % 60), deger: m }) }
                      if (!var_) { l.push({ ad: iki(Math.floor(dk / 60)) + ":" + iki(dk % 60), deger: dk }); l.sort(function (a, b) { return a.deger - b.deger }) }
                      return l }
        function bul() { for (var i = 0; i < secenekler.length; i++) if (secenekler[i].deger === dk) return i; return -1 }
        onSeceneklerChanged: Qt.callLater(function () { ss.currentIndex = ss.bul() })
        onDkChanged: Qt.callLater(function () { ss.currentIndex = ss.bul() })
        onActivated: (i) => ss.secildiDk(secenekler[i].deger)
    }
    component TarihDugme: Dugme {
        id: td
        property date tarih
        signal secildi(date g)
        implicitWidth: 150
        yazi: ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"][(tarih.getDay() + 6) % 7] + ", " + tarih.getDate() + " "
              + ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"][tarih.getMonth()] + " " + tarih.getFullYear()
        onTiklandi: tp.open()
        C.Popup {
            id: tp
            y: td.height + 4; width: 236; padding: 10
            background: Rectangle { radius: 10; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
            contentItem: MiniAy { secili: td.tarih; onSecildi: (g) => { td.secildi(g); tp.close() } }
        }
    }

    contentItem: Column {
        padding: 22; spacing: 12
        readonly property int g: 426
        C.TextField {
            id: baslikAlan
            width: parent.g; readOnly: d.salt
            placeholderText: "Yeni Etkinlik"; placeholderTextColor: Tema.metin3
            color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold
            background: Item {}
            leftPadding: 0
            onAccepted: d.kaydet()
        }
        Alan { id: konumAlan; width: parent.g; simge: 0xF034E; placeholderText: "Konum ya da görüntülü görüşme bağlantısı"; readOnly: d.salt }
        Rectangle { width: parent.g; height: 1; color: Tema.cizgi }

        Row { spacing: 10; height: 28
            Etiket { text: "tüm gün" }
            Anahtar { acik: d.tumGun; etkin: !d.salt; anchors.verticalCenter: parent.verticalCenter
                      onDegisti: (a) => { d.tumGun = a; if (!a && d.dakika(d.bas) === 0) { d.bas = d.saatAyarla(d.bas, 9 * 60); d.bit = d.saatAyarla(d.bas, 10 * 60) } } }
        }
        Row { spacing: 10; height: 30
            Etiket { text: "başlangıç" }
            TarihDugme { tarih: d.bas; etkin: !d.salt; onSecildi: (g) => d.basDegisti(new Date(g.getFullYear(), g.getMonth(), g.getDate(), d.bas.getHours(), d.bas.getMinutes())) }
            SaatSecici { visible: !d.tumGun; enabled: !d.salt; zaman: d.bas; onSecildiDk: (m) => d.basDegisti(d.saatAyarla(d.bas, m)) }
        }
        Row { spacing: 10; height: 30
            Etiket { text: "bitiş" }
            TarihDugme { tarih: d.bit; etkin: !d.salt; onSecildi: (g) => d.bit = new Date(g.getFullYear(), g.getMonth(), g.getDate(), d.bit.getHours(), d.bit.getMinutes()) }
            SaatSecici { visible: !d.tumGun; enabled: !d.salt; zaman: d.bit; onSecildiDk: (m) => d.bit = d.saatAyarla(d.bit, m) }
        }
        Row { spacing: 10; height: 30
            Etiket { text: "tekrar" }
            Secici {
                width: 230; enabled: !d.salt
                secenekler: { var l = [{ ad: "Yok", deger: "" }, { ad: "Her gün", deger: "DAILY" }, { ad: "Her hafta", deger: "WEEKLY" },
                                       { ad: "2 haftada bir", deger: "BIWEEKLY" }, { ad: "Her ay", deger: "MONTHLY" }, { ad: "Her yıl", deger: "YEARLY" }]
                              if (d.tekrar === "OZEL") l.push({ ad: d.tekrarYazi || "Özel", deger: "OZEL" }); return l }
                id: tekrarSec
                function bul() { for (var i = 0; i < secenekler.length; i++) if (secenekler[i].deger === d.tekrar) return i; return 0 }
                onSeceneklerChanged: Qt.callLater(function () { tekrarSec.currentIndex = tekrarSec.bul() })
                onActivated: (i) => d.tekrar = secenekler[i].deger
            }
        }
        Row { spacing: 10; height: 30
            Etiket { text: "uyarı" }
            Secici { width: 230; enabled: !d.salt; secenekler: d.uyarilar
                     id: uyariSec
                     function bul() { for (var i = 0; i < d.uyarilar.length; i++) if (d.uyarilar[i].deger === d.uyari) return i; return 0 }
                     onActivated: (i) => d.uyari = d.uyarilar[i].deger }
        }
        Row { spacing: 10; height: 30
            Etiket { text: "takvim" }
            Secici { id: takvimSec; width: 230; enabled: !d.salt
                     secenekler: uyg.yazilabilir.map(function (t) { return { ad: t.ad + (t.yerel ? "" : "  —  " + t.hesapAd), deger: t.kimlik } }) }
            Rectangle { width: 12; height: 12; radius: 6; anchors.verticalCenter: parent.verticalCenter
                        color: takvimSec.currentIndex >= 0 && uyg.yazilabilir[takvimSec.currentIndex] ? uyg.yazilabilir[takvimSec.currentIndex].renk : "transparent" }
        }
        Rectangle {
            width: parent.g; height: 76; radius: 7
            color: Tema.koyu ? "#1C1C1E" : "#FFFFFF"; border.color: notAlan.activeFocus ? Tema.saydam(Tema.vurgu, 0.55) : (Tema.koyu ? "#48484A" : "#D1D1D6")
            border.width: notAlan.activeFocus ? 2 : 1
            C.ScrollView { anchors.fill: parent; anchors.margins: 2
                C.TextArea { id: notAlan; placeholderText: "Not"; placeholderTextColor: Tema.metin3; readOnly: d.salt; wrapMode: TextEdit.Wrap
                             color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; background: Item {} } }
        }
        Text { visible: !!d.e.tekrarli && !d.yeni; width: parent.g; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
               text: "Bu etkinlik tekrarlanıyor: kaydederken değişikliğin yalnız bu tarihe mi, sonraki tekrarlara mı uygulanacağı sorulur." }
        Text { visible: d.salt; width: parent.g; wrapMode: Text.WordWrap; color: Tema.turuncu; font.family: Tema.yazi; font.pixelSize: 12
               text: "Bu takvim salt okunur; etkinlik burada değiştirilemez." }
        Text { visible: d.hata !== ""; width: parent.g; wrapMode: Text.WordWrap; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12; text: d.hata }
        Item {
            width: parent.g; height: 32
            Dugme { visible: !d.yeni && !d.salt; yazi: "Sil"; tehlike: true; anchors.verticalCenter: parent.verticalCenter
                    onTiklandi: { var x = d.e; d.close(); uyg.silSor(x) } }
            Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                Dugme { yazi: d.salt ? "Kapat" : "Vazgeç"; onTiklandi: d.close() }
                Dugme { visible: !d.salt; yazi: d.yeni ? "Ekle" : "Kaydet"; birincil: true; onTiklandi: d.kaydet() } }
        }
    }
}
