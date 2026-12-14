import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Gece Işığı: ekranın üstünde dokunuşları geçiren (giriş bölgesi boş) sıcak renkli yarı saydam katman.
// Bu donanımda phoc'un hwcomposer çıkışı renk tablosunu (wlr-gamma-control) desteklemiyor; wlsunset/gammastep
// "gamma control failed" verir. Bu yüzden mavi ışık, ekrana sıcak bir renk filtresi bindirilerek azaltılır.
// Ayarlar: gece_isigi (bool), gece_isigi_duzey (0..1, varsayılan 0.5).
Window {
    id: w
    readonly property bool acik: kabuk.a.gece_isigi === true
    readonly property real duzey: typeof kabuk.a.gece_isigi_duzey === "number" ? Math.max(0.1, Math.min(1, kabuk.a.gece_isigi_duzey)) : 0.5
    property real gorunurluk: acik ? 1 : 0
    Behavior on gorunurluk { NumberAnimation { duration: 600; easing.type: Easing.InOutQuad } }
    visible: gorunurluk > 0.01
    flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    title: "Angora Gece Işığı"
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-gece-isigi"

    // Turuncu-kehribar; düzey arttıkça daha koyu ve sıcak (en çok %32 örtü: yazılar okunur kalır)
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(1.0, 0.50 - 0.12 * w.duzey, 0.08, (0.12 + 0.20 * w.duzey) * w.gorunurluk)
    }
}
