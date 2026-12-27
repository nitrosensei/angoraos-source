import QtQuick
import Angora

// Ekran Kartı: AMD ve NVIDIA. Marka rengi, sözcükler ve görünen ayarlar takılı karta göre değişir (Grafik.durum.marka,
// Grafik.yetenek). Arka uç: grafik/arka.py. Saat/voltaj değişikliği 15 sn içinde onaylanmazsa geri alınır.
Pencere {
    id: p
    title: "Ekran Kartı"
    altBaslik: d.ad
    width: 1040; height: 760
    minimumWidth: 560; minimumHeight: 460

    readonly property var d: Grafik.durum
    readonly property var y: Grafik.yetenek
    readonly property var a: Grafik.ayar
    readonly property var o: Grafik.olcum
    readonly property var oy: Grafik.oyun
    readonly property bool amd: d.marka === "amd"
    readonly property color renk: amd ? "#F0372B" : "#76B900"
    readonly property color renk2: amd ? "#FF8A1F" : "#B6E33B"
    readonly property string vrrAdi: amd ? "FreeSync" : "G-SYNC"
    property int sayfa: 0
    readonly property var kipler: [
        { k: "sessiz", ad: "Sessiz", ac: "Daha az güç, daha az ısı" }, { k: "dengeli", ad: "Dengeli", ac: "Fabrika ayarı" },
        { k: "performans", ad: "Performans", ac: "Oyun profili, en yüksek güç" }, { k: "ozel", ad: "Özel", ac: "Aşağıdan siz ayarlayın" }]
    onVisibilityChanged: function (v) { Grafik.izle(v !== Window.Hidden && v !== Window.Minimized) }

    function n(v, b) { return v === undefined || v < 0 ? "–" : (b ? v.toFixed(b) : String(Math.round(v))) }
    function gb(v) { return (v / 1073741824).toFixed(1) }
    function ver(alan, v) { var x = Object.assign({}, a); x[alan] = v; x.kip = "ozel"; Grafik.uygula(x) }

    component Baslik2: Text { color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.DemiBold; leftPadding: 4 }
    component Not: Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11.5); leftPadding: 4; rightPadding: 4 }
    component Dgm: Dugme { color: birincil ? p.renk : Tema.dugme }

    Column {
        visible: !p.d.var
        anchors.centerIn: parent; width: Math.min(parent.width - 80, 400); spacing: 10
        UygSimge { ad: "angora-grafik"; boyut: 72; anchors.horizontalCenter: parent.horizontalCenter }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(17); font.weight: Font.Bold
               text: "AMD ya da NVIDIA ekran kartı bulunamadı" }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
               text: "NVIDIA kartlarda NVIDIA'nın kendi sürücüsü kurulu olmalıdır. Intel ekran kartları desteklenmez." }
    }

    // ── Marka şeridi ve sayfalar ──
    Rectangle {
        id: serit
        visible: p.d.var
        width: parent.width; height: 92; color: "#0D0E11"
        Rectangle { anchors.fill: parent; gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha(p.renk, 0.55) } GradientStop { position: 0.45; color: Qt.alpha(p.renk2, 0.12) } GradientStop { position: 1; color: "transparent" } } }
        Text { x: 22; y: 14; width: parent.width - 44 - (kartD.visible ? kartD.width + 10 : 0); elide: Text.ElideRight; text: p.d.ad; color: "white"; font.family: Tema.yazi; font.pixelSize: Tema.yz(20); font.weight: Font.Bold }
        Dugme { id: kartD; visible: p.d.kartlar.length > 1; yazi: "Diğer Kart"; anchors.right: parent.right; anchors.rightMargin: 20; y: 12
                onTiklandi: Grafik.kartSec((p.d.secili + 1) % p.d.kartlar.length) }
        Row {
            x: 12; anchors.bottom: parent.bottom
            Repeater {
                model: ["Genel", "Ayar", "Oyun", "Ekran"]
                Item {
                    id: s
                    required property string modelData
                    required property int index
                    width: st.implicitWidth + 28; height: 38
                    activeFocusOnTab: true
                    Accessible.role: Accessible.PageTab; Accessible.name: modelData; Accessible.selected: p.sayfa === index
                    Accessible.onPressAction: p.sayfa = index
                    Keys.onSpacePressed: p.sayfa = index
                    OdakHalkasi { }
                    Text { id: st; anchors.centerIn: parent; text: s.modelData; color: p.sayfa === s.index ? "white" : sf.containsMouse ? "#E0FFFFFF" : "#A8FFFFFF"
                           font.family: Tema.yazi; font.pixelSize: Tema.yz(14); font.weight: p.sayfa === s.index ? Font.DemiBold : Font.Normal }
                    Rectangle { visible: p.sayfa === s.index; anchors.bottom: parent.bottom; x: 14; width: parent.width - 28; height: 3; radius: 1.5; color: p.renk2 }
                    MouseArea { id: sf; anchors.fill: parent; hoverEnabled: true; onClicked: p.sayfa = s.index }
                }
            }
        }
    }

    Kaydirma {
        id: kay
        visible: p.d.var
        anchors.fill: parent; anchors.topMargin: serit.height
        Column {
            width: parent.width; spacing: 16

            Rectangle {
                visible: p.d.hata !== "" || p.d.guvenli === true
                width: parent.width; height: ut.height + 24; radius: 10; color: Qt.alpha(Tema.kirmizi, 0.14)
                Text { id: ut; x: 14; y: 12; width: parent.width - 28; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                       text: p.d.hata !== "" ? p.d.hata : "Bilgisayar hız ya da voltaj ayarından sonra donmuş görünüyor; bu ayarlar fabrika değerine alındı." }
            }

            // ── Genel ──
            Column {
                visible: p.sayfa === 0; width: parent.width; spacing: 16
                Not { visible: p.o.uyku; text: "Ekran kartı şu an uykuda. Pili korumak için uyandırılmıyor; bir oyun açılınca ölçümler gelir." }
                Grid {
                    id: iz
                    width: parent.width; spacing: 12; columns: width > 760 ? 3 : 2
                    readonly property real g: (width - spacing * (columns - 1)) / columns
                    Gosterge { width: iz.g; baslik: "Kullanım"; deger: p.n(p.o.kullanim); birim: "%"; gecmis: p.o.gecmis.kullanim; renk: p.renk }
                    Gosterge { width: iz.g; baslik: "Sıcaklık"; deger: p.n(p.o.sicaklik); birim: "°C"; gecmis: p.o.gecmis.sicaklik; tavan: 110; renk: p.renk2
                               alt: p.o.sicakNokta >= 0 ? "Sıcak nokta " + p.n(p.o.sicakNokta) + "°" : "" }
                    Gosterge { width: iz.g; baslik: "Güç"; deger: p.n(p.o.guc); birim: "W"; gecmis: p.o.gecmis.guc; tavan: p.y.guc ? p.y.guc[1] : 300; renk: p.renk
                               alt: p.y.guc ? "Sınır " + (p.a.guc || p.y.guc[2]) + " W" : "" }
                    Gosterge { width: iz.g; baslik: "Çekirdek saati"; deger: p.n(p.o.saat); birim: "MHz"; gecmis: p.o.gecmis.saat; tavan: 3000; renk: p.renk2 }
                    Gosterge { width: iz.g; baslik: "Fan"; deger: p.n(p.o.fan); birim: "%"; gecmis: p.o.gecmis.fan; renk: p.renk
                               alt: p.o.fanDevir === 0 ? "Duruyor" : p.o.fanDevir > 0 ? p.o.fanDevir + " d/dk" : "" }
                    Rectangle {
                        width: iz.g; height: 118; radius: 12; color: Tema.yuzey; border.color: Tema.cizgi
                        readonly property real oran: p.o.vramToplam ? p.o.vram / p.o.vramToplam : 0
                        Text { x: 14; y: 11; text: "Ekran belleği"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                        Text { x: 14; y: 27; text: p.o.vramToplam ? p.gb(p.o.vram) + " / " + p.gb(p.o.vramToplam) + " GB" : "–"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(20); font.weight: Font.Bold }
                        Rectangle { x: 14; y: 70; width: parent.width - 28; height: 8; radius: 4; color: Tema.yuzey2
                                    Rectangle { width: parent.width * parent.parent.oran; height: 8; radius: 4; color: p.renk2 } }
                        Text { x: 14; y: 88; text: "Bellek saati " + p.n(p.o.bellekSaat) + " MHz" + (p.o.bellekSicaklik >= 0 ? " · " + p.n(p.o.bellekSicaklik) + "°" : ""); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
                    }
                }
                Not { visible: !p.d.denendi; text: "NVIDIA desteği henüz gerçek bir kartta denenmedi. Sorun görürseniz Ayar bölümünden Dengeli'ye dönün." }
            }

            // ── Ayar ──
            Column {
                visible: p.sayfa === 1; width: parent.width; spacing: 16; enabled: !p.d.mesgul && p.d.kalan === 0
                Grid {
                    id: kg
                    width: parent.width; spacing: 10; columns: width > 700 ? 4 : 2
                    Repeater {
                        model: p.kipler
                        Rectangle {
                            id: k
                            required property var modelData
                            readonly property bool secili: p.a.kip === modelData.k
                            width: (kg.width - kg.spacing * (kg.columns - 1)) / kg.columns; height: 74; radius: 12
                            color: secili ? Qt.alpha(p.renk, 0.2) : kf.containsMouse ? Tema.yuzey2 : Tema.yuzey
                            border.width: secili ? 2 : 1; border.color: secili ? p.renk : Tema.cizgi
                            activeFocusOnTab: true
                            Accessible.role: Accessible.RadioButton; Accessible.name: modelData.ad; Accessible.description: modelData.ac; Accessible.checked: secili
                            Accessible.onPressAction: Grafik.kipSec(modelData.k)
                            Keys.onSpacePressed: Grafik.kipSec(modelData.k)
                            OdakHalkasi { }
                            Text { x: 14; y: 14; text: k.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.DemiBold; Accessible.ignored: true }
                            Text { x: 14; y: 39; width: parent.width - 24; elide: Text.ElideRight; text: k.modelData.ac; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11.5); Accessible.ignored: true }
                            MouseArea { id: kf; anchors.fill: parent; hoverEnabled: true; onClicked: Grafik.kipSec(k.modelData.k) }
                        }
                    }
                }
                Flow {
                    id: ak
                    width: parent.width; spacing: 16
                    readonly property real g: width > 760 ? (width - 16) / 2 : width
                    Column {
                        width: ak.g; spacing: 16
                        Grup {
                            baslik: "Güç ve hız"
                            altyazi: "Çizgideki işaret fabrika değeridir; çift tıklayınca ona döner."
                            Surgu { visible: !!p.y.guc; baslik: p.amd ? "Çip gücü sınırı" : "Güç sınırı"; birim: "W"; aciklama: p.amd ? "Yalnız grafik çipi; kartın toplam tüketimi daha yüksektir." : ""; renk: p.renk; en: p.y.guc ? p.y.guc[0] : 0; cok: p.y.guc ? p.y.guc[1] : 1; varsayilan: p.y.guc ? p.y.guc[2] : 0
                                    deger: p.a.guc; onDegisti: (v) => p.ver("guc", v) }
                            Surgu { visible: !!p.y.saat; baslik: "En yüksek çekirdek saati"; birim: "MHz"; adim: 5; renk: p.renk; en: p.y.saat ? p.y.saat[0] : 0; cok: p.y.saat ? p.y.saat[1] : 1; varsayilan: p.y.saat ? p.y.saat[2] : 0
                                    deger: p.a.saat; onDegisti: (v) => p.ver("saat", v) }
                            Surgu { visible: !!p.y.ofset; baslik: "Çekirdek hızı farkı"; birim: "MHz"; adim: 5; isaretli: true; renk: p.renk; en: p.y.ofset ? Math.max(-300, p.y.ofset[0]) : 0; cok: p.y.ofset ? Math.min(300, p.y.ofset[1]) : 1
                                    deger: p.a.ofset; onDegisti: (v) => p.ver("ofset", v) }
                            Surgu { visible: !!p.y.bellek; baslik: "En yüksek bellek saati"; birim: "MHz"; adim: 5; renk: p.renk; en: p.y.bellek ? p.y.bellek[0] : 0; cok: p.y.bellek ? p.y.bellek[1] : 1; varsayilan: p.y.bellek ? p.y.bellek[2] : 0
                                    deger: p.a.bellek; onDegisti: (v) => p.ver("bellek", v) }
                            Surgu { visible: !!p.y.bellekOfset; baslik: "Bellek hızı farkı"; birim: "MHz"; adim: 10; isaretli: true; renk: p.renk; en: p.y.bellekOfset ? Math.max(-1000, p.y.bellekOfset[0]) : 0; cok: p.y.bellekOfset ? Math.min(2000, p.y.bellekOfset[1]) : 1
                                    deger: p.a.bellekOfset; onDegisti: (v) => p.ver("bellekOfset", v) }
                            Surgu { visible: !!p.y.volt; baslik: "Voltaj düşürme"; birim: "mV"; adim: 5; renk: p.renk; en: p.y.volt ? p.y.volt[0] : 0; cok: 0; varsayilan: 0
                                    deger: p.a.volt; onDegisti: (v) => p.ver("volt", v) }
                            Satir { visible: p.d.od !== ""; height: visible ? 62 : 0; cizgi: false
                                    baslik: "Saat hızı ve voltaj"
                                    aciklama: ({ kapali: "AMD sürücüsünde kapalı geliyor", acilacak: "Yeniden başlatınca açılacak", acik: "Açık", kapanacak: "Yeniden başlatınca kapanacak" })[p.d.od] || ""
                                    Dgm { visible: p.d.od === "kapali" || p.d.od === "kapanacak"; yazi: p.d.od === "kapali" ? "Aç…" : "Vazgeç"
                                        onTiklandi: p.d.od === "kapanacak" ? Grafik.hizAsirtma(true) : iletisim.soru("Hız ve voltaj ayarı açılsın mı?",
                                            "Sürücünün hız aşırtma özelliği açılır; bunun için yönetici parolası istenir ve bilgisayarı yeniden başlatmanız gerekir. Yanlış hız ya da voltaj donmaya yol açabilir ve üretici garantisini etkileyebilir.",
                                            "Aç", function () { Grafik.hizAsirtma(true) }) }
                                    Dgm { visible: p.d.od === "acilacak" || p.d.od === "acik"; yazi: p.d.od === "acilacak" ? "Vazgeç" : "Kapat…"
                                        onTiklandi: p.d.od === "acilacak" ? Grafik.hizAsirtma(false) : iletisim.soru("Hız ve voltaj ayarı kapatılsın mı?",
                                            "Yönetici parolası istenir. Bilgisayarı yeniden başlatınca kart fabrika hızına ve voltajına döner; güç sınırı ve fan ayarınız kalır.",
                                            "Kapat", function () { Grafik.hizAsirtma(false) }) } }
                        }
                        Grup {
                            visible: Grafik.profiller.length > 0
                            baslik: "Kullanım profili"
                            Repeater {
                                model: Grafik.profiller
                                Satir { id: ps; required property var modelData; required property int index; baslik: modelData.ad; tiklanir: true; cizgi: index < Grafik.profiller.length - 1
                                        onTiklandi: p.ver("profil", modelData.deger)
                                        Rectangle { width: 18; height: 18; radius: 9; color: "transparent"; border.width: 2; border.color: p.a.profil === ps.modelData.deger ? p.renk : Tema.kenar
                                                    Rectangle { visible: p.a.profil === ps.modelData.deger; anchors.centerIn: parent; width: 8; height: 8; radius: 4; color: p.renk } } }
                            }
                        }
                    }
                    Column {
                        width: ak.g; spacing: 16
                        Grup {
                            visible: p.y.fan !== ""
                            baslik: "Fan"
                            altyazi: p.a.fan === "egri" ? "Noktaları sürükleyin. 92 °C ve üstünde fan her zaman tam hızda döner." : "Fanı kart kendi yönetiyor; soğukken durabilir."
                            Satir { baslik: "Kendi eğrim"; cizgi: p.a.fan === "egri"
                                    Anahtar { color: acik ? p.renk : (Tema.koyu ? "#48484A" : "#D1D1D6"); acik: p.a.fan === "egri"; onDegisti: (v) => p.ver("fan", v ? "egri" : "oto") } }
                            Egri { visible: p.a.fan === "egri"; x: 10; width: parent.width - 20; height: visible ? 220 : 0; noktalar: p.a.egri; renk: p.renk
                                   sicaklik: p.o.sicakNokta >= 0 ? p.o.sicakNokta : (p.o.sicaklik || -1); onDegisti: (v) => p.ver("egri", v) }
                        }
                        Not { text: "Ayarlar bilgisayar açılırken yeniden uygulanır. Saat ve voltaj değişince 15 saniye içinde onaylamazsanız eski hâline döner." }
                    }
                }
            }

            // ── Oyun ──
            Column {
                visible: p.sayfa === 2; width: parent.width; spacing: 16
                Grup {
                    baslik: "Kare hızı"
                    altyazi: p.oy.mangohud ? "Sınır; ısıyı, gürültüyü ve güç tüketimini azaltır." : "Bunun için MangoHud gerekir: Mağaza → Oyun."
                    Satir { enabled: p.oy.mangohud; baslik: "FPS sınırı"; cizgi: p.oy.fps > 0
                            Anahtar { color: acik ? p.renk : (Tema.koyu ? "#48484A" : "#D1D1D6"); acik: p.oy.fps > 0; onDegisti: (v) => Grafik.oyunVer({ fps: v ? 60 : 0 }) } }
                    Surgu { visible: p.oy.fps > 0; baslik: "En fazla"; birim: "FPS"; en: 20; cok: 240; adim: 5; varsayilan: 0; deger: p.oy.fps; renk: p.renk; onDegisti: (v) => Grafik.oyunVer({ fps: v || 60 }) }
                }
                Grup {
                    baslik: "Oyun içi gösterge"
                    altyazi: "Oyunun üstünde FPS, sıcaklık ve kullanım yazar."
                    Satir { enabled: p.oy.mangohud; baslik: "Göstergeyi aç"; cizgi: p.oy.gosterge
                            Anahtar { color: acik ? p.renk : (Tema.koyu ? "#48484A" : "#D1D1D6"); acik: p.oy.gosterge; onDegisti: (v) => Grafik.oyunVer({ gosterge: v }) } }
                    Satir { visible: p.oy.gosterge; height: visible ? 46 : 0; baslik: "Ayrıntı"
                            Sekmeler { ad: "Ayrıntı"; secenekler: ["Yalnız FPS", "Temel", "Her şey"]; secili: p.oy.ayrinti; onSecildi: (i) => Grafik.oyunVer({ ayrinti: i }) } }
                    Satir { visible: p.oy.gosterge; height: visible ? 46 : 0; baslik: "Köşe"; cizgi: false
                            Sekmeler { ad: "Köşe"; readonly property var k: ["top-left", "top-right", "bottom-left", "bottom-right"]
                                       secenekler: ["Sol üst", "Sağ üst", "Sol alt", "Sağ alt"]; secili: k.indexOf(p.oy.konum); onSecildi: (i) => Grafik.oyunVer({ konum: k[i] }) } }
                }
                Grup {
                    baslik: "Görüntü keskinleştirme"
                    altyazi: p.oy.vkbasalt ? "Bulanık görüntüyü netleştirir. Oyun içinde Home tuşu açıp kapatır." : "Bunun için vkBasalt gerekir: Mağaza → Oyun."
                    Satir { enabled: p.oy.vkbasalt; baslik: "Keskinleştir"; cizgi: p.oy.keskin > 0
                            Anahtar { color: acik ? p.renk : (Tema.koyu ? "#48484A" : "#D1D1D6"); acik: p.oy.keskin > 0; onDegisti: (v) => Grafik.oyunVer({ keskin: v ? 40 : 0 }) } }
                    Surgu { visible: p.oy.keskin > 0; baslik: "Güç"; birim: "%"; en: 5; cok: 100; adim: 5; deger: p.oy.keskin; renk: p.renk; onDegisti: (v) => Grafik.oyunVer({ keskin: v || 5 }) }
                }
                Not { text: p.oy.masaustu ? "Vulkan oyunlarında ve Proton ile çalışan Windows oyunlarında, oyun yeniden açılınca geçerli olur. Steam açıksa onu da kapatıp açın."
                                          : "Bu bölümün çalışması için AngoraOS güncellemesi gerekiyor: Ayarlar → Güncelleme." }
            }

            // ── Ekran ──
            Column {
                visible: p.sayfa === 3; width: parent.width; spacing: 16
                Grup {
                    baslik: p.vrrAdi + " (değişken yenileme)"
                    altyazi: "Ekran oyunun kare hızına uyar, yırtılma ve takılma azalır. Otomatik: yalnız tam ekran uygulamada."
                    Repeater {
                        model: Grafik.ekranlar
                        Satir { id: es; required property var modelData; required property int index; height: 54; cizgi: index < Grafik.ekranlar.length - 1
                                baslik: modelData.ad; aciklama: modelData.en + " × " + modelData.boy + ", " + modelData.hz + " Hz"
                                Sekmeler { visible: es.modelData.vrrVar; ad: p.vrrAdi; secenekler: ["Kapalı", "Otomatik", "Hep açık"]; secili: [0, 2, 1][es.modelData.vrr]
                                           onSecildi: (i) => Grafik.vrrVer(es.modelData.ad, [0, 2, 1][i]) }
                                Text { visible: !es.modelData.vrrVar; text: "Desteklemiyor"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) } }
                    }
                }
                Not { text: "Çözünürlük, yenileme hızı, HDR ve ölçek Ayarlar → Ekranlar'dadır." }
            }
        }
    }

    // ── Deneme onayı ──
    Rectangle {
        visible: p.d.kalan > 0
        z: 50; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 20
        width: Math.min(parent.width - 40, 520); height: 74; radius: 14; color: Tema.yuzey; border.color: p.renk; border.width: 2
        Text { x: 18; width: parent.width - 36 - onayR.width; anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
               text: "Yeni ayar kalsın mı? " + p.d.kalan + " sn sonra geri alınır." }
        Row { id: onayR; spacing: 8; anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
              Dgm { yazi: "Geri Al"; onTiklandi: Grafik.geriAl() } Dgm { yazi: "Kalsın"; birincil: true; onTiklandi: Grafik.kaydet() } }
    }
    Iletisim { id: iletisim }
}
