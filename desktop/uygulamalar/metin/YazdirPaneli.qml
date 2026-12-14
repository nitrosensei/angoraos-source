import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Yazdır: yazıcı ve kopya sayısı; belge A4 sayfalara dizilip sistem yazdırma hizmetine (CUPS) gönderilir.
// Yazıcı yoksa yazıcı ekleme ve PDF olarak kaydetme önerilir.
C.Popup {
    id: d
    property var yazicilar: []
    property int secili: 0
    property int kopya: 1
    property string belgeAdi: ""
    signal yazdir(string yazici, int kopya)
    signal pdfIste
    modal: true; dim: true
    width: 420; padding: 22
    x: (parent.width - width) / 2; y: 52
    closePolicy: C.Popup.CloseOnEscape
    function ac(ad) {
        belgeAdi = ad
        yazicilar = Metin.yazicilar()
        secili = 0
        for (var i = 0; i < yazicilar.length; i++) if (yazicilar[i].varsayilan) secili = i
        kopya = 1
        open()
    }
    C.Overlay.modal: Rectangle { color: Tema.koyu ? "#59000000" : "#33000000" }
    enter: Transition { NumberAnimation { property: "y"; from: Tema.azHareket ? 52 : 20; to: 52; duration: Tema.sure(160); easing.type: Easing.OutCubic }
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
    background: Rectangle { radius: 12; color: Tema.yuzey; border.color: Tema.yuksekKarsitlik ? Tema.kenar : Tema.cizgi }
    contentItem: Column {
        spacing: 14
        Accessible.role: Accessible.Dialog
        Accessible.name: "Yazdır"
        Text { text: "“" + d.belgeAdi + "” yazdırılsın"; width: parent.width; elide: Text.ElideMiddle
               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.Bold }
        Column {
            visible: d.yazicilar.length === 0
            width: parent.width; spacing: 10
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
                   text: "Bu bilgisayara bağlı bir yazıcı bulunamadı. Yazıcınızı ekleyebilir ya da belgeyi PDF olarak kaydedebilirsiniz." }
            Dugme { yazi: "Yazıcı Ekle…"; simge: Tema.i.yazici; onTiklandi: { Sistem.calistir(["system-config-printer"]); d.close() } }
        }
        Grid {
            visible: d.yazicilar.length > 0
            columns: 2; columnSpacing: 12; rowSpacing: 10
            verticalItemAlignment: Grid.AlignVCenter
            Text { text: "Yazıcı"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
            Secici {
                width: 270; ad: "Yazıcı"
                secenekler: d.yazicilar.map(function (y) { return y.gorunen + (y.varsayilan ? " (varsayılan)" : "") })
                currentIndex: d.secili
                onActivated: (i) => d.secili = i
            }
            Text { text: "Kopya"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
            Row {
                spacing: 6
                SimgeDugme { kod: Tema.i.eksi; ad: "Bir kopya az"; etkin: d.kopya > 1; onTiklandi: d.kopya-- }
                Text { width: 30; horizontalAlignment: Text.AlignHCenter; text: d.kopya; color: Tema.metin
                       font.family: Tema.yazi; font.pixelSize: Tema.yz(14); anchors.verticalCenter: parent.verticalCenter }
                SimgeDugme { kod: Tema.i.arti; ad: "Bir kopya fazla"; etkin: d.kopya < 99; onTiklandi: d.kopya++ }
            }
        }
        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(11)
               text: "Sayfalar beyaz kâğıda göre, koyu modda da siyah yazıyla basılır." }
        Item {
            width: parent.width; height: yd.height
            Dugme { yazi: "PDF olarak kaydet…"; onTiklandi: { d.close(); d.pdfIste() } }
            Row {
                anchors.right: parent.right; spacing: 8
                Dugme { yazi: "Vazgeç"; onTiklandi: d.close() }
                Dugme { id: yd; yazi: "Yazdır"; birincil: true; etkin: d.yazicilar.length > 0
                        onTiklandi: { d.close(); d.yazdir(d.yazicilar[d.secili].ad, d.kopya) } }
            }
        }
    }
}
