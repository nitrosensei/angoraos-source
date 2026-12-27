import QtQuick
import Angora

// Toplama planı: hiçbir şey taşınmadan önce hangi dosyanın hangi klasöre gideceği. Grup açılınca dosyalar görünür,
// işareti kaldırılan yerinde kalır. Seçim arka uçta tutulur (planSec), böylece sesle "uygula" da aynı seçimi kullanır.
// Klavye: Tab ile gruplar, Boşluk işaretler, Enter açar; açık listede yukarı/aşağı + Boşluk.
Column {
    id: p
    property var kart: ({})
    readonly property bool bekliyor: !kart.yanitlandi
    property var cikan: ({})
    property int acikGrup: -1
    readonly property int secili: (kart.toplam || 0) - Object.keys(cikan).length
    spacing: 10

    Component.onCompleted: { var c = {}, l = Asistan.planCikan(kart.jeton || ""); for (var i = 0; i < l.length; i++) c[l[i]] = true; cikan = c }
    function sec(nolar, dahil) {
        if (!bekliyor) return
        var c = Object.assign({}, cikan)
        nolar.forEach(function (n) { if (dahil) delete c[n]; else c[n] = true })
        cikan = c
        Asistan.planSec(kart.jeton, nolar, dahil)
    }
    function sayi(g) { return g.dosyalar.filter(function (d) { return !p.cikan[d.no] }).length }

    component Kutu: Rectangle {
        property int hal: 0                    // 0 boş, 1 dolu, 2 kısmen
        width: 18; height: 18; radius: 5
        color: hal ? Tema.vurgu : "transparent"
        border.width: hal ? 0 : 1.5; border.color: Tema.metin3
        Simge { anchors.centerIn: parent; visible: parent.hal > 0; kod: parent.hal === 2 ? Tema.i.eksi : Tema.i.tik; boyut: 14; color: "white" }
    }

    Row {
        width: parent.width; spacing: 12
        AyarKaro { boyut: 30; renk: Tema.vurgu; kod: Tema.i.klasor; anchors.verticalCenter: parent.verticalCenter }
        Column {
            width: parent.width - 42; anchors.verticalCenter: parent.verticalCenter
            Text { text: p.kart.baslik || ""; width: parent.width; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi
                   font.pixelSize: Tema.yz(14); font.weight: Font.DemiBold }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                   text: "Klasörler " + (p.kart.yer || "") + " içinde açılır. Hiçbir dosya silinmez." }
        }
    }

    Column {
        width: parent.width; spacing: 2
        Repeater {
            model: p.kart.gruplar || []
            delegate: Column {
                id: gr
                required property var modelData
                required property int index
                readonly property int adet: p.sayi(modelData)
                readonly property bool acik: p.acikGrup === index
                readonly property int hal: adet === 0 ? 0 : adet === modelData.dosyalar.length ? 1 : 2
                function hepsi() { p.sec(modelData.dosyalar.map(function (d) { return d.no }), hal !== 1) }
                function ac() { p.acikGrup = acik ? -1 : index }
                width: p.width
                Rectangle {
                    width: parent.width; height: Math.max(36, gAd.implicitHeight + 14); radius: 8
                    color: gMa.containsMouse || activeFocus ? Tema.uzerinde : "transparent"
                    activeFocusOnTab: p.bekliyor
                    Accessible.role: Accessible.CheckBox
                    Accessible.checkable: true; Accessible.checked: gr.hal === 1; Accessible.checkStateMixed: gr.hal === 2
                    Accessible.name: gr.modelData.ad + ", " + gr.adet + " dosya" + (gr.modelData.yeni ? ", yeni klasör" : "")
                    Accessible.description: "Boşluk işaretler, Enter dosyaları gösterir"
                    Accessible.onPressAction: gr.hepsi()
                    Accessible.onToggleAction: gr.hepsi()
                    Keys.onSpacePressed: gr.hepsi()
                    Keys.onReturnPressed: gr.ac()
                    Keys.onEnterPressed: gr.ac()
                    OdakHalkasi { }
                    MouseArea { id: gMa; anchors.fill: parent; hoverEnabled: true; onClicked: gr.ac() }
                    Kutu { id: gKutu; x: 6; anchors.verticalCenter: parent.verticalCenter; hal: gr.hal; opacity: p.bekliyor ? 1 : 0.5
                           MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: gr.hepsi() } }
                    Simge { id: gSimge; anchors.left: gKutu.right; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
                            kod: Tema.i[gr.modelData.simge] || Tema.i.klasor; boyut: 18; color: Tema.vurgu }
                    Text { id: gAd; anchors.left: gSimge.right; anchors.leftMargin: 10; anchors.right: gSayi.left; anchors.rightMargin: 8
                           anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText
                           text: gr.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.Medium }
                    Text { id: gSayi; anchors.right: gOk.left; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
                           text: (gr.modelData.yeni ? "yeni klasör  ·  " : "") + (gr.hal === 2 ? gr.adet + " / " : "") + gr.modelData.dosyalar.length + " dosya"
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); font.features: { "tnum": 1 } }
                    Simge { id: gOk; anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
                            kod: gr.acik ? Tema.i.yukari : Tema.i.asagi; boyut: 18; color: Tema.metin2 }
                }
                Loader {
                    active: gr.acik; visible: active
                    width: parent.width
                    height: active ? Math.min(gr.modelData.dosyalar.length, 6) * satirY : 0
                    readonly property int satirY: Tema.yz(13) + 15
                    sourceComponent: ListView {
                        id: dl
                        clip: true; model: gr.modelData.dosyalar
                        boundsBehavior: Flickable.StopAtBounds
                        activeFocusOnTab: p.bekliyor
                        Accessible.role: Accessible.List; Accessible.name: gr.modelData.ad + " dosyaları"
                        Keys.onSpacePressed: if (currentItem) currentItem.degistir()
                        delegate: Rectangle {
                            id: ds
                            required property var modelData
                            required property int index
                            readonly property bool dahil: !p.cikan[modelData.no]
                            function degistir() { p.sec([modelData.no], !dahil) }
                            width: dl.width; height: Tema.yz(13) + 15; radius: 6
                            color: dMa.containsMouse || (dl.activeFocus && ListView.isCurrentItem) ? Tema.uzerinde : "transparent"
                            Accessible.role: Accessible.CheckBox; Accessible.name: modelData.ad
                            Accessible.checkable: true; Accessible.checked: dahil
                            Accessible.focusable: true; Accessible.focused: dl.activeFocus && ListView.isCurrentItem
                            Accessible.onPressAction: degistir()
                            Accessible.onToggleAction: degistir()
                            Kutu { id: dKutu; x: 34; anchors.verticalCenter: parent.verticalCenter; hal: ds.dahil ? 1 : 0; scale: 0.88; opacity: p.bekliyor ? 1 : 0.5 }
                            Text { anchors.left: dKutu.right; anchors.leftMargin: 10; anchors.right: dBoy.left; anchors.rightMargin: 8
                                   anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle; textFormat: Text.PlainText
                                   text: ds.modelData.ad; color: ds.dahil ? Tema.metin : Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
                            Text { id: dBoy; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                   text: ds.dahil ? Tema.boyutYazi(ds.modelData.boyut) : "yerinde kalır"
                                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
                            MouseArea { id: dMa; anchors.fill: parent; hoverEnabled: true; onClicked: { dl.currentIndex = ds.index; ds.degistir() } }
                        }
                    }
                }
            }
        }
    }

    Rectangle { width: parent.width; height: 1; color: Tema.cizgi; visible: kalanK.visible }
    Column {
        id: kalanK
        visible: (p.kart.kalan || []).length > 0
        width: parent.width; spacing: 4
        Text { text: "Dokunulmayacaklar"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); font.weight: Font.DemiBold }
        Repeater {
            model: p.kart.kalan || []
            delegate: Row {
                required property var modelData
                readonly property bool hassas: modelData.kod === "hassas"
                width: p.width; spacing: 8
                Simge { id: ks; kod: hassas ? Tema.i.kilit : 0; visible: hassas; boyut: 14; color: Tema.turuncu; anchors.verticalCenter: parent.verticalCenter }
                Text { id: kn; text: modelData.neden + "  ·  " + modelData.sayi; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                       font.weight: hassas ? Font.DemiBold : Font.Normal }
                Text { width: parent.width - kn.width - 8 - (hassas ? ks.width + 8 : 0); elide: Text.ElideRight; textFormat: Text.PlainText
                       text: modelData.adlar.join(", ") + (modelData.sayi > modelData.adlar.length ? " ve diğerleri" : "")
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
            }
        }
    }

    Item {
        visible: p.bekliyor
        width: parent.width; height: dugmeler.height
        Text { anchors.left: parent.left; anchors.right: dugmeler.left; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
               wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11)
               text: "Yazarak ya da sesle “uygula” veya “vazgeç” de diyebilirsin." }
        Row {
            id: dugmeler
            anchors.right: parent.right; spacing: 8
            Dugme { yazi: "Vazgeç"; onTiklandi: Asistan.reddet(p.kart.jeton) }
            Dugme { yazi: p.secili > 0 ? "Uygula (" + p.secili + ")" : "Uygula"; birincil: true; etkin: p.secili > 0
                    erisimAdi: "Planı uygula"; onTiklandi: Asistan.onayla(p.kart.jeton) }
        }
    }
}
