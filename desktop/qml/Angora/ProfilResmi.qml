import QtQuick
import QtQuick.Window
import QtQuick.Effects

// Hesap resmi: her boyutta kusursuz daire.
// Resim maskeyle kırpılır. (Rectangle { radius; clip: true } çocukları köşelerden KIRPMAZ — clip yalnız dikdörtgen
// sınırı keser; bu yüzden kare fotoğraf dairenin köşelerinden taşıyordu.)
// Sıra: resim → yedek resim → Memoji → baş harfler → (ad da yoksa) gri kişi silueti.
// Bu dosya SDDM teması tarafından da kopya olarak kullanılır (desktop/sddm/angora/ProfilResmi.qml);
// orada Angora modülü yok, o yüzden Tema'ya bağlı değil.
Item {
    id: p
    property string kaynak: ""          // hesap resmi: yerel yol ya da adres (file://, image://…)
    property string yedek: ""           // kaynak açılamazsa denenecek ikinci resim (ör. AccountsService simgesi)
    property string memoji: ""          // resim yoksa Memoji çıkartması (şeffaf PNG)
    property string ad: ""              // baş harfler için tam ad
    property real boyut: 64
    property bool halka: true           // kenarda ince yarı saydam halka
    property color halkaRengi: "#38FFFFFF"
    property bool golge: false          // yumuşak gölge (koyu zeminlerde, kilit/giriş ekranı)
    property string yazi: "Inter"
    property bool onbellek: true        // resim aynı yolda değişiyorsa false

    implicitWidth: boyut; implicitHeight: boyut
    width: boyut; height: boyut

    readonly property bool resimVar: resim.status === Image.Ready || resim2.status === Image.Ready
    readonly property bool memojiVar: !resimVar && mj.status === Image.Ready
    readonly property string basHarf: {
        var k = String(p.ad || "").trim().split(/\s+/).filter(function (x) { return x.length > 0 })
        if (!k.length) return ""
        var s = k[0].charAt(0) + (k.length > 1 ? k[k.length - 1].charAt(0) : "")
        return s.toLocaleUpperCase("tr-TR")
    }
    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1

    function adres(y) {
        if (!y) return ""
        y = String(y)
        return /^[a-z]+:/.test(y) ? y : "file://" + y
    }

    // Yumuşak gölge: resmin arkasında koyu daire, bulanık gölgesiyle (maskeli resim kendi gölgesini üretemez)
    Rectangle { id: golgeKaynak; anchors.fill: parent; radius: width / 2; color: "#000000"; visible: false; layer.enabled: p.golge }
    MultiEffect {
        visible: p.golge
        anchors.fill: parent
        source: golgeKaynak
        shadowEnabled: true
        shadowColor: "#000000"
        shadowOpacity: 0.38
        shadowBlur: 0.55
        shadowVerticalOffset: Math.max(1, p.boyut * 0.025)
        blurMax: 32
        opacity: 0.6
    }

    // İçerik: kendi katmanında daire maskeyle çizilir (layer.effect). Eskiden içerik görünmez bırakılıp ayrı bir
    // MultiEffect'e kaynak veriliyordu; o yolda geç yüklenen (asenkron) fotoğraf ve Memoji katmana hiç girmiyor,
    // dairede yalnız gri zemin kalıyordu.
    Item {
        id: icerik
        anchors.fill: parent
        layer.enabled: true
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: maske
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
        // macOS hesap resmi zemini: yumuşak gri degrade
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: p.memojiVar ? "#D9DDE6" : "#A9A9AE" }
                GradientStop { position: 1; color: p.memojiVar ? "#AEB5C2" : "#7A7A7F" }
            }
        }
        // Siluet (ad yoksa)
        Item {
            anchors.fill: parent
            visible: !p.resimVar && !p.memojiVar && p.basHarf === ""
            Rectangle { x: parent.width * 0.33; y: parent.height * 0.18; width: parent.width * 0.34; height: width; radius: width / 2; color: "#F2F2F7"; opacity: 0.92 }
            Rectangle { x: parent.width * 0.16; y: parent.height * 0.58; width: parent.width * 0.68; height: parent.height * 0.62; radius: width / 2; color: "#F2F2F7"; opacity: 0.92 }
        }
        Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: p.boyut * 0.01
            visible: !p.resimVar && !p.memojiVar && p.basHarf !== ""
            text: p.basHarf
            color: "white"
            font.family: p.yazi
            font.pixelSize: Math.round(p.boyut * (p.basHarf.length > 1 ? 0.38 : 0.44))
            font.weight: Font.Medium
            font.letterSpacing: p.boyut * 0.005
        }
        Image {
            id: mj
            // macOS gibi: Memoji daireyi doldurur, baş ortada, omuzlar alt kenarda daireyle kırpılır
            anchors.fill: parent
            anchors.topMargin: p.boyut * 0.04
            anchors.bottomMargin: -p.boyut * 0.08
            anchors.leftMargin: -p.boyut * 0.06
            anchors.rightMargin: -p.boyut * 0.06
            visible: p.memojiVar
            source: p.resimVar ? "" : p.adres(p.memoji)
            fillMode: Image.PreserveAspectFit
            sourceSize: Qt.size(p.boyut * p.dpr, p.boyut * p.dpr)
            smooth: true; mipmap: true; asynchronous: true
        }
        Image {
            id: resim2
            anchors.fill: parent
            visible: resim.status !== Image.Ready && status === Image.Ready
            source: resim.status === Image.Error || resim.status === Image.Null ? p.adres(p.yedek) : ""
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(Math.ceil(p.boyut * p.dpr), Math.ceil(p.boyut * p.dpr))
            smooth: true; mipmap: true; asynchronous: true
            cache: p.onbellek
        }
        Image {
            id: resim
            anchors.fill: parent
            visible: status === Image.Ready
            source: p.adres(p.kaynak)
            fillMode: Image.PreserveAspectCrop
            // Hem en hem boy verilince Qt resmi kırpmadan önce bu boyuta küçültür: keskin ve az bellek
            sourceSize: Qt.size(Math.ceil(p.boyut * p.dpr), Math.ceil(p.boyut * p.dpr))
            smooth: true; mipmap: true; asynchronous: true
            cache: p.onbellek
        }
    }

    // Daire maske (kenarı yumuşatılmış)
    Rectangle {
        id: maske
        anchors.fill: parent
        radius: width / 2
        color: "black"
        antialiasing: true
        visible: false
        layer.enabled: true
        layer.smooth: true
    }

    // İnce yarı saydam halka
    Rectangle {
        visible: p.halka
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        antialiasing: true
        border.width: p.boyut >= 56 ? 1 : 0.75
        border.color: p.halkaRengi
    }
}
