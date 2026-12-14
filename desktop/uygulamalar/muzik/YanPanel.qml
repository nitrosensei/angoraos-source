import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Sağdan açılan panel: "Sıradaki" (çalma sırası) ya da "Sözler".
Rectangle {
    id: yp
    property var ana
    property string kip: ""                       // kuyruk | soz
    readonly property var c: Muzik.calan
    property string sozMetni: ""
    function sozYukle() { sozMetni = c.id !== undefined ? Muzik.sozler(c.id) : "" }
    onKipChanged: if (kip === "soz") sozYukle()
    Connections { target: Muzik; function onCalanDegisti() { if (yp.kip === "soz") yp.sozYukle() } }
    color: Tema.koyu ? "#242426" : "#FAFAFC"
    Rectangle { width: 1; height: parent.height; color: Tema.cizgi }
    MouseArea { anchors.fill: parent }           // tıklamalar alttaki sayfaya geçmesin

    Item {
        id: bas
        width: parent.width; height: 50
        Text { x: 20; anchors.verticalCenter: parent.verticalCenter; text: yp.kip === "soz" ? "Sözler" : "Sıradaki"
               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 4
            Text { visible: yp.kip === "kuyruk" && Muzik.kuyrukModeli.sayi > 0; text: "Temizle"; color: yp.ana.tint; font.family: Tema.yazi
                   font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter; rightPadding: 6
                   MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Muzik.kuyruguTemizle() } }
            SimgeDugme { kod: 0xF0156; boyut: 16; onTiklandi: yp.ana.panel = "" }
        }
    }

    // ── Sıradaki ───────────────────────────────────────────────
    ListView {
        id: kl
        visible: yp.kip === "kuyruk"
        anchors.top: bas.bottom; anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: 12; anchors.rightMargin: 12
        clip: true
        model: Muzik.kuyrukModeli
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { policy: kl.contentHeight > kl.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
        header: Column {
            width: kl.width; spacing: 6
            visible: !!yp.c.id
            height: visible ? implicitHeight + 14 : 0
            Text { text: "ŞİMDİ ÇALIYOR"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.5; leftPadding: 6 }
            SarkiSatiri { width: parent.width; ana: yp.ana; sarki: yp.c; altyazi: (yp.c.sanatci || "") + (yp.c.album ? " · " + yp.c.album : ""); onCal: Muzik.oynatDuraklat() }
            Item { width: 1; height: 8 }
            Row {
                spacing: 6; leftPadding: 6
                Text { text: Muzik.kuyrukModeli.sayi > 0 ? "SIRADAKİ" : ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.5 }
                Text { visible: Muzik.karisik && Muzik.kuyrukModeli.sayi > 0; text: "· KARIŞIK"; color: yp.ana.tint; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
            }
        }
        delegate: SarkiSatiri {
            required property var veri
            width: kl.width; ana: yp.ana; sarki: veri; kaldirilir: true
            onCal: Muzik.kuyruktanCal(veri.sira)
            onKaldir: Muzik.kuyruktanCikar(veri.sira)
        }
        footer: Column {
            width: kl.width; topPadding: 40; spacing: 6
            visible: Muzik.kuyrukModeli.sayi === 0
            Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF0279; boyut: 34; color: Tema.metin3 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Sırada şarkı yok"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12
                   text: "Bir şarkıya sağ tıklayıp “Sıradaki Olarak Çal”ı seçin." }
        }
    }

    // ── Sözler ─────────────────────────────────────────────────
    Flickable {
        id: sf
        visible: yp.kip === "soz"
        anchors.top: bas.bottom; anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        contentHeight: sozC.height + 40
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { policy: sf.contentHeight > sf.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
        Column {
            id: sozC
            x: 22; width: sf.width - 44; spacing: 14; topPadding: 6
            Text { visible: yp.sozMetni !== ""; width: parent.width; text: yp.sozMetni; wrapMode: Text.WordWrap
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 21; font.weight: Font.Bold; lineHeight: 1.3 }
            Column {
                visible: yp.sozMetni === ""
                width: parent.width; spacing: 6; topPadding: 60
                Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF1022; boyut: 34; color: Tema.metin3 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: yp.c.id !== undefined ? "Bu şarkının sözleri yok" : "Çalan şarkı yok"
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12
                       text: "Sözler dosyaya gömülüyse ya da şarkının yanında aynı adlı .lrc dosyası varsa burada görünür." }
            }
        }
    }
}
