import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Fotoğraf bilgisi: tarih, dosya, kamera ve çekim ayarları (EXIF), çözünürlük, boyut, konum (GPS koordinatı),
// albümler. Geniş pencerede sağda panel, dar pencerede (dikey tablet) alttan açılan sayfa.
Rectangle {
    id: b
    property var v_: null
    property string yol: ""
    property bool acik: false
    property var d: ({})
    readonly property bool genis: v_ && v_.width >= 820
    function ac() { acik = true; yenile() }
    function kapat() { acik = false }
    function degistir() { acik ? kapat() : ac() }
    function yenile() { if (acik && yol) d = Fotograflar.bilgi(yol) }
    onYolChanged: yenile()
    Connections { target: Fotograflar; function onKaydedildi() { b.yenile() } function onAlbumlerDegisti() { b.yenile() } }

    z: 4
    color: Tema.koyu ? "#F2232325" : "#F7FFFFFF"
    radius: genis ? 14 : 18
    border.color: Tema.cizgi
    width: genis ? 340 : (v_ ? v_.width : 0)
    height: genis ? (v_ ? v_.height - v_.ustH - 16 - 64 : 0) : (v_ ? Math.min(v_.height * 0.58, sutun.height + 60) : 0)
    x: genis ? (v_ ? v_.width - width - (acik ? 10 : -width - 20) : 0) : 0
    y: genis ? (v_ ? v_.ustH + 8 : 0) : (v_ ? v_.height - (acik ? height - 18 : -10) : 0)
    visible: acik || xAnim.running || yAnim.running
    Behavior on x { NumberAnimation { id: xAnim; duration: Tema.sure(240); easing.type: Easing.OutCubic } }
    Behavior on y { NumberAnimation { id: yAnim; duration: Tema.sure(260); easing.type: Easing.OutCubic } }
    MouseArea { anchors.fill: parent }          // altındaki fotoğrafa dokunuş geçmesin

    // Dar kipte tutamaç: aşağı çekince kapanır
    Rectangle { visible: !b.genis; width: 40; height: 5; radius: 2.5; color: Tema.metin3; anchors.horizontalCenter: parent.horizontalCenter; y: 8 }
    DragHandler { enabled: !b.genis; target: null; yAxis.enabled: true; xAxis.enabled: false
                  onActiveChanged: if (!active && translation.y > 50) b.kapat() }

    component Baslik: Text { color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold; topPadding: 6 }
    component Deger: Text { width: parent.width; wrapMode: Text.Wrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14 }

    Flickable {
        anchors.fill: parent; anchors.topMargin: b.genis ? 14 : 22; anchors.bottomMargin: 14
        contentHeight: sutun.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: sutun
            x: 18; width: parent.width - 36
            spacing: 6
            Row {
                width: parent.width
                Column {
                    width: parent.width - kapatD.width
                    Text { text: (b.d.gun || "") + ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold }
                    Text { text: b.d.tarih || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                }
                SimgeDugme { id: kapatD; kod: 0xF0156; onTiklandi: b.kapat(); ad: "Bilgiyi kapat" }
            }
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            // Kamera kartı (EXIF varsa)
            Rectangle {
                visible: !!(b.d.model || b.d.marka)
                width: parent.width; height: kk.height + 20; radius: 10
                color: Tema.koyu ? "#2E2E31" : "#EFEFF3"
                Column {
                    id: kk
                    x: 12; y: 10; width: parent.width - 24; spacing: 4
                    Text { width: parent.width; elide: Text.ElideRight; text: b.d.model || b.d.marka || ""; color: Tema.metin
                           font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                    Text { visible: !!b.d.objektif; width: parent.width; wrapMode: Text.Wrap; text: b.d.objektif || ""
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                    Text { width: parent.width; wrapMode: Text.Wrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                           text: [b.d.mp ? b.d.mp.toString().replace(".", ",") + " MP" : "", b.d.w && b.d.h ? b.d.w + " × " + b.d.h : "",
                                  Tema.boyutYazi(b.d.boyut || 0)].filter(function (x) { return x }).join("  ·  ") }
                    Row {
                        visible: !!(b.d.iso || b.d.odak || b.d.diyafram || b.d.enstantane)
                        spacing: 0; width: parent.width
                        Repeater {
                            model: [b.d.iso || "", b.d.odak35 ? b.d.odak35 : (b.d.odak || ""), b.d.diyafram || "", b.d.enstantane || ""]
                            Text { required property string modelData; width: kk.width / 4; horizontalAlignment: Text.AlignHCenter
                                   text: modelData || "—"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; topPadding: 6 }
                        }
                    }
                }
            }
            Baslik { text: "Dosya" }
            Deger { text: b.d.ad || "" }
            Text { visible: !(b.d.model || b.d.marka); width: parent.width; wrapMode: Text.Wrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                   text: [b.d.video ? "Video" + (b.d.sure ? ", " + b.d.sure : "") : (b.d.ekran ? "Ekran görüntüsü" : (b.d.bicim || "Fotoğraf")),
                          b.d.w && b.d.h ? b.d.w + " × " + b.d.h : "", Tema.boyutYazi(b.d.boyut || 0)].filter(function (x) { return x }).join("  ·  ") }
            Text { visible: !!b.d.duzenli; text: "Düzenlendi (orijinal korunuyor)"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12 }
            Baslik { text: "Klasör" }
            Text {
                width: parent.width; elide: Text.ElideMiddle; text: (b.d.klasor || "").replace(/^\/home\/[^\/]+/, "~")
                color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13
                MouseArea { anchors.fill: parent; enabled: !b.v_.silinenler; onClicked: Sistem.calistir(["angora-dosyalar", "--bilgi", b.yol]) }
            }
            Baslik { visible: !!b.d.gps; text: "Konum" }
            Text {
                visible: !!b.d.gps; width: parent.width; wrapMode: Text.Wrap
                text: b.d.gps ? b.koordinat(b.d.gps[0], "K", "G") + "  " + b.koordinat(b.d.gps[1], "D", "B") : ""
                color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
            }
            Text {
                visible: !!b.d.gps; text: "Koordinatları kopyala"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13
                MouseArea { anchors.fill: parent; onClicked: Sistem.panoyaYaz(b.d.gps[0] + ", " + b.d.gps[1]) }
            }
            Baslik { visible: (b.d.albumler || []).length > 0; text: "Albümler" }
            Deger { visible: (b.d.albumler || []).length > 0; text: (b.d.albumler || []).join(", ") }
            Item { width: 1; height: 6 }
        }
    }
    function koordinat(x, art, eksi) {
        var a = Math.abs(x), d = Math.floor(a), m = Math.floor((a - d) * 60), s = ((a - d) * 3600 - m * 60)
        return d + "° " + m + "′ " + s.toFixed(0) + "″ " + (x >= 0 ? art : eksi)
    }
}
