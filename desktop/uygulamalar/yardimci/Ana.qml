import QtQuick
import QtQuick.Window
import Angora

// Kurulum Yardımcısı (kurulumdan sonraki ilk açılış, iOS/macOS gibi):
// farklı dil ve yazı tiplerinde "merhaba" → dil → bölge ve klavye → ağ → hesap → görünüm → hazırlanıyor.
// Geçici 'angora-ilk' hesabıyla çalışır; bitince angora-ilk-bitir gerçek hesabı açar ve giriş ekranına döner.
Window {
    id: p
    title: "Kurulum Yardımcısı"
    visible: true
    visibility: Window.FullScreen
    color: "black"

    // Parmak izi okuyucu varsa hesap adımından sonra "Parmak İzi" adımı eklenir (okuyucu yoksa hiç görünmez);
    // ağ donanımı (Wi‑Fi ya da Ethernet) yoksa "Ağ" adımı hiç görünmez. Donanım takılıp çıkarılınca adımlar
    // güncellenir — yalnız o adıma henüz gelinmemişse (açık sayfa kaymaz).
    property bool parmakAdimi: false
    property bool agAdimi: false
    readonly property bool agDonanimi: Sistem.durum.wifiVar === true || Sistem.durum.ethernetVar === true || Sistem.durum.agBagli === true
    onAgDonanimiChanged: if (adim <= adimlar.indexOf("bolge")) agAdimi = agDonanimi
    readonly property var adimlar: ["merhaba", "dil", "bolge"].concat(agAdimi ? ["ag"] : [], ["hesap"], parmakAdimi ? ["parmak"] : [], ["analiz", "gorunum"], secenekVar ? ["secenek"] : [], ["hazir"])
    property string parmakKullanici: ""      // parmak izleri bu hesap adıyla kaydedildi
    Connections { target: Parmak
        function onDurumDegisti() {
            if (Parmak.hazir && p.parmakAdimi !== Parmak.okuyucu && p.adim <= p.adimlar.indexOf("hesap")) p.parmakAdimi = Parmak.okuyucu } }
    property int adim: 0
    readonly property string ad: adimlar[adim]
    property int yon: 1

    // Seçimler
    // Başlangıç: kurulum ekranında seçilen dil ve klavye
    property string dil: Yardimci.sistemDili().dil
    property string dilim: "Europe/Istanbul"
    property string klavye: Yardimci.sistemDili().klavye
    property bool otoGiris: false
    property string hata: ""
    property bool bitiyor: false
    // Son öneriler (yalnız gerekiyorsa ayrı adım): 4 GB ve altı RAM'de hafif kip, Windows diski varsa Windows'tan Taşı
    readonly property var secenekBilgi: Yardimci.secenekler()
    readonly property bool secenekVar: secenekBilgi.hafif === true || secenekBilgi.windows === true
    property bool hafifKip: secenekBilgi.hafif === true
    property bool windowsTasi: secenekBilgi.windows === true
    property int analiz: -1          // Analiz ve İyileştirmeler: -1 seçilmedi, 1 Paylaş, 0 Paylaşma (varsayılan: hiçbir şey paylaşılmaz)

    readonly property var diller: [
        { ad: "Türkçe", alt: "Türkiye", deger: "tr_TR.UTF-8" }, { ad: "English", alt: "United States", deger: "en_US.UTF-8" },
        { ad: "English", alt: "United Kingdom", deger: "en_GB.UTF-8" }, { ad: "Deutsch", alt: "Deutschland", deger: "de_DE.UTF-8" },
        { ad: "Français", alt: "France", deger: "fr_FR.UTF-8" }, { ad: "Español", alt: "España", deger: "es_ES.UTF-8" },
        { ad: "Italiano", alt: "Italia", deger: "it_IT.UTF-8" }, { ad: "Nederlands", alt: "Nederland", deger: "nl_NL.UTF-8" },
        { ad: "Polski", alt: "Polska", deger: "pl_PL.UTF-8" }, { ad: "Русский", alt: "Россия", deger: "ru_RU.UTF-8" },
        { ad: "Azərbaycan", alt: "Azərbaycan", deger: "az_AZ.UTF-8" }, { ad: "العربية", alt: "السعودية", deger: "ar_SA.UTF-8" }]
    readonly property var duzenler: [{ ad: "Türkçe Q", deger: "tr" }, { ad: "Türkçe F", deger: "tr(f)" }, { ad: "İngilizce (ABD)", deger: "us" },
                                     { ad: "İngilizce (İngiltere)", deger: "gb" }, { ad: "Almanca", deger: "de" }, { ad: "Fransızca", deger: "fr" },
                                     { ad: "İspanyolca", deger: "es" }, { ad: "İtalyanca", deger: "it" }, { ad: "Rusça", deger: "ru" },
                                     { ad: "Azerbaycanca", deger: "az" }, { ad: "Arapça", deger: "ara" }]
    readonly property var dilimler: Sistem.saatDilimleri()
    readonly property var renkler: ["#0A84FF", "#BF5AF2", "#FF375F", "#FF453A", "#FF9F0A", "#FFD60A", "#30D158", "#8E8E93"]

    function hesapAdi(t) {
        return t.toLocaleLowerCase("tr").replace(/ı/g, "i").replace(/ğ/g, "g").replace(/ü/g, "u").replace(/ş/g, "s")
                .replace(/ö/g, "o").replace(/ç/g, "c").split(" ")[0].replace(/[^a-z0-9]/g, "")
    }
    readonly property string hesapHatasi: {
        if (kullanici.text !== "" && !/^[a-z_][a-z0-9_-]{0,30}$/.test(kullanici.text)) return "Hesap adı küçük harf ve rakamlardan oluşmalı."
        if (kullanici.text !== "" && Yardimci.hesapVar(kullanici.text)) return "Bu hesap adı sistemde ayrılmış."
        if (parola2.text !== "" && parola1.text !== parola2.text) return "Parolalar eşleşmiyor."
        return ""
    }
    readonly property bool devamEdebilir: {
        if (ad === "hesap") return tamAd.text.trim() !== "" && kullanici.text !== "" && parola1.text.length >= 4 && parola1.text === parola2.text
                                   && makine.text !== "" && hesapHatasi === ""
        if (ad === "parmak") return !Parmak.kayitta
        if (ad === "analiz") return analiz >= 0
        return ad !== "hazir"
    }
    function ileri() {
        if (!devamEdebilir) return
        yon = 1
        if (adimlar[adim + 1] === "hazir") { adim++; bitir(); return }
        if (ad === "hesap" && parmakAdimi) {
            // Hesap adı parmak izleri kaydedildikten sonra değiştiyse eski adla kaydedilenler silinir
            if (parmakKullanici !== "" && parmakKullanici !== kullanici.text && Parmak.parmaklar.length > 0) Parmak.sil("hepsi")
            Parmak.hedefAyarla(kullanici.text)
            if (parmakKullanici !== kullanici.text) parmakSayfasi.sifirla()
            parmakKullanici = kullanici.text
        }
        adim++
        if (ad === "ag") agSayfasi.tara()
        if (ad === "hesap") tamAd.forceActiveFocus()
    }
    function geri() { if (adim > 1 && !bitiyor) { if (Parmak.kayitta) Parmak.kayitIptal(); yon = -1; adim-- } }
    function bitir() {
        hata = ""; bitiyor = true
        Yardimci.bitir({ kullanici: kullanici.text, tamAd: tamAd.text.trim(), parola: parola1.text, makine: makine.text,
                         saatDilimi: dilim, klavye: klavye, dil: dil, otomatikGiris: otoGiris,
                         koyu: Tema.koyu, vurgu: String(Tema.vurgu),
                         parmakIzi: parmakAdimi && parmakKullanici === kullanici.text && Parmak.parmaklar.length > 0,
                         analiz: analiz === 1,
                         hafifKip: secenekBilgi.hafif === true && hafifKip,
                         windowsTasi: secenekBilgi.windows === true && windowsTasi })
    }
    // Geliştirici: "--adim hesap" ile doğrudan bir adımdan başla
    Component.onCompleted: { var i = Uyg.argumanlar.indexOf("--adim"); if (i >= 0) adim = Math.max(0, adimlar.indexOf(Uyg.argumanlar[i + 1])) }
    Connections { target: Yardimci
        function onBitti(ok, m) { if (!ok) { p.bitiyor = false; p.hata = m || "Hesap oluşturulamadı." } } }

    // ═══ 1) Merhaba ═══════════════════════════════════════════
    Item {
        id: merhaba
        anchors.fill: parent
        visible: opacity > 0
        opacity: p.ad === "merhaba" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.InOutQuad } }
        focus: p.ad === "merhaba"
        Keys.onPressed: (e) => { if (ipucu.opacity > 0.5) p.ileri() }

        // Yavaşça dolaşan renkli ışıklar (Canvas ışınsal degrade: efekt motoru olmadan da çalışır)
        Repeater {
            model: [["#0A84FF", 0.25, 0.35, 0], ["#BF5AF2", 0.72, 0.3, 2], ["#FF375F", 0.55, 0.78, 4], ["#30D158", 0.18, 0.82, 6]]
            Canvas {
                required property var modelData
                property real t: 0
                width: Math.max(p.width, p.height) * 0.75; height: width; opacity: 0.38
                x: p.width * modelData[1] - width / 2 + Math.sin(t + modelData[3]) * p.width * 0.07
                y: p.height * modelData[2] - height / 2 + Math.cos(t * 0.8 + modelData[3]) * p.height * 0.07
                NumberAnimation on t { from: 0; to: Math.PI * 2; duration: 26000; loops: Animation.Infinite; running: merhaba.visible }
                onPaint: { var c = getContext("2d"); c.reset(); var r = width / 2
                           var g = c.createRadialGradient(r, r, 0, r, r, r); g.addColorStop(0, modelData[0]); g.addColorStop(1, "transparent")
                           c.fillStyle = g; c.fillRect(0, 0, width, height) }
                onWidthChanged: requestPaint()
            }
        }

        // Kelime: el yazısı gibi soldan sağa açılır, durur, söner
        readonly property var kelimeler: [["merhaba", "Dancing Script"], ["hello", "Kaushan Script"], ["bonjour", "Lobster Two"],
                                          ["hola", "Kristi"], ["こんにちは", "Yusei Magic"], ["привет", "EB Garamond"], ["مرحبا", "Amiri"],
                                          ["hallo", "Comfortaa"], ["你好", "Noto Serif CJK SC"], ["ciao", "Dancing Script"],
                                          ["안녕하세요", "Noto Sans CJK KR"], ["olá", "Quicksand"], ["salam", "Kaushan Script"], ["γεια σου", "EB Garamond"]]
        property int sira: 0
        Item {
            id: perde
            anchors.centerIn: parent; anchors.verticalCenterOffset: -30
            width: kelime.implicitWidth + 40; height: kelime.implicitHeight
            property real acik: 0
            // Harfler kalemle yazılıyormuş gibi soldan sağa açılır; kenarda yumuşak geçiş için ikinci, soluk kopya biraz önde
            Item { width: parent.width * Math.min(1, perde.acik * 1.06); height: parent.height; clip: true; opacity: 0.35
                   Text { x: 20; text: kelime.text; font: kelime.font; color: "white" } }
            Item {
                width: parent.width * perde.acik; height: parent.height; clip: true
                Text {
                    id: kelime
                    x: 20
                    text: merhaba.kelimeler[merhaba.sira][0]
                    font.family: merhaba.kelimeler[merhaba.sira][1]
                    font.pixelSize: Math.min(p.width / 7, 150)
                    color: "white"
                }
            }
            transform: Scale { origin.x: perde.width / 2; origin.y: perde.height / 2; xScale: 0.95 + 0.05 * perde.acik; yScale: xScale }
        }
        SequentialAnimation {
            running: merhaba.visible; loops: Animation.Infinite
            ScriptAction { script: perde.opacity = 1 }
            NumberAnimation { target: perde; property: "acik"; from: 0; to: 1; duration: 1500; easing.type: Easing.InOutSine }
            PauseAnimation { duration: 1300 }
            NumberAnimation { target: perde; property: "opacity"; to: 0; duration: 450 }
            ScriptAction { script: { perde.acik = 0; merhaba.sira = (merhaba.sira + 1) % merhaba.kelimeler.length } }
        }

        Column {
            id: ipucu
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 70
            spacing: 14; opacity: 0
            OpacityAnimator on opacity { from: 0; to: 1; duration: 1200; running: merhaba.visible }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 54; height: 54; radius: 27; color: om.containsMouse ? "#40FFFFFF" : "#26FFFFFF"; border.color: "#50FFFFFF"
                // Klavye ve Sesli Anlatım: açılışta odak burada; Enter ya da Boşluk başlatır
                focus: merhaba.visible; activeFocusOnTab: true
                Accessible.role: Accessible.Button; Accessible.name: "Başla"; Accessible.description: "Kurulum Yardımcısı'nı başlatın"
                Accessible.onPressAction: p.ileri()
                Keys.onReturnPressed: p.ileri(); Keys.onEnterPressed: p.ileri(); Keys.onSpacePressed: p.ileri()
                OdakHalkasi { }
                Simge { anchors.centerIn: parent; kod: Tema.i.ileri; boyut: 26; color: "white" }
                MouseArea { id: om; anchors.fill: parent; hoverEnabled: true; onClicked: p.ileri() }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Başlamak için tıklayın"; color: "#B0FFFFFF"; font.family: Tema.yazi; font.pixelSize: 13 }
        }
        Image { anchors.horizontalCenter: parent.horizontalCenter; y: 40; width: 34; height: 34; sourceSize.width: 68; opacity: 0.7
                source: Sistem.kaynak("angora-simge.svg") }
    }

    // ═══ 2…) Adımlar ══════════════════════════════════════════
    Rectangle {
        anchors.fill: parent
        color: Tema.zemin
        visible: opacity > 0
        opacity: p.ad !== "merhaba" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.InOutQuad } }
        Behavior on color { ColorAnimation { duration: 300 } }

        // İlerleme noktaları
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; y: 34; spacing: 8
            visible: p.ad !== "hazir"
            Repeater { model: p.adimlar.length - 2
                Rectangle { required property int index; width: index + 1 === p.adim ? 22 : 7; height: 7; radius: 3.5
                            color: index + 1 <= p.adim ? Tema.vurgu : Tema.cizgi; Behavior on width { NumberAnimation { duration: 250 } } } }
        }

        Item {
            id: sahne
            anchors.horizontalCenter: parent.horizontalCenter
            y: 90; width: Math.min(620, parent.width - 80); height: parent.height - 190

            // Her adım: simge, başlık, açıklama, içerik
            component Sayfa: Item {
                id: s
                property string kim
                property int simgeKod: 0
                property bool profil: false      // hesap adımı: simge yerine yazılan addan baş harfli hesap resmi
                property string profilAd: ""
                property string baslik
                property string aciklama
                default property alias icerik: yer.data
                readonly property bool etkin: p.ad === kim
                anchors.fill: parent
                visible: opacity > 0
                opacity: etkin ? 1 : 0
                x: etkin ? 0 : (p.adimlar.indexOf(kim) < p.adim ? -60 : 60)
                Behavior on opacity { NumberAnimation { duration: 320 } }
                Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                Rectangle {
                    id: rozet; anchors.horizontalCenter: parent.horizontalCenter
                    width: 64; height: 64; radius: 18; color: s.profil ? "transparent" : Tema.vurgu
                    Simge { anchors.centerIn: parent; visible: !s.profil; kod: s.simgeKod; boyut: 36; color: "white" }
                    ProfilResmi { anchors.centerIn: parent; visible: s.profil; boyut: 64; ad: s.profilAd; yazi: Tema.yazi
                                  halkaRengi: Tema.koyu ? "#26FFFFFF" : "#1A000000" }
                }
                Text { id: bt; anchors.horizontalCenter: parent.horizontalCenter; anchors.top: rozet.bottom; anchors.topMargin: 18
                       text: s.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 30; font.weight: Font.Bold }
                Text { id: at; anchors.horizontalCenter: parent.horizontalCenter; anchors.top: bt.bottom; anchors.topMargin: 8
                       width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                       text: s.aciklama; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14; visible: text !== "" }
                Item { id: yer; anchors.top: at.bottom; anchors.topMargin: 26; width: parent.width; anchors.bottom: parent.bottom }
            }

            // Dil
            Sayfa {
                kim: "dil"; simgeKod: Tema.i.dil || 0xF05CA; baslik: "Dilinizi seçin"
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter; width: 420; height: Math.min(parent.height, dilListe.contentHeight + 12)
                    radius: 12; color: Tema.yuzey; border.color: Tema.cizgi; clip: true
                    ListView {
                        id: dilListe; anchors.fill: parent; anchors.margins: 6; model: p.diller; boundsBehavior: Flickable.StopAtBounds
                        delegate: Rectangle {
                            required property var modelData
                            width: dilListe.width; height: 44; radius: 8
                            color: p.dil === modelData.deger ? Tema.vurgu : dla.containsMouse ? Tema.uzerinde : "transparent"
                            Text { x: 14; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad; font.family: Tema.yazi; font.pixelSize: 15
                                   color: p.dil === modelData.deger ? "white" : Tema.metin }
                            Text { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; text: modelData.alt
                                   font.family: Tema.yazi; font.pixelSize: 12; color: p.dil === modelData.deger ? "#D0FFFFFF" : Tema.metin3 }
                            MouseArea { id: dla; anchors.fill: parent; hoverEnabled: true; onClicked: p.dil = modelData.deger; onDoubleClicked: p.ileri() }
                        }
                    }
                }
            }

            // Bölge ve klavye
            Sayfa {
                kim: "bolge"; simgeKod: Tema.i.saat; baslik: "Bölge ve klavye"; aciklama: "Saat ve tarih bu bölgeye göre gösterilir."
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; width: 480; spacing: 18
                    Grup {
                        width: parent.width
                        Satir { simge: Tema.i.saat; baslik: "Saat dilimi"
                                Secici { width: 250; secenekler: p.dilimler; currentIndex: Math.max(0, p.dilimler.indexOf(p.dilim)); onActivated: (i) => p.dilim = p.dilimler[i] } }
                        Satir { simge: Tema.i.klavye; baslik: "Klavye düzeni"; cizgi: false
                                Secici { width: 250; secenekler: p.duzenler; currentIndex: 0
                                         onActivated: (i) => { p.klavye = p.duzenler[i].deger; Yardimci.klavyeUygula(p.klavye) } } }
                    }
                    Alan { width: parent.width; placeholderText: "Klavyenizi burada deneyin: ğüşiöç ĞÜŞİÖÇ" }
                }
            }

            // Ağ
            Sayfa {
                id: agSayfasi
                kim: "ag"; simgeKod: Sistem.durum.wifiVar ? Tema.i.wifi : Tema.i.ethernet; baslik: "Ağa bağlanın"
                aciklama: Sistem.durum.wifiVar ? "Güncellemeler ve Mağaza için internet gerekir. İsterseniz bu adımı atlayabilirsiniz."
                          : Sistem.durum.ethernet ? "Kablolu ağ ile internete bağlısınız."
                          : "İnternete bağlanmak için Ethernet kablosunu takın. İsterseniz bu adımı atlayabilirsiniz."
                property var aglar: []
                property bool taraniyor: false
                function tara() { if (Sistem.durum.wifiVar) { taraniyor = true; Sistem.wifiTara() } }
                Connections { target: Sistem
                    function onWifiListesi(l) { agSayfasi.aglar = l; agSayfasi.taraniyor = false }
                    function onIslemBitti(t, b, m) { if (t === "wifi") { if (!b) iletisim.bilgi("Bağlanılamadı", m); agSayfasi.tara() } } }
                Timer { interval: 12000; running: agSayfasi.etkin; repeat: true; onTriggered: agSayfasi.tara() }
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; width: 440; spacing: 14
                    Rectangle {
                        visible: Sistem.durum.ethernetVar === true || Sistem.durum.ethernet === true; width: parent.width; height: 52; radius: 12; color: Tema.yuzey; border.color: Tema.cizgi
                        Simge { x: 16; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.ethernet; boyut: 22; color: Tema.vurgu }
                        Text { x: 50; anchors.verticalCenter: parent.verticalCenter; text: "Ethernet"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15 }
                        Text { anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; text: Sistem.durum.ethernet ? "Bağlı" : "Kablo takılı değil"; color: Sistem.durum.ethernet ? Tema.yesil : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 13 }
                    }
                    Rectangle {
                        visible: Sistem.durum.wifiVar; width: parent.width; height: Math.min(300, agListe.contentHeight + 12); radius: 12; color: Tema.yuzey; border.color: Tema.cizgi; clip: true
                        ListView {
                            id: agListe; anchors.fill: parent; anchors.margins: 6; model: agSayfasi.aglar; boundsBehavior: Flickable.StopAtBounds
                            delegate: Rectangle {
                                required property var modelData
                                width: agListe.width; height: 42; radius: 8; color: aga.containsMouse ? Tema.uzerinde : "transparent"
                                Simge { x: 12; anchors.verticalCenter: parent.verticalCenter; boyut: 18; color: Tema.metin
                                        kod: modelData.guc > 66 ? Tema.i.wifi : modelData.guc > 33 ? Tema.i.wifi2 : Tema.i.wifi1 }
                                Text { x: 42; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14 }
                                Row { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                                    Text { visible: modelData.bagli; text: "Bağlı"; color: Tema.yesil; font.family: Tema.yazi; font.pixelSize: 12 }
                                    Simge { visible: modelData.kilitli; kod: Tema.i.kilit; boyut: 14; color: Tema.metin2 } }
                                MouseArea { id: aga; anchors.fill: parent; hoverEnabled: true; enabled: !modelData.bagli
                                    onClicked: { var ad = modelData.ad
                                        if (modelData.kilitli) iletisim.soru("“" + ad + "” için parolayı girin", "", "Katıl", function (s) { Sistem.wifiBaglan(ad, s) }, { alan: true, parola: true })
                                        else Sistem.wifiBaglan(ad, "") } }
                            }
                        }
                    }
                    Text { visible: Sistem.durum.wifiVar && agSayfasi.aglar.length === 0; anchors.horizontalCenter: parent.horizontalCenter
                           text: agSayfasi.taraniyor ? "Ağlar aranıyor…" : "Yakınlarda ağ bulunamadı"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 13 }
                }
            }

            // Hesap
            Sayfa {
                kim: "hesap"; simgeKod: Tema.i.kullanici; baslik: "Hesabınızı oluşturun"
                profil: true; profilAd: tamAd.text
                aciklama: "Bu hesap bilgisayarın yöneticisi olur: uygulama yükleyebilir ve ayarları değiştirebilir."
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; width: 480; spacing: 10
                    Grup {
                        width: parent.width
                        Satir { baslik: "Ad Soyad"
                                Alan { id: tamAd; width: 250; placeholderText: "Adınız ve soyadınız"; KeyNavigation.tab: kullanici
                                       onTextChanged: { if (!kullanici.elle) kullanici.text = p.hesapAdi(text); if (!makine.elle) makine.text = (p.hesapAdi(text) || "angora") + "-pc" } } }
                        Satir { baslik: "Hesap adı"; aciklama: "Ev klasörünüzün adı"
                                Alan { id: kullanici; property bool elle: false; width: 250; onTextEdited: elle = true; KeyNavigation.tab: parola1 } }
                        Satir { baslik: "Parola"; Alan { id: parola1; width: 250; echoMode: TextInput.Password; KeyNavigation.tab: parola2 } }
                        Satir { baslik: "Parolayı doğrula"
                                Alan { id: parola2; width: 250; echoMode: TextInput.Password; KeyNavigation.tab: makine; onAccepted: p.ileri() } }
                        Satir { baslik: "Bilgisayar adı"
                                Alan { id: makine; property bool elle: false; width: 250; onTextEdited: elle = true
                                       validator: RegularExpressionValidator { regularExpression: /[a-zA-Z0-9-]{1,63}/ } } }
                        Satir { baslik: "Otomatik oturum aç"; aciklama: "Açılışta parola sormaz"; cizgi: false
                                Anahtar { acik: p.otoGiris; onDegisti: (x) => p.otoGiris = x } }
                    }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: p.hesapHatasi; visible: text !== ""; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
                }
            }

            // Parmak İzi (yalnız okuyucu varsa; macOS Touch ID kurulumu gibi)
            Sayfa {
                id: parmakSayfasi
                kim: "parmak"; simgeKod: Tema.i.parmakIzi; baslik: "Parmak İzi"
                aciklama: "Parmak izinizle bilgisayarın kilidini açabilir ve yönetici işlemlerini onaylayabilirsiniz. Şifreniz her zaman yedek olarak kalır."
                property int gecen: 0
                property bool tamam: false
                property bool hataVar: false
                property string yonerge: ""
                property string alt: ""
                readonly property int sayi: Parmak.parmaklar.length
                function sifirla() { gecen = 0; tamam = false; hataVar = false; yonerge = ""; alt = "" }
                function basla() {
                    if (Parmak.bosParmaklar.length === 0) return
                    sifirla()
                    yonerge = "Okuyucu hazırlanıyor…"
                    Parmak.kaydet(Parmak.bosParmaklar[0].kimlik)
                }
                Connections { target: Parmak
                    function onKayitBasladi(m) {
                        parmakSayfasi.yonerge = m
                        parmakSayfasi.alt = Parmak.kayitIpucu
                    }
                    function onKayitOlayi(o) {
                        parmakSayfasi.gecen = o.gecen
                        if (o.bitti) return
                        parmakSayfasi.yonerge = o.ileti
                        if (o.sonuc === "enroll-stage-passed") parmakIzi.dokundu(); else parmakIzi.salla()
                    }
                    function onKayitBitti(ok, m) {
                        if (ok) {
                            parmakSayfasi.tamam = true; parmakSayfasi.yonerge = "Parmak izi eklendi"
                            parmakSayfasi.alt = parmakSayfasi.sayi > 1 ? parmakSayfasi.sayi + " parmak izi kayıtlı. Kilidi açarken ve yönetici işlemlerinde kullanabilirsiniz."
                                                                       : "Kilidi açarken ve yönetici işlemlerinde parmağınızı kullanabilirsiniz."
                        } else if (m) {
                            parmakSayfasi.hataVar = true; parmakSayfasi.yonerge = "Parmak izi eklenemedi"; parmakSayfasi.alt = m
                            parmakIzi.salla()
                        } else parmakSayfasi.sifirla()
                    }
                }
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; width: 460; spacing: 14
                    ParmakIzi {
                        id: parmakIzi
                        anchors.horizontalCenter: parent.horizontalCenter
                        boyut: 170
                        ilerleme: Parmak.asamaSayisi > 0 ? Math.min(1, parmakSayfasi.gecen / Parmak.asamaSayisi) : 0
                        belirsiz: Parmak.kayitta && Parmak.asamaSayisi <= 0
                        bekliyor: Parmak.kayitta
                        tamam: parmakSayfasi.tamam
                    }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                           text: parmakSayfasi.yonerge || (parmakSayfasi.sayi > 0 ? "Parmak izi eklendi" : "Parmağınızı okuyucuya koymaya hazır olduğunuzda başlayın")
                           color: parmakSayfasi.hataVar ? Tema.kirmizi : Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                           visible: text !== ""; text: parmakSayfasi.alt; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
                        Dugme { visible: !Parmak.kayitta && parmakSayfasi.sayi === 0; birincil: true; simge: Tema.i.parmakIzi
                                yazi: parmakSayfasi.hataVar ? "Yeniden Dene" : "Parmak İzi Ekle"; onTiklandi: parmakSayfasi.basla() }
                        Dugme { visible: !Parmak.kayitta && parmakSayfasi.sayi > 0 && parmakSayfasi.sayi < Parmak.enCok
                                yazi: parmakSayfasi.hataVar ? "Yeniden Dene" : "Başka Parmak Ekle"; onTiklandi: parmakSayfasi.basla() }
                        Dugme { visible: Parmak.kayitta; yazi: "Vazgeç"; onTiklandi: Parmak.kayitIptal() }
                    }
                }
            }

            // Analiz ve İyileştirmeler (macOS ilk açılışı gibi): ne paylaşılır / ne paylaşılmaz, eşit ağırlıkta iki seçenek.
            // Kabul edilmezse hiçbir şey toplanmaz ve gönderilmez (hizmet hiç başlamaz).
            Sayfa {
                kim: "analiz"; simgeKod: 0xF0128; baslik: "Analiz ve İyileştirmeler"
                aciklama: "AngoraOS'u daha iyi yapmamıza yardım etmek ister misiniz? Bir uygulama çöktüğünde ya da açılamadığında "
                          + "kısa, anonim bir rapor gönderilir. Bu seçimi istediğiniz an Sistem Ayarları → Gizlilik ve Güvenlik'ten değiştirebilirsiniz."
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; width: 520; spacing: 16
                    Row {
                        width: parent.width; spacing: 12
                        Repeater {
                            model: [{ b: "Paylaşılanlar", r: Tema.yesil, k: Tema.i.tik,
                                      l: ["Çöken AngoraOS uygulamaları ve sistem hizmetleri: hatanın yeri", "Açılamayan uygulamanın adı ve sürümü",
                                          "Ekran kartı, Wi‑Fi ve ses yongasının modeli ve çalışıp çalışmadığı", "AngoraOS sürümü ve dil"] },
                                    { b: "Asla paylaşılmayanlar", r: Tema.kirmizi, k: Tema.i.kapat,
                                      l: ["Adınız, hesap adınız, bilgisayarınızın adı", "Dosyalarınız ve dosya adlarınız",
                                          "IP adresiniz ve konumunuz", "Bilgisayarı tanıtan bir kimlik (yalnız rastgele, sıfırlanabilir bir sayı)"] }]
                            Rectangle {
                                id: kart
                                required property var modelData
                                width: (parent.width - 12) / 2; height: kol.implicitHeight + 28; radius: 12
                                color: Tema.yuzey; border.color: Tema.cizgi
                                Column {
                                    id: kol; x: 14; y: 14; width: parent.width - 28; spacing: 8
                                    Text { text: modelData.b; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                                    Repeater { model: modelData.l
                                        Row { required property string modelData; spacing: 8; width: kol.width
                                            Simge { kod: kart.modelData.k; boyut: 14; color: kart.modelData.r; y: 1 }
                                            Text { width: parent.width - 22; text: modelData; wrapMode: Text.WordWrap; color: Tema.metin2
                                                   font.family: Tema.yazi; font.pixelSize: 12 } } }
                                }
                            }
                        }
                    }
                    // Eşit ağırlıkta iki seçenek: ikisi de aynı görünümde, ikisi de bir tık
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter; spacing: 14
                        Repeater {
                            model: [{ y: "Paylaşma", d: 0 }, { y: "Paylaş", d: 1 }]
                            Rectangle {
                                required property var modelData
                                readonly property bool sec: p.analiz === modelData.d
                                width: 200; height: 44; radius: 10
                                color: sec ? Tema.vurgu : (sa.containsMouse ? Tema.uzerinde : Tema.yuzey)
                                border.width: sec ? 0 : 1; border.color: Tema.cizgi
                                activeFocusOnTab: true
                                Accessible.role: Accessible.Button; Accessible.name: modelData.y
                                Keys.onReturnPressed: { p.analiz = modelData.d; p.ileri() }
                                Keys.onSpacePressed: { p.analiz = modelData.d; p.ileri() }
                                Text { anchors.centerIn: parent; text: modelData.y; color: parent.sec ? "white" : Tema.metin
                                       font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                                MouseArea { id: sa; anchors.fill: parent; hoverEnabled: true; onClicked: { p.analiz = modelData.d; p.ileri() } }
                            }
                        }
                    }
                }
            }

            // Görünüm
            Sayfa {
                kim: "gorunum"; simgeKod: Tema.i.gunes; baslik: "Görünümünüzü seçin"; aciklama: "Bunu daha sonra Sistem Ayarları'ndan değiştirebilirsiniz."
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 28
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter; spacing: 28
                        Repeater { model: [["Açık", false], ["Koyu", true]]
                            Column { required property var modelData; spacing: 10
                                Rectangle {
                                    readonly property bool sec: Tema.koyu === modelData[1]
                                    width: 200; height: 128; radius: 14; color: modelData[1] ? "#1E1E20" : "#F5F5F7"
                                    border.width: sec ? 3 : 1; border.color: sec ? Tema.vurgu : Tema.cizgi
                                    Rectangle { x: 14; y: 14; width: 172; height: 18; radius: 5; color: modelData[1] ? "#2B2B2E" : "#FFFFFF" }
                                    Rectangle { x: 14; y: 42; width: 100; height: 72; radius: 7; color: modelData[1] ? "#2B2B2E" : "#FFFFFF"
                                        Rectangle { x: 10; y: 12; width: 60; height: 8; radius: 4; color: Tema.vurgu } }
                                    Rectangle { x: 124; y: 42; width: 62; height: 72; radius: 7; color: modelData[1] ? "#333336" : "#E8E8EB" }
                                    MouseArea { anchors.fill: parent; onClicked: Sistem.ayarla("koyu", modelData[1]) }
                                }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[0]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14
                                       font.weight: Tema.koyu === modelData[1] ? Font.Bold : Font.Normal }
                            }
                        }
                    }
                    Column {
                        anchors.horizontalCenter: parent.horizontalCenter; spacing: 12
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Vurgu rengi"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                        Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: 14
                            Repeater { model: p.renkler
                                Rectangle { required property var modelData
                                    width: 26; height: 26; radius: 13; color: modelData
                                    border.width: Tema.vurgu == modelData ? 3 : 0; border.color: Tema.metin
                                    MouseArea { anchors.fill: parent; onClicked: Sistem.ayarla("vurgu", modelData) } } } }
                    }
                }
            }

            // Son öneriler: hafif kip (az bellek) ve Windows'tan Taşı (Windows diski bulunduysa)
            Sayfa {
                kim: "secenek"; simgeKod: Tema.i.tik; baslik: "Neredeyse hazır"
                aciklama: "Bu bilgisayara göre iki öneri. İkisini de daha sonra değiştirebilirsiniz."
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; width: 520; spacing: 16
                    Grup {
                        Satir {
                            visible: p.secenekBilgi.hafif === true
                            simge: Tema.i.enerji; simgeRenk: Tema.yesil
                            baslik: "Hafif kip"
                            aciklama: "Bu bilgisayarda " + String(Math.round(p.secenekBilgi.ram / 102.4) / 10).replace(".", ",") + " GB bellek var. "
                                      + "Saydamlık ve canlandırmalar sadeleşir, bellek sıkıştırma artar; masaüstü daha akıcı olur. "
                                      + "Sistem Ayarları'nda Pil (ya da Güç) bölümünden kapatılabilir."
                            cizgi: p.secenekBilgi.windows === true
                            Anahtar { acik: p.hafifKip; onDegisti: (x) => p.hafifKip = x }
                        }
                        Satir {
                            visible: p.secenekBilgi.windows === true
                            simge: Tema.i.indir
                            baslik: "Windows'tan taşı"
                            aciklama: "Bu bilgisayarda Windows bulundu. Masaüstüne geçince belgelerinizi, fotoğraflarınızı ve yer imlerinizi getirmeyi önerelim. Windows'a dokunulmaz."
                            cizgi: false
                            Anahtar { acik: p.windowsTasi; onDegisti: (x) => p.windowsTasi = x }
                        }
                    }
                }
            }

            // Hazırlanıyor
            Item {
                anchors.fill: parent
                visible: opacity > 0; opacity: p.ad === "hazir" ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 400 } }
                Column {
                    anchors.centerIn: parent; anchors.verticalCenterOffset: -40; spacing: 18
                    Image { anchors.horizontalCenter: parent.horizontalCenter; width: 96; height: 96; sourceSize.width: 192; source: Sistem.kaynak("angora-simge.svg")
                            SequentialAnimation on opacity { running: p.bitiyor; loops: Animation.Infinite
                                NumberAnimation { to: 0.55; duration: 1000; easing.type: Easing.InOutSine } NumberAnimation { to: 1; duration: 1000; easing.type: Easing.InOutSine } } }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: p.hata ? "Bir sorun oluştu" : "Hoş geldiniz, " + (tamAd.text.split(" ")[0] || "")
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 30; font.weight: Font.Bold }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; width: 460; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                           text: p.hata ? p.hata : "AngoraOS sizin için hazırlanıyor…"; color: p.hata ? Tema.kirmizi : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
                    Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: 10; visible: !!p.hata
                        Dugme { yazi: "Geri"; onTiklandi: { p.hata = ""; p.yon = -1; p.adim = p.adimlar.indexOf("hesap") } }
                        Dugme { birincil: true; yazi: "Yeniden Dene"; onTiklandi: p.bitir() } }
                }
            }
        }

        // Alt düğmeler
        Item {
            anchors.bottom: parent.bottom; anchors.bottomMargin: 40
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(620, parent.width - 80); height: 36
            visible: p.ad !== "hazir"
            Dugme { anchors.left: parent.left; visible: p.adim > 1; yazi: "Geri"; onTiklandi: p.geri() }
            Dugme { anchors.right: parent.right; visible: p.ad !== "analiz"; birincil: true; etkin: p.devamEdebilir; yazi: (p.ad === "ag" && !Sistem.durum.ethernet && !Sistem.durum.wifiAg) || (p.ad === "parmak" && Parmak.parmaklar.length === 0) ? "Şimdi Değil" : "Devam"
                    onTiklandi: p.ileri() }
        }
        Keys.onReturnPressed: p.ileri()
    }

    // Erişilebilirlik: her adımda sağ üstte (kurulumda açılanlar burada da açık gelir: /etc/angora/erisim.json)
    ErisimDugmesi { z: 50; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 22; panelEbeveyni: p.contentItem }
    Iletisim { id: iletisim }
}
