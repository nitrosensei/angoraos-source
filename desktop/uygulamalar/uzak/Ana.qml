import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora

// Uzak Masaüstü: Windows'taki Uzak Masaüstü Bağlantısı (mstsc) gibi, ama çok protokollü (RDP, VNC, SSH, SPICE).
// Bağlantılar dış istemcilerle açılır (FreeRDP 3, remote-viewer/TigerVNC, ssh); veriler 'Uzak' arka ucundan (angora/uzak_arka.py).
// Parolalar yalnızca sistem anahtarlığında tutulur. "Bu Bilgisayar" sayfası KRDP ile bu masaüstünü uzaktan bağlanmaya açar.
Pencere {
    id: p
    title: "Uzak Masaüstü"
    width: 980; height: 640
    minimumWidth: 780; minimumHeight: 500
    kenarCubuguVar: true
    kenarGenislik: 214
    baslikGoster: false

    property string sayfa: "tum"            // tum, sik, son, grup, ag, bu
    property string grupSecili: ""
    property bool liste: false
    property string arama: ""
    property string secili: ""
    property double simdi: Date.now()
    readonly property var baglantilar: Uzak.baglantilar
    readonly property var etkinler: Uzak.etkinler
    readonly property var sunucu: Uzak.sunucu
    readonly property var protokolHarita: { var m = {}; Uzak.protokoller.forEach(function (x) { m[x.kimlik] = x }); return m }
    readonly property var gorunen: {
        var l = baglantilar.filter(function (b) {
            if (sayfa === "tum") return !b.hizli
            if (sayfa === "sik") return b.sik
            if (sayfa === "son") return b.son > 0
            if (sayfa === "grup") return !b.hizli && b.grup === grupSecili
            return false
        })
        if (sayfa === "son") l.sort(function (a, b) { return b.son - a.son })
        var q = arama.toLocaleLowerCase()
        if (q) l = l.filter(function (b) { return (b.ad + " " + b.adresYazi + " " + b.grup + " " + b.protokolAd + " " + b.dostAd).toLocaleLowerCase().indexOf(q) >= 0 })
        return sayfa === "son" ? l.slice(0, 40) : l
    }
    readonly property string sayfaBasligi: sayfa === "tum" ? "Tüm Bağlantılar" : sayfa === "sik" ? "Sık Kullanılanlar"
                                         : sayfa === "son" ? "Son Bağlantılar" : sayfa === "grup" ? grupSecili
                                         : sayfa === "ag" ? "Ağda Bulunanlar" : "Bu Bilgisayar"
    // Doğrulanmış MDI 7 kodları: monitor-multiple F037A, star F04CE, star-outline F04D2, history F02DA, lan F0317,
    // folder-outline F0256, monitor-share F1483, remote-desktop F08B9, play F040A, stop F04DB, dots-horizontal F01D8,
    // key F0306, certificate F0124, alert-circle F0028, check-circle F05E0, information-outline F02FD, radar F0437,
    // refresh F0450, file-import F0220, file-export F021D, content-copy F018F, loading F0772, shield-lock F099D, magnify-scan F1276
    readonly property var mdi: ({ coklu: 0xF037A, yildiz: 0xF04CE, yildizBos: 0xF04D2, gecmis: 0xF02DA, ag: 0xF0317,
                                  grup: 0xF0256, paylas: 0xF1483, uzak: 0xF08B9, oynat: 0xF040A, dur: 0xF04DB, nokta: 0xF01D8,
                                  anahtar: 0xF0306, sertifika: 0xF0124, uyari: 0xF0028, tamam: 0xF05E0, bilgi: 0xF02FD,
                                  radar: 0xF0437, yenile: 0xF0450, ice: 0xF0220, disa: 0xF021D, kopya: 0xF018F, donen: 0xF0772,
                                  kalkan: 0xF099D, tara: 0xF1276 })
    readonly property var aylar: ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]

    Timer { interval: 30000; running: true; repeat: true; onTriggered: p.simdi = Date.now() }

    // ── Yardımcılar ───────────────────────────────────────────
    function ikiHane(n) { return (n < 10 ? "0" : "") + n }
    function oncesi(t) {
        if (!t) return "Hiç bağlanılmadı"
        var fark = p.simdi / 1000 - t
        if (fark < 60) return "Az önce"
        if (fark < 3600) return Math.floor(fark / 60) + " dk önce"
        var d = new Date(t * 1000), bugun = new Date(p.simdi), dun = new Date(p.simdi - 86400000)
        var saat = ikiHane(d.getHours()) + ":" + ikiHane(d.getMinutes())
        if (d.toDateString() === bugun.toDateString()) return "Bugün " + saat
        if (d.toDateString() === dun.toDateString()) return "Dün " + saat
        return d.getDate() + " " + aylar[d.getMonth()] + (d.getFullYear() !== bugun.getFullYear() ? " " + d.getFullYear() : "")
    }
    function git(s, g) { sayfa = s; grupSecili = g || ""; secili = "" }
    function durumu(id) { return etkinler[id] || "" }
    function baglan(id) { secili = id; Uzak.baglan(id) }
    function hizliBaglan() {
        var m = hizliAlan.text.trim()
        if (!m) { hizliAlan.forceActiveFocus(); return }
        var id = Uzak.hizliBaglan(m, "otomatik")
        if (id) { if (id !== "aranıyor") secili = id; hizliAlan.text = "" }
    }
    function silIste(b) {
        iletisim.soru("“" + b.ad + "” silinsin mi?", "Bağlantı ve kayıtlı parolası silinecek.", "Sil",
                      function () { Uzak.sil(b.id); if (p.secili === b.id) p.secili = "" }, { tehlike: true })
    }
    function menuAc(b, ogeX, ogeY, oge) {
        var n = oge.mapToItem(menu.parent, ogeX, ogeY)
        secili = b.id
        var acik = durumu(b.id) !== ""
        var l = [acik ? { yazi: "Bağlantıyı Kes", simge: mdi.dur, eylem: function () { Uzak.baglantiyiKes(b.id) } }
                      : { yazi: "Bağlan", simge: mdi.oynat, eylem: function () { p.baglan(b.id) } },
                 { ayrac: true },
                 { yazi: "Düzenle…", simge: Tema.i.duzenle, eylem: function () { duz.ac(b.id) } },
                 { yazi: "Çoğalt", simge: Tema.i.kopyala, eylem: function () { p.secili = Uzak.cogalt(b.id) } },
                 { yazi: b.sik ? "Sık Kullanılanlardan Çıkar" : "Sık Kullanılanlara Ekle", simge: b.sik ? mdi.yildizBos : mdi.yildiz,
                   eylem: function () { Uzak.sikDegistir(b.id) } },
                 { yazi: "Adresi Kopyala", simge: mdi.kopya, eylem: function () { Sistem.panoyaYaz(b.adresYazi); p.toast("bilgi", "Adres kopyalandı", b.adresYazi) } }]
        if (b.protokol === "rdp") l.push({ yazi: ".rdp Olarak Dışa Aktar…", simge: mdi.disa, eylem: function () { p.disaAktar(b) } })
        if (b.parolaKayitli) l.push({ yazi: "Kayıtlı Parolayı Unut", simge: mdi.anahtar, eylem: function () { Uzak.parolayiUnut(b.id) } })
        l.push({ ayrac: true })
        if (p.sayfa === "son") l.push({ yazi: "Geçmişten Kaldır", eylem: function () { Uzak.gecmistenKaldir(b.id) } })
        l.push({ yazi: "Sil…", tehlike: true, eylem: function () { p.silIste(b) } })
        menu.goster(n.x, n.y, l)
    }
    function disaAktar(b) { disaDiyalog.kimlik = b.id; disaDiyalog.selectedFile = "file:///" + (b.ad || "baglanti").replace(/[\\/:*?"<>|]/g, "_") + ".rdp"; disaDiyalog.open() }
    function toast(tur, baslik, metin) { bildirimKutusu.goster(tur, baslik, metin) }

    // Uygulama argümanları: .rdp dosyası (çift tıklama) ya da rdp:// vnc:// ssh:// adresi
    Component.onCompleted: if (Uyg.argumanlar.length) Qt.callLater(function () { var id = Uzak.argumanlariIsle(Uyg.argumanlar); if (id) p.secili = id })
    Connections {
        target: Uyg
        function onIstendi(a) {
            p.show(); p.raise(); p.requestActivate()
            var id = Uzak.argumanlariIsle(a)
            if (id) p.secili = id
        }
    }
    // Oturumlar sürerken pencereyi kapatmak uygulamayı kapatmaz (istemciler bizim alt süreçlerimiz)
    onClosing: (olay) => {
        if (Uzak.etkinSayisi > 0) {
            olay.accepted = false
            p.hide()
            Sistem.bildir("Uzak Masaüstü", "Açık bağlantılar sürüyor; son oturum kapanınca uygulama da kapanır.")
        }
    }
    Connections {
        target: Uzak
        function onEtkinDegisti() { if (!p.visible && Uzak.etkinSayisi === 0) Uyg.cik() }
        function onBildirim(tur, baslik, metin) {
            p.toast(tur, baslik, metin)
            if (!p.active && tur !== "bilgi") Sistem.bildir(baslik, metin)
        }
        function onHataOlustu(id, baslik, metin) {
            if (!p.visible) p.show()
            hata.goster(id, baslik, metin)
            if (!p.active) Sistem.bildir(baslik, metin)
        }
        function onKimlikGerekli(id, ileti) {
            if (!p.visible) p.show()
            kimlik.goster(id, ileti)
        }
        function onSertifikaSorusu(id, baslik, metin, iz) {
            if (!p.visible) p.show()
            sertifika.goster(id, baslik, metin, iz)
        }
    }

    Shortcut { sequence: "Ctrl+N"; onActivated: duz.yeni("") }
    Shortcut { sequence: "Ctrl+L"; onActivated: { if (p.sayfa === "ag" || p.sayfa === "bu") p.git("tum"); hizliAlan.forceActiveFocus() } }
    Shortcut { sequence: "Ctrl+F"; onActivated: aramaAlan.forceActiveFocus() }
    Shortcut { sequence: "Delete"; enabled: p.secili !== "" && !hizliAlan.activeFocus && !aramaAlan.activeFocus
               onActivated: { var b = Uzak.baglanti(p.secili); if (b.id) p.silIste(b) } }

    // ── Ortak parçalar ────────────────────────────────────────
    component Metin: Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; wrapMode: Text.WordWrap; lineHeight: 1.15 }
    component Donen: Simge {
        kod: 0xF0772
        RotationAnimator on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: visible }
    }
    component Logo: Image {
        property int boyut: 40
        width: boyut; height: boyut
        sourceSize.width: boyut * 2; sourceSize.height: boyut * 2
        fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true
    }
    component DurumHapi: Rectangle {
        id: dh
        property string durum: ""
        visible: durum !== ""
        width: dhr.implicitWidth + 14; height: 20; radius: 10
        color: durum === "bagli" ? Tema.saydam(Tema.yesil, 0.18) : Tema.saydam(Tema.vurgu, 0.16)
        Row { id: dhr; anchors.centerIn: parent; spacing: 4
            Rectangle { visible: dh.durum === "bagli"; width: 7; height: 7; radius: 3.5; color: Tema.yesil; anchors.verticalCenter: parent.verticalCenter }
            Donen { visible: dh.durum === "baglaniyor"; boyut: 11; color: Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
            Text { text: dh.durum === "bagli" ? "Bağlı" : "Bağlanıyor…"; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold
                   color: dh.durum === "bagli" ? (Tema.koyu ? "#5BE584" : "#1E9E47") : Tema.vurgu; anchors.verticalCenter: parent.verticalCenter } }
    }
    component Rozet: Rectangle {
        property string yazi
        property color renk: Tema.gri
        width: rz.implicitWidth + 12; height: 18; radius: 6
        color: Tema.saydam(renk, Tema.koyu ? 0.22 : 0.14)
        Text { id: rz; anchors.centerIn: parent; text: parent.yazi; color: Tema.koyu ? Qt.lighter(parent.renk, 1.35) : Qt.darker(parent.renk, 1.25)
               font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
    }
    component KenarOgesi: Rectangle {
        id: ko
        property string yazi
        property int kod
        property bool secili: false
        property string sag: ""
        property color nokta: "transparent"
        signal tiklandi
        width: parent ? parent.width : 190; height: 30; radius: 7
        color: secili ? Tema.secim : km.containsMouse ? Tema.uzerinde : "transparent"
        Row { x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 9
            Simge { kod: ko.kod; boyut: 16; color: ko.secili ? "white" : Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
            Text { text: ko.yazi; color: ko.secili ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                   width: ko.width - 70; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter } }
        Text { visible: ko.sag !== ""; text: ko.sag; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
               color: ko.secili ? "#D9FFFFFF" : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
        Rectangle { visible: ko.nokta !== Qt.color("transparent"); width: 8; height: 8; radius: 4; color: ko.nokta
                    anchors.right: parent.right; anchors.rightMargin: 11; anchors.verticalCenter: parent.verticalCenter }
        MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; onClicked: ko.tiklandi() }
    }

    // ── Kenar çubuğu ──────────────────────────────────────────
    kenarIcerik: [
        Column {
            x: 8; y: 6; width: parent.width - 16; spacing: 2
            KenarOgesi { yazi: "Tüm Bağlantılar"; kod: p.mdi.coklu; secili: p.sayfa === "tum"; onTiklandi: p.git("tum")
                         sag: String(p.baglantilar.filter(function (b) { return !b.hizli }).length) }
            KenarOgesi { yazi: "Sık Kullanılanlar"; kod: p.mdi.yildiz; secili: p.sayfa === "sik"; onTiklandi: p.git("sik")
                         sag: { var n = p.baglantilar.filter(function (b) { return b.sik }).length; return n ? String(n) : "" } }
            KenarOgesi { yazi: "Son Bağlantılar"; kod: p.mdi.gecmis; secili: p.sayfa === "son"; onTiklandi: p.git("son") }
            KenarOgesi { yazi: "Ağda Bulunanlar"; kod: p.mdi.radar; secili: p.sayfa === "ag"; onTiklandi: p.git("ag")
                         sag: Uzak.bulunanlar.length ? String(Uzak.bulunanlar.length) : "" }
            Item { width: 1; height: 14; visible: Uzak.gruplar.length > 0 }
            Text { visible: Uzak.gruplar.length > 0; text: "Gruplar"; leftPadding: 10; bottomPadding: 4
                   color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
            Repeater {
                model: Uzak.gruplar
                KenarOgesi {
                    required property var modelData
                    yazi: modelData.ad; kod: p.mdi.grup; sag: String(modelData.sayi)
                    secili: p.sayfa === "grup" && p.grupSecili === modelData.ad
                    onTiklandi: p.git("grup", modelData.ad)
                }
            }
        },
        Column {
            x: 8; width: parent.width - 16; spacing: 6
            anchors.bottom: parent.bottom; anchors.bottomMargin: 12
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi; opacity: 0.7 }
            KenarOgesi { yazi: "Bu Bilgisayar"; kod: p.mdi.paylas; secili: p.sayfa === "bu"; onTiklandi: p.git("bu")
                         nokta: p.sunucu.calisiyor ? Tema.yesil : "transparent" }
        }
    ]

    // ── Araç çubuğu ───────────────────────────────────────────
    solAraclar: [
        Text { text: p.sayfaBasligi; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold
               anchors.verticalCenter: parent.verticalCenter; leftPadding: 6 }
    ]
    araclar: [
        Alan { id: aramaAlan; visible: p.sayfa !== "ag" && p.sayfa !== "bu"; width: 190; simge: Tema.i.ara; placeholderText: "Ara"
               anchors.verticalCenter: parent.verticalCenter; onTextChanged: p.arama = text
               Keys.onEscapePressed: text = "" },
        SimgeDugme { visible: p.sayfa !== "ag" && p.sayfa !== "bu"; kod: p.liste ? Tema.i.izgara : Tema.i.liste
                     anchors.verticalCenter: parent.verticalCenter; onTiklandi: p.liste = !p.liste },
        SimgeDugme { kod: p.mdi.ice; anchors.verticalCenter: parent.verticalCenter; onTiklandi: iceDiyalog.open() },
        SimgeDugme { kod: Tema.i.arti; boyut: 20; anchors.verticalCenter: parent.verticalCenter; onTiklandi: duz.yeni("") }
    ]

    // ── Bağlantılar (tüm / sık / son / grup) ──────────────────
    Item {
        id: baglantiSayfasi
        anchors.fill: parent
        visible: p.sayfa !== "ag" && p.sayfa !== "bu"

        // Hızlı bağlan: mstsc'deki "Bilgisayar" alanı. Tür kendiliğinden bulunur (önek, port ya da yoklama).
        Rectangle {
            id: hizli
            x: 20; y: 16; width: parent.width - 40; height: 58; radius: 12
            color: Tema.yuzey; border.color: hizliAlan.activeFocus ? Tema.saydam(Tema.vurgu, 0.6) : Tema.cizgi
            readonly property var cozum: hizliAlan.text.trim() ? Uzak.adresCoz(hizliAlan.text, "rdp") : ({})
            readonly property var tur: cozum.kesin ? (p.protokolHarita[cozum.protokol] || {}) : ({})
            Rectangle {
                id: hizliSimge
                x: 12; anchors.verticalCenter: parent.verticalCenter; width: 34; height: 34; radius: 9
                visible: !hizli.tur.logo; color: Tema.saydam(Tema.vurgu, 0.14)
                Simge { anchors.centerIn: parent; kod: p.mdi.uzak; boyut: 20; color: Tema.vurgu }
            }
            Logo { x: 12; anchors.verticalCenter: parent.verticalCenter; boyut: 34; visible: !!hizli.tur.logo; source: hizli.tur.logo || "" }
            Text { id: hizliEtiket; x: 56; anchors.verticalCenter: parent.verticalCenter; text: "Bilgisayar:"
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
            C.TextField {
                id: hizliAlan
                x: hizliEtiket.x + hizliEtiket.width + 8; width: secLink.x - x - 12; height: parent.height
                leftPadding: 2; rightPadding: oto.visible ? oto.width + 10 : 4
                placeholderText: "Ad ya da IP adresi (örn. 192.168.1.20)"
                placeholderTextColor: Tema.metin3; color: Tema.metin
                selectionColor: Tema.secim; selectedTextColor: "white"
                font.family: Tema.yazi; font.pixelSize: 15
                verticalAlignment: TextInput.AlignVCenter
                background: Item {}
                onAccepted: p.hizliBaglan()
                Keys.onEscapePressed: text = ""
                Rozet {
                    id: oto
                    visible: !!hizli.tur.dostAd
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    yazi: hizli.tur.dostAd || ""
                    renk: hizli.tur.renk || Tema.gri
                }
            }
            Text {
                id: secLink
                anchors.right: hizliDugme.left; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                text: "Seçenekleri Göster"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13
                MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor
                            onClicked: { duz.yeni(hizliAlan.text.trim()); hizliAlan.text = "" } }
            }
            Dugme { id: hizliDugme; yazi: "Bağlan"; birincil: true; etkin: hizliAlan.text.trim() !== ""
                    anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                    implicitHeight: 32; onTiklandi: p.hizliBaglan() }
        }

        // Boş durumlar
        Column {
            visible: p.gorunen.length === 0
            anchors.horizontalCenter: parent.horizontalCenter
            y: hizli.y + hizli.height + Math.max(30, (parent.height - hizli.height - 300) / 2)
            width: Math.min(parent.width - 60, 420); spacing: 10
            Simge { anchors.horizontalCenter: parent.horizontalCenter; boyut: 54; color: Tema.metin3
                    kod: p.arama ? Tema.i.ara : p.sayfa === "sik" ? p.mdi.yildizBos : p.sayfa === "son" ? p.mdi.gecmis : p.mdi.uzak }
            Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold
                   text: p.arama ? "Sonuç yok" : p.sayfa === "sik" ? "Sık kullanılan bağlantı yok" : p.sayfa === "son" ? "Henüz bağlanılmadı" : "Kayıtlı bağlantı yok" }
            Metin { width: parent.width; horizontalAlignment: Text.AlignHCenter
                    text: p.arama ? "“" + p.arama + "” ile eşleşen bağlantı bulunamadı."
                        : p.sayfa === "sik" ? "Bir bağlantının yıldızına tıklayarak buraya ekleyin."
                        : p.sayfa === "son" ? "Yukarıya bir bilgisayar adı ya da IP adresi yazıp Bağlan'a basın."
                        : "Windows bilgisayarlara RDP ile, Mac ve Linux'a VNC ile, sunuculara SSH ile, sanal makinelere SPICE ile bağlanın." }
            Item { width: 1; height: 4 }
            Row {
                visible: !p.arama && p.sayfa !== "son" && p.sayfa !== "sik"
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                Dugme { yazi: "Ağda Ara"; simge: p.mdi.radar; onTiklandi: { p.git("ag"); Uzak.kesfet() } }
                Dugme { yazi: "Yeni Bağlantı…"; birincil: true; onTiklandi: duz.yeni("") }
            }
        }

        // Izgara
        GridView {
            id: izgara
            visible: !p.liste && p.gorunen.length > 0
            x: 20; y: hizli.y + hizli.height + 16
            width: parent.width - 28; height: parent.height - y
            readonly property int sutun: Math.max(2, Math.floor(width / 186))
            cellWidth: Math.floor(width / sutun); cellHeight: 158
            clip: true; boundsBehavior: Flickable.StopAtBounds
            bottomMargin: 16
            model: p.gorunen
            C.ScrollBar.vertical: C.ScrollBar { policy: izgara.contentHeight > izgara.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
            delegate: Item {
                id: kart
                required property var modelData
                readonly property var b: modelData
                readonly property string durum: p.durumu(b.id)
                width: izgara.cellWidth; height: izgara.cellHeight
                Rectangle {
                    id: kz
                    x: 0; y: 0; width: parent.width - 12; height: parent.height - 12; radius: 12
                    color: km.containsMouse ? Tema.yuzey2 : Tema.yuzey
                    border.width: p.secili === kart.b.id ? 2 : 1
                    border.color: p.secili === kart.b.id ? Tema.vurgu : Tema.cizgi
                    Behavior on color { ColorAnimation { duration: 100 } }
                    Logo { x: 14; y: 14; boyut: 44; source: kart.b.logo }
                    DurumHapi { durum: kart.durum; anchors.right: parent.right; anchors.rightMargin: 10; y: 12 }
                    Simge {
                        visible: kart.durum === "" && (kart.b.sik || km.containsMouse)
                        anchors.right: parent.right; anchors.rightMargin: 10; y: 12
                        kod: kart.b.sik ? p.mdi.yildiz : p.mdi.yildizBos; boyut: 18
                        color: kart.b.sik ? Tema.sari : Tema.metin3
                        MouseArea { anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor; onClicked: Uzak.sikDegistir(kart.b.id) }
                    }
                    Column {
                        x: 14; y: 68; width: parent.width - 28; spacing: 2
                        Text { width: parent.width; text: kart.b.ad; elide: Text.ElideRight; color: Tema.metin
                               font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                        Text { width: parent.width; text: kart.b.adresYazi; elide: Text.ElideMiddle; color: Tema.metin2
                               font.family: Tema.yazi; font.pixelSize: 11 }
                        Text { width: parent.width; text: p.oncesi(kart.b.son); elide: Text.ElideRight; color: Tema.metin3
                               font.family: Tema.yazi; font.pixelSize: 11 }
                    }
                    Rozet { x: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: 13; yazi: kart.b.dostAd; renk: kart.b.renk }
                    MouseArea {
                        id: km
                        anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: (m) => { p.secili = kart.b.id; if (m.button === Qt.RightButton) p.menuAc(kart.b, m.x, m.y, km) }
                        onDoubleClicked: (m) => { if (m.button === Qt.LeftButton) p.baglan(kart.b.id) }
                    }
                    // Üzerine gelince: bağlan / kes düğmesi
                    Rectangle {
                        visible: km.containsMouse || oyn.containsMouse || kart.durum !== ""
                        width: 30; height: 30; radius: 15
                        anchors.right: parent.right; anchors.rightMargin: 10; anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                        color: kart.durum !== "" ? (oyn.containsMouse ? Tema.kirmizi : Tema.saydam(Tema.kirmizi, 0.85))
                                                 : (oyn.containsMouse ? Qt.darker(Tema.vurgu, 1.1) : Tema.vurgu)
                        Simge { anchors.centerIn: parent; anchors.horizontalCenterOffset: kart.durum !== "" ? 0 : 1
                                kod: kart.durum !== "" ? p.mdi.dur : p.mdi.oynat; boyut: 17; color: "white" }
                        MouseArea { id: oyn; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: kart.durum !== "" ? Uzak.baglantiyiKes(kart.b.id) : p.baglan(kart.b.id) }
                    }
                }
            }
        }

        // Liste
        ListView {
            id: listeGorunumu
            visible: p.liste && p.gorunen.length > 0
            x: 20; y: hizli.y + hizli.height + 16
            width: parent.width - 40; height: parent.height - y
            clip: true; boundsBehavior: Flickable.StopAtBounds
            bottomMargin: 16
            model: p.gorunen
            C.ScrollBar.vertical: C.ScrollBar { policy: listeGorunumu.contentHeight > listeGorunumu.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
            delegate: Rectangle {
                id: sat
                required property var modelData
                required property int index
                readonly property var b: modelData
                readonly property string durum: p.durumu(b.id)
                width: listeGorunumu.width; height: 54; radius: 9
                color: p.secili === b.id ? Tema.secimSoluk : sm.containsMouse ? Tema.uzerinde : "transparent"
                Rectangle { visible: sat.index > 0; width: parent.width - 60; x: 56; height: 1; color: Tema.cizgi; opacity: 0.6 }
                Logo { x: 10; anchors.verticalCenter: parent.verticalCenter; boyut: 34; source: sat.b.logo }
                Column {
                    x: 56; anchors.verticalCenter: parent.verticalCenter; width: parent.width * 0.42; spacing: 1
                    Row { spacing: 6; width: parent.width
                        Text { text: sat.b.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                               elide: Text.ElideRight; width: Math.min(implicitWidth, parent.width - 24) }
                        Simge { visible: sat.b.sik; kod: p.mdi.yildiz; boyut: 13; color: Tema.sari; anchors.verticalCenter: parent.verticalCenter } }
                    Text { text: sat.b.adresYazi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; elide: Text.ElideMiddle; width: parent.width }
                }
                Rozet { x: parent.width * 0.42 + 70; anchors.verticalCenter: parent.verticalCenter; yazi: sat.b.dostAd; renk: sat.b.renk }
                Text { x: parent.width * 0.42 + 180; anchors.verticalCenter: parent.verticalCenter; width: Math.max(0, satEylem.x - x - 10)
                       text: (sat.b.grup ? sat.b.grup + " · " : "") + p.oncesi(sat.b.son); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12; elide: Text.ElideRight }
                MouseArea {
                    id: sm
                    anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: (m) => { p.secili = sat.b.id; if (m.button === Qt.RightButton) p.menuAc(sat.b, m.x, m.y, sm) }
                    onDoubleClicked: (m) => { if (m.button === Qt.LeftButton) p.baglan(sat.b.id) }
                }
                Row {
                    id: satEylem
                    anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                    DurumHapi { durum: sat.durum; anchors.verticalCenter: parent.verticalCenter }
                    Dugme { yazi: sat.durum !== "" ? "Kes" : "Bağlan"; birincil: sat.durum === ""; tehlike: sat.durum !== ""
                            implicitHeight: 26; anchors.verticalCenter: parent.verticalCenter
                            onTiklandi: sat.durum !== "" ? Uzak.baglantiyiKes(sat.b.id) : p.baglan(sat.b.id) }
                    SimgeDugme { kod: p.mdi.nokta; anchors.verticalCenter: parent.verticalCenter
                                 onTiklandi: p.menuAc(sat.b, x, y + height, parent) }
                }
            }
        }
    }

    // ── Ağda Bulunanlar ───────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "ag"
        bosluk: 24
        Column {
            width: parent.width; spacing: 16
            Item {
                width: parent.width; height: Math.max(agMetin.height, agDugmeler.height)
                Column { id: agMetin; width: parent.width - agDugmeler.width - 20; spacing: 4
                    Text { text: "Yerel ağınızdaki bilgisayarlar"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold }
                    Metin { width: parent.width; font.pixelSize: 12
                            text: "Kendini duyuran Mac, Linux ve AngoraOS bilgisayarlar burada kendiliğinden görünür. Windows bilgisayarları bulmak için Ağı Tara’ya basın." } }
                Row { id: agDugmeler; anchors.right: parent.right; spacing: 8
                    Dugme { yazi: Uzak.mdnsAraniyor ? "Aranıyor…" : "Yenile"; simge: p.mdi.yenile; etkin: Uzak.mdnsVar && !Uzak.mdnsAraniyor; onTiklandi: Uzak.kesfet() }
                    Dugme { yazi: Uzak.taraniyor ? "Durdur" : "Ağı Tara"; simge: Uzak.taraniyor ? p.mdi.dur : p.mdi.tara; birincil: !Uzak.taraniyor
                            onTiklandi: Uzak.taraniyor ? Uzak.taramayiDurdur() : Uzak.aglariTara() } }
            }
            // Tarama ilerlemesi
            Column {
                visible: Uzak.taraniyor
                width: parent.width; spacing: 6
                Rectangle { width: parent.width; height: 6; radius: 3; color: Tema.koyu ? "#3A3A3D" : "#E3E3E8"
                    Rectangle { width: Math.max(6, parent.width * Uzak.taramaOrani); height: parent.height; radius: 3; color: Tema.vurgu
                                Behavior on width { NumberAnimation { duration: 200 } } } }
                Text { text: "3389 (RDP), 5900 (VNC) ve 22 (SSH) numaralı bağlantı noktaları taranıyor… %" + Math.round(Uzak.taramaOrani * 100)
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            }
            Rectangle {
                visible: !Uzak.mdnsVar
                width: parent.width; height: mdnsUyari.height + 20; radius: 10
                color: Tema.saydam(Tema.turuncu, 0.12); border.color: Tema.saydam(Tema.turuncu, 0.4)
                Metin { id: mdnsUyari; x: 14; y: 10; width: parent.width - 28; color: Tema.metin
                        text: "Otomatik bulma bu bilgisayarda kapalı (avahi-utils paketi gerekli). Ağı Tara yine de kullanılabilir." }
            }
            Grup {
                visible: Uzak.bulunanlar.length > 0
                Repeater {
                    model: Uzak.bulunanlar
                    Satir {
                        id: bs
                        required property var modelData
                        required property int index
                        cizgi: index < Uzak.bulunanlar.length - 1
                        height: 54
                        Item { width: 1; height: 1 }
                        Text { visible: bs.modelData.kayitli; text: "Kayıtlı"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                        Dugme { visible: !bs.modelData.kayitli; yazi: "Kaydet"; implicitHeight: 26; anchors.verticalCenter: parent.verticalCenter
                                onTiklandi: { var id = Uzak.bulunaniKaydet(bs.index); if (id) { p.toast("basari", "Kaydedildi", bs.modelData.ad); duz.ac(id) } } }
                        Dugme { yazi: "Bağlan"; birincil: true; implicitHeight: 26; anchors.verticalCenter: parent.verticalCenter
                                onTiklandi: Uzak.hizliBaglan(bs.modelData.protokol + "://" + (bs.modelData.adres.indexOf(":") >= 0 ? "[" + bs.modelData.adres + "]" : bs.modelData.adres)
                                                             + ":" + bs.modelData.port, bs.modelData.protokol) }
                        Logo { parent: bs; x: 12; anchors.verticalCenter: parent.verticalCenter; boyut: 32; source: bs.modelData.logo }
                        Column {
                            parent: bs; x: 54; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                            Row { spacing: 7
                                Text { text: bs.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                                Rozet { yazi: bs.modelData.dostAd; renk: bs.modelData.renk; anchors.verticalCenter: parent.verticalCenter } }
                            Text { text: bs.modelData.adresYazi + (bs.modelData.makine && bs.modelData.makine !== bs.modelData.ad ? "  ·  " + bs.modelData.makine : "")
                                         + "  ·  " + (bs.modelData.isletimAd && bs.modelData.isletimAd !== bs.modelData.dostAd ? bs.modelData.isletimAd + "  ·  " : "") + (bs.modelData.kaynak === "mdns" ? "kendini duyuruyor" : "ağ taramasıyla bulundu")
                                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                        }
                    }
                }
            }
            Column {
                visible: Uzak.bulunanlar.length === 0 && !Uzak.taraniyor
                width: parent.width; spacing: 10; topPadding: 40
                Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: p.mdi.radar; boyut: 54; color: Tema.metin3 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: Uzak.mdnsAraniyor ? "Aranıyor…" : "Henüz bir şey bulunamadı"
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold }
                Metin { anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(parent.width, 400); horizontalAlignment: Text.AlignHCenter
                        text: "Uzak bağlantı kabul eden bilgisayarları bulmak için “Ağı Tara”ya basın. Tarama yalnızca yerel ağınızda yapılır." }
            }
        }
    }

    // ── Bu Bilgisayar (KRDP sunucusu) ─────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "bu"
        bosluk: 28
        Column {
            width: parent.width; spacing: 20
            Row {
                spacing: 16
                Rectangle {
                    width: 64; height: 64; radius: 16
                    gradient: Gradient { GradientStop { position: 0; color: "#5AD7FF" } GradientStop { position: 1; color: "#1450E6" } }
                    Simge { anchors.centerIn: parent; kod: p.mdi.paylas; boyut: 36; color: "white" }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    width: Math.min(520, baglantiSayfasi.width - 140)
                    Text { text: "Bu bilgisayara uzaktan bağlanma"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
                    Metin { width: parent.width; font.pixelSize: 12
                            text: "Açtığınızda Windows, Mac, Linux ya da telefonlardaki herhangi bir Uzak Masaüstü (RDP) uygulamasıyla bu bilgisayara bağlanılabilir." }
                }
            }
            Grup {
                Satir {
                    baslik: "Uzaktan bağlanılmasına izin ver"
                    aciklama: !p.sunucu.kurulu ? "KRDP kurulu değil" : p.sunucu.yukleniyor ? "Denetleniyor…"
                            : p.sunucu.baslatiliyor ? "Başlatılıyor…" : p.sunucu.calisiyor ? "Açık · " + p.sunucu.kullanici + " kullanıcısıyla bağlanılabilir" : "Kapalı"
                    simge: p.mdi.paylas; simgeRenk: p.sunucu.calisiyor ? Tema.yesil : Tema.gri
                    Donen { visible: !!p.sunucu.yukleniyor; boyut: 16; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
                    Anahtar {
                        id: sunucuAnahtari
                        etkin: p.sunucu.kurulu && !p.sunucu.yukleniyor
                        anchors.verticalCenter: parent.verticalCenter
                        Binding { target: sunucuAnahtari; property: "acik"; value: !!p.sunucu.calisiyor || !!p.sunucu.baslatiliyor }
                        onDegisti: (a) => { if (a) sunucuSayfasi.goster(); else Uzak.sunucuKapat() }
                    }
                }
                Satir {
                    visible: p.sunucu.kurulu
                    baslik: "Oturum açınca kendiliğinden başlat"
                    aciklama: "Kapalıyken, uzaktan bağlanma yalnızca siz açtığınızda çalışır"
                    cizgi: false
                    Anahtar { id: otoAnahtar; etkin: !!p.sunucu.calisiyor && !p.sunucu.yukleniyor; anchors.verticalCenter: parent.verticalCenter
                              Binding { target: otoAnahtar; property: "acik"; value: !!p.sunucu.otomatik }
                              onDegisti: (a) => Uzak.sunucuOtomatik(a) }
                }
            }
            // Kurulu değil
            Column {
                visible: !p.sunucu.kurulu && !p.sunucu.yukleniyor
                width: parent.width; spacing: 10
                Metin { width: parent.width
                        text: "Bu özellik KDE'nin KRDP sunucusunu kullanır. Mağaza'dan ya da terminalde aşağıdaki komutla kurduktan sonra bu sayfayı yeniden açın." }
                Row { spacing: 8
                    Rectangle { width: kk.implicitWidth + 28; height: 32; radius: 7; color: Tema.yuzey2; border.color: Tema.cizgi
                        Text { id: kk; anchors.centerIn: parent; text: "sudo apt install krdp gnome-keyring libsecret-tools"; color: Tema.metin; font.family: Tema.mono; font.pixelSize: 12 } }
                    Dugme { yazi: "Kopyala"; simge: p.mdi.kopya; anchors.verticalCenter: parent.verticalCenter
                            onTiklandi: Sistem.panoyaYaz("sudo apt install krdp gnome-keyring libsecret-tools") }
                    Dugme { yazi: "Yeniden Denetle"; anchors.verticalCenter: parent.verticalCenter; onTiklandi: Uzak.sunucuYenile() } }
            }
            // Açıkken: bağlanma bilgileri
            Grup {
                visible: !!p.sunucu.calisiyor
                baslik: "Bu bilgisayara bağlanmak için"
                altyazi: "Windows'ta “Uzak Masaüstü Bağlantısı”nı (mstsc) açıp bu adreslerden birini yazın; kullanıcı adı ve parola olarak burada belirlediklerinizi girin."
                Repeater {
                    model: (p.sunucu.adresler || []).concat(p.sunucu.makine ? [p.sunucu.makine] : [])
                    Satir {
                        required property var modelData
                        required property int index
                        readonly property string tam: modelData + (p.sunucu.port && p.sunucu.port !== 3389 ? ":" + p.sunucu.port : "")
                        baslik: tam
                        aciklama: index < (p.sunucu.adresler || []).length ? "Yerel ağ (IP adresi)" : "Bilgisayar adı"
                        simge: index < (p.sunucu.adresler || []).length ? Tema.i.ag : Tema.i.masaustu
                        SimgeDugme { kod: p.mdi.kopya; anchors.verticalCenter: parent.verticalCenter
                                     onTiklandi: { Sistem.panoyaYaz(tam); p.toast("bilgi", "Adres kopyalandı", tam) } }
                    }
                }
                Satir {
                    baslik: "Kullanıcı adı"; aciklama: p.sunucu.kullanici || ""
                    simge: Tema.i.kullanici; simgeRenk: Tema.mor; cizgi: false
                    Dugme { yazi: "Değiştir…"; implicitHeight: 26; anchors.verticalCenter: parent.verticalCenter; onTiklandi: sunucuSayfasi.goster() }
                }
            }
            Rectangle {
                visible: p.sunucu.kurulu
                width: parent.width; height: guvenlikMetni.height + 24; radius: 10
                color: Tema.saydam(Tema.vurgu, 0.08); border.color: Tema.saydam(Tema.vurgu, 0.3)
                Simge { x: 14; y: 13; kod: p.mdi.kalkan; boyut: 18; color: Tema.vurgu }
                Metin { id: guvenlikMetni; x: 42; y: 12; width: parent.width - 56; font.pixelSize: 12
                        text: "Bağlanan kişi ekranınızı sizinle aynı anda görür ve kullanır; ekranınız kilitlenmez. Güçlü bir parola seçin ve yalnızca güvendiğiniz ağlarda açık tutun. "
                              + "İnternet üzerinden bağlanmak için yönlendiricinizde 3389 numaralı bağlantı noktasını açmak yerine bir VPN kullanın." }
            }
        }
    }

    // ── Bağlam menüsü, bildirim, dosya iletişimleri ───────────
    AcilirMenu { id: menu; genislik: 250 }
    Iletisim { id: iletisim; parent: C.Overlay.overlay }

    FileDialog {
        id: iceDiyalog
        title: ".rdp dosyası içe aktar"
        nameFilters: ["Uzak Masaüstü dosyaları (*.rdp)", "Tüm dosyalar (*)"]
        onAccepted: { var id = Uzak.iceAktar(selectedFile.toString()); if (id) { p.git("tum"); p.secili = id; duz.ac(id) } }
    }
    FileDialog {
        id: disaDiyalog
        property string kimlik
        title: ".rdp olarak dışa aktar"
        fileMode: FileDialog.SaveFile
        nameFilters: ["Uzak Masaüstü dosyaları (*.rdp)"]
        onAccepted: Uzak.disaAktar(kimlik, selectedFile.toString())
    }

    Rectangle {
        id: bildirimKutusu
        property string tur: "bilgi"
        property string baslik
        property string metin
        function goster(t, b, m) { tur = t; baslik = b; metin = m || ""; opacity = 1; gizle.restart() }
        parent: C.Overlay.overlay
        z: 100
        width: Math.min(420, bkr.implicitWidth + 32); height: bkr.implicitHeight + 20; radius: 12
        x: (parent.width - width) / 2 + p.kenarGenislik / 2
        y: parent.height - height - 22 + (opacity < 1 ? 10 : 0)
        opacity: 0; visible: opacity > 0
        color: Tema.koyu ? "#EB2A2A2D" : "#F7FFFFFF"; border.color: Tema.koyu ? "#38FFFFFF" : "#22000000"
        Behavior on opacity { NumberAnimation { duration: 180 } }
        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Timer { id: gizle; interval: 3800; onTriggered: bildirimKutusu.opacity = 0 }
        Row {
            id: bkr; x: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 10
            Simge { kod: bildirimKutusu.tur === "hata" ? p.mdi.uyari : bildirimKutusu.tur === "basari" ? p.mdi.tamam : p.mdi.bilgi; boyut: 20
                    color: bildirimKutusu.tur === "hata" ? Tema.kirmizi : bildirimKutusu.tur === "basari" ? Tema.yesil : Tema.vurgu
                    anchors.verticalCenter: parent.verticalCenter }
            Column { anchors.verticalCenter: parent.verticalCenter; spacing: 1
                Text { text: bildirimKutusu.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                       width: Math.min(implicitWidth, 340); elide: Text.ElideRight }
                Text { visible: bildirimKutusu.metin !== ""; text: bildirimKutusu.metin; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                       width: Math.min(implicitWidth, 340); wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight } }
        }
        MouseArea { anchors.fill: parent; onClicked: bildirimKutusu.opacity = 0 }
    }

    // ── Kimlik bilgileri (mstsc'deki "Kimlik bilgilerinizi girin") ──
    Tabaka {
        id: kimlik
        property string bid
        property var b: ({})
        property string ileti
        width: 420
        function goster(id, m) {
            bid = id; b = Uzak.baglanti(id); ileti = m || ""
            kKullanici.text = (b.alan ? b.alan + "\\" : "") + (b.kullanici || "")
            kParola.text = ""
            kKaydet.acik = !!b.parolaKayitli || b.parolaKayitli === undefined
            open()
            if (kKullanici.text) kParola.forceActiveFocus(); else kKullanici.forceActiveFocus()
        }
        function onayla() {
            var k = kKullanici.text.trim(), a = ""
            if (k.indexOf("\\") > 0) { a = k.substring(0, k.indexOf("\\")); k = k.substring(k.indexOf("\\") + 1) }
            close()
            Uzak.kimlikleBaglan(bid, k, a, kParola.text, kKaydet.acik)
            kParola.text = ""
        }
        onClosed: kParola.text = ""
        contentItem: Column {
            padding: 22; spacing: 14
            Row { spacing: 12
                Logo { boyut: 40; source: kimlik.b.logo || "" }
                Column { anchors.verticalCenter: parent.verticalCenter; spacing: 2
                    Text { text: "Kimlik bilgilerinizi girin"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
                    Text { text: (kimlik.b.ad || "") + " (" + (kimlik.b.adres || "") + ")"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                           width: 300; elide: Text.ElideRight } } }
            Rectangle {
                visible: kimlik.ileti !== ""
                width: 376; height: kHata.height + 16; radius: 8; color: Tema.saydam(Tema.kirmizi, 0.12)
                Metin { id: kHata; x: 10; y: 8; width: parent.width - 20; text: kimlik.ileti; color: Tema.koyu ? "#FF8A80" : "#C62828"; font.pixelSize: 12 }
            }
            Column { spacing: 8
                Text { text: "Kullanıcı adı"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                Alan { id: kKullanici; width: 376; simge: Tema.i.kullanici; placeholderText: "kullanıcı ya da ETKİALANI\\kullanıcı"
                       onAccepted: kParola.forceActiveFocus() }
                Text { text: "Parola"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; topPadding: 4 }
                Alan { id: kParola; width: 376; simge: Tema.i.kilit; echoMode: TextInput.Password; onAccepted: kimlik.onayla() } }
            Row { spacing: 10
                Anahtar { id: kKaydet; anchors.verticalCenter: parent.verticalCenter; etkin: Uzak.anahtarlikVar }
                Text { text: Uzak.anahtarlikVar ? "Beni hatırla (parola anahtarlıkta saklanır)" : "Anahtarlık bulunamadı: parola saklanamaz"
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter } }
            Item { width: 376; height: 30
                Row { anchors.right: parent.right; spacing: 8
                    Dugme { yazi: "Vazgeç"; onTiklandi: kimlik.close() }
                    Dugme { yazi: "Bağlan"; birincil: true; onTiklandi: kimlik.onayla() } } }
        }
    }

    // ── Sertifika değişti ─────────────────────────────────────
    Tabaka {
        id: sertifika
        property string bid
        property string baslik
        property string metin
        property string iz
        width: 460
        function goster(id, b_, m_, i_) { bid = id; baslik = b_; metin = m_; iz = i_; open() }
        contentItem: Column {
            padding: 22; spacing: 12
            Row { spacing: 12
                Simge { kod: p.mdi.sertifika; boyut: 34; color: Tema.turuncu; anchors.verticalCenter: parent.verticalCenter }
                Text { text: sertifika.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold
                       anchors.verticalCenter: parent.verticalCenter; width: 360; wrapMode: Text.WordWrap } }
            Metin { width: 416; text: sertifika.metin }
            Column { visible: sertifika.iz !== ""; spacing: 4; width: 416
                Text { text: "Yeni sertifikanın parmak izi"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                Rectangle { width: 416; height: izMetin.height + 14; radius: 7; color: Tema.yuzey2; border.color: Tema.cizgi
                    Text { id: izMetin; x: 10; y: 7; width: parent.width - 20; text: sertifika.iz; wrapMode: Text.WrapAnywhere
                           color: Tema.metin; font.family: Tema.mono; font.pixelSize: 11 } } }
            Metin { width: 416; font.pixelSize: 12; text: "Bu değişikliği beklemiyorsanız bağlanmayın ve bilgisayarın yöneticisine danışın." }
            Item { width: 416; height: 30
                Row { anchors.right: parent.right; spacing: 8
                    Dugme { yazi: "Bağlanma"; birincil: true; onTiklandi: sertifika.close() }
                    Dugme { yazi: "Yine de Bağlan"; tehlike: true; onTiklandi: { sertifika.close(); Uzak.sertifikayiKabulEt(sertifika.bid) } } } }
        }
    }

    // ── Hata ──────────────────────────────────────────────────
    Tabaka {
        id: hata
        property string bid
        property string baslik
        property string metin
        property bool ayrinti: false
        width: 460
        function goster(id, b_, m_) { bid = id; baslik = b_; metin = m_; ayrinti = false; open() }
        contentItem: Column {
            padding: 22; spacing: 12
            Row { spacing: 12
                Simge { kod: p.mdi.uyari; boyut: 32; color: Tema.kirmizi; anchors.verticalCenter: parent.verticalCenter }
                Text { text: hata.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold
                       anchors.verticalCenter: parent.verticalCenter; width: 360; wrapMode: Text.WordWrap } }
            Metin { width: 416; text: hata.metin; visible: hata.metin !== "" }
            Rectangle {
                visible: hata.ayrinti
                width: 416; height: 150; radius: 7; color: Tema.yuzey2; border.color: Tema.cizgi
                C.ScrollView { anchors.fill: parent; anchors.margins: 6
                    C.TextArea { readOnly: true; text: hata.ayrinti ? (Uzak.gunluk(hata.bid) || "Çıktı yok.") : ""; wrapMode: Text.WrapAnywhere
                                 color: Tema.metin2; font.family: Tema.mono; font.pixelSize: 10; background: Item {} } }
            }
            Item { width: 416; height: 30
                Text { visible: hata.bid !== "" && Uzak.gunluk(hata.bid) !== ""; anchors.verticalCenter: parent.verticalCenter
                       text: hata.ayrinti ? "Ayrıntıları gizle" : "Ayrıntılar"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12
                       MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: hata.ayrinti = !hata.ayrinti } }
                Row { anchors.right: parent.right; spacing: 8
                    Dugme { visible: hata.bid !== "" && !!Uzak.baglanti(hata.bid).id; yazi: "Düzenle…"; onTiklandi: { hata.close(); duz.ac(hata.bid) } }
                    Dugme { visible: hata.bid !== "" && !!Uzak.baglanti(hata.bid).id; yazi: "Yeniden Dene"; onTiklandi: { hata.close(); p.baglan(hata.bid) } }
                    Dugme { yazi: "Tamam"; birincil: true; onTiklandi: hata.close() } } }
        }
    }

    // ── Bu bilgisayar: kullanıcı ve parola ────────────────────
    Tabaka {
        id: sunucuSayfasi
        width: 440
        function goster() {
            sKullanici.text = p.sunucu.kullanici || ""
            sParola.text = ""; sParola2.text = ""
            sPort.text = String(p.sunucu.port || 3389)
            sOto.acik = !!p.sunucu.otomatik
            sHata.text = ""
            open()
            if (sKullanici.text) sParola.forceActiveFocus(); else sKullanici.forceActiveFocus()
        }
        function onayla() {
            var k = sKullanici.text.trim()
            if (!k || k.indexOf(" ") >= 0) { sHata.text = "Boşluk içermeyen bir kullanıcı adı yazın."; return }
            if (sParola.text !== sParola2.text) { sHata.text = "Parolalar aynı değil."; return }
            if (!sParola.text && k !== p.sunucu.kullanici) { sHata.text = "Yeni kullanıcı için bir parola belirleyin."; return }
            if (sParola.text && sParola.text.length < 8) { sHata.text = "Parola en az 8 karakter olmalı."; return }
            var port = parseInt(sPort.text) || 3389
            close()
            Uzak.sunucuAc(k, sParola.text, port, sOto.acik)
            sParola.text = ""; sParola2.text = ""
        }
        onClosed: { sParola.text = ""; sParola2.text = "" }
        contentItem: Column {
            padding: 22; spacing: 10
            Text { text: "Uzaktan bağlanmaya izin ver"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
            Metin { width: 396; font.pixelSize: 12
                    text: "Bağlanan kişi bu kullanıcı adı ve parolayı girecek. Bunlar bilgisayardaki hesabınızdan bağımsızdır; parola anahtarlıkta saklanır." }
            Text { text: "Kullanıcı adı"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; topPadding: 4 }
            Alan { id: sKullanici; width: 396; simge: Tema.i.kullanici; onAccepted: sParola.forceActiveFocus() }
            Text { text: "Parola" + (p.sunucu.kullanici ? " (değiştirmeyecekseniz boş bırakın)" : ""); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            Alan { id: sParola; width: 396; simge: Tema.i.kilit; echoMode: TextInput.Password; onAccepted: sParola2.forceActiveFocus() }
            Alan { id: sParola2; width: 396; simge: Tema.i.kilit; echoMode: TextInput.Password; placeholderText: "Parolayı yineleyin"; onAccepted: sunucuSayfasi.onayla() }
            Row { spacing: 10; topPadding: 4
                Text { text: "Bağlantı noktası"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter; width: 120 }
                Alan { id: sPort; width: 90; validator: IntValidator { bottom: 1; top: 65535 } } }
            Row { spacing: 10
                Anahtar { id: sOto; anchors.verticalCenter: parent.verticalCenter }
                Text { text: "Oturum açınca kendiliğinden başlat"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter } }
            Text { id: sHata; visible: text !== ""; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12; width: 396; wrapMode: Text.WordWrap }
            Item { width: 396; height: 34
                Row { anchors.right: parent.right; anchors.bottom: parent.bottom; spacing: 8
                    Dugme { yazi: "Vazgeç"; onTiklandi: sunucuSayfasi.close() }
                    Dugme { yazi: "İzin Ver"; birincil: true; onTiklandi: sunucuSayfasi.onayla() } } }
        }
    }

    // ── Bağlantı düzenleme (mstsc "Seçenekleri Göster") ───────
    BaglantiDuzenle { id: duz; onKaydedildi: (id) => p.secili = id }
}
