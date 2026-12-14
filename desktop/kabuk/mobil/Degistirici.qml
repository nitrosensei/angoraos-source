import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Uygulama değiştirici ve alt kenar hareketinin görsel karşılığı.
//  - Uygulamadayken ev çubuğundan yukarı sürüklenince: öndeki uygulama kart olarak parmağı izleyip küçülür.
//    Bırakınca ana ekrana küçülerek gider ya da (kısa sürüklemede) yerine büyüyüp geri döner.
//  - Değiştirici: açık uygulamalar yan yana kartlar; dokun → öne gelir, yukarı at → kapanır, boşluğa dokun → ana ekran.
// Kart görüntüsü, ev çubuğuna dokunulduğu an alınan ekran görüntüsüdür (Mobil.kartYakala); yoksa uygulama simgesi.
Window {
    id: w
    color: "transparent"
    title: "Angora Uygulama Değiştirici"
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-degistirici"
    // Sürükleme sırasında bu yüzey parmağın altında açılır: dokunuşu almamalı (yoksa ev çubuğu bırakışı kaçırır ve
    // görünmez katman ekranı kilitlerdi). Yalnız değiştirici açıkken dokunulur.
    flags: kabuk.degistirici ? Qt.FramelessWindowHint : (Qt.FramelessWindowHint | Qt.WindowTransparentForInput)

    readonly property bool surukleme: kabuk.evSurukleniyor && kabuk.uygulamada && !kabuk.degistirici
    readonly property bool aktif: kabuk.degistirici || surukleme
    // Zemin (buzlu duvar kâğıdı) ve kart listesi taşmasız yayla gelir/gider
    readonly property real g: gYay.deger
    // Ana ekrana dönülürken buzlu zemin hızla kalkar (ana ekran zaten altta): kart uçarken tam ekran katman sayısı azalır
    Yay { id: gYay; tur: kabuk.evde && !kabuk.degistirici ? "sert" : "hizli" }
    onAktifChanged: gYay.git(aktif ? 1 : 0)
    visible: aktif || g > 0.01 || ucuyor || sonmeAnim.running

    property int kartSurum: 0
    Connections { target: Mobil; function onKartHazir() { w.kartSurum++ } }
    function anahtar(p) { var u = kabuk.pencereUygulamasi(p); return u ? u.id : (p ? p.uygulama : "") }
    function kartResmi(p) { return w.kartSurum >= 0 && p ? Mobil.kart(anahtar(p)) : "" }

    BuzluCam { anchors.fill: parent; radius: 0; kenar: false; opacity: Math.min(1, w.g); renk: Tema.koyu ? "#A6111113" : "#80D1D1D6" }
    MouseArea { anchors.fill: parent; enabled: kabuk.degistirici; onClicked: kabuk.eveDon() }

    // ── Ev hareketi kartı (iOS): parmağı izler, bırakınca parmağın hızıyla yayla gider ──────────────
    //  - ana ekrana: kart uygulamanın simgesine küçülüp girer (simge görünmüyorsa ortada simgeye dönüşüp söner)
    //  - kısa/aşağı bırakış: kart yayla yeniden tam ekran olur (uygulamaya dönülür)
    // Hız, ev çubuğunun bildirdiği kayma (kabuk.evSurukle) örneklerinden burada hesaplanır (px/sn, yukarı +).
    readonly property real kartP: kartYay.deger         // 0 = tam ekran uygulama, 1 = küçük kart
    property bool kartDonuyor: false
    Yay { id: kartYay; tur: "varsayilan"; onBitti: if (w.kartDonuyor) { w.kartDonuyor = false; w.surukPencere = null } }
    property var surukPencere: null
    property rect ucusBas: Qt.rect(0, 0, 0, 0)
    property rect ucusHedef: Qt.rect(0, 0, 0, 0)
    readonly property real ucus: ucusYay.deger
    property bool ucuyor: false
    property bool ucusTam: false                        // değiştiriciden seçilen kart tam ekrana büyüyor (simgeye değil)
    property real tamSaydam: 1
    Yay {
        id: ucusYay
        tur: w.ucusTam ? "hizli" : "varsayilan"
        // Kart hedefe vardı (simgeye girip söndü ya da tam ekranı doldurdu): yayın kuyruğu beklenmez
        onDegerChanged: if (w.ucuyor && deger >= 0.995) w.ucusBitti()
        onBitti: if (w.ucuyor) w.ucusBitti()
    }
    function ucusBitti() {
        if (ucusTam) { if (!tamSonme.running) tamSonme.restart(); return }
        ucusYay.dur(); ucuyor = false; surukPencere = null
    }
    SequentialAnimation {
        id: tamSonme
        NumberAnimation { target: w; property: "tamSaydam"; to: 0; duration: Hareket.sure(150) }
        ScriptAction { script: { ucusYay.dur(); w.ucuyor = false; w.ucusTam = false; w.surukPencere = null; w.tamSaydam = 1 } }
    }
    // Hareketi Azalt: kart yerinde söner
    property real sonme: 1
    SequentialAnimation {
        id: sonmeAnim
        NumberAnimation { target: w; property: "sonme"; to: 0; duration: Hareket.sure(180) }
        ScriptAction { script: { w.surukPencere = null; w.sonme = 1 } }
    }

    property real _vy: 0
    property real _sonY: 0
    property real _sonT: 0
    Connections {
        target: kabuk
        function onEvSurukleChanged() {
            if (!w.surukleme) return
            var t = Date.now(), d = kabuk.evSurukle
            if (t > w._sonT && w._sonT > 0) w._vy = 0.55 * w._vy + 0.45 * (d - w._sonY) * 1000 / (t - w._sonT)
            w._sonY = d; w._sonT = t
            // 1'in ötesi lastik bant: kart küçülmeyi giderek bırakır
            var p = d / (w.height * 0.55)
            kartYay.koy(p <= 1 ? p : 1 + Hareket.lastik(p - 1, 0.25))
        }
    }
    onSuruklemeChanged: {
        if (surukleme) {
            sonmeAnim.stop(); tamSonme.stop(); ucusYay.dur(); ucuyor = false; ucusTam = false; tamSaydam = 1; sonme = 1
            kartDonuyor = false
            surukPencere = kabuk.onPencere; kartYay.koy(0); _vy = 0; _sonY = 0; _sonT = 0
            return
        }
        if (kabuk.degistirici) { surukPencere = null; return }      // değiştirici açıldı: kart yerini listeye bırakır
        if (!surukPencere) return
        // Parmak bırakmadan önce durduysa hız sıfırdır
        var v = Date.now() - _sonT > 90 ? 0 : _vy
        if (kabuk.evde) {
            if (Hareket.azalt) { sonmeAnim.restart(); return }
            var h = kabuk.anaEkran ? kabuk.anaEkran.simgeYeri(anahtar(surukPencere)) : Qt.rect(0, 0, 0, 0)
            if (h.width <= 0) h = Qt.rect(w.width / 2 - 32, w.height / 2 - 32, 64, 64)
            ucusBas = Qt.rect(surukKart.x, surukKart.y, surukKart.width, surukKart.height)
            ucusHedef = h; ucusTam = false; ucuyor = true
            // Parmağın hızı uçuşa aktarılır (birim/sn): kalan yola oranla
            var yol = Math.max(80, ucusBas.y + ucusBas.height / 2 - (h.y + h.height / 2))
            ucusYay.koy(0); ucusYay.git(1, Math.max(0, Math.min(6, v / yol)))
        } else {
            // Uygulamaya geri: yay, parmağın aşağı hızını da taşır
            kartDonuyor = true
            kartYay.git(0, -v / (w.height * 0.55))
        }
    }
    Kart {
        id: surukKart
        visible: w.surukPencere !== null && (!kabuk.degistirici || w.ucusTam)
        z: 2
        pencere: w.surukPencere
        readonly property real olcek: 1 - 0.5 * Math.max(0, Math.min(1, w.kartP))
        readonly property real u: w.ucus
        readonly property real ofs: 0.5 * Hareket.lastik(kabuk.evSurukle, w.height * 0.9, 0.9)
        width: w.ucuyor ? w.ucusBas.width + (w.ucusHedef.width - w.ucusBas.width) * u : w.width * olcek
        height: w.ucuyor ? w.ucusBas.height + (w.ucusHedef.height - w.ucusBas.height) * u : w.height * olcek
        x: w.ucuyor ? w.ucusBas.x + (w.ucusHedef.x - w.ucusBas.x) * u : (w.width - width) / 2 + (w.surukleme ? kabuk.evYatay * 0.85 : 0)
        y: w.ucuyor ? w.ucusBas.y + (w.ucusHedef.y - w.ucusBas.y) * u
                    : (w.height - height) / 2 - (w.surukleme ? ofs : Math.max(0, w.kartP) * w.height * 0.12)
        yaricap: w.ucusTam ? 22 * (1 - Math.min(1, u))
                 : w.ucuyor ? 26 + (w.ucusHedef.width * 0.225 - 26) * Math.min(1, u) : 8 + 18 * Math.max(0, Math.min(1, w.kartP * 2))
        opacity: (w.ucusTam ? w.tamSaydam : w.ucuyor ? 1 - Math.max(0, Math.min(1, (u - 0.8) * 5)) : 1) * w.sonme
        simgeOrani: w.ucuyor && !w.ucusTam ? Math.min(1, u) : 0
    }

    // ── Değiştirici ──────────────────────────────────────────
    // Karta dokununca kart yayla tam ekrana büyür, pencere altında öne gelir, kart söner (iOS)
    function karttanAc(kart, pencere) {
        var p = kart.mapToItem(null, 0, 0), s = kartlar.scale
        if (!Hareket.azalt) {
            ucusBas = Qt.rect(p.x, p.y, kart.width * s, kart.height * s)
            ucusHedef = Qt.rect(0, kabuk.ustYukseklik, w.width, w.height - kabuk.ustYukseklik - kabuk.altYukseklik)
            surukPencere = pencere; ucusTam = true; tamSaydam = 1; ucuyor = true
            ucusYay.koy(0); ucusYay.git(1, 0)
        }
        kabuk.pencereAc(pencere)
    }
    readonly property real kartOlcek: kabuk.genis ? 0.56 : 0.66
    ListView {
        id: kartlar
        visible: kabuk.degistirici
        anchors.fill: parent
        orientation: ListView.Horizontal
        spacing: kabuk.genis ? 34 : 22
        leftMargin: (w.width - w.width * w.kartOlcek) / 2
        rightMargin: leftMargin
        model: kabuk.degistirici ? kabuk.pencereler : []
        boundsBehavior: Flickable.DragOverBounds
        flickDeceleration: 2600
        opacity: Math.min(1, w.g)
        scale: Hareket.azalt ? 1 : 0.92 + 0.08 * w.g
        onVisibleChanged: if (visible) positionViewAtBeginning()
        // Kartların dışındaki boşluğa dokunma ana ekrana döner (liste dokunuşu yuttuğu için alttaki alan almıyordu)
        TapHandler { onTapped: kabuk.eveDon() }
        delegate: Item {
            id: oge
            required property var modelData
            required property int index
            width: w.width * w.kartOlcek; height: w.height
            readonly property var u: kabuk.pencereUygulamasi(modelData)
            // Yukarı atış (kapatma): parmağı izler, bırakınca hızıyla ya ekrandan çıkar ya da yayla yerine döner
            readonly property real atis: atisYay.deger
            property bool kapaniyor: false
            Yay {
                id: atisYay; tur: "hizli"; esik: 0.5
                onDegerChanged: if (oge.kapaniyor && deger < -w.height * 0.9) { oge.kapaniyor = false; atisYay.dur(); Mobil.kapat(oge.modelData.id) }
            }
            Row {
                x: 4; y: kart.y - 40; spacing: 10
                opacity: kart.opacity
                UygSimge { boyut: 30; plaka: true; ad: oge.u ? oge.u.simge : ""; anchors.verticalCenter: parent.verticalCenter }
                Text { text: oge.u ? oge.u.ad : (oge.modelData.baslik || oge.modelData.uygulama); color: "white"
                       font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter
                       style: Text.Raised; styleColor: "#40000000" }
            }
            Kart {
                id: kart
                pencere: oge.modelData
                width: parent.width; height: w.height * w.kartOlcek
                y: (w.height - height) / 2 + 12 + oge.atis
                opacity: 1 - Math.max(0, Math.min(1, -oge.atis / (w.height * 0.6)))
                yaricap: 22
                scale: kfa.pressed && Math.abs(oge.atis) < 6 ? 0.97 : 1
                Behavior on scale { Gecis { tur: "kisa" } }
            }
            MouseArea {
                id: kfa
                anchors.fill: kart
                anchors.topMargin: -oge.atis
                property real basY: 0
                property bool dikey: false
                property real vy: 0
                property real sonY: 0
                property real sonT: 0
                preventStealing: dikey
                onPressed: (m) => { basY = m.y; dikey = false; vy = 0; sonY = m.y; sonT = Date.now() }
                onPositionChanged: (m) => {
                    var dy = m.y - basY, t = Date.now()
                    if (t > sonT) vy = 0.55 * vy + 0.45 * (m.y - sonY) * 1000 / (t - sonT)
                    sonY = m.y; sonT = t
                    if (!dikey && dy < -14) dikey = true
                    // Aşağı çekiş lastik bant gibi direnir
                    if (dikey) atisYay.koy(dy < 0 ? dy : Hareket.lastik(dy, 80))
                }
                onReleased: {
                    var v = Date.now() - sonT > 90 ? 0 : vy
                    if (dikey && (oge.atis < -w.height * 0.18 || v < -900)) {
                        oge.kapaniyor = true; kabuk.titret(8)
                        atisYay.git(-w.height * 1.2, Math.min(v, -1500)); return
                    }
                    if (!dikey) { w.karttanAc(kart, oge.modelData); return }
                    atisYay.git(0, v)
                }
                onCanceled: atisYay.git(0)
            }
        }
    }

    component Kart: Item {
        id: k
        property var pencere: null
        property real yaricap: 20
        property real simgeOrani: 0              // simgeye küçülürken görüntü yerini uygulama simgesine bırakır
        readonly property string resim: w.kartResmi(pencere)
        readonly property var u: kabuk.pencereUygulamasi(pencere)
        Rectangle {
            anchors.fill: parent; radius: k.yaricap; color: Tema.zemin
            border.width: 1; border.color: Tema.koyu ? "#26FFFFFF" : "#1A000000"
            UygSimge { anchors.centerIn: parent; visible: g.status !== Image.Ready; boyut: 96; width: Math.min(96, parent.width * 0.22); height: width; plaka: true
                       ad: k.u ? k.u.simge : "" }
        }
        Image {
            id: g
            anchors.fill: parent
            source: k.resim
            fillMode: Image.PreserveAspectCrop
            asynchronous: true; cache: false; smooth: true
            visible: status === Image.Ready
            opacity: 1 - Math.min(1, k.simgeOrani * 1.6)
            anchors.margins: 1
        }
        UygSimge { anchors.centerIn: parent; width: Math.max(1, Math.min(parent.width, parent.height)); height: width
                   visible: k.simgeOrani > 0; opacity: Math.min(1, k.simgeOrani * 1.6); boyut: 128; plaka: true   // sabit doku boyu
                   ad: k.u ? k.u.simge : "" }
    }
}
