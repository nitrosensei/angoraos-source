import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Kilit ekranı: büyük saat ve tarih, şarj durumu, son bildirimler. Yukarı kaydırınca (parmağı izleyerek) açılır.
// Açılışta ve güç düğmesiyle ekran kapatılınca görünür. Ekran ışığı kapalıyken dokunuşlar yok sayılır
// (cepte/çantada yanlışlıkla açılmasın); güç düğmesi ekranı yeniden aydınlatır.
// Kilit kodu (Ayarlar > Hesap ya da ilk açılış): varsa kaydırınca iPadOS tuş takımı çıkar; kod yoksa kaydırınca açılır.
Window {
    id: w
    color: "transparent"
    title: "Angora Kilit"
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityExclusive
    LS.Window.scope: "angora-kilit"

    // Yukarı kayma (piksel): parmağı izler, bırakınca parmağın hızıyla yayla açılır ya da yerine oturur
    readonly property real kay: kayYay.deger
    Yay {
        id: kayYay; tur: "varsayilan"; esik: 0.5
        // Kilit açılışı: sahne ekranın üstüne çıkınca yayın kuyruğu beklenmez
        onDegerChanged: if (w.aciliyor && !w.kodSayfasi && deger >= w.height * 0.98) w.acBitti()
        onBitti: if (w.aciliyor && !w.kodSayfasi) w.acBitti()
    }
    function acBitti() { kayYay.koy(0); aciliyor = false }
    property bool aciliyor: false

    // ── Açılış girişi (iOS gibi): ilk kare, Plymouth'un son karesi ve mobil-ici'nin açılış perdesiyle piksel piksel
    // aynıdır (siyah zemin, aynı yer ve boyda logo). Kilit ekranı bu kapağın altında tam çizilir (dokular ve
    // gölgelendiriciler ilk karede hazırlanır), duvar kâğıdı yüklenince logo büyüyerek söner, kilit ekranı hafif bir
    // yakınlaşmayla belirir (~0,5 sn, yalnız saydamlık/ölçek). Bitince öbür yüzeyler kurulur (MobilKabuk.yuzeyleriKur).
    property bool giris: typeof Mobil !== "undefined" && Mobil.acilis === true && kabuk.kilitli
    property real girisIl: giris ? 0 : 1        // 0: logo kapağı, 1: kilit ekranı
    property bool _ilkKare: false
    onFrameSwapped: if (giris && !_ilkKare) _ilkKare = true
    readonly property bool girisHazir: giris && _ilkKare && (kilitDuvar.hazir || girisSinir.tetiklendi)
    onGirisHazirChanged: if (girisHazir && !girisAnim.running) girisAnim.start()
    Timer { id: girisSinir; property bool tetiklendi: false; running: w._ilkKare; interval: 1500; onTriggered: tetiklendi = true }
    SequentialAnimation {
        id: girisAnim
        PauseAnimation { duration: 60 }
        ParallelAnimation {
            NumberAnimation { target: girisLogo; property: "opacity"; to: 0; duration: Tema.sure(320); easing.type: Easing.InQuad }
            NumberAnimation { target: girisLogo; property: "scale"; to: 1.12; duration: Tema.sure(520); easing.type: Easing.OutCubic }
            NumberAnimation { target: w; property: "girisIl"; to: 1; duration: Tema.sure(520); easing.type: Easing.OutCubic }
        }
        ScriptAction { script: { w.giris = false; kabuk.yuzeyleriKur() } }
    }
    visible: kabuk.kilitli || aciliyor
    onVisibleChanged: if (visible) { kayYay.koy(0); opacity = 1; kodSayfasi = false; tuslar.temizle(); yuzOnay = false; yuzSonuc = ""; yuzBasla() }
                      else yuzDur()
    property bool kodSayfasi: false
    // Ekran kapanınca kod sayfası kapanır (yeniden kaydırmak gerekir)
    Connections { target: Mobil; function onEkranKapaliChanged() {
        if (Mobil.ekranKapali) { w.kodSayfasi = false; kayYay.koy(0); tuslar.temizle(); w.yuzOnay = false; w.yuzDur() }
        else w.yuzBasla() } }

    // ── Yüz Tanıma (Ayarlar → Hesap → Yüz Tanıma): ekran açılınca ön kamera ~6 sn yüze bakar. Tanırsa kilit simgesi
    // açılır ve kaydırınca kod sorulmaz; kod sayfası açıksa kilit hemen açılır. Tanımazsa kod her zaman geçerlidir.
    // Ayarlar → Yüz Tanıma → "Kilidi Aç" kapalıysa kilit ekranında yüz taranmaz (eski Yuz nesnesinde özellik yok: açık sayılır)
    readonly property bool yuzVar: typeof Yuz !== "undefined" && Yuz.destekleniyor && Yuz.kayitli && Yuz.kilitIcin !== false && Mobil.kodVar
    property bool yuzOnay: false
    property string yuzSonuc: ""               // "" | "tanimadi"
    readonly property bool yuzBakiyor: typeof Yuz !== "undefined" && Yuz.calisiyor === "dogrula"
    function yuzBasla() {
        if (typeof Yuz === "undefined" || !kabuk.kilitli || Mobil.ekranKapali || yuzOnay) return
        Yuz.yenile()
        if (!yuzVar) return
        yuzSonuc = ""
        Yuz.dogrula(6, kabuk.yatay)
    }
    function yuzDur() { if (typeof Yuz !== "undefined" && Yuz.calisiyor === "dogrula") Yuz.durdur() }
    Component.onCompleted: yuzBasla()
    Connections {
        target: typeof Yuz !== "undefined" ? Yuz : null
        function onSonuc(is_, ok, ileti) {
            if (is_ !== "dogrula" || !kabuk.kilitli) return
            if (ok) {
                w.yuzOnay = true; w.yuzSonuc = ""
                Mobil.titret(10)
                // Açılıştan beri kod girilmediyse (parolaların anahtarlığı kilitli) yüz yetmez: kod bir kez sorulur
                if (w.kodSayfasi && !Mobil.kodGerekli) { w.kodSayfasi = false; w.aciliyor = true; kabuk.kilitli = false; acSon.restart() }
            } else w.yuzSonuc = "tanimadi"
        }
    }
    function kodSor(hiz) {
        kodSayfasi = true
        tuslar.temizle(); tuslar.forceActiveFocus()
        kayYay.tur = "hizli"; kayYay.git(w.height, hiz)
    }
    function kodVazgec() { kodSayfasi = false; kayYay.tur = "varsayilan"; kayYay.git(0) }

    property date simdi: new Date()
    Timer { interval: 1000; running: w.visible; repeat: true; triggeredOnStart: true; onTriggered: w.simdi = new Date() }

    // hiz: parmağın bırakıştaki hızı (px/sn, yukarı +); yay bu hızla devam eder
    function ac(hiz) {
        if (aciliyor) return
        if (Mobil.kodVar && !kodSayfasi && (!yuzOnay || Mobil.kodGerekli)) { kodSor(hiz); return }
        aciliyor = true
        kabuk.kilitli = false
        kayYay.tur = "hizli"; kayYay.git(w.height, hiz)
    }
    function geri(hiz) { kayYay.tur = "varsayilan"; kayYay.git(0, hiz) }

    // Kod sayfası: buzlu duvar kâğıdı üstünde tuş takımı (sahne yukarı kayınca ortaya çıkar)
    Item {
        anchors.fill: parent
        visible: w.kodSayfasi || (Mobil.kodVar && w.kay > 0)
        BuzluCam { anchors.fill: parent; radius: 0; kenar: false; renk: "#80101012" }
        KodTuslari {
            id: tuslar
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(kabuk.ustYukseklik + 8, (parent.height - height) / 2 - 10)
            uzunluk: Mobil.kodUzunluk
            // Sahne yukarı kayarken tuş takımı hafif büyükten yerine oturarak belirir
            readonly property real gorunum: Math.max(0, Math.min(1, w.kay / w.height))
            opacity: Math.min(1, gorunum * 1.6)
            scale: Hareket.azalt ? 1 : 1.06 - 0.06 * gorunum
            kilitli: kalan > 0
            property int kalan: 0
            altBaslik: kalan > 0 ? (kalan >= 60 ? Math.ceil(kalan / 60) + " dakika sonra yeniden deneyin" : kalan + " saniye sonra yeniden deneyin")
                       : w.yuzOnay && Mobil.kodGerekli ? "Parolalarınız için kodunuzu bir kez girin"
                       : w.yuzBakiyor ? "Yüzünüze bakılıyor…" : w.yuzSonuc === "tanimadi" ? "Yüz tanınmadı" : ""
            Timer { interval: 1000; repeat: true; running: tuslar.kalan > 0; onTriggered: tuslar.kalan = Mobil.kodBekleme }
            onGirildi: (k) => Mobil.kodDogrula(k)
            onVazgec: w.kodVazgec()
            Connections {
                target: Mobil
                function onKodSonucu(ok, bekle) {
                    if (!w.kodSayfasi) return
                    tuslar.kalan = bekle
                    if (ok) { w.kodSayfasi = false; w.aciliyor = true; kabuk.kilitli = false; acSon.restart() }
                    else tuslar.yanlis()
                }
            }
        }
        // Acil durum gibi ölü bağlantılar yok; yalnız Vazgeç (tuş takımında)
        // Yüz Tanıma'yı yeniden dene (iPadOS'taki "Face ID" düğmesi): yalnız yüz kayıtlıysa
        Rectangle {
            visible: w.yuzVar && !w.yuzBakiyor && !w.yuzOnay
            anchors.right: parent.right; anchors.rightMargin: 20
            y: kabuk.ustYukseklik + 14
            width: yuzYazi.implicitWidth + 50; height: 38; radius: 19
            color: yuzMa.pressed ? "#59FFFFFF" : "#33FFFFFF"
            Simge { x: 14; anchors.verticalCenter: parent.verticalCenter; kod: 0xF0C7B; boyut: 18; color: "white" }
            Text { id: yuzYazi; x: 38; anchors.verticalCenter: parent.verticalCenter; text: "Yüz Tanıma"
                   color: "white"; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
            MouseArea { id: yuzMa; anchors.fill: parent; anchors.margins: -6; onClicked: w.yuzBasla() }
        }
    }
    NumberAnimation { id: acSon; target: w; property: "opacity"; to: 0; duration: Tema.sure(220)
                      onFinished: { w.aciliyor = false; kayYay.koy(0); w.opacity = 1 } }

    Item {
        id: sahne
        width: w.width; height: w.height
        y: -w.kay
        scale: 1.04 - 0.04 * w.girisIl
        DuvarResmi { id: kilitDuvar; anchors.fill: parent }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "#66000000" }
                GradientStop { position: 0.45; color: "#14000000" }
                GradientStop { position: 1; color: "#59000000" }
            }
        }
        // Üst: kilit simgesi ve pil
        Item {
            width: parent.width; height: kabuk.ustYukseklik + 8
            // Kilit simgesi: yüze bakarken yüz simgesi (nabız gibi), tanıyınca açık kilit, tanımazsa sallanır
            Simge {
                id: kilitSimge
                anchors.horizontalCenter: parent.horizontalCenter; y: 10; boyut: 18; color: "white"
                kod: w.yuzOnay ? 0xF0FC6 : w.yuzBakiyor ? 0xF0C7B : Tema.i.kilit
                property real salla: 0
                transform: Translate { x: kilitSimge.salla }
                SequentialAnimation on opacity {
                    running: w.yuzBakiyor && !Tema.azHareket; loops: Animation.Infinite
                    onRunningChanged: if (!running) kilitSimge.opacity = 1
                    NumberAnimation { to: 0.35; duration: 600; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 600; easing.type: Easing.InOutSine }
                }
                SequentialAnimation {
                    id: kilitSalla
                    NumberAnimation { target: kilitSimge; property: "salla"; to: 7; duration: 50 }
                    NumberAnimation { target: kilitSimge; property: "salla"; to: -6; duration: 70 }
                    NumberAnimation { target: kilitSimge; property: "salla"; to: 4; duration: 60 }
                    NumberAnimation { target: kilitSimge; property: "salla"; to: 0; duration: 60 }
                }
                Connections { target: w; function onYuzSonucChanged() { if (w.yuzSonuc === "tanimadi") kilitSalla.restart() } }
            }
            Text { visible: Sistem.durum.pil >= 0; anchors.right: parent.right; anchors.rightMargin: 20; y: 10
                   text: "%" + Sistem.durum.pil; color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium }
        }
        Column {
            id: saatKol
            anchors.horizontalCenter: parent.horizontalCenter
            y: kabuk.genis ? parent.height * 0.1 : parent.height * 0.12
            spacing: 0
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: w.simdi.toLocaleDateString(Qt.locale("tr_TR"), "d MMMM dddd")
                   color: "white"; font.family: Tema.yazi; font.pixelSize: kabuk.genis ? 20 : 19; font.weight: Font.DemiBold
                   style: Text.Raised; styleColor: "#33000000" }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatTime(w.simdi, "HH:mm")
                   color: "white"; font.family: Tema.yazi; font.pixelSize: kabuk.genis ? 108 : 92; font.weight: Font.DemiBold
                   font.letterSpacing: -2; font.features: { "tnum": 1 }; style: Text.Raised; styleColor: "#26000000" }
            Text { visible: Sistem.durum.sarj === true && Sistem.durum.pil >= 0; anchors.horizontalCenter: parent.horizontalCenter
                   // Bilgisayar portu (çoğunlukla 0,5 A) ekran açıkken pili ancak yavaşlatır: "Şarj oluyor" denmez
                   text: Sistem.durum.pil >= 100 ? "Şarj oldu"
                         : (Mobil.usb.kablo === "bilgisayar" ? "Bilgisayardan yavaş şarj · %" : "Şarj oluyor · %") + Sistem.durum.pil
                   color: "#E6FFFFFF"; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Medium }
        }
        // Son bildirimler (en çok 3)
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: saatKol.y + saatKol.height + 22
            width: Math.min(parent.width - 32, 520)
            spacing: 8
            Repeater {
                model: kabuk.gecmis.slice(0, kabuk.genis ? 2 : 3)
                delegate: Item {
                    required property var modelData
                    width: parent.width; height: 70
                    BuzluCam { anchors.fill: parent; radius: 20; renk: Tema.koyu ? "#8C1C1C1E" : "#B3F2F2F7"
                               ekranX: (w.width - parent.width) / 2; ekranY: saatKol.y + saatKol.height + 22 }
                    UygSimge { x: 14; anchors.verticalCenter: parent.verticalCenter; boyut: 36; plaka: true; ad: (modelData.simge || "") + "|dialog-information" }
                    Column {
                        x: 62; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 76
                        Item { width: parent.width; height: 18
                            Text { text: modelData.baslik || modelData.uygulama; width: parent.width - zz.width - 8; elide: Text.ElideRight
                                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                            Text { id: zz; anchors.right: parent.right; text: kabuk.goreliZaman(modelData.zaman); color: Tema.metin2
                                   font.family: Tema.yazi; font.pixelSize: 12 } }
                        // Kilitliyken önizleme: Ayarlar → Bildirimler → "Kilitliyken"/"asla" ise gövde gizli
                        Text { visible: text !== ""; width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
                               text: kabuk.a.bildirim_onizleme === "asla" ? "" : (modelData.govde || "")
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                    }
                }
            }
        }
        // Alt: ev çizgisi ve ipucu
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - 52
            id: ipucu
            text: "Açmak için yukarı kaydırın"
            color: "#D9FFFFFF"; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Medium
            // Nabız yalnız ekran açıldıktan sonra üç kez (~8 sn) atar: sonsuz döngü kilit ekranını sürekli (~55 kare/sn)
            // yeniden çizdiriyordu (tablette ölçüldü: 44 sn'de 2435 kare); sonra durağan kalır, GPU boşta
            property real nabiz: 1
            opacity: nabiz * (1 - Math.max(0, Math.min(1, w.kay / 60)))
            SequentialAnimation on nabiz {
                running: w.visible && w.kay === 0 && !Mobil.ekranKapali && !Hareket.azalt
                loops: 3
                NumberAnimation { from: 1; to: 0.45; duration: 1300; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.45; to: 1; duration: 1300; easing.type: Easing.InOutSine }
                onRunningChanged: if (!running) ipucu.nabiz = 1
            }
        }
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 13; width: kabuk.genis ? 150 : 134; height: 5; radius: 2.5; color: "white" }
    }

    // Açılış girişi kapağı: siyah zemin + Plymouth logosu, angora-mobil.script ile aynı hesap (fiziksel piksel)
    Rectangle {
        anchors.fill: parent
        visible: w.giris
        color: "black"
        opacity: 1 - w.girisIl
    }
    Image {
        id: girisLogo
        visible: w.giris
        source: w.giris ? "file:///usr/share/plymouth/themes/angora-mobil/logo.png" : ""
        smooth: true
        readonly property real dpr: Screen.devicePixelRatio || 1
        readonly property real pg: w.width * dpr
        readonly property real py: w.height * dpr
        readonly property int lh: Math.floor(py * 0.22)
        readonly property int lw: sourceSize.height > 0 ? Math.floor(sourceSize.width * lh / sourceSize.height) : 0
        x: Math.floor((pg - lw) / 2) / dpr
        y: Math.floor(py * 0.44 - lh / 2) / dpr
        width: lw / dpr; height: lh / dpr
    }

    // Kaydırma: her yerden yukarı (iOS). Ekran kapalıyken dokunuş yok sayılır.
    MouseArea {
        anchors.fill: parent
        property real basY: 0
        property real sonY: 0
        property real sonZaman: 0
        property real hiz: 0
        onPressed: (m) => { basY = m.y; sonY = m.y; sonZaman = Date.now(); hiz = 0; if (!w.aciliyor && !w.kodSayfasi) { kayYay.dur(); basY = m.y + w.kay } }
        onPositionChanged: (m) => {
            if (Mobil.ekranKapali || w.aciliyor || w.kodSayfasi) return
            var t = Date.now()
            if (t > sonZaman) hiz = 0.6 * hiz + 0.4 * (sonY - m.y) / (t - sonZaman)
            sonY = m.y; sonZaman = t
            // Aşağı çekiş lastik bant gibi direnir
            var d = basY - m.y
            kayYay.koy(d >= 0 ? d : -Hareket.lastik(-d, 60))
        }
        enabled: !w.kodSayfasi
        onReleased: {
            if (Mobil.ekranKapali || w.aciliyor) return
            var v = Date.now() - sonZaman > 90 ? 0 : hiz * 1000
            if ((w.kay > w.height * 0.22 && v > -300) || (v > 600 && w.kay > 30)) w.ac(v)
            else w.geri(v)
        }
        onCanceled: if (!w.aciliyor && !w.kodSayfasi) w.geri(0)
    }
    Item { anchors.fill: parent; focus: !w.kodSayfasi; Keys.onPressed: (e) => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) w.ac() } }
}
