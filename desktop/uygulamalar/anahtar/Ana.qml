import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora

// Anahtar Zinciri (macOS Parolalar gibi): parolalar, doğrulama kodları, Wi‑Fi şifreleri, güvenli notlar.
// Arka uç: Anahtar (angora/anahtar_arka.py). Kasa uçtan uca şifreli; isterseniz bulut hesabınızla eşitlenir.
Pencere {
    id: p
    title: "Anahtar Zinciri"
    width: 1060; height: 680
    minimumWidth: 440; minimumHeight: 420
    kenarCubuguVar: acik
    kenarGenislik: 232
    baslikGoster: false

    readonly property bool acik: AnahtarZinciri.durum === "acik"
    property string sayfa: "tum"              // tum, parola, kod, wifi, not, guvenlik, silinen
    property string secili: ""
    property string arama: ""
    property double simdi: Date.now()
    // Wi‑Fi bölümü yalnız Wi‑Fi kartı varsa ya da daha önce kaydedilmiş ağ varsa görünür
    readonly property bool wifiKarti: !!Sistem.durum.wifiVar
    readonly property bool wifiGoster: wifiKarti || AnahtarZinciri.wifiAglari.length > 0
    onWifiKartiChanged: if (acik) AnahtarZinciri.wifiYenile()
    onWifiGosterChanged: if (!wifiGoster && sayfa === "wifi") git("tum")
    readonly property var ogeler: AnahtarZinciri.ogeler
    readonly property var etkin: ogeler.filter(function (o) { return !o.silindi })
    readonly property var sorunlu: etkin.filter(function (o) { return o.sizinti > 0 || o.tekrar > 1 || o.zayif })
    readonly property var gorunen: {
        var l
        if (sayfa === "tum") l = etkin
        else if (sayfa === "parola") l = etkin.filter(function (o) { return o.tur === "parola" })
        else if (sayfa === "kod") l = etkin.filter(function (o) { return o.totpVar })
        else if (sayfa === "not") l = etkin.filter(function (o) { return o.tur === "not" })
        else if (sayfa === "guvenlik") {
            l = sorunlu.slice()
            l.sort(function (a, b) { return p.oncelik(a) - p.oncelik(b) || a.baslik.localeCompare(b.baslik) })
        }
        else if (sayfa === "silinen") l = ogeler.filter(function (o) { return o.silindi }).sort(function (a, b) { return b.silindi - a.silindi })
        else l = []
        var q = arama.toLocaleLowerCase()
        if (q) l = l.filter(function (o) { return (o.baslik + " " + o.site + " " + o.kullanici + " " + o.veren + " " + (o.tur === "not" ? o.not : "")).toLocaleLowerCase().indexOf(q) >= 0 })
        return l
    }
    readonly property var wifiGorunen: {
        var q = arama.toLocaleLowerCase()
        return AnahtarZinciri.wifiAglari.filter(function (w) { return !q || w.ssid.toLocaleLowerCase().indexOf(q) >= 0 })
    }
    readonly property var seciliOge: { if (sayfa === "wifi") return null; for (var i = 0; i < ogeler.length; i++) if (ogeler[i].id === secili) return ogeler[i]; return null }
    readonly property var seciliWifi: { if (sayfa !== "wifi") return null; var l = AnahtarZinciri.wifiAglari; for (var i = 0; i < l.length; i++) if (l[i].uuid === secili) return l[i]; return null }
    readonly property var basliklar: ({ tum: "Tümü", parola: "Parolalar", kod: "Doğrulama Kodları", wifi: "Wi‑Fi", not: "Güvenli Notlar",
                                        guvenlik: "Güvenlik", silinen: "Son Silinenler" })
    readonly property var aylar: ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]

    function oncelik(o) { return o.sizinti > 0 ? 0 : o.tekrar > 1 ? 1 : 2 }
    function sorun(o) {
        if (o.sizinti > 0) return "Veri sızıntısında görüldü"
        if (o.tekrar > 1) return o.tekrar + " yerde aynı parola kullanılıyor"
        if (o.zayif) return "Zayıf parola · " + o.neden
        return ""
    }
    function git(s) { sayfa = s; secili = ""; if (s === "wifi") AnahtarZinciri.wifiYenile() }
    function ikiHane(n) { return (n < 10 ? "0" : "") + n }
    function tarih(t) {
        if (!t) return ""
        var d = new Date(t * 1000), b = new Date(p.simdi), dun = new Date(p.simdi - 86400000)
        var saat = ikiHane(d.getHours()) + ":" + ikiHane(d.getMinutes())
        if (d.toDateString() === b.toDateString()) return "Bugün " + saat
        if (d.toDateString() === dun.toDateString()) return "Dün " + saat
        return d.getDate() + " " + aylar[d.getMonth()] + " " + d.getFullYear()
    }
    function oncesi(t) {
        if (!t) return ""
        var f = p.simdi / 1000 - t
        if (f < 60) return "az önce"
        if (f < 3600) return Math.floor(f / 60) + " dk önce"
        if (f < 86400) return Math.floor(f / 3600) + " saat önce"
        return tarih(t)
    }
    function kalanGun(o) { return Math.max(0, 30 - Math.floor((p.simdi / 1000 - o.silindi) / 86400)) }
    function kodYaz(k) { if (!k) return ""; if (k.length < 6) return k; var y = k.length / 2; return k.substring(0, y) + " " + k.substring(y) }
    function toast(b, m) { bildirimKutusu.goster(b, m) }
    // Dışarıdan gelen dosya (sürükle bırak ya da "angora-anahtar <dosya>"): kilitliyse açılana kadar bekler
    property string bekleyenDosya: ""
    function dosyaGeldi(l) {
        for (var i = 0; i < l.length; i++) {
            var u = String(l[i])
            if (!u || u.charAt(0) === "-") continue
            bekleyenDosya = u
            if (acik) bekleyeniAc()
            else toast("Kilidi açınca devam edilecek", "Bıraktığınız dosya, Anahtar Zinciri açıldığında içe aktarılmak üzere gösterilecek.")
            return
        }
    }
    function bekleyeniAc() {
        var u = bekleyenDosya
        bekleyenDosya = ""
        if (!u) { var bulunan = AnahtarZinciri.kodDosyasiBul(); if (bulunan) kodDosya.ac(bulunan, true); return }
        if (/\.csv$/i.test(u)) iceAktar.csvAc(u); else kodDosya.ac(u)
    }
    Component.onCompleted: dosyaGeldi(Uyg.argumanlar)
    function yeni(tur) { duzenle.ac(tur, null) }
    function silIste(o) {
        if (o.silindi) {
            iletisim.soru("“" + o.baslik + "” kalıcı olarak silinsin mi?", "Bu işlem geri alınamaz.", "Kalıcı Olarak Sil",
                          function () { AnahtarZinciri.kaliciSil(o.id); p.secili = "" }, { tehlike: true })
        } else {
            iletisim.soru("“" + o.baslik + "” silinsin mi?", "Öğe 30 gün boyunca Son Silinenler'de kalır; bu süre içinde geri alabilirsiniz.", "Sil",
                          function () { AnahtarZinciri.sil(o.id); p.secili = "" }, { tehlike: true })
        }
    }

    Timer { interval: 1000; running: p.acik; repeat: true; onTriggered: p.simdi = Date.now() }
    Connections {
        target: AnahtarZinciri
        function onBildirim(b, m) { p.toast(b, m) }
        function onIceAktarmaBitti(ok, ileti, n) { p.toast(ok ? "İçe aktarma tamamlandı" : "İçe aktarılamadı", ileti) }
        function onDurumDegisti() { if (!p.acik) { p.secili = ""; duzenle.close(); uretici.close(); kodEkle.close(); kodDosya.close(); iceAktar.close(); esitleme.close() } else p.bekleyeniAc() }
    }
    Connections {
        target: Uyg
        function onIstendi(a) { p.show(); p.raise(); p.requestActivate(); p.dosyaGeldi(a) }
    }

    Shortcut { sequence: "Ctrl+F"; enabled: p.acik; onActivated: aramaAlan.forceActiveFocus() }
    Shortcut { sequence: "Ctrl+N"; enabled: p.acik; onActivated: p.yeni("parola") }
    Shortcut { sequence: "Ctrl+L"; enabled: p.acik; onActivated: AnahtarZinciri.kilitle() }
    Shortcut { sequence: "Ctrl+Shift+C"; enabled: p.acik && !!p.seciliOge && p.seciliOge.parolaVar; onActivated: AnahtarZinciri.kopyala(p.secili, "parola") }
    Shortcut { sequence: "Ctrl+B"; enabled: p.acik && !!p.seciliOge && p.seciliOge.totpVar; onActivated: AnahtarZinciri.kopyala(p.secili, "kod") }
    Shortcut { sequence: "Delete"; enabled: p.acik && !!p.seciliOge && !aramaAlan.activeFocus; onActivated: p.silIste(p.seciliOge) }

    // ── Ortak parçalar ────────────────────────────────────────
    component Metin: Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; wrapMode: Text.WordWrap; lineHeight: 1.15 }
    component KategoriKaro: Rectangle {
        id: kk
        property string kimlik
        property string yazi
        property int kod
        property color renk
        property int sayi: 0
        property bool uyari: false
        readonly property bool secili: p.sayfa === kimlik
        width: (parent.width - 8) / 2; height: 62; radius: 10
        color: secili ? Tema.vurgu : km.containsMouse ? (Tema.koyu ? "#3A3A3D" : "#DCDCE0") : (Tema.koyu ? "#313134" : "#F7F7F9")
        border.color: secili ? "transparent" : Tema.cizgi
        Rectangle {
            x: 9; y: 9; width: 24; height: 24; radius: 12
            color: kk.secili ? "white" : kk.renk
            Simge { anchors.centerIn: parent; kod: kk.kod; boyut: 14; color: kk.secili ? kk.renk : "white" }
        }
        Text { anchors.right: parent.right; anchors.rightMargin: 10; y: 8; text: kk.sayi > 0 || kk.kimlik !== "guvenlik" ? String(kk.sayi) : ""
               color: kk.secili ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 19; font.weight: Font.Bold }
        Simge { visible: kk.kimlik === "guvenlik" && kk.sayi === 0; anchors.right: parent.right; anchors.rightMargin: 10; y: 10
                kod: 0xF05E0; boyut: 18; color: kk.secili ? "white" : Tema.yesil }
        Text { x: 10; anchors.bottom: parent.bottom; anchors.bottomMargin: 8; text: kk.yazi; width: parent.width - 16; elide: Text.ElideRight
               color: kk.secili ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
        MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; onClicked: p.git(kk.kimlik) }
    }

    // ── Kenar çubuğu: kategori karoları + eşitleme ─────────────
    kenarIcerik: [
        Flow {
            x: 12; y: 4; width: parent.width - 24; spacing: 8
            KategoriKaro { kimlik: "tum"; yazi: "Tümü"; kod: 0xF0306; renk: "#0A84FF"; sayi: p.etkin.length }
            KategoriKaro { kimlik: "parola"; yazi: "Parolalar"; kod: 0xF07F5; renk: "#5E5CE6"; sayi: p.etkin.filter(function (o) { return o.tur === "parola" }).length }
            KategoriKaro { kimlik: "kod"; yazi: "Kodlar"; kod: 0xF09AF; renk: "#30B0C7"; sayi: p.etkin.filter(function (o) { return o.totpVar }).length }
            // Wi‑Fi: yalnız Wi‑Fi kartı varsa ya da kayıtlı ağ varsa (kart takılıp çıkınca Sistem.durum anında günceller)
            KategoriKaro { kimlik: "wifi"; yazi: "Wi‑Fi"; kod: Tema.i.wifi; renk: "#34C759"; sayi: AnahtarZinciri.wifiAglari.length
                           visible: p.wifiGoster }
            KategoriKaro { kimlik: "not"; yazi: "Güvenli Notlar"; kod: 0xF039E; renk: "#FF9F0A"; sayi: p.etkin.filter(function (o) { return o.tur === "not" }).length }
            KategoriKaro { kimlik: "guvenlik"; yazi: "Güvenlik"; kod: 0xF0565; renk: p.sorunlu.length ? "#FF453A" : "#34C759"; sayi: p.sorunlu.length }
            KategoriKaro { kimlik: "silinen"; yazi: "Son Silinenler"; kod: 0xF0A7A; renk: "#8E8E93"; sayi: p.ogeler.filter(function (o) { return o.silindi }).length }
        },
        Column {
            x: 12; width: parent.width - 24; spacing: 8
            anchors.bottom: parent.bottom; anchors.bottomMargin: 12
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi; opacity: 0.7 }
            Rectangle {
                id: esKutu
                width: parent.width; height: esSatir.height + 14; radius: 8
                color: esFare.containsMouse ? Tema.uzerinde : "transparent"
                readonly property var e: AnahtarZinciri.esitleme
                Row {
                    id: esSatir; x: 6; y: 7; spacing: 8; width: parent.width - 12
                    Simge {
                        id: esSimge
                        anchors.verticalCenter: parent.verticalCenter; boyut: 18
                        kod: !esKutu.e.hesap ? 0xF015F : esKutu.e.durum === "hata" || esKutu.e.durum === "parola" ? 0xF09E0
                           : esKutu.e.esitleniyor ? 0xF063F : 0xF1BEB
                        color: !esKutu.e.hesap ? Tema.metin3 : esKutu.e.durum === "hata" || esKutu.e.durum === "parola" ? Tema.turuncu : Tema.vurgu
                        RotationAnimator on rotation { running: !!esKutu.e.esitleniyor; from: 0; to: -360; duration: 1400; loops: Animation.Infinite
                                                       onRunningChanged: if (!running) esSimge.rotation = 0 }
                    }
                    Column {
                        width: parent.width - 26; anchors.verticalCenter: parent.verticalCenter
                        Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12
                               text: esKutu.e.hesap ? (esitleme.hesapBul(esKutu.e.hesap) ? esitleme.hesapBul(esKutu.e.hesap).tipAd : esKutu.e.hesap) + " ile eşitleniyor" : "Eşitleme kapalı" }
                        Text { width: parent.width; elide: Text.ElideRight; color: esKutu.e.durum === "hata" || esKutu.e.durum === "parola" ? Tema.turuncu : Tema.metin2
                               font.family: Tema.yazi; font.pixelSize: 11
                               text: !esKutu.e.hesap ? "Diğer aygıtlarınızla eşitleyin"
                                   : esKutu.e.esitleniyor ? "Eşitleniyor…"
                                   : esKutu.e.durum === "hata" || esKutu.e.durum === "parola" ? esKutu.e.hata
                                   : esKutu.e.son ? "Son eşitleme " + p.oncesi(esKutu.e.son) : "Bekliyor" }
                    }
                }
                MouseArea { id: esFare; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: esitleme.ac() }
            }
        }
    ]

    // ── Araç çubuğu ───────────────────────────────────────────
    solAraclar: [
        Text { visible: p.acik; text: p.basliklar[p.sayfa]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold
               anchors.verticalCenter: parent.verticalCenter; leftPadding: 6 }
    ]
    araclar: [
        Alan { id: aramaAlan; visible: p.acik; width: 200; simge: Tema.i.ara; placeholderText: "Ara"
               anchors.verticalCenter: parent.verticalCenter; onTextChanged: p.arama = text; Keys.onEscapePressed: text = "" },
        SimgeDugme { visible: p.acik; kod: 0xF076E; ipucu: "Parola Üretici"; anchors.verticalCenter: parent.verticalCenter; onTiklandi: uretici.ac(null) },
        SimgeDugme { visible: p.acik; kod: 0xF0220; ipucu: "İçe ve Dışa Aktar"; anchors.verticalCenter: parent.verticalCenter; onTiklandi: iceAktar.ac() },
        SimgeDugme { visible: p.acik; kod: 0xF033E; ipucu: "Şimdi Kilitle (Ctrl+L)"; anchors.verticalCenter: parent.verticalCenter; onTiklandi: AnahtarZinciri.kilitle() },
        SimgeDugme { id: artiDugme; visible: p.acik && p.sayfa !== "wifi" && p.sayfa !== "silinen"; kod: Tema.i.arti; boyut: 20; ipucu: "Yeni Öğe"; anchors.verticalCenter: parent.verticalCenter
                     onTiklandi: {
                         var n = artiDugme.mapToItem(menu.parent, 0, artiDugme.height + 4)
                         menu.goster(n.x - 200, n.y, [
                             { yazi: "Yeni Parola", simge: 0xF07F5, kisayol: "Ctrl+N", eylem: function () { p.yeni("parola") } },
                             { yazi: "Yeni Doğrulama Kodu", simge: 0xF09AF, eylem: function () { kodEkle.ac("") } },
                             { yazi: "Doğrulama Kodlarını İçe Aktar…", simge: 0xF0220, eylem: function () { kodDosya.sec() } },
                             { yazi: "Yeni Güvenli Not", simge: 0xF039E, eylem: function () { p.yeni("not") } }])
                     } }
    ]

    // ── Kilit ─────────────────────────────────────────────────
    Kilit { anchors.fill: parent; visible: !p.acik }

    // ── Açık: liste + ayrıntı ─────────────────────────────────
    Item {
        anchors.fill: parent
        visible: p.acik

        // Liste sütunu
        Rectangle {
            id: liste
            width: Math.max(280, Math.min(360, parent.width * 0.38)); height: parent.height
            color: Tema.zemin
            Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Tema.cizgi }

            // Sızıntı denetimi kartı (Güvenlik sayfası)
            Rectangle {
                id: hibp
                visible: p.sayfa === "guvenlik"
                x: 12; y: 12; width: parent.width - 24; height: visible ? hk.height + 24 : 0; radius: 10
                color: Tema.yuzey; border.color: Tema.cizgi
                Column {
                    id: hk; x: 12; y: 12; width: parent.width - 24; spacing: 8
                    Row {
                        width: parent.width; spacing: 10
                        Text { width: parent.width - hibpAnahtar.width - 10; wrapMode: Text.WordWrap; color: Tema.metin
                               font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; text: "Sızdırılmış parolaları denetle" }
                        Anahtar { id: hibpAnahtar; acik: AnahtarZinciri.sizintiDenetimi; onDegisti: (a) => AnahtarZinciri.sizintiAyarla(a) }
                    }
                    Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; lineHeight: 1.1
                           text: "Açıksa parolalarınız bilinen veri sızıntılarıyla karşılaştırılır (Have I Been Pwned). Parolanın kendisi gönderilmez: " +
                                 "yalnız parmak izinin (SHA-1 özeti) ilk 5 karakteri gider, karşılaştırma bu bilgisayarda yapılır." }
                }
            }

            ListView {
                id: lv
                visible: p.sayfa !== "wifi"
                anchors.top: hibp.visible ? hibp.bottom : parent.top; anchors.topMargin: hibp.visible ? 6 : 0
                anchors.bottom: parent.bottom; width: parent.width - 1
                clip: true; boundsBehavior: Flickable.StopAtBounds
                topMargin: 6; bottomMargin: 6
                model: p.gorunen
                C.ScrollBar.vertical: C.ScrollBar {}
                delegate: Rectangle {
                    id: sat
                    required property var modelData
                    required property int index
                    readonly property bool sec: p.secili === modelData.id
                    x: 8; width: lv.width - 16; height: 52; radius: 8
                    color: sec ? Tema.secim : sf.containsMouse ? Tema.uzerinde : "transparent"
                    Karo { id: kr; x: 8; anchors.verticalCenter: parent.verticalCenter; oge: sat.modelData; boyut: 32
                           kod: sat.modelData.tur === "not" ? 0xF039E : sat.modelData.tur === "kod" ? 0xF09AF : 0 }
                    Column {
                        anchors.left: kr.right; anchors.leftMargin: 10; anchors.right: sag.left; anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter; spacing: 1
                        Text { width: parent.width; elide: Text.ElideRight; text: sat.modelData.baslik
                               color: sat.sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            color: sat.sec ? "#E0FFFFFF" : (p.sayfa === "guvenlik" ? (sat.modelData.sizinti ? Tema.kirmizi : Tema.turuncu) : Tema.metin2)
                            font.family: Tema.yazi; font.pixelSize: 11
                            text: p.sayfa === "guvenlik" ? p.sorun(sat.modelData)
                                : p.sayfa === "silinen" ? p.kalanGun(sat.modelData) + " gün sonra kalıcı olarak silinecek"
                                : sat.modelData.tur === "not" ? sat.modelData.not.split("\n")[0]
                                : sat.modelData.kullanici || sat.modelData.alan || ""
                        }
                    }
                    Row {
                        id: sag
                        anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                        // Kodlar sayfasında canlı kod (macOS'taki gibi listeden okunur)
                        Text {
                            id: canliKod
                            visible: p.sayfa === "kod"
                            property var k: visible ? (p.simdi, AnahtarZinciri.kod(sat.modelData.id)) : ({})
                            text: p.kodYaz(k.kod || "")
                            color: sat.sec ? "white" : Tema.metin; font.family: Tema.mono; font.pixelSize: 15; font.weight: Font.DemiBold
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        KodHalkasi { visible: canliKod.visible; boyut: 16; kalan: canliKod.k.kalan || 0; periyot: canliKod.k.periyot || 30
                                     renk: sat.sec ? "white" : Tema.vurgu; iz: sat.sec ? "#55FFFFFF" : Tema.cizgi
                                     anchors.verticalCenter: parent.verticalCenter }
                        Simge { visible: p.sayfa !== "guvenlik" && p.sayfa !== "kod" && p.sayfa !== "silinen" && (sat.modelData.sizinti > 0 || sat.modelData.tekrar > 1 || sat.modelData.zayif)
                                kod: 0xF0028; boyut: 15; color: sat.sec ? "white" : (sat.modelData.sizinti ? Tema.kirmizi : Tema.turuncu)
                                anchors.verticalCenter: parent.verticalCenter }
                        Simge { visible: p.sayfa === "tum" && sat.modelData.totpVar; kod: 0xF09AF; boyut: 14
                                color: sat.sec ? "white" : Tema.metin3; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        id: sf; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: (f) => {
                            p.secili = sat.modelData.id
                            if (f.button === Qt.RightButton) {
                                var o = sat.modelData, n = sat.mapToItem(menu.parent, f.x, f.y)
                                var l = []
                                if (o.silindi) {
                                    l = [{ yazi: "Geri Al", simge: 0xF099B, eylem: function () { AnahtarZinciri.geriAl(o.id) } }, { ayrac: true },
                                         { yazi: "Kalıcı Olarak Sil…", tehlike: true, eylem: function () { p.silIste(o) } }]
                                } else {
                                    if (o.kullanici) l.push({ yazi: "Kullanıcı Adını Kopyala", simge: 0xF0004, eylem: function () { AnahtarZinciri.kopyala(o.id, "kullanici") } })
                                    if (o.parolaVar) l.push({ yazi: "Parolayı Kopyala", simge: 0xF018F, kisayol: "Ctrl+Shift+C", eylem: function () { AnahtarZinciri.kopyala(o.id, "parola") } })
                                    if (o.totpVar) l.push({ yazi: "Doğrulama Kodunu Kopyala", simge: 0xF09AF, kisayol: "Ctrl+B", eylem: function () { AnahtarZinciri.kopyala(o.id, "kod") } })
                                    if (o.site) l.push({ yazi: "Web Sitesini Aç", simge: 0xF03CC, eylem: function () { Qt.openUrlExternally(o.site.indexOf("://") > 0 ? o.site : "https://" + o.site) } })
                                    l.push({ ayrac: true })
                                    l.push({ yazi: "Düzenle…", simge: Tema.i.duzenle, eylem: function () { duzenle.ac(o.tur, o) } })
                                    l.push({ yazi: "Sil…", tehlike: true, eylem: function () { p.silIste(o) } })
                                }
                                menu.goster(n.x, n.y, l)
                            }
                        }
                    }
                }
            }

            // Wi‑Fi listesi
            ListView {
                id: wv
                visible: p.sayfa === "wifi"
                anchors.fill: parent; anchors.rightMargin: 1
                clip: true; boundsBehavior: Flickable.StopAtBounds
                topMargin: 6; bottomMargin: 6
                model: p.wifiGorunen
                C.ScrollBar.vertical: C.ScrollBar {}
                delegate: Rectangle {
                    id: ws
                    required property var modelData
                    readonly property bool sec: p.secili === modelData.uuid
                    x: 8; width: wv.width - 16; height: 48; radius: 8
                    color: sec ? Tema.secim : wf.containsMouse ? Tema.uzerinde : "transparent"
                    Karo { id: wk; x: 8; anchors.verticalCenter: parent.verticalCenter; boyut: 32; kod: ws.modelData.sifreli ? 0xF16BF : Tema.i.wifi
                           oge: ({ renk: "#34C759" }) }
                    Column {
                        anchors.left: wk.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter; spacing: 1
                        Text { width: parent.width; elide: Text.ElideRight; text: ws.modelData.ssid
                               color: ws.sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                        Text { width: parent.width; elide: Text.ElideRight; text: ws.modelData.guvenlik
                               color: ws.sec ? "#E0FFFFFF" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                    }
                    MouseArea { id: wf; anchors.fill: parent; hoverEnabled: true; onClicked: p.secili = ws.modelData.uuid }
                }
            }

            // Boş liste
            Column {
                visible: p.sayfa === "wifi" ? p.wifiGorunen.length === 0 && !AnahtarZinciri.wifiYukleniyor : p.gorunen.length === 0
                anchors.horizontalCenter: parent.horizontalCenter
                y: (hibp.visible ? hibp.y + hibp.height : 0) + Math.max(30, (parent.height - (hibp.visible ? hibp.height : 0) - height) / 2 - 20)
                width: parent.width - 48; spacing: 8
                Simge {
                    anchors.horizontalCenter: parent.horizontalCenter; boyut: 46
                    color: p.sayfa === "guvenlik" && !p.arama ? Tema.yesil : Tema.metin3
                    kod: p.arama ? Tema.i.ara : ({ tum: 0xF0306, parola: 0xF07F5, kod: 0xF09AF, wifi: Tema.i.wifi, not: 0xF039E, guvenlik: 0xF0CC8, silinen: 0xF0A7A })[p.sayfa]
                }
                Text {
                    width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                    color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold
                    text: p.arama ? "Sonuç yok" : ({ tum: "Henüz parola yok", parola: "Henüz parola yok", kod: "Doğrulama kodu yok",
                                                    wifi: AnahtarZinciri.nmVar ? "Kayıtlı Wi‑Fi ağı yok" : "Wi‑Fi ağları okunamadı",
                                                    not: "Güvenli not yok", guvenlik: "Önerilen bir şey yok", silinen: "Silinen öğe yok" })[p.sayfa]
                }
                Metin {
                    width: parent.width; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 12
                    text: p.arama ? "“" + p.arama + "” ile eşleşen öğe bulunamadı."
                        : ({ tum: "Parolalarınızı Firefox'tan ya da başka bir parola yöneticisinden içe aktarın veya yeni bir parola ekleyin.",
                             parola: "Parolalarınızı Firefox'tan ya da başka bir parola yöneticisinden içe aktarın veya yeni bir parola ekleyin.",
                             kod: "İki aşamalı doğrulamayı açarken sitenin gösterdiği QR kodunu ya da kurulum anahtarını ekleyin veya başka bir doğrulama uygulamasından dışa aktardığınız dosyayı buraya bırakın.",
                             wifi: AnahtarZinciri.nmVar ? "Bağlandığınız Wi‑Fi ağları burada listelenir." : "Bu bilgisayarın ağ ayarlarına ulaşılamadı.",
                             not: "Kapı kodları, kurtarma kodları ya da gizli kalması gereken her şey için şifreli not oluşturun.",
                             guvenlik: p.etkin.filter(function (o) { return o.parolaVar }).length
                                       ? "Zayıf, yeniden kullanılan" + (AnahtarZinciri.sizintiDenetimi ? " ya da sızdırılmış" : "") + " parolanız yok."
                                       : "Parola ekledikçe zayıf ya da yeniden kullanılanlar burada görünür.",
                             silinen: "Sildiğiniz öğeler 30 gün boyunca burada kalır." })[p.sayfa]
                }
                Item { width: 1; height: 4 }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                    visible: !p.arama && (p.sayfa === "tum" || p.sayfa === "parola" || p.sayfa === "kod" || p.sayfa === "not")
                    Dugme { visible: p.sayfa === "tum" || p.sayfa === "parola"; yazi: "İçe Aktar…"; onTiklandi: iceAktar.ac() }
                    Dugme { visible: p.sayfa === "kod"; yazi: "Dosyadan İçe Aktar…"; onTiklandi: kodDosya.sec() }
                    Dugme { birincil: true
                            yazi: p.sayfa === "kod" ? "Kod Ekle…" : p.sayfa === "not" ? "Yeni Not" : "Yeni Parola"
                            onTiklandi: p.sayfa === "kod" ? kodEkle.ac("") : p.yeni(p.sayfa === "not" ? "not" : "parola") }
                }
            }
            Simge { id: wifiDonen; visible: p.sayfa === "wifi" && AnahtarZinciri.wifiYukleniyor && p.wifiGorunen.length === 0; anchors.centerIn: parent; kod: 0xF0772; boyut: 24; color: Tema.metin3
                    RotationAnimator on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: wifiDonen.visible } }
            Dugme { visible: p.sayfa === "silinen" && p.gorunen.length > 0; yazi: "Hepsini Kalıcı Olarak Sil…"; tehlike: true
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 12; anchors.horizontalCenter: parent.horizontalCenter
                    onTiklandi: iletisim.soru("Son silinenler boşaltılsın mı?", p.gorunen.length + " öğe kalıcı olarak silinecek. Bu işlem geri alınamaz.",
                                              "Kalıcı Olarak Sil", function () { AnahtarZinciri.silinenleriBosalt(); p.secili = "" }, { tehlike: true }) }
        }

        // Ayrıntı
        Item {
            anchors.left: liste.right; anchors.right: parent.right; height: parent.height
            Ayrinti { anchors.fill: parent; visible: !!p.seciliOge || !!p.seciliWifi; oge: p.seciliOge; wifi: p.seciliWifi }
            Column {
                visible: !p.seciliOge && !p.seciliWifi && (p.sayfa === "wifi" ? p.wifiGorunen.length > 0 : p.gorunen.length > 0)
                anchors.centerIn: parent; spacing: 6
                Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF1574; boyut: 54; color: Tema.cizgi }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: p.gorunen.length || p.wifiGorunen.length ? "Bir öğe seçin" : ""
                       color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 14 }
            }
        }
    }

    // ── Pencereler ────────────────────────────────────────────
    Duzenle { id: duzenle; objectName: "duzenle" }
    Uretici { id: uretici; objectName: "uretici" }
    KodEkle { id: kodEkle; objectName: "kodEkle" }
    IceAktar { id: iceAktar; objectName: "iceAktar" }
    KodDosya { id: kodDosya; objectName: "kodDosya" }
    Esitleme { id: esitleme; objectName: "esitleme" }
    AcilirMenu { id: menu }
    Iletisim { id: iletisim }

    // Dosya bırakma: kod dosyası ya da CSV. Dosyalar "taşı" önerse de dosya yerinde kalır (kopyala).
    DropArea {
        id: birak
        anchors.fill: parent
        keys: ["text/uri-list"]
        onEntered: (d) => d.accept(Qt.CopyAction)
        onDropped: (d) => {
            var l = d.urls.filter(function (u) { return String(u).indexOf("file://") === 0 })
            d.accept(Qt.CopyAction)
            if (l.length) p.dosyaGeldi(l)
        }
        Rectangle {
            anchors.fill: parent; anchors.margins: 10; z: 900; radius: 12; visible: birak.containsDrag
            color: Tema.koyu ? "#D91C1C1E" : "#E6FFFFFF"; border.color: Tema.vurgu; border.width: 2
            Text { anchors.centerIn: parent; text: "İçe aktarmak için dosyayı bırakın"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
        }
    }

    // Kısa bildirim (kopyalandı vb.)
    Rectangle {
        id: bildirimKutusu
        property string baslik
        property string metin
        function goster(b, m) { baslik = b; metin = m; opacity = 1; bekle.restart() }
        z: 1000
        x: (p.width - width) / 2 - (p.kenarCubuguVar ? p.kenarGenislik : 0)
        y: 12
        width: Math.min(420, Math.max(bt1.implicitWidth, bt2.visible ? bt2.implicitWidth : 0) + 32); height: bk.height + 18; radius: 12
        color: Tema.koyu ? "#EE2C2C2E" : "#F7FFFFFF"; border.color: Tema.cizgi
        opacity: 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        Timer { id: bekle; interval: 2600; onTriggered: bildirimKutusu.opacity = 0 }
        Column {
            id: bk; anchors.centerIn: parent; width: parent.width - 32; spacing: 2
            Text { id: bt1; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: bildirimKutusu.baslik; color: Tema.metin
                   font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
            Text { id: bt2; width: parent.width; horizontalAlignment: Text.AlignHCenter; visible: text !== ""; text: bildirimKutusu.metin; color: Tema.metin2
                   font.family: Tema.yazi; font.pixelSize: 11; wrapMode: Text.WordWrap }
        }
    }
}
