import QtQuick
import QtQuick.Dialogs
import Angora

Kaydirma {
    id: k
    readonly property var resimler: ["kapadokya", "bogaz", "tiftik", "gece", "acik"]
    readonly property var adlar: ({ kapadokya: "Kapadokya", bogaz: "Boğaz", tiftik: "Tiftik", gece: "Gece", acik: "Açık" })
    // Türkiye fotoğrafları (fotoğrafçılardan); künye: başlık + fotoğrafçı
    readonly property string fotoDizin: "/usr/share/backgrounds/angora/foto/"
    readonly property var fotolar: Dosya.jsonOku(fotoDizin + "kunye.json") || []
    property var kullanici: Dosya.liste(Dosya.ev("Resimler"), false, "tarih").filter(function (o) { return o.resim })
    // Birden çok ekranda her ekranın kendi duvar kâğıdı (duvar_ekran: { ekran adı: yol }); "" = tüm ekranlar
    property string ekran: ""
    readonly property var ekranlar: Qt.application.screens
    readonly property string gecerli: { var m = Sistem.ayarlar.duvar_ekran || {}; return (ekran && m[ekran]) || Sistem.ayarlar.duvar || "" }
    function ekranAdi(s) {
        if (/^(eDP|LVDS|DSI)/.test(s.name)) return "Dahili Ekran"
        var m = ((s.manufacturer || "") + " " + (s.model || "")).trim()
        return m || "Harici Ekran"
    }
    function sec(yol) {
        var m = JSON.parse(JSON.stringify(Sistem.ayarlar.duvar_ekran || {}))
        if (!ekran) {
            Sistem.ayarla("duvar", yol)
            if (Object.keys(m).length) Sistem.ayarla("duvar_ekran", {})
        } else {
            m[ekran] = yol
            Sistem.ayarla("duvar_ekran", m)
        }
    }
    Column {
        width: parent.width; spacing: 18
        Rectangle {
            width: parent.width; height: 220; radius: 12; clip: true; color: "#000"
            Image { anchors.fill: parent; source: k.gecerli ? "file://" + k.gecerli : ""; fillMode: Image.PreserveAspectCrop; sourceSize.width: 1000; asynchronous: true }
        }
        Row {
            visible: k.ekranlar.length > 1
            spacing: 10
            Text { anchors.verticalCenter: parent.verticalCenter; text: "Ekran"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
            Secici { width: 240
                     secenekler: [{ ad: "Tüm Ekranlar", deger: "" }].concat(k.ekranlar.map(function (s, i) { return { ad: (i + 1) + " · " + k.ekranAdi(s), deger: s.name } }))
                     currentIndex: { if (!k.ekran) return 0; for (var i = 0; i < k.ekranlar.length; i++) if (k.ekranlar[i].name === k.ekran) return i + 1; return 0 }
                     onActivated: (i) => k.ekran = i === 0 ? "" : k.ekranlar[i - 1].name }
        }
        Text { text: "AngoraOS"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
        Flow {
            width: parent.width; spacing: 12
            Repeater {
                model: k.resimler
                Column {
                    required property var modelData
                    spacing: 4
                    readonly property string yol: "/usr/share/backgrounds/angora/" + modelData + ".jpg"
                    Rectangle {
                        width: 140; height: 88; radius: 8; clip: true
                        border.width: k.gecerli === parent.yol ? 3 : 0; border.color: Tema.vurgu
                        Image { anchors.fill: parent; anchors.margins: parent.border.width; source: "file://" + parent.parent.yol; fillMode: Image.PreserveAspectCrop; sourceSize.width: 280; asynchronous: true }
                        MouseArea { anchors.fill: parent; onClicked: k.sec(parent.parent.yol) }
                    }
                    Text { text: k.adlar[modelData]; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                }
            }
        }
        Text { visible: k.fotolar.length > 0; text: "Türkiye"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
        Flow {
            width: parent.width; spacing: 12
            Repeater {
                model: k.fotolar
                Column {
                    required property var modelData
                    spacing: 4
                    readonly property string yol: k.fotoDizin + modelData.id + ".jpg"
                    Rectangle {
                        width: 140; height: 79; radius: 8; clip: true; color: "#000"
                        border.width: k.gecerli === parent.yol ? 3 : 0; border.color: Tema.vurgu
                        Image { anchors.fill: parent; anchors.margins: parent.border.width; source: "file://" + k.fotoDizin + parent.parent.modelData.id + ".k.jpg"; fillMode: Image.PreserveAspectCrop; asynchronous: true }
                        MouseArea { anchors.fill: parent; onClicked: k.sec(parent.parent.yol) }
                    }
                    Text { width: 140; text: parent.modelData.baslik; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; elide: Text.ElideRight }
                    Text { visible: !!parent.modelData.fotografci; width: 140; text: "📷 " + (parent.modelData.fotografci || ""); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10; elide: Text.ElideRight }
                }
            }
        }
        Text { visible: k.kullanici.length > 0; text: "Resimler klasörü"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
        Flow {
            width: parent.width; spacing: 12
            Repeater {
                model: k.kullanici.slice(0, 24)
                Rectangle {
                    required property var modelData
                    width: 140; height: 88; radius: 8; clip: true
                    border.width: k.gecerli === modelData.yol ? 3 : 0; border.color: Tema.vurgu
                    Image { anchors.fill: parent; source: "file://" + modelData.yol; fillMode: Image.PreserveAspectCrop; sourceSize.width: 280; asynchronous: true }
                    MouseArea { anchors.fill: parent; onClicked: k.sec(modelData.yol) }
                }
            }
        }
        Dugme { yazi: "Resim Seç…"; simge: Tema.i.resim; onTiklandi: secici.open() }
    }
    FileDialog {
        id: secici
        title: "Duvar kâğıdı seçin"
        nameFilters: ["Resimler (*.jpg *.jpeg *.png *.webp)"]
        onAccepted: k.sec(decodeURIComponent(String(selectedFile).replace("file://", "")))
    }
}
