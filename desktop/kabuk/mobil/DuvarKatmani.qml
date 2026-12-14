import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Arka plan katmanı: duvar kâğıdı. Uygulama açıkken üst/alt çubukların (ayrılmış alanların) arkasında da bu görünür.
Window {
    id: w
    visible: true
    color: "black"
    title: "Angora Duvar"
    LS.Window.layer: LS.Window.LayerBackground
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-duvar"
    DuvarResmi { anchors.fill: parent }
}
