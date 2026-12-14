import QtQuick
import QtQuick.Effects
import Angora
import AngoraWidget

// Şimdi Çalınan (MPRIS / playerctl): bulanık albüm kapağı zemin, kapak, şarkı, sanatçı, ilerleme ve denetimler.
// Oynatıcının kendi logosu gösterilir (Spotify, YouTube Music…; tanınmayan oynatıcıda simgesi).
WidgetKutu {
    id: w
    yenileme: 2000
    readonly property var m: veri("muzik")
    readonly property bool var_: m.var === true && !!(m.baslik || m.sanatci)
    readonly property string oyuncu: (m.oyuncu || "").toLowerCase()
    // Oynatıcı logosu: simgeler/muzik/*.svg; yoksa MDI
    readonly property string logo: {
        var o = oyuncu, ad = ""
        if (o.indexOf("spotify") >= 0) ad = "spotify"
        else if (o.indexOf("youtube") >= 0 || o.indexOf("ytmusic") >= 0 || o.indexOf("pear") >= 0) ad = "youtube-music"
        else if (o.indexOf("tidal") >= 0) ad = "tidal"
        else if (o.indexOf("deezer") >= 0) ad = "deezer"
        else if (o.indexOf("soundcloud") >= 0) ad = "soundcloud"
        else if (o.indexOf("cider") >= 0 || o.indexOf("apple") >= 0) ad = "apple-music"
        return ad ? Sistem.widget.simgeDizini + "../muzik/" + ad + ".svg" : ""
    }
    readonly property int logoMdi: oyuncu.indexOf("firefox") >= 0 ? 0xF0239 : oyuncu.indexOf("chrom") >= 0 ? 0xF02AF
                                 : oyuncu.indexOf("vlc") >= 0 ? 0xF057C : oyuncu.indexOf("edge") >= 0 ? 0xF01E9 : 0xF0387
    readonly property string oyuncuAdi: {
        var o = (m.oyuncu || "").split(".")[0]
        var adlar = { spotify: "Spotify", firefox: "Firefox", chromium: "Chromium", chrome: "Chrome", vlc: "VLC", mpv: "mpv",
                      tidal: "TIDAL", deezer: "Deezer", cider: "Cider", rhythmbox: "Rhythmbox", elisa: "Elisa", lollypop: "Lollypop" }
        return adlar[o.toLowerCase()] || (logo.indexOf("youtube") >= 0 ? "YouTube Music" : o.charAt(0).toUpperCase() + o.slice(1))
    }
    readonly property bool kapakVar: var_ && !!m.kapak
    // İlerleme: son ölçümden bu yana geçen süre eklenir
    property real simdi: Date.now()
    Timer { interval: 1000; running: w.gorunur && w.var_ && w.m.oynuyor === true; repeat: true; onTriggered: w.simdi = Date.now() }
    readonly property real konum: !var_ ? 0 : Math.min(m.sure || 0, (m.konum || 0) + (m.oynuyor ? Math.max(0, (simdi - m.zaman * 1000) / 1000) : 0))
    function sure(s) { s = Math.max(0, Math.floor(s)); return Math.floor(s / 60) + ":" + (s % 60 < 10 ? "0" : "") + s % 60 }
    function komut(k) { if (!onizleme) Sistem.widget.muzik(m.oyuncu || "", k) }

    koyuZemin: kapakVar
    zemin: kapakVar ? "#2C2C2E" : "transparent"

    // ── Zemin: bulanık kapak ──
    Item {
        visible: w.kapakVar
        anchors.fill: parent; anchors.margins: -w.dolgu
        Image { id: zeminKapak; anchors.fill: parent; source: w.kapakVar ? w.m.kapak : ""; fillMode: Image.PreserveAspectCrop
                sourceSize.width: 96; asynchronous: true; visible: false }
        MultiEffect { anchors.fill: parent; source: zeminKapak; blurEnabled: true; blur: 1; blurMax: 64; saturation: 0.3; brightness: -0.12 }
        Rectangle { anchors.fill: parent; color: "#59000000" }
    }

    // ── Boş durum ──
    Column {
        visible: !w.var_
        anchors.centerIn: parent; width: parent.width
        spacing: w.kucuk ? 8 : 10
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: w.kucuk ? 44 : 50; height: width; radius: 11
                    gradient: Gradient { GradientStop { position: 0; color: "#FF5E7A" } GradientStop { position: 1; color: "#FF2D55" } }
                    WSimge { anchors.centerIn: parent; kod: 0xF0387; boyut: w.kucuk ? 26 : 30; color: "white" } }
        WYazi { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "Şu anda bir şey çalmıyor"; tur: 2; boyut: 12
                wrapMode: Text.Wrap; maximumLineCount: 2 }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: acY.implicitWidth + 24; height: 26; radius: 13; color: w.dolgu2
            WYazi { id: acY; anchors.centerIn: parent; text: "Müzik'i Aç"; boyut: 12; kalinlik: Font.DemiBold; color: "#FF2D55" }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.ac("angora-muzik") }
        }
    }

    // ── Kapak ──
    Rectangle {
        id: kapak
        visible: w.var_
        width: w.kucuk ? 62 : parent.height; height: width; radius: w.kucuk ? 8 : 10
        color: w.koyu ? "#3A3A3C" : "#E5E5EA"
        WSimge { anchors.centerIn: parent; visible: !w.kapakVar || kapakResim.status !== Image.Ready; kod: 0xF0387; boyut: kapak.width * 0.4; color: w.metin3 }
        Image { id: kapakResim; anchors.fill: parent; source: w.kapakVar ? w.m.kapak : ""; fillMode: Image.PreserveAspectCrop
                sourceSize.width: 256; asynchronous: true; visible: false }
        MultiEffect { anchors.fill: parent; source: kapakResim; visible: kapakResim.status === Image.Ready
                      maskEnabled: true; maskSource: kapakMaske; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
        Rectangle { id: kapakMaske; anchors.fill: parent; radius: kapak.radius; visible: false; layer.enabled: true }
    }

    // Oynatıcı logosu
    Item {
        visible: w.var_
        anchors.right: parent.right
        width: 22; height: 22
        Image { anchors.fill: parent; visible: w.logo !== ""; source: w.logo; sourceSize: Qt.size(44, 44); smooth: true }
        WSimge { anchors.centerIn: parent; visible: w.logo === ""; kod: w.logoMdi; boyut: 20; color: w.metin2 }
    }

    // ── Küçük ──
    Column {
        visible: w.var_ && w.kucuk
        anchors.bottom: parent.bottom; width: parent.width
        spacing: 1
        WYazi { width: parent.width - 34; text: w.m.baslik || ""; boyut: 13; kalinlik: Font.DemiBold }
        WYazi { width: parent.width - 34; text: w.m.sanatci || w.oyuncuAdi; tur: 2; boyut: 12 }
    }
    WDugme {
        visible: w.var_ && w.kucuk
        anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.rightMargin: -4; anchors.bottomMargin: -2
        kod: w.m.oynuyor ? 0xF03E4 : 0xF040A; simgeBoyut: 24
        onTik: w.komut("play-pause")
    }

    // ── Orta ──
    Item {
        visible: w.var_ && !w.kucuk
        anchors.left: kapak.right; anchors.leftMargin: 14; anchors.right: parent.right; height: parent.height
        WYazi { id: oyy; width: parent.width - 30; text: w.oyuncuAdi; tur: 2; boyut: 11; kalinlik: Font.DemiBold; font.capitalization: Font.AllUppercase }
        WYazi { id: bas; y: oyy.height + 3; width: parent.width; text: w.m.baslik || ""; boyut: 15; kalinlik: Font.DemiBold }
        WYazi { y: bas.y + bas.height + 1; width: parent.width; text: [w.m.sanatci, w.m["albüm"]].filter(function (x) { return !!x }).join(" — "); tur: 2; boyut: 13 }
        // İlerleme
        Item {
            visible: (w.m.sure || 0) > 0
            y: parent.height - 62; width: parent.width; height: 20
            Rectangle { width: parent.width; height: 4; radius: 2; color: w.koyu ? "#40FFFFFF" : "#26000000"
                Rectangle { width: parent.width * (w.m.sure > 0 ? w.konum / w.m.sure : 0); height: 4; radius: 2; color: w.metin } }
            WYazi { y: 8; text: w.sure(w.konum); tur: 2; boyut: 10 }
            WYazi { y: 8; anchors.right: parent.right; text: "−" + w.sure((w.m.sure || 0) - w.konum); tur: 2; boyut: 10 }
        }
        Row {
            anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottomMargin: -4
            spacing: 18
            WDugme { width: 36; height: 36; kod: 0xF04AE; simgeBoyut: 26; onTik: w.komut("previous") }
            WDugme { width: 36; height: 36; kod: w.m.oynuyor ? 0xF03E4 : 0xF040A; simgeBoyut: 30; onTik: w.komut("play-pause") }
            WDugme { width: 36; height: 36; kod: 0xF04AD; simgeBoyut: 26; onTik: w.komut("next") }
        }
    }
}
