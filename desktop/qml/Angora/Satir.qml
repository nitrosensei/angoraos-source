import QtQuick
// Ayar satırı: [simge] başlık / açıklama ............ [denetim] [>]
// Sesli Anlatım: tıklanır satır düğme gibi okunur; içindeki Anahtar/Kaydırıcı/Seçici satırın başlığıyla adlanır.
Item {
    id: s
    property string baslik
    property string aciklama
    property int simge: 0
    property color simgeRenk: Tema.vurgu
    property string uygSimge: ""
    property bool ok: false
    property bool cizgi: true
    property bool tiklanir: ok
    default property alias sag: sagYer.data
    signal tiklandi
    width: parent ? parent.width : 400
    height: Math.max(aciklama ? 52 : 42, sagYer.childrenRect.height + 16, yazilar.implicitHeight + 16)
    activeFocusOnTab: tiklanir && visible
    Accessible.role: tiklanir ? Accessible.Button : Accessible.Grouping
    Accessible.name: s.baslik
    Accessible.description: s.aciklama
    Accessible.focusable: tiklanir
    Accessible.onPressAction: if (s.tiklanir) s.tiklandi()
    Keys.onSpacePressed: (e) => { if (s.tiklanir && !e.isAutoRepeat) s.tiklandi() }
    Keys.onReturnPressed: if (s.tiklanir) s.tiklandi()
    Keys.onEnterPressed: if (s.tiklanir) s.tiklandi()
    Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 9; color: fa.containsMouse && s.tiklanir ? Tema.uzerinde : "transparent" }
    OdakHalkasi { anchors.margins: 1; radius: 9 }
    MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; enabled: s.tiklanir; onClicked: s.tiklandi() }
    Row {
        anchors.left: parent.left; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        AyarKaro {
            visible: s.simge !== 0; boyut: 26; renk: s.simgeRenk; kod: s.simge
            anchors.verticalCenter: parent.verticalCenter
        }
        UygSimge { visible: s.uygSimge !== ""; ad: s.uygSimge; boyut: 28; anchors.verticalCenter: parent.verticalCenter }
        Column {
            id: yazilar
            anchors.verticalCenter: parent.verticalCenter
            Text { text: s.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
                   Accessible.ignored: true }
            Text { visible: s.aciklama !== ""; text: s.aciklama; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11)
                   // Sağda seçici/düğme varken uzun açıklama kesilmez, en çok iki satıra kayar (satır yüksekliği büyür)
                   width: Math.min(implicitWidth, Math.max(80, s.width - sagYer.width - (okSimge.visible ? 30 : 0) - (s.simge || s.uygSimge ? 110 : 74)))
                   wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight; lineHeight: 1.05
                   Accessible.ignored: true }
        }
    }
    Row {
        id: sagYer
        anchors.right: okSimge.visible ? okSimge.left : parent.right; anchors.rightMargin: okSimge.visible ? 6 : 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
    }
    Simge { id: okSimge; visible: s.ok; kod: Tema.i.ileri; color: Tema.metin3; boyut: 18
            anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter }
    Rectangle { visible: s.cizgi; height: 1; color: Tema.cizgi; anchors.bottom: parent.bottom
                anchors.left: parent.left; anchors.leftMargin: s.simge || s.uygSimge ? 48 : 12; anchors.right: parent.right; anchors.rightMargin: 12 }
}
