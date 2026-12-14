import QtQuick
import QtQuick.Controls.Basic as C
import QtMultimedia
import Angora

// Alttaki yazma çubuğu: ek düğmesi, yuvarlak metin alanı ("İleti" / "Metin Mesajı"), boşken mikrofon,
// yazınca gönder oku (Matrix mavi, SMS yeşil). Enter gönderir, Shift+Enter yeni satır.
// Sesli mesaj: mikrofon → kayıt (kırmızı nokta + süre) → gönder ya da vazgeç.
Item {
    id: y
    property bool sms: false
    property bool etkin: true
    property string ipucu: sms ? "Metin Mesajı" : "İleti"
    signal gonder(string metin)
    signal ekIstendi
    signal sesHazir(string url, int sure)
    signal sesHatasi(string ileti)
    signal yanitKapat                    // yanıtlanan ileti şeridindeki ✕
    signal duzenlemeKapat                // düzenleme şeridindeki ✕ ya da Esc
    signal sonuDuzenle                   // boş alanda Yukarı ok: son iletimi düzenle
    property var yanit: ({})             // yanıtlanan ileti {kimlik, gonderen, metin, ben}
    property string duzenlenen: ""       // düzenlenen iletinin kimliği
    readonly property bool seritVar: !!yanit.kimlik || duzenlenen !== ""
    implicitHeight: Math.max(52, alan.implicitHeight + 20) + serit.height
    readonly property color gonderRenk: sms ? (Tema.koyu ? "#30D158" : "#34C759") : "#0A84FF"
    function odakla() { alan.forceActiveFocus() }
    function temizle() { alan.text = "" }
    property alias metin: alan.text

    // Yazıyor bildirimi: yazarken en çok 4 sn'de bir, durunca 5 sn sonra biter
    property bool _yaziyor: false
    Timer { id: yaziyorBitti; interval: 5000; onTriggered: { y._yaziyor = false; Mesajlar.yaziyorAyarla(false) } }

    Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: Tema.cizgi; opacity: 0.6 }

    // Yanıtlanan ileti / düzenleme şeridi
    Item {
        id: serit
        visible: y.seritVar && !kayit.kayitta
        width: parent.width
        height: visible ? 44 : 0
        Rectangle {
            id: seritCizgi
            x: 18; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 3
            width: 3; height: 28; radius: 1.5; color: y.duzenlenen ? Tema.turuncu : Tema.vurgu
        }
        Column {
            anchors.left: seritCizgi.right; anchors.leftMargin: 9; anchors.right: seritKapat.left; anchors.rightMargin: 8
            anchors.verticalCenter: seritCizgi.verticalCenter
            spacing: 1
            Text { width: parent.width; elide: Text.ElideRight
                   text: y.duzenlenen ? "İleti düzenleniyor" : "Yanıtlanıyor: " + (y.yanit.ben ? "kendi iletiniz" : (y.yanit.gonderen || ""))
                   color: y.duzenlenen ? Tema.turuncu : Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
            Text { width: parent.width; elide: Text.ElideRight; maximumLineCount: 1; textFormat: Text.PlainText
                   text: y.duzenlenen ? "Değiştirip Enter'a basın · vazgeçmek için Esc" : (y.yanit.metin || "").replace(/\n/g, " ")
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        }
        Rectangle {
            id: seritKapat
            anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: seritCizgi.verticalCenter
            width: 22; height: 22; radius: 11
            color: kapatFa.containsMouse ? Tema.uzerinde : "transparent"
            Simge { anchors.centerIn: parent; kod: 0xF0156; boyut: 15; color: Tema.metin2 }
            MouseArea { id: kapatFa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: y.duzenlenen ? y.duzenlemeKapat() : y.yanitKapat() }
            C.ToolTip.visible: kapatFa.containsMouse; C.ToolTip.delay: 600; C.ToolTip.text: y.duzenlenen ? "Düzenlemeden vazgeç" : "Yanıtı kaldır"
        }
    }
    // Şeridin altındaki yazma alanı (ek düğmesi, metin kutusu, ses kaydı burada ortalanır)
    Item {
        id: govdeAlan
        anchors.top: serit.bottom; anchors.bottom: parent.bottom
        width: parent.width
    }

    // Ek
    Rectangle {
        id: ekDugme
        visible: !kayit.kayitta
        x: 14; anchors.verticalCenter: govdeAlan.verticalCenter
        width: 30; height: 30; radius: 15
        color: ekFa.containsMouse ? Tema.uzerinde : "transparent"
        border.width: 1; border.color: Tema.cizgi
        opacity: y.etkin ? 1 : 0.4
        Simge { anchors.centerIn: parent; kod: 0xF0415; boyut: 18; color: Tema.metin2 }
        MouseArea { id: ekFa; anchors.fill: parent; hoverEnabled: true; enabled: y.etkin; onClicked: y.ekIstendi() }
        C.ToolTip.visible: ekFa.containsMouse; C.ToolTip.delay: 600; C.ToolTip.text: "Fotoğraf ya da dosya ekle"
    }

    Rectangle {
        id: kutu
        visible: !kayit.kayitta
        anchors.left: ekDugme.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 14
        anchors.verticalCenter: govdeAlan.verticalCenter
        height: Math.max(32, alan.implicitHeight + 2)
        radius: 16
        color: Tema.koyu ? "#1C1C1E" : "#FFFFFF"
        border.width: 1; border.color: Tema.koyu ? "#48484A" : "#D1D1D6"
        C.ScrollView {
            anchors.left: parent.left; anchors.right: sagDugme.left; anchors.top: parent.top; anchors.bottom: parent.bottom
            anchors.leftMargin: 4
            C.TextArea {
                id: alan
                enabled: y.etkin
                placeholderText: y.ipucu
                placeholderTextColor: Tema.metin3
                color: Tema.metin
                selectionColor: Tema.secim; selectedTextColor: "white"
                font.family: Tema.yazi; font.pixelSize: 14
                wrapMode: TextEdit.Wrap
                background: null
                topPadding: 7; bottomPadding: 7; leftPadding: 8; rightPadding: 4
                function enter(e) {
                    if (e.modifiers & Qt.ShiftModifier) { e.accepted = false; return }
                    if (text.trim().length) y.gonder(text)
                    e.accepted = true
                }
                Keys.onReturnPressed: (e) => enter(e)
                Keys.onEnterPressed: (e) => enter(e)
                // Boşken Yukarı ok son iletimi düzenlemeye açar; Esc düzenlemeyi / yanıtı bırakır
                Keys.onUpPressed: (e) => { if (text.length === 0 && !y.sms && y.duzenlenen === "") { y.sonuDuzenle(); e.accepted = true }
                                           else e.accepted = false }
                Keys.onEscapePressed: (e) => {
                    if (y.duzenlenen !== "") { y.duzenlemeKapat(); e.accepted = true }
                    else if (y.yanit.kimlik) { y.yanitKapat(); e.accepted = true }
                    else e.accepted = false
                }
                onTextChanged: {
                    if (!text.length) return
                    if (!y._yaziyor) { y._yaziyor = true; Mesajlar.yaziyorAyarla(true) }
                    yaziyorBitti.restart()
                }
            }
        }
        // Boşken mikrofon, yazınca gönder
        Item {
            id: sagDugme
            anchors.right: parent.right; anchors.rightMargin: 3; anchors.bottom: parent.bottom; anchors.bottomMargin: 3
            width: 26; height: 26
            Rectangle {
                anchors.fill: parent; radius: 13; visible: alan.text.trim().length > 0
                color: y.gonderRenk
                Simge { anchors.centerIn: parent; kod: y.duzenlenen ? 0xF012C : 0xF005D; boyut: 17; color: "white" }      // düzenlemede onay işareti
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: y.gonder(alan.text) }
            }
            Simge {
                anchors.centerIn: parent; visible: alan.text.trim().length === 0 && kayit.mikrofonVar && y.etkin
                kod: 0xF036C; boyut: 19; color: mikFa.containsMouse ? Tema.metin : Tema.metin2
                MouseArea { id: mikFa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: kayit.basla() }
                C.ToolTip.visible: mikFa.containsMouse; C.ToolTip.delay: 600; C.ToolTip.text: "Sesli mesaj kaydet"
            }
        }
    }
    onSmsChanged: if (_yaziyor) { _yaziyor = false; yaziyorBitti.stop() }

    // ── Sesli mesaj kaydı ─────────────────────────────────────
    Item {
        id: kayit
        anchors.fill: govdeAlan
        property bool kayitta: false
        property bool gonderilecek: false
        property double baslangic: 0
        property int gecen: 0
        readonly property bool mikrofonVar: aygitlar.audioInputs.length > 0
        MediaDevices { id: aygitlar }
        CaptureSession {
            id: oturum
            audioInput: kayit.kayitta ? giris : null
            recorder: kaydedici
        }
        AudioInput { id: giris }
        MediaRecorder {
            id: kaydedici
            mediaFormat { fileFormat: MediaFormat.Ogg; audioCodec: MediaFormat.AudioCodec.Opus }
            quality: MediaRecorder.HighQuality
            onRecorderStateChanged: {
                if (recorderState === MediaRecorder.StoppedState && kayit.gonderilecek) {
                    kayit.gonderilecek = false
                    y.sesHazir(actualLocation.toString(), kayit.gecen)
                }
            }
            onErrorOccurred: (hata, ileti) => { kayit.kayitta = false; y.sesHatasi(ileti || "Mikrofon kullanılamadı.") }
        }
        Timer { interval: 200; repeat: true; running: kayit.kayitta; onTriggered: kayit.gecen = Date.now() - kayit.baslangic }
        function basla() {
            kaydedici.outputLocation = Mesajlar.sesKayitYolu()
            gecen = 0; baslangic = Date.now(); kayitta = true; gonderilecek = false
            kaydedici.record()
        }
        function bitir(gonder) { gonderilecek = gonder; kayitta = false; kaydedici.stop() }

        visible: kayitta
        Rectangle {
            id: iptalD
            x: 14; anchors.verticalCenter: parent.verticalCenter; width: 30; height: 30; radius: 15
            color: ipFa.containsMouse ? Tema.uzerinde : "transparent"; border.width: 1; border.color: Tema.cizgi
            Simge { anchors.centerIn: parent; kod: 0xF0156; boyut: 17; color: Tema.metin2 }
            MouseArea { id: ipFa; anchors.fill: parent; hoverEnabled: true; onClicked: kayit.bitir(false) }
            C.ToolTip.visible: ipFa.containsMouse; C.ToolTip.delay: 500; C.ToolTip.text: "Vazgeç"
        }
        Rectangle {
            anchors.left: iptalD.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter; height: 32; radius: 16
            color: Tema.koyu ? "#1C1C1E" : "#FFFFFF"; border.width: 1; border.color: Tema.koyu ? "#48484A" : "#D1D1D6"
            Rectangle {
                id: nokta; x: 14; anchors.verticalCenter: parent.verticalCenter; width: 10; height: 10; radius: 5; color: Tema.kirmizi
                SequentialAnimation on opacity { running: kayit.kayitta; loops: Animation.Infinite
                    NumberAnimation { to: 0.25; duration: 600 } NumberAnimation { to: 1; duration: 600 } }
            }
            Text {
                anchors.left: nokta.right; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
                text: "Kaydediliyor  " + Math.floor(kayit.gecen / 60000) + ":" + ("0" + Math.floor(kayit.gecen / 1000) % 60).slice(-2)
                color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.features: { "tnum": 1 }
            }
            Rectangle {
                anchors.right: parent.right; anchors.rightMargin: 3; anchors.verticalCenter: parent.verticalCenter
                width: 26; height: 26; radius: 13; color: y.gonderRenk
                Simge { anchors.centerIn: parent; kod: 0xF005D; boyut: 17; color: "white" }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: kayit.bitir(true) }
            }
        }
    }
}
