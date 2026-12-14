import QtQuick
import Angora

// Tek bir widget örneği: manifestteki Widget.qml yüklenir, `yuva` nesnesi verilir, taban ölçüden ölçeklenir.
Item {
    id: ic
    property string k                 // örnek kimliği ("" = galeri önizlemesi)
    property string t                 // widget türü
    property string b: "k"
    property string hedef: ""
    property string ekranAd: ""       // masaüstü widget'ının ekranı
    property real olcek: 1
    property bool gorunur: true
    property bool onizleme: false
    property bool arkaplanda: false   // masaüstü, bir pencere etkinken
    readonly property var manifest: kabuk.wd.manifest(t)
    readonly property var taban: kabuk.wd.tabanlar[b] || [158, 158]
    width: taban[0] * olcek; height: taban[1] * olcek

    QtObject {
        id: yuva
        readonly property string boyut: ic.b
        readonly property var ayar: kabuk.wd.ayar(ic.k, ic.t)
        readonly property bool gorunur: ic.gorunur
        readonly property bool onizleme: ic.onizleme
        readonly property bool arkaplanda: ic.arkaplanda
        readonly property string hedef: ic.hedef
        readonly property string kimlik: ic.k
        function ayarla(ad, deger) { if (ic.k && !ic.onizleme) kabuk.wd.ayarla(ic.k, ad, deger) }
        function kapat() { if (ic.hedef !== "masaustu") kabuk.kapat() }
        function bildir(baslik, govde, simge) { kabuk.bildir(baslik, govde, simge) }
        function duzenle() { if (ic.k) kabuk.widgetAyarAc(ic.hedef, ic.k, ic.ekranAd) }
    }

    Loader {
        id: yukleyici
        width: ic.taban[0]; height: ic.taban[1]
        scale: ic.olcek; transformOrigin: Item.TopLeft
        source: ic.manifest ? ic.manifest.kaynak : ""
        asynchronous: false
        onLoaded: item.yuva = yuva
        onStatusChanged: if (status === Loader.Error) console.warn("widget yüklenemedi:", ic.t, source)
    }
    // Manifest bulunamadı / yüklenemedi
    Column {
        visible: !ic.manifest || yukleyici.status === Loader.Error
        anchors.centerIn: parent; spacing: 4; width: parent.width - 20
        Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: Tema.i.bilgi; boyut: 22; color: Tema.metin2 }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
               text: "“" + ic.t + "” widget'ı yüklenemedi"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
    }
}
