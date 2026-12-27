// AngoraOS yaslama karoları (KWin bildirimsel betiği).
// KWin çeyrek ekrana yaslanmış bir pencerenin alt (ya da üst) kenarını en çok ekranın %85'ine kadar uzatır; pencere
// Dock'a hiç ulaşamaz, arada boşluk kalır. Kenar sona kadar çekilince pencere yarım ekran karosuna geçirilir
// (Dock'a kadar tam yükseklik). Karşıdaki çeyrek aynı bölmeyi paylaştığı için o da yarım ekran olur.
import QtQuick
import org.kde.kwin

Item {
    id: kok
    readonly property real esik: 0.8
    property bool calisiyor: false
    // Sona kadar uzatılmış çeyrek karo: "sol" | "sag" | ""
    function yan(w) {
        if (!w || !w.normalWindow || w.minimized || !w.tile || w.tile.canBeRemoved === undefined) return ""
        var g = w.tile.relativeGeometry
        if (g.width > 0.999 || g.height < kok.esik || g.height > 0.999) return ""
        if (g.y > 0.001 && g.y + g.height < 0.999) return ""
        return g.x < 0.001 ? "sol" : g.x + g.width > 0.999 ? "sag" : ""
    }
    function duzelt() {
        if (calisiyor) return
        calisiyor = true
        var once = Workspace.activeWindow, l = Workspace.stackingOrder, is = []
        for (var i = 0; i < l.length; i++) { var y = yan(l[i]); if (y) is.push([l[i], y]) }
        for (var k = 0; k < is.length; k++) {
            Workspace.activeWindow = is[k][0]
            is[k][0].tile = null
            if (is[k][1] === "sol") Workspace.slotWindowQuickTileLeft(); else Workspace.slotWindowQuickTileRight()
        }
        if (is.length && once) Workspace.activeWindow = once
        calisiyor = false
    }
    Timer { id: gecikme; interval: 60; onTriggered: kok.duzelt() }
    function bagla(w) {
        if (w && w.normalWindow) w.interactiveMoveResizeFinished.connect(function () { gecikme.restart() })
    }
    Component.onCompleted: {
        var l = Workspace.stackingOrder
        for (var i = 0; i < l.length; i++) bagla(l[i])
        gecikme.restart()
    }
    Connections { target: Workspace; function onWindowAdded(w) { kok.bagla(w) } }
}
