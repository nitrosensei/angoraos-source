import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Kilit ekranı kodu belirleme / değiştirme / kapatma (Ayarlar > Hesap'tan ya da ilk açılıştan açılır:
// kabuk.kodAyariAc()). Adımlar: (kod varsa) mevcut kod → yeni kod → yeniden yeni kod. Kod yalnız özet olarak saklanır.
// Kip "anahtarlik" (kabuk.anahtarlikKurtar): parolaların anahtarlığı eski bir kodla korunuyorsa eski kod bir kez
// sorulur ve anahtarlığın şifresi güncel koda çevrilir (Mobil.anahtarlikEskiKod).
Window {
    id: w
    color: "transparent"
    title: "Angora Kilit Kodu"
    visible: kabuk.kodAyari
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityOnDemand
    LS.Window.scope: "angora-kilit-kodu"

    property string adim: "eski"          // eski | yeni | tekrar | anahtarlik
    property string yeniKod: ""
    property int uzunluk: 6
    property string hata: ""
    onVisibleChanged: if (visible) {
        adim = kabuk.anahtarlikKurtar ? "anahtarlik" : Mobil.kodVar ? "eski" : "yeni"; yeniKod = ""; hata = ""; uzunluk = Mobil.kodVar ? Mobil.kodUzunluk : 6
        tuslar.temizle(); tuslar.forceActiveFocus()
    }
    function kapat() { kabuk.kodAyari = false; kabuk.anahtarlikKurtar = false }

    BuzluCam { anchors.fill: parent; radius: 0; kenar: false; renk: "#B3101012" }
    MouseArea { anchors.fill: parent }

    KodTuslari {
        id: tuslar
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(kabuk.ustYukseklik + 20, (parent.height - height) / 2 - 20)
        uzunluk: w.adim === "eski" ? Mobil.kodUzunluk : w.uzunluk
        baslik: w.adim === "anahtarlik" ? "Eski Kodunuzu Girin" : w.adim === "eski" ? "Mevcut Kodu Girin" : w.adim === "yeni" ? "Yeni Kodu Girin" : "Yeni Kodu Doğrulayın"
        altBaslik: w.hata !== "" ? w.hata
                   : w.adim === "anahtarlik" ? "Parolalarınız hâlâ önceki kilit kodunuzla korunuyor. Önceki kodu bir kez girin."
                   : w.adim === "yeni" ? (w.uzunluk + " haneli kod") : ""
        kilitli: kalan > 0
        property int kalan: 0
        Timer { interval: 1000; repeat: true; running: tuslar.kalan > 0; onTriggered: tuslar.kalan = Mobil.kodBekleme }
        onVazgec: w.kapat()
        onGirildi: (k) => {
            if (w.adim === "anahtarlik") { Mobil.anahtarlikEskiKod(k); return }
            if (w.adim === "eski") { Mobil.kodDogrula(k); return }
            if (w.adim === "yeni") { w.yeniKod = k; w.hata = ""; w.adim = "tekrar"; tuslar.temizle(); return }
            if (k !== w.yeniKod) { w.hata = "Kodlar eşleşmedi. Yeniden deneyin."; w.adim = "yeni"; w.yeniKod = ""; tuslar.yanlis(); return }
            if (Mobil.kodAyarla(k)) { Mobil.titret(20); kabuk.bildir("Kilit kodu ayarlandı", "Kilit ekranı artık kod soracak.", "changes-prevent", { uygulama: "Ayarlar" }); w.kapat() }
            else { w.hata = "Kod kaydedilemedi."; tuslar.yanlis() }
        }
        Connections {
            target: Mobil
            function onAnahtarlikSonucu(ok, bekle) {
                if (!w.visible || w.adim !== "anahtarlik") return
                tuslar.kalan = bekle
                if (ok) { Mobil.titret(20); kabuk.bildir("Parolalarınız güncellendi", "Artık şu anki kilit kodunuzla korunuyor.", "changes-prevent", { uygulama: "Ayarlar" }); w.kapat() }
                else { w.hata = bekle > 0 ? "" : "Kod yanlış"; tuslar.yanlis() }
            }
        }
        Connections {
            target: Mobil
            function onKodSonucu(ok, bekle) {
                if (!w.visible || w.adim !== "eski") return
                tuslar.kalan = bekle
                if (ok) { w.hata = ""; w.adim = "yeni"; tuslar.temizle() }
                else { w.hata = bekle > 0 ? "" : "Kod yanlış"; tuslar.yanlis() }
            }
        }
    }

    // Seçenekler: 4/6 hane, kodu kapat
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.min(parent.height - 56, tuslar.y + tuslar.height + 18)
        spacing: 12
        visible: w.adim !== "tekrar"
        Secenek { visible: w.adim === "yeni" || w.adim === "anahtarlik"; yazi: w.uzunluk === 6 ? "4 Haneli Kod" : "6 Haneli Kod"
                  onTik: { w.uzunluk = w.uzunluk === 6 ? 4 : 6; tuslar.temizle() } }
        Secenek { visible: w.adim === "yeni" && Mobil.kodVar; yazi: "Kodu Kapat"; kirmizi: true
                  onTik: { Mobil.kodAyarla(""); kabuk.bildir("Kilit kodu kapatıldı", "Kilit ekranı kaydırınca açılır.", "changes-allow", { uygulama: "Ayarlar" }); w.kapat() } }
    }

    component Secenek: Rectangle {
        id: s
        property string yazi: ""
        property bool kirmizi: false
        signal tik
        width: st.implicitWidth + 32; height: 36; radius: 18
        color: sm.pressed ? "#59FFFFFF" : "#33FFFFFF"
        Text { id: st; anchors.centerIn: parent; text: s.yazi; color: s.kirmizi ? "#FF453A" : "white"; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
        MouseArea { id: sm; anchors.fill: parent; onClicked: s.tik() }
    }
}
