// AngoraOS dokunmatik yüzey hareketleri (KWin bildirimsel betiği).
// 4 parmak kıstır: Launchpad · 4 parmak aç: masaüstünü göster (macOS gibi).
// İki parmakla sağ kenardan kaydırma (Bildirim Merkezi) kabukta okunur: libinput onu kaydırma sayar.
import QtQuick
import org.kde.kwin

Item {
    DBusCall {
        id: launchpad
        service: "org.angoraos.Kabuk"; path: "/Kabuk"; dbusInterface: "org.angoraos.Kabuk"
        method: "Launchpad"
    }
    PinchGestureHandler {
        direction: PinchGestureHandler.Direction.Contracting
        fingerCount: 4
        onActivated: launchpad.call()
    }
    PinchGestureHandler {
        direction: PinchGestureHandler.Direction.Expanding
        fingerCount: 4
        onActivated: Workspace.showingDesktop = !Workspace.showingDesktop
    }
}
