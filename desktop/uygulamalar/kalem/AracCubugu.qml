import QtQuick
import Angora

// Yüzen araç çubuğu: soldaki tutamaktan sürüklenir (yeri hatırlanır). Menüler çubuk ekranın alt yarısındaysa
// üstünde, üst yarısındaysa altında açılır. Düğmeler dokunmatik tahtada parmakla basılacak büyüklükte (44 px).
Item {
    id: c
    property var tuval
    signal geometriDegisti
    readonly property real kenar: 12
    readonly property bool menuUstte: y + height / 2 > (tuval ? tuval.height / 2 : 0)
    width: govde.width
    height: govde.height
    x: ka.cubukKonum.x < 0 ? Math.round(((tuval ? tuval.width : 0) - width) / 2)
                           : Math.max(kenar, Math.min(ka.cubukKonum.x, (tuval ? tuval.width : 0) - width - kenar))
    y: ka.cubukKonum.y < 0 ? (tuval ? tuval.height : 0) - height - 36
                           : Math.max(kenar, Math.min(ka.cubukKonum.y, (tuval ? tuval.height : 0) - height - kenar))
    onXChanged: geometriDegisti()
    onYChanged: geometriDegisti()
    onWidthChanged: geometriDegisti()
    onVisibleChanged: geometriDegisti()

    // Giriş bölgesi (pencere koordinatı): çubuk + açık menü + bildirim
    function girdiAlani() {
        var x0 = x, y0 = y, x1 = x + width, y1 = y + height
        var ekler = [menu, bildiri]
        for (var i = 0; i < ekler.length; i++) {
            var e = ekler[i]
            if (!e.visible) continue
            x0 = Math.min(x0, x + e.x); y0 = Math.min(y0, y + e.y)
            x1 = Math.max(x1, x + e.x + e.width); y1 = Math.max(y1, y + e.y + e.height)
        }
        return Qt.rect(x0 - 4, y0 - 4, x1 - x0 + 8, y1 - y0 + 8)
    }

    readonly property color zemin: Tema.koyu ? "#F21E1E21" : "#F7FBFBFD"
    component Kart: Rectangle {
        radius: 14
        color: c.zemin
        border.width: 1; border.color: Tema.koyu ? "#30FFFFFF" : "#1F000000"
    }
    component Ayrac: Rectangle { width: 1; height: 28; anchors.verticalCenter: parent ? parent.verticalCenter : undefined; color: Tema.cizgi }
    component AracDugme: Rectangle {
        id: d
        property int kod
        property bool secili: false
        property bool etkin: true
        property string ipucu: ""
        property bool okVar: false
        signal tiklandi
        width: 44; height: 44; radius: 10
        color: secili ? Tema.secimSoluk : (fa.containsMouse && etkin ? Tema.uzerinde : "transparent")
        opacity: etkin ? 1 : 0.35
        Accessible.role: Accessible.Button
        Accessible.name: ipucu
        Simge { anchors.centerIn: parent; kod: d.kod; boyut: 24; color: d.secili ? Tema.vurgu : Tema.metin }
        Simge { visible: d.okVar; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 2
                kod: 0xF0140; boyut: 12; color: Tema.metin2 }
        MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; enabled: d.etkin; onClicked: d.tiklandi() }
        // Basılı tutunca / üzerinde durunca ne olduğu
        Rectangle {
            visible: fa.containsMouse && ipucuZaman.dolu && d.ipucu !== ""
            y: c.menuUstte ? -height - 8 : parent.height + 8
            anchors.horizontalCenter: parent.horizontalCenter
            width: it.implicitWidth + 16; height: 24; radius: 6
            color: Tema.koyu ? "#EE2C2C2E" : "#F7FFFFFF"; border.color: Tema.cizgi
            Text { id: it; anchors.centerIn: parent; text: d.ipucu; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12 }
        }
        Timer { id: ipucuZaman; property bool dolu: false; interval: 700; running: fa.containsMouse; onRunningChanged: if (!running) dolu = false; onTriggered: dolu = true }
    }
    component MenuSatiri: Rectangle {
        id: m
        property string yazi
        property int kod: 0
        property bool secili: false
        signal tiklandi
        width: 260; height: 40; radius: 8
        color: ma.containsMouse ? Tema.uzerinde : "transparent"
        Row {
            anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
            Simge { kod: m.kod; boyut: 20; color: Tema.metin2; visible: m.kod !== 0; anchors.verticalCenter: parent.verticalCenter }
            Text { text: m.yazi; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; anchors.verticalCenter: parent.verticalCenter }
        }
        Simge { visible: m.secili; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                kod: 0xF012C; boyut: 18; color: Tema.vurgu }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: m.tiklandi() }
    }

    // ── Çubuk ──────────────────────────────────────────────────
    Kart {
        id: govde
        width: satir.width + 16
        height: 60
        Row {
            id: satir
            x: 8; anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            // Tutamak
            Rectangle {
                width: 22; height: 44; radius: 8; anchors.verticalCenter: parent.verticalCenter
                color: tut.pressed ? Tema.uzerinde : "transparent"
                Simge { anchors.centerIn: parent; kod: 0xF01DD; boyut: 20; color: Tema.metin3 }
                MouseArea {
                    id: tut
                    anchors.fill: parent
                    cursorShape: Qt.SizeAllCursor
                    property point bas
                    onPressed: (m) => { bas = Qt.point(m.x, m.y); ka.acikMenu = "" }
                    onPositionChanged: (m) => {
                        if (!pressed) return
                        var p = mapToItem(c.tuval.contentItem, m.x, m.y)
                        ka.cubukKonum = Qt.point(p.x - bas.x - parent.x - satir.x, p.y - bas.y - parent.y - (govde.height - parent.height) / 2)
                    }
                }
            }
            AracDugme { kod: 0xF01BD; ipucu: "İmleç (Esc): alttaki uygulamaları kullan"; secili: ka.arac === "imlec"; onTiklandi: ka.aracSec("imlec") }
            AracDugme { kod: 0xF03EB; ipucu: "Kalem"; secili: ka.arac === "kalem"; onTiklandi: ka.aracSec("kalem") }
            AracDugme { kod: 0xF0652; ipucu: "Fosforlu kalem"; secili: ka.arac === "fosforlu"; onTiklandi: ka.aracSec("fosforlu") }
            AracDugme { kod: 0xF01FE; ipucu: "Silgi (dokunduğu çizgiyi siler)"; secili: ka.arac === "silgi"; onTiklandi: ka.aracSec("silgi") }
            AracDugme {
                kod: (ka.sekiller.filter(function (s) { return s.k === ka.sekil })[0] || ka.sekiller[1]).simge
                ipucu: "Şekiller"; okVar: true
                secili: ["cizgi", "ok", "dikdortgen", "elips"].indexOf(ka.arac) >= 0
                onTiklandi: { if (!secili) ka.aracSec(ka.sekil); ka.menu("sekil") }
            }
            AracDugme { kod: 0xF0284; ipucu: "Metin"; secili: ka.arac === "metin"; onTiklandi: ka.aracSec("metin") }
            Item { width: 6; height: 1 }
            Ayrac { }
            Item { width: 6; height: 1 }
            AracDugme {
                ipucu: "Renk"; secili: ka.acikMenu === "renk"; onTiklandi: ka.menu("renk")
                Rectangle { anchors.centerIn: parent; width: 26; height: 26; radius: 13; color: ka.renk
                            border.width: 2; border.color: Tema.koyu ? "#60FFFFFF" : "#30000000" }
            }
            AracDugme {
                ipucu: "Kalınlık"; secili: ka.acikMenu === "kalinlik"; onTiklandi: ka.menu("kalinlik")
                Rectangle { anchors.centerIn: parent; width: 4 + ka.kalinlikSira * 5; height: width; radius: width / 2; color: Tema.metin }
            }
            Item { width: 6; height: 1 }
            Ayrac { }
            Item { width: 6; height: 1 }
            AracDugme { kod: 0xF054C; ipucu: "Geri al (Ctrl+Z)"; etkin: Kalem.geriVar; onTiklandi: Kalem.geriAl() }
            AracDugme { kod: 0xF044E; ipucu: "Yinele (Ctrl+Y)"; etkin: Kalem.yineleVar; onTiklandi: Kalem.yinele() }
            AracDugme { kod: 0xF05E9; ipucu: "Sayfayı temizle"; onTiklandi: Kalem.temizle() }
            Item { width: 6; height: 1 }
            Ayrac { }
            Item { width: 6; height: 1 }
            AracDugme { kod: 0xF0890; ipucu: "Zemin: ekran, beyaz tahta, kara tahta…"; secili: ka.acikMenu === "zemin"; okVar: true; onTiklandi: ka.menu("zemin") }
            AracDugme {
                ipucu: "Sayfalar (PgUp / PgDn)"; secili: ka.acikMenu === "sayfa"; onTiklandi: ka.menu("sayfa")
                Text { anchors.centerIn: parent; text: (Kalem.sayfa + 1) + "/" + Kalem.sayfaSayisi; color: Tema.metin
                       font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold; font.features: { "tnum": 1 } }
            }
            AracDugme { kod: 0xF04C8; ipucu: "Spot ışığı"; secili: ka.arac === "spot"; onTiklandi: ka.aracSec(ka.arac === "spot" ? "kalem" : "spot") }
            AracDugme { kod: 0xF00AC; ipucu: "Perde"; secili: ka.arac === "perde"; onTiklandi: ka.aracSec(ka.arac === "perde" ? "kalem" : "perde") }
            Item { width: 6; height: 1 }
            Ayrac { }
            Item { width: 6; height: 1 }
            AracDugme { kod: 0xF0193; ipucu: "Kaydet (Resimler/Kalem)"; secili: ka.acikMenu === "kaydet"; onTiklandi: ka.menu("kaydet") }
            AracDugme { kod: 0xF0209; ipucu: "Gizle (Meta+Shift+P ile geri gelir)"; onTiklandi: { ka.acikMenu = ""; ka.gorunur = false } }
            AracDugme { kod: 0xF0156; ipucu: "Kapat"; onTiklandi: ka.kapat() }
        }
    }

    // ── Menü ───────────────────────────────────────────────────
    Kart {
        id: menu
        visible: ka.acikMenu !== ""
        width: icerik.width + 20
        height: icerik.height + 20
        x: Math.max(-c.x + 8, Math.min((c.width - width) / 2, (c.tuval ? c.tuval.width : 0) - c.x - width - 8))
        y: c.menuUstte ? -height - 10 : c.height + 10
        onVisibleChanged: c.geometriDegisti()
        onWidthChanged: c.geometriDegisti()
        onHeightChanged: c.geometriDegisti()
        Column {        // görünmeyen bölümler boyuta katılmaz
            id: icerik
            x: 10; y: 10

            Row {
                visible: ka.acikMenu === "sekil"; spacing: 4
                Repeater { model: ka.sekiller
                    AracDugme { required property var modelData; kod: modelData.simge; ipucu: modelData.ad
                                secili: ka.arac === modelData.k; onTiklandi: ka.aracSec(modelData.k) } }
            }
            Grid {
                visible: ka.acikMenu === "renk"; columns: 6; spacing: 8
                Repeater { model: ka.renkler
                    Rectangle {
                        required property var modelData
                        width: 38; height: 38; radius: 19; color: modelData
                        border.width: Qt.colorEqual(ka.renk, modelData) ? 3 : 1
                        border.color: Qt.colorEqual(ka.renk, modelData) ? Tema.vurgu : (Tema.koyu ? "#50FFFFFF" : "#30000000")
                        MouseArea { anchors.fill: parent; onClicked: { ka.renk = parent.modelData; ka.acikMenu = ""
                                                                      if (!ka.cizimAraci || ka.arac === "silgi") ka.aracSec("kalem") } }
                    }
                }
            }
            Row {
                visible: ka.acikMenu === "kalinlik"; spacing: 6
                Repeater { model: 4
                    Rectangle {
                        required property int index
                        width: 52; height: 52; radius: 10
                        color: ka.kalinlikSira === index ? Tema.secimSoluk : "transparent"
                        Rectangle { anchors.centerIn: parent; width: ka.kalinliklar[parent.index] + 2; height: width; radius: width / 2; color: Tema.metin }
                        MouseArea { anchors.fill: parent; onClicked: { ka.kalinlikSira = parent.index; ka.acikMenu = "" } }
                    }
                }
            }
            Column {
                visible: ka.acikMenu === "zemin"
                Repeater { model: ka.zeminler
                    MenuSatiri { required property var modelData; yazi: modelData.ad; secili: Kalem.zemin === modelData.k
                                 kod: modelData.k === "ekran" ? 0xF0379 : modelData.k === "kara" ? 0xF0890 : modelData.k === "kareli" ? 0xF02C1 : 0xF0219
                                 onTiklandi: ka.zeminSec(modelData.k) } }
            }
            Column {
                visible: ka.acikMenu === "sayfa"; spacing: 8
                Row {
                    spacing: 8
                    ListView {
                        id: sayfalar
                        width: Math.min(count * 168, 168 * 4); height: 110
                        orientation: ListView.Horizontal; spacing: 8; clip: true
                        model: Kalem.sayfaSayisi
                        currentIndex: Kalem.sayfa
                        onVisibleChanged: if (visible) positionViewAtIndex(Kalem.sayfa, ListView.Contain)
                        delegate: Rectangle {
                            required property int index
                            width: 160; height: 110; radius: 8
                            color: "transparent"
                            border.width: Kalem.sayfa === index ? 3 : 1
                            border.color: Kalem.sayfa === index ? Tema.vurgu : Tema.cizgi
                            Image { anchors.fill: parent; anchors.margins: 4; anchors.bottomMargin: 22; fillMode: Image.PreserveAspectFit
                                    cache: false; asynchronous: true; sourceSize.width: 240
                                    source: sayfalar.visible ? "image://kalem/" + index + "/" + Kalem.surum : "" }
                            Text { anchors.bottom: parent.bottom; anchors.bottomMargin: 4; anchors.horizontalCenter: parent.horizontalCenter
                                   text: (index + 1) + " · " + ((ka.zeminler.filter(function (z) { return z.k === Kalem.sayfaZeminleri[index] })[0] || {}).ad || "")
                                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                            MouseArea { anchors.fill: parent; onClicked: Kalem.sayfaSec(parent.index) }
                            Rectangle {
                                anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 4
                                width: 22; height: 22; radius: 11; color: "#CC000000"
                                Simge { anchors.centerIn: parent; kod: 0xF0156; boyut: 14; color: "white" }
                                MouseArea { anchors.fill: parent; onClicked: Kalem.sayfaSil(parent.parent.index) }
                            }
                        }
                    }
                    Rectangle {
                        width: 70; height: 110; radius: 8; color: ea.containsMouse ? Tema.uzerinde : "transparent"; border.color: Tema.cizgi
                        opacity: Kalem.sayfaSayisi < Kalem.enCokSayfa ? 1 : 0.4
                        Column { anchors.centerIn: parent; spacing: 4
                            Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF0415; boyut: 26; color: Tema.metin }
                            Text { text: "Yeni sayfa"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                        MouseArea { id: ea; anchors.fill: parent; hoverEnabled: true
                                    onClicked: { Kalem.sayfaEkle(Kalem.zemin === "ekran" ? "beyaz" : Kalem.zemin); if (!ka.cizimAraci) ka.aracSec("kalem") } }
                    }
                }
            }
            Column {
                visible: ka.acikMenu === "kaydet"
                MenuSatiri { kod: 0xF021F; yazi: "Bu sayfayı resim olarak (PNG)"; onTiklandi: ka.pngKaydet() }
                MenuSatiri { kod: 0xF0226; yazi: "Tüm sayfaları PDF olarak"; onTiklandi: ka.pdfKaydet() }
                MenuSatiri { kod: 0xF0770; yazi: "Kalem klasörünü aç"; onTiklandi: { ka.acikMenu = ""; Kalem.klasoruAc(ka.sonDosya) } }
                Text { width: 260; wrapMode: Text.WordWrap; leftPadding: 10; topPadding: 4
                       text: "PDF'de “Ekranın üstü” sayfaları beyaz zeminle kaydedilir; ekranla birlikte kaydetmek için resmi kullanın."
                       color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
            }
            Column {
                visible: ka.acikMenu === "kapat"; spacing: 10
                Text { width: 300; wrapMode: Text.WordWrap; text: "Çizimler kaydedilmedi. Kapatırsanız silinir."
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                Row { spacing: 8
                    Dugme { yazi: "PDF Kaydet"; onTiklandi: ka.pdfKaydet() }
                    Dugme { yazi: "Sil ve Kapat"; tehlike: true; onTiklandi: Uyg.cik() }
                    Dugme { yazi: "Vazgeç"; birincil: true; onTiklandi: ka.acikMenu = "" } }
            }
        }
    }

    // ── Bildirim (kaydedildi / hata) ───────────────────────────
    Kart {
        id: bildiri
        visible: ka.bildiri !== "" && ka.acikMenu === ""
        width: br.width + 24; height: 44
        x: (c.width - width) / 2
        y: c.menuUstte ? -height - 10 : c.height + 10
        onVisibleChanged: c.geometriDegisti()
        Row {
            id: br
            anchors.centerIn: parent; spacing: 12
            Text { anchors.verticalCenter: parent.verticalCenter; text: ka.bildiri; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
            Text { visible: ka.sonDosya !== ""; anchors.verticalCenter: parent.verticalCenter; text: "Klasörü Aç"; color: Tema.vurgu
                   font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                   MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: { Kalem.klasoruAc(ka.sonDosya); ka.bildiri = "" } } }
        }
    }
}
