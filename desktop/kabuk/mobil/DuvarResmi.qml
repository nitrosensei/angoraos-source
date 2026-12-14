import QtQuick
import Angora

// Duvar kâğıdı. Dosya yoksa AngoraOS renklerinde degrade (boş/siyah ekran kalmaz).
// bulanik: true → çok küçük örneklenip büyütülür: gerçek zamanlı bulanıklık süzgeci olmadan buzlu cam zemini
// (PowerVR gibi mobil GPU'larda tek doku okuması; iOS'taki malzeme hissi, ek maliyet yok).
Item {
    id: d
    property bool bulanik: false
    property real kaydirY: 0              // ekran koordinatına hizalamak için (pencere ekranın altından başlıyorsa)
    property real ekranBoy: height
    // Resim yüklendi (ya da yüklenemedi, degrade kalır): kilit ekranının açılış girişi bunu bekler
    readonly property bool hazir: resim.status !== Image.Loading
    clip: true
    Rectangle {
        anchors.fill: parent
        visible: resim.status !== Image.Ready
        gradient: Gradient {
            GradientStop { position: 0; color: "#2B1B3D" }
            GradientStop { position: 0.55; color: "#7A3B2E" }
            GradientStop { position: 1; color: "#D9894A" }
        }
    }
    Image {
        id: resim
        y: -d.kaydirY
        width: d.width; height: d.ekranBoy
        source: kabuk.duvar
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        smooth: true
        sourceSize.width: d.bulanik ? 40 : Math.max(kabuk.ekranEn, kabuk.ekranBoy) * Screen.devicePixelRatio

    }
}
