import QtQuick

// Buzlu cam: KWin, pencerenin verilen bölgelerinin arkasını gerçekten bulanıklaştırır (org_kde_kwin_blur).
// Eklenti (org.angoraos.bulanik, kwin/bulanik) yoksa ya da KWin bulanıklığı kapalıysa "var" false olur;
// çağıran taraf o durumda opak renge döner. Saydamlığı azalt / Hafif kip açıkken bulanıklık hiç istenmez (KWin
// bölgeyi bulanıklaştırmak için her karede arkadaki içeriği yeniden örneklemez). Kullanım:
//   Bulanik { pencere: w; bolgeler: [Qt.rect(x, y, en, boy)]; yaricap: 12 }   (bolgeler boş = tüm pencere)
Loader {
    id: b
    property var pencere: null
    property var bolgeler: []
    property real yaricap: 0
    property bool etkin: true
    readonly property bool var_: status === Loader.Ready && item && item.destekleniyor === true
    width: 0; height: 0
    active: pencere !== null && !Tema.saydamlikAzalt
    source: Qt.resolvedUrl("BulanikIc.qml")
}
