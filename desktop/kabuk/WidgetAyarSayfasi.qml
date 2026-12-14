import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// "Widget'ı Düzenle" (iOS'taki gibi): solda canlı önizleme, sağda manifestteki `ayarlar` şemasından üretilen
// form. Değişiklik hemen uygulanır. Yığınlarda: sıralama, kaldırma, akıllı döndürme.
Item {
    id: s
    property string hedef: ""
    property string k: ""
    signal bitti
    readonly property var oge: { var _ = kabuk.wd.surum; return k ? kabuk.wd.bul(hedef, k) : null }
    readonly property bool yigin: !!oge && oge.t === "yigin"
    readonly property var man: oge && !yigin ? kabuk.wd.manifest(oge.t) : null
    readonly property var ayar: oge && !yigin ? kabuk.wd.ayar(k, oge.t) : ({})
    function kod(x) { return typeof x === "number" ? x : parseInt(x || "F0570", 16) }
    function ayarla(ad, d) { kabuk.wd.ayarla(s.k, ad, d) }
    function gorunsun(a) {
        if (!a.kosul) return true
        var v = s.ayar[a.kosul.ad]
        return Array.isArray(a.kosul.deger) ? a.kosul.deger.indexOf(v) >= 0 : v === a.kosul.deger
    }

    MouseArea { anchors.fill: parent; onClicked: s.bitti() }
    Cam {
        id: kart
        anchors.centerIn: parent
        radius: 20
        width: Math.min(parent.width - 60, onizAlan.width + 420)
        height: Math.min(parent.height - 80, Math.max(onizAlan.height + 80, 460))
        MouseArea { anchors.fill: parent }

        // Önizleme
        Item {
            id: onizAlan
            readonly property var taban: s.oge ? kabuk.wd.tabanlar[s.oge.b] || [158, 158] : [158, 158]
            readonly property real o: Math.min(1, 360 / taban[0], 380 / taban[1])
            x: 30; anchors.verticalCenter: parent.verticalCenter
            width: Math.max(240, taban[0] * o); height: taban[1] * o + 40
            WidgetYuva {
                visible: !!s.oge
                anchors.horizontalCenter: parent.horizontalCenter
                oge: s.oge ? { k: s.oge.k, t: s.oge.t, b: s.oge.b, ic: s.yigin ? JSON.stringify(s.oge.ogeler || []) : "", akilli: s.oge.akilli !== false } : ({ t: "", b: "k" })
                olcek: onizAlan.o; hedef: s.hedef; gorunur: s.visible
            }
            Text { anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                   text: s.oge ? kabuk.wd.boyutAdlari[s.oge.b] + " · " + kabuk.wd.hedefAdlari[s.hedef] : ""
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
        }

        // Form
        Item {
            id: form
            x: onizAlan.x + onizAlan.width + 30; y: 20
            width: parent.width - x - 24; height: parent.height - 40
            Text { id: fb; text: s.yigin ? "Yığını Düzenle" : (s.man ? s.man.ad : "Widget"); color: Tema.metin
                   font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
            Text { id: fa; y: fb.height + 2; width: parent.width; text: s.yigin ? "Kaydırarak geçtiğiniz widget'lar" : (s.man ? s.man.aciklama || "" : "")
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
            Flickable {
                id: kay
                y: fa.y + fa.height + 14; width: parent.width; height: parent.height - y - 46
                contentHeight: alanlar.height + 10
                clip: true; boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: C.ScrollBar { policy: kay.contentHeight > kay.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
                Column {
                    id: alanlar
                    width: kay.width - 12
                    spacing: 14
                    // Yığın düzenleyici
                    Repeater {
                        model: s.yigin ? (s.oge.ogeler || []) : []
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            readonly property var m: kabuk.wd.manifest(modelData.t)
                            width: alanlar.width; height: 44; radius: 10; color: Tema.koyu ? "#14FFFFFF" : "#0A000000"
                            Rectangle { x: 10; anchors.verticalCenter: parent.verticalCenter; width: 26; height: 26; radius: 7; color: m ? m.renk : Tema.gri
                                Simge { anchors.centerIn: parent; kod: s.kod(m ? m.simge : 0); boyut: 16; color: "white" } }
                            Text { x: 46; anchors.verticalCenter: parent.verticalCenter; text: m ? m.ad : modelData.t; color: Tema.metin
                                   font.family: Tema.yazi; font.pixelSize: 13 }
                            Row {
                                anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                                SimgeDugme { kod: Tema.i.yukari; onTiklandi: kabuk.wd.yiginSirala(s.hedef, s.k, modelData.k, -1); opacity: index > 0 ? 1 : 0.3 }
                                SimgeDugme { kod: Tema.i.asagi; onTiklandi: kabuk.wd.yiginSirala(s.hedef, s.k, modelData.k, 1) }
                                SimgeDugme { kod: Tema.i.ayar; visible: !!m && (m.ayarlar || []).length > 0; onTiklandi: { s.k = modelData.k } }
                                SimgeDugme { kod: Tema.i.cop; onTiklandi: kabuk.wd.kaldir(s.hedef, modelData.k) }
                            }
                        }
                    }
                    Item {
                        visible: s.yigin; width: alanlar.width; height: 30
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Akıllı Döndürme"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                        Anahtar { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; acik: !!s.oge && s.oge.akilli !== false
                                  onDegisti: (a) => kabuk.wd.yiginAkilli(s.hedef, s.k, a) }
                    }
                    // Manifest alanları
                    Repeater {
                        model: s.man ? (s.man.ayarlar || []) : []
                        delegate: Column {
                            id: alan
                            required property var modelData
                            width: alanlar.width
                            visible: s.gorunsun(modelData)
                            spacing: 6
                            Text { visible: alan.modelData.tur !== "anahtar"; text: alan.modelData.baslik; color: Tema.metin2
                                   font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
                            Loader {
                                width: parent.width
                                sourceComponent: ({ secim: secimC, anahtar: anahtarC, metin: metinC, uzunMetin: metinC, sayi: sayiC, tarih: tarihC,
                                                    renk: renkC, konum: konumC, konumlar: konumlarC, coklu: cokluC, uygulamalar: uygulamaC,
                                                    klasor: klasorC, fotolar: fotoC, foto: fotoC })[alan.modelData.tur] || metinC
                                property var a: alan.modelData
                                property var d: s.ayar[alan.modelData.ad]
                            }
                        }
                    }
                    Text { visible: !s.yigin && s.man && (s.man.ayarlar || []).length === 0; text: "Bu widget'ın ayarı yok."
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                }
            }
            Dugme { anchors.right: parent.right; anchors.bottom: parent.bottom; yazi: "Bitti"; birincil: true; onTiklandi: s.bitti() }
        }
    }

    // ── Alan bileşenleri (Loader bağlamında a = şema, d = mevcut değer) ──
    component Cip: Rectangle {
        property string yazi
        property bool secili
        signal tik
        width: cy.implicitWidth + 22; height: 28; radius: 14
        color: secili ? Tema.vurgu : (Tema.koyu ? "#1FFFFFFF" : "#0F000000")
        Text { id: cy; anchors.centerIn: parent; text: parent.yazi; color: parent.secili ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 12 }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.tik() }
    }
    Component { id: secimC
        Flow { property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; spacing: 6
            Repeater { model: a.secenekler || []
                delegate: Cip { required property var modelData; yazi: modelData.yazi; secili: d === modelData.deger; onTik: s.ayarla(a.ad, modelData.deger) } } } }
    Component { id: anahtarC
        Item { property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; height: 26
            Text { anchors.verticalCenter: parent.verticalCenter; text: a.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
            Anahtar { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; acik: d === true; onDegisti: (x) => s.ayarla(a.ad, x) } } }
    Component { id: metinC
        Alan { id: mt; property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; width: parent ? parent.width : 200; text: d || ""; placeholderText: a.ipucu || ""
               onTextEdited: zm.restart()
               Timer { id: zm; interval: 450; onTriggered: s.ayarla(mt.a.ad, mt.text) }
               onEditingFinished: s.ayarla(a.ad, text) } }
    Component { id: sayiC
        Row { property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; spacing: 8
            SimgeDugme { kod: Tema.i.eksi; onTiklandi: s.ayarla(a.ad, Math.max(a.enAz !== undefined ? a.enAz : 0, (d || 0) - (a.adim || 1))) }
            Text { width: 60; horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter: parent.verticalCenter; text: (d || 0) + (a.birim ? " " + a.birim : "")
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
            SimgeDugme { kod: Tema.i.arti; onTiklandi: s.ayarla(a.ad, Math.min(a.enCok !== undefined ? a.enCok : 1e9, (d || 0) + (a.adim || 1))) } } }
    Component { id: tarihC
        Row { property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; spacing: 8
            readonly property var p: (d || "").split("-")
            Alan { id: tg; width: 52; text: parent.p[2] || ""; placeholderText: "GG"; horizontalAlignment: Text.AlignHCenter; onEditingFinished: parent.yaz() }
            Alan { id: ta; width: 52; text: parent.p[1] || ""; placeholderText: "AA"; horizontalAlignment: Text.AlignHCenter; onEditingFinished: parent.yaz() }
            Alan { id: ty; width: 72; text: parent.p[0] || ""; placeholderText: "YYYY"; horizontalAlignment: Text.AlignHCenter; onEditingFinished: parent.yaz() }
            function yaz() {
                var g = parseInt(tg.text), m = parseInt(ta.text), y = parseInt(ty.text)
                if (g >= 1 && g <= 31 && m >= 1 && m <= 12 && y >= 1900 && y < 3000)
                    s.ayarla(a.ad, y + "-" + (m < 10 ? "0" : "") + m + "-" + (g < 10 ? "0" : "") + g)
            } } }
    Component { id: renkC
        Flow { property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; spacing: 8
            Repeater { model: a.secenekler || ["#FF453A", "#FF9F0A", "#FFD60A", "#30D158", "#64D2FF", "#0A84FF", "#5E5CE6", "#BF5AF2", "#FF375F", "#8E8E93"]
                delegate: Rectangle { required property var modelData
                    width: 26; height: 26; radius: 13; color: modelData
                    border.width: d === modelData ? 3 : 0; border.color: Tema.koyu ? "white" : "#1D1D1F"
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: s.ayarla(a.ad, modelData) } } } } }
    Component { id: cokluC
        Flow { property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; spacing: 6
            Repeater { model: a.secenekler || []
                delegate: Cip { required property var modelData
                    readonly property var l: d || []
                    yazi: modelData.yazi; secili: l.indexOf(modelData.deger) >= 0
                    onTik: { var y = l.slice(); var i = y.indexOf(modelData.deger); if (i >= 0) y.splice(i, 1); else y.push(modelData.deger); s.ayarla(a.ad, y) } } } } }
    // Konum: Open-Meteo yer adı araması
    component KonumAra: Column {
        id: ka
        property bool coklu: false
        signal secildi(var konum)
        spacing: 4
        Alan { id: kq; width: ka.width; simge: Tema.i.ara; placeholderText: "Şehir ara (ör. Kadıköy, Berlin)"
               onTextEdited: kz.restart() }
        Timer { id: kz; interval: 400; onTriggered: ka.anahtar = kq.text.trim().length >= 2 ? Sistem.widget.iste("konum", { ad: kq.text.trim() }) : "" }
        property string anahtar: ""
        readonly property var sonuc: { var _ = Sistem.widget.surum; return ka.anahtar ? (Sistem.widget.al(ka.anahtar).sonuclar || []) : [] }
        Repeater {
            model: ka.sonuc
            delegate: Rectangle { required property var modelData
                width: ka.width; height: 34; radius: 7; color: km2.containsMouse ? Tema.uzerinde : "transparent"
                Text { x: 10; y: 3; text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                Text { x: 10; y: 18; text: modelData.alt; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; width: parent.width - 20; elide: Text.ElideRight }
                MouseArea { id: km2; anchors.fill: parent; hoverEnabled: true; onClicked: { ka.secildi(modelData); kq.text = ""; ka.anahtar = "" } } }
        }
    }
    Component { id: konumC
        Column { property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; spacing: 6
            Row { spacing: 8
                Simge { kod: 0xF034E; boyut: 16; color: Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
                Text { anchors.verticalCenter: parent.verticalCenter; text: d && d.ad ? d.ad + (d.kaynak === "sistem" ? " (saat diliminden)" : "") : (a.bos || "Seçilmedi"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                Text { visible: !!a.bos && !!d; anchors.verticalCenter: parent.verticalCenter; text: a.bos + " kullan"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12
                       MouseArea { anchors.fill: parent; onClicked: s.ayarla(a.ad, null) } } }
            // Konum Servisleri açıksa: mevcut konum (ilk seferde izin sorulur; izin yoksa seçilen şehir kalır)
            Text { visible: typeof Konum !== "undefined" && Konum.durum.acik === true && Konum.widgetIzni !== "red" && !(d && d.kaynak === "konum")
                   text: "Mevcut konumu kullan"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12
                   MouseArea { anchors.fill: parent; onClicked: { s.ayarla(a.ad, { ad: "Mevcut konum", kaynak: "konum" }); Konum.widgetIcinIste(true) } } }
            Text { visible: typeof Konum !== "undefined" && Konum.durum.acik === true && Konum.widgetIzni === "red"; width: parent.width; wrapMode: Text.WordWrap
                   text: "Widget'ların konumunuzu kullanmasına izin verilmedi (Ayarlar → Gizlilik ve Güvenlik → Konum Servisleri)."
                   color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
            KonumAra { width: parent.width; onSecildi: (k) => s.ayarla(a.ad, k) } } }
    Component { id: konumlarC
        Column { property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; spacing: 4
            Repeater { model: d || []
                delegate: Rectangle { required property var modelData; required property int index
                    width: parent.width; height: 30; radius: 7; color: Tema.koyu ? "#14FFFFFF" : "#0A000000"
                    Text { x: 10; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                    SimgeDugme { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.kapat
                                 onTiklandi: { var l = (d || []).slice(); l.splice(index, 1); s.ayarla(a.ad, l) } } } }
            KonumAra { width: parent.width; visible: (d || []).length < (a.enCok || 4)
                       onSecildi: (k) => { var l = (d || []).slice(); l.push(k); s.ayarla(a.ad, l) } } } }
    // Uygulamalar: seçili simgeler + aranabilir liste
    Component { id: uygulamaC
        Column { property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; id: uc; spacing: 6
            readonly property var secili: d || []
            Flow { width: parent.width; spacing: 6
                Repeater { model: uc.secili
                    delegate: Rectangle { required property string modelData; required property int index
                        readonly property var u: Sistem.uygulama(modelData)
                        width: 40; height: 40; radius: 9; color: Tema.koyu ? "#14FFFFFF" : "#0A000000"
                        UygSimge { anchors.centerIn: parent; ad: u.simge || "application-x-executable"; boyut: 28 }
                        MouseArea { anchors.fill: parent; onClicked: { var l = uc.secili.slice(); l.splice(index, 1); s.ayarla(a.ad, l) } } } } }
            Alan { id: uq; width: parent.width; simge: Tema.i.ara; placeholderText: "Uygulama ekle…" }
            Repeater {
                model: uq.text.length < 1 ? [] : Sistem.uygulamalar.filter(function (u) { return u.ad.toLocaleLowerCase("tr").indexOf(uq.text.toLocaleLowerCase("tr")) >= 0 }).slice(0, 6)
                delegate: Rectangle { required property var modelData
                    width: uc.width; height: 32; radius: 7; color: um.containsMouse ? Tema.uzerinde : "transparent"
                    UygSimge { x: 6; anchors.verticalCenter: parent.verticalCenter; ad: modelData.simge; boyut: 22 }
                    Text { x: 36; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                    MouseArea { id: um; anchors.fill: parent; hoverEnabled: true
                                onClicked: { var l = uc.secili.slice(); if (l.indexOf(modelData.id) < 0 && l.length < (a.enCok || 8)) l.push(modelData.id); s.ayarla(a.ad, l); uq.text = "" } } } } } }
    // Klasör: resim klasörleri (kapak + sayı)
    Component { id: klasorC
        Flow { property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; id: kf; spacing: 8
            readonly property var l: { var _ = Sistem.widget.surum; return Sistem.widget.al(Sistem.widget.iste("klasorler", {})).klasorler || [] }
            Repeater { model: kf.l
                delegate: Column { required property var modelData; spacing: 3; width: 84
                    Rectangle { width: 84; height: 64; radius: 8; color: "#22808080"; clip: true
                        border.width: d === modelData.yol ? 3 : 0; border.color: Tema.vurgu
                        Image { anchors.fill: parent; anchors.margins: d === modelData.yol ? 3 : 0; source: "file:///" + modelData.kapak.replace(/^\/+/, ""); fillMode: Image.PreserveAspectCrop
                                sourceSize: Qt.size(170, 130); asynchronous: true; autoTransform: true }
                        MouseArea { anchors.fill: parent; onClicked: s.ayarla(a.ad, modelData.yol) } }
                    Text { width: 84; text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 11; elide: Text.ElideRight }
                    Text { text: modelData.sayi + " fotoğraf"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 10 } } }
            Text { visible: kf.l.length === 0; text: "Resimler klasöründe fotoğraf bulunamadı."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } } }
    // Fotoğraf seçici: klasör → küçük resim ızgarası (tek ya da çoklu seçim)
    Component { id: fotoC
        Column { property var a: parent ? parent.a : ({}); property var d: parent ? parent.d : undefined; id: fc; spacing: 8
            readonly property bool tek: a.tur === "foto"
            readonly property var secili: tek ? (d ? [d] : []) : (d || [])
            property string klasor: ""
            readonly property var klasorler: { var _ = Sistem.widget.surum; return Sistem.widget.al(Sistem.widget.iste("klasorler", {})).klasorler || [] }
            readonly property var fotolar: { var _ = Sistem.widget.surum; var kl = fc.klasor || (fc.klasorler[0] ? fc.klasorler[0].yol : "")
                                             return kl ? (Sistem.widget.al(Sistem.widget.iste("fotolar", { mod: "klasor", klasor: kl })).fotolar || []) : [] }
            Text { text: fc.tek ? (d ? "1 fotoğraf seçili" : "Bir fotoğraf seçin") : fc.secili.length + " fotoğraf seçili"
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12 }
            Secici { width: parent.width; secenekler: fc.klasorler.map(function (k) { return { ad: k.ad + " (" + k.sayi + ")", deger: k.yol } })
                     onActivated: fc.klasor = currentValue }
            Grid { columns: Math.max(1, Math.floor(fc.width / 66)); spacing: 4
                Repeater { model: fc.fotolar.slice().sort(function (x, y) { return y.tarih - x.tarih }).slice(0, 60)
                    delegate: Item { required property var modelData
                        readonly property int sira: fc.secili.indexOf(modelData.yol)
                        width: 62; height: 62
                        Image { anchors.fill: parent; source: "file:///" + modelData.yol.replace(/^\/+/, ""); fillMode: Image.PreserveAspectCrop
                                sourceSize: Qt.size(124, 124); asynchronous: true; autoTransform: true }
                        Rectangle { anchors.fill: parent; color: "transparent"; border.width: parent.sira >= 0 ? 3 : 0; border.color: Tema.vurgu }
                        Rectangle { visible: parent.sira >= 0; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 4
                                    width: 18; height: 18; radius: 9; color: Tema.vurgu; border.width: 1.5; border.color: "white"
                                    Simge { anchors.centerIn: parent; kod: Tema.i.tik; boyut: 12; color: "white" } }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (fc.tek) { s.ayarla(a.ad, modelData.yol); return }
                                var l = fc.secili.slice(), i = l.indexOf(modelData.yol)
                                if (i >= 0) l.splice(i, 1); else l.push(modelData.yol)
                                s.ayarla(a.ad, l)
                            } } } } } } }
}
