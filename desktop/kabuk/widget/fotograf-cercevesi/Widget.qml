import QtQuick
import Angora
import AngoraWidget

// Fotoğraf Çerçevesi: seçilen tek fotoğraf, paspartulu (beyaz / koyu) ya da kenarsız; isteğe bağlı alt yazı.
WidgetKutu {
    id: w
    readonly property string yol: typeof ayar.foto === "string" ? ayar.foto : ""
    readonly property string cerceve: ayar.cerceve || "beyaz"
    readonly property string altYazi: (ayar.yazi || "").trim()
    // Dosya hâlâ yerinde mi? (her yenilemede yeniden bakılır)
    readonly property bool kayip: { var _ = tik; return yol !== "" && !Sistem.widget.varMi(yol) }
    readonly property bool var_: yol !== "" && !kayip
    readonly property int pay: cerceve === "yok" || !var_ ? 0 : (kucuk ? 10 : 12)
    readonly property int altPay: var_ && cerceve !== "yok" && altYazi ? (kucuk ? 24 : 28) : pay
    dolgu: 0
    yenileme: 60000
    zemin: !var_ ? "transparent" : cerceve === "beyaz" ? "#F5F2EA" : "#1C1C1E"
    acikZemin: var_ && cerceve === "beyaz"
    koyuZemin: var_ && cerceve !== "beyaz"

    Foto {
        id: f
        visible: w.var_
        x: w.pay; y: w.pay
        width: parent.width - 2 * w.pay; height: parent.height - w.pay - w.altPay
        yol: w.var_ ? w.yol : ""
        readonly property var o: w.var_ && w.gorunur ? w.veri("odak", { yol: w.yol }) : ({})
        odakX: o.x !== undefined ? o.x : 0.5
        odakY: o.y !== undefined ? o.y : 0.4
        // Paspartu içindeki fotoğrafın ince gölgeli kenarı
        Rectangle { anchors.fill: parent; color: "transparent"; visible: w.cerceve !== "yok"
                    border.width: 1; border.color: w.cerceve === "beyaz" ? "#26000000" : "#26FFFFFF" }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.ac(w.yol) }
    }
    // Paspartulu alt yazı
    WYazi {
        visible: w.var_ && w.cerceve !== "yok" && w.altYazi !== ""
        x: w.pay; width: parent.width - 2 * w.pay
        y: f.y + f.height; height: w.altPay
        verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter
        text: w.altYazi; tur: 2; boyut: w.kucuk ? 11 : 12; font.italic: true
        font.features: ({})
    }
    // Kenarsız: fotoğrafın üstünde
    Rectangle {
        visible: w.var_ && w.cerceve === "yok" && w.altYazi !== ""
        width: parent.width; height: 56; anchors.bottom: parent.bottom
        gradient: Gradient { GradientStop { position: 0; color: "#00000000" } GradientStop { position: 1; color: "#8C000000" } }
        WYazi { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 14
                text: w.altYazi; color: "white"; boyut: 13; kalinlik: Font.DemiBold }
    }

    Item {
        visible: !w.var_
        anchors.fill: parent; anchors.margins: 14
        Bos {
            simge: 0xF0E49
            yazi: w.kayip ? "Fotoğraf bulunamadı; taşınmış ya da silinmiş olabilir" : "Çerçeveye koymak için bir fotoğraf seçin"
            eylem: "Fotoğraf Seç"
            onTik: w.duzenle()
        }
    }
}
