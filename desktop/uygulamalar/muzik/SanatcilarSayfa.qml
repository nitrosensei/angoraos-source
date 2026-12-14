import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Sanatçılar: solda liste, sağda seçili sanatçının öne çıkan şarkıları ve albümleri.
Item {
    id: s
    property var ana
    property string secili: ana.seciliSanatci
    property var v: ({})
    function yenile() {
        if (!secili && Muzik.sanatciModeli.sayi > 0) { ana.seciliSanatci = Muzik.sanatciModeli.al(0).ad; return }
        v = secili ? Muzik.sanatci(secili) : ({})
    }
    onSeciliChanged: yenile()
    Component.onCompleted: yenile()
    Connections { target: Muzik; function onKitaplikDegisti() { s.yenile() } }

    Rectangle {
        id: liste
        width: 236; height: parent.height
        color: "transparent"
        ListView {
            id: lv
            anchors.fill: parent; anchors.topMargin: 10
            clip: true
            model: Muzik.sanatciModeli
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: C.ScrollBar { policy: lv.contentHeight > lv.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
            delegate: Item {
                id: d
                required property var veri
                readonly property bool sec: s.secili === veri.ad
                width: lv.width; height: 48
                Rectangle { anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; radius: 8
                            color: d.sec ? (Tema.koyu ? "#3D3D41" : "#DCDCE0") : dma.containsMouse ? Tema.uzerinde : "transparent" }
                Kapak { id: av; x: 20; anchors.verticalCenter: parent.verticalCenter; width: 34; height: 34; yuvarlak: true
                        kaynak: d.veri.kapak || ""; simge: 0xF0803 }
                Text { anchors.left: av.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 18
                       anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                       text: d.veri.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                       font.weight: d.sec ? Font.DemiBold : Font.Normal }
                MouseArea { id: dma; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: (m) => { s.ana.seciliSanatci = d.veri.ad
                                                if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); s.ana.sanatciMenusu(d.veri.ad, q.x, q.y) } }
                            onDoubleClicked: Muzik.cal(Muzik.sanatci(d.veri.ad).ids, 0) }
            }
        }
        Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Tema.cizgi; opacity: 0.7 }
    }

    // ── Sanatçı ayrıntısı ───────────────────────────────────────
    Kaydirma {
        id: ay
        anchors.left: liste.right; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
        bosluk: 30
        visible: !!s.v.ad
        readonly property int kolon: Math.max(2, Math.floor((width - 60 + 22) / (168 + 22)))
        Column {
            width: parent.width; spacing: 26
            Row {
                spacing: 22
                Kapak { width: 128; height: 128; yuvarlak: true; golge: true; kaynak: s.v.kapak || ""; simge: 0xF0803 }
                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    width: ay.width - 60 - 150
                    Text { width: parent.width; text: s.v.ad || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 30; font.weight: Font.Bold; elide: Text.ElideRight }
                    Text { text: [(s.v.albumler || []).length + " albüm", (s.v.sarkiSayi || 0) + " şarkı", s.v.tur || ""].filter(function (x) { return x }).join(" · ")
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                    Item { width: 1; height: 10 }
                    Row { spacing: 10
                        AnaDugme { ana: s.ana; yazi: "Çal"; simge: 0xF040A; birincil: true; onTiklandi: Muzik.cal(s.v.ids, 0) }
                        AnaDugme { ana: s.ana; yazi: "Karıştır"; simge: 0xF049D; onTiklandi: Muzik.calKarisik(s.v.ids) } }
                }
            }
            Column {
                visible: (s.v.enCok || []).length > 0
                width: parent.width; spacing: 6
                Text { text: "Öne Çıkan Şarkılar"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
                Grid {
                    width: parent.width; columns: width > 640 ? 2 : 1; columnSpacing: 24
                    Repeater {
                        model: s.v.enCok || []
                        SarkiSatiri { required property var modelData; required property int index
                                      width: (parent.width - (parent.columns - 1) * 24) / parent.columns
                                      ana: s.ana; sarki: modelData; altyazi: modelData.album
                                      onCal: Muzik.cal(s.v.enCok.map(function (x) { return x.id }), index) }
                    }
                }
            }
            Column {
                width: parent.width; spacing: 12
                Text { text: "Albümler"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
                Grid {
                    width: parent.width; columns: ay.kolon; columnSpacing: 22; rowSpacing: 18
                    Repeater {
                        model: s.v.albumler || []
                        AlbumKarti { required property var modelData
                                     width: (parent.width - (ay.kolon - 1) * 22) / ay.kolon
                                     ana: s.ana; kaynak: modelData.kapakB; baslik: modelData.ad; altyazi: modelData.yil > 0 ? String(modelData.yil) : ""
                                     onAcildi: s.ana.albumAc(modelData.anahtar)
                                     onCalindi: Muzik.cal(Muzik.albumSarkilari(modelData.anahtar).map(function (x) { return x.id }), 0)
                                     onMenu: (x, y) => s.ana.albumMenusu(modelData.anahtar, x, y) }
                    }
                }
            }
        }
    }
}
