import QtQuick

// Pencerelerin Dock'taki yerini KWin'e bildirir (org_kde_plasma_window: set_minimized_geometry): küçültme efekti
// pencereyi tam oraya çeker. Eklenti ya da izin yoksa sessizce hiçbir şey yapmaz. Kullanım:
//   PencereYeri { pencere: dockPenceresi; yerler: ({ "{pencere-kimliği}": Qt.rect(...) }) }
Loader {
    property var pencere: null
    property var yerler: ({})
    width: 0; height: 0
    active: pencere !== null
    source: Qt.resolvedUrl("PencereYeriIc.qml")
}
