import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora
import "bicim.js" as B
// Torrent ekleme: dosya seçimi, klasör, etiket, başlatma. Magnette dosya listesi eşlerden gelince dolar; beklemeden de eklenebilir.
Panel {
    id: d
    readonly property var e: T.eklenen
    readonly property bool sigmaz: e.bos >= 0 && e.secilen > e.bos
    baslik: "Torrent Ekle"
    boy: e.magnet && e.bekliyor ? 430 : 600
    visible: e.kimlik !== undefined
    closePolicy: C.Popup.NoAutoClose
    function onayla() {
        T.ekleOnayla({ baslat: baslat.acik, sirali: sirali.acik, basa: basa.acik, etiket: etiket.text })
    }
    onAboutToShow: { baslat.acik = true; basa.acik = false; sirali.acik = T.ayar.varsayilanSirali; etiket.text = T.ozet.etiket || "" }
    onOpened: ekleD.forceActiveFocus()
    Shortcut { sequence: "Escape"; enabled: d.visible; onActivated: T.ekleVazgec() }
    Item {
        anchors.fill: parent; anchors.margins: 20; anchors.topMargin: 48
        Column {
            id: ust
            width: parent.width; spacing: 4
            Yz { width: parent.width; boy: 13; font.weight: Font.DemiBold; elide: Text.ElideMiddle; text: d.e.ad || "Adı henüz bilinmiyor" }
            Yz { width: parent.width; color: Tema.metin2; text: d.e.bekliyor ? "Magnet bağlantısı" : d.e.dosya + " dosya, seçilen " + B.boyut(d.e.secilen || 0) + " / " + B.boyut(d.e.boyut || 0) }
            Yz { visible: !!d.e.yorum; width: parent.width; color: Tema.metin2; text: d.e.yorum || ""; maximumLineCount: 1 }
        }
        Rectangle {
            id: orta
            anchors.top: ust.bottom; anchors.topMargin: 12; anchors.bottom: alt.top; anchors.bottomMargin: 14; width: parent.width
            radius: 9; color: Tema.yuzey; border.color: Tema.cizgi; clip: true
            Column {
                visible: d.e.bekliyor === true
                anchors.centerIn: parent; width: parent.width - 60; spacing: 10
                C.BusyIndicator { anchors.horizontalCenter: parent.horizontalCenter; running: parent.visible; implicitWidth: 30; implicitHeight: 30; palette.dark: Tema.vurgu }
                Yz { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; color: Tema.metin2
                     text: "Dosya listesi eşlerden alınıyor. Beklemeden eklerseniz bütün dosyalar iner; seçimi sonra da değiştirebilirsiniz." }
            }
            Row {
                id: hepsi
                visible: !d.e.bekliyor && d.e.dosya > 1; x: 8; y: 8; spacing: 8; height: visible ? implicitHeight : 0
                Dugme { yazi: "Hepsini Seç"; onTiklandi: T.ekleHepsi(true) }
                Dugme { yazi: "Hiçbirini Seçme"; onTiklandi: T.ekleHepsi(false) }
            }
            DosyaAgaci {
                visible: !d.e.bekliyor; anchors.top: hepsi.bottom; anchors.topMargin: 6; anchors.bottom: parent.bottom; anchors.bottomMargin: 4; width: parent.width
                kip: "sec"; model: T.ekleAgac
                onSec: function (s, v) { T.ekleSec(s, v) }
                onAcKapat: function (y) { T.ekleAcKapat(y) }
            }
        }
        Column {
            id: alt
            anchors.bottom: parent.bottom; width: parent.width; spacing: 10
            Row {
                width: parent.width; spacing: 8
                Column {
                    width: parent.width - degis.width - 8; anchors.verticalCenter: parent.verticalCenter
                    Yz { width: parent.width; elide: Text.ElideMiddle; text: "Klasör: " + (d.e.klasor || "") }
                    Yz { width: parent.width; boy: 11; color: d.sigmaz ? Tema.kirmizi : Tema.metin2
                         text: (d.e.bos >= 0 ? "Diskte " + B.boyut(d.e.bos) + " boş yer var" : "") + (d.sigmaz ? ", seçilen dosyalar sığmaz" : "") }
                }
                Dugme { id: degis; yazi: "Değiştir…"; onTiklandi: klasorSec.open() }
            }
            Flow {
                width: parent.width; spacing: 18
                component Sec: Row { property alias acik: an.acik; property alias yazi: y.text; spacing: 8
                                     Anahtar { id: an; ad: y.text } Yz { id: y; anchors.verticalCenter: parent.verticalCenter } }
                Sec { id: baslat; yazi: "Hemen başlat"; acik: true }
                Sec { id: sirali; yazi: "Sırayla indir" }
                Sec { id: basa; yazi: "Sıranın başına koy" }
            }
            Item {
                width: parent.width; height: ekleD.height
                Alan { id: etiket; width: Math.min(200, parent.width - dgm.width - 12); placeholderText: "Etiket (isteğe bağlı)"; maximumLength: 40; onAccepted: d.onayla() }
                Row {
                    id: dgm
                    anchors.right: parent.right; spacing: 8
                    Dugme { yazi: "Vazgeç"; onTiklandi: T.ekleVazgec() }
                    Dugme { id: ekleD; yazi: d.e.bekliyor ? "Beklemeden Ekle" : "Ekle"; birincil: true; etkin: d.e.bekliyor === true || d.e.secilen > 0; onTiklandi: d.onayla() }
                }
            }
        }
    }
    FolderDialog { id: klasorSec; title: "İndirme klasörü"; onAccepted: T.ekleKlasor(selectedFolder.toString()) }
}
