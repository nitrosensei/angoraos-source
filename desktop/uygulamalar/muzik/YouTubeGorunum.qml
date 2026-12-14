import QtQuick
import QtWebEngine
import Angora

// YouTube Music: uygulama içinde giriş ve oynatıcı. Oturum Müzik'in kendi web profilinde (Muzik.webProfil) kalır.
Item {
    id: g
    property var ana
    property bool giris: false                  // giriş akışı: oturum açılınca servis sayfasına dönülür
    function ac(adres) {
        giris = adres === "giris"
        w.url = giris ? "https://accounts.google.com/ServiceLogin?service=youtube&hl=tr&continue="
                        + encodeURIComponent("https://music.youtube.com/?hl=tr")
                      : (adres || "https://music.youtube.com/?hl=tr")
    }
    readonly property var yt: (Muzik.servisler, Muzik.servis("youtube"))
    onYtChanged: if (giris && yt.durum === "bagli" && String(w.url).indexOf("music.youtube.com") >= 0) { giris = false; ana.git("servis:youtube") }

    Rectangle {
        id: ust
        visible: g.giris
        width: parent.width; height: visible ? 44 : 0
        color: Tema.yuzey
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Tema.cizgi }
        Image { id: lg; x: 16; anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22; source: g.yt.logo || ""
                sourceSize: Qt.size(44, 44) }
        Text { anchors.left: lg.right; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
               text: "YouTube Music'e giriş yapın"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
        Dugme { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; yazi: "Vazgeç"
                onTiklandi: { Muzik.servisIptal("youtube"); g.giris = false; g.ana.git("servis:youtube") } }
    }
    WebEngineView {
        id: w
        anchors.top: ust.bottom; anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        profile: Muzik.webProfil
        backgroundColor: Tema.zemin
        settings.playbackRequiresUserGesture: false
        onNewWindowRequested: (istek) => { w.url = istek.requestedUrl }       // açılır pencereler aynı görünümde
        onFeaturePermissionRequested: (kaynak, ozellik) => grantFeaturePermission(kaynak, ozellik, false)
    }
    Rectangle {
        anchors.fill: w; color: Tema.zemin
        visible: w.loading && w.loadProgress < 60
        Column {
            anchors.centerIn: parent; spacing: 10
            Image { anchors.horizontalCenter: parent.horizontalCenter; width: 56; height: 56; source: g.yt.logo || ""; sourceSize: Qt.size(112, 112) }
            Text { text: "Yükleniyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
        }
    }
}
