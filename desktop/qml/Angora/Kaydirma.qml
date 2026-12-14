import QtQuick
import QtQuick.Controls.Basic as C
// Dikey kaydırılabilir alan; içerik genişliği alana eşit.
Flickable {
    id: f
    default property alias icerik: ic.data
    property int bosluk: 20
    contentWidth: width
    contentHeight: ic.childrenRect.height + bosluk * 2
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    C.ScrollBar.vertical: C.ScrollBar { policy: f.contentHeight > f.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
    Item { id: ic; x: f.bosluk; y: f.bosluk; width: f.width - f.bosluk * 2; height: childrenRect.height }
}
