import QtQuick
import QtQuick.Window
import Angora

// Kilit ekranı: parmak izi (okuyucu ve kayıtlı parmak varsa) ya da hesap şifresi. 5 dk dokunulmazsa buraya döner.
// Canlı (kurmadan dene) oturumda hesabın şifresi bilinmediği için şifre sorulmaz: tek "Aç" düğmesi.
// Mobilde hesap şifresi yerine kilit kodu sorulur (anahtarlığın şifresi o koddur); kod ayarlı değilse tek "Aç" düğmesi
// ve parolaların yalnız kilit koduyla korunduğuna dair açık not.
// Parolaların saklandığı güvenli bölüme ulaşılamıyorsa (durum "yok") nedeni ve "Yeniden Dene" gösterilir.
Item {
    id: k
    property bool etkin: visible
    readonly property bool canli: AnahtarZinciri.canli
    // Mobil: hesap şifresi yerine kilit kodu; kod ayarlı değilse tek "Aç" düğmesi ve korunmadığına dair açık not
    readonly property bool mobil: AnahtarZinciri.mobil
    readonly property bool kodsuz: mobil && !AnahtarZinciri.kodVar
    readonly property bool yok: AnahtarZinciri.durum === "yok"
    readonly property bool parmakVar: !canli && Parmak.okuyucu && Parmak.parmaklar.length > 0 && !parmakBitti
    property bool parmakBitti: false
    property string ileti: ""
    property bool bekliyor: AnahtarZinciri.durum === "aciliyor"

    // Mobil Yüz Tanıma (Ayarlar → Yüz Tanıma → Parolalar): yalnız kilit kodu ayarlıysa ve anahtarlık bu oturumda
    // kodla zaten açılmışsa. Tablet yeniden başladıktan sonra kod girilene dek yüz kullanılmaz (kod sorulur).
    // Kamera tarama bitince bırakılır; uygulama arka plana geçince ya da kilit ekranı kapanınca tarama durur.
    readonly property bool yuzKullan: mobil && !kodsuz && typeof Yuz !== "undefined" && Yuz.destekleniyor && Yuz.kayitli
                                       && Yuz.parolalarIcin && AnahtarZinciri.anahtarlikAcik
    property string yuzDurum: ""              // "" | bakiyor | tanimadi
    property bool yuzKameraYok: false         // kamera açılamadı (başka bir uygulama kullanıyor)
    property bool yuzDenendi: false
    function yuzBasla() {
        if (typeof Yuz === "undefined" || !mobil || !etkin || AnahtarZinciri.durum !== "kilitli"
            || Qt.application.state !== Qt.ApplicationActive) return
        Yuz.yenile()
        if (!yuzKullan || Yuz.calisiyor !== "") return
        yuzDenendi = true; yuzDurum = "bakiyor"
        Yuz.dogrula(6, Screen.width > Screen.height)
    }
    function yuzDur() {
        if (typeof Yuz !== "undefined" && Yuz.calisiyor === "dogrula") Yuz.durdur()
        if (yuzDurum === "bakiyor") yuzDurum = ""
    }

    function baslat() {
        ileti = ""
        sifre.text = ""
        parmakBitti = false
        if (canli || kodsuz) { acDugmesi.forceActiveFocus(); return }
        if (Parmak.okuyucu && Parmak.parmaklar.length > 0) Parmak.dogrulaBaslat()
        sifre.forceActiveFocus()
    }
    function ac() {
        if (bekliyor) return
        if (canli) AnahtarZinciri.canliAc()
        else if (kodsuz) AnahtarZinciri.kodsuzAc()
        else if (mobil) { if (sifre.text !== "") AnahtarZinciri.kodIleAc(sifre.text) }
        else if (sifre.text !== "") AnahtarZinciri.sifreIleAc(sifre.text)
    }
    onEtkinChanged: {
        if (etkin && AnahtarZinciri.durum === "kilitli") { baslat(); yuzDenendi = false; yuzDurum = ""; yuzBasla() }
        else { if (!canli) Parmak.dogrulaDurdur(); yuzDur() }
    }
    Component.onCompleted: if (etkin) { Qt.callLater(baslat); Qt.callLater(yuzBasla) }
    Connections {
        target: Qt.application
        enabled: k.mobil
        function onStateChanged() {
            if (Qt.application.state === Qt.ApplicationActive) { k.yuzDenendi = false; k.yuzDurum = ""; k.yuzBasla() }
            else k.yuzDur()
        }
    }
    Connections {
        target: AnahtarZinciri
        function onAnahtarlikDegisti() { if (!k.yuzDenendi) k.yuzBasla() }
    }
    Connections {
        target: typeof Yuz !== "undefined" ? Yuz : null
        enabled: k.mobil
        function onSonuc(is_, ok, ileti) {
            if (is_ !== "dogrula" || k.yuzDurum !== "bakiyor") return
            if (ok && k.etkin && AnahtarZinciri.durum === "kilitli") { k.yuzDurum = ""; AnahtarZinciri.yuzIleAc() }
            else { k.yuzKameraYok = ileti.indexOf("kamera") >= 0; k.yuzDurum = "tanimadi"; sifre.forceActiveFocus() }
        }
    }

    Connections {
        target: Parmak
        enabled: !k.canli
        function onDurumDegisti() { if (k.etkin && AnahtarZinciri.durum === "kilitli" && Parmak.okuyucu && Parmak.parmaklar.length > 0 && !k.parmakBitti) Parmak.dogrulaBaslat() }
        function onDogrulandi() { if (k.etkin) AnahtarZinciri.parmakIleAc() }
        function onDogrulamaOlayi(sonuc, ileti) { if (k.etkin) { k.ileti = ileti; salla.restart() } }
        function onDogrulamaBitti(neden) { k.parmakBitti = true }
    }
    Connections {
        target: AnahtarZinciri
        function onDogrulamaSonucu(ok, ileti) {
            if (!ok && k.etkin) { k.ileti = ileti; sifre.selectAll(); if (!k.canli) sifre.forceActiveFocus(); salla.restart() }
        }
        function onDurumDegisti() { if (AnahtarZinciri.durum === "kilitli" && k.etkin && !k.bekliyor) { var i = k.ileti; k.baslat(); k.ileti = i } }
    }

    Column {
        id: govde
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -20
        width: 360
        spacing: 14

        // Uygulama simgesi (simge temasında yoksa anahtar karosu)
        Item {
            width: 84; height: 84; anchors.horizontalCenter: parent.horizontalCenter
            UygSimge { id: us; anchors.fill: parent; boyut: 84; ad: "angora-anahtar"; visible: status === Image.Ready }
            Rectangle {
                anchors.fill: parent; radius: 20; visible: us.status !== Image.Ready
                gradient: Gradient { GradientStop { position: 0; color: "#F6D365" } GradientStop { position: 1; color: "#C8941A" } }
                Simge { anchors.centerIn: parent; kod: 0xF1574; boyut: 48; color: "white" }
            }
        }
        Text { anchors.horizontalCenter: parent.horizontalCenter
               text: k.yok ? "Anahtar Zinciri Açılamıyor" : k.canli ? "Anahtar Zinciri" : "Anahtar Zinciri Kilitli"
               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold }
        Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; lineHeight: 1.15
            text: k.yok ? AnahtarZinciri.hata
                : k.canli ? "AngoraOS'u kurmadan deniyorsunuz. Parolalarınızı, doğrulama kodlarınızı ve güvenli notlarınızı burada deneyebilirsiniz."
                : k.kodsuz ? "Parolalarınız yalnızca kilit kodu ayarladığınızda korunur. Kilit kodu yokken tableti eline alan herkes parolalarınızı görebilir."
                : k.yuzKullan ? "Parolalarınızı görmek için yüzünüzü gösterin ya da kilit kodunuzu girin."
                : k.mobil ? "Parolalarınızı görmek için kilit kodunuzu girin."
                : k.parmakVar ? "Parolalarınızı görmek için parmak izinizi okutun ya da oturum şifrenizi girin."
                : "Parolalarınızı görmek için oturum şifrenizi girin."
        }
        Item { width: 1; height: 4 }

        // Yüz Tanıma (mobil): tarama göstergesi; tanımazsa kilit kodu (aşağıda) ve yeniden deneme
        Column {
            visible: k.yuzKullan && !k.yok && k.yuzDurum !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            Rectangle {
                id: yuzHalka
                width: 64; height: 64; radius: 32; anchors.horizontalCenter: parent.horizontalCenter
                color: Tema.saydam(k.yuzDurum === "tanimadi" ? Tema.kirmizi : Tema.vurgu, 0.12)
                Simge { anchors.centerIn: parent; kod: 0xF0C7B; boyut: 40; color: k.yuzDurum === "tanimadi" ? Tema.kirmizi : Tema.vurgu }
                SequentialAnimation on scale {
                    running: k.yuzDurum === "bakiyor" && !Tema.azHareket; loops: Animation.Infinite
                    NumberAnimation { from: 1; to: 1.06; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.06; to: 1; duration: 900; easing.type: Easing.InOutSine }
                }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter
                   text: k.yuzDurum !== "tanimadi" ? "Yüz Tanıma ile açılıyor…"
                         : k.yuzKameraYok ? "Kamera şu an kullanılamıyor. Kilit kodunuzu girin." : "Yüz tanınmadı. Kilit kodunuzu girin."
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            Dugme { visible: k.yuzDurum === "tanimadi"; anchors.horizontalCenter: parent.horizontalCenter
                    yazi: "Yüz Tanıma"; onTiklandi: k.yuzBasla() }
        }

        // Ulaşılamıyor: yeniden dene
        Dugme {
            visible: k.yok
            anchors.horizontalCenter: parent.horizontalCenter
            yazi: "Yeniden Dene"; birincil: true
            onTiklandi: AnahtarZinciri.yenidenDene()
        }

        // Canlı oturum: tek düğme
        Column {
            visible: (k.canli || k.kodsuz) && !k.yok
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10
            Dugme {
                id: acDugmesi
                anchors.horizontalCenter: parent.horizontalCenter
                width: 200; height: 34
                yazi: k.bekliyor ? "Açılıyor…" : "Anahtar Zinciri'ni Aç"; birincil: true; etkin: !k.bekliyor
                onTiklandi: k.ac()
                Keys.onReturnPressed: k.ac()
                Keys.onEnterPressed: k.ac()
                Keys.onSpacePressed: k.ac()
            }
            Row {
                visible: k.canli
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 6
                Simge { kod: Tema.i.bilgi; boyut: 14; color: Tema.turuncu; anchors.verticalCenter: parent.verticalCenter }
                Text { width: 330; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                       text: "Deneme oturumunda eklediklerinizi bilgisayar kapanınca kaybedersiniz. Kalıcı olması için AngoraOS'u kurun." }
            }
            // Mobil, kilit kodu yok: kodu buradan ayarlayabilir (kabuğun kilit kodu ekranı açılır)
            Dugme {
                visible: k.kodsuz
                anchors.horizontalCenter: parent.horizontalCenter
                width: 200; height: 34
                yazi: "Kilit Kodu Ayarla"
                onTiklandi: Sistem.kabugaIstek("kilit-kodu")
            }
        }

        // Parmak izi
        Column {
            visible: k.parmakVar && !k.yok
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 6
            Rectangle {
                id: pi
                width: 64; height: 64; radius: 32; anchors.horizontalCenter: parent.horizontalCenter
                color: Tema.saydam(Tema.vurgu, 0.12)
                Simge { anchors.centerIn: parent; kod: Tema.i.parmakIzi; boyut: 40; color: Tema.vurgu }
                SequentialAnimation on scale {
                    running: pi.visible && !k.bekliyor; loops: Animation.Infinite
                    NumberAnimation { from: 1; to: 1.06; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.06; to: 1; duration: 900; easing.type: Easing.InOutSine }
                }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Parmak izinizi okutun"
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        }

        // Şifre
        Item {
            visible: !k.yok && !k.canli && !k.kodsuz
            width: parent.width; height: 34
            Alan {
                id: sifre
                width: parent.width - acDugme.width - 8; height: 34
                echoMode: TextInput.Password
                placeholderText: k.mobil ? "Kilit kodu" : "Oturum şifresi"
                inputMethodHints: k.mobil ? Qt.ImhDigitsOnly | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText : Qt.ImhNone
                enabled: !k.bekliyor
                onAccepted: k.ac()
                onTextChanged: if (text) k.ileti = ""
            }
            Rectangle {
                id: acDugme
                anchors.right: parent.right; width: 34; height: 34; radius: 17
                color: sifre.text && !k.bekliyor ? Tema.vurgu : Tema.dugme
                border.width: sifre.text ? 0 : 1; border.color: Tema.cizgi
                Simge { anchors.centerIn: parent; visible: !k.bekliyor; kod: 0xF0054; boyut: 20; color: sifre.text ? "white" : Tema.metin3 }
                Simge { anchors.centerIn: parent; visible: k.bekliyor; kod: 0xF0772; boyut: 18; color: Tema.metin2
                        RotationAnimator on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: k.bekliyor } }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: k.ac() }
            }
        }
        Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            visible: k.ileti !== ""; text: k.ileti
            color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12
        }
    }
    SequentialAnimation {
        id: salla
        NumberAnimation { target: govde; property: "anchors.horizontalCenterOffset"; to: -10; duration: 50 }
        NumberAnimation { target: govde; property: "anchors.horizontalCenterOffset"; to: 10; duration: 70 }
        NumberAnimation { target: govde; property: "anchors.horizontalCenterOffset"; to: -6; duration: 60 }
        NumberAnimation { target: govde; property: "anchors.horizontalCenterOffset"; to: 0; duration: 50 }
    }
    Text {
        anchors.bottom: parent.bottom; anchors.bottomMargin: 18; anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 40, 520); horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
        visible: !k.yok
        text: "Anahtar Zinciri, " + Math.round(AnahtarZinciri.kilitSuresi / 60) + " dakika kullanılmayınca kendiliğinden kilitlenir."
        color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
    }
}
