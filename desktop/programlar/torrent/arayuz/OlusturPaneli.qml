import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora
import "bicim.js" as B
// Dosya ya da klasörden .torrent oluşturma
Panel {
    id: d
    property string kaynak: ""
    readonly property bool calisiyor: T.olusturma.calisiyor === true
    baslik: "Torrent Oluştur"
    en: 600; boy: 530
    closePolicy: calisiyor ? C.Popup.NoAutoClose : C.Popup.CloseOnEscape
    onAboutToShow: kaynak = ""
    function yerel(u) { return decodeURIComponent(u.toString().replace(/^file:\/\//, "")) }
    Connections { target: T; property bool eski: false
                  function onOlusturDegisti() { if (eski && !d.calisiyor) d.close(); eski = d.calisiyor } }
    Item {
        anchors.fill: parent; anchors.margins: 20; anchors.topMargin: 48
        Column {
            width: parent.width; spacing: 9; enabled: !d.calisiyor; opacity: enabled ? 1 : 0.5
            Yz { text: "Paylaşılacak dosya ya da klasör"; font.weight: Font.DemiBold }
            Row {
                width: parent.width; spacing: 8
                Yz { width: parent.width - ds.width - ks.width - 16; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle; color: d.kaynak ? Tema.metin : Tema.metin2
                     text: d.kaynak ? d.yerel(d.kaynak) : "Henüz seçilmedi" }
                Dugme { id: ds; yazi: "Dosya…"; onTiklandi: dosyaSec.open() }
                Dugme { id: ks; yazi: "Klasör…"; onTiklandi: klasorSec.open() }
            }
            Yz { text: "İzleyiciler (her satıra bir adres)"; font.weight: Font.DemiBold }
            component Cok: Rectangle {
                id: cok
                property alias text: ta.text
                property string ad: ""
                width: parent.width; radius: 7; color: Tema.koyu ? "#1C1C1E" : "#FFFFFF"; border.width: ta.activeFocus ? 2 : 1; border.color: ta.activeFocus ? Tema.vurgu : Tema.kenar
                C.ScrollView { anchors.fill: parent; anchors.margins: 2
                    C.TextArea { id: ta; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); wrapMode: TextEdit.WrapAnywhere; textFormat: TextEdit.PlainText; selectByMouse: true
                                 selectionColor: Tema.secim; background: null; Accessible.name: cok.ad; KeyNavigation.priority: KeyNavigation.BeforeItem; KeyNavigation.tab: web } }
            }
            Cok { id: izl; height: 92; ad: "İzleyiciler" }
            Yz { width: parent.width; boy: 11; color: Tema.metin2; wrapMode: Text.WordWrap; text: "Boş bırakırsanız eşler birbirini DHT ile bulur." }
            Alan { id: web; width: parent.width; placeholderText: "Web tohumu: dosyanın indirilebildiği https adresi (isteğe bağlı)" }
            Alan { id: acik; width: parent.width; placeholderText: "Açıklama (isteğe bağlı)"; maximumLength: 2000 }
            Row { spacing: 10
                Yz { text: "Parça boyutu"; anchors.verticalCenter: parent.verticalCenter }
                Secici { id: parca; ad: "Parça boyutu"; width: 150; secenekler: [{ ad: "Kendiliğinden", deger: 0 }, { ad: "256 KiB", deger: 262144 }, { ad: "512 KiB", deger: 524288 }, { ad: "1 MiB", deger: 1048576 },
                         { ad: "2 MiB", deger: 2097152 }, { ad: "4 MiB", deger: 4194304 }, { ad: "8 MiB", deger: 8388608 }, { ad: "16 MiB", deger: 16777216 }] } }
            Row { spacing: 10; Anahtar { id: ozel; ad: "Özel torrent" } Yz { text: "Özel torrent: eşler yalnız izleyiciden bulunur"; anchors.verticalCenter: parent.verticalCenter } }
            Row { spacing: 10; Anahtar { id: paylas; acik: true; ad: "Hemen paylaş" } Yz { text: "Oluşturunca hemen paylaşmaya başla"; anchors.verticalCenter: parent.verticalCenter } }
        }
        Cubuk { visible: d.calisiyor; anchors.bottom: dgm.top; anchors.bottomMargin: 12; width: parent.width; oran: T.olusturma.oran || 0; yazi: B.yuzde(T.olusturma.oran || 0) }
        Row {
            id: dgm
            anchors.right: parent.right; anchors.bottom: parent.bottom; spacing: 8
            Dugme { yazi: "Vazgeç"; onTiklandi: d.calisiyor ? T.olusturIptal() : d.close() }
            Dugme { yazi: "Oluştur…"; birincil: true; etkin: d.kaynak !== "" && !d.calisiyor; onTiklandi: kaydet.open() }
        }
    }
    FileDialog { id: dosyaSec; title: "Paylaşılacak dosya"; onAccepted: d.kaynak = selectedFile.toString() }
    FolderDialog { id: klasorSec; title: "Paylaşılacak klasör"; onAccepted: d.kaynak = selectedFolder.toString() }
    FileDialog { id: kaydet; title: "Torrent dosyasını kaydet"; fileMode: FileDialog.SaveFile; nameFilters: ["Torrent (*.torrent)"]; defaultSuffix: "torrent"
                 onAccepted: T.olustur({ kaynak: d.kaynak, hedef: selectedFile.toString(), izleyiciler: izl.text, web: web.text, aciklama: acik.text, parca: parca.currentValue || 0, ozel: ozel.acik, paylas: paylas.acik }) }
}
