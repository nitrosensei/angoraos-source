import QtQuick
import QtQuick.Dialogs
import Angora

// İçe / dışa aktarma: Firefox profilinden doğrudan, başka parola yöneticilerinin CSV dosyalarından; CSV olarak dışa.
Tabaka {
    id: t
    property var profiller: []
    property string bekleyen: ""            // içe aktarılan Firefox profili
    property string birincilProfil: ""      // birincil parola istenen profil
    property string birincilIleti: ""
    property string csvYolu: ""
    property var csv: ({})
    property bool csvSil: true
    baslik: "İçe ve Dışa Aktar"
    altBaslik: "Aynısı zaten kayıtlı olan öğeler atlanır; hiçbir şey üzerine yazılmaz."
    width: Math.min(parent ? parent.width - 60 : 560, 560)

    function ac() { profiller = AnahtarZinciri.firefoxProfilleri(); bekleyen = ""; birincilProfil = ""; csvYolu = ""; csv = ({}); open() }
    function csvAc(url) { ac(); csvYolu = url; csv = AnahtarZinciri.csvOnizle(url) }
    function dosyaAdi(y) { var s = decodeURIComponent(y.toString()); return s.substring(s.lastIndexOf("/") + 1) }

    Connections {
        target: AnahtarZinciri
        function onFirefoxSonuc(r) {
            if (r.durum === "birincil") { t.birincilProfil = t.bekleyen; t.birincilIleti = r.ileti }
            else if (r.durum === "tamam") { t.close() }
            else { t.birincilIleti = r.ileti }
            t.bekleyen = ""
        }
        function onIceAktarmaBitti(ok, ileti, n) { if (t.csvYolu) t.close() }
    }

    FileDialog {
        id: csvSec
        title: "Dışa aktarılmış parola dosyasını seçin"
        nameFilters: ["CSV dosyaları (*.csv)", "Tüm dosyalar (*)"]
        onAccepted: { t.csvYolu = selectedFile.toString(); t.csv = AnahtarZinciri.csvOnizle(t.csvYolu) }
    }
    FileDialog {
        id: disaSec
        title: "Parolaları dışa aktar"
        fileMode: FileDialog.SaveFile
        nameFilters: ["CSV dosyaları (*.csv)"]
        defaultSuffix: "csv"
        onAccepted: { var h = AnahtarZinciri.disaAktar(selectedFile.toString()); if (h) iletisim.bilgi("Dışa aktarılamadı", h); else p.toast("Parolalar dışa aktarıldı", t.dosyaAdi(selectedFile) + " · bu dosyayı işiniz bitince silin.") }
    }

    // Firefox
    Grup {
        visible: t.profiller.length > 0
        baslik: "Firefox"
        Repeater {
            model: t.profiller
            Item {
                id: fp
                required property var modelData
                required property int index
                width: parent.width; height: t.birincilProfil === modelData.yol ? 96 : 52
                UygSimge { id: fl; x: 12; y: 10; ad: "firefox-esr|firefox"; boyut: 32 }
                Column {
                    anchors.left: fl.right; anchors.leftMargin: 10; y: 10; width: parent.width - 170; spacing: 1
                    Text { text: t.profiller.length > 1 ? "Firefox · " + fp.modelData.ad : "Firefox"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; elide: Text.ElideRight; width: parent.width }
                    Text { text: fp.modelData.sayi + " kayıtlı parola"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                }
                Dugme { anchors.right: parent.right; anchors.rightMargin: 12; y: 11; yazi: t.bekleyen === fp.modelData.yol ? "Okunuyor…" : "İçe Aktar"
                        etkin: t.bekleyen === ""; onTiklandi: { t.bekleyen = fp.modelData.yol; t.birincilIleti = ""; AnahtarZinciri.firefoxIceAktar(fp.modelData.yol, "") } }
                Row {
                    visible: t.birincilProfil === fp.modelData.yol
                    x: 54; y: 54; spacing: 8
                    Alan { id: birincilAlan; width: 220; echoMode: TextInput.Password; placeholderText: "Firefox birincil parolası"
                           onVisibleChanged: if (visible) { text = ""; forceActiveFocus() }
                           onAccepted: { t.bekleyen = fp.modelData.yol; AnahtarZinciri.firefoxIceAktar(fp.modelData.yol, text) } }
                    Dugme { yazi: "Aç"; birincil: true; onTiklandi: { t.bekleyen = fp.modelData.yol; AnahtarZinciri.firefoxIceAktar(fp.modelData.yol, birincilAlan.text) } }
                }
                Rectangle { visible: fp.index < t.profiller.length - 1; height: 1; color: Tema.cizgi; anchors.bottom: parent.bottom; x: 54; width: parent.width - 66 }
            }
        }
    }
    Text { visible: t.birincilIleti !== ""; width: parent.width; wrapMode: Text.WordWrap; text: t.birincilIleti + (t.birincilProfil ? " Firefox'ta belirlediğiniz birincil parolayı girin." : "")
           color: Tema.turuncu; font.family: Tema.yazi; font.pixelSize: 12 }

    // CSV
    Grup {
        baslik: "Dosyadan"
        altyazi: "Chrome, Edge, Firefox, Bitwarden, 1Password, Apple Parolalar ya da KeePassXC'den dışa aktardığınız CSV dosyası. Sütunlar kendiliğinden tanınır."
        Satir {
            simge: 0xF0220; simgeRenk: "#5E5CE6"
            baslik: !t.csvYolu ? "CSV dosyası seçin" : t.dosyaAdi(t.csvYolu)
            aciklama: !t.csvYolu ? "" : t.csv.hata ? t.csv.hata : t.csv.bicim + " · " + t.csv.sayi + " öğe" + (t.csv.yeni !== t.csv.sayi ? ", " + t.csv.yeni + " tanesi yeni" : "")
            Dugme { yazi: t.csvYolu ? "Değiştir…" : "Dosya Seç…"; onTiklandi: csvSec.open() }
        }
        Satir {
            visible: t.csvYolu !== "" && !t.csv.hata
            baslik: "İçe aktardıktan sonra dosyayı sil"
            aciklama: "Bu dosyada parolalarınız şifresiz duruyor"
            cizgi: false
            Anahtar { acik: t.csvSil; onDegisti: (a) => t.csvSil = a }
        }
    }

    // Doğrulama uygulamaları
    Grup {
        baslik: "Doğrulama kodları"
        altyazi: "Proton Authenticator, Aegis, 2FAS, Bitwarden ya da Google Authenticator'dan dışa aktardığınız dosya. Dosyayı pencereye sürükleyip bırakabilirsiniz."
        Satir {
            simge: 0xF09AF; simgeRenk: "#30B0C7"; cizgi: false
            baslik: "Doğrulama kodlarını içe aktar"
            Dugme { yazi: "Dosya Seç…"; onTiklandi: { t.close(); kodDosya.sec() } }
        }
    }

    solDugmeler: [
        Dugme { yazi: "Dışa Aktar…"; simge: 0xF021D; etkin: p.etkin.length > 0
                onTiklandi: iletisim.soru("Parolalar dışa aktarılsın mı?", "Dışa aktarılan dosyada parolalarınız ve doğrulama kodlarınız ŞİFRESİZ olarak yazılır; dosyayı açabilen herkes görebilir. Başka bir uygulamaya aktarır aktarmaz silin.",
                                          "Dışa Aktar…", function () { disaSec.selectedFile = AnahtarZinciri.disaAktarYolu; disaSec.open() }, { tehlike: true }) }
    ]
    dugmeler: [
        Dugme { yazi: "Kapat"; onTiklandi: t.close() },
        Dugme { visible: t.csvYolu !== "" && !t.csv.hata && t.csv.yeni > 0; yazi: t.csv.yeni + " Öğeyi İçe Aktar"; birincil: true
                onTiklandi: AnahtarZinciri.csvIceAktar(t.csvYolu, t.csvSil) }
    ]
}
