import QtQuick
import QtQuick.Window
import Angora

// layer-shell olmayan oturumlar (X11, geliştirici önizlemesi, Windows) için: çerçevesiz, üstte duran pencere.
Window {
    id: w
    visible: Asistan.gorunur
    color: "transparent"
    title: "Kuzgun Asistan"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool
    width: katman.implicitWidth
    height: katman.implicitHeight
    x: screen ? (screen.width - width) / 2 : 0
    y: screen ? screen.height - height - 96 : 0
    onVisibleChanged: if (visible) { requestActivate(); katman.odakla() }
    AsistanKatman { id: katman; anchors.fill: parent }
}
