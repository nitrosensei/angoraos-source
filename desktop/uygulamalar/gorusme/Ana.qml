import QtQuick
import QtQuick.Window
import Angora

// Görüşme penceresi: bağlı telefondaki arama. Gelen arama bildirimine ya da görüşme kartına tıklayınca açılır.
Pencere {
    id: p
    title: "Görüşme"
    baslikGoster: false
    kayitAdi: ""
    width: 360; height: 600
    minimumWidth: 320; minimumHeight: 520
    ustYukseklik: 44

    readonly property bool caliyor: Gorusme.durum === "caliyor"
    readonly property bool suruyor: Gorusme.durum === "suruyor"
    property string panel: ""            // "", "giris", "cikis"
    property bool bitti: false

    function sureYazi(s) {
        var i = function (n) { return (n < 10 ? "0" : "") + n }
        return (s >= 3600 ? Math.floor(s / 3600) + ":" + i(Math.floor(s / 60) % 60) : Math.floor(s / 60)) + ":" + i(s % 60)
    }
    onClosing: Gorusme.birak()
    Connections { target: Gorusme; function onBitti() { p.bitti = true; p.panel = ""; kapan.start() } }
    Timer { id: kapan; interval: 1400; onTriggered: { p.close(); Uyg.cik() } }
    Connections { target: Uyg; function onIstendi() { p.bitti = false; kapan.stop() } }

    component Yuvarlak: Column {
        id: y
        property int simge: 0
        property string yazi: ""
        property color renk: Tema.koyu ? "#2AFFFFFF" : "#14000000"
        property color simgeRenk: Tema.metin
        property int cap: 56
        signal tiklandi()
        spacing: 7
        width: 88
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: y.cap; height: y.cap; radius: y.cap / 2
            color: y.renk
            scale: ma.pressed ? 0.94 : 1
            Behavior on scale { NumberAnimation { duration: Tema.sure(90) } }
            border.width: y.activeFocus ? 2 : 0; border.color: Tema.vurgu
            Rectangle { anchors.fill: parent; radius: parent.radius; color: ma.containsMouse ? Tema.uzerinde : "transparent" }
            Simge { anchors.centerIn: parent; kod: y.simge; boyut: 24; color: y.simgeRenk }
            MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: y.tiklandi() }
        }
        activeFocusOnTab: true
        Keys.onReturnPressed: y.tiklandi()
        Keys.onSpacePressed: y.tiklandi()
        Accessible.role: Accessible.Button
        Accessible.name: y.yazi
        Accessible.onPressAction: y.tiklandi()
        Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
            text: y.yazi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
        }
    }

    Item {
        anchors.fill: parent

        Column {
            id: kimlik
            anchors.horizontalCenter: parent.horizontalCenter
            y: 18
            width: parent.width - 40
            spacing: 6
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 124; height: 124
                Rectangle {     // çalarken nabız
                    anchors.centerIn: parent
                    width: 124; height: 124; radius: 62; color: "transparent"
                    border.width: 2; border.color: Tema.yesil
                    visible: p.caliyor
                    SequentialAnimation on scale { running: p.caliyor && Tema.sure(100) > 0; loops: Animation.Infinite
                        NumberAnimation { from: 0.9; to: 1.12; duration: 900; easing.type: Easing.OutCubic }
                        PauseAnimation { duration: 300 } }
                }
                ProfilResmi { anchors.centerIn: parent; boyut: 108; kaynak: Gorusme.foto; ad: Gorusme.ad }
            }
            Item { width: 1; height: 4 }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                text: Gorusme.ad; textFormat: Text.PlainText
                color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.DemiBold
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter
                text: p.bitti ? "Görüşme bitti" : p.caliyor ? "Gelen arama" : p.suruyor ? p.sureYazi(Gorusme.sure)
                      : Gorusme.durum === "beklemede" ? "Beklemede" : Gorusme.durum === "araniyor" ? "Aranıyor…" : "Bağlanıyor…"
                color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14; font.features: { "tnum": 1 }
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                visible: p.suruyor && !Gorusme.sesBurada
                text: "Ses telefonda. Buradan yalnızca kapatabilirsiniz."
                color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12
            }
        }

        // Aygıt seçimi: seçince görüşme hemen o aygıta geçer
        Rectangle {
            visible: p.panel !== ""
            anchors { left: parent.left; right: parent.right; bottom: dugmeler.top; margins: 16; bottomMargin: 14 }
            height: Math.min(aygitlar.height + 12, dugmeler.y - 40)
            radius: 12; color: Tema.yuzey; border.width: 1; border.color: Tema.cizgi
            z: 2; clip: true
            Flickable {
                anchors.fill: parent; anchors.margins: 6
                contentHeight: aygitlar.height; boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: aygitlar
                    width: parent.width
                    Text {
                        visible: p.panel === "giris" && Gorusme.cikislar.some(function (c) { return c.bt && c.varsayilan })
                        width: parent.width; leftPadding: 10; rightPadding: 10; topPadding: 6; bottomPadding: 6; wrapMode: Text.Wrap
                        text: "Telefon görüşmesinde Bluetooth kulaklığın mikrofonu kullanılamıyor; sesiniz buradaki mikrofondan gider."
                        color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                    }
                    Repeater {
                        model: p.panel === "giris" ? Gorusme.girisler : p.panel === "cikis" ? Gorusme.cikislar : []
                        delegate: Rectangle {
                            required property var modelData
                            width: aygitlar.width; height: 38; radius: 8
                            color: am.containsMouse ? Tema.uzerinde : "transparent"
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: modelData.ad
                            Accessible.checked: modelData.varsayilan
                            Row {
                                anchors.fill: parent; anchors.leftMargin: 10; spacing: 10
                                Simge { anchors.verticalCenter: parent.verticalCenter; boyut: 17
                                        kod: modelData.bt ? Tema.i.kulaklik : p.panel === "giris" ? Tema.i.mikrofon : Tema.i.hoparlor }
                                Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 74; elide: Text.ElideRight
                                       text: modelData.ad; textFormat: Text.PlainText; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                                Simge { anchors.verticalCenter: parent.verticalCenter; visible: modelData.varsayilan; kod: Tema.i.tik; boyut: 16; color: Tema.vurgu }
                            }
                            MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: { Gorusme.aygitSec(modelData.id); p.panel = "" } }
                        }
                    }
                }
            }
        }

        Column {
            id: dugmeler
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: 26
            width: parent.width - 32
            spacing: 22
            Row {
                visible: p.suruyor && Gorusme.sesBurada
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10
                Text { anchors.verticalCenter: parent.verticalCenter; text: "Karşının sesi"
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                Kaydirici { width: 190; solSimge: Tema.i.sesAz; sagSimge: Tema.i.ses; deger: Gorusme.duzey
                            onBirakildi: (d) => Gorusme.duzeyAyarla(d) }
            }
            Row {
                visible: p.suruyor && Gorusme.sesBurada
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                Yuvarlak { simge: Gorusme.sessiz ? Tema.i.mikrofonYok : Tema.i.mikrofon; yazi: Gorusme.sessiz ? "Sesi aç" : "Sessize al"
                           renk: Gorusme.sessiz ? "#FFFFFF" : (Tema.koyu ? "#2AFFFFFF" : "#14000000")
                           simgeRenk: Gorusme.sessiz ? "#1D1D1F" : Tema.metin
                           onTiklandi: Gorusme.sessizDegistir() }
                Yuvarlak { simge: Tema.i.kulaklik; yazi: "Mikrofon ▾"
                           renk: p.panel === "giris" ? Tema.vurgu : (Tema.koyu ? "#2AFFFFFF" : "#14000000")
                           onTiklandi: p.panel = p.panel === "giris" ? "" : "giris" }
                Yuvarlak { simge: Tema.i.hoparlor; yazi: "Hoparlör ▾"
                           renk: p.panel === "cikis" ? Tema.vurgu : (Tema.koyu ? "#2AFFFFFF" : "#14000000")
                           onTiklandi: p.panel = p.panel === "cikis" ? "" : "cikis" }
            }
            Row {
                visible: !p.bitti
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 48
                Yuvarlak { visible: p.caliyor || Gorusme.bitirilebilir; simge: 0xF03F5; cap: 64
                           renk: "#D92D20"; simgeRenk: "white"; yazi: p.caliyor ? "Reddet" : "Kapat"
                           onTiklandi: Gorusme.kapat() }
                Yuvarlak { visible: p.caliyor && Gorusme.gelen; simge: 0xF03F2; cap: 64
                           renk: "#1E8E3E"; simgeRenk: "white"; yazi: "Yanıtla"
                           onTiklandi: Gorusme.yanitla() }
            }
        }
    }
}
