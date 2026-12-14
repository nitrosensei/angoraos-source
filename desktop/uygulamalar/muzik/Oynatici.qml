import QtQuick
import QtQuick.Controls.Basic as C
import QtMultimedia
import Angora

// Araç çubuğundaki oynatıcı (macOS Müzik gibi): denetimler · ortada "LCD" (kapak, başlık, ilerleme) · ses, sözler, sıradaki.
Item {
    id: o
    property var ana
    property MediaPlayer oynatici
    readonly property var c: Muzik.calan
    readonly property bool var_: !!c.id
    readonly property real sure: oynatici && oynatici.duration > 0 ? oynatici.duration : (c.sure || 0) * 1000
    property real surukleme: -1
    readonly property real konum: surukleme >= 0 ? surukleme : (oynatici ? oynatici.position : 0)
    height: 52

    component Dugmecik: Item {
        id: d
        property int kod
        property int boyut: 18
        property bool aktif: false
        property bool etkin: true
        property string ipucu: ""
        signal tiklandi
        width: boyut + 14; height: 30
        opacity: etkin ? 1 : 0.35
        Rectangle { anchors.centerIn: parent; width: parent.width; height: 28; radius: 6
                    color: dma.pressed ? Tema.uzerinde : "transparent" }
        Simge { anchors.centerIn: parent; kod: d.kod; boyut: d.boyut
                color: d.aktif ? o.ana.tint : (dma.containsMouse && d.etkin ? Tema.metin : Tema.metin2)
                Behavior on color { ColorAnimation { duration: 120 } } }
        Rectangle { visible: d.aktif; width: 4; height: 4; radius: 2; color: o.ana.tint
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: -1 }
        MouseArea { id: dma; anchors.fill: parent; hoverEnabled: true; enabled: d.etkin; onClicked: d.tiklandi() }
        C.ToolTip.visible: dma.containsMouse && ipucu !== ""
        C.ToolTip.text: ipucu
        C.ToolTip.delay: 700
    }

    // ── Sol: denetimler ─────────────────────────────────────────
    Row {
        id: sol
        anchors.verticalCenter: parent.verticalCenter
        x: 0; spacing: 2
        Dugmecik { kod: 0xF049D; boyut: 17; aktif: Muzik.karisik; ipucu: Muzik.karisik ? "Karıştırma açık" : "Karıştır"; onTiklandi: Muzik.karisikDegistir() }
        Dugmecik { kod: 0xF04AE; boyut: 22; etkin: o.var_; ipucu: "Önceki"; onTiklandi: Muzik.onceki() }
        Dugmecik { kod: Muzik.oynuyor ? 0xF03E4 : 0xF040A; boyut: 30; ipucu: Muzik.oynuyor ? "Duraklat" : "Çal"; onTiklandi: Muzik.oynatDuraklat() }
        Dugmecik { kod: 0xF04AD; boyut: 22; etkin: o.var_ && Muzik.sonrakiVar; ipucu: "Sonraki"; onTiklandi: Muzik.sonraki() }
        Dugmecik { kod: Muzik.tekrar === 2 ? 0xF0458 : 0xF0456; boyut: 17; aktif: Muzik.tekrar > 0
                   ipucu: ["Tekrarla", "Tümünü tekrarla", "Bu şarkıyı tekrarla"][Muzik.tekrar]; onTiklandi: Muzik.tekrarDegistir() }
    }

    // ── Sağ: ses, sözler, sıradaki ──────────────────────────────
    Row {
        id: sag
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Simge { kod: Muzik.ses < 0.01 ? 0xF0581 : Muzik.ses < 0.5 ? 0xF057F : 0xF057E; boyut: 16; color: Tema.metin2
                anchors.verticalCenter: parent.verticalCenter; width: 22
                MouseArea { anchors.fill: parent; onClicked: Muzik.sesAyarla(Muzik.ses > 0.01 ? 0 : 0.6) } }
        Kaydirici { id: ses; width: o.width > 820 ? 92 : 64; anchors.verticalCenter: parent.verticalCenter; deger: Muzik.ses
                    onSurukleniyor: (v) => Muzik.sesAyarla(v); onBirakildi: (v) => Muzik.sesAyarla(v) }
        Item { width: 10; height: 1 }
        Dugmecik { kod: 0xF1022 /* comment-quote-outline */; boyut: 17; aktif: o.ana.panel === "soz"; etkin: o.var_; ipucu: "Sözler"
                   onTiklandi: o.ana.panel = o.ana.panel === "soz" ? "" : "soz" }
        Dugmecik { kod: 0xF0279 /* liste */; boyut: 18; aktif: o.ana.panel === "kuyruk"; ipucu: "Sıradaki"
                   onTiklandi: o.ana.panel = o.ana.panel === "kuyruk" ? "" : "kuyruk" }
    }

    // ── Orta: LCD ───────────────────────────────────────────────
    Rectangle {
        id: lcd
        readonly property real bos: o.width - sol.width - sag.width - 36
        width: Math.max(220, Math.min(520, bos)); height: 40
        x: sol.width + 18 + Math.max(0, (bos - width) / 2)
        anchors.verticalCenter: parent.verticalCenter
        radius: 7
        color: Tema.koyu ? "#2A2A2D" : "#ECECEE"
        border.color: Tema.koyu ? "#3A3A3D" : "#DDDDE0"
        clip: true
        HoverHandler { id: lcdUzerinde }

        // Boşken Angora notası
        Simge { visible: !o.var_; anchors.centerIn: parent; kod: 0xF0387; boyut: 20; color: Tema.metin3 }

        Kapak {
            id: lcdKapak
            visible: o.var_
            x: 0; y: 0; width: 40; height: 40; yaricap: 6
            kaynak: o.c.kapak || ""
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (o.c.anahtar) o.ana.albumAc(o.c.anahtar) }
        }
        Column {
            visible: o.var_
            anchors.left: lcdKapak.right; anchors.leftMargin: 10; anchors.right: begen.left; anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: -2
            spacing: 0
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                   text: o.c.baslik || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
            Item {
                width: parent.width; height: 15
                Text { id: altSatir; anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(implicitWidth, parent.width)
                       elide: Text.ElideRight; visible: !lcdUzerinde.hovered
                       text: (o.c.sanatci || "") + (o.c.album ? " — " + o.c.album : ""); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                Text { visible: lcdUzerinde.hovered; anchors.left: parent.left; text: o.ana.sureYaz(o.konum / 1000)
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 10; font.features: { "tnum": 1 } }
                Text { visible: lcdUzerinde.hovered; anchors.right: parent.right; text: "-" + o.ana.sureYaz(Math.max(0, o.sure - o.konum) / 1000)
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 10; font.features: { "tnum": 1 } }
                Text { visible: lcdUzerinde.hovered; anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(implicitWidth, parent.width - 90)
                       elide: Text.ElideRight; text: o.c.sanatci || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
            }
        }
        Simge {
            id: begen
            visible: o.var_
            anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: -2
            kod: o.c.begeni ? 0xF02D1 : 0xF02D5; boyut: 15
            color: o.c.begeni ? o.ana.tint : Tema.metin3
            opacity: o.c.begeni || lcdUzerinde.hovered ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 120 } }
            MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: Muzik.begen(o.c.id, !o.c.begeni) }
        }
        // İlerleme: altta ince çizgi; üstüne gelince kalınlaşır ve sürüklenir
        Item {
            id: yol
            visible: o.var_
            anchors.left: lcdKapak.right; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 10
            readonly property real oran: o.sure > 0 ? Math.min(1, o.konum / o.sure) : 0
            Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        height: lcdUzerinde.hovered || ima.pressed ? 4 : 2; color: Tema.koyu ? "#48484B" : "#D2D2D6"
                        Behavior on height { NumberAnimation { duration: 120 } } }
            Rectangle { anchors.left: parent.left; anchors.bottom: parent.bottom
                        height: lcdUzerinde.hovered || ima.pressed ? 4 : 2; width: parent.width * yol.oran
                        color: Tema.koyu ? "#C7C7CC" : "#8E8E93"
                        Behavior on height { NumberAnimation { duration: 120 } } }
            MouseArea {
                id: ima
                anchors.fill: parent; anchors.topMargin: -4
                cursorShape: Qt.PointingHandCursor
                function oran(m) { return Math.max(0, Math.min(1, m.x / width)) }
                onPressed: (m) => o.surukleme = oran(m) * o.sure
                onPositionChanged: (m) => { if (pressed) o.surukleme = oran(m) * o.sure }
                onReleased: { Muzik.konumaGit(Math.round(o.surukleme)); o.surukleme = -1 }
                onCanceled: o.surukleme = -1
            }
        }
    }
}
