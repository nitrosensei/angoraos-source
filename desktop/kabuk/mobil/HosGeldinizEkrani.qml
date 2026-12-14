import QtQuick
import QtQuick.Window
import QtQuick.Effects
import org.kde.layershell as LS
import Angora

// Hoş Geldiniz (iPadOS kurulumu gibi, yatay ve dikey): çok dilde "merhaba" → dil → bölge → Wi‑Fi → ad ve hesap
// resmi → kilit kodu → Yüz Tanıma (ön kamera kullanılabiliyorsa ve kod varsa) → görünüm → duvar kâğıdı → Başlayalım.
// Her adım gerçek ayarı hemen ya da "Devam"da uygular; atlanabilen adımlarda "Şimdi Değil" vardır.
Window {
    id: w
    color: "transparent"
    title: "Angora Hoş Geldiniz"
    // Ekran kilitlenirse (güç düğmesi) yardımcı gizlenir; kilit açılınca kaldığı yerden sürer
    visible: !kabuk.kilitli
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityOnDemand
    LS.Window.scope: "angora-hosgeldiniz"
    signal kapandi

    readonly property bool yatay: width > height
    readonly property real icEn: Math.min(width - 48, 600)
    readonly property bool yuzAdimi: typeof Yuz !== "undefined" && Yuz.destekleniyor && Mobil.kodVar
    readonly property var adimlar: ["merhaba", "dil", "bolge"].concat(Sistem.durum.wifiVar ? ["wifi"] : [], ["hesap", "kod"],
                                   yuzAdimi ? ["yuz"] : [], ["gorunum", "duvar", "hazir"])
    property int adim: 0
    readonly property string ad: adimlar[Math.min(adim, adimlar.length - 1)]
    property int yon: 1

    // Seçimler
    property string dil: Karsilama.dil() || "tr_TR.UTF-8"
    readonly property string ilkDil: dil
    property string dilim: Sistem.saatDilimi()
    property string avatar: Karsilama.avatar()
    readonly property string ilkAvatar: avatar
    readonly property string angoraAvatar: "file:///usr/share/angora/angora-avatar.png"

    function ileri() {
        Qt.inputMethod.hide()
        if (ad === "dil" && dil !== ilkDil) Karsilama.dilAyarla(dil)
        if (ad === "hesap") {
            Karsilama.tamAdAyarla(adAlan.text)
            if (avatar !== ilkAvatar && avatar !== "") Karsilama.avatarAyarla(avatar)
        }
        if (ad === "yuz" && Yuz.calisiyor === "kaydet") Yuz.durdur()
        if (adim < adimlar.length - 1) { yon = 1; adim++ }
    }
    function geri() {
        Qt.inputMethod.hide()
        if (ad === "yuz" && Yuz.calisiyor === "kaydet") Yuz.durdur()
        if (adim > 1) { yon = -1; adim-- }
    }
    function bitir() {
        Karsilama.bitir()
        kabuk.eveDon()
        kapanis.start()
    }
    SequentialAnimation {
        id: kapanis
        NumberAnimation { target: icerik; property: "opacity"; to: 0; duration: Tema.sure(450); easing.type: Easing.InOutQuad }
        ScriptAction { script: w.kapandi() }
    }
    // Kilit kodu ekranı kapandı ve kod artık var → sonraki adım
    Connections {
        target: kabuk
        function onKodAyariChanged() { if (!kabuk.kodAyari && w.ad === "kod" && Mobil.kodVar) w.ileri() }
    }

    Rectangle {
        id: icerik
        anchors.fill: parent
        color: Tema.zemin
        Behavior on color { ColorAnimation { duration: 300 } }
        MouseArea { anchors.fill: parent; onClicked: Qt.inputMethod.hide() }

        // ═══ Merhaba ═══════════════════════════════════════════
        Item {
            id: merhaba
            anchors.fill: parent
            visible: opacity > 0
            opacity: w.ad === "merhaba" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.InOutQuad } }
            Rectangle { anchors.fill: parent; color: "black" }
            // Yavaşça dolaşan renkli ışıklar
            Repeater {
                model: [["#0A84FF", 0.25, 0.35, 0], ["#BF5AF2", 0.72, 0.3, 2], ["#FF375F", 0.55, 0.78, 4], ["#30D158", 0.18, 0.82, 6]]
                Canvas {
                    required property var modelData
                    property real t: 0
                    width: Math.max(w.width, w.height) * 0.8; height: width; opacity: 0.4
                    x: w.width * modelData[1] - width / 2 + Math.sin(t + modelData[3]) * w.width * 0.07
                    y: w.height * modelData[2] - height / 2 + Math.cos(t * 0.8 + modelData[3]) * w.height * 0.07
                    NumberAnimation on t { from: 0; to: Math.PI * 2; duration: 26000; loops: Animation.Infinite; running: merhaba.visible && !Tema.azHareket }
                    onPaint: { var c = getContext("2d"); c.reset(); var r = width / 2
                               var g = c.createRadialGradient(r, r, 0, r, r, r); g.addColorStop(0, modelData[0]); g.addColorStop(1, "transparent")
                               c.fillStyle = g; c.fillRect(0, 0, width, height) }
                    onWidthChanged: requestPaint()
                }
            }
            // Yalnız bu tablette yazı tipi olan diller (CJK yazı tipi yok: kutu görünmesin)
            readonly property var kelimeler: [["merhaba", "Dancing Script"], ["hello", "Kaushan Script"], ["bonjour", "Lobster Two"],
                                              ["hola", "Kristi"], ["привет", "EB Garamond"], ["مرحبا", "Amiri"], ["hallo", "Comfortaa"],
                                              ["ciao", "Dancing Script"], ["olá", "Quicksand"], ["salam", "Kaushan Script"],
                                              ["γεια σου", "EB Garamond"], ["cześć", "Lobster Two"], ["hej", "Kristi"]]
            property int sira: 0
            Item {
                id: perde
                anchors.centerIn: parent; anchors.verticalCenterOffset: -30
                width: kelime.implicitWidth + 40; height: kelime.implicitHeight
                property real acik: 0
                Item { width: parent.width * Math.min(1, perde.acik * 1.06); height: parent.height; clip: true; opacity: 0.35
                       Text { x: 20; text: kelime.text; font: kelime.font; color: "white" } }
                Item {
                    width: parent.width * perde.acik; height: parent.height; clip: true
                    Text {
                        id: kelime
                        x: 20
                        text: merhaba.kelimeler[merhaba.sira][0]
                        font.family: merhaba.kelimeler[merhaba.sira][1]
                        font.pixelSize: Math.min(w.width / 5.5, 150)
                        color: "white"
                    }
                }
                transform: Scale { origin.x: perde.width / 2; origin.y: perde.height / 2; xScale: 0.95 + 0.05 * perde.acik; yScale: xScale }
            }
            SequentialAnimation {
                running: merhaba.visible; loops: Animation.Infinite
                ScriptAction { script: perde.opacity = 1 }
                NumberAnimation { target: perde; property: "acik"; from: 0; to: 1; duration: Tema.azHareket ? 1 : 1500; easing.type: Easing.InOutSine }
                PauseAnimation { duration: 1300 }
                NumberAnimation { target: perde; property: "opacity"; to: 0; duration: 450 }
                ScriptAction { script: { perde.acik = 0; merhaba.sira = (merhaba.sira + 1) % merhaba.kelimeler.length } }
            }
            Image { anchors.horizontalCenter: parent.horizontalCenter; y: 46; width: 36; height: 36; sourceSize.width: 72; opacity: 0.75
                    source: "file:///usr/share/angora/angora-simge.svg" }
            Column {
                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 64
                spacing: 14
                opacity: 0
                OpacityAnimator on opacity { from: 0; to: 1; duration: 1500; running: merhaba.visible }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 64; height: 64; radius: 32; color: bm.pressed ? "#40FFFFFF" : "#26FFFFFF"; border.color: "#50FFFFFF"
                    Simge { anchors.centerIn: parent; kod: Tema.i.ileri; boyut: 30; color: "white" }
                    MouseArea { id: bm; anchors.fill: parent; anchors.margins: -12; onClicked: w.ileri() }
                    Accessible.role: Accessible.Button; Accessible.name: "Başla"; Accessible.onPressAction: w.ileri()
                }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Başlamak için dokunun"; color: "#B0FFFFFF"
                       font.family: Tema.yazi; font.pixelSize: 15 }
            }
        }

        // ═══ Adımlar ═══════════════════════════════════════════
        Item {
            id: sahne
            anchors.fill: parent
            visible: opacity > 0
            opacity: w.ad !== "merhaba" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.InOutQuad } }

            // Geri (sol üst)
            Item {
                visible: w.adim > 1 && w.ad !== "hazir"
                x: 12; y: 18; width: gy.implicitWidth + 40; height: 44; z: 5
                Simge { x: 4; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.geri; boyut: 26; color: Tema.vurgu }
                Text { id: gy; x: 32; anchors.verticalCenter: parent.verticalCenter; text: "Geri"; color: Tema.vurgu
                       font.family: Tema.yazi; font.pixelSize: 17 }
                MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: w.geri() }
            }
            // İlerleme noktaları
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; y: 32; spacing: 7
                visible: w.ad !== "hazir"
                Repeater { model: w.adimlar.length - 2
                    Rectangle { required property int index; width: index + 1 === w.adim ? 20 : 7; height: 7; radius: 3.5
                                color: index + 1 <= w.adim ? Tema.vurgu : Tema.cizgi; Behavior on width { NumberAnimation { duration: 250 } } } }
            }

            // Alt düğmeler: Devam (birincil) ve isteğe bağlı "Şimdi Değil"
            Column {
                id: altDugmeler
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom; anchors.bottomMargin: w.yatay ? 22 : 40
                spacing: 6; z: 5
                visible: w.ad !== "hazir"
                Hap { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Devam"; birincil: true; etkin: w.devamOlur
                      visible: !w.yalnizAtla; onTik: w.ileri() }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: w.atlanir; height: 40; verticalAlignment: Text.AlignVCenter
                    text: "Şimdi Değil"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 16
                    MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: w.ileri() }
                }
            }

            // Sayfa çerçevesi: simge, başlık, açıklama, içerik
            component Sayfa: Item {
                id: s
                property string kim
                property int simgeKod: 0
                property color simgeRenk: Tema.vurgu
                property string baslik
                property string aciklama
                default property alias icerik: yer.data
                readonly property bool etkin: w.ad === kim
                width: sahne.width; height: sahne.height
                visible: opacity > 0
                opacity: etkin ? 1 : 0
                x: etkin ? 0 : (w.adimlar.indexOf(kim) < w.adim ? -70 : 70)
                Behavior on opacity { NumberAnimation { duration: 320 } }
                Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                Column {
                    id: ust
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: w.yatay ? 58 : 96
                    width: w.icEn; spacing: 8
                    Rectangle {
                        visible: s.simgeKod !== 0 && !(w.yatay && w.height < 700 && s.kim === "yuz")
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: w.yatay ? 54 : 64; height: width; radius: width * 0.28; color: s.simgeRenk
                        Simge { anchors.centerIn: parent; kod: s.simgeKod; boyut: parent.width * 0.56; color: "white" }
                    }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                           text: s.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: w.yatay ? 28 : 32; font.weight: Font.Bold }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                           visible: text !== ""; text: s.aciklama; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 15; lineHeight: 1.1 }
                }
                Item {
                    id: yer
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: ust.bottom; anchors.topMargin: 20
                    anchors.bottom: parent.bottom; anchors.bottomMargin: altDugmeler.height + (w.yatay ? 34 : 56)
                    width: w.icEn
                }
            }

            // ── Dil ──
            Sayfa {
                kim: "dil"; simgeKod: Tema.i.dil; baslik: "Dil"
                aciklama: "Tarih, saat ve sayılar seçtiğiniz dilin biçiminde gösterilir."
                Liste {
                    model: [{ ad: "Türkçe", alt: "Türkiye", deger: "tr_TR.UTF-8" }, { ad: "English", alt: "United States", deger: "en_US.UTF-8" },
                            { ad: "English", alt: "United Kingdom", deger: "en_GB.UTF-8" }, { ad: "Deutsch", alt: "Deutschland", deger: "de_DE.UTF-8" },
                            { ad: "Français", alt: "France", deger: "fr_FR.UTF-8" }, { ad: "Español", alt: "España", deger: "es_ES.UTF-8" },
                            { ad: "Italiano", alt: "Italia", deger: "it_IT.UTF-8" }, { ad: "Nederlands", alt: "Nederland", deger: "nl_NL.UTF-8" },
                            { ad: "Polski", alt: "Polska", deger: "pl_PL.UTF-8" }, { ad: "Русский", alt: "Россия", deger: "ru_RU.UTF-8" },
                            { ad: "Azərbaycan", alt: "Azərbaycan", deger: "az_AZ.UTF-8" }, { ad: "العربية", alt: "السعودية", deger: "ar_SA.UTF-8" }]
                    secili: w.dil
                    onSecildi: (d) => w.dil = d
                }
            }

            // ── Bölge (saat dilimi) ──
            Sayfa {
                id: bolgeSayfa
                kim: "bolge"; simgeKod: Tema.i.saat; simgeRenk: "#FF9F0A"; baslik: "Bölge"
                aciklama: "Saat bu bölgeye göre ayarlanır."
                property var tum: []
                onEtkinChanged: if (etkin && !tum.length) tum = Sistem.saatDilimleriAdli()
                readonly property var suzulmus: {
                    var q = araAlan.text.toLocaleLowerCase("tr").trim()
                    var l = tum
                    if (q) l = l.filter(function (d) { return d.ara.indexOf(q) >= 0 })
                    else {      // arama yokken: seçili bölge, sonra saat farkı ona en yakın olanlar (komşu ülkeler üstte)
                        var s = l.filter(function (d) { return d.deger === w.dilim })[0]
                        var f = s ? s.fark : 0
                        l = l.slice().sort(function (a, b) { return (a.deger === w.dilim ? -1 : 0) - (b.deger === w.dilim ? -1 : 0) || Math.abs(a.fark - f) - Math.abs(b.fark - f) })
                    }
                    return l.slice(0, 200)
                }
                Column {
                    width: parent.width; height: parent.height; spacing: 10
                    Alan2 { id: araAlan; width: parent.width; ipucu: "Şehir ara (ör. İstanbul, Berlin)"; simgeKod: Tema.i.ara }
                    Liste {
                        height: parent.height - araAlan.height - 10
                        model: bolgeSayfa.suzulmus.map(function (d) { return { ad: d.ad, alt: "", deger: d.deger } })
                        secili: w.dilim
                        onSecildi: (d) => { w.dilim = d; Karsilama.saatDilimiAyarla(d); Qt.inputMethod.hide() }
                    }
                }
            }

            // ── Wi‑Fi ──
            Sayfa {
                id: wifiSayfa
                kim: "wifi"; simgeKod: Tema.i.wifi; baslik: "Wi‑Fi Ağı Seçin"
                aciklama: Sistem.durum.wifiAg ? "“" + Sistem.durum.wifiAg + "” ağına bağlısınız." : "İnternete bağlanmak için bir ağ seçin."
                property var aglar: []
                property bool taraniyor: false
                function tara() { taraniyor = true; Sistem.wifiTara() }
                onEtkinChanged: if (etkin) tara()
                Connections { target: Sistem
                    function onWifiListesi(l) { wifiSayfa.aglar = l; wifiSayfa.taraniyor = false }
                    function onIslemBitti(t, b, m) {
                        if (t !== "wifi" || parola.ag === "" && !wifiSayfa.etkin) return
                        if (parola.ag !== "") { if (b) parola.ag = ""; else parola.hata = "Parola yanlış ya da ağa bağlanılamadı." }
                        parola.baglaniyor = ""
                        wifiSayfa.tara()
                    }
                }
                Timer { interval: 12000; running: wifiSayfa.etkin && parola.ag === ""; repeat: true; onTriggered: wifiSayfa.tara() }
                Column {
                    width: parent.width; height: parent.height; spacing: 8
                    Liste {
                        visible: wifiSayfa.aglar.length > 0
                        height: parent.height
                        model: wifiSayfa.aglar.map(function (a) { return { ad: a.ad, deger: a.ad, guc: a.guc, kilitli: a.kilitli, bagli: a.bagli,
                                                                           kayitli: a.kayitli } })
                        secili: Sistem.durum.wifiAg || ""
                        wifi: true
                        onSecildi: (d) => {
                            var a = wifiSayfa.aglar.filter(function (x) { return x.ad === d })[0]
                            if (!a || a.bagli) return
                            if (a.kilitli && !a.kayitli) { parola.ag = a.ad; parola.hata = "" }
                            else { parola.baglaniyor = a.ad; Sistem.wifiBaglan(a.ad, "") }
                        }
                    }
                    Text { id: bosYazi; visible: wifiSayfa.aglar.length === 0; anchors.horizontalCenter: parent.horizontalCenter
                           text: wifiSayfa.taraniyor ? "Ağlar aranıyor…" : "Yakınlarda ağ bulunamadı"; color: Tema.metin3
                           font.family: Tema.yazi; font.pixelSize: 14 }
                }
            }

            // ── Ad ve hesap resmi ──
            Sayfa {
                id: hesapSayfa
                kim: "hesap"; baslik: "Adınız"
                aciklama: "Kilit ekranında ve Ayarlar'da görünür. Hesap resminizi de seçin."
                onEtkinChanged: if (etkin) resimler = Karsilama.resimler()
                property var resimler: []
                Flickable {
                    anchors.fill: parent; contentHeight: hesapKol.height; clip: true; boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: hesapKol
                        width: parent.width; spacing: 16
                        ProfilResmi {
                            anchors.horizontalCenter: parent.horizontalCenter
                            boyut: w.yatay ? 96 : 120; kaynak: w.avatar || w.angoraAvatar; ad: adAlan.text; yazi: Tema.yazi; onbellek: false
                            halkaRengi: Tema.koyu ? "#26FFFFFF" : "#1A000000"
                        }
                        Alan2 { id: adAlan; width: Math.min(parent.width, 420); anchors.horizontalCenter: parent.horizontalCenter
                                ipucu: "Adınız ve soyadınız"; Component.onCompleted: text = Karsilama.tamAd() === "Angora" ? "" : Karsilama.tamAd() }
                        // Resim seçenekleri: Angora avatarı, ön kamerayla çek, Resimler klasöründeki fotoğraflar
                        Flow {
                            width: parent.width; spacing: 12
                            Kucuk { kaynak: w.angoraAvatar; secili: w.avatar === w.angoraAvatar || w.avatar === ""; onTik: w.avatar = w.angoraAvatar }
                            Kucuk { visible: typeof Yuz !== "undefined" && Yuz.destekleniyor; simgeKod: 0xF0100; yazi: "Çek"
                                    onTik: cekim.ac() }
                            Repeater { model: hesapSayfa.resimler
                                Kucuk { required property string modelData; kaynak: modelData; secili: w.avatar === modelData; onTik: w.avatar = modelData } }
                            Kucuk { visible: w.avatar !== "" && w.avatar !== w.angoraAvatar && hesapSayfa.resimler.indexOf(w.avatar) < 0
                                    kaynak: w.avatar; secili: true }
                        }
                    }
                }
            }

            // ── Kilit kodu ──
            Sayfa {
                kim: "kod"; simgeKod: Tema.i.kilit; simgeRenk: "#8E8E93"; baslik: "Kilit Kodu"
                aciklama: Mobil.kodVar ? "Kilit kodunuz ayarlı. Tablet her açıldığında bu kodu sorar."
                                       : "Tablet açıldığında başkalarının kullanamaması için 6 haneli bir kod oluşturun."
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 14
                    Simge { visible: Mobil.kodVar; anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF05E0; boyut: 64; color: Tema.yesil }
                    Hap { anchors.horizontalCenter: parent.horizontalCenter; yazi: Mobil.kodVar ? "Kodu Değiştir" : "Kod Oluştur"
                          birincil: !Mobil.kodVar; onTik: kabuk.kodAyariAc() }
                }
            }

            // ── Yüz Tanıma ──
            Sayfa {
                id: yuzSayfa
                kim: "yuz"; simgeKod: 0xF0C7B; simgeRenk: "#30D158"; baslik: "Yüz Tanıma"
                aciklama: Yuz.calisiyor === "kaydet" ? (Yuz.ileti || "Kamera açılıyor…")
                          : yuzSayfa.bitti || Yuz.kayitli ? "Yüz Tanıma ayarlandı. Ekran açılınca kilit kod sormadan açılır."
                          : yuzSayfa.hata !== "" ? yuzSayfa.hata
                          : "Ekran açıldığında ön kamera yüzünüzü tanır ve kilidi açar. Kodunuz her zaman yedektir. Bir fotoğrafla kandırılabilir; kod kadar güvenli değildir."
                property bool bitti: false
                property string hata: ""
                Connections { target: Yuz
                    function onSonuc(is_, ok, ileti) { if (is_ === "kaydet") { yuzSayfa.bitti = ok; yuzSayfa.hata = ok ? "" : ileti } } }
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 14
                    YuzCercevesi {
                        anchors.horizontalCenter: parent.horizontalCenter
                        boyut: Math.min(w.yatay ? 200 : 260, yuzSayfa.height * 0.45)
                        kaynak: Yuz.onizleme; ilerleme: Yuz.calisiyor === "kaydet" ? Yuz.ilerleme : (Yuz.kayitli ? 1 : 0)
                        tamam: yuzSayfa.bitti
                        sonuk: Tema.koyu ? "#4DFFFFFF" : "#40000000"
                    }
                    Hap { anchors.horizontalCenter: parent.horizontalCenter; visible: Yuz.calisiyor !== "kaydet" && !yuzSayfa.bitti
                          yazi: Yuz.kayitli ? "Yeniden Kaydet" : yuzSayfa.hata !== "" ? "Yeniden Dene" : "Yüz Tanıma'yı Ayarla"; birincil: !Yuz.kayitli
                          onTik: { yuzSayfa.hata = ""; Yuz.kaydet(w.yatay) } }
                    Hap { anchors.horizontalCenter: parent.horizontalCenter; visible: Yuz.calisiyor === "kaydet"; yazi: "Vazgeç"; onTik: Yuz.durdur() }
                }
            }

            // ── Görünüm ──
            Sayfa {
                kim: "gorunum"; simgeKod: 0xF050E; simgeRenk: "#5E5CE6"; baslik: "Görünüm"
                aciklama: "Açık ya da koyu görünümü seçin. Daha sonra Kontrol Merkezi'nden değiştirebilirsiniz."
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: w.yatay ? 40 : 24
                    Repeater { model: [["Açık", false], ["Koyu", true]]
                        Column { required property var modelData; spacing: 12
                            Rectangle {
                                readonly property bool sec: Tema.koyu === modelData[1]
                                width: w.yatay ? 150 : 140; height: width * 1.35; radius: 18
                                color: modelData[1] ? "#1C1C1E" : "#F2F2F7"
                                border.width: sec ? 3 : 1; border.color: sec ? Tema.vurgu : Tema.cizgi
                                Column { anchors.centerIn: parent; spacing: 10
                                    Rectangle { width: 70; height: 14; radius: 7; color: modelData[1] ? "#3A3A3C" : "white" }
                                    Grid { columns: 3; spacing: 8
                                        Repeater { model: 6; Rectangle { width: 22; height: 22; radius: 6
                                            color: ["#0A84FF", "#30D158", "#FF9F0A", "#FF375F", "#BF5AF2", "#64D2FF"][index] } } }
                                    Rectangle { width: 70; height: 40; radius: 8; color: modelData[1] ? "#2C2C2E" : "white" } }
                                MouseArea { anchors.fill: parent; onClicked: Sistem.ayarla("koyu", modelData[1]) }
                            }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[0]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16
                                   font.weight: Tema.koyu === modelData[1] ? Font.Bold : Font.Normal }
                            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 24; height: 24; radius: 12
                                        color: Tema.koyu === modelData[1] ? Tema.vurgu : "transparent"; border.width: 1.5
                                        border.color: Tema.koyu === modelData[1] ? Tema.vurgu : Tema.metin3
                                        Simge { anchors.centerIn: parent; visible: Tema.koyu === modelData[1]; kod: Tema.i.tik; boyut: 16; color: "white" } }
                        }
                    }
                }
            }

            // ── Duvar kâğıdı ──
            Sayfa {
                id: duvarSayfa
                kim: "duvar"; simgeKod: Tema.i.resim; simgeRenk: "#64D2FF"; baslik: "Duvar Kâğıdı"
                aciklama: "Türkiye'den fotoğraflar. Dokunduğunuz hemen uygulanır."
                property var liste: []
                onEtkinChanged: if (etkin && !liste.length) {
                    liste = Karsilama.duvarKagitlari()
                    // Seçili duvar kâğıdı görünür olsun
                    for (var i = 0; i < liste.length; i++) if (liste[i].yol === kabuk.a.duvar) { duvarIzgara.positionViewAtIndex(i, GridView.Center); break }
                }
                GridView {
                    id: duvarIzgara
                    anchors.fill: parent; clip: true; boundsBehavior: Flickable.StopAtBounds
                    readonly property int sutun: w.yatay ? 4 : 3
                    cellWidth: width / sutun; cellHeight: cellWidth * 0.68
                    model: duvarSayfa.liste
                    delegate: Item {
                        required property var modelData
                        width: duvarIzgara.cellWidth; height: duvarIzgara.cellHeight
                        readonly property bool sec: (kabuk.a.duvar || "") === modelData.yol
                        Image { id: dk; anchors.fill: parent; anchors.margins: 5; source: modelData.kucuk; asynchronous: true
                                fillMode: Image.PreserveAspectCrop; sourceSize.width: 320; visible: false; layer.enabled: true }
                        Rectangle { id: dkm; anchors.fill: dk; radius: 12; visible: false; layer.enabled: true }
                        MultiEffect { anchors.fill: dk; source: dk; maskEnabled: true; maskSource: dkm
                                      maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
                        Rectangle { anchors.fill: dk; radius: 12; color: "transparent"; border.width: parent.sec ? 3 : 0; border.color: Tema.vurgu }
                        Rectangle { visible: parent.sec; anchors.right: dk.right; anchors.bottom: dk.bottom; anchors.margins: 8
                                    width: 24; height: 24; radius: 12; color: Tema.vurgu
                                    Simge { anchors.centerIn: parent; kod: Tema.i.tik; boyut: 16; color: "white" } }
                        MouseArea { anchors.fill: parent; onClicked: Sistem.ayarla("duvar", modelData.yol) }
                    }
                }
            }

            // ── Başlayalım ──
            Item {
                anchors.fill: parent
                visible: opacity > 0; opacity: w.ad === "hazir" ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 500 } }
                DuvarResmi { anchors.fill: parent }
                Rectangle { anchors.fill: parent; color: "#73000000" }
                Column {
                    anchors.centerIn: parent; spacing: 18
                    ProfilResmi { anchors.horizontalCenter: parent.horizontalCenter; boyut: 110; kaynak: w.avatar || w.angoraAvatar
                                  ad: adAlan.text; yazi: Tema.yazi; onbellek: false; golge: true }
                    Text { anchors.horizontalCenter: parent.horizontalCenter
                           text: adAlan.text.trim() ? "Hoş geldiniz, " + adAlan.text.trim().split(" ")[0] : "Hoş geldiniz"
                           color: "white"; font.family: Tema.yazi; font.pixelSize: 36; font.weight: Font.Bold }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(w.width - 60, 460)
                           horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                           text: "AngoraOS kullanıma hazır. Ana ekrana dönmek için alttan yukarı kaydırın; Kontrol Merkezi için sağ üstten aşağı çekin."
                           color: "#E6FFFFFF"; font.family: Tema.yazi; font.pixelSize: 15 }
                    Item { width: 1; height: 10 }
                    Hap { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Başlayalım"; birincil: true; genis: true; onTik: w.bitir() }
                }
            }
        }
    }

    // Wi‑Fi parola penceresi
    MouseArea {
        id: parola
        anchors.fill: parent
        property string ag: ""
        property string hata: ""
        property string baglaniyor: ""
        visible: ag !== ""
        onVisibleChanged: if (visible) { parolaAlan.text = ""; parolaAlan.forceActiveFocus(); Qt.inputMethod.show() } else Qt.inputMethod.hide()
        onClicked: ag = ""
        Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.4 }
        Rectangle {
            id: pk
            width: Math.min(parent.width - 32, 420); height: 200; radius: 22
            anchors.horizontalCenter: parent.horizontalCenter; y: w.yatay ? 40 : 140
            color: Tema.koyu ? "#FA2C2C2E" : "#FAF7F7F9"
            MouseArea { anchors.fill: parent }
            Column {
                x: 20; y: 18; width: parent.width - 40; spacing: 6
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle
                       text: "“" + parola.ag + "” için parolayı girin"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter
                       text: parola.hata !== "" ? parola.hata : parola.baglaniyor !== "" ? "Bağlanıyor…" : "Wi‑Fi parolası"
                       color: parola.hata !== "" ? "#FF453A" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            }
            Rectangle {
                x: 20; y: 74; width: parent.width - 40; height: 46; radius: 12
                color: Tema.koyu ? "#1C1C1E" : "white"; border.width: 1; border.color: parolaAlan.activeFocus ? Tema.vurgu : Tema.cizgi
                TextInput {
                    id: parolaAlan
                    x: 12; width: parent.width - 24; anchors.verticalCenter: parent.verticalCenter; clip: true
                    echoMode: TextInput.Password; passwordCharacter: "•"
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                    color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17
                    onAccepted: pBaglan.tikla()
                    Text { visible: !parolaAlan.text; text: "Parola"; color: Tema.metin3; font: parolaAlan.font; anchors.verticalCenter: parent.verticalCenter }
                }
            }
            Rectangle { y: parent.height - 56; width: parent.width; height: 0.5; color: Tema.cizgi }
            Rectangle { x: parent.width / 2; y: parent.height - 56; width: 0.5; height: 56; color: Tema.cizgi }
            Text { y: parent.height - 56; width: parent.width / 2; height: 56; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                   text: "Vazgeç"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 17
                   MouseArea { anchors.fill: parent; onClicked: parola.ag = "" } }
            Text {
                id: pBaglan
                readonly property bool olur: parolaAlan.text.length >= 8 && parola.baglaniyor === ""
                function tikla() { if (!olur) return; parola.hata = ""; parola.baglaniyor = parola.ag; Sistem.wifiBaglan(parola.ag, parolaAlan.text) }
                x: parent.width / 2; y: parent.height - 56; width: parent.width / 2; height: 56
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                text: parola.baglaniyor !== "" ? "Bağlanıyor…" : "Bağlan"; color: olur ? Tema.vurgu : Tema.metin3
                font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold
                MouseArea { anchors.fill: parent; onClicked: pBaglan.tikla() }
            }
        }
    }

    // Hesap resmi çekimi (ön kamera)
    MouseArea {
        id: cekim
        anchors.fill: parent
        visible: false
        property string sonYol: ""
        function ac() { sonYol = Karsilama.cekimYolu(); visible = true; Yuz.foto(sonYol, w.yatay) }
        function kapat() { if (Yuz.calisiyor === "foto") Yuz.durdur(); visible = false }
        Connections { target: Yuz
            function onSonuc(is_, ok, ileti) {
                if (is_ !== "foto" || !cekim.visible) return
                if (ok) w.avatar = "file://" + cekim.sonYol
                cekim.visible = false
            } }
        Rectangle { anchors.fill: parent; color: "black"; opacity: 0.92 }
        Column {
            anchors.centerIn: parent; spacing: 24
            YuzCercevesi { anchors.horizontalCenter: parent.horizontalCenter; boyut: Math.min(w.width, w.height) * 0.55; cetvel: false
                           kaynak: Yuz.onizleme }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 40
                Text { anchors.verticalCenter: parent.verticalCenter; text: "Vazgeç"; color: "white"; font.family: Tema.yazi; font.pixelSize: 17
                       MouseArea { anchors.fill: parent; anchors.margins: -12; onClicked: cekim.kapat() } }
                // Deklanşör
                Rectangle {
                    width: 72; height: 72; radius: 36; color: "transparent"; border.width: 4; border.color: "white"
                    opacity: Yuz.onizleme !== "" ? 1 : 0.4
                    Rectangle { anchors.centerIn: parent; width: 58; height: 58; radius: 29; color: dm.pressed ? "#CCCCCC" : "white" }
                    MouseArea { id: dm; anchors.fill: parent; enabled: Yuz.onizleme !== ""; onClicked: { Mobil.titret(10); Yuz.cek() } }
                }
                Item { width: 52; height: 1 }
            }
        }
    }

    // ── Bileşenler ───────────────────────────────────────────
    component Hap: Rectangle {
        id: h
        property string yazi
        property bool birincil: false
        property bool etkin: true
        property bool genis: false
        signal tik
        width: Math.max(genis ? 260 : 220, hy.implicitWidth + 48); height: 52; radius: 14
        color: !birincil ? (hm.pressed ? Tema.uzerinde : Tema.yuzey) : (etkin ? (hm.pressed ? Qt.darker(Tema.vurgu, 1.15) : Tema.vurgu) : Tema.cizgi)
        border.width: birincil ? 0 : 1; border.color: Tema.cizgi
        Text { id: hy; anchors.centerIn: parent; text: h.yazi; color: h.birincil ? "white" : Tema.vurgu
               font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold }
        MouseArea { id: hm; anchors.fill: parent; enabled: h.etkin; onClicked: h.tik() }
        Accessible.role: Accessible.Button; Accessible.name: h.yazi; Accessible.onPressAction: if (h.etkin) h.tik()
    }
    component Alan2: Rectangle {
        id: a
        property alias text: ti.text
        property string ipucu
        property int simgeKod: 0
        height: 50; radius: 12
        color: Tema.yuzey; border.width: 1; border.color: ti.activeFocus ? Tema.vurgu : Tema.cizgi
        Simge { visible: a.simgeKod !== 0; x: 14; anchors.verticalCenter: parent.verticalCenter; kod: a.simgeKod; boyut: 20; color: Tema.metin3 }
        TextInput {
            id: ti
            x: a.simgeKod ? 44 : 16; width: parent.width - x - 16; anchors.verticalCenter: parent.verticalCenter; clip: true
            color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17
            onAccepted: Qt.inputMethod.hide()
            Text { visible: !ti.text; text: a.ipucu; color: Tema.metin3; font: ti.font; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea { anchors.fill: parent; onClicked: { ti.forceActiveFocus(); Qt.inputMethod.show() } }
    }
    component Liste: Rectangle {
        id: l
        property var model: []
        property string secili: ""
        property bool wifi: false
        signal secildi(string deger)
        width: parent ? parent.width : 300
        height: parent ? parent.height : 300
        radius: 14; color: Tema.yuzey; border.width: 1; border.color: Tema.cizgi; clip: true
        ListView {
            id: lv
            anchors.fill: parent; anchors.margins: 4
            model: l.model; boundsBehavior: Flickable.StopAtBounds
            delegate: Item {
                required property var modelData
                required property int index
                width: lv.width; height: 54
                Rectangle { anchors.fill: parent; anchors.margins: 2; radius: 10; color: lm.pressed ? Tema.uzerinde : "transparent" }
                Simge { visible: l.wifi; x: 14; anchors.verticalCenter: parent.verticalCenter; boyut: 20; color: Tema.metin
                        kod: (modelData.guc || 0) > 66 ? Tema.i.wifi : (modelData.guc || 0) > 33 ? Tema.i.wifi2 : Tema.i.wifi1 }
                Text { x: l.wifi ? 46 : 16; anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - 120; elide: Text.ElideRight
                       text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16 }
                Row { anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                    Text { visible: (modelData.alt || "") !== ""; text: modelData.alt || ""; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 13
                           anchors.verticalCenter: parent.verticalCenter }
                    Text { visible: l.wifi && parola.baglaniyor === modelData.ad; text: "Bağlanıyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                           anchors.verticalCenter: parent.verticalCenter }
                    Simge { visible: l.wifi && modelData.kilitli === true; kod: Tema.i.kilit; boyut: 16; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
                    Simge { visible: modelData.deger === l.secili; kod: Tema.i.tik; boyut: 20; color: Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
                }
                Rectangle { visible: index < lv.count - 1; x: l.wifi ? 46 : 16; anchors.bottom: parent.bottom; width: parent.width - x; height: 0.5; color: Tema.cizgi }
                MouseArea { id: lm; anchors.fill: parent; onClicked: l.secildi(modelData.deger) }
            }
        }
    }
    component Kucuk: Item {
        id: kk
        property string kaynak: ""
        property int simgeKod: 0
        property string yazi: ""
        property bool secili: false
        signal tik
        width: 72; height: 72
        Rectangle { anchors.fill: parent; radius: 36; color: Tema.yuzey; border.width: kk.secili ? 3 : 1; border.color: kk.secili ? Tema.vurgu : Tema.cizgi }
        ProfilResmi { visible: kk.kaynak !== ""; anchors.centerIn: parent; boyut: 62; kaynak: kk.kaynak; halka: false; onbellek: false }
        Column { visible: kk.kaynak === ""; anchors.centerIn: parent; spacing: 2
            Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: kk.simgeKod; boyut: 26; color: Tema.vurgu }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: kk.yazi; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12 } }
        MouseArea { anchors.fill: parent; onClicked: kk.tik() }
    }
    // Adıma göre "Devam" ve "Şimdi Değil"
    readonly property bool devamOlur: ad === "yuz" ? Yuz.calisiyor !== "kaydet" : true
    readonly property bool atlanir: (ad === "wifi" && !Sistem.durum.wifiAg) || (ad === "kod" && !Mobil.kodVar)
                                    || (ad === "yuz" && !Yuz.kayitli && !yuzSayfa.bitti)
    readonly property bool yalnizAtla: (ad === "kod" && !Mobil.kodVar) || (ad === "yuz" && !Yuz.kayitli && !yuzSayfa.bitti)
                                       || (ad === "wifi" && !Sistem.durum.wifiAg)
}
