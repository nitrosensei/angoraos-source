import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Dock: sabitlenmiş + açık uygulamalar, büyütme, zıplama, sağ tık menüsü, dosya bırakma, otomatik gizleme.
// Ana ekranda (ayar dock_ekran: "tum" ise her ekranda) bir tane; Kabuk Instantiator'la kurar.
Window {
    id: w
    property string ekranAd: ""
    screen: kabuk.ekran(ekranAd)
    visible: true
    color: "transparent"
    title: "Angora Dock"
    readonly property int boyut: kabuk.dockBoyut
    readonly property real buyutmeOrani: kabuk.a.buyutme === false ? 1 : (kabuk.a.buyutme_orani || 1.6)
    readonly property int ustBosluk: Math.round(boyut * (buyutmeOrani - 1)) + Math.max(34, Tema.yz(26) + 18)   // büyütme + ad balonu
    readonly property int cubukY: 8
    readonly property var tabanMerkez: { var l = [], x = 0; for (var i = 0; i < ogeler.length; i++) { var g = ogeler[i].ayrac ? 9 : boyut; l.push(x + g / 2); x += g + 4 } return l }
    readonly property real tabanGenislik: { var x = 0; for (var i = 0; i < ogeler.length; i++) x += (ogeler[i].ayrac ? 9 : boyut) + 4; return x - 4 + 12 }
    readonly property int istenenGenislik: Math.ceil(tabanGenislik) + Math.round(boyut * (buyutmeOrani - 1)) * 2 + 40
    width: istenenGenislik
    // Simgeler peş peşe gelirken KWin'in önceki boyut için gönderdiği bildirim yenisinden sonra işlenip pencereyi eski
    // genişliğine döndürebiliyor: Dock iki yanından kırpık kalıyordu. Fark kapanana kadar istenen genişlik yeniden yazılır.
    property int genislikDeneme: 0
    onIstenenGenislikChanged: { genislikDeneme = 0; genislikBekci.restart() }
    Timer {
        id: genislikBekci
        interval: 250
        onTriggered: {
            if (w.width === w.istenenGenislik || w.genislikDeneme >= 8) return
            w.genislikDeneme++
            console.warn("Dock genişliği", w.width, "istenen", w.istenenGenislik)
            w.width = Qt.binding(function () { return w.istenenGenislik })
            restart()
        }
    }
    height: boyut + 18 + ustBosluk
    LS.Window.layer: LS.Window.LayerTop
    LS.Window.anchors: LS.Window.AnchorBottom
    // Ayrılan alan aşağıdaki "alan" penceresinde; Dock'un kendisi o alanın içine, ekran kenarına kadar çizilir (-1)
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-dock"

    // Büyütülen pencereler Dock'un altına girmesin: ekranın altında görünmez, dokunmayı geçiren bir şerit alan ayırır.
    // Sol-sağ-alt kenarlara tutturulur: phoc (tablet) yalnız tek kenara tutturulmuş yüzeyin ayırdığı alanı yok sayıyordu.
    property Window alan: Window {
        transientParent: null
        screen: w.screen
        visible: w.visible
        color: "transparent"
        title: "Angora Dock Alanı"
        flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
        width: 1; height: 1
        LS.Window.layer: LS.Window.LayerBottom
        LS.Window.anchors: LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
        LS.Window.exclusionZone: kabuk.dockGizle ? 0 : w.boyut + 10 + w.cubukY   // tam çubuğun üst kenarı: arada boşluk kalmaz
        LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
        LS.Window.scope: "angora-dock-alan"
    }

    // Küçültme efekti (cin lambası / sıkıştır) pencereyi Dock'taki yerine çeksin: her pencerenin hedefi KWin'e bildirilir.
    // Açık pencerenin hedefi, küçültülünce açılacak yuvadır (ayırıcının sağı); "uygulama simgesine küçült" açıkken simgesi.
    readonly property var pencereYerleri: {
        var r = {}, o = ogeler, m = tabanMerkez, b = boyut, p = Sistem.pencereler
        if (m.length !== o.length || !o.length) return r
        var sol = (width - tabanGenislik + 12) / 2, y = height - cubukY - 5 - b, ekle = o.length - 1, uyg = {}
        function kutu(x) { return Qt.rect(Math.max(0, Math.round(sol + x - b / 2)), Math.max(0, y), b, b) }
        for (var i = 0; i < o.length; i++) {
            if (o[i].kucukPencere) r[o[i].pencere.id] = kutu(m[i])
            else if (o[i].id === "indirilenler" || o[i].id === "cop") ekle = Math.min(ekle, i)
            else uyg[o[i].id] = i
        }
        var simgeye = kabuk.a.kucult_simgeye === true
        for (var j = 0; j < p.length; j++) {
            if (r[p[j].id]) continue
            var u = uyg[Sistem.pencereUygulamasi(p[j])]
            r[p[j].id] = simgeye && u !== undefined ? kutu(m[u]) : kutu(m[ekle] - (b + 4) / 2)
        }
        return r
    }
    PencereYeri { pencere: w; yerler: w.pencereYerleri }

    // Gizlenme: otomatik gizlemede fare alt kenara gelince açılır; dokunmatikte (fare yok) alt kenardaki ince şeride
    // dokununca açılır, 4 sn dokunulmazsa yeniden gizlenir
    property bool uzerinde: hov.hovered
    property bool dokunAcik: false
    Timer { id: dokunSure; interval: 4000; onTriggered: w.dokunAcik = false }
    function dokunuldu() { if (kabuk.dockGizle) { w.dokunAcik = true; dokunSure.restart() } }
    readonly property bool acik: !kabuk.dockGizle || uzerinde || dokunAcik || suruk >= 0 || onizleme.acik || kabuk.panel === "menu" && kabuk.menuDock
    property real kayma: acik ? 0 : boyut + 30
    Behavior on kayma { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

    function maskeGuncelle() {
        if (uzerinde) Sistem.maskeKaldir(w)
        else if (!acik) Sistem.maske(w, 0, height - 6, width, 6)
        else Sistem.maske(w, cubuk.x, cubuk.y, cubuk.width, cubuk.height)
    }
    onUzerindeChanged: maskeGuncelle()
    onAcikChanged: maskeGuncelle()
    onWidthChanged: { maskeGuncelle(); genislikBekci.restart() }
    onHeightChanged: maskeGuncelle()
    Component.onCompleted: Qt.callLater(maskeGuncelle)

    // Liste her pencere olayında (odak, başlık…) yeniden hesaplanır; ama simgeler yalnız içerik gerçekten değişince
    // yeniden kurulur: aynı listeyle kurmak bile Dock'u 60-120 ms donduruyordu
    property var ogeler: []
    property string ogelerIzi: ""
    function ogeleriYaz() {
        if (suruk >= 0 && !surukBitti) return      // sürüklenirken simgeler yeniden kurulmaz
        var iz = JSON.stringify(hesaplanan, function (k, v) { return k === "pencere" ? [v.id, v.resim || ""] : v })
        if (iz === ogelerIzi) return
        ogelerIzi = iz
        surukSifirla()
        ogeler = hesaplanan
    }

    // Sabitlenen simgeleri sürükleyip sıralama: tutulan simge fareyi izler, aradakiler yana kayıp yer açar.
    // Bırakınca yeni sıra ayara yazılır; simgeler yeni sırayla kurulana kadar bu görünüm korunur.
    property int suruk: -1
    property int surukHedef: -1
    property real surukX: 0
    property bool surukBitti: false
    readonly property real simgeSol: (width - tabanGenislik + 12) / 2
    function sabitMi(i) { return !!ogeler[i] && kabuk.dockListe.indexOf(ogeler[i].id) >= 0 }
    function surukle(i, x) {
        if (suruk < 0) { suruk = i; surukBitti = false; onizleme.kapat() }
        surukX = x
        var h = suruk, uzak = 1e9
        for (var j = 0; j < ogeler.length; j++) {
            var u = Math.abs(simgeSol + tabanMerkez[j] - x)
            if (sabitMi(j) && u < uzak) { uzak = u; h = j }
        }
        surukHedef = h
    }
    function surukBirak() {
        if (suruk < 0 || surukBitti) return
        if (surukHedef === suruk) { surukSifirla(); ogeleriYaz(); return }
        var sabit = kabuk.dockListe.slice(), id = ogeler[suruk].id, komsu = ogeler[surukHedef].id
        sabit.splice(sabit.indexOf(id), 1)
        sabit.splice(sabit.indexOf(komsu) + (surukHedef > suruk ? 1 : 0), 0, id)
        surukBitti = true
        surukSure.restart()
        Sistem.ayarla(kabuk.dockAnahtar, sabit)
    }
    function surukSifirla() { surukSure.stop(); suruk = -1; surukHedef = -1; surukBitti = false }
    Timer { id: surukSure; interval: 1500; onTriggered: { w.surukSifirla(); w.ogeleriYaz() } }

    // Birden çok penceresi olan uygulamanın üstünde beklenince pencerelerinin görüntüleri
    property Window onizleme: DockOnizleme { transientParent: null; screen: w.screen; dock: w }
    onHesaplananChanged: ogeleriYaz()
    // Küçültülmüş pencerenin adı (şarkı, sekme…) simgeler kurulmadan da güncel kalır
    function ogeAdi(o) {
        if (o.kucukPencere) {
            var p = Sistem.pencereler
            for (var i = 0; i < p.length; i++) if (p[i].id === o.pencere.id) return p[i].ad || o.ad || ""
        }
        return o.ad || o.id || ""
    }
    readonly property var hesaplanan: {
        var _uygulamalar = Sistem.uygulamalar      // uygulama listesi geç yüklenirse (tablet) Dock yeniden kurulur
        var l = [{ id: "launchpad", ad: "Uygulamalar", simge: "angora-launchpad" }]
        var sabit = kabuk.dockListe
        var var_ = {}
        for (var i = 0; i < sabit.length; i++) {
            var u = Sistem.uygulama(sabit[i])
            if (u && u.id) { l.push(u); var_[u.id] = true }
        }
        var ayrac = false
        var p = Sistem.pencereler
        for (var j = 0; j < p.length; j++) {
            var id = Sistem.pencereUygulamasi(p[j])
            if (!id || var_[id]) continue
            var_[id] = true
            if (!ayrac) { l.push({ id: "-", ayrac: true }); ayrac = true }
            var u2 = Sistem.uygulama(id)
            l.push(u2 && u2.id ? u2 : { id: id, ad: p[j].sinif || p[j].ad, simge: p[j].sinif ? p[j].sinif.toLowerCase() : "application-x-executable", gecici: true })
        }
        // Son kullanılan uygulamalar (macOS "Önerilen ve son kullanılan uygulamaları Dock'ta göster"): en çok 3.
        // Kapalı uygulamaların açıkmış gibi Dock'ta kalmaması için öntanımlı kapalı; Ayarlar → Masaüstü ve Dock'tan açılır.
        if (kabuk.a.dock_son === true) {
            var son = (kabuk.a.son_uygulamalar || []).filter(function (k) { return !var_[k] && Sistem.uygulama(k).id }).slice(0, 3)
            if (son.length) l.push({ id: "-", ayrac: true })
            son.forEach(function (k) { var_[k] = true; l.push(Sistem.uygulama(k)) })
        }
        l.push({ id: "-", ayrac: true })
        // Küçültülen pencereler: ayırıcının sağında, anlık görüntüleriyle (macOS). "Pencereleri uygulama simgesine
        // küçült" açıksa burada görünmez; uygulama simgesine tıklayınca ya da sağ tık menüsünden geri gelir.
        if (kabuk.a.kucult_simgeye !== true) {
            for (var k2 = 0; k2 < p.length; k2++) {
                if (!p[k2].kucuk) continue
                var su = Sistem.uygulama(Sistem.pencereUygulamasi(p[k2]))
                l.push({ id: "pencere:" + p[k2].id, kucukPencere: true, pencere: p[k2], ad: (su && su.ad) || "",
                         simge: su && su.simge ? su.simge : (p[k2].sinif ? p[k2].sinif.toLowerCase() : "application-x-executable") })
            }
        }
        if (kabuk.a.dock_indirilenler !== false)
            l.push({ id: "indirilenler", ad: "İndirilenler", simge: "folder-download" })
        l.push({ id: "cop", ad: "Çöp Sepeti", simge: copBos ? "user-trash" : "user-trash-full" })
        return l
    }
    readonly property var rozetler: Sistem.rozetler || ({})
    Connections { target: kabuk; function onDikkatIstendi(k) { w.dikkatKimlik = k; w.dikkatKimlik = "" } }
    property string dikkatKimlik: ""
    property bool copBos: Dosya.copBosMu()
    Timer { interval: 3000; running: true; repeat: true; onTriggered: w.copBos = Dosya.copBosMu() }

    property real fareX: -1000
    // Büyütme girişte ve çıkışta yumuşak açılır/kapanır; çıkarken son fare yeri korunur, simgeler oradan söner
    property real buyume: hov.hovered && suruk < 0 ? 1 : 0
    Behavior on buyume { NumberAnimation { duration: Tema.sure(140); easing.type: Easing.OutCubic } }
    // Büyütme eğrisinin (kosinüs) integrali. Her simge, kapladığı aralığın ortalaması kadar büyür: böylece simgelerin
    // toplam genişliği fare gezerken sabit kalır (tek noktadan ölçünce toplam birkaç piksel oynuyor, şerit titriyordu)
    function egriAlani(t) { var r = boyut * 2.6; return r * 2 / Math.PI * Math.sin(Math.max(-1, Math.min(1, t / r)) * Math.PI / 2) }
    HoverHandler { id: hov; onPointChanged: if (hovered) w.fareX = point.position.x }
    // Gizli Dock'u dokunarak açma (fare zaten üzerine gelince açar)
    MouseArea {
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: 6
        enabled: kabuk.dockGizle && !w.acik
        onPressed: w.dokunuldu()
    }

    Item {
        anchors.fill: parent
        transform: Translate { y: w.kayma }

        Rectangle {
            id: cubuk
            anchors.horizontalCenter: parent.horizontalCenter; anchors.alignWhenCentered: false
            anchors.bottom: parent.bottom; anchors.bottomMargin: w.cubukY
            width: satir.width + 12; height: w.boyut + 10
            radius: 18
            color: Tema.koyu ? (dbul.var_ ? "#8C2C2C2E" : "#A62C2C2E") : (dbul.var_ ? "#99F6F6F8" : "#B3F6F6F8")
            border.color: Tema.koyu ? "#40FFFFFF" : "#30FFFFFF"
            // Buzlu cam: Dock şeridinin arkası KWin'de bulanıklaşır (gizlenirken bölge de kayar)
            Bulanik {
                id: dbul
                pencere: w
                yaricap: 18
                etkin: w.kayma < cubuk.height
                bolgeler: [Qt.rect(cubuk.x, cubuk.y + w.kayma, cubuk.width, cubuk.height)]
            }
            Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 17; color: "transparent"; border.color: Tema.koyu ? "#30000000" : "#14000000" }
        }

        Row {
            id: satir
            anchors.horizontalCenter: parent.horizontalCenter; anchors.alignWhenCentered: false
            anchors.bottom: parent.bottom; anchors.bottomMargin: w.cubukY + 5
            spacing: 4
            Repeater {
                model: w.ogeler
                delegate: Item {
                    id: oge
                    required property var modelData
                    required property int index
                    readonly property bool ayrac: modelData.ayrac === true
                    readonly property bool kucukPencere: modelData.kucukPencere === true
                    readonly property bool ozel: ayrac || kucukPencere || modelData.id === "launchpad" || modelData.id === "cop" || modelData.id === "indirilenler"
                    readonly property var pencereler: (Sistem.pencereler, ozel ? [] : Sistem.uygulamaPencereleri(modelData.id))
                    // Çalışıyor göstergesi yalnız uygulamanın ekranda (ya da küçültülmüş) gerçek bir penceresi varken
                    readonly property bool calisiyor: pencereler.length > 0
                    // Dikkat isteyen pencere (KWin demandsAttention) ya da Unity "urgent": uygulama öne gelene kadar sıçrar
                    readonly property bool dikkat: !pencereler.some(function (p) { return p.etkin })
                                                   && ((!!rozet && rozet.acil) || pencereler.some(function (p) { return p.dikkat }))
                    onDikkatChanged: if (dikkat && !Tema.azHareket) dikkatZipla.start(); else dikkatZipla.stop()
                    Connections { target: w; function onDikkatKimlikChanged() { if (w.dikkatKimlik === oge.modelData.id && !Tema.azHareket) dikkatZipla.start() } }
                    // Açılış sıçraması pencere gelene kadar sürer (en çok ~8 sn)
                    property bool aciliyor: false
                    onCalisiyorChanged: if (calisiyor) aciliyor = false
                    Timer { running: oge.aciliyor; interval: 8000; onTriggered: oge.aciliyor = false }
                    readonly property var rozet: oge.ozel ? null : w.rozetler[modelData.id] || null
                    readonly property real olcek: {
                        if (ayrac || w.buyutmeOrani <= 1 || w.buyume <= 0) return 1
                        var dx = (w.width - w.tabanGenislik + 12) / 2 + w.tabanMerkez[index] - w.fareX, y = w.boyut / 2 + 2
                        return 1 + (w.buyutmeOrani - 1) * w.buyume * (w.egriAlani(dx + y) - w.egriAlani(dx - y)) / (2 * y)
                    }
                    property real ziplama: 0
                    readonly property bool surukleniyor: w.suruk === index
                    z: surukleniyor ? 2 : 0
                    transform: Translate {
                        x: oge.surukleniyor ? (w.surukBitti ? w.tabanMerkez[w.surukHedef] - w.tabanMerkez[oge.index]
                                                            : w.surukX - w.simgeSol - w.tabanMerkez[oge.index])
                                            : oge.yerAc
                    }
                    property real yerAc: {
                        var i = index, s = w.suruk, h = w.surukHedef
                        if (s < 0 || i === s) return 0
                        return i > s && i <= h ? -(w.boyut + 4) : i < s && i >= h ? w.boyut + 4 : 0
                    }
                    Behavior on yerAc { enabled: w.suruk >= 0; NumberAnimation { duration: Tema.sure(160); easing.type: Easing.OutCubic } }
                    // Sesli Anlatım: uygulama adı, açık mı, okunmamış sayısı
                    Accessible.role: ayrac ? Accessible.Separator : Accessible.Button
                    Accessible.name: ayrac ? "" : w.ogeAdi(modelData)
                    Accessible.description: (calisiyor ? "açık" : "") + (rozet && rozet.sayi ? (calisiyor ? ", " : "") + rozet.sayi + " yeni" : "")
                    width: ayrac ? 9 : w.boyut * olcek
                    height: w.boyut

                    Rectangle { visible: oge.ayrac; width: 1; height: w.boyut - 12; anchors.centerIn: parent; color: Tema.koyu ? "#40FFFFFF" : "#30000000" }

                    UygSimge {
                        id: simge
                        plaka: true
                        kaynakBoyut: Math.round(w.boyut * w.buyutmeOrani * 2)
                        visible: !oge.ayrac && !(oge.kucukPencere && kucukResim.status === Image.Ready)
                        boyut: w.boyut * oge.olcek
                        anchors.horizontalCenter: parent.horizontalCenter; anchors.alignWhenCentered: false
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: oge.ziplama
                        ad: oge.modelData.simge || ""
                    }
                    // Küçültülmüş pencere: anlık görüntüsü + sağ altta uygulama simgesi rozeti
                    Item {
                        visible: oge.kucukPencere
                        width: simge.boyut; height: simge.boyut
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: oge.ziplama
                        scale: girdi ? 1 : 0.5; opacity: girdi ? 1 : 0
                        property bool girdi: false
                        Component.onCompleted: girdi = true
                        Behavior on scale { NumberAnimation { duration: Tema.sure(220); easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: Tema.sure(160) } }
                        Image {
                            id: kucukResim
                            anchors.fill: parent; anchors.margins: parent.width * 0.04
                            source: oge.kucukPencere && oge.modelData.pencere.resim ? oge.modelData.pencere.resim : ""
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true; cache: false; smooth: true; mipmap: true
                            sourceSize.width: 256; sourceSize.height: 256
                        }
                        UygSimge {
                            visible: kucukResim.status === Image.Ready
                            ad: oge.modelData.simge || ""
                            boyut: Math.round(parent.width * 0.42)
                            anchors.right: parent.right; anchors.bottom: parent.bottom
                        }
                    }
                    Rectangle {
                        visible: oge.calisiyor && kabuk.a.gosterge !== false
                        width: 4; height: 4; radius: 2
                        color: Tema.koyu ? "#E6FFFFFF" : "#CC000000"
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.bottom; anchors.topMargin: 2
                    }
                    // İpucu (ad balonu): metne göre genişler; Dock penceresinden / ekranın ~%40'ından taşmaz, aşan ad
                    // "…" ile kısalır (uygulama adı sondan, pencere başlığı ortadan); kenardaki simgelerde içeri kayar
                    Rectangle {
                        id: balon
                        visible: fa.containsMouse && !oge.ayrac && kabuk.panel !== "menu" && w.suruk < 0
                                 && w.onizleme.kimlik !== oge.modelData.id
                        readonly property real ogeX: satir.x + oge.x
                        x: Math.max(8 - ogeX, Math.min(w.width - width - 8 - ogeX, (oge.width - width) / 2))
                        y: parent.height - simge.height - height - 12
                        width: Math.min(ipucu.implicitWidth + 24, w.width - 16, Math.max(220, Screen.width * 0.4))
                        height: Math.max(26, ipucu.implicitHeight + 10); radius: 7
                        color: Tema.koyu ? "#E62C2C2E" : "#F2F6F6F8"; border.color: Tema.koyu ? "#40FFFFFF" : "#22000000"
                        Text { id: ipucu; anchors.centerIn: parent; width: Math.min(implicitWidth, balon.width - 24)
                               elide: oge.kucukPencere ? Text.ElideMiddle : Text.ElideRight
                               text: w.ogeAdi(oge.modelData); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                    }
                    // Rozet (okunmamış sayısı) — macOS kırmızı yuvarlak, sağ üstte
                    Rectangle {
                        visible: !!oge.rozet && oge.rozet.sayi > 0
                        x: simge.x + simge.width - width * 0.75; y: parent.height - simge.height - oge.ziplama - 4
                        width: Math.max(height, rozetY.implicitWidth + 10); height: Math.round(w.boyut * 0.36)
                        radius: height / 2; color: "#FF3B30"
                        border.width: 1; border.color: "#33000000"
                        Text { id: rozetY; anchors.centerIn: parent; text: oge.rozet ? (oge.rozet.sayi > 99 ? "99+" : String(oge.rozet.sayi)) : ""
                               color: "white"; font.family: Tema.yazi; font.pixelSize: Math.round(parent.height * 0.62); font.weight: Font.DemiBold
                               font.features: { "tnum": 1 } }
                    }
                    // İlerleme çubuğu (indirme, aktarım…)
                    Rectangle {
                        visible: !!oge.rozet && oge.rozet.ilerleme >= 0
                        anchors.horizontalCenter: simge.horizontalCenter
                        y: parent.height - oge.ziplama - height - 4
                        width: simge.width * 0.78; height: Math.max(5, Math.round(w.boyut * 0.11)); radius: height / 2
                        color: "#B3000000"; border.width: 1; border.color: "#59FFFFFF"
                        Rectangle { x: 1; y: 1; height: parent.height - 2; radius: height / 2; color: "white"
                                    width: Math.max(height, (parent.width - 2) * (oge.rozet ? oge.rozet.ilerleme : 0))
                                    Behavior on width { NumberAnimation { duration: Tema.sure(200) } } }
                    }
                    SequentialAnimation {
                        id: zipla
                        loops: Animation.Infinite
                        running: oge.aciliyor
                        alwaysRunToEnd: true
                        NumberAnimation { target: oge; property: "ziplama"; to: w.boyut * 0.45; duration: 260; easing.type: Easing.OutQuad }
                        NumberAnimation { target: oge; property: "ziplama"; to: 0; duration: 260; easing.type: Easing.InQuad }
                    }
                    // Dikkat sıçraması: daha yüksek, üç kez, sonra 2 sn ara (uygulama öne gelene kadar)
                    SequentialAnimation {
                        id: dikkatZipla
                        loops: Animation.Infinite
                        alwaysRunToEnd: true
                        SequentialAnimation {
                            loops: 3
                            NumberAnimation { target: oge; property: "ziplama"; to: w.boyut * 0.6; duration: 230; easing.type: Easing.OutQuad }
                            NumberAnimation { target: oge; property: "ziplama"; to: 0; duration: 230; easing.type: Easing.InQuad }
                        }
                        PauseAnimation { duration: 2000 }
                        ScriptAction { script: if (!oge.dikkat) dikkatZipla.stop() }
                    }
                    MouseArea {
                        id: fa
                        anchors.fill: parent
                        anchors.topMargin: -(simge.height - parent.height)
                        enabled: !oge.ayrac
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        // Dokunmatik: basılı tutunca sağ tık menüsü (Aç, pencereler, Dock'ta Tut / Kaldır, Çık…)
                        pressAndHoldInterval: 450
                        preventStealing: true
                        property real basX: 0
                        property bool suruklendi: false
                        onPressed: (m) => { w.dokunuldu(); basX = mapToItem(null, m.x, 0).x; suruklendi = false }
                        onPositionChanged: (m) => {
                            if (!(m.buttons & Qt.LeftButton)) return
                            var x = mapToItem(null, m.x, 0).x
                            if (!suruklendi) {
                                if (Math.abs(x - basX) < 12 || w.suruk >= 0 || kabuk.panel === "menu" || !w.sabitMi(oge.index)) return
                                suruklendi = true
                            }
                            w.surukle(oge.index, x)
                        }
                        onReleased: if (suruklendi) w.surukBirak()
                        onCanceled: if (suruklendi) { w.surukSifirla(); w.ogeleriYaz() }
                        onContainsMouseChanged: {
                            if (containsMouse && w.suruk < 0 && oge.pencereler.length > 0 && kabuk.panel === "")
                                w.onizleme.bekle(oge.modelData.id, (Screen.width - w.width) / 2 + w.simgeSol + w.tabanMerkez[oge.index])
                            else w.onizleme.birak()
                        }
                        onPressAndHold: (m) => { if (m.button === Qt.LeftButton && !suruklendi) w.menu(oge, false) }
                        onClicked: (m) => {
                            if (suruklendi) return
                            w.onizleme.kapat()
                            var id = oge.modelData.id
                            if (m.button === Qt.RightButton) { w.menu(oge, (m.modifiers & Qt.AltModifier) !== 0); return }
                            kabuk.kapat()
                            kabuk.ekranSec(w.ekranAd)
                            if (oge.kucukPencere) { Sistem.pencereIslem(oge.modelData.pencere.id, "etkin"); return }
                            if (id === "launchpad") { kabuk.ac("launchpad", undefined, w.ekranAd); return }
                            if (id === "cop") { Sistem.calistir(["angora-dosyalar", "cop:///"]); return }
                            if (id === "indirilenler") { var q = oge.mapToItem(null, oge.width / 2, 0); kabuk.ac("yigin", (Screen.width - w.width) / 2 + q.x, w.ekranAd); return }
                            if (m.button === Qt.MiddleButton || !oge.calisiyor) {
                                if (!oge.calisiyor && kabuk.a.zipla !== false && kabuk.a.hareket_azalt !== true) oge.aciliyor = true
                                Sistem.baslat(id)
                            } else Sistem.uygulamaOneGetir(id, true)
                        }
                    }
                    DropArea {
                        anchors.fill: parent
                        enabled: !oge.ayrac && !oge.kucukPencere && oge.modelData.id !== "launchpad"
                        onEntered: (d) => d.accept(oge.modelData.id === "cop" || oge.modelData.id === "indirilenler" ? Qt.MoveAction : Qt.CopyAction)
                        onDropped: (d) => {
                            if (!d.hasUrls) return
                            if (oge.modelData.id === "cop") Dosya.copeTasi(d.urls)
                            else if (oge.modelData.id === "indirilenler") Dosya.tasi(d.urls, Dosya.ev("İndirilenler"), false)
                            else for (var i = 0; i < d.urls.length; i++) Dosya.uygulamaylaAc(oge.modelData.id, d.urls[i])
                            d.acceptProposedAction()
                        }
                    }
                }
            }
        }
    }

    // alt: menü Alt (macOS Option) basılıyken açıldı → "Çık" yerine "Çıkmaya Zorla"
    function menu(oge, alt) {
        var u = oge.modelData
        var sabit = kabuk.dockListe.slice()
        var sabitMi = sabit.indexOf(u.id) >= 0
        var p = oge.mapToItem(null, oge.width / 2, 0)
        // Menü simgenin tam üstüne ortalanır; genişliğini menü kendisi ölçer, ekran kenarında içeri kayar
        var ortaX = (Screen.width - w.width) / 2 + p.x
        var altY = Screen.height - w.height + p.y - Math.max(0, w.boyut * oge.olcek - oge.height) - 10
        var ekranX = ortaX - 110, ekranY = altY
        var l = []
        if (u.id === "indirilenler") {
            l = [{ yazi: "İndirilenler'i Aç", eylem: function () { Sistem.calistir(["angora-dosyalar", Dosya.ev("İndirilenler")]) } },
                 { ayrac: true },
                 { yazi: "Dock'ta Gösterme", eylem: function () { Sistem.ayarla("dock_indirilenler", false) } }]
        } else if (u.id === "cop") {
            l = [{ yazi: "Aç", eylem: function () { Sistem.calistir(["angora-dosyalar", "cop:///"]) } },
                 { ayrac: true },
                 { yazi: "Çöp Sepetini Boşalt", tehlike: true, devre: w.copBos, eylem: function () { Dosya.copuBosalt() } }]
        } else if (u.id === "launchpad") {
            l = [{ yazi: "Uygulamalar'ı Aç", eylem: function () { kabuk.ac("launchpad", undefined, w.ekranAd) } },
                 { yazi: "Dock Ayarları…", eylem: function () { Sistem.ayarlariAc("dock") } }]
        } else if (oge.kucukPencere) {
            // Küçültülmüş pencere: geri aç ya da kapat
            var kp = u.pencere
            l = [{ yazi: kp.ad || u.ad, uygSimge: u.simge, devre: true },
                 { ayrac: true },
                 { yazi: "Göster", eylem: function () { Sistem.pencereIslem(kp.id, "etkin") } },
                 { yazi: "Pencereyi Kapat", eylem: function () { Sistem.pencereIslem(kp.id, "kapat") } }]
        } else {
            // macOS Dock menüsü: açık pencereler (✓ öndeki, ◆ küçültülmüş), Yeni Pencere, Seçenekler ▸, Gizle, Çık
            var pen = Sistem.uygulamaPencereleri(u.id)
            var acik = pen.length > 0
            for (var i = 0; i < pen.length; i++) (function (x) {
                l.push({ yazi: (x.kucuk ? "◆ " : "") + (x.ad || u.ad), tik: x.etkin, eylem: function () { Sistem.pencereEtkinlestir(x.id) } })
            })(pen[i])
            if (acik) l.push({ ayrac: true })
            if (!acik) l.push({ yazi: "Aç", eylem: function () { Sistem.baslat(u.id) } })
            else if (Sistem.yeniPencereVar(u.id)) l.push({ yazi: "Yeni Pencere", eylem: function () { Sistem.yeniPencere(u.id) } })
            if (!u.gecici) {
                var giris = Sistem.giristeAcik(u.id)
                var secenek = []
                if (acik || !sabitMi)
                    secenek.push({ yazi: "Dock'ta Tut", tik: sabitMi, eylem: function () {
                        if (sabitMi) sabit.splice(sabit.indexOf(u.id), 1); else sabit.push(u.id)
                        Sistem.ayarla(kabuk.dockAnahtar, sabit) } })
                else
                    secenek.push({ yazi: "Dock'tan Kaldır", eylem: function () { sabit.splice(sabit.indexOf(u.id), 1); Sistem.ayarla(kabuk.dockAnahtar, sabit) } })
                secenek.push({ yazi: "Girişte Aç", tik: giris, eylem: function () { Sistem.giristeAc(u.id, !giris) } })
                if (u.yol) secenek.push({ yazi: "Dosyalar'da Göster", eylem: function () { Sistem.calistir(["angora-dosyalar", u.yol.substring(0, u.yol.lastIndexOf("/"))]) } })
                l.push({ yazi: "Seçenekler", alt: secenek })
            }
            if (acik) {
                l.push({ ayrac: true })
                l.push({ yazi: "Gizle", kisayol: "Meta+H", eylem: function () { Sistem.uygulamaGizle(u.id) } })
                // Alt basılıyken ya da uygulama yanıt vermiyorken "Çık" yerine "Çıkmaya Zorla"
                if (alt || Sistem.yanitVermiyor(u.id))
                    l.push({ yazi: "Çıkmaya Zorla", tehlike: true, eylem: function () { Sistem.uygulamaZorlaKapat(u.id) } })
                else
                    l.push({ yazi: "Çık", kisayol: "Meta+Q", eylem: function () { Sistem.uygulamaKapat(u.id) } })
            }
        }
        kabuk.menuGoster(ekranX, ekranY - l.length * 26, l, w.ekranAd, { ortaX: ortaX, altY: altY })
        kabuk.menuDock = true
    }
}
