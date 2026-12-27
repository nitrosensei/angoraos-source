import QtQuick
import Angora
import Angora.Memoji3B

// Memoji Stüdyosu (Mark 2, 3B): iOS Memoji düzenleyicisi gibi. Üstte canlı 3B önizleme, altta kategoriler
// (Ten, Saç Modeli, Kaşlar, Gözler, Kafa, Yaş, Burun, Ağız, Kulaklar, Sakal, Gözlük, Başlık), renk ve parça seçimi.
// Kamera şart değil: yoksa avatar boşta nefes alır, göz kırpar; ifadeler düğmelerle denenir.
// Kamera varsa (isteğe bağlı) avatar yüzünüzü canlı taklit eder.
// Kaydedince 14 ifadelik çıkartma seti şeffaf PNG olarak üretilir (emoji seçicideki Memoji sekmesi).
// Argüman: --duzenle N (kayıtlı N. Memoji'yi düzenle)
Pencere {
    id: p
    title: "Memoji Stüdyosu"
    width: 1000; height: 760
    minimumWidth: p.tabletKipi ? 0 : 820; minimumHeight: p.tabletKipi ? 0 : 660

    // Tablet (AngoraOS Mobile) ve küçük pencere: dokunmaya uygun düzen. Yatayda önizleme solda, seçenekler sağda
    // (iPadOS Memoji gibi); dikeyde önizleme üstte. Masaüstü penceresi eski düzenini korur.
    readonly property bool kompakt: p.tabletKipi || p.width < 820 || p.height < 660
    readonly property bool yan: p.kompakt && p.width > p.height
    readonly property int ustSerit: p.kompakt ? 70 : 0        // kompakt: Memoji'lerim satırı
    readonly property int altSerit: p.kompakt ? 104 : 0       // kompakt: kamera satırı + ifadeler

    property var liste: Emoji.memojiler()
    property int sira: -1
    property var m: onizleme.donustur({})
    property var ilkHal: null                  // Vazgeç için
    property string kat: "ten"
    property string secIfade: ""               // "" = boşta (nefes + göz kırpma)
    property bool ayna: false                  // kamera taklidi açık mı
    property string durumYazi: ""
    readonly property bool kameraVar: typeof Kamera !== "undefined" && Kamera !== null && Kamera.varMi()
    readonly property var vr: onizleme.veri

    readonly property var yok: [{ kod: "yok", ad: "Yok" }]
    readonly property var kategoriler: [
        { id: "hazir", ad: "Hazır Yüzler", secenek: onizleme.hazirYuzler, tum: true, yak: 1.15, odak: -0.15 },
        { id: "ten", ad: "Ten", renk: "ten", palet: onizleme.tenler },
        { id: "sac", ad: "Saç Modeli", alan: "sac", secenek: yok.concat(vr.saclar), renk: "sacRenk", palet: onizleme.saclar, yak: 1.3, odak: 0.06 },
        { id: "kas", ad: "Kaşlar", alan: "kas", secenek: vr.kaslar, renk: "kasRenk", palet: onizleme.saclar, sacla: true, yak: 2.2, odak: 0.24 },
        { id: "goz", ad: "Gözler", alan: "goz", secenek: onizleme.gozSekilleri, renk: "gozRenk", palet: onizleme.gozRenkleri, yak: 2.1, odak: 0.04 },
        { id: "kafa", ad: "Kafa", alan: "yuz", secenek: onizleme.yuzSekilleri, yak: 1.15, odak: -0.2, ek: true },
        { id: "yas", ad: "Yaş", alan: "yas", secenek: onizleme.yaslar, yak: 1.15, odak: -0.15 },
        { id: "burun", ad: "Burun", alan: "burun", secenek: onizleme.burunlar, yak: 2.2, odak: -0.16, bas: { yaw: 18, pitch: -4 } },
        { id: "agiz", ad: "Ağız", alan: "agiz", secenek: onizleme.agizlar, renk: "dudakRenk", palet: onizleme.dudaklar, yak: 2.2, odak: -0.42 },
        { id: "kulak", ad: "Kulaklar", alan: "kulak", secenek: vr.kulaklar, yak: 1.25, odak: -0.05, bas: { yaw: -62 } },
        { id: "sakal", ad: "Sakal ve Bıyık", alan: "sakal", secenek: yok.concat(vr.sakallar), renk: "sacRenk", palet: onizleme.saclar, yak: 1.6, odak: -0.42 },
        { id: "gozluk", ad: "Gözlük", alan: "gozluk", secenek: yok.concat(vr.gozlukler), renk: "gozlukRenk", palet: onizleme.gozlukRenkleri, yak: 2.0, odak: 0.02 },
        { id: "baslik", ad: "Başlık", alan: "baslik", secenek: yok.concat(vr.basliklar), renk: "baslikRenk", palet: onizleme.baslikRenkleri, yak: 0.95, odak: 0.05 },
        { id: "makyaj", ad: "Makyaj ve Küpe", alan: "kupe", secenek: onizleme.kupeler, yak: 1.5, odak: -0.05, bas: { yaw: -40 }, makyaj: true },
        { id: "kiyafet", ad: "Kıyafet", alan: "kiyafet", secenek: vr.kiyafetler || [], renk: "kiyafetRenk", palet: onizleme.kiyafetRenkleri, yak: 0.8, odak: -0.55 }
    ]
    readonly property var aktif: kategoriler.filter(function (k) { return k.id === p.kat })[0]

    // Hazır yüz: tümüyle yeni ayar (kimlik korunur, sonra her parça serbestçe değişir)
    function hazirIle(a, kod) { var y = onizleme.donustur(Object.assign({ surum: 3 }, a)); if (p.m.kimlik) y.kimlik = p.m.kimlik; if (kod) y.hazir = kod; return y }
    function inceAyarla(kod, d) { var i = Object.assign({}, p.m.ince || {}); i[kod] = Math.round(d * 100) / 100; if (Math.abs(i[kod]) < 0.03) delete i[kod]; p.ayarla("ince", i) }
    function ayarla(alan, deger) { var y = Object.assign({}, p.m); y[alan] = deger; p.m = y }
    function ile(alan, deger) { var y = Object.assign({}, p.m); y[alan] = deger; return y }
    function yeniKimlik() { return "m" + Date.now().toString(36) + Math.floor(Math.random() * 1296).toString(36) }

    function ac(n) {
        p.liste = Emoji.memojiler()
        if (n >= 0 && n < p.liste.length) { p.sira = n; p.m = onizleme.donustur(p.liste[n]) }
        else { p.sira = -1; p.m = onizleme.donustur({}) }
        p.ilkHal = p.m
    }
    function kaydet() {
        var y = Object.assign({}, p.m)
        if (!y.kimlik) y.kimlik = yeniKimlik()
        y.surum = 3
        var l = p.liste.slice()
        if (p.sira >= 0 && p.sira < l.length) l[p.sira] = y
        else { l.push(y); p.sira = l.length - 1 }
        Emoji.memojiKaydet(l)
        p.liste = l; p.m = y; p.ilkHal = y
        cikartmalariUret(y)
    }
    function sil() {
        if (p.sira < 0) return
        var l = p.liste.slice(), eski = l[p.sira]
        l.splice(p.sira, 1)
        Emoji.memojiKaydet(l)
        if (eski && eski.kimlik) Emoji.cikartmalariSil(eski.kimlik)
        p.ac(l.length ? 0 : -1)
    }
    function cikartmalariUret(y) {
        var l = onizleme.ifadeListesi
        if (p.hazirResim) { p.durumYazi = "Kaydedildi"; p.kucuklerYenile++; return }   // tablet: 3B çıkartma çizilmez
        p.durumYazi = "Çıkartmalar hazırlanıyor…"
        for (var i = 0; i < l.length; i++) {
            (function (ad, son) {
                cizici.iste({ ayar: y, ifade: ad, boyut: 320, yol: Emoji.cikartmaYolu(y.kimlik, ad),
                              sonra: function () { if (son) { p.durumYazi = "Kaydedildi · " + l.length + " çıkartma hazır"; p.kucuklerYenile++ } } })
            })(l[i][0], i === l.length - 1)
        }
    }
    function profilResmi(kapat) {
        if (p.hazirResim) {
            // Tablet: Memoji'nin hazır yüzünün önceden çizilmiş resmi (boş resim asla yazılmaz)
            var yol = "/usr/share/angora/memoji3b/hazir/" + p.enYakinHazir(p.m) + "/profil.png"
            var ok = !cekim.bosMu(yol) && Emoji.profilResmiYap(yol)
            if (ok && kapat) { p.durumYazi = "Hesap resminiz güncellendi"; kapatZaman.start() }
            else iletisim.bilgi(ok ? "Profil resmi güncellendi" : "Profil resmi kaydedilemedi", "")
            return
        }
        cizici.iste({ ayar: p.m, ifade: "gulumse", boyut: 512, yol: Emoji.gecici(),
                      sonra: function (yol) {
                          var ok = yol !== "" && Emoji.profilResmiYap(yol)
                          if (ok && kapat) { p.durumYazi = "Hesap resminiz güncellendi"; kapatZaman.start() }
                          else iletisim.bilgi(ok ? "Profil resmi güncellendi" : "Profil resmi kaydedilemedi", "")
                      } })
    }
    // --profil (Ayarlar > Hesap): "Bitti" Memoji'yi kaydeder, hesap resmi yapar ve pencereyi kapatır
    readonly property bool profilKipi: Uyg.argumanlar.indexOf("--profil") >= 0
    Timer { id: kapatZaman; interval: 900; onTriggered: p.close() }
    property int kucuklerYenile: 0
    readonly property string basHarfler: {
        var ad = (typeof Sistem !== "undefined" && Sistem !== null && Sistem.durum.tamAd) ? String(Sistem.durum.tamAd) : ""
        var l = ad.trim().split(/\s+/).filter(function (x) { return x.length })
        return l.length ? (l[0][0] + (l.length > 1 ? l[l.length - 1][0] : "")).toLocaleUpperCase("tr") : "M"
    }
    // Seçenek alanında sola/sağa kaydırınca bir sonraki/önceki kategori (iOS gibi)
    function katKaydir(yon) {
        var i = 0
        for (var j = 0; j < p.kategoriler.length; j++) if (p.kategoriler[j].id === p.kat) i = j
        var y = Math.max(0, Math.min(p.kategoriler.length - 1, i + yon))
        if (y === i) return
        p.kat = p.kategoriler[y].id
        secenekAlani.contentY = 0
        katGecis.yon = yon; katGecis.restart()
    }
    // Burun ve kulak sekmelerinde önizleme yana döner (iOS gibi)
    onKatChanged: if (!p.ayna && p.secIfade === "") onizleme.bas = (p.aktif && p.aktif.bas) ? { yaw: p.aktif.bas.yaw * 0.7 } : ({})

    Component.onCompleted: {
        var i = Uyg.argumanlar.indexOf("--duzenle")
        p.ac(i >= 0 ? parseInt(Uyg.argumanlar[i + 1]) : -1)
        if (p.sira < 0) p.kat = "hazir"          // yeni Memoji: önce hazır yüzlerden biri seçilir
        var k = Uyg.argumanlar.indexOf("--kategori")          // ör. --kategori sac
        if (k >= 0) p.kat = Uyg.argumanlar[k + 1]
        if (Uyg.argumanlar.indexOf("--canli") >= 0) Qt.callLater(p.kameraAc, true)   // doğrudan Canlı Taklit ile aç
        // Çıkartması eksik ya da boş (eski sürüm tablette saydam yazıyordu) kayıtlı Memoji'ler için yeniden üret
        for (var j = 0; j < p.liste.length; j++)
            if (!p.hazirResim && p.liste[j].kimlik && cekim.bosMu(Emoji.cikartmaYolu(p.liste[j].kimlik, "normal"))) p.cikartmalariUret(p.liste[j])
    }
    onClosing: if (p.kameraVar) Kamera.durdur()
    // Tablet: uygulama arka plana geçince kamera bırakılır (kamerayı aynı anda tek uygulama tutabilir)
    onActiveChanged: {
        if (!p.active && p.tabletKipi && p.ayna) p.kameraAc(false)
    }

    Connections {
        target: p.kameraVar ? Kamera : null
        ignoreUnknownSignals: true
        function onIfade(d) {
            if (!p.ayna || !d) return
            if (d.ifadeler) onizleme.ifadeler = d.ifadeler
            if (d.bas) onizleme.bas = d.bas
        }
        function onTahmin(t) {
            if (p.sira >= 0 || !t) return          // kayıtlı Memoji'yi kendiliğinden değiştirme
            var y = Object.assign({}, p.m)
            if (t.ten) y.ten = t.ten
            if (t.sac) y.sacRenk = t.sac
            p.m = y
        }
    }
    function kameraAc(ac) {
        if (!p.kameraVar) return
        if (ac) { p.ayna = true; p.secIfade = ""; Kamera.baslat() }
        else { p.ayna = false; Kamera.durdur(); p.ifadeSec(p.secIfade) }
    }
    function ifadeSec(ad) {
        p.secIfade = ad
        if (ad === "") { onizleme.ifadeler = ({}); onizleme.bas = ({}); onizleme.allikEk = 1 }
        else onizleme.ifadeUygula(ad)
    }
    readonly property bool yuzGoruluyor: p.kameraVar && p.ayna && Kamera.durum === "acik" && Kamera.yuzVar === true
    onYuzGoruluyorChanged: if (!yuzGoruluyor && p.ayna) { onizleme.ifadeler = ({}); onizleme.bas = ({}) }

    araclar: [
        Dugme { yazi: "İptal"; onTiklandi: { if (p.ilkHal) p.m = p.ilkHal; p.close() } },
        Dugme { yazi: "Profil Resmi Yap"; visible: !p.profilKipi; onTiklandi: p.profilResmi(false) },
        Dugme { yazi: p.profilKipi ? "Hesap Resmi Yap" : "Bitti"; birincil: true
                onTiklandi: { p.kaydet(); if (p.profilKipi) p.profilResmi(true) } }
    ]

    // ═══════════ Önizleme ═══════════
    Rectangle {
        id: sahne
        width: p.yan ? Math.round(Math.max(380, Math.min(470, parent.width * 0.45))) : parent.width
        height: p.yan ? parent.height : (p.kompakt ? Math.round(Math.max(380, Math.min(470, parent.height * 0.47))) : 352)
        // kompakt: önizleme Memoji'lerim satırı ile kamera/ifade satırları arasındaki alanı doldurur
        readonly property real onBoyut: p.kompakt ? Math.max(200, Math.min(width - 32, height - p.ustSerit - p.altSerit)) : 340
        gradient: Gradient {
            GradientStop { position: 0; color: Tema.koyu ? "#2A2A2F" : "#F4F5F8" }
            GradientStop { position: 1; color: Tema.koyu ? "#1B1B1F" : "#E4E6EC" }
        }
        // ışık halesi
        Rectangle {
            width: onizleme.width * 0.97; height: width; radius: width / 2; anchors.centerIn: onizleme
            color: "transparent"
            gradient: Gradient {
                GradientStop { position: 0; color: Tema.koyu ? "#3A3A42" : "#FFFFFF" }
                GradientStop { position: 1; color: Tema.koyu ? "#24242A" : "#E9EBF0" }
            }
        }
        Memoji3B {
            id: onizleme
            width: sahne.onBoyut; height: width
            anchors.horizontalCenter: parent.horizontalCenter
            y: p.kompakt ? p.ustSerit + Math.max(0, (sahne.height - p.ustSerit - p.altSerit - height) / 2) : 6
            ayar: p.m
            canli: !p.yuzGoruluyor && !Tema.hafif      // Hafif kip: boşta nefes alma/göz kırpma çizimi yok
            // Tablet (PowerVR GE8320): boşta 30 kare/sn; canlı taklitte kamera + yüz izleme işlemciyi, çizim GPU'yu
            // paylaşır → kenar yumuşatma kapanır, sahne yalnız yeni yüz verisi geldikçe (~15 kare/sn) çizilir
            kareAraligi: p.tabletKipi ? 33 : 0
            kenarYumusat: !(p.tabletKipi && p.ayna)
            Behavior on elYaw { enabled: !surukle.pressed; SpringAnimation { spring: 2.2; damping: 0.22 } }
        }
        // Fareyle sürükleyerek döndür; bırakınca yumuşakça öne döner
        MouseArea {
            id: surukle
            anchors.fill: onizleme; anchors.margins: 30
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property real basX: 0
            property real basYaw: 0
            onPressed: (f) => { basX = f.x; basYaw = onizleme.elYaw }
            onPositionChanged: (f) => { if (pressed) onizleme.elYaw = Math.max(-75, Math.min(75, basYaw + (f.x - basX) * 0.45)) }
            onReleased: onizleme.elYaw = 0
        }

        // Kompakt (tablet): kayıtlı Memoji'ler üstte tek satır, yana kaydırılır
        Flickable {
            visible: p.kompakt
            x: 16; y: 10; width: parent.width - 32; height: 56
            contentWidth: kSatir.width; clip: true; boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick
            Row {
                id: kSatir; spacing: 10; height: parent.height
                Repeater {
                    model: p.liste
                    Rectangle {
                        required property var modelData
                        required property int index
                        width: 52; height: 52; radius: 26; anchors.verticalCenter: parent.verticalCenter
                        color: Tema.koyu ? "#33333A" : "#FFFFFF"
                        border.width: p.sira === index ? 2.5 : 1
                        border.color: p.sira === index ? Tema.vurgu : Tema.cizgi
                        Image {
                            id: mjResim
                            anchors.fill: parent; anchors.margins: 3
                            source: Emoji ? p.memojiResmi(modelData, "normal") : ""
                            cache: false; asynchronous: true; smooth: true; mipmap: true
                            visible: status === Image.Ready
                        }
                        // resim yoksa baş harfler (boş daire kalmaz)
                        Text { anchors.centerIn: parent; text: p.basHarfler; visible: mjResim.status !== Image.Ready
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.DemiBold }
                        MouseArea { anchors.fill: parent; onClicked: p.ac(index) }
                    }
                }
                Rectangle {
                    width: 52; height: 52; radius: 26; anchors.verticalCenter: parent.verticalCenter
                    color: "transparent"
                    border.width: p.sira === -1 ? 2.5 : 1
                    border.color: p.sira === -1 ? Tema.vurgu : Tema.cizgi
                    Rectangle { anchors.centerIn: parent; width: 20; height: 2.5; radius: 1; color: Tema.metin2 }
                    Rectangle { anchors.centerIn: parent; width: 2.5; height: 20; radius: 1; color: Tema.metin2 }
                    MouseArea { anchors.fill: parent; onClicked: p.ac(-1) }
                }
                Rectangle {
                    visible: p.sira >= 0
                    width: silY.implicitWidth + 28; height: 36; radius: 18; anchors.verticalCenter: parent.verticalCenter
                    color: Tema.koyu ? "#34343A" : "#FFFFFF"; border.width: 1; border.color: Tema.cizgi
                    Text { id: silY; anchors.centerIn: parent; text: "Sil"; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 14 }
                    MouseArea { anchors.fill: parent
                                onClicked: iletisim.soru("Memoji silinsin mi?", "Bu Memoji ve çıkartmaları silinecek.", "Sil", function () { p.sil() }, { tehlike: true }) }
                }
            }
        }

        // Sol: kayıtlı Memoji'ler
        Column {
            visible: !p.kompakt
            x: 18; y: 16; spacing: 8; width: 150
            Text { text: "Memoji'lerim"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
            Flow {
                width: parent.width; spacing: 8
                Repeater {
                    model: p.liste
                    Rectangle {
                        required property var modelData
                        required property int index
                        width: 56; height: 56; radius: 28
                        color: Tema.koyu ? "#33333A" : "#FFFFFF"
                        border.width: p.sira === index ? 2.5 : 1
                        border.color: p.sira === index ? Tema.vurgu : Tema.cizgi
                        Image {
                            id: mjResim
                            anchors.fill: parent; anchors.margins: 3
                            source: Emoji ? p.memojiResmi(modelData, "normal") : ""
                            cache: false; asynchronous: true; smooth: true; mipmap: true
                            visible: status === Image.Ready
                        }
                        // resim yoksa baş harfler (boş daire kalmaz)
                        Text { anchors.centerIn: parent; text: p.basHarfler; visible: mjResim.status !== Image.Ready
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.DemiBold }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: p.ac(index) }
                    }
                }
                Rectangle {
                    width: 56; height: 56; radius: 28
                    color: yeniFare.containsMouse ? Tema.uzerinde : "transparent"
                    border.width: p.sira === -1 ? 2.5 : 1
                    border.color: p.sira === -1 ? Tema.vurgu : Tema.cizgi
                    // artı işareti (simge yazı tipine bağlı değil)
                    Rectangle { anchors.centerIn: parent; width: 20; height: 2.5; radius: 1; color: Tema.metin2 }
                    Rectangle { anchors.centerIn: parent; width: 2.5; height: 20; radius: 1; color: Tema.metin2 }
                    MouseArea { id: yeniFare; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: p.ac(-1) }
                }
            }
            Text {
                visible: p.sira >= 0
                text: "Bu Memoji'yi sil"; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: iletisim.soru("Memoji silinsin mi?", "Bu Memoji ve çıkartmaları silinecek.", "Sil", function () { p.sil() }, { tehlike: true }) }
            }
        }

        // Kompakt (tablet): Canlı Taklit tek satırda, ifadelerin üstünde
        Row {
            id: kKamera
            visible: p.kompakt
            x: 16; width: parent.width - 32; spacing: 12
            anchors.bottom: ifadeSerit.top; anchors.bottomMargin: 10
            Rectangle {
                id: kamDugme
                visible: p.kameraVar
                width: kdY.implicitWidth + 50; height: 40; radius: 20
                anchors.verticalCenter: parent.verticalCenter
                color: p.ayna ? Tema.yesil : (Tema.koyu ? "#34343A" : "#FFFFFF")
                border.width: p.ayna ? 0 : 1; border.color: Tema.cizgi
                Item {
                    x: 14; width: 20; height: 14; anchors.verticalCenter: parent.verticalCenter
                    Rectangle { width: 14; height: 12; y: 1; radius: 3; color: "transparent"; border.width: 1.6
                                border.color: p.ayna ? "white" : Tema.metin }
                    Rectangle { x: 13; y: 3; width: 6; height: 8; radius: 1.5; color: p.ayna ? "white" : Tema.metin }
                }
                Text { id: kdY; x: 40; anchors.verticalCenter: parent.verticalCenter
                       text: p.ayna ? "Canlı Taklidi Kapat" : "Canlı Taklit"
                       color: p.ayna ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                MouseArea { anchors.fill: parent; onClicked: p.kameraAc(!p.ayna) }
            }
            Rectangle {
                visible: p.kameraVar && p.ayna && Kamera.durum === "acik" && p.sira < 0 && Kamera.yuzVar === true
                width: renkY.implicitWidth + 28; height: 40; radius: 20; anchors.verticalCenter: parent.verticalCenter
                color: Tema.koyu ? "#34343A" : "#FFFFFF"; border.width: 1; border.color: Tema.cizgi
                Text { id: renkY; anchors.centerIn: parent; text: "Ten ve Saç Rengini Al"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14 }
                MouseArea { anchors.fill: parent; onClicked: Kamera.yenidenTahmin() }
            }
            Text {
                width: parent.width - (kamDugme.visible ? kamDugme.width + 12 : 0); anchors.verticalCenter: parent.verticalCenter
                visible: text !== "" && !(p.ayna && Kamera.durum === "acik" && Kamera.yuzVar === true && p.sira < 0)
                wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                text: p.durumYazi !== "" ? p.durumYazi
                    : !p.kameraVar ? "Memoji'nizi aşağıdaki seçeneklerle oluşturun; ifadeleri düğmelerle deneyin."
                    : !p.ayna ? "Memoji yüz ifadelerinizi ön kamerayla canlı taklit eder. Görüntü kaydedilmez."
                    : Kamera.durum === "aciliyor" ? "Kamera açılıyor…"
                    : Kamera.durum === "acik" ? (Kamera.yuzVar ? "Yüzünüz izleniyor" : "Yüzünüzü ön kameraya gösterin")
                    : (Kamera.ileti || "Kamera kullanılamıyor; elle devam edebilirsiniz.")
            }
        }

        // Sağ: kamera (isteğe bağlı) ve durum
        Column {
            visible: !p.kompakt
            anchors.right: parent.right; anchors.rightMargin: 18; y: 16; spacing: 10; width: 190
            Rectangle {
                width: parent.width; height: kd.implicitHeight + 18; radius: 10
                color: p.ayna && Kamera.durum === "acik" ? Qt.rgba(0.19, 0.82, 0.35, 0.14) : (Tema.koyu ? "#2E2E34" : "#FFFFFF")
                border.color: Tema.cizgi
                Column {
                    id: kd; x: 10; y: 9; width: parent.width - 20; spacing: 8
                    Row {
                        spacing: 8
                        // kamera çizimi (simge temasına bağlı değil)
                        Item {
                            width: 20; height: 14; anchors.verticalCenter: parent.verticalCenter
                            Rectangle { width: 14; height: 12; y: 1; radius: 3; color: "transparent"; border.width: 1.6
                                        border.color: p.ayna ? Tema.yesil : Tema.metin2 }
                            Rectangle { x: 13; y: 3; width: 6; height: 8; radius: 1.5; color: p.ayna ? Tema.yesil : Tema.metin2 }
                        }
                        Text { text: "Canlı Taklit"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                    }
                    Text {
                        width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                        text: !p.kameraVar ? "Kamera bulunamadı. Memoji'nizi aşağıdan elle oluşturun; ifadeleri düğmelerle deneyin."
                            : !p.ayna ? "Kamerayı açarsanız Memoji yüz ifadelerinizi canlı taklit eder. Görüntü kaydedilmez."
                            : Kamera.durum === "aciliyor" ? "Kamera açılıyor…"
                            : Kamera.durum === "acik" ? (Kamera.yuzVar ? "Yüzünüz izleniyor (" + Math.round(Kamera.fps || 0) + " kare/sn)" : "Yüzünüzü kameraya gösterin")
                            : (Kamera.ileti || "Kamera kullanılamıyor; elle devam edebilirsiniz.")
                    }
                    Dugme {
                        visible: p.kameraVar
                        yazi: p.ayna ? "Kamerayı Kapat" : "Kamerayı Aç"
                        onTiklandi: p.kameraAc(!p.ayna)
                    }
                    Dugme {
                        visible: p.kameraVar && p.ayna && Kamera.durum === "acik" && p.sira < 0
                        yazi: "Ten ve Saç Rengini Al"
                        onTiklandi: Kamera.yenidenTahmin()
                    }
                }
            }
            Text { width: parent.width; wrapMode: Text.WordWrap; text: p.durumYazi; visible: text !== ""
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
        }

        // İfade düğmeleri
        Flickable {
            id: ifadeSerit
            anchors.bottom: parent.bottom; anchors.bottomMargin: 10
            x: 16; width: parent.width - 32; height: p.kompakt ? 40 : 30
            contentWidth: ifadeSatir.width; clip: true; boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick
            Row {
                id: ifadeSatir; spacing: p.kompakt ? 8 : 6
                Repeater {
                    model: [["", "Boşta"]].concat(onizleme.ifadeListesi)
                    Rectangle {
                        required property var modelData
                        readonly property bool secili: !p.ayna && p.secIfade === modelData[0]
                        width: it.implicitWidth + (p.kompakt ? 30 : 22); height: p.kompakt ? 38 : 28; radius: height / 2
                        color: secili ? Tema.vurgu : (Tema.koyu ? "#34343A" : "#FFFFFF")
                        border.width: secili ? 0 : 1; border.color: Tema.cizgi
                        Text { id: it; anchors.centerIn: parent; font.family: Tema.yazi; font.pixelSize: p.kompakt ? 14 : 12
                               text: modelData[1]
                               color: parent.secili ? "white" : Tema.metin }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { if (p.ayna) p.kameraAc(false); p.ifadeSec(modelData[0]) } }
                    }
                }
            }
        }
        Rectangle { visible: !p.yan; width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
        Rectangle { visible: p.yan; width: 1; height: parent.height; anchors.right: parent.right; color: Tema.cizgi }
    }

    // ═══════════ Kategori sekmeleri ═══════════
    Flickable {
        id: sekmeler
        y: p.yan ? 0 : sahne.height
        x: (p.yan ? sahne.width : 0) + 12
        width: parent.width - x - 12; height: p.kompakt ? 52 : 46
        Behavior on contentX { enabled: p.kompakt; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        contentWidth: sekmeSatir.width; clip: true; boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick
        Row {
            id: sekmeSatir; height: parent.height
            Repeater {
                model: p.kategoriler
                Item {
                    required property var modelData
                    readonly property bool secili: p.kat === modelData.id
                    width: st.implicitWidth + 26; height: sekmeler.height
                    // seçilen sekme (kaydırarak geçişte de) şeridin görünen kısmına gelir
                    // (yalnız dışarıda kalıyorsa; açılışta yerleşim bitince — ilk sekmeler görünür başlar)
                    function gorunur() {
                        if (!secili) return
                        var sol = x - 24, sag = x + width + 24
                        if (sol < sekmeler.contentX) sekmeler.contentX = Math.max(0, sol)
                        else if (sag > sekmeler.contentX + sekmeler.width)
                            sekmeler.contentX = Math.min(Math.max(0, sekmeler.contentWidth - sekmeler.width), sag - sekmeler.width)
                    }
                    onSeciliChanged: Qt.callLater(gorunur)
                    Text { id: st; anchors.centerIn: parent; text: modelData.ad; font.family: Tema.yazi; font.pixelSize: p.kompakt ? 15 : 14
                           font.weight: parent.secili ? Font.Bold : Font.Normal
                           color: parent.secili ? Tema.metin : Tema.metin2 }
                    Rectangle { anchors.bottom: parent.bottom; anchors.bottomMargin: 6; anchors.horizontalCenter: parent.horizontalCenter
                                width: st.implicitWidth; height: 3; radius: 1.5; color: Tema.vurgu; visible: parent.secili }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: p.kat = modelData.id }
                }
            }
        }
    }
    Rectangle { y: sekmeler.y + sekmeler.height; x: p.yan ? sahne.width + 1 : 0; width: parent.width - x; height: 1; color: Tema.cizgi; opacity: 0.6 }

    // ═══════════ Seçenekler ═══════════
    Flickable {
        id: secenekAlani
        y: sekmeler.y + sekmeler.height + 1
        x: p.yan ? sahne.width + 1 : 0
        width: parent.width - x; height: parent.height - y
        contentHeight: icerik.height + 28; clip: true; boundsBehavior: Flickable.StopAtBounds
        // Sola/sağa kaydırma: sonraki/önceki kategori (dikey kaydırma seçenekleri gezdirir)
        DragHandler {
            enabled: p.kompakt
            target: null; yAxis.enabled: false
            property real dx: 0
            onActiveTranslationChanged: dx = activeTranslation.x
            onActiveChanged: if (!active && Math.abs(dx) > 70) p.katKaydir(dx < 0 ? 1 : -1)
        }
        SequentialAnimation {
            id: katGecis
            property int yon: 1
            ParallelAnimation {
                NumberAnimation { target: icerik; property: "x"; from: 20 + 48 * katGecis.yon; to: 20; duration: 240; easing.type: Easing.OutCubic }
                NumberAnimation { target: icerik; property: "opacity"; from: 0.2; to: 1; duration: 200 }
            }
        }
        Column {
            id: icerik
            x: 20; y: 14; width: parent.width - 40; spacing: p.kompakt ? 16 : 14

            // Renkler
            Flow {
                width: parent.width; spacing: p.kompakt ? 14 : 10
                visible: !!p.aktif.renk
                // Kaşlar: "saçla aynı"
                Rectangle {
                    visible: p.aktif.sacla === true
                    width: p.kompakt ? 46 : 34; height: width; radius: width / 2
                    color: onizleme.sacRengi
                    border.width: (p.m.kasRenk === undefined || p.m.kasRenk < 0) ? 3 : 1
                    border.color: (p.m.kasRenk === undefined || p.m.kasRenk < 0) ? Tema.vurgu : Tema.cizgi
                    Text { anchors.centerIn: parent; text: "="; color: "white"; font.pixelSize: 14; font.bold: true; style: Text.Outline; styleColor: "#60000000" }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: p.ayarla("kasRenk", -1) }
                }
                Repeater {
                    model: p.aktif.palet || []
                    Rectangle {
                        required property var modelData
                        required property int index
                        readonly property bool secili: p.m[p.aktif.renk] === index || p.m[p.aktif.renk] === modelData
                        width: p.kat === "ten" ? (p.kompakt ? 56 : 46) : (p.kompakt ? 46 : 34); height: width; radius: width / 2
                        color: modelData
                        border.width: secili ? 3 : 1
                        border.color: secili ? Tema.vurgu : Tema.cizgi
                        Rectangle { anchors.fill: parent; anchors.margins: 3; radius: width / 2; color: "transparent"
                                    border.width: parent.secili ? 2 : 0; border.color: Tema.zemin }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: p.ayarla(p.aktif.renk, index) }
                    }
                }
            }

            // Ten: sıcak / soğuk ince ayar
            Row {
                visible: p.kat === "ten"
                spacing: 12; width: parent.width
                Text { text: "Soğuk"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                Kaydirici {
                    width: Math.min(360, parent.width - 120); anchors.verticalCenter: parent.verticalCenter
                    deger: ((p.m.tenAyar || 0) + 1) / 2
                    onBirakildi: (d) => p.ayarla("tenAyar", Math.round((d * 2 - 1) * 100) / 100)
                    onSurukleniyor: (d) => p.ayarla("tenAyar", Math.round((d * 2 - 1) * 100) / 100)
                }
                Text { text: "Sıcak"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
            }

            // Parçalar: her biri mevcut karakter üzerinde küçük 3B görüntü (3 sütun; sırayla tek çiziciyle üretilir)
            Grid {
                id: izgara
                columns: 3; columnSpacing: 12; rowSpacing: 12
                readonly property real hucre: Math.floor((parent.width - 24) / 3)
                visible: !!p.aktif.secenek
                Repeater {
                    model: p.aktif.secenek || []
                    Rectangle {
                        id: kart
                        required property var modelData
                        readonly property bool secili: !p.aktif.tum && p.m[p.aktif.alan] === modelData.kod
                        readonly property var ayarIle: p.aktif.tum ? p.hazirIle(modelData.a, modelData.kod) : p.ile(p.aktif.alan, modelData.kod)
                        readonly property string anahtar: JSON.stringify([p.aktif.id, ayarIle, p.kucuklerYenile])
                        width: izgara.hucre; height: Math.min(izgara.hucre, 190) + 28; radius: 14
                        color: Tema.koyu ? "#2A2A2F" : "#FFFFFF"
                        border.width: secili ? 3 : 1
                        border.color: secili ? Tema.vurgu : Tema.cizgi
                        Image {
                            width: Math.min(izgara.hucre, 190) - 12; height: width
                            anchors.horizontalCenter: parent.horizontalCenter; y: 6
                            fillMode: Image.PreserveAspectFit
                            id: kartResim
                            source: p.hazirResim ? p.kartResmi(p.aktif, modelData) : (cizici.resimler[kart.anahtar] || "")
                            smooth: true; mipmap: true
                        }
                        // yüklenirken yumuşak yer tutucu
                        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 30; width: 64; height: 64; radius: 32; color: Tema.cizgi; opacity: 0.35
                                    visible: p.hazirResim ? kartResim.status !== Image.Ready : !cizici.resimler[kart.anahtar] }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 8; width: parent.width - 10
                               horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                               text: modelData.ad; color: kart.secili ? Tema.metin : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: p.aktif.tum ? (p.m = kart.ayarIle) : p.ayarla(p.aktif.alan, modelData.kod) }
                        function iste() {
                            cizici.iste({ anahtar: anahtar, ayar: ayarIle, ifade: p.aktif.id === "goz" ? "normal" : "gulumse",
                                          yak: p.aktif.yak || 1, odak: p.aktif.odak, bas: p.aktif.bas || {}, boyut: 300 })
                        }
                        onAnahtarChanged: iste()
                        Component.onCompleted: iste()
                    }
                }
            }

            // Kafa: ek ayrıntılar
            Grup {
                width: Math.min(parent.width, 520); visible: p.aktif.ek === true
                Satir { baslik: "Allık"; Anahtar { acik: p.m.allik !== false; onDegisti: (x) => p.ayarla("allik", x) } }
                Satir { baslik: "Çiller"; Anahtar { acik: p.m.cil === true; onDegisti: (x) => p.ayarla("cil", x) } }
                // Yüz hatları: ortada Rain'in kendi hattı; sola/sağa kaydırınca azalır/artar
                Repeater {
                    model: onizleme.inceAyarlar
                    Satir {
                        required property var modelData
                        required property int index
                        baslik: modelData.ad; cizgi: index < onizleme.inceAyarlar.length - 1
                        Kaydirici {
                            width: 220
                            deger: (((p.m.ince || {})[modelData.kod] || 0) + 1) / 2
                            onBirakildi: (d) => p.inceAyarla(modelData.kod, d * 2 - 1)
                            onSurukleniyor: (d) => p.inceAyarla(modelData.kod, d * 2 - 1)
                        }
                    }
                }
            }
            // Makyaj: göz kalemi (ruj rengi Ağız sekmesinde)
            Grup {
                width: Math.min(parent.width, 520); visible: p.aktif.makyaj === true
                Satir { baslik: "Göz kalemi"; cizgi: false; Anahtar { acik: p.m.kalem === true; onDegisti: (x) => p.ayarla("kalem", x) } }
            }
        }
    }

    // ═══════════ Görünmez çizici: küçük resimler, çıkartmalar, profil resmi ═══════════
    // Masaüstü: pencere dışında (x -4000) çizilir, grabToImage ile alınır (2x çizilip küçültülür).
    // Tablet (PowerVR, OpenGL ES): Qt Quick 3D'nin çekimi bu sürücüde boş/eski görüntü veriyor, pencere çekimi de
    // hwcomposer'ı kilitledi. Tablette hiç 3B çekim yapılmaz; masaüstünde önceden çizilmiş resimler kullanılır
    // (desktop/memoji3b/hazir_uret.py → /usr/share/angora/memoji3b/{hazir,secenek}).
    readonly property bool hazirResim: typeof Sistem !== "undefined" && Sistem !== null && Sistem.durum.mobil === true
    readonly property string hazirKok: "file:///usr/share/angora/memoji3b/"
    MemojiCekim { id: cekim }
    // Seçenek kartının resmi (tablet): Hazır Yüzler kendi resmi, diğerleri varsayılan karakter üzerinde o parça
    function kartResmi(kat, md) {
        return kat.tum ? p.hazirKok + "hazir/" + md.kod + ".png" : p.hazirKok + "secenek/" + kat.id + "_" + md.kod + ".png"
    }
    // Bir Memoji'nin hazır yüzü: seçildiği hazır yüz (kayıtta "hazir"), yoksa parçaları en çok tutan hazır yüz
    function enYakinHazir(m) {
        var l = onizleme.hazirYuzler
        if (m && m.hazir) for (var i = 0; i < l.length; i++) if (l[i].kod === m.hazir) return m.hazir
        var en = "varsayilan", enPuan = 0
        for (var j = 0; j < l.length; j++) {
            var a = l[j].a, puan = 0
            for (var k in a) if (k !== "ince" && JSON.stringify(m[k]) === JSON.stringify(a[k])) puan += (k === "sac" || k === "ten" || k === "sakal") ? 2 : 1
            if (puan > enPuan) { enPuan = puan; en = l[j].kod }
        }
        return en
    }
    // Memoji'lerim dairesi: kendi çıkartması (masaüstünde üretilmiş) varsa o; tablette yoksa en yakın hazır yüzün resmi
    function memojiResmi(m, ifade) {
        if (m && m.kimlik) {
            var y = Emoji.cikartmaYolu(m.kimlik, ifade)
            if (!cekim.bosMu(y)) return Emoji.adres(y) + "?" + p.kucuklerYenile
        }
        return p.hazirResim ? p.hazirKok + "hazir/" + p.enYakinHazir(m) + "/" + ifade + ".png" : ""
    }
    Memoji3B {
        id: cizici
        x: -4000; y: 0; width: 320; height: 320
        visible: !p.hazirResim
        canli: false; kaliteli: true          // bir kez çizilir: 2x süper örnekleme + 8x MSAA
        property var kuyruk: []
        property bool mesgul: false
        property var resimler: ({})
        property var sonuclar: ({})          // grab sonuçlarını canlı tut (adresleri geçerli kalsın)
        property var is_: null
        function iste(i) {
            if (p.hazirResim) { if (i.sonra) Qt.callLater(i.sonra, ""); return }     // tablet: 3B çekim yok
            if (i.anahtar && (resimler[i.anahtar] || kuyruk.some(function (x) { return x.anahtar === i.anahtar }))) return
            // görünen sekmenin küçükleri öne
            kuyruk.push(i)
            if (!mesgul) siradaki()
        }
        function siradaki() {
            if (!kuyruk.length) { mesgul = false; return }
            mesgul = true
            is_ = kuyruk.shift()
            if (is_.anahtar && !secenekAlani.visible) { siradaki(); return }
            width = 2 * (is_.boyut || 320); height = width
            ayar = is_.ayar
            yakinlik = is_.yak || 1
            odakY = is_.odak !== undefined ? is_.odak : -0.12 + 0.18 * (yakinlik - 1)
            ifadeUygula(is_.ifade || "gulumse")
            if (is_.bas && (is_.bas.yaw || is_.bas.pitch || is_.bas.roll)) bas = is_.bas
            cekZaman.restart()
        }
        Timer {
            id: cekZaman; interval: 40
            onTriggered: cizici.grabToImage(function (r) {     // 2x çizilip hedef boyuta küçültülür
                var i = cizici.is_
                if (i.yol) r.saveToFile(i.yol)
                if (i.anahtar) {
                    var s = Object.assign({}, cizici.sonuclar); s[i.anahtar] = r; cizici.sonuclar = s
                    var y = Object.assign({}, cizici.resimler); y[i.anahtar] = r.url; cizici.resimler = y
                }
                if (i.sonra) i.sonra(i.yol)
                cizici.siradaki()
            }, Qt.size(cizici.width / 2, cizici.height / 2))
        }
    }

    Iletisim { id: iletisim }
}
