import QtQuick
import Angora

// Alt çubuk: imleç konumu, sözcük/karakter sayısı; sağda tıklanınca seçenek açan dil, girinti, kodlama, satır sonu.
Rectangle {
    id: c
    required property Renkler renk
    property var belge: null
    signal menuIste(string tur, real gx, real gy)
    height: 26
    color: Tema.koyu ? Qt.darker(Tema.zemin, 1.12) : Tema.zemin
    Accessible.role: Accessible.StatusBar
    Accessible.name: "Durum çubuğu"
    Rectangle { width: parent.width; height: 1; color: Tema.cizgi }

    function sayi(n) { return Number(n).toLocaleString(Qt.locale("tr_TR"), "f", 0) }

    component Oge: Rectangle {
        id: o
        property string yazi
        property string tur: ""
        property string ipucu: ""
        height: c.height - 4; anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: t.implicitWidth + 16; radius: 5
        color: tur !== "" && (fa.containsMouse || activeFocus) ? Tema.uzerinde : "transparent"
        activeFocusOnTab: tur !== ""
        Accessible.role: tur !== "" ? Accessible.Button : Accessible.StaticText
        Accessible.name: (o.ipucu ? o.ipucu + ": " : "") + o.yazi
        Accessible.onPressAction: o.tikla()
        Keys.onSpacePressed: o.tikla()
        Keys.onReturnPressed: o.tikla()
        function tikla() { if (tur === "") return; var q = o.mapToItem(null, 0, 0); c.menuIste(tur, q.x, q.y) }
        OdakHalkasi { }
        Text { id: t; anchors.centerIn: parent; text: o.yazi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11)
               font.features: ({ "tnum": 1 }) }
        MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; enabled: o.tur !== ""; cursorShape: Qt.PointingHandCursor
                    onClicked: o.tikla() }
    }

    Row {
        x: 6; height: parent.height
        Oge { tur: "git"; ipucu: "Satıra git"
              yazi: c.belge ? ("Satır " + c.sayi(c.belge.konum[0]) + (c.belge.buyuk ? "" : ", Sütun " + c.belge.konum[1])) : "" }
        Oge { visible: !!c.belge && !c.belge.buyuk
              yazi: c.belge ? c.sayi(c.belge.ist.sozcuk) + " sözcük · " + c.sayi(c.belge.ist.karakter) + " karakter" : "" }
    }
    Row {
        anchors.right: parent.right; anchors.rightMargin: 6; height: parent.height
        Oge { visible: !!c.belge && c.belge.buyuk; yazi: "Salt okunur" }
        Oge { visible: !!c.belge && !c.belge.zengin && !c.belge.buyuk; tur: "dil"; ipucu: "Renklendirme dili"
              yazi: c.belge ? Metin.dilAdi(c.belge.dil) : "" }
        Oge { visible: !!c.belge && c.belge.zengin; yazi: "Zengin Metin"; tur: "bicim"; ipucu: "Biçim" }
        Oge { visible: !!c.belge && !c.belge.zengin; tur: "sekme"; ipucu: "Girinti"
              yazi: c.belge ? ((c.belge.ayar.bosluk === false ? "Sekme: " : "Boşluk: ") + (c.belge.ayar.sekme || 4)) : "" }
        Oge { tur: "kod"; ipucu: "Kodlama"; yazi: c.belge ? Metin.kodAdi(c.belge.kodlama) : "" }
        Oge { visible: !!c.belge && !c.belge.zengin; tur: "ss"; ipucu: "Satır sonu"; yazi: c.belge ? c.belge.satirSonu : "" }
    }
}
