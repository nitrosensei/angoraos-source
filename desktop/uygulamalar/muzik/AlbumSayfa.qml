import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Albüm sayfası: büyük kapak, ad, sanatçı (tıklanır), tür · yıl, Çal / Karıştır; altında parça listesi.
Item {
    id: s
    property var ana
    property string anahtar: ""
    property var a: ({})
    property var parcalar: []
    function yenile() { a = Muzik.album(anahtar); parcalar = Muzik.albumSarkilari(anahtar) }
    onAnahtarChanged: yenile()
    Component.onCompleted: yenile()
    Connections { target: Muzik; function onKitaplikDegisti() { s.yenile() } }
    readonly property var ids: parcalar.map(function (x) { return x.id })
    readonly property bool cokDisk: parcalar.length > 0 && parcalar[parcalar.length - 1].disk > 1
    readonly property bool karisikSanatci: { for (var i = 0; i < parcalar.length; i++) if (parcalar[i].sanatci !== a.sanatci) return true; return false }
    property int secili: -1

    // Kapağın baskın renginden üstte hafif ton
    Rectangle {
        anchors.left: parent.left; anchors.right: parent.right; height: 360
        visible: !!s.a.renk
        gradient: Gradient {
            GradientStop { position: 0; color: Tema.saydam(s.a.renk || "#000000", Tema.koyu ? 0.30 : 0.18) }
            GradientStop { position: 1; color: "transparent" }
        }
    }

    ListView {
        id: lv
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: s.parcalar
        C.ScrollBar.vertical: C.ScrollBar { policy: lv.contentHeight > lv.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
        header: Item {
            width: lv.width; height: ust.height + 56
            Row {
                id: ust
                x: 32; y: 32; spacing: 28
                Kapak { width: Math.min(248, Math.max(180, lv.width * 0.26)); height: width; yaricap: 8; golge: true; kaynak: s.a.kapakB || "" }
                Column {
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 4
                    width: lv.width - 64 - 28 - Math.min(248, Math.max(180, lv.width * 0.26))
                    spacing: 4
                    Text { width: parent.width; text: s.a.ad || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 26; font.weight: Font.Bold
                           wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
                    Text { text: s.a.sanatci || ""; color: s.ana.tint; font.family: Tema.yazi; font.pixelSize: 21; font.weight: Font.Medium
                           width: Math.min(implicitWidth, parent.width); elide: Text.ElideRight
                           MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: s.ana.sanatciAc(s.a.sanatci) } }
                    Text { text: [(s.a.tur || "").toLocaleUpperCase(Qt.locale("tr_TR")), s.a.yil > 0 ? s.a.yil : ""].filter(function (x) { return x }).join(" · ")
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4 }
                    Item { width: 1; height: 14 }
                    Row {
                        spacing: 10
                        AnaDugme { ana: s.ana; yazi: "Çal"; simge: 0xF040A; birincil: true; onTiklandi: Muzik.cal(s.ids, 0) }
                        AnaDugme { ana: s.ana; yazi: "Karıştır"; simge: 0xF049D; onTiklandi: Muzik.calKarisik(s.ids) }
                        AnaDugme { ana: s.ana; simge: 0xF01D8; genis: false
                                   onTiklandi: { var q = mapToItem(null, 0, height + 4); s.ana.albumMenusu(s.anahtar, q.x, q.y) } }
                    }
                }
            }
        }
        footer: Item {
            width: lv.width; height: 80
            Text { x: 32; y: 16; text: s.parcalar.length + " şarkı, " + (s.a.sureYazi || "")
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        }
        delegate: Item {
            id: d
            required property var modelData
            required property int index
            readonly property bool calan: modelData.id === Muzik.calanKimlik
            readonly property bool sec: s.secili === index
            readonly property bool diskBasi: s.cokDisk && (index === 0 || s.parcalar[index - 1].disk !== modelData.disk)
            width: lv.width; height: 44 + (diskBasi ? 36 : 0)
            Text { visible: d.diskBasi; x: 32; y: 14; text: "Disk " + d.modelData.disk; color: Tema.metin2
                   font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
            Item {
                id: g
                y: d.diskBasi ? 36 : 0
                width: parent.width; height: 44
                Rectangle { anchors.fill: parent; anchors.leftMargin: 20; anchors.rightMargin: 20; radius: 7
                            color: d.sec ? Tema.secim : ma.containsMouse ? Tema.uzerinde : "transparent" }
                Item {
                    x: 32; width: 26; height: parent.height
                    Text { anchors.centerIn: parent; visible: !d.calan && !ma.containsMouse; text: d.modelData.parca || ""
                           color: d.sec ? "white" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; font.features: { "tnum": 1 } }
                    Simge { anchors.centerIn: parent; visible: d.calan || ma.containsMouse
                            kod: d.calan && Muzik.oynuyor ? (ma.containsMouse ? 0xF03E4 : 0xF0EA2) : 0xF040A; boyut: 16
                            color: d.sec ? "white" : s.ana.tint }
                }
                Column {
                    anchors.left: parent.left; anchors.leftMargin: 70; anchors.right: sureT.left; anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    Text { width: parent.width; elide: Text.ElideRight; text: d.modelData.baslik
                           color: d.sec ? "white" : d.calan ? s.ana.tint : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                           font.weight: d.calan ? Font.DemiBold : Font.Normal }
                    Text { visible: s.karisikSanatci; width: parent.width; elide: Text.ElideRight; text: d.modelData.sanatci
                           color: d.sec ? "#E6FFFFFF" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                }
                Simge { visible: !!d.modelData.begeni; anchors.right: sureT.left; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                        kod: 0xF02D1; boyut: 13; color: d.sec ? "white" : s.ana.tint }
                Text { id: sureT; anchors.right: parent.right; anchors.rightMargin: 40; anchors.verticalCenter: parent.verticalCenter
                       text: s.ana.sureYaz(d.modelData.sure); color: d.sec ? "white" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                       font.features: { "tnum": 1 } }
                Rectangle { visible: !d.sec && !ma.containsMouse; height: 1; color: Tema.cizgi; opacity: 0.55
                            anchors.left: parent.left; anchors.leftMargin: 70; anchors.right: parent.right; anchors.rightMargin: 32; anchors.bottom: parent.bottom }
                MouseArea {
                    id: ma; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: (m) => {
                        s.secili = d.index
                        if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); s.ana.sarkiMenusu([d.modelData.id], q.x, q.y, {}) }
                        else if (m.x < 64) { if (d.calan) Muzik.oynatDuraklat(); else Muzik.cal(s.ids, d.index) }
                    }
                    onDoubleClicked: (m) => { if (m.button === Qt.LeftButton) Muzik.cal(s.ids, d.index) }
                }
            }
        }
    }
}
