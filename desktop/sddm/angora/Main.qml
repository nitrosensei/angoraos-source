import QtQuick
import QtQuick.Effects

// AngoraOS giriş ekranı (SDDM, Qt6) — macOS giriş penceresi gibi:
// üstte tarih + büyük saat, altta hesap resmi, ad ve hap biçimli parola alanı; arkada kullanıcının kendi
// duvar kâğıdı (/var/lib/angora/giris/<ad>/duvar.jpg, kabuk eşitler). Birden çok hesapta önce hesap seçilir.
Rectangle {
    id: kok
    width: 1920; height: 1080
    color: "black"

    readonly property string yazi: "Inter"
    readonly property string simgeYazi: mdi.name
    readonly property string giris: "/var/lib/angora/giris/"
    // Erişilebilirlik (angora/erisim.py isaret_yaz): hesaplardan birinde Sesli Anlatım / büyük metin açıksa
    // /var/lib/angora/giris/<ad>/sesli.png, buyuk.png işaretleri bulunur. SDDM'de genel kısayol yok; Süper+Alt+S
    // ve Ctrl+Alt+Z burada temanın kendi konuşmasını açıp kapatır.
    property bool sesliIsaret: false
    property bool buyukIsaret: false
    property bool sesli: sesliIsaret
    readonly property real o: Math.max(0.75, Math.min(width / 1440, height / 900)) * (buyukIsaret ? 1.3 : 1)   // ekran boyutuna göre ölçek
    property var hesaplar: []              // [{ad, gercek, simge}]
    property int secili: -1                // -1: hesap listesi (birden çok hesap varsa)
    property int oturum: 0
    property bool bekliyor: false
    property bool klavyeyle: false
    property string hata: ""
    property date simdi: new Date()
    // Parmak izi: angora-giris-parmak hizmeti okuyucuyu parolayla aynı anda dinler, durumunu bu dosyaya yazar
    property var parmak: null              // {kullanici, durum: bekliyor|tanimadi|tanindi|dur, sira}
    property bool parmakla: false          // süren giriş isteği parmak iziyle
    property bool parmakYanlis: false
    readonly property bool parmakHazir: !!parmak && !!hesap && parmak.kullanici === hesap.ad && parmak.durum !== "dur"
    readonly property var hesap: secili >= 0 ? hesaplar[secili] : null
    // Birden çok ekranda giriş alanı yalnız ana ekranda; diğerlerinde yalnız duvar kâğıdı (SDDM her ekrana ayrı yükler)
    readonly property bool birincil: typeof primaryScreen === "undefined" ? true : primaryScreen

    // Dil: sistem dili (/etc/default/locale, SDDM hizmeti okur). Türkçe asıl metindir; diğer diller sözlükten.
    readonly property string dil: Qt.locale().name.substring(0, 2)
    readonly property var sozluk: ({
        en: { "Parmak izi ya da parola": "Fingerprint or Password", "Parmak izi tanınmadı": "Fingerprint not recognized",
              "Parola yanlış": "Incorrect password", "Parolayı Girin": "Enter Password", "Caps Lock açık": "Caps Lock is on",
              "Oturum açılıyor…": "Signing in…", "Diğer Kullanıcılar": "Other Users", "Uyku": "Sleep", "Yeniden Başlat": "Restart", "Kapat": "Shut Down" },
        de: { "Parmak izi ya da parola": "Fingerabdruck oder Passwort", "Parmak izi tanınmadı": "Fingerabdruck nicht erkannt",
              "Parola yanlış": "Falsches Passwort", "Parolayı Girin": "Passwort eingeben", "Caps Lock açık": "Feststelltaste aktiv",
              "Oturum açılıyor…": "Anmelden …", "Diğer Kullanıcılar": "Andere Benutzer", "Uyku": "Ruhezustand", "Yeniden Başlat": "Neustart", "Kapat": "Ausschalten" },
        fr: { "Parmak izi ya da parola": "Empreinte ou mot de passe", "Parmak izi tanınmadı": "Empreinte non reconnue",
              "Parola yanlış": "Mot de passe incorrect", "Parolayı Girin": "Saisir le mot de passe", "Caps Lock açık": "Verr. Maj activé",
              "Oturum açılıyor…": "Connexion…", "Diğer Kullanıcılar": "Autres utilisateurs", "Uyku": "Suspendre", "Yeniden Başlat": "Redémarrer", "Kapat": "Éteindre" },
        es: { "Parmak izi ya da parola": "Huella o contraseña", "Parmak izi tanınmadı": "Huella no reconocida",
              "Parola yanlış": "Contraseña incorrecta", "Parolayı Girin": "Introducir contraseña", "Caps Lock açık": "Bloq Mayús activado",
              "Oturum açılıyor…": "Iniciando sesión…", "Diğer Kullanıcılar": "Otros usuarios", "Uyku": "Reposo", "Yeniden Başlat": "Reiniciar", "Kapat": "Apagar" },
        it: { "Parmak izi ya da parola": "Impronta o password", "Parmak izi tanınmadı": "Impronta non riconosciuta",
              "Parola yanlış": "Password errata", "Parolayı Girin": "Inserisci la password", "Caps Lock açık": "Bloc Maiusc attivo",
              "Oturum açılıyor…": "Accesso in corso…", "Diğer Kullanıcılar": "Altri utenti", "Uyku": "Stop", "Yeniden Başlat": "Riavvia", "Kapat": "Spegni" },
        nl: { "Parmak izi ya da parola": "Vingerafdruk of wachtwoord", "Parmak izi tanınmadı": "Vingerafdruk niet herkend",
              "Parola yanlış": "Onjuist wachtwoord", "Parolayı Girin": "Voer wachtwoord in", "Caps Lock açık": "Caps Lock staat aan",
              "Oturum açılıyor…": "Inloggen…", "Diğer Kullanıcılar": "Andere gebruikers", "Uyku": "Slaapstand", "Yeniden Başlat": "Herstart", "Kapat": "Uitschakelen" },
        pl: { "Parmak izi ya da parola": "Odcisk palca lub hasło", "Parmak izi tanınmadı": "Nie rozpoznano odcisku",
              "Parola yanlış": "Nieprawidłowe hasło", "Parolayı Girin": "Wprowadź hasło", "Caps Lock açık": "Caps Lock jest włączony",
              "Oturum açılıyor…": "Logowanie…", "Diğer Kullanıcılar": "Inni użytkownicy", "Uyku": "Uśpij", "Yeniden Başlat": "Uruchom ponownie", "Kapat": "Wyłącz" },
        ru: { "Parmak izi ya da parola": "Отпечаток или пароль", "Parmak izi tanınmadı": "Отпечаток не распознан",
              "Parola yanlış": "Неверный пароль", "Parolayı Girin": "Введите пароль", "Caps Lock açık": "Включён Caps Lock",
              "Oturum açılıyor…": "Вход…", "Diğer Kullanıcılar": "Другие пользователи", "Uyku": "Сон", "Yeniden Başlat": "Перезагрузить", "Kapat": "Выключить" },
        az: { "Parmak izi ya da parola": "Barmaq izi və ya parol", "Parmak izi tanınmadı": "Barmaq izi tanınmadı",
              "Parola yanlış": "Parol yanlışdır", "Parolayı Girin": "Parolu daxil edin", "Caps Lock açık": "Caps Lock aktivdir",
              "Oturum açılıyor…": "Daxil olunur…", "Diğer Kullanıcılar": "Digər istifadəçilər", "Uyku": "Yuxu", "Yeniden Başlat": "Yenidən başlat", "Kapat": "Söndür" },
        ar: { "Parmak izi ya da parola": "بصمة الإصبع أو كلمة المرور", "Parmak izi tanınmadı": "لم يتم التعرف على البصمة",
              "Parola yanlış": "كلمة المرور غير صحيحة", "Parolayı Girin": "أدخل كلمة المرور", "Caps Lock açık": "مفتاح Caps Lock مفعّل",
              "Oturum açılıyor…": "جارٍ تسجيل الدخول…", "Diğer Kullanıcılar": "مستخدمون آخرون", "Uyku": "سكون", "Yeniden Başlat": "إعادة التشغيل", "Kapat": "إيقاف التشغيل" }
    })
    function t(s) { var d = sozluk[dil]; return d && d[s] ? d[s] : s }

    FontLoader { id: mdi; source: "file:///usr/share/angora/fonts/materialdesignicons-webfont.ttf" }
    Repeater {
        model: kok.hesaplar
        Item {
            required property var modelData
            Image { visible: false; source: kok.giris + modelData.ad + "/sesli.png"; onStatusChanged: if (status === Image.Ready) kok.sesliIsaret = true }
            Image { visible: false; source: kok.giris + modelData.ad + "/buyuk.png"; onStatusChanged: if (status === Image.Ready) kok.buyukIsaret = true }
        }
    }
    Loader { id: konusmaci; active: kok.sesli; source: "Konusmaci.qml"; onLoaded: kok.durumuSoyle(true) }
    function soyle(m) { if (konusmaci.item) konusmaci.item.soyle(m) }
    function durumuSoyle(tam) {
        var m = tam ? (kok.dil === "tr" ? "Giriş ekranı. Sesli Anlatım açık. " : "Login screen. VoiceOver on. ") : ""
        if (kok.secili >= 0 && kok.hesap) m += kok.hesap.gercek + ". " + kok.t("Parolayı Girin")
        else if (kok.hesaplar.length) m += kok.hesaplar[Math.max(0, liste.vurgu)].gercek + (kok.dil === "tr" ? ". Seçmek için Enter, diğer hesaplar için sol ve sağ ok." : ". Press Enter to select, left and right arrows for other users.")
        kok.soyle(m)
    }
    Shortcut {
        sequences: ["Meta+Alt+S", "Ctrl+Alt+Z"]; context: Qt.ApplicationShortcut
        onActivated: { if (kok.sesli && konusmaci.item) konusmaci.item.soyle(kok.dil === "tr" ? "Sesli Anlatım kapalı" : "VoiceOver off"); kok.sesli = !kok.sesli }
    }
    onSeciliChanged: if (sesli) Qt.callLater(durumuSoyle, false)
    onHataChanged: if (sesli && hata) soyle(hata)
    onBekliyorChanged: if (sesli && bekliyor) soyle(t("Oturum açılıyor…"))
    Timer { interval: 1000; running: true; repeat: true; onTriggered: kok.simdi = new Date() }

    // Hesaplar ve oturumlar (modellerden diziye)
    Repeater {
        model: userModel
        delegate: Item {
            required property int index
            required property string name
            required property string realName
            required property string icon
            Component.onCompleted: {
                var a = kok.hesaplar.slice()
                a[index] = { ad: name, gercek: realName || name, simge: icon }
                kok.hesaplar = a
                if (userModel.count === 1) kok.sec(0)
                else if (userModel.lastUser === name) liste.vurgu = index
            }
        }
    }
    Repeater {
        model: sessionModel
        delegate: Item {
            required property int index
            required property string name
            Component.onCompleted: if (name === "AngoraOS") kok.oturum = index
        }
    }

    Timer {
        interval: 250; repeat: true; running: kok.birincil && !kok.bekliyor; triggeredOnStart: true
        onTriggered: {
            var x = new XMLHttpRequest()
            x.onreadystatechange = function () {
                if (x.readyState !== XMLHttpRequest.DONE) return
                var d = null
                try { d = JSON.parse(x.responseText) } catch (e) {}
                if (!d) { kok.parmak = null; return }
                if (kok.parmak && kok.parmak.sira === d.sira) return
                kok.parmak = d
                kok.parmakOlayi(d)
            }
            x.open("GET", "file:///run/angora-giris/durum.json"); x.send()
        }
    }
    Timer { id: parmakSil; interval: 2600; onTriggered: { if (kok.parmakYanlis) kok.hata = ""; kok.parmakYanlis = false } }
    function parmakOlayi(d) {
        if (d.durum === "tanindi" && !bekliyor) {
            for (var i = 0; i < hesaplar.length; i++)
                if (hesaplar[i] && hesaplar[i].ad === d.kullanici) {
                    if (secili !== i) sec(i)
                    parmakYanlis = false; hata = ""; parmakla = true; bekliyor = true
                    sddm.login(d.kullanici, "", oturum)     // onayı PAM denetler, tema yalnız haber verir
                    return
                }
        } else if (d.durum === "tanimadi" && hesap && hesap.ad === d.kullanici && !bekliyor) {
            parmakYanlis = true; hata = t("Parmak izi tanınmadı"); salla.restart(); parmakSil.restart()
        }
    }

    function sec(i) { secili = i; hata = ""; parola.text = ""; if (i >= 0) parola.forceActiveFocus() }
    function girisYap() {
        if (bekliyor || !hesap) return
        bekliyor = true; hata = ""; parmakla = false; parmakYanlis = false
        sddm.login(hesap.ad, parola.text, oturum)
    }
    function yuz(h) { return h ? "file://" + giris + h.ad + "/yuz.png" : "" }

    Connections {
        target: sddm
        function onLoginFailed() { kok.bekliyor = false; kok.hata = kok.t(kok.parmakla ? "Parolayı Girin" : "Parola yanlış"); kok.parmakla = false; parola.text = ""; salla.start(); parola.forceActiveFocus() }
        function onLoginSucceeded() { kok.bekliyor = false }
    }

    // ── Arka plan: seçili hesabın duvar kâğıdı, yumuşak geçiş ──
    Item {
    id: arka
    anchors.fill: parent
    Image { id: varsayilan; anchors.fill: parent; source: config.background || "/usr/share/backgrounds/angora/kapadokya.jpg"
            fillMode: Image.PreserveAspectCrop; sourceSize.width: 2560; asynchronous: true }
    Image {
        id: kisisel
        anchors.fill: parent
        source: kok.hesap ? "file://" + kok.giris + kok.hesap.ad + "/duvar.jpg"
                          : (kok.hesaplar.length ? "file://" + kok.giris + kok.hesaplar[0].ad + "/duvar.jpg" : "")
        fillMode: Image.PreserveAspectCrop; sourceSize.width: 2560; asynchronous: true; cache: false
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 400 } }
    }
    }
    // Parola yazılırken arka plan hafifçe bulanıklaşır (macOS gibi)
    MultiEffect {
        anchors.fill: parent; source: arka
        blurEnabled: true; blurMax: 48
        blur: kok.secili >= 0 && parola.text.length > 0 ? 0.55 : 0.0
        Behavior on blur { NumberAnimation { duration: 300 } }
        opacity: blur > 0.01 ? 1 : 0
    }
    // Okunabilirlik: üstte ve altta hafif koyu geçiş
    Rectangle { anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#40000000" }
            GradientStop { position: 0.35; color: "#00000000" }
            GradientStop { position: 0.65; color: "#00000000" }
            GradientStop { position: 1.0; color: "#66000000" }
        }
    }

    // ── Sağ üst: klavye düzeni ──
    Row {
        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 14 * kok.o
        visible: kok.birincil
        spacing: 14 * kok.o
        Rectangle {
            visible: !!keyboard && keyboard.layouts.length > 0
            height: 22 * kok.o; width: duzen.implicitWidth + 14 * kok.o; radius: 5 * kok.o
            color: dm.containsMouse ? "#40FFFFFF" : "#26FFFFFF"
            Text { id: duzen; anchors.centerIn: parent
                   text: keyboard && keyboard.layouts.length ? String(keyboard.layouts[keyboard.currentLayout].shortName).toUpperCase() : ""
                   color: "white"; font.family: kok.yazi; font.pixelSize: 12 * kok.o; font.weight: Font.DemiBold }
            MouseArea { id: dm; anchors.fill: parent; hoverEnabled: true
                        onClicked: keyboard.currentLayout = (keyboard.currentLayout + 1) % keyboard.layouts.length }
        }
    }

    // ── Üst: tarih ve saat ──
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.075
        visible: kok.birincil
        spacing: -4 * kok.o
        Text { anchors.horizontalCenter: parent.horizontalCenter
               text: kok.simdi.toLocaleDateString(Qt.locale(), kok.dil === "tr" || kok.dil === "az" ? "d MMMM dddd" : "dddd, d MMMM")
               color: "#E8FFFFFF"; font.family: kok.yazi; font.pixelSize: 21 * kok.o; font.weight: Font.DemiBold }
        Text { anchors.horizontalCenter: parent.horizontalCenter
               text: kok.simdi.toLocaleTimeString(Qt.locale(), "HH:mm")
               color: "#F0FFFFFF"; font.family: kok.yazi; font.pixelSize: 104 * kok.o; font.weight: Font.DemiBold
               font.letterSpacing: -3 * kok.o
               style: Text.Raised; styleColor: "#18000000" }
    }

    // ── Hesap resmi: kusursuz daire. ProfilResmi.qml, desktop/qml/Angora/ProfilResmi.qml'nin kopyasıdır
    //    (SDDM ayrı Qt6 ortamında çalışır, Angora modülü yok). Eski hâlde Rectangle radius + clip kare resmi kırpmıyordu.
    component Yuz: ProfilResmi {
        property var h
        kaynak: kok.yuz(h)
        yedek: h ? h.simge : ""
        ad: h ? h.gercek : ""
        yazi: kok.yazi
        onbellek: false
        golge: true
        halkaRengi: "#4DFFFFFF"
    }

    // ── Alt: hesap listesi (birden çok hesap) ──
    Row {
        id: liste
        property int vurgu: 0
        onVurguChanged: if (kok.sesli && kok.secili < 0) kok.durumuSoyle(false)
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.70
        spacing: 34 * kok.o
        opacity: kok.secili < 0 ? 1 : 0
        visible: opacity > 0 && kok.birincil
        Behavior on opacity { NumberAnimation { duration: 220 } }
        Repeater {
            model: kok.hesaplar
            Item {
                id: hd
                required property var modelData
                required property int index
                width: Math.max(96 * kok.o, hsut.implicitWidth); height: hsut.implicitHeight
                scale: hm.pressed ? 0.95 : 1
                Behavior on scale { NumberAnimation { duration: 120 } }
                Column {
                    id: hsut
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 10 * kok.o
                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 80 * kok.o; height: 80 * kok.o
                        Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"
                                    border.width: 2; border.color: liste.vurgu === hd.index && kok.klavyeyle ? "#CCFFFFFF" : "transparent" }
                        Yuz { anchors.centerIn: parent; h: hd.modelData; boyut: 72 * kok.o; opacity: hm.containsMouse ? 1 : 0.92 }
                    }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: hd.modelData.gercek
                           color: "white"; font.family: kok.yazi; font.pixelSize: 14 * kok.o; font.weight: Font.DemiBold }
                }
                MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: kok.sec(hd.index) }
            }
        }
    }

    // ── Alt: seçili hesap + parola ──
    Column {
        id: girisKutu
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.66
        spacing: 12 * kok.o
        opacity: kok.secili >= 0 ? 1 : 0
        visible: opacity > 0 && kok.birincil
        Behavior on opacity { NumberAnimation { duration: 220 } }

        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 72 * kok.o; height: 72 * kok.o
            Yuz { anchors.fill: parent; h: kok.hesap; boyut: 72 * kok.o }
        }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: kok.hesap ? kok.hesap.gercek : ""
               color: "white"; font.family: kok.yazi; font.pixelSize: 16 * kok.o; font.weight: Font.DemiBold }

        Item {
            id: alanKap
            anchors.horizontalCenter: parent.horizontalCenter
            width: (parmakSimge.visible ? 236 : 196) * kok.o; height: 30 * kok.o
            Item {
                id: alan
                width: parent.width; height: parent.height
                // Buzlu cam hap
                Rectangle { anchors.fill: parent; radius: height / 2; color: parola.activeFocus ? "#52FFFFFF" : "#40FFFFFF"
                            border.width: 0.5; border.color: "#40FFFFFF" }
                // Parmak izi simgesi (kilit ekranındaki gibi): beklerken soluk nabız, tanınmayınca kırmızı, tanınınca yeşil
                Text {
                    id: parmakSimge
                    readonly property bool tamam: kok.parmakla && kok.bekliyor
                    visible: kok.parmakHazir
                    anchors.left: parent.left; anchors.leftMargin: 9 * kok.o; anchors.verticalCenter: parent.verticalCenter
                    text: String.fromCodePoint(0xF0237); font.family: kok.simgeYazi; font.pixelSize: 17 * kok.o
                    color: tamam ? "#30D158" : kok.parmakYanlis ? "#FF6961" : "white"
                    Behavior on color { ColorAnimation { duration: 150 } }
                    SequentialAnimation on opacity { running: parmakSimge.visible && !parmakSimge.tamam && !kok.parmakYanlis; loops: Animation.Infinite
                        NumberAnimation { to: 0.55; duration: 1100; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1; duration: 1100; easing.type: Easing.InOutSine } }
                }
                TextInput {
                    id: parola
                    anchors.fill: parent; anchors.leftMargin: (parmakSimge.visible ? 32 : 13) * kok.o; anchors.rightMargin: 34 * kok.o
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: TextInput.Password; passwordCharacter: "●"; passwordMaskDelay: 0
                    color: "white"; selectionColor: "#660A84FF"
                    font.family: kok.yazi; font.pixelSize: 13 * kok.o; font.letterSpacing: echoMode === TextInput.Password && text ? 1.5 : 0
                    enabled: !kok.bekliyor
                    focus: kok.secili >= 0 && kok.birincil
                    Accessible.role: Accessible.EditableText; Accessible.passwordEdit: true
                    Accessible.name: kok.t(kok.parmakHazir ? "Parmak izi ya da parola" : "Parolayı Girin"); Accessible.description: kok.hata
                    clip: true
                    Text { anchors.verticalCenter: parent.verticalCenter; visible: !parola.text
                           text: kok.t(kok.parmakHazir ? "Parmak izi ya da parola" : "Parolayı Girin"); color: "#B3FFFFFF"; font.family: kok.yazi; font.pixelSize: 13 * kok.o }
                    onAccepted: kok.girisYap()
                    onTextChanged: if (text) kok.hata = ""
                    Keys.onEscapePressed: { if (text) text = ""; else if (kok.hesaplar.length > 1) kok.sec(-1) }
                }
                // Sağ: Caps Lock / ilerleme / ok
                Item {
                    anchors.right: parent.right; anchors.rightMargin: 4 * kok.o; anchors.verticalCenter: parent.verticalCenter
                    width: 22 * kok.o; height: 22 * kok.o
                    Text { anchors.centerIn: parent; visible: (keyboard && keyboard.capsLock) && !parola.text && !kok.bekliyor
                           text: String.fromCodePoint(0xF0632); font.family: kok.simgeYazi; font.pixelSize: 15 * kok.o; color: "#D0FFFFFF" }
                    Rectangle {
                        anchors.fill: parent; radius: width / 2
                        visible: parola.text.length > 0 && !kok.bekliyor
                        color: om.pressed ? "#90FFFFFF" : (om.containsMouse ? "#70FFFFFF" : "#55FFFFFF")
                        Text { anchors.centerIn: parent; text: String.fromCodePoint(0xF0054); font.family: kok.simgeYazi
                               font.pixelSize: 15 * kok.o; color: "white" }
                        MouseArea { id: om; anchors.fill: parent; hoverEnabled: true; onClicked: kok.girisYap() }
                    }
                    // Dönen halka (oturum açılırken)
                    Item {
                        anchors.fill: parent; visible: kok.bekliyor
                        Repeater {
                            model: 8
                            Rectangle {
                                required property int index
                                x: parent.width / 2 - width / 2 + Math.cos(index / 8 * 2 * Math.PI) * 7 * kok.o
                                y: parent.height / 2 - height / 2 + Math.sin(index / 8 * 2 * Math.PI) * 7 * kok.o
                                width: 2.5 * kok.o; height: 2.5 * kok.o; radius: width / 2; color: "white"
                                opacity: ((index - donus.adim + 8) % 8) / 8 + 0.15
                            }
                        }
                        Timer { id: donus; property int adim: 0; interval: 90; repeat: true; running: kok.bekliyor; onTriggered: adim = (adim + 1) % 8 }
                    }
                }
            }
            SequentialAnimation {
                id: salla
                NumberAnimation { target: alan; property: "x"; to: -12 * kok.o; duration: 45 }
                NumberAnimation { target: alan; property: "x"; to: 12 * kok.o; duration: 70 }
                NumberAnimation { target: alan; property: "x"; to: -7 * kok.o; duration: 60 }
                NumberAnimation { target: alan; property: "x"; to: 5 * kok.o; duration: 50 }
                NumberAnimation { target: alan; property: "x"; to: 0; duration: 40 }
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: kok.hata ? kok.hata : ((keyboard && keyboard.capsLock) ? kok.t("Caps Lock açık") : (kok.bekliyor ? kok.t("Oturum açılıyor…") : ""))
            color: "#E6FFFFFF"; font.family: kok.yazi; font.pixelSize: 12 * kok.o
            height: 16 * kok.o
        }
        // Birden çok hesap: geri
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: kok.hesaplar.length > 1
            width: geriSatir.width; height: 24 * kok.o
            Row {
                id: geriSatir; spacing: 6 * kok.o; anchors.centerIn: parent
                opacity: gm.containsMouse ? 1 : 0.75
                Rectangle { width: 22 * kok.o; height: 22 * kok.o; radius: width / 2; color: "#33FFFFFF"
                    Text { anchors.centerIn: parent; text: String.fromCodePoint(0xF004D); font.family: kok.simgeYazi; font.pixelSize: 14 * kok.o; color: "white" } }
                Text { anchors.verticalCenter: parent.verticalCenter; text: kok.t("Diğer Kullanıcılar"); color: "white"
                       font.family: kok.yazi; font.pixelSize: 12 * kok.o }
            }
            MouseArea { id: gm; anchors.fill: parent; hoverEnabled: true; onClicked: kok.sec(-1) }
        }
    }

    // ── En alt: Uyku · Yeniden Başlat · Kapat ──
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 30 * kok.o
        visible: kok.birincil
        spacing: 44 * kok.o
        Repeater {
            model: [[kok.t("Uyku"), 0xF04B2, sddm.canSuspend, function () { sddm.suspend() }],
                    [kok.t("Yeniden Başlat"), 0xF0709, sddm.canReboot, function () { sddm.reboot() }],
                    [kok.t("Kapat"), 0xF0425, sddm.canPowerOff, function () { sddm.powerOff() }]]
            Column {
                required property var modelData
                visible: modelData[2]
                spacing: 6 * kok.o
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 40 * kok.o; height: 40 * kok.o; radius: width / 2
                    color: gu.pressed ? "#55FFFFFF" : (gu.containsMouse ? "#40FFFFFF" : "#26FFFFFF")
                    border.width: 0.5; border.color: "#30FFFFFF"
                    Text { anchors.centerIn: parent; text: String.fromCodePoint(modelData[1]); font.family: kok.simgeYazi
                           font.pixelSize: 20 * kok.o; color: "white" }
                    MouseArea { id: gu; anchors.fill: parent; hoverEnabled: true; onClicked: modelData[3]() }
                }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[0]
                       color: gu.containsMouse ? "white" : "#CCFFFFFF"; font.family: kok.yazi; font.pixelSize: 11 * kok.o }
            }
        }
    }

    // Klavye: hesap listesinde ←/→ ve Enter
    Item {
        focus: kok.secili < 0 && kok.birincil
        Keys.onLeftPressed: { kok.klavyeyle = true; liste.vurgu = Math.max(0, liste.vurgu - 1) }
        Keys.onRightPressed: { kok.klavyeyle = true; liste.vurgu = Math.min(kok.hesaplar.length - 1, liste.vurgu + 1) }
        Keys.onReturnPressed: kok.sec(Math.max(0, liste.vurgu))
        Keys.onEnterPressed: kok.sec(Math.max(0, liste.vurgu))
    }
}
