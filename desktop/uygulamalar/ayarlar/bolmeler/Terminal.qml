import QtQuick
import Angora

// Terminal'in (GNOME Console) görünümü: renk düzeni, saydamlık, yazı boyutu. Açık pencereler anında değişir.
Kaydirma {
    id: k
    readonly property var d: TerminalAyar.durum
    readonly property var secili: { for (var i = 0; i < TerminalAyar.temalar.length; i++) if (TerminalAyar.temalar[i].id === d.tema) return TerminalAyar.temalar[i]; return TerminalAyar.temalar[0] }
    property real saydamlik: d.saydamlik
    function solgun(renk, o) { var c = Qt.darker(renk, 1.0); return Qt.rgba(c.r, c.g, c.b, o) }
    Component.onCompleted: TerminalAyar.yenile()
    Column {
        width: parent.width; spacing: 18
        // Canlı önizleme: duvar kâğıdı üstünde küçük bir terminal penceresi
        Rectangle {
            visible: k.d.var
            width: parent.width; height: 210; radius: 12; clip: true
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#5B2A86" } GradientStop { position: 0.5; color: "#D6456B" } GradientStop { position: 1; color: "#F59E4B" } }
            Rectangle {
                anchors.centerIn: parent; width: Math.min(parent.width - 60, 460); height: 150; radius: 10
                color: k.solgun(k.secili.zemin, 1 - k.saydamlik); border.color: "#33FFFFFF"
                Row { x: 12; y: 11; spacing: 7
                    Repeater { model: ["#FF5F57", "#FEBC2E", "#28C840"]; Rectangle { required property var modelData; width: 11; height: 11; radius: 5.5; color: modelData } } }
                Column { x: 16; y: 36; spacing: 5
                    Text { textFormat: Text.StyledText; color: k.secili.yazi; font.family: Tema.mono; font.pixelSize: Math.round(12.5 * k.d.boyut)
                           text: "<font color='" + k.secili.renkler[2] + "'>angora</font>:<font color='" + k.secili.renkler[4] + "'>~/Projeler</font>$ ls" }
                    Text { textFormat: Text.StyledText; color: k.secili.yazi; font.family: Tema.mono; font.pixelSize: Math.round(12.5 * k.d.boyut)
                           text: "<font color='" + k.secili.renkler[4] + "'>belgeler</font>  <font color='" + k.secili.renkler[2] + "'>calistir.sh</font>  notlar.txt" }
                    Text { textFormat: Text.StyledText; color: k.secili.yazi; font.family: Tema.mono; font.pixelSize: Math.round(12.5 * k.d.boyut)
                           text: "<font color='" + k.secili.renkler[3] + "'>uyarı</font>  <font color='" + k.secili.renkler[1] + "'>hata</font>  <font color='" + k.secili.renkler[5] + "'>bağlantı</font>" }
                }
            }
        }
        Grup {
            visible: k.d.var; baslik: "Renkler"
            Item { width: parent.width; height: akis.height + 28
                Flow { id: akis; x: 16; y: 14; width: parent.width - 32; spacing: 14
                    Repeater { model: TerminalAyar.temalar
                        Column { required property var modelData; spacing: 6
                            readonly property bool sec: k.d.tema === modelData.id
                            Rectangle { width: 92; height: 58; radius: 9; color: modelData.zemin; border.width: parent.sec ? 3 : 1; border.color: parent.sec ? Tema.vurgu : Tema.cizgi
                                Text { x: 10; y: 8; text: "Aa"; color: modelData.yazi; font.family: Tema.mono; font.pixelSize: 15; font.weight: Font.Bold }
                                Row { x: 10; y: 36; spacing: 4
                                    Repeater { model: modelData.renkler.slice(1, 7); Rectangle { required property var modelData; width: 9; height: 9; radius: 4.5; color: modelData } } }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: TerminalAyar.gorunum(modelData.id, k.d.saydamlik) } }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: parent.sec ? Font.DemiBold : Font.Normal } } } } }
        }
        Grup {
            visible: k.d.var
            Satir { baslik: "Arka plan saydamlığı"; aciklama: k.saydamlik > 0 ? "%" + Math.round(k.saydamlik * 100) : "Kapalı"
                    Kaydirici { width: 240; deger: k.d.saydamlik / 0.9; onSurukleniyor: (x) => k.saydamlik = x * 0.9
                                onBirakildi: (x) => { TerminalAyar.gorunum(k.d.tema, x * 0.9); k.saydamlik = Qt.binding(function () { return k.d.saydamlik }) } } }
            Satir { baslik: "Yazı boyutu"; aciklama: "%" + Math.round(k.d.boyut * 100)
                    Dugme { yazi: "Küçült"; onTiklandi: TerminalAyar.boyut(k.d.boyut - 0.1) }
                    Dugme { yazi: "Büyüt"; onTiklandi: TerminalAyar.boyut(k.d.boyut + 0.1) } }
            Satir { baslik: "Uyarı sesi"; cizgi: false
                    Anahtar { acik: k.d.zil; onDegisti: (x) => TerminalAyar.zil(x) } }
        }
        Row { visible: k.d.var; spacing: 10
            Dugme { yazi: "Terminal'i Aç"; onTiklandi: Sistem.baslat("org.gnome.Console") }
            Dugme { yazi: "Varsayılana Dön"; onTiklandi: { TerminalAyar.gorunum("", 0); TerminalAyar.boyut(1) } } }
        Text { visible: !k.d.var; width: parent.width; wrapMode: Text.WordWrap; text: "Terminal bu bilgisayarda kurulu değil."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
    }
}
