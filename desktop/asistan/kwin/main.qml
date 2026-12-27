// Kuzgun Asistan kısayolları (KWin bildirimsel betiği, /usr/share/kwin/scripts/angora-asistan).
// Çağrı org.angoraos.Asistan'a gider; hizmet kapalıysa D-Bus onu systemd kullanıcı birimi olarak başlatır.
//   Süper+K         Kuzgun Asistan aç / kapat   (Süper+Boşluk Spotlight'ta; bkz. desktop/asistan/README.md)
//   Süper+Shift+K   aç ve hemen dinle
import QtQuick
import org.kde.kwin

Item {
    DBusCall {
        id: degistir
        service: "org.angoraos.Asistan"; path: "/Asistan"; dbusInterface: "org.angoraos.Asistan"
        method: "Degistir"
    }
    DBusCall {
        id: dinle
        service: "org.angoraos.Asistan"; path: "/Asistan"; dbusInterface: "org.angoraos.Asistan"
        method: "Dinle"
    }
    ShortcutHandler {
        name: "Angora Kuzgun Asistan"
        text: "Angora: Kuzgun Asistan aç / kapat"
        sequence: "Meta+K"
        onActivated: degistir.call()
    }
    ShortcutHandler {
        name: "Angora Kuzgun Asistan Dinle"
        text: "Angora: Kuzgun Asistan (konuşarak sor)"
        sequence: "Meta+Shift+K"
        onActivated: dinle.call()
    }
}
