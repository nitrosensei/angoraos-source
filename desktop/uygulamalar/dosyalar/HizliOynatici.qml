import QtQuick
import QtMultimedia
import Angora

// Hızlı Bakış'ta video ve ses: ayrı dosyada, QtMultimedia yoksa yalnız bu bileşen yüklenmez (Dosyalar açılır).
Item {
    id: k
    property string kaynak: ""
    property bool video: true
    property string simge: ""
    function durdur() { oynatici.stop() }

    MediaPlayer {
        id: oynatici
        source: k.kaynak
        videoOutput: vc
        audioOutput: AudioOutput { }
        Component.onCompleted: if (k.kaynak) play()
    }
    onKaynakChanged: if (kaynak) { oynatici.source = kaynak; oynatici.play() } else oynatici.stop()
    Component.onDestruction: oynatici.stop()

    VideoOutput { id: vc; anchors.fill: parent; anchors.bottomMargin: 44; visible: k.video }
    UygSimge { visible: !k.video; anchors.centerIn: parent; anchors.verticalCenterOffset: -22; boyut: 128; ad: k.simge }
    MouseArea { anchors.fill: vc; onClicked: oynatici.playbackState === MediaPlayer.PlayingState ? oynatici.pause() : oynatici.play() }

    // Denetim çubuğu: oynat/duraklat, süre çubuğu (sürüklenebilir), geçen / toplam süre
    Item {
        anchors.bottom: parent.bottom; width: parent.width; height: 40
        function sure(ms) { var s = Math.floor(ms / 1000); return Math.floor(s / 60) + ":" + (s % 60 < 10 ? "0" : "") + s % 60 }
        SimgeDugme { id: od; x: 6; anchors.verticalCenter: parent.verticalCenter
                     kod: oynatici.playbackState === MediaPlayer.PlayingState ? 0xF03E4 : 0xF040A        // pause / play
                     onTiklandi: oynatici.playbackState === MediaPlayer.PlayingState ? oynatici.pause() : oynatici.play() }
        Text { id: gecen; anchors.left: od.right; anchors.leftMargin: 6; anchors.verticalCenter: parent.verticalCenter
               text: parent.sure(oynatici.position); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
        Kaydirici { anchors.left: gecen.right; anchors.leftMargin: 10; anchors.right: toplam.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                    deger: oynatici.duration > 0 ? oynatici.position / oynatici.duration : 0
                    onBirakildi: (d) => oynatici.position = d * oynatici.duration }
        Text { id: toplam; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
               text: parent.sure(oynatici.duration); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
    }
    Text { anchors.centerIn: parent; visible: oynatici.error !== MediaPlayer.NoError; width: parent.width - 40; wrapMode: Text.WordWrap
           horizontalAlignment: Text.AlignHCenter; text: "Bu dosya önizlenemiyor. Açmak için “Aç”a tıklayın."
           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
}
