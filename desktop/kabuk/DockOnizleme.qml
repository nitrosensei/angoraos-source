import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Dock simgesinin üstünde beklenince uygulamanın açık pencereleri: görüntü, ad, kapatma düğmesi. Tıklanan öne gelir.
// Pencere ekran genişliğinde ve sabit boydadır (yeniden boyutlanmaz); yalnız kartın altı dokunmayı alır.
Window {
    id: o
    property var dock: null
    property string kimlik: ""          // gösterilen uygulama ("" = kapalı)
    property string siradaki: ""        // üstünde beklenen uygulama
    property real ortaX: 0              // simgenin ekrandaki ortası
    property real siradakiX: 0
    property var resimler: ({})
    readonly property bool acik: kimlik !== ""

    // Liste yalnız pencere açılıp kapanınca yenilenir; ad ve küçültülme durumu kartların içinde canlıdır
    readonly property var pencereler: (Sistem.pencereler, kimlik ? Sistem.uygulamaPencereleri(kimlik) : [])
    property var kimlikler: []
    onPencerelerChanged: {
        if (!acik) return
        var l = pencereler.map(function (p) { return p.id })
        if (!l.length) { kapat(); return }
        if (l.join() !== kimlikler.join()) { kimlikler = l; Sistem.dockOnizlemeIste(kimlik) }
    }
    function pencere(id) { return pencereler.find(function (p) { return p.id === id }) || null }

    function bekle(k, x) {
        birakSure.stop()
        siradaki = k; siradakiX = x
        if (acik && kimlik !== k) goster()
        else if (!acik) bekleSure.restart()
    }
    function birak() { bekleSure.stop(); if (acik) birakSure.restart() }
    function goster() {
        resimler = ({})
        ortaX = siradakiX
        kimlikler = []
        kimlik = siradaki
    }
    function kapat() { bekleSure.stop(); birakSure.stop(); kimlik = ""; kimlikler = []; resimler = ({}) }
    Timer { id: bekleSure; interval: 400; onTriggered: o.goster() }
    // Fare simgeden karta geçerken kart kapanmasın
    Timer { id: birakSure; interval: 280; onTriggered: if (!kartHov.hovered) o.kapat() }
    Connections {
        target: Sistem
        function onDockOnizlemeHazir(id, adres) {
            if (o.kimlikler.indexOf(id) < 0) return
            var r = Object.assign({}, o.resimler); r[id] = adres; o.resimler = r
        }
    }
    Connections { target: kabuk; function onPanelChanged() { if (kabuk.panel !== "") o.kapat() } }

    visible: acik && kimlikler.length > 0
    color: "transparent"
    title: "Angora Dock Önizleme"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    width: Screen.width
    height: 250
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.margins.bottom: dock ? dock.cubukY + 5 + Math.round(dock.boyut * dock.buyutmeOrani) + 10 : 100
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-dock-onizleme"

    function maskele() { Sistem.maske(o, kart.x, kart.y, kart.width, kart.height) }
    onVisibleChanged: if (visible) maskele()

    Rectangle {
        id: kart
        readonly property int adet: Math.max(1, o.kimlikler.length)
        readonly property real enCok: o.width - 32
        readonly property real karoEn: Math.max(120, Math.min(200, (enCok - 16) / adet - 8))
        width: Math.min(enCok, adet * (karoEn + 8) + 8)
        height: karoEn * 0.62 + 46
        x: Math.round(Math.max(16, Math.min(o.width - width - 16, o.ortaX - width / 2)))
        y: o.height - height
        radius: 14
        color: Tema.koyu ? (kbul.var_ ? "#A62C2C2E" : "#F22C2C2E") : (kbul.var_ ? "#B3F6F6F8" : "#F7F6F6F8")
        border.color: Tema.koyu ? "#40FFFFFF" : "#30000000"
        onXChanged: o.maskele()
        onYChanged: o.maskele()
        onWidthChanged: o.maskele()
        onHeightChanged: o.maskele()
        Bulanik { id: kbul; pencere: o; yaricap: 14; bolgeler: [Qt.rect(kart.x, kart.y, kart.width, kart.height)] }
        HoverHandler { id: kartHov; onHoveredChanged: if (hovered) birakSure.stop(); else o.birak() }

        Flickable {
            anchors.fill: parent; anchors.margins: 8
            contentWidth: karolar.width; contentHeight: height
            interactive: contentWidth > width
            clip: interactive
            Row {
                id: karolar
                spacing: 8
                Repeater {
                    model: o.kimlikler
                    delegate: Rectangle {
                        id: karo
                        required property string modelData
                        readonly property var pen: o.pencere(modelData)
                        readonly property string resim: o.resimler[modelData] || (pen && pen.resim) || ""
                        width: kart.karoEn; height: kart.height - 16
                        radius: 8
                        color: karoFare.containsMouse || kapatFare.containsMouse ? (Tema.koyu ? "#33FFFFFF" : "#1F000000") : "transparent"
                        Accessible.role: Accessible.Button
                        Accessible.name: pen ? pen.ad : ""
                        Accessible.description: pen && pen.kucuk ? "küçültülmüş" : ""

                        Image {
                            id: goruntu
                            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: ad.top; margins: 6 }
                            source: karo.resim
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true; smooth: true; mipmap: true
                            opacity: karo.pen && karo.pen.kucuk ? 0.7 : 1
                        }
                        // Görüntü alınamadıysa uygulama simgesi
                        UygSimge {
                            visible: goruntu.status !== Image.Ready
                            anchors.centerIn: goruntu
                            boyut: Math.round(goruntu.height * 0.6)
                            ad: { var u = Sistem.uygulama(o.kimlik); return u && u.simge ? u.simge : "application-x-executable" }
                        }
                        Text {
                            id: ad
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 }
                            text: karo.pen ? karo.pen.ad : ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
                            color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                            font.weight: karo.pen && karo.pen.etkin ? Font.DemiBold : Font.Normal
                        }
                        MouseArea {
                            id: karoFare
                            anchors.fill: parent; hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            onClicked: (m) => {
                                if (m.button === Qt.MiddleButton) { Sistem.pencereIslem(karo.modelData, "kapat"); return }
                                Sistem.pencereEtkinlestir(karo.modelData)
                                o.kapat()
                            }
                        }
                        Rectangle {
                            visible: karoFare.containsMouse || kapatFare.containsMouse
                            anchors { right: parent.right; top: parent.top; margins: 4 }
                            width: 22; height: 22; radius: 11
                            color: kapatFare.containsMouse ? "#FF3B30" : "#B3000000"
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; rotation: 45; color: "white"; antialiasing: true }
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; rotation: -45; color: "white"; antialiasing: true }
                            MouseArea {
                                id: kapatFare
                                anchors.fill: parent; hoverEnabled: true
                                Accessible.role: Accessible.Button; Accessible.name: "Pencereyi kapat"
                                onClicked: Sistem.pencereIslem(karo.modelData, "kapat")
                            }
                        }
                    }
                }
            }
        }
    }
}
