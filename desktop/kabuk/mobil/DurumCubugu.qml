import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Üst durum çubuğu: solda saat (tablette tarih de), sağda gerçek durum simgeleri (uçak modu, Wi‑Fi, Bluetooth,
// Rahatsız Etme, pil). Çubuktan aşağı çekmek: sağ üçte birden Kontrol Merkezi, geri kalanından Bildirim Merkezi.
// Panel parmağı izleyerek iner (Cekmece).
Window {
    id: w
    visible: true
    color: "transparent"
    height: kabuk.ustYukseklik
    title: "Angora Durum Çubuğu"
    LS.Window.layer: LS.Window.LayerTop
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: kabuk.ustYukseklik
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-durum"

    property date simdi: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: w.simdi = new Date() }

    // Uygulama açıkken çubuk düz renk (uygulama içeriği onun altından başlar); ana ekranda duvar kâğıdı görünür
    readonly property bool duz: kabuk.uygulamada
    readonly property color yazi: duz ? Tema.metin : "white"
    Rectangle {
        anchors.fill: parent
        color: Tema.koyu ? "#000000" : "#F2F2F7"
        opacity: w.duz ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tema.sure(220) } }
    }
    // Ana ekranda yazılar okunur kalsın: üstten hafif gölge
    Rectangle {
        anchors.fill: parent
        opacity: w.duz ? 0 : 1
        gradient: Gradient { GradientStop { position: 0; color: "#40000000" } GradientStop { position: 1; color: "#00000000" } }
    }

    readonly property real yaziBoy: kabuk.genis ? 13 : 15
    Row {
        x: kabuk.genis ? 20 : 26
        anchors.verticalCenter: parent.verticalCenter
        spacing: 7
        Text { text: Qt.formatTime(w.simdi, "HH:mm"); color: w.yazi; font.family: Tema.yazi; font.pixelSize: w.yaziBoy
               font.weight: Font.DemiBold; font.features: { "tnum": 1 } }
        Text { visible: kabuk.genis; text: w.simdi.toLocaleDateString(Qt.locale("tr_TR"), "d MMM ddd"); color: w.yazi
               font.family: Tema.yazi; font.pixelSize: w.yaziBoy; font.weight: Font.Medium }
    }

    Row {
        anchors.right: parent.right; anchors.rightMargin: kabuk.genis ? 18 : 22
        anchors.verticalCenter: parent.verticalCenter
        spacing: 7
        readonly property int sb: kabuk.genis ? 15 : 17
        Simge { visible: Mobil.ucakModu; kod: Tema.i.ucak; boyut: parent.sb; color: w.yazi; anchors.verticalCenter: parent.verticalCenter }
        Simge { visible: kabuk.a.rahatsiz_etme === true; kod: Tema.i.ay; boyut: parent.sb - 1; color: w.yazi; anchors.verticalCenter: parent.verticalCenter }
        Simge { visible: Sistem.durum.btVar === true && Sistem.durum.btAcik === true; kod: Tema.i.bt; boyut: parent.sb; color: w.yazi
                anchors.verticalCenter: parent.verticalCenter }
        Simge {
            visible: Sistem.durum.wifiVar === true && Sistem.durum.wifiAcik === true && !!Sistem.durum.wifiAg
            readonly property int g: Sistem.durum.wifiGuc || 0
            kod: g >= 67 ? Tema.i.wifi : g >= 40 ? Tema.i.wifi3 : g >= 15 ? Tema.i.wifi2 : Tema.i.wifi1
            boyut: parent.sb; color: w.yazi; anchors.verticalCenter: parent.verticalCenter
        }
        // Pil: yüzde + iOS biçiminde çizilmiş pil (şarjda yeşil, %20 altında kırmızı)
        Row {
            visible: Sistem.durum.pil >= 0
            spacing: 5
            anchors.verticalCenter: parent.verticalCenter
            Text { text: "%" + Sistem.durum.pil; color: w.yazi; font.family: Tema.yazi; font.pixelSize: w.yaziBoy - 1
                   font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter; font.features: { "tnum": 1 } }
            Item {
                width: 25; height: 12; anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: 22; height: 12; radius: 3.5; color: "transparent"; border.width: 1; border.color: Qt.rgba(w.yazi.r, w.yazi.g, w.yazi.b, 0.45) }
                Rectangle { x: 23; y: 4; width: 1.6; height: 4; radius: 1; color: Qt.rgba(w.yazi.r, w.yazi.g, w.yazi.b, 0.45) }
                Rectangle {
                    x: 2; y: 2; height: 8; radius: 2
                    width: Math.max(2, 18 * Math.max(0, Math.min(100, Sistem.durum.pil)) / 100)
                    color: Sistem.durum.sarj ? Tema.yesil : Sistem.durum.pil <= 20 ? Tema.kirmizi : w.yazi
                }
                Simge { visible: Sistem.durum.sarj === true; x: 3; width: 16; height: 12; kod: 0xF140B; boyut: 11
                        color: Tema.koyu || !w.duz ? "white" : "black" }
            }
        }
    }

    // ── Aşağı çekme ──────────────────────────────────────────
    MouseArea {
        anchors.fill: parent
        property real basY: 0
        property real sonY: 0
        property real sonZaman: 0
        property real hiz: 0
        property string tur: ""
        onPressed: (m) => {
            basY = m.y; sonY = m.y; sonZaman = Date.now(); hiz = 0
            tur = m.x > w.width * (kabuk.genis ? 0.66 : 0.6) ? "denetim" : "merkez"
        }
        onPositionChanged: (m) => {
            var dy = m.y - basY, t = Date.now()
            if (t > sonZaman) hiz = 0.6 * hiz + 0.4 * (m.y - sonY) / (t - sonZaman)
            sonY = m.y; sonZaman = t
            if (kabuk.cekmeceSurukle === "" && dy > 6 && kabuk.cekmece === "") kabuk.cekmeceSurukle = tur
            // Sonuna kadar çekilince lastik bant gibi biraz daha uzar (iOS)
            var p = Math.max(0, dy / (kabuk.ekranBoy * 0.55))
            if (kabuk.cekmeceSurukle !== "") kabuk.cekmeceIlerleme = p <= 1 ? p : 1 + Hareket.lastik(p - 1, 0.12)
        }
        onReleased: {
            if (kabuk.cekmeceSurukle === "") return
            var t = kabuk.cekmeceSurukle
            kabuk.cekmeceSurukle = ""                  // önce parmak bırakılır: panel yayı bu hızla başlar
            // Parmağın hızı panelin yayına aktarılır (ilerleme/sn); bırakmadan önce durduysa hız yok
            var v = Date.now() - sonZaman > 90 ? 0 : hiz
            kabuk.cekmeceHiz = v * 1000 / (kabuk.ekranBoy * 0.55)
            if ((kabuk.cekmeceIlerleme > 0.3 && v > -0.3) || v > 0.5) kabuk.cekmeceAc(t)
            else kabuk.cekmeceKapat()
        }
        onCanceled: { kabuk.cekmeceSurukle = ""; if (kabuk.cekmece === "") kabuk.cekmeceIlerleme = 0 }
    }

    // Ekran kaydı sürerken: saatin yanında kırmızı süre göstergesi; dokununca kayıt durur (iOS gibi)
    Rectangle {
        id: kayit
        readonly property bool var_: typeof Denetim !== "undefined" && Denetim.kayitta
        visible: var_
        x: kabuk.genis ? 20 + 150 : 26 + 60
        anchors.verticalCenter: parent.verticalCenter
        width: kayitSatir.implicitWidth + 18; height: Math.min(parent.height - 4, 24); radius: height / 2
        color: "#FF3B30"
        property string sure: "0:00"
        Timer {
            interval: 500; repeat: true; triggeredOnStart: true; running: kayit.var_
            onTriggered: { var t = Math.max(0, Math.floor((Date.now() - Denetim.kayitBaslangic) / 1000)); kayit.sure = Math.floor(t / 60) + ":" + (t % 60 < 10 ? "0" : "") + t % 60 }
        }
        Row {
            id: kayitSatir
            anchors.centerIn: parent
            spacing: 5
            Rectangle { width: 7; height: 7; radius: 3.5; color: "white"; anchors.verticalCenter: parent.verticalCenter
                        SequentialAnimation on opacity { running: kayit.var_; loops: Animation.Infinite
                            NumberAnimation { to: 0.25; duration: 700 } NumberAnimation { to: 1; duration: 700 } } }
            Text { text: kayit.sure; color: "white"; font.family: Tema.yazi; font.pixelSize: w.yaziBoy - 1; font.weight: Font.DemiBold
                   font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: Denetim.kayitDur() }
    }
}
