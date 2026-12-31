import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Mağaza: Flathub üzerinden binlerce uygulama. Ara, keşfet, kategoriler, yüklü olanlar, güncellemeler.
Pencere {
    id: p
    title: "Mağaza"
    width: 1040; height: 700
    minimumWidth: 420
    kenarCubuguVar: true
    kenarGenislik: 220
    baslikGoster: false

    property string sayfa: "kesfet"       // kesfet, ara, kat:<id>, yuklu, guncelleme, uyg, oyun, web, kurulum
    property string oncekiSayfa: "kesfet"
    property var kesfetListe: []
    property var vitrinListe: []
    readonly property var resmiListe: Magaza.resmiler()   // yapımcısının kendi deposundan kurulanlar (Claude)
    property var yeniListe: []
    property var liste: []
    property bool yukleniyor: false
    property var ilerlemeler: ({})        // id -> {yuzde, metin}
    property var secili: ({})
    property var guncellemeler: []
    property bool guncelDenetim: true
    property string kesfetKaynak: ""      // "" yükleniyor, cevrimici, yerel (önbellekteki katalog), yok
    property string hataSayfa: ""         // ulaşılamayan kategori sayfası
    property var debAdlar: ({})           // .deb yolu ya da paket adı -> görünen ad (bildirimler için)
    property bool sistemHepsi: false      // Yüklü sayfası: AngoraOS'un kendi uygulamaları da gösterilsin
    property string bekleyenAyrinti: ""   // --ayrinti ile istenen uygulama (yüklü listeleri gelince açılır)
    property string vurguId: ""           // Yüklü sayfasında başa alınan sistem uygulaması
    // Dosyalar'dan pencereye sürüklenen .deb paketi
    DropArea {
        anchors.fill: parent; z: -1
        onDropped: (s) => { for (var i = 0; i < s.urls.length; i++) { var u = String(s.urls[i]); if (u.toLowerCase().slice(-4) === ".deb") { Magaza.debIncele(u); s.accept(); return } } }
    }

    function kesfetYenile() { kesfetKaynak = ""; kesfetListe = []; Magaza.kesfet(); Magaza.yeniler() }

    Component.onCompleted: { p.kesfetYenile(); Magaza.guncellemeleriDenetle(); p.argumanlar(Uyg.argumanlar || []); p.disaridanAc(Uyg.argumanlar); var f = Magaza.acilisDosyasi(); if (f) Magaza.debIncele(f) }
    // angora-magaza --oyun / --web / --kurulumlar / --yuklu: doğrudan o sayfa; --ayrinti KİMLİK: uygulamanın ayrıntısı
    function argumanlar(a) {
        if (a.indexOf("--oyun") >= 0) p.git("oyun")
        else if (a.indexOf("--web") >= 0) p.git("web")
        else if (a.indexOf("--kurulumlar") >= 0) p.git("kurulum")
        else if (a.indexOf("--yuklu") >= 0) p.git("yuklu")
        var i = a.indexOf("--ayrinti")
        if (i >= 0 && i + 1 < a.length) { p.bekleyenAyrinti = String(a[i + 1]).replace(/\.desktop$/, ""); p.ayrintiCoz() }
    }
    // Ayarlar → Uygulamalar ya da Launchpad'de sağ tık → "Uygulama Ayrıntıları": Mağaza'dan yüklüyse onun sayfası,
    // sistemde kuruluysa (paket) Yüklü sayfasında başa alınmış satırı (Aç / Kaldır, sürüm, AngoraOS ile gelip gelmediği)
    function ayrintiCoz() {
        var id = p.bekleyenAyrinti
        if (!id) return
        if (Magaza.yukluMu(id) && !Magaza.sistemKarsiligi(id).id) { p.bekleyenAyrinti = ""; p.uygulamaAc({ id: id, ad: p.adBul(id) }); return }
        var s = Magaza.sistemUygulamalari.filter(function (u) { return u.id === id })[0]
        if (s) { p.bekleyenAyrinti = ""; p.vurguId = id; p.sistemHepsi = true; p.git("yuklu"); return }
        // Listeler daha okunmadıysa beklenir; okunduysa ve yine yoksa (AppImage, web uygulaması…) Yüklü sayfası açılır
        if (Magaza.sistemUygulamalari.length > 0 && p.yukluOkundu) { p.bekleyenAyrinti = ""; p.git("yuklu") }
    }
    property bool yukluOkundu: false
    Connections { target: Magaza
        function onYukluDegisti() { p.yukluOkundu = true; p.ayrintiCoz() }
        function onSistemDegisti() { p.ayrintiCoz() } }
    Connections { target: Uyg; function onIstendi(a) { p.argumanlar(a); p.disaridanAc(a); var f = Magaza.istenenDosya(a); if (f) Magaza.debIncele(f) } }
    property int yerelYenile: 0
    readonly property var appimageler: (yerelYenile, Magaza.appimageler())
    readonly property var webUyglar: (yerelYenile, Magaza.webUygulamalari())
    readonly property var winUyglar: (yerelYenile, Magaza.windowsProgramlari())
    // angora-magaza --uygulama <Flathub kimliği>: o uygulamanın sayfası açılır (Windows'tan Taşı önerileri)
    function disaridanAc(a) {
        var i = a ? a.indexOf("--uygulama") : -1
        if (i < 0 || i + 1 >= a.length) return
        var r = p.resmiListe.filter(function (u) { return u.id === a[i + 1] })[0]
        if (r) p.uygulamaAc(r)
        else if (/^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$/.test(a[i + 1])) p.uygulamaAc({ id: a[i + 1] })
    }
    Connections {
        target: Magaza
        function onSonuclar(tur, l) {
            if (tur === "kesfet") p.kesfetListe = l
            else if (tur === "yeni") p.yeniListe = l
            else if (tur === "vitrin") p.vitrinListe = l
            else if (tur === "guncelleme") { p.guncellemeler = l; p.guncelDenetim = false }
            else { p.liste = l; p.yukleniyor = false }
        }
        function onIlerleme(id, yuzde, metin) { var x = Object.assign({}, p.ilerlemeler); if (metin || (yuzde > 0 && yuzde < 100)) x[id] = { yuzde: yuzde, metin: metin }; else delete x[id]; p.ilerlemeler = x }
        function onDebHazir(d) {
            if (d.hata) { iletisim.bilgi("Paket açılamadı", d.hata); return }
            var ust = d.durum === "ayni" ? "“" + d.paket + "” " + d.surum + " zaten kurulu"
                    : "“" + d.paket + "” " + d.surum + " kurulsun mu?" + (d.kurulu_surum ? " (kurulu sürüm: " + d.kurulu_surum + ")" : "")
            var alt = (d.ozet ? d.ozet + "\n\n" : "") + (d.yapimci ? "Hazırlayan: " + d.yapimci + "\n" : "")
                    + "Bu paket Mağaza'dan gelmiyor ve AngoraOS tarafından denetlenmedi. Yalnız güvendiğiniz kaynaklardan aldığınız paketleri kurun."
            // Kuruluysa aynı pencereden kaldırılabilir (AngoraOS'un parçası olan paketler dışında)
            iletisim.soru(ust, alt, { ayni: "Yeniden Kur", yeni: "Güncelle", eski: "Eski Sürümü Kur" }[d.durum] || "Kur",
                          function () { p.debAdlar[d.yol] = d.paket; Magaza.debKur(d.yol); p.git("kurulum") },
                          d.kurulu_surum && !d.korumali ? { ekYazi: "Kaldır", ekFn: function () { p.paketKaldirSor(d.paket, d.paket) } } : {})
        }
        function onBitti(id, islem, basari, ileti) {
            if (islem === "deb-kur" || islem === "paket-kaldir") {
                var ad = p.debAdlar[id] || id
                if (!basari) iletisim.bilgi(islem === "deb-kur" ? "Paket kurulamadı" : "Kaldırılamadı", ileti)
                else Sistem.bildir(islem === "deb-kur" ? "Kuruldu" : "Kaldırıldı", "“" + ad + "” " + (islem === "deb-kur" ? "bu bilgisayara kuruldu." : "bu bilgisayardan kaldırıldı."))
                return
            }
            if (!basari) iletisim.bilgi(islem === "yukle" ? "Yüklenemedi" : "İşlem tamamlanamadı", ileti)
            else Sistem.bildir(islem === "yukle" ? "Yüklendi" : islem === "kaldir" ? "Kaldırıldı" : "Güncellendi",
                               id === "*" ? "Tüm uygulamalar güncel." : "“" + p.adBul(id) + "” " + (islem === "yukle" ? "Uygulamalar'a eklendi." : islem === "kaldir" ? "bu bilgisayardan kaldırıldı." : "güncellendi."))
            if (islem === "guncelle") Magaza.guncellemeleriDenetle()
        }
        function onAyrinti(d) { if (d.id === p.secili.id) p.secili = Object.assign({}, p.secili, d) }
        function onKesfetKaynak(k) { p.kesfetKaynak = k }
        function onUlasilamadi(tur) { if (tur === p.sayfa) { p.hataSayfa = tur; p.yukleniyor = false } }
        function onYerelDegisti() { p.yerelYenile++ }
    }
    function git(s) {
        if (s === "uyg") oncekiSayfa = sayfa
        sayfa = s
        if (s.indexOf("kat:") === 0) { yukleniyor = true; hataSayfa = ""; liste = []; Magaza.kategori(s.substring(4)) }
        if (s === "oyun") oyunSayfa.ac()
        if (s === "yuklu") yerelYenile++
        if (s !== "yuklu") vurguId = ""
    }
    function paketKaldirSor(pk, ad) {
        iletisim.soru("“" + ad + "” kaldırılsın mı?", "Paket (" + pk + ") bu bilgisayardan kaldırılır. Belgeleriniz ve ayarlarınız silinmez.", "Kaldır",
                      function () { p.debAdlar[pk] = ad; Magaza.paketKaldir(pk); p.git("kurulum") }, { tehlike: true })
    }
    function isAdi(k) {
        var ad = p.debAdlar[k.id] || (k.id === "*" ? "Tüm uygulamalar" : k.id.indexOf("/") >= 0 ? k.id.split("/").pop() : p.adBul(k.id))
        return ad
    }
    function isTuru(islem) {
        return { yukle: "Yükleme", kaldir: "Kaldırma", guncelle: "Güncelleme", "deb-kur": "Paket kurulumu", "paket-kaldir": "Paket kaldırma" }[islem] || ""
    }
    function uygulamaAc(u) { secili = u; git("uyg"); Magaza.ayrintiAl(u.id) }
    function ayrintiYenile() { var u = Object.assign({}, secili); delete u.hata; secili = u; Magaza.ayrintiAl(u.id) }
    function simgeKaynagi(u) { return u.simge && (u.simge.indexOf("http") === 0 || u.simge.indexOf("file:") === 0) ? u.simge : Tema.simgeAdresi(u.id) }
    function adBul(id) {
        var l = [secili].concat(resmiListe, vitrinListe, kesfetListe, yeniListe, liste, guncellemeler, Magaza.yukluler)
        for (var i = 0; i < l.length; i++) if (l[i] && l[i].id === id && l[i].ad) return l[i].ad
        return id.split(".").pop()
    }
    // Menü çubuğu (kabuk)
    menuler: [
        { baslik: "Mağaza", ogeler: [
            { yazi: "Ara", kisayol: "Ctrl+F", eylem: function () { ara.forceActiveFocus(); ara.selectAll() } },
            { yazi: "Yenile", kisayol: "Ctrl+R", devre: !(p.sayfa === "kesfet" || p.sayfa === "guncelleme" || p.sayfa.indexOf("kat:") === 0),
              eylem: function () { if (p.sayfa === "kesfet") p.kesfetYenile(); else if (p.sayfa === "guncelleme") Magaza.guncellemeleriDenetle(); else p.git(p.sayfa) } },
            { ayrac: true },
            { yazi: "Sistem Güncellemeleri…", eylem: function () { Sistem.ayarlariAc("guncelleme") } },
            { ayrac: true },
            { yazi: "Pencereyi Kapat", kisayol: "Ctrl+W", eylem: function () { p.close() } }] },
        { baslik: "Git", ogeler: [
            { yazi: "Geri", kisayol: "Alt+←", devre: p.sayfa !== "uyg", eylem: function () { p.sayfa = p.oncekiSayfa } },
            { ayrac: true },
            { yazi: "Keşfet", tik: p.sayfa === "kesfet", eylem: function () { p.git("kesfet") } },
            { yazi: "Yüklü", tik: p.sayfa === "yuklu", eylem: function () { p.git("yuklu") } },
            { yazi: "Güncellemeler", tik: p.sayfa === "guncelleme", eylem: function () { p.git("guncelleme") } },
            { ayrac: true },
            { yazi: "Oyun ve Windows", tik: p.sayfa === "oyun", eylem: function () { p.git("oyun") } },
            { yazi: "Web Uygulamaları", tik: p.sayfa === "web", eylem: function () { p.git("web") } }] }
    ]
    Shortcut { sequences: [StandardKey.Find]; onActivated: { ara.forceActiveFocus(); ara.selectAll() } }
    Shortcut { sequence: "Ctrl+R"; onActivated: { if (p.sayfa === "kesfet") p.kesfetYenile(); else if (p.sayfa === "guncelleme") Magaza.guncellemeleriDenetle(); else if (p.sayfa.indexOf("kat:") === 0) p.git(p.sayfa) } }
    Shortcut { sequences: ["Ctrl+[", "Alt+Left"]; enabled: p.sayfa === "uyg"; onActivated: p.sayfa = p.oncekiSayfa }
    function indirmeYazi(n) { return n >= 1000000 ? (n / 1000000).toFixed(1).replace(".", ",") + " Mn" : n >= 1000 ? Math.round(n / 1000) + " B" : String(n) }

    kenarIcerik: [
        Alan {
            id: ara
            x: 12; width: parent.width - 24
            simge: Tema.i.ara; placeholderText: "Uygulama ara"
            onAccepted: if (text.trim()) { p.yukleniyor = true; p.liste = []; p.sayfa = "ara"; Magaza.ara(text) }
        },
        Column {
            x: 8; y: 44; width: parent.width - 16; spacing: 2
            Repeater {
                model: [["kesfet", "Keşfet", Tema.i.yildiz], ["yuklu", "Yüklü", Tema.i.uygulama], ["guncelleme", "Güncellemeler", Tema.i.guncelle],
                        ["oyun", "Oyun ve Windows", Tema.i.oyun], ["web", "Web Uygulamaları", Tema.i.ag], ["kurulum", "Kurulumlar", Tema.i.indir]]
                delegate: Rectangle {
                    required property var modelData
                    // Kurulumlar yalnız sırada ya da süren iş varken (ya da o sayfadayken) görünür
                    visible: modelData[0] !== "kurulum" || Magaza.kurulumlar.length > 0 || p.sayfa === "kurulum"
                    width: parent.width; height: visible ? 30 : 0; radius: 7
                    color: p.sayfa === modelData[0] ? Tema.secim : ma.containsMouse ? Tema.uzerinde : "transparent"
                    Row { x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 9
                        Simge { kod: modelData[2]; boyut: 16; color: p.sayfa === modelData[0] ? "white" : Tema.vurgu }
                        Text { text: modelData[1]; color: p.sayfa === modelData[0] ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 } }
                    Rectangle { visible: modelData[0] === "kurulum" && Magaza.kurulumlar.length > 0; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                                width: 20; height: 18; radius: 9; color: Tema.vurgu
                                Text { anchors.centerIn: parent; text: Magaza.kurulumlar.length; color: "white"; font.family: Tema.yazi; font.pixelSize: 10; font.weight: Font.Bold } }
                    Rectangle { visible: modelData[0] === "guncelleme" && p.guncellemeler.length > 0; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                                width: 20; height: 18; radius: 9; color: Tema.kirmizi
                                Text { anchors.centerIn: parent; text: p.guncellemeler.length; color: "white"; font.family: Tema.yazi; font.pixelSize: 10; font.weight: Font.Bold } }
                    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: p.git(modelData[0]) }
                }
            }
            Item { width: 1; height: 12 }
            Text { text: "Kategoriler"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold; leftPadding: 10 }
            Repeater {
                model: Magaza.kategoriler()
                delegate: Rectangle {
                    required property var modelData
                    width: parent.width; height: 28; radius: 7
                    color: p.sayfa === "kat:" + modelData.id ? Tema.secim : km.containsMouse ? Tema.uzerinde : "transparent"
                    Text { x: 12; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad; color: p.sayfa === "kat:" + modelData.id ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                    MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; onClicked: p.git("kat:" + modelData.id) }
                }
            }
        }
    ]

    // ── Ortak bileşenler ──────────────────────────────────────
    component YukleDugmesi: Item {
        id: yd
        property var uyg
        property bool banner: false     // renkli vitrin üstünde: beyaz düğme
        readonly property bool yuklu: (Magaza.yukluler, Magaza.sistemUygulamalari, Magaza.yukluMu(uyg ? uyg.id : ""))
        readonly property var ilerleme: uyg ? p.ilerlemeler[uyg.id] : undefined
        width: Math.max(74, t.implicitWidth + 26); height: 26
        Rectangle {
            anchors.fill: parent; radius: 13
            visible: !yd.ilerleme
            color: yd.banner ? "#F5FFFFFF" : yd.yuklu ? Tema.yuzey2 : (Tema.koyu ? "#3A3A3C" : "#E9E9EB")
            Text { id: t; anchors.centerIn: parent; text: yd.yuklu ? "AÇ" : "AL"; color: yd.banner ? "#1D1D1F" : Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Bold }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: yd.yuklu ? Magaza.ac(yd.uyg.id) : Magaza.yukle(yd.uyg.id) }
        }
        // İlerleme halkası
        Item {
            visible: !!yd.ilerleme
            anchors.centerIn: parent; width: 26; height: 26
            Canvas {
                id: halka; anchors.fill: parent
                property real oran: yd.ilerleme ? yd.ilerleme.yuzde / 100 : 0
                onOranChanged: requestPaint()
                onPaint: { var c = getContext("2d"); c.reset(); c.lineWidth = 3
                    c.strokeStyle = Tema.koyu ? "#48484A" : "#D1D1D6"; c.beginPath(); c.arc(13, 13, 11, 0, Math.PI * 2); c.stroke()
                    c.strokeStyle = Tema.vurgu; c.beginPath(); c.arc(13, 13, 11, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.max(0.03, oran)); c.stroke() }
            }
            Rectangle { anchors.centerIn: parent; width: 8; height: 8; radius: 1; color: Tema.vurgu }
        }
    }

    // Simgesi olmayan web uygulaması: adının baş harfi, kendi rengiyle (Web Uygulamaları sayfasındakiyle aynı)
    component HarfSimge: Rectangle {
        property var uyg
        visible: !!uyg && !!uyg.web && !uyg.simge
        height: width; radius: width * 0.24; color: uyg && uyg.renk ? uyg.renk : Tema.yuzey2
        Text { anchors.centerIn: parent; text: parent.uyg && parent.uyg.ad ? parent.uyg.ad.charAt(0) : ""; color: "white"; font.family: Tema.yazi; font.pixelSize: parent.width * 0.46; font.weight: Font.Bold }
    }

    component UygKart: Rectangle {
        id: kart
        property var uyg
        height: 76; radius: 12
        color: km2.containsMouse ? Tema.uzerinde : "transparent"
        MouseArea { id: km2; anchors.fill: parent; hoverEnabled: true; onClicked: p.uygulamaAc(kart.uyg) }
        Image { id: ks; x: 8; anchors.verticalCenter: parent.verticalCenter; width: 56; height: 56; sourceSize.width: 112; sourceSize.height: 112
                visible: !hs.visible
                source: p.simgeKaynagi(kart.uyg); asynchronous: true; fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true }
        HarfSimge { id: hs; uyg: kart.uyg; x: 12; anchors.verticalCenter: parent.verticalCenter; width: 48 }
        Column {
            anchors.left: ks.right; anchors.leftMargin: 12; anchors.right: kd.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 2
            Text { width: parent.width; text: kart.uyg.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold; elide: Text.ElideRight }
            Text { width: parent.width; text: kart.uyg.ozet; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; elide: Text.ElideRight }
            Text { visible: kart.uyg.indirme > 0; text: p.indirmeYazi(kart.uyg.indirme) + " indirme/ay"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10 }
        }
        YukleDugmesi { id: kd; uyg: kart.uyg; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter }
        Rectangle { height: 1; color: Tema.cizgi; anchors.bottom: parent.bottom; anchors.left: ks.right; anchors.leftMargin: 12; anchors.right: parent.right }
    }

    // ── Keşfet ────────────────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "kesfet"
        bosluk: 28
        Column {
            width: parent.width; spacing: 22
            Baslik { text: "Keşfet"; font.pixelSize: 28 }
            // Seçilmiş uygulamaların dönen bannerları
            Vitrin {
                visible: kartlar.length > 0; width: parent.width; kartlar: p.vitrinListe
                oynasin: p.sayfa === "kesfet" && p.active
                simge: p.simgeKaynagi; onAcildi: function (u) { p.uygulamaAc(u) }
                dugme: Component { YukleDugmesi { banner: true } }
            }
            // İnternet yok: bu bilgisayarın önbellekteki Flathub kataloğu (popülerlik bilgisi yok)
            Rectangle {
                visible: p.kesfetKaynak === "yerel"
                width: parent.width; height: 52; radius: 12; color: Tema.yuzey2
                Simge { x: 16; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.bulut; boyut: 20; color: Tema.turuncu }
                Text { x: 46; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 180; wrapMode: Text.WordWrap
                       text: "Mağazaya ulaşılamadı. Bu bilgisayarda kayıtlı uygulama listesi gösteriliyor."
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                Dugme { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; yazi: "Tekrar Dene"; onTiklandi: p.kesfetYenile() }
            }
            Text { visible: p.resmiListe.length > 0; text: "AngoraOS Uygulamaları"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
            Grid {
                width: parent.width; columns: width > 900 ? 3 : width > 520 ? 2 : 1; columnSpacing: 18
                Repeater { model: p.resmiListe.filter(function (u) { return u.kendi })
                    UygKart { required property var modelData; uyg: modelData; width: (parent.width - parent.columnSpacing * (parent.columns - 1)) / parent.columns } }
            }
            Text { visible: p.resmiListe.length > 0; text: "Yapay Zekâ Uygulamaları"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
            Grid {
                width: parent.width; columns: width > 900 ? 3 : width > 520 ? 2 : 1; columnSpacing: 18
                Repeater { model: p.resmiListe.filter(function (u) { return !u.kendi })
                    UygKart { required property var modelData; uyg: modelData; width: (parent.width - parent.columnSpacing * (parent.columns - 1)) / parent.columns } }
            }
            Text { visible: p.kesfetListe.length > 0; text: p.kesfetKaynak === "cevrimici" ? "En Popüler" : "Uygulamalar"
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
            Grid {
                width: parent.width; columns: width > 900 ? 3 : width > 520 ? 2 : 1; columnSpacing: 18; rowSpacing: 0
                Repeater { model: p.kesfetKaynak === "cevrimici" ? p.kesfetListe.slice(0, 18) : p.kesfetListe
                    UygKart { required property var modelData; uyg: modelData; width: (parent.width - parent.columnSpacing * (parent.columns - 1)) / parent.columns } }
            }
            Text { visible: p.yeniListe.length > 0; text: "Yeni Eklenenler"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
            Grid {
                width: parent.width; columns: width > 900 ? 3 : width > 520 ? 2 : 1; columnSpacing: 18
                Repeater { model: p.yeniListe
                    UygKart { required property var modelData; uyg: modelData; width: (parent.width - parent.columnSpacing * (parent.columns - 1)) / parent.columns } }
            }
            Text { visible: p.kesfetKaynak === ""; text: "Uygulamalar yükleniyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
            Column {
                visible: p.kesfetKaynak === "yok"
                width: parent.width; spacing: 12; topPadding: 60
                Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: Tema.i.bulut; boyut: 56; color: Tema.metin3 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Mağazaya ulaşılamadı"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "İnternet bağlantınızı kontrol edin."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                Dugme { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Tekrar Dene"; birincil: true; onTiklandi: p.kesfetYenile() }
            }
        }
    }

    // ── Arama sonuçları ve kategoriler ────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "ara" || p.sayfa.indexOf("kat:") === 0
        bosluk: 28
        Column {
            width: parent.width; spacing: 14
            Baslik { text: p.sayfa === "ara" ? "“" + ara.text + "” için sonuçlar" : (Magaza.kategoriler().filter(function (k) { return "kat:" + k.id === p.sayfa })[0] || {}).ad || "" }
            Text { visible: p.yukleniyor; text: "Aranıyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
            Text { visible: !p.yukleniyor && p.liste.length === 0 && p.hataSayfa !== p.sayfa; text: "Sonuç bulunamadı. Başka bir sözcük deneyin."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
            Row { visible: p.hataSayfa !== "" && p.hataSayfa === p.sayfa; spacing: 12
                Text { anchors.verticalCenter: parent.verticalCenter; text: "Mağazaya ulaşılamadı — İnternet bağlantınızı kontrol edin."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
                Dugme { anchors.verticalCenter: parent.verticalCenter; yazi: "Tekrar Dene"; onTiklandi: p.git(p.sayfa) } }
            // Zaten yüklü sistem uygulamaları da gösterilir
            Repeater {
                model: p.sayfa === "ara" ? Sistem.uygulamalar.filter(function (u) { return ara.text && u.ad.toLocaleLowerCase("tr").indexOf(ara.text.toLocaleLowerCase("tr")) >= 0 }).slice(0, 3) : []
                Rectangle { required property var modelData
                    width: parent.width; height: 56; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
                    UygSimge { x: 10; anchors.verticalCenter: parent.verticalCenter; boyut: 38; ad: modelData.simge }
                    Text { x: 60; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad + "  ·  bu bilgisayarda yüklü"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                    Dugme { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; yazi: "Aç"; onTiklandi: Sistem.baslat(modelData.id) } }
            }
            Grid {
                width: parent.width; columns: width > 900 ? 2 : 1; columnSpacing: 18
                Repeater { model: p.liste
                    UygKart { required property var modelData; uyg: modelData; width: (parent.width - parent.columnSpacing * (parent.columns - 1)) / parent.columns } }
            }
        }
    }

    // ── Yüklü ─────────────────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "yuklu"
        bosluk: 28
        Column {
            width: parent.width; spacing: 14
            Baslik { text: "Yüklü Uygulamalar" }
            Grup {
                id: vurguGrup
                readonly property var u: p.vurguId ? (Magaza.sistemUygulamalari.filter(function (x) { return x.id === p.vurguId })[0] || null) : null
                visible: !!u
                baslik: "Uygulama Ayrıntıları"
                Satir { visible: !!vurguGrup.u; uygSimge: vurguGrup.u ? vurguGrup.u.id : ""; baslik: vurguGrup.u ? vurguGrup.u.ad : ""
                        aciklama: !vurguGrup.u ? "" : p.ilerlemeler[vurguGrup.u.paket] ? p.ilerlemeler[vurguGrup.u.paket].metin
                                : [vurguGrup.u.ozet, vurguGrup.u.paket ? "Paket: " + vurguGrup.u.paket + (vurguGrup.u.surum ? " " + vurguGrup.u.surum : "") : "",
                                   vurguGrup.u.korumali ? (vurguGrup.u.paket ? "AngoraOS ile gelir, kaldırılamaz" : "Paket dışı, buradan kaldırılamaz") : ""].filter(function (x) { return x }).join(" · ")
                        Dugme { yazi: "Aç"; onTiklandi: Sistem.baslat(vurguGrup.u.id) }
                        Dugme { yazi: "Kaldır"; tehlike: true; visible: !!vurguGrup.u && !vurguGrup.u.korumali && !p.ilerlemeler[vurguGrup.u.paket]
                                onTiklandi: { var pk = vurguGrup.u.paket, ad = vurguGrup.u.ad
                                    iletisim.soru("“" + ad + "” kaldırılsın mı?", "Paket (" + pk + ") bu bilgisayardan kaldırılır. Belgeleriniz ve ayarlarınız silinmez.", "Kaldır",
                                                  function () { p.debAdlar[pk] = ad; Magaza.paketKaldir(pk) }, { tehlike: true }) } } }
            }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                   text: "Mağaza'da bulunmayan bir uygulamayı kurmak için .deb paketini Dosyalar'da çift tıklayın ya da bu pencereye sürükleyin." }
            Text { text: "Mağaza'dan Yüklenenler"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
            Text { visible: Magaza.yukluler.length === 0 && p.appimageler.length === 0 && p.webUyglar.length === 0 && p.winUyglar.length === 0
                   text: "Mağaza'dan henüz uygulama yüklemediniz."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
            Grup {
                visible: Magaza.yukluler.length > 0
                baslik: p.appimageler.length + p.webUyglar.length + p.winUyglar.length > 0 ? "Mağaza'dan" : ""
                Repeater { model: Magaza.yukluler
                    Satir { required property var modelData; uygSimge: modelData.id; baslik: modelData.ad; aciklama: modelData.surum
                            Dugme { yazi: "Aç"; onTiklandi: Magaza.ac(modelData.id) }
                            Dugme { yazi: "Kaldır"; tehlike: true; onTiklandi: { var id = modelData.id; iletisim.soru("“" + modelData.ad + "” kaldırılsın mı?", "", "Kaldır", function () { Magaza.kaldir(id) }, { tehlike: true }) } } } }
            }
            // Sistemde kurulu (paketle gelen ya da .deb / apt ile kurulmuş) uygulamalar. AngoraOS'un parçası olanlar
            // kaldırılamaz; öntanımlı olarak yalnız kaldırılabilenler listelenir.
            Row { width: parent.width; spacing: 10
                Text { anchors.verticalCenter: parent.verticalCenter; text: "Bu Bilgisayardaki Uygulamalar"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                Dugme { anchors.verticalCenter: parent.verticalCenter; yazi: p.sistemHepsi ? "Yalnız Kaldırılabilenler" : "Tümünü Göster"; onTiklandi: p.sistemHepsi = !p.sistemHepsi } }
            Text { visible: sistemTekrar.count === 0; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14
                   text: Magaza.sistemUygulamalari.length === 0 ? "Uygulamalar okunuyor…" : "AngoraOS ile gelenler dışında kurulu uygulama yok." }
            Grup {
                visible: sistemTekrar.count > 0
                Repeater { id: sistemTekrar
                    model: Magaza.sistemUygulamalari.filter(function (u) { return p.sistemHepsi || !u.korumali })
                    Satir { required property var modelData; uygSimge: modelData.id; baslik: modelData.ad
                            aciklama: p.ilerlemeler[modelData.paket] ? p.ilerlemeler[modelData.paket].metin
                                    : (modelData.surum ? modelData.surum : "") + (modelData.korumali ? (modelData.surum ? " · " : "") + "AngoraOS ile gelir" : "")
                            Dugme { yazi: "Aç"; onTiklandi: Sistem.baslat(modelData.id) }
                            Dugme { yazi: "Kaldır"; tehlike: true; visible: !modelData.korumali && !p.ilerlemeler[modelData.paket]
                                    onTiklandi: { var pk = modelData.paket, ad = modelData.ad
                                        iletisim.soru("“" + ad + "” kaldırılsın mı?", "Paket (" + pk + ") bu bilgisayardan kaldırılır. Belgeleriniz ve ayarlarınız silinmez.", "Kaldır",
                                                      function () { p.debAdlar[pk] = ad; Magaza.paketKaldir(pk) }, { tehlike: true }) } } } }
            }
            Grup {
                visible: p.appimageler.length > 0
                baslik: "AppImage"
                Repeater { model: p.appimageler
                    Satir { required property var modelData; uygSimge: modelData.simge; baslik: modelData.ad
                            aciklama: modelData.boyut ? (modelData.boyut / 1048576).toFixed(0) + " MB" : "Dosya bulunamadı"
                            Dugme { yazi: "Aç"; onTiklandi: Magaza.uygulamaAc(modelData.desktop) }
                            Dugme { yazi: "Kaldır"; tehlike: true; onTiklandi: { var k = modelData.kimlik; iletisim.soru("“" + modelData.ad + "” kaldırılsın mı?", "AppImage dosyası ve Uygulamalar kaydı silinir.", "Kaldır", function () { Magaza.appimageKaldir(k) }, { tehlike: true }) } } } }
            }
            Grup {
                visible: p.webUyglar.length > 0
                baslik: "Web Uygulamaları"
                Repeater { model: p.webUyglar
                    Satir { required property var modelData; uygSimge: modelData.simge; baslik: modelData.ad; aciklama: modelData.adres
                            Dugme { yazi: "Aç"; onTiklandi: Magaza.webAc(modelData.kimlik) }
                            Dugme { yazi: "Kaldır"; tehlike: true; onTiklandi: { var k = modelData.kimlik; iletisim.soru("“" + modelData.ad + "” kaldırılsın mı?", "Bu uygulamadaki oturumunuz ve site verileri de silinir.", "Kaldır", function () { Magaza.webKaldir(k) }, { tehlike: true }) } } } }
            }
            Grup {
                visible: p.winUyglar.length > 0
                baslik: "Windows Programları"
                Repeater { model: p.winUyglar
                    Satir { required property var modelData; uygSimge: modelData.simge || "wine"; baslik: modelData.ad; aciklama: "Proton · " + modelData.onek
                            Dugme { yazi: "Aç"; onTiklandi: Magaza.uygulamaAc(modelData.desktop) }
                            Dugme { yazi: "Kaldır"; tehlike: true; onTiklandi: { var d = modelData.desktop; iletisim.soru("“" + modelData.ad + "” kaldırılsın mı?", "Programın kurulu dosyaları ve ayarları (\"" + modelData.onek + "\" ortamı) da silinir.", "Kaldır", function () { Magaza.windowsKaldir(d, true) }, { tehlike: true }) } } } }
            }
        }
    }

    // ── Güncellemeler ─────────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "guncelleme"
        bosluk: 28
        Column {
            width: parent.width; spacing: 14
            Item { width: parent.width; height: 34
                Baslik { text: "Güncellemeler"; anchors.verticalCenter: parent.verticalCenter }
                Dugme { anchors.right: parent.right; visible: p.guncellemeler.length > 0 && !p.ilerlemeler["*"]; yazi: "Tümünü Güncelle"; birincil: true; onTiklandi: Magaza.tumunuGuncelle() }
                Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; visible: !!p.ilerlemeler["*"]
                       text: p.ilerlemeler["*"] ? (p.ilerlemeler["*"].metin || "Güncelleniyor…") + (p.ilerlemeler["*"].yuzde > 1 ? "  %" + p.ilerlemeler["*"].yuzde : "") : ""
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
            Text { visible: p.guncellemeler.length === 0; text: p.guncelDenetim ? "Güncellemeler denetleniyor…" : "Tüm uygulamalar güncel."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
            Grup { visible: p.guncellemeler.length > 0
                Repeater { model: p.guncellemeler
                    Satir { required property var modelData; uygSimge: modelData.id; baslik: modelData.ad; aciklama: "Yeni sürüm: " + modelData.surum } } }
            Dugme { yazi: "Sistem güncellemeleri…"; onTiklandi: Sistem.ayarlariAc("guncelleme") }
        }
    }

    // ── Uygulama sayfası ──────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "uyg"
        bosluk: 28
        Column {
            width: parent.width; spacing: 20
            Dugme { yazi: "Geri"; simge: Tema.i.geri; onTiklandi: p.sayfa = p.oncekiSayfa }
            Row {
                spacing: 20; width: parent.width
                Image { width: 128; height: 128; sourceSize.width: 256; source: p.secili.id && !bhs.visible ? p.simgeKaynagi(p.secili) : ""; fillMode: Image.PreserveAspectFit
                    HarfSimge { id: bhs; uyg: p.secili; anchors.centerIn: parent; width: 108 } }
                Column { spacing: 6; width: parent.width - 150; anchors.verticalCenter: parent.verticalCenter
                    Text { text: p.secili.ad || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 26; font.weight: Font.Bold; width: parent.width; elide: Text.ElideRight }
                    Text { text: p.secili.ozet || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14; width: parent.width; wrapMode: Text.WordWrap }
                    Item { width: 1; height: 6 }
                    Row { spacing: 10
                        YukleDugmesi { uyg: p.secili }
                        Dugme { readonly property var sis: (Magaza.yukluler, Magaza.sistemUygulamalari, Magaza.sistemKarsiligi(p.secili.id || ""))   // .deb ile kurulu
                                visible: (Magaza.yukluler, Magaza.sistemUygulamalari, Magaza.yukluMu(p.secili.id || "")) && !sis.korumali && !p.ilerlemeler[p.secili.id]; yazi: "Kaldır"; tehlike: true
                                onTiklandi: { var id = p.secili.id; iletisim.soru("“" + p.secili.ad + "” kaldırılsın mı?", p.secili.web ? "Bu uygulamadaki oturumunuz ve kayıtlı site verileri de silinir." : sis.paket ? "Paket (" + sis.paket + ") bu bilgisayardan kaldırılır. Belgeleriniz ve ayarlarınız silinmez." : "Uygulamanın kaydettiğiniz verileri bu bilgisayarda kalır.", "Kaldır", function () { Magaza.kaldir(id) }, { tehlike: true }) } }
                        Text { visible: !!p.ilerlemeler[p.secili.id]; anchors.verticalCenter: parent.verticalCenter
                               text: p.ilerlemeler[p.secili.id] ? (p.ilerlemeler[p.secili.id].metin || "") + (p.ilerlemeler[p.secili.id].yuzde > 1 && p.ilerlemeler[p.secili.id].yuzde < 100 ? "  %" + p.ilerlemeler[p.secili.id].yuzde : "") : ""
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                }
            }
            Row {
                spacing: 30
                Repeater {
                    model: [["GELİŞTİRİCİ", p.secili.gelistirici || "—"], ["SÜRÜM", p.secili.surum || "—"], ["LİSANS", (p.secili.lisans || "—").split(" ")[0]],
                            ["İNDİRME", p.secili.indirme ? p.indirmeYazi(p.secili.indirme) + "/ay" : "—"]]
                    Column { required property var modelData; spacing: 3
                        Text { text: modelData[0]; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10; font.weight: Font.Bold }
                        Text { text: modelData[1]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; width: Math.min(implicitWidth, 200); elide: Text.ElideRight } }
                }
            }
            ListView {
                visible: (p.secili.gorseller || []).length > 0
                width: parent.width; height: 300; orientation: ListView.Horizontal; spacing: 14; clip: true
                model: p.secili.gorseller || []
                delegate: Rectangle { required property var modelData; width: 480; height: 300; radius: 12; color: Tema.yuzey2; clip: true
                    Image { anchors.fill: parent; source: modelData; fillMode: Image.PreserveAspectFit; asynchronous: true } }
            }
            Text { visible: !p.secili.hata; width: parent.width; text: p.secili.aciklama || (p.secili.id && p.secili.lisans === undefined ? "Ayrıntılar yükleniyor…" : ""); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; wrapMode: Text.WordWrap; lineHeight: 1.25 }
            Row { visible: !!p.secili.hata; spacing: 12
                Text { anchors.verticalCenter: parent.verticalCenter; text: "Ayrıntılar alınamadı — İnternet bağlantınızı kontrol edin."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                Dugme { anchors.verticalCenter: parent.verticalCenter; yazi: "Tekrar Dene"; onTiklandi: p.ayrintiYenile() } }
            Text { visible: !!p.secili.site; text: "<a href='" + p.secili.site + "'>Web sitesi</a>"; color: Tema.vurgu; linkColor: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13
                   onLinkActivated: (l) => Sistem.ac(l) }
        }
    }

    // ── Kurulumlar: sıradaki ve süren işler ───────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "kurulum"
        bosluk: 28
        Column {
            width: parent.width; spacing: 14
            Baslik { text: "Kurulumlar" }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                   text: Magaza.kurulumlar.length === 0 ? "Şu an süren ya da sırada bekleyen bir kurulum yok."
                         : "İşler sırayla yapılır: biri bitince sıradaki başlar. Sıradakileri başlamadan iptal edebilirsiniz." }
            Grup {
                visible: Magaza.kurulumlar.length > 0
                Repeater { model: Magaza.kurulumlar
                    Item {
                        required property var modelData
                        width: parent.width; height: 62
                        Image { id: ks; x: 12; anchors.verticalCenter: parent.verticalCenter; width: 36; height: 36; sourceSize.width: 72; sourceSize.height: 72
                                source: modelData.id.indexOf("/") >= 0 || modelData.id === "*" ? "" : Tema.simgeAdresi(modelData.id) }
                        Simge { visible: ks.source == "" || ks.status !== Image.Ready; anchors.centerIn: ks; kod: modelData.id === "*" ? Tema.i.guncelle : Tema.i.uygulama; boyut: 24; color: Tema.vurgu }
                        Column { x: 60; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 60 - iptalD.width - 28; spacing: 5
                            Text { width: parent.width; elide: Text.ElideRight; text: p.isAdi(modelData) + "  ·  " + p.isTuru(modelData.islem)
                                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                            Rectangle { width: parent.width; height: 6; radius: 3; color: Tema.koyu ? "#48484A" : "#D1D1D6"
                                Rectangle { height: parent.height; radius: 3; color: Tema.vurgu
                                            width: modelData.durum === "suruyor" ? parent.width * Math.max(0.03, modelData.yuzde / 100) : 0
                                            Behavior on width { NumberAnimation { duration: 250 } } } }
                            Text { text: modelData.durum === "sirada" ? "Sırada" : (modelData.metin || "Hazırlanıyor…") + (modelData.yuzde > 1 ? "  %" + modelData.yuzde : "")
                                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                        Dugme { id: iptalD; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                visible: modelData.durum === "sirada"; yazi: "İptal"; onTiklandi: Magaza.iptal(modelData.id) }
                    }
                }
            }
        }
    }

    // ── Oyun ve Windows / Web Uygulamaları ────────────────────
    OyunMerkezi { id: oyunSayfa; anchors.fill: parent; visible: p.sayfa === "oyun"; iletisim: iletisim }
    WebUygulamalari { anchors.fill: parent; visible: p.sayfa === "web"; iletisim: iletisim }

    Iletisim { id: iletisim }
}
