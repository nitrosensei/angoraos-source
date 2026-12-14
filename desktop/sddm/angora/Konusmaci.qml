import QtQuick
import QtTextToSpeech

// Giriş ekranı Sesli Anlatımı: SDDM'de kabuk ve Orca yok; tema kendi kendini seslendirir (Qt TextToSpeech →
// speech-dispatcher → espeak-ng, Türkçe). Main.qml bunu Loader ile yükler: modül yoksa giriş ekranı yine çalışır.
Item {
    function soyle(m) { if (!m) return; tts.stop(); tts.say(m) }
    function sus() { tts.stop() }
    TextToSpeech {
        id: tts
        locale: Qt.locale(Qt.locale().name.substring(0, 2) === "tr" ? "tr_TR" : Qt.locale().name)
        rate: 0.15
    }
}
