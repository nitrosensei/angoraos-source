import QtQuick
import Angora

// Geri alınabilir işlemin sonucu (tur "islem"), geri almanın sonucu (tur "geri") ve son işlemler listesi (tur "islemler").
Column {
    id: p
    property var kart: ({})
    readonly property string tur: kart.tur || ""
    spacing: 10

    component Alt: Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); textFormat: Text.PlainText }
    component Durum: Row {
        property string durum: ""
        spacing: 5; visible: durum === "geri_alindi"
        Simge { kod: Tema.i.tik; boyut: 15; color: Tema.yesil; anchors.verticalCenter: parent.verticalCenter }
        Alt { text: "Geri alındı"; anchors.verticalCenter: parent.verticalCenter }
    }

    Item {
        visible: p.tur !== "islemler"
        width: parent.width; height: Math.max(34, basK.implicitHeight)
        AyarKaro { id: karo; boyut: 30; anchors.verticalCenter: parent.verticalCenter
                   renk: p.tur === "geri" ? "#8E8E93" : "#30D158"; kod: p.tur === "geri" ? 0xF054C : Tema.i.klasor }
        Column {
            id: basK
            anchors.left: karo.right; anchors.leftMargin: 12; anchors.right: geriD.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
            Text { text: p.kart.baslik || ""; width: parent.width; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi
                   font.pixelSize: Tema.yz(14); font.weight: Font.DemiBold }
            Alt { visible: p.kart.geriAlinabilir === true && p.kart.durum !== "geri_alindi"; width: parent.width; wrapMode: Text.WordWrap
                  text: p.kart.durum === "kismen" ? "Kısmen geri alındı." : "30 gün boyunca geri alabilirsin." }
        }
        Item {
            id: geriD
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: Math.max(gd.visible ? gd.width : 0, gdur.visible ? gdur.width : 0); height: gd.height
            Dugme { id: gd; yazi: p.kart.durum === "kismen" ? "Yeniden dene" : "Geri Al"; simge: 0xF054C
                    visible: p.kart.geriAlinabilir === true && p.kart.durum !== "geri_alindi"; onTiklandi: Asistan.geriAl(p.kart.id) }
            Durum { id: gdur; durum: p.kart.durum || ""; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    Flow {
        visible: (p.kart.gruplar || []).length > 0
        width: parent.width; spacing: 8
        Repeater {
            model: p.kart.gruplar || []
            delegate: Rectangle {
                id: et
                required property var modelData
                width: etR.implicitWidth + 20; height: etR.implicitHeight + 10; radius: 8
                color: Tema.uzerinde
                Row { id: etR; anchors.centerIn: parent; spacing: 6
                    Simge { kod: Tema.i[et.modelData.simge] || Tema.i.klasor; boyut: 15; color: Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
                    Alt { text: et.modelData.ad; color: Tema.metin; anchors.verticalCenter: parent.verticalCenter }
                    Alt { text: et.modelData.sayi; anchors.verticalCenter: parent.verticalCenter } }
            }
        }
    }

    Column {
        visible: (p.kart.atlanan || []).length > 0
        width: parent.width; spacing: 4
        Alt { text: "Dokunulmayanlar"; font.pixelSize: Tema.yz(11); font.weight: Font.DemiBold }
        Repeater {
            model: p.kart.atlanan || []
            delegate: Column {
                required property var modelData
                width: p.width
                Alt { text: modelData.ad; color: Tema.metin; width: parent.width; elide: Text.ElideMiddle }
                Alt { text: modelData.neden; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: Tema.yz(11) }
            }
        }
        Alt { visible: (p.kart.atlananSayi || 0) > (p.kart.atlanan || []).length
              text: "ve " + ((p.kart.atlananSayi || 0) - (p.kart.atlanan || []).length) + " dosya daha" }
    }

    Repeater {
        model: p.tur === "islemler" ? (p.kart.liste || []) : []
        delegate: Item {
            id: is
            required property var modelData
            width: p.width; height: Math.max(38, isK.implicitHeight + 4)
            Column {
                id: isK
                anchors.left: parent.left; anchors.right: isD.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                Text { text: is.modelData.ad; width: parent.width; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi
                       font.pixelSize: Tema.yz(13); font.weight: Font.Medium }
                Alt { width: parent.width; elide: Text.ElideRight
                      text: is.modelData.zaman + "  ·  " + is.modelData.tasinan + " dosya"
                            + (is.modelData.durum === "yarim" ? "  ·  yarıda kesildi" : is.modelData.durum === "kismen" ? "  ·  kısmen geri alındı" : "") }
            }
            Item {
                id: isD
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: isG.visible ? isG.width : isDur.width; height: isG.height
                Dugme { id: isG; yazi: is.modelData.durum === "kismen" ? "Yeniden dene" : "Geri Al"; visible: is.modelData.durum !== "geri_alindi"
                        Accessible.description: is.modelData.ad + ", " + is.modelData.zaman; onTiklandi: Asistan.geriAl(is.modelData.id) }
                Durum { id: isDur; durum: is.modelData.durum; anchors.verticalCenter: parent.verticalCenter }
            }
        }
    }
}
