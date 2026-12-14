import QtQuick
import QtMultimedia
import Angora

// Görüntüleyicide video. Qt Multimedia (FFmpeg arka ucu). Bu aygıtta donanım çözücü yoksa yazılımla çözülür;
// oynatılamayan dosyada nedeni açıkça yazılır. Ayrı dosyada: Qt Multimedia kurulu değilse yalnız bu bileşen yüklenmez.
Item {
    id: vo
    property string adres
    property bool arayuz: true
    signal dokunuldu()
    readonly property bool oynuyor: oy.playbackState === MediaPlayer.PlayingState
    function oynatDurdur() { oynuyor ? oy.pause() : oy.play() }
    function durdur() { oy.pause() }

    MediaPlayer {
        id: oy
        source: vo.adres
        videoOutput: cikis
        audioOutput: AudioOutput { id: ses }
        onErrorOccurred: (hata, metin) => { vo._hata = metin || "Bu video oynatılamıyor." }
        onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia) { oy.setPosition(0); oy.pause() }
    }
    property string _hata: ""
    Component.onCompleted: oy.play()

    VideoOutput {
        id: cikis
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectFit
    }
    TapHandler { onTapped: vo.dokunuldu() }

    Column {
        visible: vo._hata !== ""
        anchors.centerIn: parent; spacing: 8; width: Math.min(parent.width - 40, 420)
        Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF0567; boyut: 40; color: "#B0FFFFFF" }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
               text: "Bu video oynatılamıyor"; color: "white"; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
               text: vo._hata; color: "#C0FFFFFF"; font.family: Tema.yazi; font.pixelSize: 13 }
    }

    // Denetimler: oynat/duraklat, ilerleme çubuğu, süre, ses
    Rectangle {
        id: denetim
        visible: vo._hata === ""
        opacity: vo.arayuz || !vo.oynuyor ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 92
        width: Math.min(parent.width - 32, 620); height: 52; radius: 26
        color: "#B0202022"
        border.color: "#30FFFFFF"
        Row {
            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 16
            spacing: 10
            Item {
                width: 40; height: parent.height
                Simge { anchors.centerIn: parent; kod: vo.oynuyor ? 0xF03E4 : 0xF040A; boyut: 26; color: "white" }
                MouseArea { anchors.fill: parent; onClicked: vo.oynatDurdur() }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: vo.zaman(oy.position); color: "white"; font.family: Tema.yazi; font.pixelSize: 12
                font.features: { "tnum": 1 }
            }
            Item {
                id: cubuk
                width: parent.width - 40 - 2 * 46 - 44 - 4 * parent.spacing
                height: parent.height
                Rectangle { id: iz; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 2.5; color: "#50FFFFFF" }
                Rectangle { anchors.verticalCenter: parent.verticalCenter; height: 5; radius: 2.5; color: "white"
                            width: oy.duration > 0 ? parent.width * oy.position / oy.duration : 0 }
                Rectangle { width: 14; height: 14; radius: 7; color: "white"; anchors.verticalCenter: parent.verticalCenter
                            x: (oy.duration > 0 ? parent.width * oy.position / oy.duration : 0) - 7 }
                MouseArea {
                    anchors.fill: parent; anchors.topMargin: -10; anchors.bottomMargin: -10
                    preventStealing: true
                    function git(x) { if (oy.duration > 0) oy.setPosition(Math.max(0, Math.min(1, x / width)) * oy.duration) }
                    onPressed: (m) => git(m.x)
                    onPositionChanged: (m) => git(m.x)
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "-" + vo.zaman(Math.max(0, oy.duration - oy.position)); color: "white"; font.family: Tema.yazi; font.pixelSize: 12
                font.features: { "tnum": 1 }
            }
            Item {
                width: 34; height: parent.height
                Simge { anchors.centerIn: parent; kod: ses.muted ? 0xF075F : 0xF057E; boyut: 20; color: "white" }
                MouseArea { anchors.fill: parent; onClicked: ses.muted = !ses.muted }
            }
        }
    }
    function zaman(ms) {
        var s = Math.floor(ms / 1000)
        return Math.floor(s / 60) + ":" + ("0" + (s % 60)).slice(-2)
    }
}
