import QtQuick
import QtQuick.Window
import QtQuick.Effects
import org.kde.layershell as LS
import Angora

// Kilit ekranı (macOS Sonoma/Sequoia gibi): tüm pencerelerin üstünde, klavye yalnız burada.
// Her ekranda bir pencere: hafif bulanık, koyulaştırılmış duvar kâğıdı ve büyük saat.
// Hesap resmi, ad ve şifre alanı yalnız birincil ekranda. Boşta kalınca yalnız saat kalır; dokunuş ya da tuş geri getirir.
Item {
    id: k

    property date simdi: new Date()
    property bool bekliyor: false        // PAM yanıtı bekleniyor
    property bool aciliyor: false        // kilit açıldı: çıkış animasyonu
    property bool etkin: true            // false: boşta, yalnız saat
    property bool yaziyor: false         // şifre alanında yazı var (arka plan biraz daha bulanır)
    // Parmak izi: şifreyle aynı anda beklenir (Ayarlar → Parmak İzi ve Şifre → Kilit ekranını açma)
    property bool parmakHazir: false
    property string parmakDurum: ""      // "", "hata", "tamam"
    property string ileti: ""
    property int capsLed: -1             // 1 açık, 0 kapalı, -1 LED okunamadı
    property bool capsTahmin: false      // LED yoksa tuşlardan tahmin
    readonly property bool caps: capsLed >= 0 ? capsLed === 1 : capsTahmin
    property var duzen: ({ kisa: "", sayi: 0 })
    readonly property string duvar: Sistem.ayarlar.duvar || "/usr/share/backgrounds/angora/kapadokya.jpg"
    readonly property bool saat24: Sistem.ayarlar.saat_24 !== false
    // Açık renkli duvar kâğıdında yazılar okunsun: parlaklığa göre ek koyuluk (0–0.3)
    readonly property real ekKoyu: Math.max(0, Math.min(0.3, (Kilit.parlaklik(duvar) - 0.38) * 0.7))
    signal sallaIstendi()
    signal sifreTemizlendi()

    function uyar(m) { k.ileti = m; iletiSil.restart(); k.sallaIstendi() }
    function uyan() { if (k.aciliyor) return; k.etkin = true; bosta.restart() }
    function ac() { if (k.aciliyor) return; k.aciliyor = true; Sistem.sesCal("kilit-acildi"); kapanis.start() }
    function durumOku() {
        k.capsLed = Kilit.capsLock()
        var d = Kilit.klavyeDuzeni()
        if (d.kisa !== k.duzen.kisa || d.sayi !== k.duzen.sayi) k.duzen = d
    }

    Timer { interval: 1000; running: true; repeat: true; onTriggered: k.simdi = new Date() }
    Timer { id: iletiSil; interval: 2600; onTriggered: { k.ileti = ""; k.parmakDurum = "" } }
    Timer { id: bosta; interval: 30000; running: k.etkin && !k.bekliyor && !k.yaziyor; onTriggered: k.etkin = false }
    Timer { interval: 1200; running: k.etkin && !k.aciliyor; repeat: true; triggeredOnStart: true; onTriggered: k.durumOku() }
    Timer { id: kapanis; interval: 430; onTriggered: Uyg.cik() }

    Component.onCompleted: if (Sistem.ayarlar.parmakKilit !== false) Parmak.dogrulaBaslat()
    Connections { target: Kilit
        function onSonuc(ok) {
            k.bekliyor = false
            if (ok) { Parmak.dogrulaDurdur(); k.ac(); return }
            k.sifreTemizlendi(); k.uyar("Şifre yanlış")
        } }
    Connections { target: Parmak
        function onDogrulamaHazir() { k.parmakHazir = true }
        function onDogrulandi() { k.parmakDurum = "tamam"; k.ileti = ""; k.ac() }
        function onDogrulamaOlayi(sonuc, m) {
            if (sonuc === "verify-no-match") { k.parmakDurum = "hata"; k.uyan(); k.uyar("Parmak izi tanınmadı. Yeniden deneyin ya da şifrenizi girin.") }
            else if (m) { k.ileti = m; iletiSil.restart() }
        }
        function onDogrulamaBitti(neden) { k.parmakHazir = false } }

    Instantiator {
        model: Qt.application.screens
        delegate: Window {
            id: w
            required property var modelData
            readonly property bool birincil: Qt.application.screens.length < 2 || modelData.name === Kilit.birincilEkran
            readonly property real dpr: modelData.devicePixelRatio || 1
            // Ekran boyutuna göre ölçek (1440×900 = 1)
            readonly property real o: Math.max(0.8, Math.min(1.6, Math.min(width / 1440, height / 900)))
            property bool girdi: false   // açılış animasyonu

            screen: modelData
            visible: true
            width: modelData.width; height: modelData.height
            color: "transparent"          // kilit açılınca masaüstü yumuşakça belirir
            title: "Angora Kilit"
            LS.Window.layer: LS.Window.LayerOverlay
            LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
            LS.Window.exclusionZone: -1
            LS.Window.keyboardInteractivity: w.birincil ? LS.Window.KeyboardInteractivityExclusive : LS.Window.KeyboardInteractivityNone
            LS.Window.scope: "angora-kilit"

            Timer { running: true; interval: 40; onTriggered: { w.girdi = true; if (w.birincil) { w.requestActivate(); parola.forceActiveFocus() } } }
            Connections { target: k
                function onSallaIstendi() { if (w.birincil) salla.restart() }
                function onSifreTemizlendi() { parola.text = "" }
                function onEtkinChanged() { if (k.etkin && w.birincil) parola.forceActiveFocus() } }

            Item {
                id: sahne
                anchors.fill: parent
                opacity: k.aciliyor ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 400; easing.type: Easing.InOutQuad } }

                // ── Arka plan: duvar kâğıdı, hafif bulanık ve koyu ──
                Rectangle { anchors.fill: parent; color: "black" }
                Image {
                    id: duvar
                    anchors.fill: parent
                    source: "file://" + k.duvar
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(Math.ceil(w.width * w.dpr), Math.ceil(w.height * w.dpr))
                    asynchronous: true
                    visible: false
                }
                MultiEffect {
                    anchors.fill: parent
                    source: duvar
                    autoPaddingEnabled: false
                    blurEnabled: true; blurMax: 64
                    blur: k.yaziyor && w.birincil ? 0.8 : (k.etkin ? 0.45 : 0.3)
                    saturation: 0.12
                    brightness: -0.06
                    opacity: duvar.status === Image.Ready ? 1 : 0
                    Behavior on blur { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 500 } }
                }
                // Okunabilirlik: üstte saat, altta hesap için yumuşak koyuluk
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "#4D000000" }
                        GradientStop { position: 0.32; color: "#14000000" }
                        GradientStop { position: 0.6; color: "#14000000" }
                        GradientStop { position: 1.0; color: "#73000000" }
                    }
                }
                Rectangle { anchors.fill: parent; color: "black"; opacity: k.etkin ? k.ekKoyu : k.ekKoyu + 0.18
                            Behavior on opacity { NumberAnimation { duration: 700 } } }

                // Fare kıpırdayınca ya da tıklanınca uyan
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    property point son: Qt.point(-1, -1)
                    onPositionChanged: (m) => {
                        if (son.x >= 0 && (Math.abs(m.x - son.x) > 3 || Math.abs(m.y - son.y) > 3)) k.uyan()
                        son = Qt.point(m.x, m.y)
                    }
                    onPressed: { k.uyan(); if (w.birincil) parola.forceActiveFocus() }
                }

                // ── Üst: tarih ve büyük saat (her ekranda) ──
                Item {
                    id: saatKap
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height * 0.075 + (w.girdi ? 0 : -14 * w.o) + (k.aciliyor ? -40 * w.o : 0)
                    width: saatSut.width; height: saatSut.height
                    opacity: w.girdi ? 1 : 0
                    Behavior on y { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
                    layer.enabled: true
                    layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "#000000"; shadowOpacity: 0.22; shadowBlur: 0.7; shadowVerticalOffset: 1 }
                    Column {
                        id: saatSut
                        spacing: -6 * w.o
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: k.simdi.toLocaleDateString(Qt.locale("tr_TR"), "d MMMM dddd")
                            color: "#E6FFFFFF"; font.family: Tema.yazi; font.pixelSize: Math.round(21 * w.o); font.weight: Font.DemiBold
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: k.simdi.toLocaleTimeString(Qt.locale("tr_TR"), k.saat24 ? "HH:mm" : "h:mm")
                            color: "#F2FFFFFF"; font.family: "Inter Display"; font.pixelSize: Math.round(124 * w.o)
                            font.weight: Font.Normal; font.letterSpacing: -2.5 * w.o
                            font.features: { "tnum": 1 }
                        }
                    }
                }

                // ── Sağ üst: klavye düzeni, ağ, pil (birincil ekran) ──
                Row {
                    visible: w.birincil
                    anchors.right: parent.right; anchors.top: parent.top
                    anchors.rightMargin: 18 * w.o; anchors.topMargin: 12 * w.o
                    spacing: 14 * w.o
                    opacity: w.girdi ? (k.etkin ? 0.95 : 0.6) : 0
                    Behavior on opacity { NumberAnimation { duration: 500 } }
                    // Klavye düzeni (birden çoksa tıklayınca değişir)
                    Rectangle {
                        visible: k.duzen.kisa !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        width: duzenYazi.implicitWidth + 12 * w.o; height: 20 * w.o; radius: 5 * w.o
                        color: dm.containsMouse && k.duzen.sayi > 1 ? "#40FFFFFF" : "#26FFFFFF"
                        border.width: 0.5; border.color: "#33FFFFFF"
                        Text { id: duzenYazi; anchors.centerIn: parent; text: k.duzen.kisa; color: "white"
                               font.family: Tema.yazi; font.pixelSize: Math.round(11 * w.o); font.weight: Font.DemiBold }
                        MouseArea { id: dm; anchors.fill: parent; hoverEnabled: true; enabled: k.duzen.sayi > 1
                                    onClicked: { Kilit.klavyeDegistir(); k.durumOku(); parola.forceActiveFocus() } }
                    }
                    Simge {
                        visible: Sistem.durum.ethernet || (Sistem.durum.wifiAcik && Sistem.durum.wifiAg !== "")
                        anchors.verticalCenter: parent.verticalCenter
                        kod: Sistem.durum.wifiAg === "" ? Tema.i.ethernet
                             : Sistem.durum.wifiGuc > 66 ? Tema.i.wifi : Sistem.durum.wifiGuc > 33 ? Tema.i.wifi2 : Tema.i.wifi1
                        boyut: Math.round(17 * w.o); color: "white"
                    }
                    Row {
                        visible: Sistem.durum.pil >= 0
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6 * w.o
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "%" + Sistem.durum.pil; color: "white"
                               font.family: Tema.yazi; font.pixelSize: Math.round(12 * w.o); font.weight: Font.Medium; font.features: { "tnum": 1 } }
                        // macOS gibi yatay pil
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 25 * w.o; height: 12 * w.o
                            Rectangle {
                                id: pilGovde
                                width: 22.5 * w.o; height: parent.height; radius: 3.5 * w.o
                                color: "transparent"; border.width: 1; border.color: "#A6FFFFFF"; antialiasing: true
                                Rectangle {
                                    x: 2 * w.o; y: 2 * w.o; height: parent.height - 4 * w.o; radius: 1.6 * w.o
                                    width: Math.max(2 * w.o, (parent.width - 4 * w.o) * Math.min(100, Sistem.durum.pil) / 100)
                                    color: Sistem.durum.sarj ? "#30D158" : (Sistem.durum.pil <= 20 ? "#FF453A" : "white")
                                }
                            }
                            Rectangle { x: pilGovde.width + 1 * w.o; anchors.verticalCenter: parent.verticalCenter
                                        width: 1.6 * w.o; height: 4.5 * w.o; radius: 0.8 * w.o; color: "#A6FFFFFF" }
                            Simge { visible: Sistem.durum.sarj; anchors.centerIn: pilGovde; kod: Tema.i.enerji; boyut: Math.round(11 * w.o)
                                    color: "white"; style: Text.Outline; styleColor: "#66000000" }
                        }
                    }
                }

                // ── Alt: hesap resmi, ad, şifre alanı (yalnız birincil ekran) ──
                Column {
                    id: kutu
                    visible: w.birincil
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height * 0.635 + (k.etkin && w.girdi ? 0 : 16 * w.o)
                    spacing: 0
                    opacity: k.etkin && w.girdi && !k.aciliyor ? 1 : 0
                    Behavior on y { NumberAnimation { duration: 520; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: k.etkin ? 420 : 600; easing.type: Easing.OutCubic } }

                    ProfilResmi {
                        anchors.horizontalCenter: parent.horizontalCenter
                        boyut: Math.round(76 * w.o)
                        kaynak: Kilit.avatar
                        memoji: Kilit.memoji
                        ad: Kilit.tamAd
                        golge: true
                        halkaRengi: "#4DFFFFFF"
                        yazi: Tema.yazi
                        MouseArea { anchors.fill: parent; onClicked: { k.uyan(); parola.forceActiveFocus() } }
                    }
                    Item { width: 1; height: 12 * w.o }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Kilit.tamAd
                        color: "white"; font.family: Tema.yazi; font.pixelSize: Math.round(16 * w.o); font.weight: Font.DemiBold
                        layer.enabled: true
                        layer.effect: MultiEffect { shadowEnabled: true; shadowOpacity: 0.3; shadowBlur: 0.5; shadowVerticalOffset: 1 }
                    }
                    Item { width: 1; height: 14 * w.o }

                    // Şifre alanı: buzlu cam hap
                    Item {
                        id: alanKap
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 228 * w.o; height: 32 * w.o
                        Item {
                            id: alan
                            width: parent.width; height: parent.height
                            Rectangle {
                                anchors.fill: parent; radius: height / 2
                                color: parola.activeFocus ? "#47FFFFFF" : "#38FFFFFF"
                                border.width: 0.5; border.color: "#4DFFFFFF"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                            // Üst kenarda ince parıltı (akrilik)
                            Rectangle {
                                x: parent.height / 2; width: parent.width - parent.height; height: 1; y: 0.5
                                gradient: Gradient { orientation: Gradient.Horizontal
                                    GradientStop { position: 0; color: "#00FFFFFF" } GradientStop { position: 0.5; color: "#40FFFFFF" } GradientStop { position: 1; color: "#00FFFFFF" } }
                            }
                            // Parmak izi simgesi: okuyucu beklerken soluk nabız, tanınmayınca kırmızı, tanınınca yeşil
                            Simge {
                                id: parmakSimge
                                visible: k.parmakHazir || k.parmakDurum === "tamam"
                                anchors.left: parent.left; anchors.leftMargin: 9 * w.o; anchors.verticalCenter: parent.verticalCenter
                                kod: Tema.i.parmakIzi; boyut: Math.round(17 * w.o)
                                color: k.parmakDurum === "hata" ? "#FF6961" : k.parmakDurum === "tamam" ? "#30D158" : "white"
                                Behavior on color { ColorAnimation { duration: 150 } }
                                SequentialAnimation on opacity { running: parmakSimge.visible && k.parmakDurum === ""; loops: Animation.Infinite
                                    NumberAnimation { to: 0.55; duration: 1100; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 1; duration: 1100; easing.type: Easing.InOutSine } }
                            }
                            TextInput {
                                id: parola
                                anchors.fill: parent
                                anchors.leftMargin: parmakSimge.visible ? 32 * w.o : 14 * w.o
                                anchors.rightMargin: 34 * w.o
                                verticalAlignment: TextInput.AlignVCenter
                                echoMode: TextInput.Password; passwordCharacter: "●"; passwordMaskDelay: 0
                                color: "white"; selectionColor: "#660A84FF"
                                font.family: Tema.yazi; font.pixelSize: Math.round(13 * w.o)
                                font.letterSpacing: text ? 1.5 * w.o : 0
                                clip: true
                                enabled: !k.bekliyor && !k.aciliyor
                                focus: w.birincil
                                // Sesli Anlatım: parola alanı adıyla okunur (yazılan harfler okunmaz, "yıldız" denir)
                                Accessible.role: Accessible.EditableText
                                Accessible.passwordEdit: true
                                Accessible.name: k.parmakHazir ? "Parmak izi ya da şifre" : "Şifre"
                                Accessible.description: k.ileti || ""
                                onTextChanged: { k.yaziyor = text.length > 0; if (text) { k.uyan(); if (!k.bekliyor) k.ileti = "" } }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !parola.text
                                    text: k.parmakHazir ? "Parmak izi ya da şifre" : "Şifreyi girin"
                                    color: "#A6FFFFFF"; font.family: Tema.yazi; font.pixelSize: parola.font.pixelSize
                                }
                                onAccepted: if (text && !k.bekliyor) { k.bekliyor = true; Kilit.dogrula(text) }
                                Keys.onPressed: (e) => {
                                    k.uyan()
                                    if (e.key === Qt.Key_CapsLock) { k.capsTahmin = !k.capsTahmin; Qt.callLater(k.durumOku); return }
                                    var t = e.text
                                    if (t && t.length === 1 && t.toLowerCase() !== t.toUpperCase()) {
                                        var shift = (e.modifiers & Qt.ShiftModifier) !== 0
                                        k.capsTahmin = (t === t.toUpperCase()) !== shift
                                    }
                                }
                                Keys.onEscapePressed: { if (text) text = ""; else k.etkin = false }
                            }
                            // Sağ: Caps Lock / ok düğmesi / bekleme halkası
                            Item {
                                anchors.right: parent.right; anchors.rightMargin: 4 * w.o; anchors.verticalCenter: parent.verticalCenter
                                width: 24 * w.o; height: 24 * w.o
                                Simge { anchors.centerIn: parent; visible: k.caps && !parola.text && !k.bekliyor
                                        kod: 0xF0632; boyut: Math.round(16 * w.o); color: "#D9FFFFFF" }
                                Rectangle {
                                    anchors.fill: parent; radius: width / 2
                                    visible: parola.text.length > 0 && !k.bekliyor
                                    color: om.pressed ? "#8CFFFFFF" : (om.containsMouse ? "#73FFFFFF" : "#59FFFFFF")
                                    Simge { anchors.centerIn: parent; kod: 0xF0054; boyut: Math.round(15 * w.o); color: "white" }
                                    MouseArea { id: om; anchors.fill: parent; hoverEnabled: true; onClicked: parola.accepted() }
                                }
                                Item {
                                    anchors.fill: parent; visible: k.bekliyor
                                    Repeater {
                                        model: 8
                                        Rectangle {
                                            required property int index
                                            x: parent.width / 2 - width / 2 + Math.cos(index / 8 * 2 * Math.PI) * 7 * w.o
                                            y: parent.height / 2 - height / 2 + Math.sin(index / 8 * 2 * Math.PI) * 7 * w.o
                                            width: 2.5 * w.o; height: 2.5 * w.o; radius: width / 2; color: "white"
                                            opacity: ((index - donus.adim + 8) % 8) / 8 + 0.15
                                        }
                                    }
                                    Timer { id: donus; property int adim: 0; interval: 90; repeat: true; running: k.bekliyor; onTriggered: adim = (adim + 1) % 8 }
                                }
                            }
                        }
                        // Yanlış şifre / tanınmayan parmak izi: alan sallanır
                        SequentialAnimation {
                            id: salla
                            NumberAnimation { target: alan; property: "x"; to: -14 * w.o; duration: 50 }
                            NumberAnimation { target: alan; property: "x"; to: 14 * w.o; duration: 70 }
                            NumberAnimation { target: alan; property: "x"; to: -10 * w.o; duration: 60 }
                            NumberAnimation { target: alan; property: "x"; to: 6 * w.o; duration: 50 }
                            NumberAnimation { target: alan; property: "x"; to: 0; duration: 40 }
                            ScriptAction { script: parola.forceActiveFocus() }
                        }
                    }
                    Item { width: 1; height: 10 * w.o }
                    // Uyarı (yanlış şifre, tanınmayan parmak izi, Caps Lock); yüksekliği sabit, düzen zıplamaz
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        height: Math.round(16 * w.o)
                        text: k.ileti !== "" ? k.ileti : (k.caps ? "Caps Lock açık" : "")
                        color: "#F2FFFFFF"; font.family: Tema.yazi; font.pixelSize: Math.round(12 * w.o); font.weight: Font.Medium
                        layer.enabled: text !== ""
                        layer.effect: MultiEffect { shadowEnabled: true; shadowOpacity: 0.35; shadowBlur: 0.4 }
                    }
                }

                // ── En alt: Kullanıcı Değiştir · Uyku · Yeniden Başlat · Kapat (birincil ekran) ──
                Row {
                    visible: w.birincil
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 26 * w.o
                    spacing: 30 * w.o
                    layer.enabled: true
                    layer.effect: MultiEffect { shadowEnabled: true; shadowOpacity: 0.3; shadowBlur: 0.4; shadowVerticalOffset: 1 }
                    opacity: k.etkin && w.girdi && !k.aciliyor ? 1 : 0
                    enabled: k.etkin
                    Behavior on opacity { NumberAnimation { duration: 500 } }
                    Repeater {
                        model: (Kilit.digerKullanici ? [[Tema.i.kullanici, "Kullanıcı Değiştir", "kullanici"]] : [])
                               .concat([[Tema.i.uyku, "Uyku", "uyku"], [Tema.i.yenidenBaslat, "Yeniden Başlat", "yeniden"], [Tema.i.guc, "Kapat", "kapat"]])
                        Column {
                            required property var modelData
                            spacing: 5 * w.o
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 32 * w.o; height: 32 * w.o; radius: width / 2
                                color: gm.pressed ? "#59FFFFFF" : (gm.containsMouse ? "#40FFFFFF" : "#26FFFFFF")
                                border.width: 0.5; border.color: "#33FFFFFF"
                                activeFocusOnTab: true
                                Accessible.role: Accessible.Button; Accessible.name: modelData[1]
                                Accessible.onPressAction: modelData[2] === "kullanici" ? Kilit.kullaniciDegistir() : Sistem.guc(modelData[2])
                                Keys.onReturnPressed: modelData[2] === "kullanici" ? Kilit.kullaniciDegistir() : Sistem.guc(modelData[2])
                                OdakHalkasi { }
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Simge { anchors.centerIn: parent; kod: modelData[0]; boyut: Math.round(16 * w.o); color: "white" }
                                MouseArea { id: gm; anchors.fill: parent; hoverEnabled: true
                                            onClicked: modelData[2] === "kullanici" ? Kilit.kullaniciDegistir() : Sistem.guc(modelData[2]) }
                            }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[1]
                                   color: gm.containsMouse ? "white" : "#CCFFFFFF"; font.family: Tema.yazi; font.pixelSize: Math.round(11 * w.o) }
                        }
                    }
                }
            }
        }
    }
}
