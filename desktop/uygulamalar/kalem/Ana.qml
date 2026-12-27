import QtQuick
import QtQml
import QtCore
import Angora

// Angora Kalem: öğretmen için ekranın üstüne çizim (Fatih Kalem'in yerine). Her ekranda tam ekran saydam bir
// katman (Tuval.qml, layer-shell Overlay: tam ekran sunumun da üstünde) ve araç çubuğunun olduğu ekranda yüzen araç
// çubuğu (AracCubugu.qml). İmleç aracında katman yalnız araç çubuğunda tıklama alır (giriş bölgesi, Sistem.maske);
// çizimler ekranda kalır, alttaki uygulamalar kullanılabilir. Kalem, fare ve dokunmatik (çoklu dokunuş) ile çalışır.
// Model, geri alma ve dışa aktarma: angora/kalem_arka.py ('Kalem'). Argüman --degistir (Meta+Shift+P): gizle/göster.
QtObject {
    id: ka

    property bool gorunur: false
    property string arac: "kalem"           // imlec kalem fosforlu silgi cizgi ok dikdortgen elips metin spot perde
    property string sekil: "ok"             // şekil düğmesinin son seçimi
    property color renk: "#FF3B30"
    property int kalinlikSira: 1
    readonly property var kalinliklar: [3, 6, 10, 18]
    readonly property real kalinlik: arac === "fosforlu" ? kalinliklar[kalinlikSira] * 3.2 : kalinliklar[kalinlikSira]
    readonly property real saydamlik: arac === "fosforlu" ? 0.38 : 1.0
    readonly property real silgiYaricap: 10 + kalinliklar[kalinlikSira] * 1.6
    readonly property int metinBoyutu: [22, 30, 42, 60][kalinlikSira]
    readonly property var renkler: ["#1D1D1F", "#FFFFFF", "#FF3B30", "#FF9500", "#FFCC00", "#34C759", "#00C7BE",
                                    "#0A84FF", "#AF52DE", "#FF2D55", "#A2845E", "#8E8E93"]
    readonly property var sekiller: [{ k: "cizgi", ad: "Çizgi", simge: 0xF055E }, { k: "ok", ad: "Ok", simge: 0xF005C },
                                     { k: "dikdortgen", ad: "Dikdörtgen", simge: 0xF0E5F }, { k: "elips", ad: "Elips", simge: 0xF0766 }]
    readonly property var zeminler: [{ k: "ekran", ad: "Ekranın üstü" }, { k: "beyaz", ad: "Beyaz tahta" },
                                     { k: "kara", ad: "Kara tahta" }, { k: "kareli", ad: "Kareli" }, { k: "cizgili", ad: "Çizgili" }]
    readonly property var zeminRenk: ({ ekran: "transparent", beyaz: "#FFFFFF", kara: "#1F3A2E", kareli: "#FFFFFF", cizgili: "#FFFFFF" })
    readonly property bool cizimAraci: ["kalem", "fosforlu", "silgi", "cizgi", "ok", "dikdortgen", "elips", "metin"].indexOf(arac) >= 0
    readonly property bool girdiTam: arac !== "imlec"

    property string acikMenu: ""            // sekil renk kalinlik zemin sayfa kaydet kapat
    property bool cubukGizli: false         // PNG için ekran görüntüsü alınırken
    property point cubukKonum: Qt.point(-1, -1)     // araç çubuğunun ekranındaki yeri (-1: alt orta)
    property real spotX: -1
    property real spotY: -1
    property real spotR: 170
    property real perdeOran: 0.45
    property string bildiri: ""
    property string sonDosya: ""

    readonly property var ekranlar: Qt.application.screens
    readonly property var cubukEkrani: ekranlar.length ? ekranlar[0] : null

    function aracSec(a) {
        arac = a
        acikMenu = ""
        if (["cizgi", "ok", "dikdortgen", "elips"].indexOf(a) >= 0) sekil = a
        if (a === "spot" && spotX < 0 && cubukEkrani) {
            spotX = cubukEkrani.virtualX + cubukEkrani.width / 2
            spotY = cubukEkrani.virtualY + cubukEkrani.height / 2
        }
    }
    function menu(m) { acikMenu = acikMenu === m ? "" : m }
    function zeminSec(z) {
        // Kara tahtada siyah kalem görünmez (beyaz tahtada beyaz): renk kendiliğinden tersine döner
        if (z === "kara" && Qt.colorEqual(renk, "#1D1D1F")) renk = "#FFFFFF"
        else if (z !== "kara" && z !== "ekran" && Qt.colorEqual(renk, "#FFFFFF")) renk = "#1D1D1F"
        Kalem.zeminAyarla(z)
        acikMenu = ""
        if (arac === "imlec" && z !== "ekran") aracSec("kalem")
    }
    function goster() { gorunur = true; if (arac === "imlec" || arac === "spot" || arac === "perde") aracSec("kalem") }
    function istek(a) {
        var l = a || []
        if (l.indexOf("--degistir") >= 0 && gorunur) { gorunur = false; acikMenu = "" }
        else goster()
    }
    function kapat() {
        if (Kalem.bos) { Uyg.cik(); return }
        acikMenu = "kapat"
    }
    function bildir(m) { bildiri = m; bildiriZaman.restart() }
    property Timer bildiriZaman: Timer { interval: 6000; onTriggered: ka.bildiri = "" }

    function alanBildir() {
        var e = cubukEkrani
        if (e) Kalem.alanAyarla(e.virtualX, e.virtualY, e.width, e.height)
    }
    onCubukEkraniChanged: alanBildir()

    // PNG: ekran zemininde ekranın görüntüsü alınır; araç çubuğu ve açık menüler önce gizlenir
    function pngKaydet() {
        acikMenu = ""
        alanBildir()
        cubukGizli = true
        yakalaZaman.restart()
    }
    property Timer yakalaZaman: Timer {
        interval: 200
        onTriggered: Kalem.pngKaydet(ka.cubukEkrani ? ka.cubukEkrani.name : "", ka.cubukEkrani ? ka.cubukEkrani.devicePixelRatio : 1)
    }
    function pdfKaydet() { acikMenu = ""; alanBildir(); Kalem.pdfKaydet() }

    property Connections _kalem: Connections {
        target: Kalem
        function onKaydedildi(yol) { ka.cubukGizli = false; ka.sonDosya = yol; ka.bildir("Kaydedildi: Resimler/Kalem") }
        function onHata(m) { ka.cubukGizli = false; ka.bildir(m) }
    }
    property Connections _uyg: Connections {
        target: Uyg
        function onIstendi(a) { ka.istek(a) }
    }

    // Seçimler hatırlanır (~/.config/AngoraOS/Angora Kalem.conf)
    property Settings ayar: Settings {
        category: "kalem"
        property string renk: "#FF3B30"
        property int kalinlik: 1
        property real cubukX: -1
        property real cubukY: -1
    }
    onRenkChanged: ayar.renk = renk
    onKalinlikSiraChanged: ayar.kalinlik = kalinlikSira
    onCubukKonumChanged: { ayar.cubukX = cubukKonum.x; ayar.cubukY = cubukKonum.y }

    property Instantiator katmanlar: Instantiator {
        model: ka.ekranlar
        delegate: Tuval { required property var modelData; ekran: modelData }
    }

    Component.onCompleted: {
        renk = ayar.renk
        kalinlikSira = Math.max(0, Math.min(3, ayar.kalinlik))
        cubukKonum = Qt.point(ayar.cubukX, ayar.cubukY)
        alanBildir()
        istek(Uyg.argumanlar)
    }
}
