import QtQuick
import Angora

// Çok değerli alan düzenleyici: [−] [tür] [değer] satırları ve altta "… ekle" bağlantısı.
Column {
    id: c
    property string baslik
    property string ekleYazi
    property var ogeler: []
    property var turler: []
    property string yerTutucu: ""
    property int girdi: Qt.ImhNone
    signal ekle
    signal cikar(int i)
    signal degisti(int i, string alan, string deger)
    spacing: 8
    Repeater {
        model: c.ogeler
        Row {
            id: r
            required property var modelData
            required property int index
            spacing: 8
            SilDugmesi { anchors.verticalCenter: parent.verticalCenter; onTiklandi: c.cikar(r.index) }
            Secici {
                visible: c.turler.length > 0
                width: 92; anchors.verticalCenter: parent.verticalCenter
                secenekler: c.turler
                currentIndex: Math.max(0, c.turler.indexOf(r.modelData.tur || ""))
                onActivated: (i) => c.degisti(r.index, "tur", c.turler[i])
            }
            Alan {
                width: c.width - 28 - (c.turler.length ? 100 : 0)
                placeholderText: c.yerTutucu
                inputMethodHints: c.girdi
                text: r.modelData.deger || ""
                onTextEdited: c.degisti(r.index, "deger", text)
            }
        }
    }
    EkleBaglantisi { yazi: c.ekleYazi; onTiklandi: c.ekle() }
}
