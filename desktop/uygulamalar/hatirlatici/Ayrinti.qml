import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Anımsatıcı ayrıntısı (macOS'taki ⓘ penceresi): not, tarih / saat, tekrar, işaret, öncelik, liste.
// Saatli anımsatıcıda zamanı gelince bildirim gösterilir (uygulama açıkken).
C.Popup {
    id: d
    parent: C.Overlay.overlay
    property var m: ({})
    property bool tarihVar: false
    property bool saatVar: false
    property date tarih: new Date()
    property bool bayrak: false
    property int oncelik: 0
    property string tekrar: ""
    readonly property bool salt: !!m.saltOkunur

    function ac(x) {
        m = x
        baslikAlan.text = x.baslik; notAlan.text = x.not
        tarihVar = x.tarih > 0; saatVar = !!x.saatVar
        var b = new Date(); b.setMinutes(0, 0, 0); b = new Date(b.getTime() + 3600000)
        tarih = x.tarih > 0 ? new Date(x.tarih) : new Date(b.getFullYear(), b.getMonth(), b.getDate(), b.getHours(), 0)
        bayrak = x.bayrak; oncelik = x.oncelik; tekrar = x.tekrar
        listeSec.currentIndex = Math.max(0, uyg.yazilabilir.map(function (t) { return t.kimlik }).indexOf(x.liste))
        Qt.callLater(function () { oncelikSec.currentIndex = d.oncelik; tekrarSec.currentIndex = tekrarSec.bul() })
        open()
    }
    function kaydet() {
        var h = Hatirlatici.guncelle(m.kimlik, { baslik: baslikAlan.text, not: notAlan.text, tarih: tarihVar ? tarih.getTime() : 0, saatVar: tarihVar && saatVar,
                                                 tekrar: tarihVar ? tekrar : "", oncelik: oncelik, bayrak: bayrak,
                                                 liste: listeSec.currentIndex >= 0 ? String(listeSec.currentValue) : m.liste })
        if (h) { hata.text = h; return }
        close()
    }

    width: 400; padding: 0
    modal: true; dim: true
    x: (parent.width - width) / 2; y: Math.max(20, (parent.height - height) / 2 - 20)
    closePolicy: C.Popup.CloseOnEscape
    onOpened: hata.text = ""
    C.Overlay.modal: Rectangle { color: "#30000000" }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 }
                        NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 160; easing.type: Easing.OutCubic } }
    background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }

    component Satir2: Item { width: 356; height: 34 }
    component Etiket: Text { anchors.verticalCenter: parent.verticalCenter; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }

    contentItem: Column {
        padding: 22; spacing: 6
        C.TextField { id: baslikAlan; width: 356; readOnly: d.salt; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold
                      background: Item {}
                        leftPadding: 0; placeholderText: "Başlık"; placeholderTextColor: Tema.metin3 }
        Rectangle {
            width: 356; height: 64; radius: 7
            color: Tema.koyu ? "#1C1C1E" : "#F5F5F7"
            C.ScrollView { anchors.fill: parent; anchors.margins: 2
                C.TextArea { id: notAlan; placeholderText: "Not"; placeholderTextColor: Tema.metin3; readOnly: d.salt; wrapMode: TextEdit.Wrap
                             color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; background: Item {} } }
        }
        Item { width: 1; height: 6 }
        Satir2 {
            Rectangle { width: 26; height: 26; radius: 6; color: Tema.kirmizi; anchors.verticalCenter: parent.verticalCenter
                Simge { anchors.centerIn: parent; kod: 0xF00ED; boyut: 15; color: "white" } }
            Etiket { x: 36; text: "Tarih" }
            Anahtar { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; acik: d.tarihVar; etkin: !d.salt; onDegisti: (a) => d.tarihVar = a }
        }
        Satir2 {
            visible: d.tarihVar; x: 36; width: 320
            Dugme {
                id: tarihDugme
                anchors.verticalCenter: parent.verticalCenter; implicitWidth: 170; etkin: !d.salt
                yazi: ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"][(d.tarih.getDay() + 6) % 7] + ", " + d.tarih.getDate() + " " + uyg.aylarKisa[d.tarih.getMonth()] + " " + d.tarih.getFullYear()
                onTiklandi: tp.open()
                C.Popup { id: tp; y: tarihDugme.height + 4; width: 236; padding: 10
                          background: Rectangle { radius: 10; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
                          contentItem: MiniAy { secili: d.tarih; onSecildi: (g) => { d.tarih = new Date(g.getFullYear(), g.getMonth(), g.getDate(), d.tarih.getHours(), d.tarih.getMinutes()); tp.close() } } }
            }
        }
        Satir2 {
            visible: d.tarihVar
            Rectangle { width: 26; height: 26; radius: 6; color: Tema.vurgu; anchors.verticalCenter: parent.verticalCenter
                Simge { anchors.centerIn: parent; kod: 0xF0954; boyut: 15; color: "white" } }
            Etiket { x: 36; text: "Saat" }
            Secici {
                id: saatSec
                visible: d.saatVar; enabled: !d.salt
                anchors.right: saatAnahtar.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; width: 96
                readonly property int dk: d.tarih.getHours() * 60 + d.tarih.getMinutes()
                secenekler: { var l = [], v = false
                              for (var i = 0; i < 96; i++) { var x = i * 15; if (x === dk) v = true; l.push({ ad: uyg.iki(Math.floor(x / 60)) + ":" + uyg.iki(x % 60), deger: x }) }
                              if (!v) { l.push({ ad: uyg.iki(Math.floor(dk / 60)) + ":" + uyg.iki(dk % 60), deger: dk }); l.sort(function (a, b) { return a.deger - b.deger }) }
                              return l }
                function bul() { for (var i = 0; i < secenekler.length; i++) if (secenekler[i].deger === dk) return i; return -1 }
                onSeceneklerChanged: Qt.callLater(function () { saatSec.currentIndex = saatSec.bul() })
                onActivated: (i) => { var x = secenekler[i].deger; d.tarih = new Date(d.tarih.getFullYear(), d.tarih.getMonth(), d.tarih.getDate(), Math.floor(x / 60), x % 60) }
            }
            Anahtar { id: saatAnahtar; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; acik: d.saatVar; etkin: !d.salt; onDegisti: (a) => d.saatVar = a }
        }
        Satir2 {
            visible: d.tarihVar
            Rectangle { width: 26; height: 26; radius: 6; color: Tema.gri; anchors.verticalCenter: parent.verticalCenter
                Simge { anchors.centerIn: parent; kod: 0xF0456; boyut: 15; color: "white" } }
            Etiket { x: 36; text: "Tekrar" }
            Secici { id: tekrarSec; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: 170; enabled: !d.salt
                     secenekler: { var l = Hatirlatici.tekrarlar.slice(); if (d.tekrar === "OZEL") l.push({ ad: "Özel", deger: "OZEL" }); return l }
                     function bul() { for (var i = 0; i < secenekler.length; i++) if (secenekler[i].deger === d.tekrar) return i; return 0 }
                     onActivated: (i) => d.tekrar = secenekler[i].deger }
        }
        Rectangle { width: 356; height: 1; color: Tema.cizgi }
        Satir2 {
            Rectangle { width: 26; height: 26; radius: 6; color: Tema.turuncu; anchors.verticalCenter: parent.verticalCenter
                Simge { anchors.centerIn: parent; kod: 0xF023B; boyut: 15; color: "white" } }
            Etiket { x: 36; text: "İşaretli" }
            Anahtar { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; acik: d.bayrak; etkin: !d.salt; onDegisti: (a) => d.bayrak = a }
        }
        Satir2 {
            Etiket { text: "Öncelik" }
            Secici { id: oncelikSec; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: 170; enabled: !d.salt
                     secenekler: [{ ad: "Yok", deger: 0 }, { ad: "Düşük", deger: 1 }, { ad: "Orta", deger: 2 }, { ad: "Yüksek", deger: 3 }]
                     onActivated: (i) => d.oncelik = i }
        }
        Satir2 {
            Etiket { text: "Liste" }
            Secici { id: listeSec; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: 220; enabled: !d.salt
                     secenekler: uyg.yazilabilir.map(function (t) { return { ad: t.ad + (t.yerel ? "" : "  —  " + t.hesapAd), deger: t.kimlik } }) }
        }
        Text { id: hata; visible: text !== ""; width: 356; wrapMode: Text.WordWrap; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
        Text { visible: d.salt; width: 356; wrapMode: Text.WordWrap; color: Tema.turuncu; font.family: Tema.yazi; font.pixelSize: 12
               text: "Bu liste salt okunur; anımsatıcı burada değiştirilemez." }
        Item { width: 356; height: 8 }
        Item {
            width: 356; height: 32
            Dugme { visible: !d.salt; yazi: "Sil"; tehlike: true; anchors.verticalCenter: parent.verticalCenter
                    onTiklandi: { Hatirlatici.sil(d.m.kimlik); uyg.secili = ""; d.close() } }
            Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                Dugme { yazi: d.salt ? "Kapat" : "Vazgeç"; onTiklandi: d.close() }
                Dugme { visible: !d.salt; yazi: "Tamam"; birincil: true; onTiklandi: d.kaydet() } }
        }
    }
}
