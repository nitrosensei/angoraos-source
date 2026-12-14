import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora

// Notlar: Apple Notlar düzeni — kenar çubuğunda hesaplara göre klasörler, ortada not listesi (sabitlenenler üstte),
// sağda zengin metin düzenleyici. Arka uç 'Notlar' (angora/notlar_arka.py): yerel depo + iCloud/Fastmail (IMAP)
// ve Nextcloud eşitlemesi. Hesaplar Sistem Ayarları → İnternet Hesapları'ndan eklenir.
Pencere {
    id: p
    title: klasorAdi
    altBaslik: liste.length === 0 ? "" : liste.length === 1 ? "1 not" : liste.length + " not"
    width: 1120; height: 700
    minimumWidth: 820; minimumHeight: 480
    kenarCubuguVar: true
    kenarGenislik: 220

    readonly property color sari: "#E5A800"
    property string klasor: "yerel"
    property string arama: ""
    property var liste: []
    property string secKlasor: ""
    property string secNot: ""
    property bool _olusturuluyor: false
    property var secBilgi: ({})
    readonly property bool silinenler: klasor === "silinenler"
    readonly property string klasorAdi: {
        if (arama !== "") return "Arama"
        if (silinenler) return "Son Silinenler"
        var g = Notlar.gruplar
        for (var i = 0; i < g.length; i++) for (var j = 0; j < g[i].klasorler.length; j++)
            if (g[i].klasorler[j].kimlik === klasor) return g[i].klasorler[j].ad
        return "Notlar"
    }
    readonly property string klasorHesap: {
        var g = Notlar.gruplar
        for (var i = 0; i < g.length; i++) for (var j = 0; j < g[i].klasorler.length; j++)
            if (g[i].klasorler[j].kimlik === klasor) return g[i].hesap
        return ""
    }

    function yenile() {
        liste = Notlar.liste(arama !== "" ? "" : klasor, arama)
        if (secNot) {
            var var_ = false
            for (var i = 0; i < liste.length; i++) if (liste[i].kimlik === secNot) var_ = true
            if (!var_) { duzenleyici.birak(); secNot = ""; secKlasor = "" }
            else secBilgi = Notlar.bilgi(secKlasor, secNot)
        }
        if (!secNot && liste.length && !_olusturuluyor) sec(liste[0].klasor, liste[0].kimlik, false)
        if (!liste.length) secBilgi = ({})
    }
    function sec(kl, n, odak) {
        if (kl === secKlasor && n === secNot) return
        duzenleyici.birak()
        secKlasor = kl; secNot = n
        secBilgi = n ? Notlar.bilgi(kl, n) : ({})
        if (n) duzenleyici.ac(kl, n, odak)
    }
    function yeniNot() {
        if (silinenler || arama !== "") { arama = ""; aramaAlani.text = ""; if (silinenler) klasor = "yerel" }
        // Önce açık notu bırak, sonra oluştur: yeniNot() listeyi yeniler; bu sırada yeni (boş) not otomatik seçilip
        // ardından birak() ile "boş not iz bırakmaz" kuralına takılarak silinmesin (yazılanlar kaydedilmiyordu).
        _olusturuluyor = true
        duzenleyici.birak(); secNot = ""; secKlasor = ""
        var n = Notlar.yeniNot(klasor)
        _olusturuluyor = false
        liste = Notlar.liste(klasor, "")
        secKlasor = klasor; secNot = n
        secBilgi = Notlar.bilgi(klasor, n)
        duzenleyici.ac(klasor, n, true)
    }
    function notMenusu(n, gx, gy) {
        if (n.klasor === "" ) return
        var ogeler = []
        if (p.silinenler) {
            ogeler = [{ yazi: "Geri Al", simge: 0xF099B, eylem: function () { Notlar.geriAl(n.klasor, n.kimlik) } },
                      { ayrac: true },
                      { yazi: "Kalıcı Olarak Sil…", simge: Tema.i.cop, eylem: function () { p.kaliciSor(n) } }]
        } else {
            var hedefler = Notlar.tasimaHedefleri().filter(function (h) { return h.kimlik !== n.klasor })
            ogeler = [{ yazi: n.sabit ? "Sabitlemeyi Kaldır" : "Notu Sabitle", simge: 0xF0403, eylem: function () { Notlar.sabitle(n.klasor, n.kimlik, !n.sabit) } },
                      { yazi: "Taşı", simge: 0xF1246, devre: hedefler.length === 0,
                        alt: hedefler.map(function (h) { return { yazi: h.ad + "  ·  " + h.grup, eylem: function () { Notlar.tasi(n.klasor, n.kimlik, h.kimlik) } } }) },
                      { yazi: "Dışa Aktar", simge: 0xF0B93, alt: [
                          { yazi: "PDF…", eylem: function () { p.disaAktar(n, "pdf") } },
                          { yazi: "Web sayfası (HTML)…", eylem: function () { p.disaAktar(n, "html") } },
                          { yazi: "Markdown…", eylem: function () { p.disaAktar(n, "md") } }] },
                      { ayrac: true },
                      { yazi: "Sil", simge: Tema.i.cop, eylem: function () { Notlar.sil(n.klasor, n.kimlik) } }]
        }
        menu.goster(gx, gy, ogeler)
    }
    function kaliciSor(n) {
        iletisim.soru("“" + n.baslik + "” kalıcı olarak silinsin mi?", "Bu işlem geri alınamaz.", "Sil",
                      function () { Notlar.kaliciSil(n.klasor, n.kimlik) }, { tehlike: true })
    }
    function disaAktar(n, tur) {
        kayitDiyalog.not_ = n; kayitDiyalog.tur = tur
        kayitDiyalog.nameFilters = tur === "pdf" ? ["PDF belgesi (*.pdf)"] : tur === "html" ? ["Web sayfası (*.html)"] : ["Markdown (*.md)"]
        kayitDiyalog.selectedFile = "file://" + Notlar.ev + "/" + Notlar.onerilenAd(n.klasor, n.kimlik) + "." + tur
        kayitDiyalog.open()
    }
    function klasorMenusu(k, hesap, gx, gy) {
        if (k.kimlik === "silinenler") return
        menu.goster(gx, gy, [
            { yazi: "Yeni Klasör", simge: 0xF0B9D, eylem: function () { p.yeniKlasor(hesap) } },
            { ayrac: true },
            { yazi: "Yeniden Adlandır…", simge: 0xF03EB, devre: k.kok, eylem: function () {
                iletisim.soru("Klasörü yeniden adlandır", "", "Kaydet", function (ad) { Notlar.klasorAdDegistir(k.kimlik, ad) }, { alan: true, varsayilan: k.ad }) } },
            { yazi: "Klasörü Sil…", simge: Tema.i.cop, devre: k.kok, eylem: function () {
                iletisim.soru("“" + k.ad + "” klasörü silinsin mi?", k.sayi ? "İçindeki " + k.sayi + " not Son Silinenler'e taşınır." : "", "Sil",
                              function () { if (p.klasor === k.kimlik) p.klasor = "yerel"; Notlar.klasorSil(k.kimlik) }, { tehlike: true }) } }])
    }
    function yeniKlasor(hesap) {
        iletisim.soru("Yeni Klasör", "", "Oluştur", function (ad) { var k = Notlar.klasorEkle(ad, hesap); if (k) p.klasor = k },
                      { alan: true, varsayilan: "Yeni Klasör" })
    }
    function oncesi(ms) {
        if (!ms) return ""
        var s = (Date.now() - ms) / 1000
        return s < 60 ? "Az önce eşitlendi" : s < 3600 ? Math.round(s / 60) + " dk önce eşitlendi" : "Eşitlendi: " + new Date(ms).toLocaleTimeString(Qt.locale("tr_TR"), "HH:mm")
    }
    function grupBasligi(n) {
        if (n.sabit) return "Sabitlenmiş"
        var g = new Date(); g.setHours(0, 0, 0, 0)
        var t = n.degisme * 1000
        if (t >= g.getTime()) return "Bugün"
        if (t >= g.getTime() - 86400000) return "Dün"
        if (t >= g.getTime() - 7 * 86400000) return "Önceki 7 Gün"
        if (t >= g.getTime() - 30 * 86400000) return "Önceki 30 Gün"
        var d = new Date(t)
        return d.getFullYear() === g.getFullYear() ? ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"][d.getMonth()] : String(d.getFullYear())
    }

    onKlasorChanged: { duzenleyici.birak(); secNot = ""; secKlasor = ""; yenile() }
    onAramaChanged: yenile()
    Component.onCompleted: yenile()
    Connections { target: Notlar
        function onNotlarDegisti() { p.yenile() }
        function onBildirim(b, m) { iletisim.bilgi(b, m) }
        function onNotGeldi(kl, n) { if (kl === p.secKlasor && n === p.secNot) duzenleyici.disaridanYenile() } }
    onActiveChanged: if (!active) duzenleyici.kaydetSimdi()
    onClosing: duzenleyici.birak()

    Shortcut { sequence: "Ctrl+N"; onActivated: p.yeniNot() }
    Shortcut { sequence: "Ctrl+Shift+N"; onActivated: p.yeniKlasor(p.klasorHesap === "silinenler" ? "" : p.klasorHesap) }
    Shortcut { sequence: "Ctrl+F"; onActivated: { aramaAlani.forceActiveFocus(); aramaAlani.selectAll() } }

    // ── Araç çubuğu ───────────────────────────────────────────
    araclar: [
        SimgeDugme { kod: Tema.i.cop; etkin: !!p.secNot; onTiklandi: { if (p.silinenler) p.kaliciSor(p.secBilgi); else Notlar.sil(p.secKlasor, p.secNot) } },
        SimgeDugme { kod: 0xF090C; onTiklandi: p.yeniNot() },
        Rectangle { width: 1; height: 20; color: Tema.cizgi; anchors.verticalCenter: parent ? parent.verticalCenter : undefined },
        SimgeDugme { id: aaDugme; kod: 0xF0B34; etkin: duzenleyici.yazilabilir; secili: bicimPaneli.opened; onTiklandi: bicimPaneli.ac(aaDugme) },
        SimgeDugme { kod: 0xF0134; etkin: duzenleyici.yazilabilir; secili: duzenleyici.bicim.liste === "onay"; onTiklandi: duzenleyici.listeYap("onay") },
        SimgeDugme { id: tabloDugme; kod: 0xF04EB; etkin: duzenleyici.yazilabilir; secili: !!duzenleyici.bicim.tablo
                     onTiklandi: duzenleyici.bicim.tablo ? duzenleyici.tabloMenusu(tabloDugme) : duzenleyici.tabloEkle() },
        SimgeDugme { kod: 0xF0976; etkin: duzenleyici.yazilabilir; onTiklandi: resimDiyalog.open() },
        SimgeDugme { kod: 0xF0339; etkin: duzenleyici.yazilabilir; secili: !!duzenleyici.bicim.baglanti; onTiklandi: duzenleyici.baglantiSor() },
        Rectangle { width: 1; height: 20; color: Tema.cizgi; anchors.verticalCenter: parent ? parent.verticalCenter : undefined },
        SimgeDugme { id: paylasDugme; kod: Tema.i.paylas; etkin: !!p.secNot && !p.silinenler
                     onTiklandi: { var q = paylasDugme.mapToItem(null, 0, paylasDugme.height + 4)
                                   menu.goster(q.x - 180, q.y, [
                                       { yazi: "PDF olarak dışa aktar…", simge: 0xF0226, eylem: function () { p.disaAktar(p.secBilgi, "pdf") } },
                                       { yazi: "Web sayfası (HTML)…", simge: 0xF031D, eylem: function () { p.disaAktar(p.secBilgi, "html") } },
                                       { yazi: "Markdown…", simge: 0xF0354, eylem: function () { p.disaAktar(p.secBilgi, "md") } },
                                       { ayrac: true },
                                       { yazi: "Metni Kopyala", simge: Tema.i.kopyala, eylem: function () { Notlar.panoya(duzenleyici.duzMetin()) } }]) } }
    ]

    // ── Kenar çubuğu: hesaplar ve klasörler ───────────────────
    kenarIcerik: Item {
        anchors.fill: parent
        Flickable {
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: altBilgi.top
            anchors.bottomMargin: 6
            contentHeight: gk.height + 10; clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: gk
                x: 10; width: parent.width - 20; spacing: 2
                Repeater {
                    model: Notlar.gruplar
                    Column {
                        id: gr
                        required property var modelData
                        width: parent.width; spacing: 1
                        visible: modelData.klasorler.length > 0
                        Text { visible: gr.modelData.ad !== ""; text: gr.modelData.ad; topPadding: 12; bottomPadding: 4; leftPadding: 8
                               color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold
                               width: parent.width; elide: Text.ElideRight }
                        Item { visible: gr.modelData.ad === ""; width: 1; height: 12 }
                        Repeater {
                            model: gr.modelData.klasorler
                            Rectangle {
                                id: ks
                                required property var modelData
                                width: gr.width; height: 30; radius: 7
                                readonly property bool secili: p.klasor === modelData.kimlik && p.arama === ""
                                color: secili ? Tema.saydam(p.sari, Tema.koyu ? 0.35 : 0.28) : ka.containsMouse ? Tema.uzerinde : "transparent"
                                Simge { id: ksi; x: 8; anchors.verticalCenter: parent.verticalCenter; boyut: 17
                                        kod: ks.modelData.kimlik === "silinenler" ? Tema.i.cop : 0xF0256; color: p.sari }
                                Text { anchors.left: ksi.right; anchors.leftMargin: 8; anchors.right: kss.left; anchors.rightMargin: 6
                                       anchors.verticalCenter: parent.verticalCenter; text: ks.modelData.ad; elide: Text.ElideRight
                                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                                Text { id: kss; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                                       text: ks.modelData.sayi || ""; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
                                MouseArea { id: ka; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                            onClicked: (m) => { p.arama = ""; aramaAlani.text = ""; p.klasor = ks.modelData.kimlik
                                                                 if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); p.klasorMenusu(ks.modelData, gr.modelData.hesap, q.x, q.y) } } }
                                DropArea {
                                    anchors.fill: parent; keys: ["angora-not"]
                                    enabled: ks.modelData.kimlik !== "silinenler"
                                    onDropped: (d) => { var n = d.source.not_; if (n) Notlar.tasi(n.klasor, n.kimlik, ks.modelData.kimlik) }
                                    Rectangle { anchors.fill: parent; radius: 7; color: "transparent"; border.width: 2; border.color: p.sari; visible: parent.containsDrag }
                                }
                            }
                        }
                    }
                }
            }
        }
        Column {
            id: altBilgi
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 12
            spacing: 8
            Rectangle {
                visible: !Notlar.hesapVar
                width: parent.width; height: hk.height + 24; radius: 10
                color: Tema.koyu ? "#22FFFFFF" : "#0D000000"
                Column { id: hk; x: 12; y: 12; width: parent.width - 24; spacing: 8
                    Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                           text: "Notlarınızı iCloud, Fastmail ya da Nextcloud ile eşitlemek için bir hesap ekleyin." }
                    Dugme { yazi: "Hesap Ekle"; width: parent.width; onTiklandi: Sistem.calistir(["angora-ayarlar", "hesaplar"]) } }
            }
            Text {
                visible: Notlar.hesapVar
                width: parent.width; elide: Text.ElideRight; leftPadding: 4
                color: Notlar.hatalar.length ? Tema.kirmizi : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
                text: Notlar.esitleniyor ? "Eşitleniyor…" : Notlar.hatalar.length ? "Eşitlenemedi: " + Notlar.hatalar[0].hesap : p.oncesi(Notlar.sonEsitleme)
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: Notlar.hatalar.length ? iletisim.bilgi("Eşitlenemedi", Notlar.hatalar.map(function (h) { return h.hesap + ": " + h.ileti }).join("\n")) : Notlar.esitle() }
            }
            Text {
                text: "+  Yeni Klasör"; leftPadding: 4; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: p.yeniKlasor(p.klasorHesap === "silinenler" ? "" : p.klasorHesap) }
            }
        }
    }

    // ── Liste + düzenleyici ───────────────────────────────────
    Item {
        anchors.fill: parent
        Rectangle {
            id: listePanel
            width: 290; height: parent.height
            color: Tema.koyu ? "#202022" : "#FAFAFC"
            Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Tema.cizgi }
            Alan {
                id: aramaAlani
                x: 12; y: 10; width: parent.width - 24
                simge: Tema.i.ara; placeholderText: "Tüm notlarda ara"
                onTextChanged: aramaZaman.restart()
                Keys.onEscapePressed: { text = ""; p.arama = "" }
                Timer { id: aramaZaman; interval: 220; onTriggered: p.arama = aramaAlani.text.trim() }
            }
            Text {
                visible: p.silinenler && p.liste.length > 0
                anchors.top: aramaAlani.bottom; anchors.topMargin: 8; x: 16; width: parent.width - 32; wrapMode: Text.WordWrap
                text: "Notlar burada 30 gün kalır, sonra kalıcı olarak silinir."; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
                id: silinenNotu
            }
            ListView {
                id: lv
                anchors.top: silinenNotu.visible ? silinenNotu.bottom : aramaAlani.bottom; anchors.topMargin: 8
                anchors.bottom: parent.bottom; width: parent.width
                clip: true; boundsBehavior: Flickable.StopAtBounds
                model: p.liste
                C.ScrollBar.vertical: C.ScrollBar { policy: lv.contentHeight > lv.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
                activeFocusOnTab: true
                Keys.onUpPressed: { var i = p.liste.findIndex(function (x) { return x.kimlik === p.secNot }); if (i > 0) p.sec(p.liste[i - 1].klasor, p.liste[i - 1].kimlik, false) }
                Keys.onDownPressed: { var i = p.liste.findIndex(function (x) { return x.kimlik === p.secNot }); if (i >= 0 && i < p.liste.length - 1) p.sec(p.liste[i + 1].klasor, p.liste[i + 1].kimlik, false) }
                Keys.onDeletePressed: if (p.secNot) { if (p.silinenler) p.kaliciSor(p.secBilgi); else Notlar.sil(p.secKlasor, p.secNot) }
                delegate: Column {
                    id: ns
                    required property var modelData
                    required property int index
                    width: lv.width
                    readonly property string grup: p.arama !== "" ? "" : p.grupBasligi(modelData)
                    readonly property bool baslikGoster: grup !== "" && (index === 0 || p.grupBasligi(p.liste[index - 1]) !== grup)
                    readonly property bool secili: p.secNot === modelData.kimlik
                    readonly property var not_: modelData
                    Text { visible: ns.baslikGoster; text: ns.grup; leftPadding: 20; topPadding: ns.index ? 14 : 4; bottomPadding: 6
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Bold }
                    Item {
                        width: parent.width; height: (p.arama !== "" || p.silinenler) ? 80 : 66
                        Rectangle {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; radius: 8
                            color: ns.secili ? Tema.saydam(p.sari, Tema.koyu ? 0.42 : 0.32) : nm.containsMouse ? Tema.uzerinde : "transparent"
                        }
                        Column {
                            anchors.left: parent.left; anchors.leftMargin: 22
                            anchors.right: kucuk.visible ? kucuk.left : parent.right; anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter; spacing: 3
                            Row { width: parent.width; spacing: 4
                                Simge { visible: ns.modelData.sabit; kod: 0xF0403; boyut: 12; color: p.sari; anchors.verticalCenter: parent.verticalCenter }
                                Text { width: parent.width - (ns.modelData.sabit ? 16 : 0); text: ns.modelData.baslik; elide: Text.ElideRight
                                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Bold } }
                            Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.StyledText
                                   text: "<b>" + ns.modelData.tarih + "</b>&nbsp;&nbsp;" + (ns.modelData.onizleme ? ns.modelData.onizleme.replace(/&/g, "&amp;").replace(/</g, "&lt;") : "Ek metin yok")
                                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                            Row { visible: p.arama !== "" || p.silinenler; spacing: 4
                                Simge { kod: 0xF0256; boyut: 12; color: Tema.metin3; anchors.verticalCenter: parent.verticalCenter }
                                Text { text: p.silinenler ? ns.modelData.klasorAd + "  ·  " + ns.modelData.kalan + " gün kaldı" : ns.modelData.klasorAd
                                       color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 } }
                        }
                        Rectangle {
                            id: kucuk
                            visible: ns.modelData.resim !== ""
                            width: 42; height: 42; radius: 6; clip: true
                            anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter
                            color: Tema.yuzey2; border.color: Tema.cizgi
                            Image { anchors.fill: parent; source: ns.modelData.resim; fillMode: Image.PreserveAspectCrop; asynchronous: true
                                    sourceSize.width: 84; sourceSize.height: 84 }
                        }
                        Rectangle { visible: !ns.secili && ns.index < p.liste.length - 1; height: 1; color: Tema.cizgi
                                    anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.leftMargin: 22; anchors.right: parent.right; anchors.rightMargin: 20 }
                        MouseArea {
                            id: nm; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                            drag.target: surukle; drag.threshold: 8
                            onPressed: (m) => { if (m.button === Qt.LeftButton) { lv.forceActiveFocus(); p.sec(ns.modelData.klasor, ns.modelData.kimlik, false) } }
                            onClicked: (m) => { if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); p.notMenusu(ns.modelData, q.x, q.y) } }
                            onReleased: if (surukle.Drag.active) { surukle.Drag.drop(); surukle.x = 0; surukle.y = 0 }
                        }
                        Item {
                            id: surukle
                            property var not_: ns.modelData
                            width: 1; height: 1
                            Drag.active: nm.drag.active && !p.silinenler
                            Drag.keys: ["angora-not"]
                            Drag.source: surukle
                            Drag.hotSpot.x: 0; Drag.hotSpot.y: 0
                        }
                    }
                }
            }
            Column {
                visible: p.liste.length === 0
                anchors.centerIn: parent; width: parent.width - 40; spacing: 6
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 14
                       text: p.arama !== "" ? "Sonuç yok" : p.silinenler ? "Silinen not yok" : "Not yok" }
                Text { visible: p.arama === "" && !p.silinenler; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                       color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12; text: "Yeni bir not başlatmak için araç çubuğundaki kaleme ya da Ctrl+N'ye basın." }
            }
        }

        Duzenleyici {
            id: duzenleyici
            anchors.left: listePanel.right; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
            pencere: p
        }
    }

    BicimPaneli { id: bicimPaneli; duzenleyici: duzenleyici; vurgu: p.sari }
    AcilirMenu { id: menu; genislik: 250; parent: C.Overlay.overlay }
    Iletisim { id: iletisim; parent: C.Overlay.overlay }
    FileDialog {
        id: resimDiyalog
        title: "Resim ekle"
        nameFilters: ["Resimler (*.png *.jpg *.jpeg *.gif *.webp *.bmp *.svg *.heic *.avif)"]
        fileMode: FileDialog.OpenFiles
        onAccepted: { for (var i = 0; i < selectedFiles.length; i++) duzenleyici.resimEkle(selectedFiles[i].toString()) }
    }
    FileDialog {
        id: kayitDiyalog
        property var not_: null
        property string tur: "pdf"
        title: "Dışa aktar"
        fileMode: FileDialog.SaveFile
        onAccepted: { duzenleyici.kaydetSimdi()
                      var h = Notlar.disaAktar(not_.klasor, not_.kimlik, tur, selectedFile.toString())
                      if (h) iletisim.bilgi("Dışa aktarılamadı", h) }
    }
}
