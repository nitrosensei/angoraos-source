// AngoraOS erişilebilirlik kısayolları (KWin bildirimsel betiği, /usr/share/kwin/scripts/angora-erisim).
// KWin her açıldığında kendiliğinden yüklenir (kabuk gerekmez): kurulum ekranında, Kurulum Yardımcısı'nda ve
// masaüstünde aynı çalışır. Çağrılar org.angoraos.Erisim hizmetine gider (bin/angora-erisim; D-Bus gerekirse başlatır).
//   Süper+Alt+S, Ctrl+Alt+Z   Sesli Anlatım aç / kapat (macOS: Cmd+F5)
//   Süper+Alt+F5              Erişilebilirlik Kısayolları paneli (macOS: Option+Cmd+F5)
//   Alt+Esc                   Seçili metni sesli oku (macOS: Option+Esc)
// Büyüteç kısayolları KWin'in kendi yakınlaştırma efektindedir: Süper+= / Süper+- / Süper+0.
import QtQuick
import org.kde.kwin

Item {
    DBusCall {
        id: sesli
        service: "org.angoraos.Erisim"; path: "/Erisim"; dbusInterface: "org.angoraos.Erisim"
        method: "Degistir"; arguments: ["sesli_anlatim"]
    }
    DBusCall {
        id: menu
        service: "org.angoraos.Erisim"; path: "/Erisim"; dbusInterface: "org.angoraos.Erisim"
        method: "Menu"
    }
    DBusCall {
        id: oku
        service: "org.angoraos.Erisim"; path: "/Erisim"; dbusInterface: "org.angoraos.Erisim"
        method: "Oku"
    }
    ShortcutHandler {
        name: "Angora Sesli Anlatim"
        text: "Angora: Sesli Anlatım aç / kapat"
        sequence: "Meta+Alt+S"
        onActivated: sesli.call()
    }
    ShortcutHandler {
        name: "Angora Sesli Anlatim 2"
        text: "Angora: Sesli Anlatım aç / kapat (Ctrl+Alt+Z)"
        sequence: "Ctrl+Alt+Z"
        onActivated: sesli.call()
    }
    ShortcutHandler {
        name: "Angora Erisim Menusu"
        text: "Angora: Erişilebilirlik Kısayolları"
        sequence: "Meta+Alt+F5"
        onActivated: menu.call()
    }
    ShortcutHandler {
        name: "Angora Secili Metni Oku"
        text: "Angora: Seçili metni sesli oku"
        sequence: "Alt+Esc"
        onActivated: oku.call()
    }
}
