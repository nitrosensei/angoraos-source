import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Ekran resmi alınınca sağ altta yüzen küçük resim (macOS): 5 sn kalır (fare üstündeyken bekler),
// tıklayınca Düzenle, sağ tık menüsü, sağa kaydırınca kapanır.
// Kaynak: angora-ekran'ın "Ekran görüntüsü kopyalandı" bildirimi (Kabuk.bildir bunu kart yerine buraya yönlendirir).
Window {
    id: w
    readonly property var b: kabuk.kucukResim
    visible: b !== null && !gecis
    screen: kabuk.ekran(kabuk.etkinEkranAd)
    property bool gecis: false
    onScreenChanged: Qt.callLater(function () { if (w.visible) { w.gecis = true; w.gecis = false } })
    color: "transparent"
    title: "Angora Ekran Resmi"
    width: 230; height: 170
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorBottom | LS.Window.AnchorRight
    LS.Window.margins.bottom: (kabuk.dockGizle ? 12 : kabuk.dockBoyut + 30)
    LS.Window.margins.right: 12
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-ekran-kucuk"

    // neden: 1 süre doldu, 2 kullanıcı kapattı; eylem verilirse uygulamaya iletilir
    function bitir(neden, eylem) {
        if (!w.b) return
        var nid = w.b.nid
        kabuk.kucukResim = null
        if (eylem) Sistem.bildirimEylem(nid, eylem)
        else Sistem.bildirimKapandi(nid, neden)
    }
    onBChanged: if (b) { kart.kayma = 260; kart.kayma = 0; sure.restart() }

    Timer { id: sure; interval: 5000; running: w.b !== null && !fa.containsMouse && !fa.pressed && kabuk.panel !== "menu"; onTriggered: w.bitir(1, "") }

    Rectangle {
        id: kart
        property real kayma: 0
        Behavior on kayma { enabled: !fa.drag.active; NumberAnimation { duration: Tema.sure(320); easing.type: Easing.OutCubic } }
        x: w.width - width - 4 + kayma; y: w.height - height - 4
        width: 220
        height: resim.status === Image.Ready ? Math.min(160, width * resim.implicitHeight / Math.max(1, resim.implicitWidth)) + 8 : 130
        radius: 10
        color: Tema.koyu ? "#2C2C2E" : "white"
        border.width: 1; border.color: Tema.koyu ? "#40FFFFFF" : "#26000000"
        opacity: 1 - Math.max(0, kayma) / 240
        Image {
            id: resim
            anchors.fill: parent; anchors.margins: 4
            source: w.b ? "file://" + w.b.simge : ""
            sourceSize.width: 440
            fillMode: Image.PreserveAspectFit
            asynchronous: true; cache: false
        }

        MouseArea {
            id: fa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            drag.target: kart; drag.axis: Drag.XAxis; drag.minimumX: w.width - kart.width - 4; drag.maximumX: w.width
            property real basX: 0
            onPressed: (m) => basX = m.x
            onReleased: {
                if (kart.x > w.width - kart.width + 60) w.bitir(2, "")                        // sağa kaydırıldı: kapat
                else kart.x = Qt.binding(function () { return w.width - kart.width - 4 + kart.kayma })
            }
            onClicked: (m) => {
                if (m.button === Qt.RightButton) {
                    var p = mapToItem(null, m.x, m.y)
                    kabuk.menuGoster(Screen.width - w.width - 12 + p.x - 200, Screen.height - w.height + p.y - 110, [
                        { yazi: "Düzenle", eylem: function () { w.bitir(2, "duzenle") } },
                        { yazi: "Klasörde Göster", eylem: function () { w.bitir(2, "klasor") } },
                        { ayrac: true },
                        { yazi: "Kapat", eylem: function () { w.bitir(2, "") } }])
                } else if (Math.abs(m.x - basX) < 6) w.bitir(2, "default")
            }
        }
    }
}
