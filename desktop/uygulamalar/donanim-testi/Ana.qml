import QtQuick
import QtQuick.Window
import Angora

// Donanım Testi: her donanım parçası tek tek denenir; sonuç (geçti/kaldı) listede görünür, sonda özet.
// Arka uç: calistir.py → "Donanim". Kendiliğinden ölçülebilenler (dokunmatik, tuşlar, algılayıcılar, Wi-Fi,
// Bluetooth, USB) sonucu kendisi verir; göz/kulakla anlaşılanlar (renkler, ses, titreşim) kullanıcıya sorulur.
Pencere {
    id: p
    title: "Donanım Testi"
    width: 1100; height: 720
    baslikGoster: false

    readonly property int mdiTablet: 0xF04F6
    readonly property var testler: {
        var l = [
            { k: "dokunmatik", ad: "Dokunmatik", alt: "Ekranın her yerine dokunun, birkaç parmakla da", s: 0xF0741, r: "#64D2FF" },
            { k: "renkler", ad: "Ekran Renkleri", alt: "Ölü ya da takılı nokta var mı", s: 0xF03D8, r: "#FF9F0A" },
            { k: "parlaklik", ad: "Ekran Işığı", alt: "Karanlıktan aydınlığa", s: 0xF00DE, r: "#FFD60A" },
            { k: "tuslar", ad: "Tuşlar", alt: "Ses açma ve ses kısma", s: 0xF030C, r: "#8E8E93" },
            { k: "hoparlor", ad: "Hoparlör", alt: "Sol, sağ ve iki hoparlör birlikte", s: 0xF057E, r: "#0A84FF" },
            { k: "mikrofon", ad: "Mikrofon", alt: "Kısa bir kayıt alınır ve çalınır", s: 0xF036C, r: "#FF453A" }
        ]
        if (Donanim.titresimVar())
            l.push({ k: "titresim", ad: "Titreşim", alt: "Kısa ve uzun titreşim", s: 0xF0566, r: "#BF5AF2" })
        l.push({ k: "algilayici", ad: "Algılayıcılar", alt: "Yön, ışık ve yakınlık", s: 0xF018B, r: "#30D158" },
               { k: "wifi", ad: "Wi-Fi", alt: "Çevredeki ağlar aranır", s: 0xF05A9, r: "#0A84FF" },
               { k: "bluetooth", ad: "Bluetooth", alt: "Çevredeki aygıtlar aranır", s: 0xF00AF, r: "#5E5CE6" },
               { k: "pil", ad: "Pil ve Şarj", alt: "Şarj aletini takıp çıkarın", s: 0xF0084, r: "#30B0C7" },
               { k: "usb", ad: "USB", alt: "Bilgisayara bağlantı", s: 0xF0553, r: "#BF5AF2" })
        return l
    }
    property var sonuc: ({})          // k → "gecti" | "kaldi"
    property int aktif: -1            // -1 liste, -2 özet, ≥0 test
    property bool sirayla: false      // "Hepsini Sırayla Dene"
    readonly property var test: aktif >= 0 ? testler[aktif] : null

    function sonucYaz(k, gecti) {
        var s = Object.assign({}, sonuc); s[k] = gecti ? "gecti" : "kaldi"; sonuc = s
        if (gecti) Donanim.titres(30)
        bitir()
    }
    function bitir() {
        if (sirayla && aktif >= 0 && aktif < testler.length - 1) { ac(aktif + 1); return }
        if (sirayla) { sirayla = false; aktif = -2; return }
        aktif = -1
    }
    function ac(i) { aktif = i }
    function sayi(tur) { var n = 0; for (var k in sonuc) if (sonuc[k] === tur) n++; return n }
    onAktifChanged: {
        if (test && test.k === "renkler") p.showFullScreen()
        else if (p.visibility === Window.FullScreen) p.showMaximized()
    }

    // ── Ortak parçalar ──
    component Ikon: Text {
        property int kod: 0
        text: kod ? String.fromCodePoint(kod) : ""
        font.family: Tema.mdi
        color: "white"
    }
    component Buton: Rectangle {
        id: b
        property string yazi
        property int tur: 0        // 0 normal, 1 birincil, 2 tehlike, 3 başarılı
        property bool kucuk: false  // dar pencerede liste başlığındaki düğmeler
        property bool etkin: true
        signal tiklandi
        implicitWidth: Math.max(kucuk ? 0 : 220, bt.implicitWidth + (kucuk ? 40 : 64)); implicitHeight: kucuk ? 48 : 72
        radius: height / 2
        opacity: etkin ? 1 : 0.4
        color: [Tema.yuzey2, Tema.vurgu, Tema.kirmizi, Tema.yesil][tur]
        scale: bfa.pressed ? 0.97 : 1
        Behavior on scale { NumberAnimation { duration: 90 } }
        Text { id: bt; anchors.centerIn: parent; text: b.yazi; color: "white"; font.family: Tema.yazi; font.pixelSize: b.kucuk ? 18 : 26; font.weight: Font.DemiBold }
        MouseArea { id: bfa; anchors.fill: parent; enabled: b.etkin; onClicked: b.tiklandi() }
    }
    component Baslik: Column {
        property string ad
        property string aciklama
        spacing: 12
        width: parent ? parent.width : 0
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: parent.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 40; font.weight: Font.Bold }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: parent.aciklama; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 24; lineHeight: 1.15 }
    }

    Rectangle { anchors.fill: parent; color: "#000000" }

    // ── Liste ──
    Item {
        id: liste
        anchors.fill: parent
        visible: p.aktif === -1
        // Dar pencere (Masaüstü Modu'nda yarım ekran, dikey tablet): düğmeler başlığın altına iner, yazılar küçülür
        readonly property bool dar: width < 1100
        Text {
            id: ustBaslik
            x: liste.dar ? 28 : 48; y: liste.dar ? 20 : 36
            text: "Donanım Testi"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: liste.dar ? 32 : 44; font.weight: Font.Bold
        }
        Text {
            id: ustAlt
            anchors.left: ustBaslik.left; anchors.top: ustBaslik.bottom; anchors.topMargin: 6
            width: liste.width - ustBaslik.x * 2; wrapMode: Text.WordWrap
            text: Object.keys(p.sonuc).length === 0 ? "Bir teste dokunun ya da hepsini sırayla deneyin."
                  : p.sayi("gecti") + " test geçti, " + p.sayi("kaldi") + " test kaldı."
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: liste.dar ? 17 : 22
        }
        Flow {
            id: ustDugmeler
            // Geniş: sağa yaslı (birincil düğme en sağda); dar: başlığın altında soldan, sığmazsa alt satıra
            x: ustBaslik.x
            y: liste.dar ? ustAlt.y + ustAlt.height + 14 : 44
            width: liste.width - ustBaslik.x * 2
            layoutDirection: liste.dar ? Qt.LeftToRight : Qt.RightToLeft
            spacing: liste.dar ? 10 : 16
            Buton { kucuk: liste.dar; yazi: "Hepsini Sırayla Dene"; tur: 1; onTiklandi: { p.sirayla = true; p.ac(0) } }
            Buton {
                kucuk: liste.dar; yazi: "Kurtarmada Test Et"; visible: Donanim.kurtarmaKurulu()
                onTiklandi: kurtarmaOnay.visible = true
            }
        }
        GridView {
            id: izgara
            anchors { fill: parent; topMargin: liste.dar ? ustDugmeler.y + ustDugmeler.height + 12 : 150
                      leftMargin: liste.dar ? 18 : 40; rightMargin: liste.dar ? 18 : 40; bottomMargin: 24 }
            readonly property int sutun: width > 1400 ? 4 : width > 900 ? 3 : width > 460 ? 2 : 1
            cellWidth: width / sutun; cellHeight: liste.dar ? 188 : 210
            clip: true
            model: p.testler
            delegate: Item {
                required property var modelData
                required property int index
                width: izgara.cellWidth; height: izgara.cellHeight
                Rectangle {
                    anchors { fill: parent; margins: 10 }
                    radius: 28
                    color: kfa.pressed ? "#2C2C2E" : "#1C1C1E"
                    Rectangle {
                        id: daire
                        x: 26; y: 26; width: 64; height: 64; radius: 32; color: modelData.r
                        Ikon { anchors.centerIn: parent; kod: modelData.s; font.pixelSize: 38 }
                    }
                    Ikon {
                        readonly property string s: p.sonuc[modelData.k] || ""
                        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 24
                        visible: s !== ""
                        kod: s === "gecti" ? 0xF05E0 : 0xF0159
                        color: s === "gecti" ? Tema.yesil : Tema.kirmizi
                        font.pixelSize: 40
                    }
                    Text { x: 26; anchors.bottom: altYazi.top; anchors.bottomMargin: 4; text: modelData.ad; color: "white"; font.family: Tema.yazi; font.pixelSize: liste.dar ? 22 : 28; font.weight: Font.DemiBold
                           width: parent.width - 52; elide: Text.ElideRight }
                    Text { id: altYazi; x: 26; width: parent.width - 52; anchors.bottom: parent.bottom; anchors.bottomMargin: 22; elide: Text.ElideRight
                           text: modelData.alt; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: liste.dar ? 16 : 20 }
                    MouseArea { id: kfa; anchors.fill: parent; onClicked: { p.sirayla = false; p.ac(index) } }
                }
            }
        }
        // Kurtarmada test onayı
        Rectangle {
            id: kurtarmaOnay
            anchors.fill: parent; visible: false; color: "#CC000000"
            property string hata: ""
            MouseArea { anchors.fill: parent }
            Rectangle {
                anchors.centerIn: parent; width: Math.min(parent.width - 80, 900); height: kc.implicitHeight + 80; radius: 32; color: "#1C1C1E"
                Column {
                    id: kc
                    anchors.centerIn: parent; width: parent.width - 80; spacing: 28
                    Baslik { ad: "Kurtarmada test edilsin mi?"
                             aciklama: "Tablet yeniden başlar ve Angora Kurtarma, Donanım Testi ekranıyla açılır. Orada dokunmatik, ekran, tuşlar (güç tuşu dahil), titreşim, pil ve USB sistem çalışmadan denenir. Açık uygulamalar kapanır; kaydedilmemiş işinizi kaydedin." }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; visible: kurtarmaOnay.hata !== ""
                           text: kurtarmaOnay.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 22 }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter; spacing: 24
                        Buton { yazi: "Vazgeç"; onTiklandi: { kurtarmaOnay.visible = false; kurtarmaOnay.hata = "" } }
                        Buton { id: yenidenBaslat; yazi: "Yeniden Başlat"; tur: 1; onTiklandi: { etkin = false; Donanim.kurtarmadaTest() } }
                    }
                }
            }
            Connections {
                target: Donanim
                function onKurtarma(ok, hata) {
                    if (!ok) { kurtarmaOnay.hata = "Yeniden başlatılamadı." + (hata ? " (" + hata + ")" : ""); yenidenBaslat.etkin = true }
                }
            }
        }
    }

    // ── Test sayfası ──
    Item {
        id: sayfa
        anchors.fill: parent
        visible: p.aktif >= 0
        // Üst: geri ve sıra
        Row {
            id: geriSatir
            x: 40; y: 32; spacing: 10; z: 5
            visible: !(p.test && (p.test.k === "renkler" || p.test.k === "dokunmatik"))
            Ikon { kod: 0xF0141; color: Tema.vurgu; font.pixelSize: 40; anchors.verticalCenter: parent.verticalCenter }
            Text { text: p.sirayla ? "Testi Bitir" : "Testler"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 28; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea {
            anchors.fill: geriSatir; anchors.margins: -16; z: 6; enabled: geriSatir.visible
            onClicked: { p.sirayla = false; p.aktif = Object.keys(p.sonuc).length ? -2 : -1 }
        }
        Text {
            anchors.right: parent.right; anchors.rightMargin: 48; y: 38; z: 5
            visible: p.sirayla && !(p.test && (p.test.k === "renkler" || p.test.k === "dokunmatik"))
            text: (p.aktif + 1) + " / " + p.testler.length; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 26
        }
        Loader {
            anchors.fill: parent
            sourceComponent: !p.test ? null : ({
                dokunmatik: dokunmatikT, renkler: renklerT, parlaklik: parlaklikT, tuslar: tuslarT, hoparlor: hoparlorT,
                mikrofon: mikrofonT, titresim: titresimT, algilayici: algilayiciT, wifi: wifiT, bluetooth: bluetoothT,
                pil: pilT, usb: usbT })[p.test.k]
        }
    }

    // ── Dokunmatik: ızgaranın her hücresine dokunulunca geçer; aynı anda en çok kaç parmak görüldüğü yazılır ──
    Component {
        id: dokunmatikT
        Item {
            id: dk
            readonly property int sut: 16
            readonly property int sat: 10
            property var dolu: []
            property int doluSayi: 0
            property int enCokParmak: 0
            property int simdiParmak: 0
            Component.onCompleted: { var a = []; for (var i = 0; i < sut * sat; i++) a.push(false); dolu = a }
            function isaretle(x, y) {
                var c = Math.floor(x / (width / sut)), r = Math.floor(y / (height / sat))
                if (c < 0 || r < 0 || c >= sut || r >= sat) return
                var i = r * sut + c
                if (!dolu[i]) { var a = dolu.slice(); a[i] = true; dolu = a; doluSayi++
                                if (doluSayi === sut * sat) bitti.start() }
            }
            Timer { id: bitti; interval: 500; onTriggered: p.sonucYaz("dokunmatik", true) }
            Grid {
                anchors.fill: parent; columns: dk.sut
                Repeater {
                    model: dk.sut * dk.sat
                    Rectangle {
                        required property int index
                        width: dk.width / dk.sut; height: dk.height / dk.sat
                        color: dk.dolu[index] ? "#30D158" : "#000000"
                        border.width: 1; border.color: "#2C2C2E"
                    }
                }
            }
            Column {
                anchors.centerIn: parent; spacing: 10
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Bütün kareleri parmağınızla boyayın"; color: "white"; font.family: Tema.yazi; font.pixelSize: 32; font.weight: Font.DemiBold; style: Text.Outline; styleColor: "black" }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "%" + Math.round(dk.doluSayi * 100 / (dk.sut * dk.sat)) + " · aynı anda en çok " + dk.enCokParmak + " parmak"
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 24; style: Text.Outline; styleColor: "black" }
            }
            MultiPointTouchArea {
                anchors.fill: parent
                maximumTouchPoints: 10
                mouseEnabled: true
                onTouchUpdated: (noktalar) => {
                    var n = 0
                    for (var i = 0; i < noktalar.length; i++) if (noktalar[i].pressed) { n++; dk.isaretle(noktalar[i].x, noktalar[i].y) }
                    dk.simdiParmak = n
                    if (n > dk.enCokParmak) dk.enCokParmak = n
                }
            }
            // Dokunulamayan köşe olursa: kaldı
            Rectangle {
                anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 0
                width: 300; height: 96; color: "#CC1C1C1E"
                Text { anchors.centerIn: parent; text: "Bir yer boyanmıyor"; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 24; font.weight: Font.DemiBold }
                MouseArea { anchors.fill: parent; onClicked: p.sonucYaz("dokunmatik", false) }
            }
        }
    }

    // ── Ekran renkleri: tam ekran düz renkler; dokununca sonraki ──
    Component {
        id: renklerT
        Rectangle {
            id: rk
            readonly property var renk: ["#FFFFFF", "#000000", "#FF0000", "#00FF00", "#0000FF", "#808080"]
            readonly property var ad: ["Beyaz", "Siyah", "Kırmızı", "Yeşil", "Mavi", "Gri"]
            property int i: 0
            color: i < renk.length ? renk[i] : "#000000"
            MouseArea { anchors.fill: parent; enabled: rk.i < rk.renk.length; onClicked: rk.i++ }
            Text {
                visible: rk.i < rk.renk.length
                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 30
                text: rk.i === 0 ? "Ekranda farklı renkte nokta ya da leke var mı bakın. Sonraki renk için dokunun." : (rk.ad[rk.i] + " · " + (rk.i + 1) + " / " + rk.renk.length)
                color: rk.i === 0 || rk.i === 3 ? "#808080" : "#9A9A9A"; font.family: Tema.yazi; font.pixelSize: 22; opacity: 0.8
            }
            Column {
                visible: rk.i >= rk.renk.length
                anchors.centerIn: parent; width: parent.width - 120; spacing: 40
                Baslik { ad: "Bütün renkler düzgün müydü?"; aciklama: "Hiçbir renkte farklı renkte bir nokta, çizgi ya da leke görmediyseniz ekran sağlam." }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 24
                    Buton { yazi: "Yeniden Göster"; onTiklandi: rk.i = 0 }
                    Buton { yazi: "Sorun Vardı"; tur: 2; onTiklandi: p.sonucYaz("renkler", false) }
                    Buton { yazi: "Düzgündü"; tur: 3; onTiklandi: p.sonucYaz("renkler", true) }
                }
            }
        }
    }

    // ── Ekran ışığı: %5 → %100 yavaşça, sonra eski değer ──
    Component {
        id: parlaklikT
        Item {
            id: pk
            property int eski: Donanim.parlaklik()
            property int deger: 5
            property bool bitti: false
            Component.onCompleted: if (eski < 0) bitti = true
            Component.onDestruction: if (eski > 0) Donanim.parlaklikAyarla(eski)
            Timer {
                running: !pk.bitti; repeat: true; interval: 60
                onTriggered: { pk.deger += 1; Donanim.parlaklikAyarla(pk.deger); if (pk.deger >= 100) { pk.bitti = true; Donanim.parlaklikAyarla(pk.eski) } }
            }
            Column {
                anchors.centerIn: parent; width: parent.width - 160; spacing: 40
                Baslik { ad: pk.eski < 0 ? "Ekran ışığı ayarlanamıyor" : pk.bitti ? "Ekran ışığı düzgün değişti mi?" : "Ekran ışığı artıyor…"
                         aciklama: pk.eski < 0 ? "Bu aygıtta ekran ışığına erişilemedi." : "Ekran karanlıktan en aydınlığa yavaşça, titremeden ve kararmadan geçmeli." }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter; width: parent.width * 0.6; height: 16; radius: 8; color: "#2C2C2E"; visible: pk.eski >= 0
                    Rectangle { width: parent.width * pk.deger / 100; height: parent.height; radius: 8; color: Tema.sari }
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 24; visible: pk.bitti
                    Buton { yazi: "Yeniden"; visible: pk.eski >= 0; onTiklandi: { pk.deger = 5; pk.bitti = false } }
                    Buton { yazi: "Hayır"; tur: 2; onTiklandi: p.sonucYaz("parlaklik", false) }
                    Buton { yazi: "Evet"; tur: 3; visible: pk.eski >= 0; onTiklandi: p.sonucYaz("parlaklik", true) }
                }
            }
        }
    }

    // ── Tuşlar: ses açma ve kısma (güç tuşu ekranı kapattığı için kurtarmadaki testte denenir) ──
    Component {
        id: tuslarT
        Item {
            id: tk
            property var basildi: ({})
            readonly property bool okunur: Donanim.tusOkunabilir()
            Component.onCompleted: Donanim.tusDinle(true)
            Component.onDestruction: Donanim.tusDinle(false)
            Connections {
                target: Donanim
                function onTus(ad) {
                    if (ad === "guc") return
                    var b = Object.assign({}, tk.basildi); b[ad] = true; tk.basildi = b
                    if (b.ses_artir && b.ses_azalt) bitti.start()
                }
            }
            Timer { id: bitti; interval: 700; onTriggered: p.sonucYaz("tuslar", true) }
            Column {
                anchors.centerIn: parent; width: parent.width - 160; spacing: 48
                Baslik { ad: "Tuşlara sırayla basın"
                         aciklama: tk.okunur ? "Ses açma ve ses kısma tuşlarına basın; basılan tuş yeşile döner. Güç tuşu ekranı kapattığı için Kurtarmada Test Et ile denenir."
                                             : "Tuşlar okunamıyor (izin yok)." }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 40
                    Repeater {
                        model: [{ k: "ses_artir", ad: "Ses Açma", s: 0xF075D }, { k: "ses_azalt", ad: "Ses Kısma", s: 0xF075E }]
                        Rectangle {
                            required property var modelData
                            width: 300; height: 220; radius: 32
                            color: tk.basildi[modelData.k] ? Tema.yesil : "#1C1C1E"
                            Behavior on color { ColorAnimation { duration: 150 } }
                            Column {
                                anchors.centerIn: parent; spacing: 12
                                Ikon { anchors.horizontalCenter: parent.horizontalCenter; kod: modelData.s; font.pixelSize: 72 }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.ad; color: "white"; font.family: Tema.yazi; font.pixelSize: 28; font.weight: Font.DemiBold }
                            }
                        }
                    }
                }
                Buton { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Bir tuş çalışmıyor"; tur: 2; onTiklandi: p.sonucYaz("tuslar", false) }
            }
        }
    }

    // ── Hoparlör ──
    Component {
        id: hoparlorT
        Item {
            id: hk
            property int durum: 0     // 0 çalıyor, 1 bitti, 2 çalınamadı
            Component.onCompleted: Donanim.sesCal()
            Connections { target: Donanim; function onSesBitti(ok) { hk.durum = ok ? 1 : 2 } }
            Column {
                anchors.centerIn: parent; width: parent.width - 160; spacing: 48
                Baslik { ad: hk.durum === 0 ? "Ses çalınıyor…" : hk.durum === 2 ? "Ses çalınamadı" : "Üç ton duydunuz mu?"
                         aciklama: "Önce sol, sonra sağ hoparlörden, en son ikisinden birden birer ton çalınır. Ses kısıksa açın." }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 24; visible: hk.durum !== 0
                    Buton { yazi: "Yeniden Çal"; onTiklandi: { hk.durum = 0; Donanim.sesCal() } }
                    Buton { yazi: "Duymadım"; tur: 2; onTiklandi: p.sonucYaz("hoparlor", false) }
                    Buton { yazi: "Duydum"; tur: 3; visible: hk.durum === 1; onTiklandi: p.sonucYaz("hoparlor", true) }
                }
            }
        }
    }

    // ── Mikrofon ──
    Component {
        id: mikrofonT
        Item {
            id: mk
            property string durum: ""
            property int seviye: 0
            Connections {
                target: Donanim
                function onMikrofon(j) { var v = JSON.parse(j); mk.durum = v.durum; if (v.seviye !== undefined) mk.seviye = v.seviye }
            }
            Column {
                anchors.centerIn: parent; width: parent.width - 160; spacing: 40
                Baslik {
                    ad: mk.durum === "kaydediyor" ? "Konuşun… (4 saniye)" : mk.durum === "caliyor" ? "Kaydınız çalınıyor…"
                        : mk.durum === "bitti" ? (mk.seviye < 2 ? "Ses alınamadı" : "Sesinizi duydunuz mu?")
                        : mk.durum === "hata" ? "Kayıt alınamadı" : "Mikrofon"
                    aciklama: mk.durum === "bitti" && mk.seviye < 2 ? "Kayıt sessiz geldi: mikrofon çalışmıyor olabilir ya da kapalı olabilir."
                              : "Başlat'a dokunup birkaç kelime söyleyin; kayıt hemen geri çalınır."
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter; width: parent.width * 0.6; height: 16; radius: 8; color: "#2C2C2E"
                    visible: mk.durum === "caliyor" || mk.durum === "bitti"
                    Rectangle { width: parent.width * mk.seviye / 100; height: parent.height; radius: 8; color: mk.seviye < 2 ? Tema.kirmizi : Tema.yesil }
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 24
                    visible: mk.durum !== "kaydediyor" && mk.durum !== "caliyor"
                    Buton { yazi: mk.durum === "" ? "Başlat" : "Yeniden Kaydet"; tur: mk.durum === "" ? 1 : 0; onTiklandi: Donanim.mikrofonDene() }
                    Buton { yazi: "Çalışmıyor"; tur: 2; visible: mk.durum !== ""; onTiklandi: p.sonucYaz("mikrofon", false) }
                    Buton { yazi: "Duydum"; tur: 3; visible: mk.durum === "bitti" && mk.seviye >= 2; onTiklandi: p.sonucYaz("mikrofon", true) }
                }
            }
        }
    }

    // ── Titreşim ──
    Component {
        id: titresimT
        Item {
            Component.onCompleted: desen.start()
            SequentialAnimation {
                id: desen
                ScriptAction { script: Donanim.titres(150) } PauseAnimation { duration: 500 }
                ScriptAction { script: Donanim.titres(150) } PauseAnimation { duration: 500 }
                ScriptAction { script: Donanim.titres(700) }
            }
            Column {
                anchors.centerIn: parent; width: parent.width - 160; spacing: 48
                Baslik { ad: "Titreşimi hissettiniz mi?"; aciklama: "İki kısa, bir uzun titreşim." }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 24
                    Buton { yazi: "Yeniden"; onTiklandi: desen.restart() }
                    Buton { yazi: "Hissetmedim"; tur: 2; onTiklandi: p.sonucYaz("titresim", false) }
                    Buton { yazi: "Hissettim"; tur: 3; onTiklandi: p.sonucYaz("titresim", true) }
                }
            }
        }
    }

    // ── Algılayıcılar: var olan her algılayıcıdan değişiklik gelince geçer ──
    Component {
        id: algilayiciT
        Item {
            id: ak
            property var var_: ({})       // ivme, isik, yakinlik, pusula → true
            property var deger: ({})
            property var degisti: ({})
            property bool algiYok: false
            readonly property var bekleyen: Object.keys(var_).filter(function (k) { return k !== "pusula" && !degisti[k] })
            Component.onCompleted: Donanim.algilayiciDinle(true)
            Component.onDestruction: Donanim.algilayiciDinle(false)
            Connections {
                target: Donanim
                function onAlgilayici(tur, d) {
                    if (tur === "yok") { ak.algiYok = true; return }
                    var k = tur.replace("_var", "")
                    var v = Object.assign({}, ak.var_); v[k] = true; ak.var_ = v
                    var dd = Object.assign({}, ak.deger); dd[k] = d; ak.deger = dd
                    if (tur.indexOf("_var") < 0) { var g = Object.assign({}, ak.degisti); g[k] = true; ak.degisti = g }
                    if (Object.keys(ak.var_).length && ak.bekleyen.length === 0) bitti.start()
                }
            }
            Timer { id: bitti; interval: 900; onTriggered: if (ak.bekleyen.length === 0) p.sonucYaz("algilayici", true) }
            readonly property var adlar: ({ ivme: "Yön (ivmeölçer)", isik: "Ortam ışığı", yakinlik: "Yakınlık", pusula: "Pusula" })
            readonly property var ipucu: ({ ivme: "Tableti çevirin", isik: "Ön kamerayı elinizle kapatıp açın", yakinlik: "Ön kameranın yanını elinizle kapatın", pusula: "Ölçülmez" })
            function cevir(k, d) {
                if (k === "ivme") return ({ "normal": "Dik", "bottom-up": "Ters", "left-up": "Sola yatık", "right-up": "Sağa yatık", "undefined": "Belirsiz" })[d] || d
                if (k === "isik") return Math.round(parseFloat(String(d).replace(",", "."))) + " lüks"
                if (k === "yakinlik") return d === "1" ? "Yakın" : "Uzak"
                return d || "—"
            }
            Column {
                anchors.centerIn: parent; width: Math.min(parent.width - 160, 1100); spacing: 32
                Baslik { ad: ak.algiYok ? "Algılayıcılara ulaşılamadı" : "Algılayıcıları kımıldatın"
                         aciklama: ak.algiYok ? "Algılayıcı hizmeti çalışmıyor." : "Her satırdaki ipucunu yapın; değer değişen algılayıcı yeşile döner." }
                Repeater {
                    model: Object.keys(ak.var_)
                    Rectangle {
                        required property string modelData
                        width: parent.width; height: 96; radius: 24
                        color: ak.degisti[modelData] ? "#1530D158" : "#1C1C1E"
                        border.width: ak.degisti[modelData] ? 2 : 0; border.color: Tema.yesil
                        Text { x: 32; anchors.verticalCenter: parent.verticalCenter; text: ak.adlar[modelData] || modelData; color: "white"; font.family: Tema.yazi; font.pixelSize: 28; font.weight: Font.DemiBold }
                        Text { anchors.centerIn: parent; text: ak.degisti[modelData] ? "" : (ak.ipucu[modelData] || ""); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 22 }
                        Text { anchors.right: parent.right; anchors.rightMargin: 32; anchors.verticalCenter: parent.verticalCenter
                               text: ak.cevir(modelData, ak.deger[modelData]); color: ak.degisti[modelData] ? Tema.yesil : Tema.metin; font.family: Tema.yazi; font.pixelSize: 28 }
                    }
                }
                Buton { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Biri değişmiyor"; tur: 2; onTiklandi: p.sonucYaz("algilayici", false) }
            }
        }
    }

    // ── Wi-Fi ve Bluetooth: tarama; en az bir ağ/aygıt bulununca geçer ──
    component TaramaSayfa: Item {
        id: ts
        property string k
        property string ad
        property string bulunamadi
        property var liste: null
        property string hata: ""
        function tara() { ts.liste = null; ts.hata = ""; if (k === "wifi") Donanim.wifiTara(); else Donanim.btTara() }
        function geldi(j) { var v = JSON.parse(j); if (v.hata) ts.hata = v.hata; else ts.liste = v }
        Component.onCompleted: tara()
        Column {
            anchors.centerIn: parent; width: Math.min(parent.width - 160, 1100); spacing: 32
            Baslik { ad: ts.liste === null && !ts.hata ? ts.ad + " aranıyor…" : ts.hata ? ts.hata : ts.liste.length ? ts.liste.length + " " + (ts.k === "wifi" ? "ağ" : "aygıt") + " bulundu" : ts.bulunamadi
                     aciklama: ts.hata ? "Yeniden aramayı deneyin; sorun sürerse tableti yeniden başlatın." : ts.liste === null ? "Bu birkaç saniye sürer." : ts.liste && ts.liste.length ? (ts.k === "wifi" ? "Wi-Fi çalışıyor." : "Bluetooth çalışıyor.") : "Yakında açık bir " + (ts.k === "wifi" ? "Wi-Fi ağı" : "Bluetooth aygıtı") + " olduğundan emin olup yeniden arayın." }
            Column {
                width: parent.width; spacing: 8
                Repeater {
                    model: ts.liste ? ts.liste.slice(0, 5) : []
                    Rectangle {
                        required property var modelData
                        width: parent.width; height: 72; radius: 18; color: "#1C1C1E"
                        Text { x: 28; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 220; elide: Text.ElideRight; text: modelData.ad; color: "white"; font.family: Tema.yazi; font.pixelSize: 26 }
                        Text { anchors.right: parent.right; anchors.rightMargin: 28; anchors.verticalCenter: parent.verticalCenter
                               text: modelData.guc !== undefined ? "%" + modelData.guc : modelData.adres; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 22 }
                    }
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 24
                visible: ts.liste !== null || ts.hata !== ""
                Buton { yazi: "Yeniden Ara"; onTiklandi: ts.tara() }
                Buton { yazi: "Kaldı"; tur: 2; visible: !(ts.liste && ts.liste.length); onTiklandi: p.sonucYaz(ts.k, false) }
                Buton { yazi: "Geçti"; tur: 3; visible: !!(ts.liste && ts.liste.length); onTiklandi: p.sonucYaz(ts.k, true) }
            }
        }
    }
    Component { id: wifiT; TaramaSayfa { id: wt; k: "wifi"; ad: "Wi-Fi ağları"; bulunamadi: "Hiç ağ bulunamadı"
                                          Connections { target: Donanim; function onWifi(j) { wt.geldi(j) } } } }
    Component { id: bluetoothT; TaramaSayfa { id: btt; k: "bluetooth"; ad: "Bluetooth aygıtları"; bulunamadi: "Hiç aygıt bulunamadı"
                                               Connections { target: Donanim; function onBluetooth(j) { btt.geldi(j) } } } }

    // ── Pil ve şarj: şarj aletinin takılıp çıkarıldığı görülünce geçer ──
    Component {
        id: pilT
        Item {
            id: pl
            property var v: JSON.parse(Donanim.pil())
            property bool takildi: false
            property bool cikarildi: false
            property bool ilk: v.takili
            Timer {
                running: true; repeat: true; interval: 1000
                onTriggered: {
                    var y = JSON.parse(Donanim.pil())
                    if (y.takili !== pl.v.takili) { if (y.takili) pl.takildi = true; else pl.cikarildi = true }
                    pl.v = y
                    if (pl.takildi && pl.cikarildi) p.sonucYaz("pil", true)
                }
            }
            Column {
                anchors.centerIn: parent; width: Math.min(parent.width - 160, 1100); spacing: 36
                Baslik { ad: !pl.v.var ? "Pil bilgisi okunamadı" : "%" + pl.v.yuzde + " · " + ({ "Charging": "Şarj oluyor", "Discharging": "Pille çalışıyor", "Full": "Dolu", "Not charging": "Takılı, şarj olmuyor" }[pl.v.durum] || pl.v.durum)
                         aciklama: pl.v.takili ? "Şarj aletini çıkarın, sonra yeniden takın." : "Şarj aletini takın, sonra çıkarın." }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 20; visible: pl.v.var
                    Repeater {
                        model: [["Gerilim", pl.v.gerilim !== undefined ? pl.v.gerilim.toFixed(2).replace(".", ",") + " V" : "—"],
                                ["Sıcaklık", pl.v.sicaklik !== undefined ? pl.v.sicaklik.toFixed(1).replace(".", ",") + " °C" : "—"],
                                ["Akım", pl.v.akim !== undefined ? Math.round(pl.v.akim) + " mA" : "—"],
                                ["Sağlık", ({ "Good": "İyi", "Overheat": "Aşırı sıcak", "Dead": "Bozuk", "Cold": "Soğuk" }[pl.v.saglik] || pl.v.saglik || "—")]]
                        Rectangle {
                            required property var modelData
                            width: 230; height: 120; radius: 24; color: "#1C1C1E"
                            Column { anchors.centerIn: parent; spacing: 6
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[0]; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 20 }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[1]; color: "white"; font.family: Tema.yazi; font.pixelSize: 30; font.weight: Font.DemiBold } }
                        }
                    }
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 40
                    Repeater {
                        model: [["Takıldı", pl.takildi], ["Çıkarıldı", pl.cikarildi]]
                        Row { required property var modelData; spacing: 10
                            Ikon { kod: modelData[1] ? 0xF05E0 : 0xF0766; color: modelData[1] ? Tema.yesil : Tema.metin3; font.pixelSize: 34 }
                            Text { text: modelData[0]; color: modelData[1] ? "white" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 26; anchors.verticalCenter: parent.verticalCenter } }
                    }
                }
                Buton { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Şarj olmuyor"; tur: 2; onTiklandi: p.sonucYaz("pil", false) }
            }
        }
    }

    // ── USB: bilgisayara bağlıyken aygıt "yapılandırıldı" olur ──
    Component {
        id: usbT
        Item {
            id: uk
            property var v: JSON.parse(Donanim.usb())
            Timer { running: true; repeat: true; interval: 1000; onTriggered: { uk.v = JSON.parse(Donanim.usb()); if (uk.v.bagli) bitti.start() } }
            Timer { id: bitti; interval: 1200; onTriggered: p.sonucYaz("usb", true) }
            Column {
                anchors.centerIn: parent; width: parent.width - 160; spacing: 48
                Baslik { ad: uk.v.bagli ? "Bilgisayara bağlı" : "Tableti bilgisayara bağlayın"
                         aciklama: !uk.v.var ? "USB denetleyicisi bulunamadı." : uk.v.bagli ? "USB çalışıyor." : "USB kablosuyla bir bilgisayara takın; bilgisayar tableti tanıyınca test geçer." }
                Buton { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Bağlanmıyor"; tur: 2; visible: !uk.v.bagli; onTiklandi: p.sonucYaz("usb", false) }
            }
        }
    }

    // ── Özet ──
    Item {
        anchors.fill: parent
        visible: p.aktif === -2
        Column {
            anchors.centerIn: parent; width: Math.min(parent.width - 120, 1200); spacing: 36
            Ikon { anchors.horizontalCenter: parent.horizontalCenter; kod: p.sayi("kaldi") ? 0xF0026 : 0xF05E0
                   color: p.sayi("kaldi") ? Tema.turuncu : Tema.yesil; font.pixelSize: 110 }
            Baslik { ad: p.sayi("kaldi") ? p.sayi("kaldi") + " testte sorun var" : "Bütün testler geçti"
                     aciklama: p.sayi("gecti") + " geçti, " + p.sayi("kaldi") + " kaldı, " + (p.testler.length - p.sayi("gecti") - p.sayi("kaldi")) + " denenmedi." }
            Flow {
                width: parent.width; spacing: 14
                Repeater {
                    model: p.testler
                    Rectangle {
                        required property var modelData
                        readonly property string s: p.sonuc[modelData.k] || ""
                        width: (parent.width - 28) / 3; height: 76; radius: 20; color: "#1C1C1E"
                        Ikon { x: 22; anchors.verticalCenter: parent.verticalCenter; kod: s === "gecti" ? 0xF05E0 : s === "kaldi" ? 0xF0159 : 0xF0766
                               color: s === "gecti" ? Tema.yesil : s === "kaldi" ? Tema.kirmizi : Tema.metin3; font.pixelSize: 34 }
                        Text { x: 72; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad; color: "white"; font.family: Tema.yazi; font.pixelSize: 24 }
                    }
                }
            }
            Buton { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Testlere Dön"; tur: 1; onTiklandi: p.aktif = -1 }
        }
    }
}
