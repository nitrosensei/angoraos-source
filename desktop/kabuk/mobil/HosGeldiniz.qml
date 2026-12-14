import QtQuick
import Angora

// Hoş Geldiniz yardımcısı yükleyicisi (MobilKabuk'ta tek satır). Ekran yalnız gerektiğinde kurulur:
//  - Kurulumdan sonraki ilk açılış (Karsilama.gerekli: ~/.config/angora/hosgeldiniz yok). Kilit kodu yoksa (yeni kurulum)
//    hemen açılır; kod varsa önce kilidin açılması beklenir (yardımcı kilidi atlatmasın).
//  - Ayarlar → Genel → "Hoş Geldiniz Ekranı": kabuğa "hosgeldiniz" isteği. Kilitliyken yok sayılır.
Loader {
    id: y
    active: false
    property bool bekliyor: false
    function ac() {
        if (kabuk.kilitli) { bekliyor = true; return }
        kabuk.cekmeceKapat(); kabuk.degistirici = false
        active = true
    }
    Timer {
        interval: 400; running: true
        onTriggered: {
            if (!Karsilama.gerekli) return
            if (!Mobil.kodVar) kabuk.kilitli = false        // yeni kurulum: kod yok, kilit ekranı yerine yardımcı
            y.ac()
        }
    }
    Connections { target: kabuk; function onKilitliChanged() { if (!kabuk.kilitli && y.bekliyor) { y.bekliyor = false; y.ac() } } }
    Connections { target: Sistem; function onIstek(ne) { if (ne === "hosgeldiniz") y.ac() } }
    sourceComponent: Component { HosGeldinizEkrani { onKapandi: y.active = false } }
}
