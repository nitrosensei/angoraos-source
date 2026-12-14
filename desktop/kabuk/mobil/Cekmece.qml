import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Üstten inen paneller: Bildirim Merkezi (sol/orta) ve Kontrol Merkezi (sağ üst). Durum çubuğundan çekerken parmağı
// izler (kabuk.cekmeceIlerleme); bırakınca yay eğrisiyle açılır ya da geri kapanır. Açıkken yukarı kaydırmak ya da
// boşluğa dokunmak kapatır. Kontrol Merkezi'nde yalnız gerçekten çalışan denetimler vardır: donanımı olmayan
// (ör. Bluetooth denetleyicisi yok) düğme hiç görünmez.
Window {
    id: w
    color: "transparent"
    title: "Angora Merkez"
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    // İsteğe bağlı klavye: Wi‑Fi parola penceresi ekran klavyesiyle yazılır
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityOnDemand
    LS.Window.scope: "angora-merkez"

    property string tur: "merkez"
    readonly property string istenen: kabuk.cekmeceSurukle !== "" ? kabuk.cekmeceSurukle : kabuk.cekmece
    onIstenenChanged: { if (istenen !== "") tur = istenen; else { genis = ""; parolaAg = ""; wifiHata = "" } }
    property real icSurukle: -1                       // panel açıkken yukarı itme (0..1), -1 = yok
    readonly property real hedef: icSurukle >= 0 ? icSurukle
                                 : kabuk.cekmeceSurukle !== "" ? kabuk.cekmeceIlerleme : (kabuk.cekmece !== "" ? 1 : 0)
    // Parmaktayken doğrudan izler; bırakınca parmağın hızıyla yayla açılır/kapanır (yarıda yön değişse de kırılmaz)
    readonly property real g: gYay.deger
    readonly property bool parmakta: kabuk.cekmeceSurukle !== "" || w.icSurukle >= 0
    Yay { id: gYay; tur: "varsayilan" }
    property bool _birakildi: false
    function _yayGuncelle() {
        if (parmakta) { gYay.koy(hedef); return }
        if (_birakildi) { _birakildi = false; gYay.git(hedef, kabuk.cekmeceHiz); kabuk.cekmeceHiz = 0 }
        else if (gYay.hedef !== hedef || (!gYay.running && gYay.deger !== hedef)) gYay.git(hedef)
    }
    onHedefChanged: _yayGuncelle()
    onParmaktaChanged: { if (!parmakta) _birakildi = true; Qt.callLater(_yayGuncelle) }
    visible: g > 0.003 || istenen !== ""

    // Arka: buzlu duvar kâğıdı + karartma (uygulamanın üstünde de iOS'taki gibi bulanık bir zemin hissi)
    BuzluCam { anchors.fill: parent; radius: 0; kenar: false; opacity: Math.min(1, w.g * 1.4)
               // Karartma tonun içinde: ayrı tam ekran katman yok (GE8320'de her tam ekran saydam katman ~3 ms)
               renk: Tema.koyu ? (w.tur === "denetim" ? "#A8151517" : "#A0181819") : (w.tur === "denetim" ? "#8CC2C2C7" : "#86D0D0D5") }

    // Boşluğa dokun: kapat; yukarı it: parmağı izleyerek kapat
    MouseArea {
        anchors.fill: parent
        property real basY: 0
        property bool itiyor: false
        property real sonY: 0
        property real sonT: 0
        property real hiz: 0                          // ilerleme/sn (aşağı +)
        onPressed: (m) => { basY = m.y; itiyor = false; sonY = m.y; sonT = Date.now(); hiz = 0 }
        onPositionChanged: (m) => {
            var dy = basY - m.y, t = Date.now()
            if (t > sonT) hiz = 0.55 * hiz + 0.45 * (m.y - sonY) * 1000 / (t - sonT) / (w.height * 0.5)
            sonY = m.y; sonT = t
            if (!itiyor && dy > 10) itiyor = true
            // Aşağı çekiş (zaten açık) lastik bant gibi direnir
            if (itiyor) w.icSurukle = dy >= 0 ? Math.max(0, 1 - dy / (w.height * 0.5)) : 1 + Hareket.lastik(-dy / (w.height * 0.5), 0.1)
        }
        onReleased: {
            if (itiyor) {
                var v = Date.now() - sonT > 90 ? 0 : hiz
                var kapan = (w.icSurukle < 0.75 && v < 0.6) || v < -1.2
                kabuk.cekmeceHiz = v
                w.icSurukle = -1
                if (kapan) kabuk.cekmeceKapat()
            }
            else kabuk.cekmeceKapat()
        }
        onCanceled: w.icSurukle = -1
    }

    // ── Bildirim Merkezi ─────────────────────────────────────
    // Aynı uygulamanın bildirimleri yığın olur (iOS); dokununca açılır, "Daha az göster" ile toplanır.
    property var acikGruplar: ({})
    function grupAc(g, ac) { var a = Object.assign({}, acikGruplar); if (ac) a[g] = true; else delete a[g]; acikGruplar = a }
    function grupSil(g) { kabuk.gecmis = kabuk.gecmis.filter(function (x) { return (x.uygulama || x.baslik) !== g }) }
    readonly property var gruplu: {
        var sira = [], harita = {}, l = kabuk.gecmis
        for (var i = 0; i < l.length; i++) {
            var g = l[i].uygulama || l[i].baslik || ""
            if (!harita[g]) { harita[g] = []; sira.push(g) }
            harita[g].push(l[i])
        }
        var c = []
        for (var j = 0; j < sira.length; j++) {
            var o = harita[sira[j]]
            if (o.length > 1 && acikGruplar[sira[j]]) {
                var u = Sistem.uygulama(o[0].uygulama || "")
                c.push({ tur: "baslik", grup: sira[j], ad: (u && u.ad) || o[0].uygulama || o[0].baslik || sira[j] })
                for (var k = 0; k < o.length; k++) c.push({ tur: "kart", b: o[k], grup: sira[j], yigin: 0 })
            } else c.push({ tur: "kart", b: o[0], grup: sira[j], yigin: o.length - 1 })
        }
        return c
    }
    onVisibleChanged: if (!visible) { acikGruplar = ({}); duzenleniyor = false }
    property date simdi: new Date()
    Timer { interval: 1000; running: w.visible; repeat: true; triggeredOnStart: true; onTriggered: w.simdi = new Date() }
    Item {
        id: merkez
        visible: w.tur === "merkez"
        width: Math.min(w.width - 32, 560); height: w.height
        anchors.horizontalCenter: parent.horizontalCenter
        y: -(1 - w.g) * w.height * 0.35
        opacity: w.g * (w.genis !== "" ? 0.35 : 1)
        Column {
            id: mBaslik
            anchors.horizontalCenter: parent.horizontalCenter
            y: kabuk.ustYukseklik + (kabuk.genis ? 26 : 40)
            spacing: 0
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: w.simdi.toLocaleDateString(Qt.locale("tr_TR"), "d MMMM dddd")
                   color: "white"; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.DemiBold; style: Text.Raised; styleColor: "#40000000" }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatTime(w.simdi, "HH:mm")
                   color: "white"; font.family: Tema.yazi; font.pixelSize: kabuk.genis ? 72 : 80; font.weight: Font.DemiBold
                   font.features: { "tnum": 1 }; style: Text.Raised; styleColor: "#30000000" }
        }
        Item {
            id: mUst
            y: mBaslik.y + mBaslik.height + 18
            width: parent.width; height: 30
            visible: kabuk.gecmis.length > 0
            Text { x: 6; anchors.verticalCenter: parent.verticalCenter; text: "Bildirim Merkezi"; color: "white"
                   font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold; style: Text.Raised; styleColor: "#40000000" }
            Rectangle {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: tz.implicitWidth + 28; height: 32; radius: 16
                color: tzm.pressed ? "#66FFFFFF" : "#40FFFFFF"
                Text { id: tz; anchors.centerIn: parent; text: "Temizle"; color: "white"; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                MouseArea { id: tzm; anchors.fill: parent; anchors.margins: -6; onClicked: kabuk.gecmis = [] }
            }
        }
        Text {
            visible: kabuk.gecmis.length === 0
            anchors.horizontalCenter: parent.horizontalCenter
            y: mBaslik.y + mBaslik.height + 40
            text: "Bildirim yok"; color: "#D9FFFFFF"; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Medium
        }
        ListView {
            id: liste
            y: mUst.y + mUst.height + 10
            width: parent.width; height: w.height - y - kabuk.altYukseklik - 10
            spacing: 10; clip: true
            model: w.gruplu
            boundsBehavior: Flickable.DragOverBounds
            delegate: Loader {
                id: ld
                required property var modelData
                width: liste.width
                sourceComponent: ld.modelData.tur === "baslik" ? grupBaslik : kartBilesen
                Component { id: kartBilesen; BildirimKarti { width: liste.width; b: ld.modelData.b; yigin: ld.modelData.yigin; grup: ld.modelData.grup } }
                Component {
                    id: grupBaslik
                    Item {
                        width: liste.width; height: 30
                        Text { x: 8; anchors.verticalCenter: parent.verticalCenter; text: ld.modelData.ad; color: "white"
                               font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold; style: Text.Raised; styleColor: "#40000000" }
                        Rectangle {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: az.implicitWidth + 24; height: 28; radius: 14
                            color: azm.pressed ? "#66FFFFFF" : "#40FFFFFF"
                            Text { id: az; anchors.centerIn: parent; text: "Daha az göster"; color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                            MouseArea { id: azm; anchors.fill: parent; anchors.margins: -6; onClicked: w.grupAc(ld.modelData.grup, false) }
                        }
                    }
                }
            }
            add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200 } }
            remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 180 } }
            displaced: Transition { NumberAnimation { property: "y"; duration: 220; easing.type: Easing.OutCubic } }
        }
    }

    // ── Kontrol Merkezi ──────────────────────────────────────
    // Yatay tablette iki sütun (iPadOS): solda Şimdi Çalıyor, büyük kaydırıcılar, saat/Ev/pil; sağda bağlantı, odak, kısayollar.
    // Dikey ekranda ve telefonda tek sütun (eski düzen).
    readonly property bool ikiSutun: kabuk.genis && w.width > w.height && w.width >= 900
    readonly property int u: ikiSutun ? 84 : kabuk.genis ? 74 : 72  // modül birimi
    readonly property int ara: 14
    Item {
        id: denetim
        visible: w.tur === "denetim"
        width: 4 * w.u + 3 * w.ara; height: dKol.height
        x: w.ikiSutun ? w.width / 2 + w.ara : kabuk.genis ? w.width - width - 28 : (w.width - width) / 2
        y: kabuk.ustYukseklik + (kabuk.genis ? 22 : 56) - (1 - w.g) * 60
        opacity: w.g * (w.genis !== "" ? 0.35 : 1)
        scale: 0.94 + 0.06 * w.g
        // İki sütunda iki yarı ortadaki aralığa doğru küçülür/büyür
        transformOrigin: w.ikiSutun ? Item.TopLeft : Item.TopRight
        MouseArea { anchors.fill: parent }                             // modüller arası boşluk kapatmasın
        Column {
            id: dKol
            spacing: w.ara
            // ── Üst: bağlantı kümesi, Şimdi Çalıyor, yön/masaüstü/odak, parlaklık ve ses. Flow: iki sütunda Şimdi Çalıyor
            //    ve kaydırıcılar sol sütuna geçer (burada gizlenir), kalanlar yan yana dizilir ──
            Flow {
                width: 4 * w.u + 3 * w.ara
                spacing: w.ara
                Modul {
                    width: 2 * w.u + w.ara; height: 2 * w.u + w.ara
                    Grid {
                        anchors.centerIn: parent
                        columns: 2; columnSpacing: 22; rowSpacing: 18
                        YuvarlakDugme { kod: Tema.i.ucak; acik: Mobil.ucakModu; renkAcik: Tema.turuncu; ad: "Uçak Modu"
                                        onTik: Mobil.ucakModuAyarla(!Mobil.ucakModu) }
                        YuvarlakDugme { visible: Sistem.durum.wifiVar === true; kod: Tema.i.wifi; acik: Sistem.durum.wifiAcik === true; ad: "Wi‑Fi"
                                        onTik: { if (Mobil.ucakModu) Mobil.ucakModuAyarla(false); else Sistem.wifiAyarla(!Sistem.durum.wifiAcik) }
                                        onUzun: w.genisAc("wifi") }
                        YuvarlakDugme { visible: Sistem.durum.btVar === true; kod: Tema.i.bt; acik: Sistem.durum.btAcik === true; ad: "Bluetooth"
                                        onTik: Sistem.btAyarla(!Sistem.durum.btAcik)
                                        onUzun: w.genisAc("bt") }
                        // NitroDrop (AirDrop karşılığı): yalnız hizmet çalışıyorsa; dokun → alma açık/kapalı
                        YuvarlakDugme { visible: typeof Dosya !== "undefined" && !!Dosya.drop && Dosya.drop.hazir === true
                                        kod: 0xF0002; acik: kabuk.a.nitrodrop !== false; renkAcik: Tema.vurgu; ad: "NitroDrop"
                                        onTik: Sistem.ayarla("nitrodrop", kabuk.a.nitrodrop === false)
                                        onUzun: { kabuk.cekmeceKapat(); Sistem.ayarlariAc("nitro") } }
                    }
                }
                // Şimdi Çalıyor: çalan/duraklatılmış oynatıcı (MPRIS) varsa denetimleri; yoksa Müzik'i açar
                Modul {
                    id: medyaKart
                    visible: !w.ikiSutun
                    readonly property bool var_: w.medya.var === true
                    width: 2 * w.u + w.ara; height: 2 * w.u + w.ara
                    onTik: if (!var_) { kabuk.cekmeceKapat(); kabuk.uygulamaAc("angora-muzik") }
                    onUzun: { kabuk.cekmeceKapat(); kabuk.uygulamaAc("angora-muzik") }
                    Image {
                        id: kapak
                        x: 14; y: 14; width: 54; height: 54
                        source: medyaKart.var_ ? (w.medya.kapak || "") : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true
                        visible: status === Image.Ready
                    }
                    Rectangle { visible: !kapak.visible; x: 14; y: 14; width: 54; height: 54; radius: 12
                                color: "#FF2D55"; Simge { anchors.centerIn: parent; kod: Tema.i.muzik; boyut: 28; color: "white" } }
                    Column {
                        x: 14; y: 76; width: parent.width - 28
                        Text { width: parent.width; elide: Text.ElideRight
                               text: medyaKart.var_ ? (w.medya.baslik || w.medya.oyuncu || "") : "Müzik"
                               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                        Text { width: parent.width; elide: Text.ElideRight
                               text: medyaKart.var_ ? (w.medya.sanatci || "") : "Çalan bir şey yok"
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                    }
                    Row {
                        visible: medyaKart.var_
                        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 50; spacing: 6
                        Repeater {
                            model: [["previous", 0xF04AE], ["play-pause", 0], ["next", 0xF04AD]]
                            Item {
                                required property var modelData
                                width: 44; height: 44
                                Simge { anchors.centerIn: parent; boyut: modelData[0] === "play-pause" ? 30 : 24; color: Tema.metin
                                        kod: modelData[1] || (w.medya.oynuyor ? 0xF03E4 : 0xF040A)
                                        scale: mm.pressed ? 0.85 : 1; Behavior on scale { NumberAnimation { duration: 120 } } }
                                MouseArea { id: mm; anchors.fill: parent; onClicked: Sistem.medyaKomut(w.medya.oyuncu || "", modelData[0]) }
                            }
                        }
                    }
                }
                // yön kilidi, masaüstü modu, odak
                Column {
                    spacing: w.ara
                    Row {
                        spacing: w.ara
                        // Yön kilidi: ivmeölçer varsa ekran kendiliğinden döner; açıkken o anki yönde kalır
                        KareDugme { visible: Mobil.yonVar; kod: Mobil.yonKilitli ? 0xF0478 : 0xF0477; acik: Mobil.yonKilitli
                                    ad: Mobil.yonKilitli ? "Yön Kilidi Açık" : "Yön Kilidi"; onTik: Mobil.yonKilidiAyarla(!Mobil.yonKilitli) }
                        // Masaüstü Modu (DeX gibi): oturum kapanmadan masaüstü kabuğuna geçilir
                        // Kilitliyken gizli: masaüstü kabuğu kilit kodu sormadan açılır, kilit ekranını atlatmasın
                        KareDugme { visible: typeof KabukCikis !== "undefined" && !kabuk.kilitli; kod: Tema.i.masaustu; ad: "Masaüstü Modu"
                                    onTik: kabuk.masaustuModunaGec() }
                    }
                    Modul {
                        width: 2 * w.u + w.ara; height: w.u
                        acik: kabuk.a.rahatsiz_etme === true
                        Row {
                            x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 12
                            Rectangle { width: 40; height: 40; radius: 20; anchors.verticalCenter: parent.verticalCenter
                                        color: kabuk.a.rahatsiz_etme === true ? "#5E5CE6" : (Tema.koyu ? "#33FFFFFF" : "#1F000000")
                                Simge { anchors.centerIn: parent; kod: Tema.i.ay; boyut: 21; color: kabuk.a.rahatsiz_etme === true ? "white" : Tema.metin } }
                            Column { anchors.verticalCenter: parent.verticalCenter; width: 2 * w.u + w.ara - 14 - 40 - 12 - 10
                                Text { width: parent.width; elide: Text.ElideRight; text: "Odak"; color: Tema.metin
                                       font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                                Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                                       text: kabuk.a.rahatsiz_etme !== true ? "Kapalı"
                                             : (kabuk.a.rahatsiz_bitis || 0) > 0 ? "Rahatsız Etme · " + Qt.formatTime(new Date(kabuk.a.rahatsiz_bitis), "HH:mm") + "'e dek"
                                             : "Rahatsız Etme" } }
                        }
                        onTik: kabuk.odakAyarla(kabuk.a.rahatsiz_etme !== true, 0)
                        onUzun: w.genisAc("odak")
                    }
                }
                DikeyKaydirici {
                    visible: Sistem.durum.parlaklik >= 0 && !w.ikiSutun
                    width: w.u; height: 2 * w.u + w.ara; kod: Tema.i.parlak; ad: "Parlaklık"
                    deger: Sistem.durum.parlaklik / 100
                    onDegisti: (d) => Sistem.parlaklikAyarla(Math.max(1, Math.round(d * 100)))
                    onUzun: w.genisAc("ekran")
                }
                DikeyKaydirici {
                    visible: Sistem.durum.sesVar === true && !w.ikiSutun
                    width: w.u; height: 2 * w.u + w.ara
                    kod: Sistem.durum.sessiz || Sistem.durum.ses === 0 ? Tema.i.sesYok : Sistem.durum.ses < 40 ? Tema.i.sesAz : Tema.i.ses
                    ad: "Ses"
                    deger: Sistem.durum.sessiz ? 0 : Sistem.durum.ses / 100
                    onDegisti: (d) => Sistem.sesAyarla(Math.round(d * 100))
                }
            }
            // ── 3. sıra: düzenlenebilir kısayollar (basılı tut → düzenle) ──
            Grid {
                id: kisayolIzgara
                columns: 4; spacing: w.ara
                Repeater {
                    model: w.duzenleniyor ? w.kisayolTumu.filter(function (k) { return w.kisayolHazir(k) }) : w.kisayollar
                    KareDugme {
                        required property string modelData
                        required property int index
                        readonly property var t: w.kisayolTanim[modelData] || {}
                        readonly property bool secili: w.kisayollar.indexOf(modelData) >= 0
                        kod: typeof t.kod === "function" ? t.kod() : (t.kod || 0)
                        ad: typeof t.ad === "function" ? t.ad() : (t.ad || "")
                        yazi: t.yazi ? t.yazi() : ""
                        acik: t.acik ? t.acik() : false
                        opacity: w.duzenleniyor && !secili ? 0.45 : 1
                        rotation: w.duzenleniyor ? (index % 2 ? 1.6 : -1.6) : 0
                        Behavior on rotation { NumberAnimation { duration: 140 } }
                        // Düzenlerken: (−) kaldırır, soluk olana dokunmak ekler
                        Rectangle {
                            visible: w.duzenleniyor
                            x: -6; y: -6; width: 22; height: 22; radius: 11
                            color: secili ? "#8E8E93" : "#34C759"
                            Text { anchors.centerIn: parent; text: secili ? "−" : "+"; color: "white"; font.pixelSize: 16; font.bold: true }
                        }
                        onTik: {
                            if (w.duzenleniyor) { w.kisayolDegistir(modelData); return }
                            if (t.tik) t.tik()
                        }
                        onUzun: w.duzenleniyor = true
                    }
                }
            }
            // "Bitti" kısayolların solunda durur (ekranın altına taşmasın)
            Item { width: 1; height: 0; visible: w.duzenleniyor
            Rectangle {
                // iki sütunda sol yanı dolu: kısayolların altında, sağa yaslı
                x: w.ikiSutun ? 4 * w.u + 3 * w.ara - width : -width - 18
                y: w.ikiSutun ? 0 : -kisayolIzgara.height - w.ara
                width: bitti.implicitWidth + 32; height: 34; radius: 17; color: Tema.vurgu
                Text { id: bitti; anchors.centerIn: parent; text: "Bitti"; color: "white"; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: w.duzenleniyor = false }
            } }
        }
    }

    // ── Sol sütun (yatay tablet, iPadOS): Şimdi Çalıyor, büyük parlaklık/ses kaydırıcıları, saat, Ev, pil ──
    // Yalnız çalışan içerik: Ev ve Saat kutucukları uygulaması kuruluysa, pil kutucuğu pil varsa görünür.
    Item {
        id: solKol
        visible: w.ikiSutun && w.tur === "denetim"
        width: 4 * w.u + 3 * w.ara; height: sKol.height
        x: denetim.x - w.ara * 2 - width
        y: denetim.y
        opacity: denetim.opacity
        scale: denetim.scale
        transformOrigin: Item.TopRight
        MouseArea { anchors.fill: parent }
        Column {
            id: sKol
            width: parent.width
            spacing: w.ara
            // Şimdi Çalıyor (MPRIS): kapak, başlık, sanatçı, ilerleme (süre biliniyorsa), denetimler
            Modul {
                id: medyaBuyuk
                readonly property bool var_: w.medya.var === true
                readonly property real konum: !var_ || !(w.medya.sure > 0) ? 0
                    : Math.min(1, (w.medya.konum + (w.medya.oynuyor ? Math.max(0, w.simdi.getTime() / 1000 - (w.medya.zaman || 0)) : 0)) / w.medya.sure)
                width: parent.width; height: 2 * w.u + w.ara
                onTik: if (!var_) { kabuk.cekmeceKapat(); kabuk.uygulamaAc("angora-muzik") }
                onUzun: { kabuk.cekmeceKapat(); kabuk.uygulamaAc("angora-muzik") }
                Image {
                    id: kapakB
                    x: 16; y: 16; width: 72; height: 72
                    source: medyaBuyuk.var_ ? (w.medya.kapak || "") : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true
                    sourceSize.width: 144
                    visible: status === Image.Ready
                }
                Rectangle { visible: !kapakB.visible; x: 16; y: 16; width: 72; height: 72; radius: 14
                            color: "#FF2D55"; Simge { anchors.centerIn: parent; kod: Tema.i.muzik; boyut: 36; color: "white" } }
                Column {
                    x: 104; y: 24; width: parent.width - 120; spacing: 2
                    Text { width: parent.width; elide: Text.ElideRight
                           text: medyaBuyuk.var_ ? (w.medya.baslik || w.medya.oyuncu || "") : "Müzik"
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold }
                    Text { width: parent.width; elide: Text.ElideRight
                           text: medyaBuyuk.var_ ? (w.medya.sanatci || w.medya.oyuncu || "") : "Çalan bir şey yok"
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
                }
                Item {
                    visible: medyaBuyuk.var_ && w.medya.sure > 0
                    x: 16; y: 104; width: parent.width - 32; height: 4
                    Rectangle { anchors.fill: parent; radius: 2; color: Tema.koyu ? "#33FFFFFF" : "#26000000" }
                    Rectangle { width: parent.width * medyaBuyuk.konum; height: parent.height; radius: 2; color: Tema.metin }
                }
                Row {
                    visible: medyaBuyuk.var_
                    anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 62; spacing: 28
                    Repeater {
                        model: [["previous", 0xF04AE], ["play-pause", 0], ["next", 0xF04AD]]
                        Item {
                            required property var modelData
                            width: 52; height: 52
                            Simge { anchors.centerIn: parent; boyut: modelData[0] === "play-pause" ? 38 : 30; color: Tema.metin
                                    kod: modelData[1] || (w.medya.oynuyor ? 0xF03E4 : 0xF040A)
                                    scale: mb.pressed ? 0.85 : 1; Behavior on scale { Gecis { tur: "kisa" } } }
                            MouseArea { id: mb; anchors.fill: parent; onClicked: { Mobil.titret(6); Sistem.medyaKomut(w.medya.oyuncu || "", modelData[0]) } }
                        }
                    }
                }
            }
            Row {
                spacing: w.ara
                DikeyKaydirici {
                    visible: Sistem.durum.parlaklik >= 0
                    width: w.u; height: 3 * w.u + 2 * w.ara; kod: Tema.i.parlak; ad: "Parlaklık"
                    deger: Sistem.durum.parlaklik / 100
                    onDegisti: (d) => Sistem.parlaklikAyarla(Math.max(1, Math.round(d * 100)))
                    onUzun: w.genisAc("ekran")
                }
                DikeyKaydirici {
                    visible: Sistem.durum.sesVar === true
                    width: w.u; height: 3 * w.u + 2 * w.ara
                    kod: Sistem.durum.sessiz || Sistem.durum.ses === 0 ? Tema.i.sesYok : Sistem.durum.ses < 40 ? Tema.i.sesAz : Tema.i.ses
                    ad: "Ses"
                    deger: Sistem.durum.sessiz ? 0 : Sistem.durum.ses / 100
                    onDegisti: (d) => Sistem.sesAyarla(Math.round(d * 100))
                }
                Column {
                    spacing: w.ara
                    // Saat: şimdiki saat ve tarih; dokununca Saat (alarm, zamanlayıcı, kronometre)
                    Modul {
                        width: 2 * w.u + w.ara; height: w.u
                        onTik: if (w.uygulamaVar("angora-saat")) { kabuk.cekmeceKapat(); kabuk.uygulamaAc("angora-saat") }
                        Column {
                            x: 16; anchors.verticalCenter: parent.verticalCenter
                            Text { text: Qt.formatTime(w.simdi, "HH:mm"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 28
                                   font.weight: Font.DemiBold; font.features: { "tnum": 1 } }
                            Text { text: w.simdi.toLocaleDateString(Qt.locale("tr_TR"), "d MMMM dddd"); color: Tema.metin2
                                   font.family: Tema.yazi; font.pixelSize: 12 }
                        }
                        Simge { visible: w.uygulamaVar("angora-saat"); anchors.right: parent.right; anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.saat; boyut: 24; color: Tema.metin2 }
                    }
                    // Ev (Home Assistant istemcisi): yalnız Ev uygulaması kuruluysa
                    Modul {
                        visible: w.uygulamaVar("angora-ev")
                        width: 2 * w.u + w.ara; height: w.u
                        onTik: { kabuk.cekmeceKapat(); kabuk.uygulamaAc("angora-ev") }
                        Row {
                            x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 12
                            Rectangle { width: 40; height: 40; radius: 20; color: "#FF9F0A"; anchors.verticalCenter: parent.verticalCenter
                                        Simge { anchors.centerIn: parent; kod: Tema.i.ev; boyut: 22; color: "white" } }
                            Column { anchors.verticalCenter: parent.verticalCenter
                                Text { text: "Ev"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                                Text { text: "Home Assistant"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                        }
                    }
                    // Pil: yüzde, şarj durumu ve dolum çubuğu; dokununca Ayarlar > Pil
                    Modul {
                        visible: Sistem.durum.pil >= 0
                        width: 2 * w.u + w.ara; height: w.u
                        onTik: { kabuk.cekmeceKapat(); Sistem.ayarlariAc("pil") }
                        Row {
                            x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 12
                            Rectangle { width: 40; height: 40; radius: 20; anchors.verticalCenter: parent.verticalCenter
                                        color: Sistem.durum.sarj ? "#34C759" : (Tema.koyu ? "#33FFFFFF" : "#1F000000")
                                        Simge { anchors.centerIn: parent; kod: Sistem.durum.sarj ? Tema.i.pilSarj : Tema.i.pil; boyut: 22
                                                color: Sistem.durum.sarj ? "white" : Tema.metin } }
                            Column { anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                Text { text: "%" + Sistem.durum.pil; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.DemiBold }
                                Item { width: 2 * w.u + w.ara - 14 - 40 - 12 - 18; height: 4
                                    Rectangle { anchors.fill: parent; radius: 2; color: Tema.koyu ? "#33FFFFFF" : "#26000000" }
                                    Rectangle { width: parent.width * Math.max(0, Math.min(1, Sistem.durum.pil / 100)); height: 4; radius: 2
                                                color: Sistem.durum.pil <= 20 && !Sistem.durum.sarj ? "#FF3B30" : "#34C759" } }
                                Text { text: Sistem.durum.sarj ? (Sistem.durum.pil >= 100 ? "Şarj oldu" : "Şarj oluyor") : "Pil"
                                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                        }
                    }
                }
            }
        }
    }

    // Kısayol tanımları: yalnız gerçekten çalışanlar (hazir) listelenir. Seçim ayarlarda kalıcı (denetim_kisayol).
    property bool duzenleniyor: false
    readonly property var kisayolTumu: ["karanlik", "geceIsigi", "ekranResmi", "ekranKaydi", "notlar", "hatirlatici", "kilit", "ayarlar",
                                        "pil", "takvim", "saat", "hesapMakinesi"]
    readonly property var kisayollar: {
        var k = kabuk.a.denetim_kisayol
        var l = Array.isArray(k) ? k : ["karanlik", "geceIsigi", "ekranResmi", "ekranKaydi", "notlar", "kilit", "ayarlar", "pil"]
        return l.filter(function (x) { return w.kisayolHazir(x) })
    }
    function kisayolHazir(k) {
        var t = kisayolTanim[k]
        return !!t && (!t.hazir || t.hazir())
    }
    function kisayolDegistir(k) {
        var l = kisayollar.slice(), i = l.indexOf(k)
        if (i >= 0) l.splice(i, 1); else l.push(k)
        Sistem.ayarla("denetim_kisayol", l)
    }
    function uygulamaVar(id) { var u = Sistem.uygulama(id); return !!(u && u.id) }
    readonly property var kisayolTanim: ({
        karanlik: { kod: function () { return Tema.koyu ? Tema.i.ay : Tema.i.gunes }, ad: "Karanlık Mod",
                    acik: function () { return Tema.koyu }, tik: function () { Sistem.ayarla("koyu", !Tema.koyu) } },
        ekranResmi: { kod: 0xF0100, ad: "Ekran Görüntüsü", hazir: function () { return Mobil.ekranResmiVar },
                      tik: function () { kabuk.cekmeceKapat(); Mobil.ekranResmiAl(550) } },
        notlar: { kod: Tema.i.belge, ad: "Notlar", hazir: function () { return w.uygulamaVar("angora-notlar") },
                  tik: function () { kabuk.cekmeceKapat(); kabuk.uygulamaAc("angora-notlar") } },
        hatirlatici: { kod: Tema.i.liste, ad: "Hatırlatıcılar", hazir: function () { return w.uygulamaVar("angora-hatirlatici") },
                       tik: function () { kabuk.cekmeceKapat(); kabuk.uygulamaAc("angora-hatirlatici") } },
        takvim: { kod: 0xF00ED, ad: "Takvim", hazir: function () { return w.uygulamaVar("angora-takvim") },
                  tik: function () { kabuk.cekmeceKapat(); kabuk.uygulamaAc("angora-takvim") } },
        kilit: { kod: Tema.i.kilit, ad: "Kilitle", tik: function () { kabuk.kilitle() } },
        // Gece Işığı: sıcak renk katmanı (GeceIsigi.qml; bu donanımda renk tablosu/gamma desteklenmiyor)
        geceIsigi: { kod: 0xF1A4C, ad: "Gece Işığı", acik: function () { return kabuk.a.gece_isigi === true },
                     tik: function () { Sistem.ayarla("gece_isigi", kabuk.a.gece_isigi !== true) } },
        // Ekran Kaydı (wf-recorder): Kontrol Merkezi kapandıktan sonra başlar; ikinci dokunuş ya da durum
        // çubuğundaki kırmızı gösterge durdurur. Video Videolar klasörüne, bildirimle.
        ekranKaydi: { kod: 0xF044B, ad: function () { return Denetim.kayitta ? "Kaydı Durdur" : "Ekran Kaydı" },
                      hazir: function () { return typeof Denetim !== "undefined" && Denetim.kayitVar },
                      acik: function () { return Denetim.kayitta || kayitGecikme.running },
                      tik: function () {
                          if (Denetim.kayitta) { Denetim.kayitDur(); return }
                          if (kayitGecikme.running) { kayitGecikme.stop(); return }
                          kabuk.cekmeceKapat(); kayitGecikme.start()
                      } },
        saat: { kod: 0xF051B, ad: "Saat", hazir: function () { return w.uygulamaVar("angora-saat") },
                tik: function () { kabuk.cekmeceKapat(); kabuk.uygulamaAc("angora-saat") } },
        hesapMakinesi: { kod: 0xF00EC, ad: "Hesap Makinesi", hazir: function () { return w.uygulamaVar("angora-hesap") },
                         tik: function () { kabuk.cekmeceKapat(); kabuk.uygulamaAc("angora-hesap") } },
        ayarlar: { kod: Tema.i.ayar, ad: "Ayarlar", tik: function () { kabuk.cekmeceKapat(); Sistem.ayarlariAc("") } },
        pil: { kod: function () { return Sistem.durum.sarj ? Tema.i.pilSarj : Tema.i.pil }, ad: function () { return "Pil %" + Sistem.durum.pil },
               yazi: function () { return "%" + Sistem.durum.pil }, hazir: function () { return Sistem.durum.pil >= 0 && !w.ikiSutun },
               tik: function () { kabuk.cekmeceKapat(); Sistem.ayarlariAc("pil") } }
    })

    // Kayıt, panelin kapanma canlandırması bittikten sonra başlar (videoda Kontrol Merkezi görünmesin)
    Timer { id: kayitGecikme; interval: 900; onTriggered: Denetim.kayitBasla() }
    // Gece Işığı katmanı (açıkken görünür)
    property var geceIsigiKatmani: GeceIsigi { }

    property var medya: ({ var: false })
    Connections { target: Sistem; function onMedyaDegisti(m) { w.medya = m } }
    Timer { interval: 3000; repeat: true; triggeredOnStart: true; running: w.visible && w.tur === "denetim"; onTriggered: Sistem.medyaOku() }

    // ── Genişleyen modül (basılı tut): Wi‑Fi ağları / Bluetooth aygıtları, gerçek liste ──
    property string genis: ""
    property var wifiAglar: []
    property var btAygitlar: []
    property bool taraniyor: false
    property string baglaniyor: ""
    function genisAc(t) {
        genis = t; Mobil.titret(12)
        if (t === "wifi") { taraniyor = true; Sistem.wifiTara() }
        else if (t === "bt") { taraniyor = true; Sistem.btEslesikler() }
    }
    Connections {
        target: Sistem
        function onWifiListesi(l) { w.wifiAglar = l; w.taraniyor = false }
        function onBtListesi(l) { w.btAygitlar = l; w.taraniyor = false }
        function onIslemBitti(tur, ok, ileti) {
            if (tur !== "wifi" && tur !== "bt") return
            var ag = w.baglaniyor
            w.baglaniyor = ""
            if (tur === "bt") { Sistem.btEslesikler(); return }
            if (ok) { w.wifiHata = ""; w.parolaAg = ""; Sistem.wifiTara(); return }
            // nmcli hata metni → anlaşılır ileti
            var m = (ileti || "").toLowerCase()
            if (/secrets|password|psk|802-1x|key-mgmt/.test(m)) {
                w.parolaAg = ag; w.parolaHata = ""
                w.parolaHata = w.sonParola !== "" ? "Parola yanlış. Yeniden deneyin." : ""
            } else if (/not authorized/.test(m)) { w.parolaAg = ""; w.wifiHata = "Wi‑Fi ayarlarını değiştirme izni yok (sistem izin hizmeti eksik)." }
            else if (/no network with ssid|not found/.test(m)) w.wifiHata = "“" + ag + "” artık görünmüyor."
            else if (/timeout|timed out/.test(m)) w.wifiHata = "“" + ag + "” yanıt vermedi. Yaklaşıp yeniden deneyin."
            else w.wifiHata = "“" + ag + "” ağına bağlanılamadı."
        }
    }
    property string parolaAg: ""          // parola penceresi açık olan ağ
    property string parolaHata: ""
    property string sonParola: ""
    property string wifiHata: ""
    // Karartma: dokununca genişleyen modül kapanır
    MouseArea {
        anchors.fill: parent
        visible: w.genis !== ""
        Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.25 }
        onClicked: w.genis = ""
    }
    Item {
        id: genisKutu
        readonly property bool acik: (w.genis === "wifi" || w.genis === "bt") && w.tur === "denetim"
        readonly property bool acikWifi: w.genis === "wifi"
        readonly property bool radyo: acikWifi ? Sistem.durum.wifiAcik === true : Sistem.durum.btAcik === true
        width: Math.min(w.width - 32, 380)
        height: Math.min(w.height - kabuk.ustYukseklik - kabuk.altYukseklik - 40, 64 + Math.max(60, gListe.contentHeight) + 60)
        x: kabuk.genis ? denetim.x + denetim.width - width : (w.width - width) / 2
        y: denetim.y
        visible: opacity > 0.01
        opacity: acik ? 1 : 0
        scale: acik ? 1 : 0.6
        transformOrigin: kabuk.genis ? Item.TopRight : Item.Top
        Behavior on opacity { NumberAnimation { duration: Tema.sure(200) } }
        Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.005 } }
        MouseArea { anchors.fill: parent }
        Rectangle { anchors.fill: parent; radius: 26; color: Tema.koyu ? "#F7232325" : "#FAF4F4F6"
                    border.width: 0.5; border.color: Tema.koyu ? "#33FFFFFF" : "#1A000000" }
        Item {
            id: gBaslik
            width: parent.width; height: 64
            Rectangle {
                x: 16; anchors.verticalCenter: parent.verticalCenter; width: 40; height: 40; radius: 20
                color: genisKutu.radyo ? Tema.vurgu : (Tema.koyu ? "#40FFFFFF" : "#26000000")
                Simge { anchors.centerIn: parent; kod: genisKutu.acikWifi ? Tema.i.wifi : Tema.i.bt; boyut: 21
                        color: genisKutu.radyo ? "white" : Tema.metin }
                MouseArea { anchors.fill: parent; anchors.margins: -6
                            onClicked: genisKutu.acikWifi ? Sistem.wifiAyarla(!genisKutu.radyo) : Sistem.btAyarla(!genisKutu.radyo) }
            }
            Text { x: 68; anchors.verticalCenter: parent.verticalCenter; text: genisKutu.acikWifi ? "Wi‑Fi" : "Bluetooth"
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
            Text { anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter
                   visible: w.taraniyor && genisKutu.radyo; text: "Aranıyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
        }
        ListView {
            id: gListe
            y: gBaslik.height; x: 8
            width: parent.width - 16; height: parent.height - y - 52
            clip: true
            model: !genisKutu.radyo ? [] : genisKutu.acikWifi ? w.wifiAglar : w.btAygitlar
            delegate: Item {
                id: sat
                required property var modelData
                readonly property string kim: modelData.adres || modelData.ad
                width: gListe.width; height: 46
                Rectangle { anchors.fill: parent; radius: 12; color: gm.pressed ? (Tema.koyu ? "#22FFFFFF" : "#14000000") : "transparent" }
                Simge { x: 10; anchors.verticalCenter: parent.verticalCenter; boyut: 18
                        kod: genisKutu.acikWifi ? Tema.i.wifi : (sat.modelData.simge || Tema.i.bt)
                        color: sat.modelData.bagli ? Tema.vurgu : Tema.metin2 }
                Text { x: 38; width: parent.width - 120; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                       text: sat.modelData.ad; color: sat.modelData.bagli ? Tema.vurgu : Tema.metin; font.family: Tema.yazi; font.pixelSize: 15
                       font.weight: sat.modelData.bagli ? Font.DemiBold : Font.Normal }
                Text { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                       text: w.baglaniyor === sat.kim ? "Bağlanıyor…" : sat.modelData.bagli ? "Bağlı" + (sat.modelData.pil >= 0 ? " · %" + sat.modelData.pil : "")
                             : (genisKutu.acikWifi && sat.modelData.kilitli === true ? "Parolalı" : "")
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                MouseArea {
                    id: gm; anchors.fill: parent
                    onClicked: {
                        if (genisKutu.acikWifi) {
                            if (sat.modelData.bagli) return
                            w.wifiHata = ""
                            // Parolalı ve kayıtlı olmayan ağ: önce parola sorulur (iPadOS gibi); kayıtlı/açık ağa doğrudan bağlanır
                            if (sat.modelData.kilitli === true && sat.modelData.kayitli !== true) { w.parolaHata = ""; w.parolaAg = sat.modelData.ad; return }
                            w.baglaniyor = sat.kim; w.sonParola = ""
                            Sistem.wifiBaglan(sat.modelData.ad, "")
                        } else {
                            w.baglaniyor = sat.kim
                            Sistem.btBaglan(sat.modelData.adres, !sat.modelData.bagli)
                        }
                    }
                }
            }
        }
        Text {
            anchors.centerIn: gListe
            visible: !(w.taraniyor && genisKutu.radyo) && gListe.count === 0
            text: !genisKutu.radyo ? "Kapalı" : genisKutu.acikWifi ? "Ağ bulunamadı" : "Eşleşmiş aygıt yok"
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14
        }
        Text {
            visible: w.wifiHata !== "" && genisKutu.acikWifi
            x: 16; width: parent.width - 32; y: parent.height - 50 - height - 6
            wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter
            text: w.wifiHata; color: "#FF453A"; font.family: Tema.yazi; font.pixelSize: 13
        }
        Rectangle { x: 16; width: parent.width - 32; height: 0.5; y: parent.height - 50; color: Tema.koyu ? "#33FFFFFF" : "#1F000000" }
        Text {
            x: 20; y: parent.height - 50; height: 50; verticalAlignment: Text.AlignVCenter
            text: genisKutu.acikWifi ? "Wi‑Fi Ayarları…" : "Bluetooth Ayarları…"
            color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15
            MouseArea { anchors.fill: parent; anchors.margins: -8
                        onClicked: { var t = genisKutu.acikWifi ? "wifi" : "bluetooth"; w.genis = ""; kabuk.cekmeceKapat(); Sistem.ayarlariAc(t) } }
        }
    }

    // ── Genişleyen Odak / Ekran modülü ──
    Item {
        id: secenekKutu
        readonly property bool acik: (w.genis === "odak" || w.genis === "ekran") && w.tur === "denetim"
        readonly property var secenekler: w.genis === "odak" ? [
                { ad: "Rahatsız Etme", alt: "Ben kapatana dek", secili: kabuk.a.rahatsiz_etme === true && !(kabuk.a.rahatsiz_bitis > 0),
                  is: function () { kabuk.odakAyarla(true, 0) } },
                { ad: "1 saat", alt: "Rahatsız Etme " + Qt.formatTime(new Date(Date.now() + 3600000), "HH:mm") + "'e dek", secili: false,
                  is: function () { kabuk.odakAyarla(true, Date.now() + 3600000) } },
                { ad: "Bu akşama kadar", alt: "Saat 19:00'a dek", secili: false, gizli: new Date().getHours() >= 19,
                  is: function () { var d = new Date(); d.setHours(19, 0, 0, 0); kabuk.odakAyarla(true, d.getTime()) } },
                { ad: "Kapat", alt: "Bildirimler normal gelir", secili: kabuk.a.rahatsiz_etme !== true,
                  is: function () { kabuk.odakAyarla(false, 0) } } ].filter(function (o) { return !o.gizli })
            : [ { ad: "Karanlık Mod", alt: Tema.koyu ? "Açık" : "Kapalı", secili: Tema.koyu, is: function () { Sistem.ayarla("koyu", !Tema.koyu) } },
                { ad: "Ekran ve Parlaklık Ayarları…", alt: "", secili: false,
                  is: function () { w.genis = ""; kabuk.cekmeceKapat(); Sistem.ayarlariAc("ekran") } } ]
        width: Math.min(w.width - 32, 360); height: 64 + secenekler.length * 56 + 12
        x: kabuk.genis ? denetim.x + denetim.width - width : (w.width - width) / 2
        y: denetim.y + 40
        visible: opacity > 0.01
        opacity: acik ? 1 : 0
        scale: acik ? 1 : 0.6
        transformOrigin: kabuk.genis ? Item.TopRight : Item.Top
        Behavior on opacity { NumberAnimation { duration: Tema.sure(200) } }
        Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.005 } }
        MouseArea { anchors.fill: parent }
        Rectangle { anchors.fill: parent; radius: 26; color: Tema.koyu ? "#F7232325" : "#FAF4F4F6"
                    border.width: 0.5; border.color: Tema.koyu ? "#33FFFFFF" : "#1A000000" }
        Text { x: 20; height: 60; verticalAlignment: Text.AlignVCenter; text: w.genis === "odak" ? "Odak" : "Ekran"
               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
        Column {
            x: 8; y: 60; width: parent.width - 16
            Repeater {
                model: secenekKutu.secenekler
                Item {
                    required property var modelData
                    width: parent.width; height: 56
                    Rectangle { anchors.fill: parent; radius: 12; color: so.pressed ? (Tema.koyu ? "#22FFFFFF" : "#14000000") : "transparent" }
                    Column { x: 14; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 60
                        Text { width: parent.width; elide: Text.ElideRight; text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15 }
                        Text { visible: text !== ""; width: parent.width; elide: Text.ElideRight; text: modelData.alt; color: Tema.metin2
                               font.family: Tema.yazi; font.pixelSize: 12 } }
                    Simge { visible: modelData.secili; anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
                            kod: 0xF012C; boyut: 20; color: Tema.vurgu }
                    MouseArea { id: so; anchors.fill: parent; onClicked: { modelData.is(); Mobil.titret(8) } }
                }
            }
        }
    }

    // ── Wi‑Fi parola penceresi (iPadOS) ──
    MouseArea {
        anchors.fill: parent
        visible: w.parolaAg !== ""
        onVisibleChanged: if (visible) { parolaAlan.text = ""; parolaAlan.forceActiveFocus(); Qt.inputMethod.show() } else Qt.inputMethod.hide()
        Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.35 }
        onClicked: w.parolaAg = ""
        Item {
            id: parolaKutu
            width: Math.min(parent.width - 32, 420); height: 214
            anchors.horizontalCenter: parent.horizontalCenter
            y: kabuk.ustYukseklik + (kabuk.genis ? 30 : 80)
            // Yanlış parola: kutu iki yana sallanır, cihaz titrer
            property real salla: 0
            transform: Translate { x: parolaKutu.salla }
            SequentialAnimation {
                id: sallaAnim
                NumberAnimation { target: parolaKutu; property: "salla"; to: 14; duration: 50 }
                NumberAnimation { target: parolaKutu; property: "salla"; to: -12; duration: 70 }
                NumberAnimation { target: parolaKutu; property: "salla"; to: 8; duration: 60 }
                NumberAnimation { target: parolaKutu; property: "salla"; to: 0; duration: 60 }
            }
            Connections { target: w; function onParolaHataChanged() { if (w.parolaHata !== "") { sallaAnim.restart(); Mobil.titret(40) } } }
            MouseArea { anchors.fill: parent }
            Rectangle { anchors.fill: parent; radius: 22; color: Tema.koyu ? "#FA2C2C2E" : "#FAF7F7F9"
                        border.width: 0.5; border.color: Tema.koyu ? "#33FFFFFF" : "#1A000000" }
            Column {
                x: 20; y: 18; width: parent.width - 40; spacing: 6
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle
                       text: "“" + w.parolaAg + "” için parolayı girin"; color: Tema.metin
                       font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; height: 20
                       text: w.parolaHata !== "" ? w.parolaHata : w.baglaniyor !== "" ? "Bağlanıyor…" : "Wi‑Fi parolası"
                       color: w.parolaHata !== "" ? "#FF453A" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            }
            Rectangle {
                x: 20; y: 78; width: parent.width - 40; height: 44; radius: 12
                color: Tema.koyu ? "#1C1C1E" : "white"; border.width: 1
                border.color: parolaAlan.activeFocus ? Tema.vurgu : (Tema.koyu ? "#33FFFFFF" : "#26000000")
                TextInput {
                    id: parolaAlan
                    x: 12; width: parent.width - 60; anchors.verticalCenter: parent.verticalCenter; clip: true
                    echoMode: goster.acik ? TextInput.Normal : TextInput.Password
                    passwordCharacter: "•"
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                    color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17
                    onAccepted: baglanDugme.tikla()
                    onTextChanged: if (text !== "") w.parolaHata = ""
                    Text { visible: !parolaAlan.text; text: "Parola"; color: Tema.metin3; font: parolaAlan.font; anchors.verticalCenter: parent.verticalCenter }
                }
                Item {
                    id: goster
                    property bool acik: false
                    anchors.right: parent.right; width: 44; height: parent.height
                    Simge { anchors.centerIn: parent; kod: goster.acik ? 0xF0209 : 0xF0208; boyut: 20; color: Tema.metin2 }
                    MouseArea { anchors.fill: parent; onClicked: goster.acik = !goster.acik }
                }
            }
            Text { x: 20; y: 130; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter
                   visible: parolaAlan.text.length > 0 && parolaAlan.text.length < 8
                   text: "Wi‑Fi parolası en az 8 karakterdir"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
            Rectangle { y: parent.height - 56; width: parent.width; height: 0.5; color: Tema.koyu ? "#33FFFFFF" : "#1F000000" }
            Rectangle { x: parent.width / 2; y: parent.height - 56; width: 0.5; height: 56; color: Tema.koyu ? "#33FFFFFF" : "#1F000000" }
            Text {
                x: 0; y: parent.height - 56; width: parent.width / 2; height: 56
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                text: "Vazgeç"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 17
                MouseArea { anchors.fill: parent; onClicked: w.parolaAg = "" }
            }
            Text {
                id: baglanDugme
                readonly property bool olur: parolaAlan.text.length >= 8 && w.baglaniyor === ""
                function tikla() {
                    if (!olur) return
                    w.sonParola = parolaAlan.text; w.parolaHata = ""; w.baglaniyor = w.parolaAg
                    Sistem.wifiBaglan(w.parolaAg, parolaAlan.text)
                }
                x: parent.width / 2; y: parent.height - 56; width: parent.width / 2; height: 56
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                text: w.baglaniyor !== "" ? "Bağlanıyor…" : "Bağlan"; color: olur ? Tema.vurgu : Tema.metin3
                font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold
                MouseArea { anchors.fill: parent; onClicked: baglanDugme.tikla() }
            }
        }
    }

    // ── Bileşenler ───────────────────────────────────────────
    component Modul: Item {
        id: m
        property bool acik: false
        default property alias ic: icYer.data
        signal tik
        BuzluCam { anchors.fill: parent; radius: 22; renk: Tema.koyu ? "#B32C2C2E" : "#CCF7F7F9"
                   ekranX: m.mapToItem(null, 0, 0).x; ekranY: m.mapToItem(null, 0, 0).y }
        Rectangle { anchors.fill: parent; radius: 22; color: "white"; opacity: mfa.pressed ? 0.12 : 0 }
        signal uzun
        scale: mfa.pressed ? 0.97 : 1
        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
        MouseArea { id: mfa; anchors.fill: parent; onClicked: m.tik(); onPressAndHold: m.uzun() }
        Item { id: icYer; anchors.fill: parent }
    }
    component YuvarlakDugme: Item {
        id: y
        property int kod: 0
        property bool acik: false
        property color renkAcik: Tema.vurgu
        property string ad: ""
        signal tik
        signal uzun
        width: 56; height: 56
        Rectangle {
            anchors.fill: parent; radius: 28
            color: y.acik ? y.renkAcik : (Tema.koyu ? "#40FFFFFF" : "#26000000")
            scale: yfa.pressed ? 0.92 : 1
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
            Behavior on color { ColorAnimation { duration: 180 } }
            Simge { anchors.centerIn: parent; kod: y.kod; boyut: 26; color: y.acik ? "white" : Tema.metin }
        }
        MouseArea { id: yfa; anchors.fill: parent; anchors.margins: -6; onClicked: y.tik(); onPressAndHold: y.uzun() }
        Accessible.role: Accessible.CheckBox
        Accessible.name: y.ad
        Accessible.checked: y.acik
        Accessible.onPressAction: y.tik()
    }
    component KareDugme: Item {
        id: k
        property int kod: 0
        property string ad: ""
        property string yazi: ""
        property bool acik: false
        signal tik
        width: w.u; height: w.u
        BuzluCam { anchors.fill: parent; radius: 20; renk: Tema.koyu ? "#B32C2C2E" : "#CCF7F7F9"
                   ekranX: k.mapToItem(null, 0, 0).x; ekranY: k.mapToItem(null, 0, 0).y
                   scale: kfa.pressed ? 0.94 : 1
                   Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } } }
        Rectangle { anchors.fill: parent; radius: 20; color: "white"; visible: k.acik; scale: kfa.pressed ? 0.94 : 1 }
        Simge { anchors.centerIn: parent; anchors.verticalCenterOffset: k.yazi ? -8 : 0; kod: k.kod; boyut: 26
                color: k.acik ? "#FF3B30" : Tema.metin }
        Text { visible: k.yazi !== ""; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height / 2 + 12
               text: k.yazi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
        signal uzun
        MouseArea { id: kfa; anchors.fill: parent; onClicked: k.tik(); onPressAndHold: k.uzun() }
        Accessible.role: Accessible.Button
        Accessible.name: k.ad
        Accessible.onPressAction: k.tik()
    }
    // iOS biçiminde dikey kaydırıcı: parmağın kayması kadar değişir (dokunulan yere atlamaz)
    component DikeyKaydirici: Item {
        id: dk
        property real deger: 0.5
        property int kod: 0
        property string ad: ""
        signal degisti(real d)
        signal uzun
        property real yerel: deger
        property bool surukleniyor: false
        onDegerChanged: if (!surukleniyor) yerel = deger
        Item {
            anchors.fill: parent
            scale: dfa.pressed ? 1.04 : 1
            Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            BuzluCam { anchors.fill: parent; radius: 22; renk: Tema.koyu ? "#B32C2C2E" : "#CCF7F7F9"
                       ekranX: dk.mapToItem(null, 0, 0).x; ekranY: dk.mapToItem(null, 0, 0).y }
            // Dolgu: alttan yükselen yuvarlak dikdörtgen (köşe kırpma katmanı kullanılmaz)
            Rectangle {
                readonly property real boy: parent.height * dk.yerel
                visible: boy > 1
                width: parent.width
                height: Math.max(boy, 0); y: parent.height - height
                radius: Math.min(22, height / 2)
                color: Tema.koyu ? "#F2FFFFFF" : "#FFFFFF"
            }
            Simge { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 40; kod: dk.kod; boyut: 26
                    color: dk.yerel > 0.18 ? "#3A3A3C" : Tema.metin }
        }
        MouseArea {
            id: dfa
            anchors.fill: parent
            property real basY: 0
            property real basDeger: 0
            onPressed: (m) => { basY = m.y; basDeger = dk.yerel; dk.surukleniyor = true; uzunSayac.restart() }
            // Kaymadan basılı tutunca (iPadOS) genişler
            Timer { id: uzunSayac; interval: 550; onTriggered: if (Math.abs(dfa.mouseY - dfa.basY) < 8) { dk.yerel = dfa.basDeger; dk.uzun() } }
            onPositionChanged: (m) => {
                dk.yerel = Math.max(0, Math.min(1, basDeger + (basY - m.y) / dk.height))
                dk.degisti(dk.yerel)
            }
            onReleased: { uzunSayac.stop(); dk.surukleniyor = false; dk.degisti(dk.yerel) }
            onCanceled: dk.surukleniyor = false
        }
        Accessible.role: Accessible.Slider
        Accessible.name: dk.ad
        Accessible.description: "%" + Math.round(dk.yerel * 100)
    }
    component BildirimKarti: Item {
        id: bk
        property var b: ({})
        property int yigin: 0                   // altta bekleyen aynı uygulamadan bildirim sayısı
        property string grup: ""
        height: 74 + (yigin > 0 ? (yigin > 1 ? 16 : 8) : 0)
        Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        property real kay: 0
        // Yığının alttaki plakaları
        Repeater {
            model: Math.min(2, bk.yigin)
            Rectangle {
                required property int index
                x: bk.kay + 10 * (index + 1); width: bk.width - 20 * (index + 1); y: 74 - 64 + 8 * (index + 1); height: 64
                radius: 20; color: Tema.koyu ? "#992C2C2E" : "#C7F7F7F9"; opacity: (1 - 0.3 * index) * (1 - Math.min(0.9, Math.abs(bk.kay) / (bk.width * 0.6)))
                z: -1 - index
            }
        }
        Behavior on kay { enabled: !bfa.pressed; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Item {
            x: bk.kay; width: parent.width; height: 74
            opacity: 1 - Math.min(0.9, Math.abs(bk.kay) / (bk.width * 0.6))
            Rectangle { anchors.fill: parent; radius: 22; color: Tema.koyu ? "#C72C2C2E" : "#E6F7F7F9" }
            UygSimge { x: 14; anchors.verticalCenter: parent.verticalCenter; boyut: 38; plaka: true; ad: (bk.b.simge || "") + "|dialog-information" }
            Column {
                x: 64; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 80
                Item { width: parent.width; height: 19
                    Text { text: bk.b.baslik || bk.b.uygulama || ""; width: parent.width - zm.width - 8; elide: Text.ElideRight
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                    Text { id: zm; anchors.right: parent.right; text: kabuk.goreliZaman(bk.b.zaman); color: Tema.metin3
                           font.family: Tema.yazi; font.pixelSize: 12 } }
                Text { visible: text !== ""; text: kabuk.a.bildirim_onizleme === "asla" ? "" : (bk.b.govde || "")
                       width: parent.width; elide: Text.ElideRight; maximumLineCount: 1; textFormat: Text.PlainText
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
                Text { visible: bk.yigin > 0; text: bk.yigin + " bildirim daha"; color: Tema.metin3
                       font.family: Tema.yazi; font.pixelSize: 12 }
            }
        }
        MouseArea {
            id: bfa
            anchors.fill: parent
            property real basX: 0
            property bool kaydi: false
            preventStealing: kaydi
            onPressed: (m) => { basX = m.x; kaydi = false }
            onPositionChanged: (m) => { if (Math.abs(m.x - basX) > 12) kaydi = true; if (kaydi) bk.kay = m.x - basX }
            onReleased: {
                // Yığın: kaydırınca tüm grup silinir, dokununca açılır
                if (Math.abs(bk.kay) > bk.width * 0.3) { if (bk.yigin > 0) w.grupSil(bk.grup); else kabuk.gecmisSil(bk.b.gid) }
                else if (!kaydi) { if (bk.yigin > 0) w.grupAc(bk.grup, true); else kabuk.bildirimAc(bk.b) }
                bk.kay = 0
            }
            onCanceled: bk.kay = 0
        }
    }
}
