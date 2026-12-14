import QtQuick
import QtMultimedia
import Angora

// Tek ileti (iMessage): tarih ayracı, gruptaki ilk iletide gönderen adı, baloncuk (gönderilen Matrix mavi, SMS yeşil,
// gelen gri), grubun son baloncuğunda kuyruk, tepkiler (Tapback), son iletimin altında Okundu / İletildi.
Item {
    id: b
    required property int index
    required property string kimlik
    required property bool ben
    required property string gonderen
    required property double zaman
    required property string kanal
    required property string durum
    required property string tur
    required property string metin
    required property string dosya
    required property string dosyaAd
    required property double boyut
    required property int en
    required property int boy
    required property int sure
    required property var tepkiler
    required property bool ses
    required property var yanit
    required property bool duzenlendi
    required property string ayrac
    required property bool grupBasi
    required property bool grupSonu

    property bool grupSohbeti: false
    property string durumYazi: ""
    property bool durumHata: false
    signal menuIstendi(var ileti, real gx, real gy)
    signal tepkiIstendi(var ileti, real gx, real gy)
    signal yanitIstendi(var ileti)
    signal alintiTiklandi(string kimlik)
    property bool vurgu: false            // alıntıdan bu iletiye gelindi: kısa parlama

    width: ListView.view ? ListView.view.width : 600
    height: icerik.height + (b.grupSonu ? 8 : 2)

    readonly property bool medya: tur === "resim"
    readonly property color renk: ben ? (kanal === "sms" ? (Tema.koyu ? "#30D158" : "#34C759") : "#0A84FF")
                                      : (Tema.koyu ? "#3A3A3C" : "#E9E9EB")
    readonly property color yaziRenk: ben ? "white" : Tema.metin
    readonly property int enCok: Math.min(Math.round(width * 0.66), 520)
    readonly property real _alt: 0.5

    function ileti() { return { kimlik: kimlik, ben: ben, tur: tur, metin: metin, dosya: dosya, dosyaAd: dosyaAd, kanal: kanal, durum: durum,
                                tepkiler: tepkiler, gonderen: gonderen, ses: ses } }
    readonly property bool silindi: tur === "silindi"
    readonly property bool alintiVar: !!yanit && !!yanit.kimlik && !silindi
    function boyutYazi(n) { return n > 0 ? Tema.boyutYazi(n) : "" }
    function sureYazi(ms) { var s = Math.max(0, Math.round(ms / 1000)); return Math.floor(s / 60) + ":" + (s % 60 < 10 ? "0" : "") + (s % 60) }
    function kacir(m) { return m.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function linkle(m) {
        var e = kacir(m)
        e = e.replace(/(https?:\/\/[^\s<]+[^\s<.,;:!?)\]'"])/g, function (u) {
            return "<a href=\"" + u + "\">" + u + "</a>" })
        return e.replace(/\n/g, "<br>")
    }
    // Yalnız 1-3 emojiden oluşan ileti baloncuksuz ve büyük gösterilir (iMessage gibi)
    readonly property bool buyukEmoji: tur === "metin" && metin.length > 0 && metin.length <= 12
                                       && /^[\s‍️⃣☀-➿\ud83c-􏰀-\udfff]+$/.test(metin)

    Column {
        id: icerik
        width: parent.width
        spacing: 0

        // Tarih ayracı
        Item {
            visible: b.ayrac !== ""
            width: parent.width; height: visible ? 34 : 0
            Text { anchors.centerIn: parent; anchors.verticalCenterOffset: 3; text: b.ayrac; color: Tema.metin2
                   font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
        }
        // Bilgi satırı (katıldı, şifreleme açıldı…)
        Item {
            visible: b.tur === "bilgi"
            width: parent.width; height: visible ? bilgiYazi.implicitHeight + 10 : 0
            Text { id: bilgiYazi; anchors.centerIn: parent; width: Math.min(implicitWidth, parent.width - 60); horizontalAlignment: Text.AlignHCenter
                   wrapMode: Text.Wrap; text: b.metin; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
        }
        // Grup sohbetinde gönderen adı
        Text {
            visible: b.tur !== "bilgi" && b.grupSohbeti && !b.ben && b.grupBasi
            x: 30; height: visible ? implicitHeight + 3 : 0
            text: b.gonderen; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
        }
        // Yanıtlanan iletinin alıntısı (tıklayınca o iletiye gider)
        Item {
            id: alinti
            visible: b.alintiVar
            width: parent.width
            height: visible ? alintiKutu.height + 3 : 0
            Rectangle {
                id: alintiKutu
                x: b.ben ? parent.width - width - 26 : 26
                width: Math.min(alintiIc.implicitWidth + 22, b.enCok - 10)
                height: alintiIc.implicitHeight + 12
                radius: 13
                color: "transparent"
                border.width: 1; border.color: Tema.koyu ? "#48484A" : "#D1D1D6"
                Column {
                    id: alintiIc
                    x: 11; y: 6; width: parent.width - 22
                    spacing: 1
                    Text { width: parent.width; elide: Text.ElideRight
                           text: b.yanit.ben ? "Siz" : (b.yanit.gonderen || "")
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
                    Text { width: Math.min(implicitWidth, b.enCok - 32); wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                           text: b.yanit.metin || ""; textFormat: Text.PlainText
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; font.italic: b.yanit.tur === "silindi" }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: b.alintiTiklandi(b.yanit.kimlik) }
            }
            // Alıntıyı baloncuğa bağlayan ince çizgi
            Rectangle { x: b.ben ? parent.width - 40 : 38; y: alintiKutu.height; width: 2; height: 3
                        color: Tema.koyu ? "#48484A" : "#D1D1D6" }
        }
        // Baloncuk satırı
        Item {
            id: satir
            visible: b.tur !== "bilgi"
            width: parent.width
            height: visible ? kutu.height + (b.tepkiler.length ? 12 : 0) : 0

            // Alıntıdan gelindiğinde kısa vurgu
            Rectangle {
                id: parlama
                anchors.fill: kutu; anchors.margins: -4; radius: 22
                color: Tema.saydam(Tema.vurgu, 0.28); opacity: 0
            }
            SequentialAnimation {
                running: b.vurgu
                NumberAnimation { target: parlama; property: "opacity"; to: 1; duration: 180 }
                PauseAnimation { duration: 700 }
                NumberAnimation { target: parlama; property: "opacity"; to: 0; duration: 700 }
            }

            // Kaydırarak yanıtla (sağa çek): Matrix iletilerinde
            readonly property bool yanitlanabilir: b.kanal === "matrix" && b.kimlik.indexOf("tx:") !== 0
                                                   && b.tur !== "bilgi" && b.tur !== "silindi" && b.tur !== "sifreli"
            property real cekme: 0
            Behavior on cekme { enabled: !cek.active; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            DragHandler {
                id: cek
                enabled: satir.yanitlanabilir
                target: null
                yAxis.enabled: false
                onTranslationChanged: satir.cekme = Math.max(0, Math.min(72, translation.x))
                onActiveChanged: if (!active) { if (satir.cekme > 50) b.yanitIstendi(b.ileti()); satir.cekme = 0 }
            }
            Simge {
                visible: satir.cekme > 4
                opacity: Math.min(1, satir.cekme / 50)
                x: b.ben ? kutu.x - 34 + satir.cekme * 0.25 : 8 + satir.cekme * 0.25
                anchors.verticalCenter: kutu.verticalCenter
                kod: 0xF045A; boyut: 18; color: satir.cekme > 50 ? Tema.vurgu : Tema.metin3
            }

            Item {
                id: kutu
                y: b.tepkiler.length ? 12 : 0
                x: (b.ben ? parent.width - width - 18 : 18) + satir.cekme
                width: govde.width; height: govde.height

                // Kuyruk (grubun son baloncuğu)
                Canvas {
                    id: kuyruk
                    visible: b.grupSonu && !b.medya && !b.buyukEmoji && !b.silindi
                    width: 16; height: 17
                    x: b.ben ? govde.width - 10 : -6
                    y: govde.height - height
                    transform: Scale { xScale: b.ben ? 1 : -1; origin.x: 8 }
                    property color c: b.renk
                    onCChanged: requestPaint()
                    onPaint: {
                        var g = getContext("2d"); g.reset(); g.fillStyle = c
                        g.beginPath(); g.moveTo(10, 0); g.quadraticCurveTo(10, 13, 16, 17); g.quadraticCurveTo(7, 17.5, 0, 13)
                        g.lineTo(0, 0); g.closePath(); g.fill()
                    }
                }
                Rectangle {
                    id: govde
                    radius: 18
                    color: b.medya || b.buyukEmoji || b.silindi ? "transparent" : b.renk
                    border.width: b.silindi ? 1 : 0; border.color: Tema.koyu ? "#48484A" : "#D1D1D6"
                    width: yerlesim.width; height: yerlesim.height
                    Item {
                        id: yerlesim
                        readonly property bool yazili: b.tur === "metin" || b.tur === "sifreli" || b.silindi
                        width: yazili ? Math.min(yazi.implicitWidth + 24, b.enCok)
                             : b.medya ? resim.width : b.tur === "ses" ? 240 : 260
                        height: yazili ? yazi.implicitHeight + 14
                              : b.medya ? resim.height : 56

                        Text {
                            id: yazi
                            visible: yerlesim.yazili
                            x: 12; y: 7; width: parent.width - 24
                            text: b.silindi ? "Bu ileti silindi" : b.tur === "sifreli" ? b.metin : (b.buyukEmoji ? b.metin : b.linkle(b.metin))
                            textFormat: b.tur === "sifreli" || b.buyukEmoji || b.silindi ? Text.PlainText : Text.StyledText
                            linkColor: b.ben ? "white" : Tema.vurgu
                            wrapMode: Text.Wrap
                            color: b.silindi ? Tema.metin2 : b.tur === "sifreli" ? (b.ben ? "#DDFFFFFF" : Tema.metin2) : b.yaziRenk
                            font.family: Tema.yazi; font.pixelSize: b.buyukEmoji ? 44 : 14; font.italic: b.tur === "sifreli" || b.silindi
                            lineHeight: 1.08
                            onLinkActivated: (u) => Qt.openUrlExternally(u)
                            HoverHandler { cursorShape: yazi.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
                        }
                        Gorsel {
                            id: resim
                            visible: b.medya
                            readonly property real oran: b.en > 0 && b.boy > 0 ? b.boy / b.en : 0.75
                            width: Math.min(b.enCok, 280, b.en > 0 ? Math.max(120, b.en) : 280)
                            height: Math.max(80, Math.min(360, width * oran))
                            kaynak: b.medya ? b.dosya : ""
                        }
                        // Ses (sesli mesaj ya da ses dosyası)
                        Loader {
                            active: b.tur === "ses"
                            anchors.fill: parent
                            sourceComponent: Item {
                                property bool caliyor: false
                                MediaPlayer {
                                    id: oynatici
                                    source: caliyor && b.dosya ? "file://" + b.dosya : ""
                                    audioOutput: AudioOutput {}
                                    onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia) caliyor = false
                                    onSourceChanged: if (source != "") play()
                                }
                                Rectangle {
                                    id: oynat
                                    x: 10; anchors.verticalCenter: parent.verticalCenter
                                    width: 34; height: 34; radius: 17
                                    color: b.ben ? "#33FFFFFF" : (Tema.koyu ? "#55FFFFFF" : "#1A000000")
                                    Simge { anchors.centerIn: parent; anchors.horizontalCenterOffset: caliyor ? 0 : 1
                                            kod: !b.dosya ? 0xF0772 : caliyor ? 0xF03E4 : 0xF040A; boyut: 18; color: b.yaziRenk }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; enabled: b.dosya !== ""
                                                onClicked: { if (caliyor && oynatici.playbackState === MediaPlayer.PlayingState) oynatici.pause()
                                                             else if (caliyor) oynatici.play(); else caliyor = true } }
                                }
                                Item {
                                    anchors.left: oynat.right; anchors.leftMargin: 10; anchors.right: sureYazi.left; anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter; height: 4
                                    Rectangle { anchors.fill: parent; radius: 2; color: b.ben ? "#55FFFFFF" : Tema.metin3; opacity: 0.6 }
                                    Rectangle { height: parent.height; radius: 2; color: b.yaziRenk
                                                width: parent.width * (oynatici.duration > 0 ? oynatici.position / oynatici.duration : 0) }
                                }
                                Text { id: sureYazi; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                       text: b.sureYazi(caliyor && oynatici.duration > 0 ? oynatici.duration - oynatici.position : (b.sure || oynatici.duration))
                                       color: b.ben ? "#E6FFFFFF" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                            }
                        }
                        // Dosya / video kartı
                        Item {
                            visible: b.tur === "dosya" || b.tur === "video"
                            anchors.fill: parent
                            Rectangle {
                                id: dsimge
                                x: 10; anchors.verticalCenter: parent.verticalCenter; width: 36; height: 36; radius: 8
                                color: b.ben ? "#33FFFFFF" : (Tema.koyu ? "#55FFFFFF" : "#14000000")
                                Simge { anchors.centerIn: parent; kod: b.tur === "video" ? 0xF0BDC : 0xF0224; boyut: 20; color: b.yaziRenk }
                            }
                            Column {
                                anchors.left: dsimge.right; anchors.leftMargin: 10; anchors.right: indir.left; anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                Text { width: parent.width; text: b.dosyaAd; elide: Text.ElideMiddle; color: b.yaziRenk
                                       font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium }
                                Text { text: b.boyutYazi(b.boyut) || (b.tur === "video" ? "Video" : "Dosya"); color: b.ben ? "#DDFFFFFF" : Tema.metin2
                                       font.family: Tema.yazi; font.pixelSize: 11 }
                            }
                            Simge { id: indir; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                    kod: 0xF01DA; boyut: 18; color: b.yaziRenk }
                        }
                    }
                }
                MouseArea {
                    anchors.fill: govde
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: b.tur === "resim" || b.tur === "dosya" || b.tur === "video" ? Qt.PointingHandCursor : Qt.ArrowCursor
                    propagateComposedEvents: true
                    onClicked: (m) => {
                        var g = mapToItem(null, m.x, m.y)
                        if (m.button === Qt.RightButton) { b.menuIstendi(b.ileti(), g.x, g.y); return }
                        if ((b.tur === "resim" || b.tur === "video") && b.dosya) Qt.openUrlExternally("file://" + b.dosya)
                        else if (b.tur === "dosya" || b.tur === "video" || (b.tur === "resim" && b.kanal === "sms")) Mesajlar.kaydet(b.kimlik)
                    }
                    onDoubleClicked: (m) => { var g = mapToItem(null, m.x, m.y); b.tepkiIstendi(b.ileti(), g.x, g.y) }
                    onPressAndHold: (m) => { var g = mapToItem(null, m.x, m.y); b.tepkiIstendi(b.ileti(), g.x, g.y) }
                }
                // Gönderilemedi işareti
                Rectangle {
                    visible: b.durum === "hata"
                    width: 20; height: 20; radius: 10; color: Tema.kirmizi
                    x: -28; anchors.verticalCenter: govde.verticalCenter
                    Text { anchors.centerIn: parent; text: "!"; color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Bold }
                }
                opacity: b.durum === "gonderiliyor" ? 0.72 : 1
            }
            // Tepkiler (Tapback): baloncuğun üst köşesinde
            Row {
                visible: b.tepkiler.length > 0
                spacing: -6
                y: 0
                x: b.ben ? kutu.x - width + 14 : kutu.x + kutu.width - 14
                Repeater {
                    model: b.tepkiler
                    Rectangle {
                        required property var modelData
                        height: 26; width: Math.max(26, ic.implicitWidth + 14); radius: 13
                        color: modelData.benim ? "#0A84FF" : (Tema.koyu ? "#3A3A3C" : "#E9E9EB")
                        border.width: 2; border.color: Tema.zemin
                        Row {
                            id: ic; anchors.centerIn: parent; spacing: 2
                            Text { text: modelData.anahtar; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                            Text { visible: modelData.sayi > 1; text: modelData.sayi; color: modelData.benim ? "white" : Tema.metin
                                   font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; enabled: b.kanal === "matrix"
                                    onClicked: Mesajlar.tepki(b.kimlik, modelData.anahtar) }
                    }
                }
            }
        }
        // Düzenlendi etiketi (baloncuğun altında, aynı yanda)
        Text {
            visible: b.duzenlendi && b.tur === "metin"
            height: visible ? implicitHeight + 3 : 0
            x: b.ben ? parent.width - width - 24 : 26
            text: "Düzenlendi"
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
        }
        // Okundu / İletildi
        Text {
            visible: b.durumYazi !== ""
            height: visible ? implicitHeight + 4 : 0
            x: parent.width - width - 22
            text: b.durumHata ? b.durumYazi + "  ·  Yeniden dene" : b.durumYazi
            color: b.durumHata ? Tema.kirmizi : Tema.metin2
            font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.Medium
            MouseArea { anchors.fill: parent; enabled: b.durumHata; cursorShape: Qt.PointingHandCursor
                        onClicked: Mesajlar.yenidenGonder(b.kimlik) }
        }
    }
}
