import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Kuzgun Asistan katmanı (KWin, layer-shell): ekranın alt ortasında, Dock'un üstünde, her pencerenin üstünde.
// Açıkken klavyeyi alır (Spotlight gibi); Esc ya da dışarı tıklayınca kapanır.
Window {
    id: w
    visible: Asistan.gorunur
    // Ana ekran, kabuktaki kuralla: Ayarlar → Ekranlar'daki seçim, yoksa sistemin ana ekranı, o da yoksa ilk ekran.
    // layer-shell yüzeyi açıkken ekran değiştiremez: yalnız gizliyken atanır.
    readonly property var anaEkran: {
        var l = Qt.application.screens, adlar = [Sistem.ayarlar.ana_ekran, Sistem.anaEkran]
        for (var i = 0; i < adlar.length; i++)
            for (var j = 0; adlar[i] && j < l.length; j++) if (l[j].name === adlar[i]) return l[j]
        return l.length ? l[0] : null
    }
    Binding { target: w; property: "screen"; value: w.anaEkran; when: !w.visible && !!w.anaEkran; restoreMode: Binding.RestoreNone }
    color: "transparent"
    title: "Kuzgun Asistan"
    width: katman.implicitWidth
    height: katman.implicitHeight
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorBottom
    LS.Window.margins.bottom: (Sistem.ayarlar.dock_boyut || 56) + 34
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityExclusive
    LS.Window.scope: "angora-asistan"
    Bulanik { pencere: w; yaricap: 22; onVar_Changed: Tema.bulanik = var_ }
    onVisibleChanged: if (visible) { katman.odakla(); acilis.restart() }
    onActiveChanged: if (!active && visible && Asistan.disaridaKapan) Asistan.kapat()
    AsistanKatman {
        id: katman
        anchors.fill: parent
        transform: Translate { id: kay; y: 0 }
        opacity: 1
    }
    ParallelAnimation {
        id: acilis
        NumberAnimation { target: kay; property: "y"; from: Tema.azHareket ? 0 : 24; to: 0; duration: Tema.sure(260); easing.type: Easing.OutCubic }
        NumberAnimation { target: katman; property: "opacity"; from: 0; to: 1; duration: Tema.sure(180) }
    }
}
