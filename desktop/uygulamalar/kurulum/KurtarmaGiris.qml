import QtQuick
import Angora

// AngoraOS Kurtarma girişi (macOS Kurtarma gibi): kurulu sistem aranır → disk şifreliyse kilit açılır →
// "Parolasını bildiğiniz bir yönetici seçin" + parola. "Parolanızı mı unuttunuz?" parola sıfırlamaya götürür
// (şifreli diskte disk parolası sahipliği zaten kanıtlamıştır). Doğrulama kök yetkili araçtadır.
Item {
    id: g
    property var ana
    function t(m, a) { return ana.t(m, a) }
    readonly property var kd: ana.kd
    readonly property var yoneticiler: kd && kd.hesaplar ? kd.hesaplar.filter(function (h) { return h.yonetici }) : []
    property var secili: null
    property bool unuttum: false
    property var sifirlanan: null
    property string hata: ""
    property bool bekliyor: false
    property string bildiri: ""
    readonly property string kip: kd === null ? "ara" : (kd.sifreli && !kd.acik) ? "kilit" : unuttum ? "unuttum" : "giris"
    onKipChanged: { hata = ""; Qt.callLater(odakla) }
    onYoneticilerChanged: if (yoneticiler.length === 1) secili = yoneticiler[0]
    function odakla() { if (kip === "kilit") diskAlan.forceActiveFocus(); else if (kip === "giris" && secili) parolaAlan.forceActiveFocus() }
    onSeciliChanged: { parolaAlan.text = ""; hata = ""; Qt.callLater(odakla) }

    Connections { target: Kurtarma
        function onBitti(k, s) {
            if (["kilit-ac", "dogrula", "parola"].indexOf(k) < 0) return
            g.bekliyor = false
            if (!s.tamam) { g.hata = g.t(s.hata || "İşlem tamamlanamadı."); return }
            if (k === "kilit-ac") { diskAlan.text = ""; g.ana.durumOku() }
            else if (k === "dogrula") { g.ana.girisHesap = g.secili; g.ana.girisTamam = true }
            else if (k === "parola") {
                yeni1.text = ""; yeni2.text = ""
                g.bildiri = g.t("“%1” hesabının parolası değiştirildi. Yeni parolayla giriş yapın.", g.sifirlanan.ad)
                g.secili = g.yoneticiler.filter(function (h) { return h.kullanici === g.sifirlanan.kullanici })[0] || g.secili
                g.unuttum = false
            }
        } }

    // Aranıyor
    Column {
        visible: g.kip === "ara"; anchors.centerIn: parent; spacing: 14
        Image { anchors.horizontalCenter: parent.horizontalCenter; width: 72; height: 72; sourceSize.width: 144; source: Sistem.kaynak("angora-simge.svg")
                SequentialAnimation on opacity { running: g.kip === "ara"; loops: Animation.Infinite
                    NumberAnimation { to: 0.5; duration: 900 } NumberAnimation { to: 1; duration: 900 } } }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: g.t("Bu bilgisayardaki AngoraOS aranıyor…"); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
    }

    // Disk kilidi
    Column {
        visible: g.kip === "kilit"; anchors.horizontalCenter: parent.horizontalCenter; y: 56; width: 380; spacing: 12
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 72; height: 72; radius: 36; color: Tema.yuzey2
                    Simge { anchors.centerIn: parent; kod: Tema.i.kilit; boyut: 36; color: Tema.metin } }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: g.t("“%1” kilitli", g.kd && g.kd.model ? g.kd.model : "AngoraOS")
               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
               text: g.t("Açılışta girdiğiniz disk parolasını ya da kurtarma anahtarını yazın.") }
        Item { width: 1; height: 4 }
        Alan { id: diskAlan; anchors.horizontalCenter: parent.horizontalCenter; width: 280; echoMode: TextInput.Password; placeholderText: g.t("Disk parolası")
               ad: g.t("Disk parolası"); onAccepted: kilitAc.tiklandi() }
        Text { visible: g.hata !== ""; anchors.horizontalCenter: parent.horizontalCenter; text: g.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
        Dugme { id: kilitAc; anchors.horizontalCenter: parent.horizontalCenter; birincil: true; yazi: g.bekliyor ? g.t("Açılıyor…") : g.t("Kilidi Aç")
                etkin: diskAlan.text.length > 0 && !g.bekliyor
                onTiklandi: { if (!etkin) return; g.bekliyor = true; g.hata = ""; Kurtarma.calistir("kilit-ac", { sifre: diskAlan.text }) } }
    }

    // Yönetici girişi
    Column {
        visible: g.kip === "giris"; anchors.horizontalCenter: parent.horizontalCenter; y: 40; width: parent.width - 80; spacing: 12
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: g.t("Parolasını bildiğiniz bir yönetici seçin")
               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
        Text { anchors.horizontalCenter: parent.horizontalCenter; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
               text: g.t("Kurtarma araçları bu bilgisayardaki AngoraOS'ta değişiklik yapabilir; bu yüzden önce bir yönetici parolası gerekir.")
               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
        Item { width: 1; height: 6 }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; spacing: 18
            Repeater {
                model: g.yoneticiler
                Item {
                    required property var modelData
                    readonly property bool sec: g.secili && g.secili.kullanici === modelData.kullanici
                    width: 110; height: 122
                    Accessible.role: Accessible.RadioButton; Accessible.name: modelData.ad; Accessible.checked: sec
                    Rectangle { anchors.fill: parent; radius: 12; color: parent.sec ? Tema.secimSoluk : hm.containsMouse ? Tema.uzerinde : "transparent"
                                border.width: parent.sec ? 2 : 0; border.color: Tema.vurgu }
                    ProfilResmi { anchors.horizontalCenter: parent.horizontalCenter; y: 12; boyut: 68; ad: modelData.ad
                                  kaynak: modelData.resim ? "file://" + modelData.resim : "" }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; y: 88; width: 100; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                           text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                    MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; onClicked: g.secili = modelData }
                }
            }
        }
        Item { width: 1; height: 4 }
        Alan { id: parolaAlan; visible: !!g.secili; anchors.horizontalCenter: parent.horizontalCenter; width: 260; echoMode: TextInput.Password
               placeholderText: g.t("Parola"); ad: g.t("Parola"); onAccepted: devam.tiklandi() }
        Text { visible: g.hata !== ""; anchors.horizontalCenter: parent.horizontalCenter; text: g.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
        Text { visible: g.bildiri !== "" && g.hata === ""; anchors.horizontalCenter: parent.horizontalCenter; text: g.bildiri; color: Tema.yesil; font.family: Tema.yazi; font.pixelSize: 12 }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter; text: g.t("Parolanızı mı unuttunuz?"); color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13
            Accessible.role: Accessible.Link; Accessible.name: text; Accessible.onPressAction: g.unuttum = true
            MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: { g.sifirlanan = g.secili || (g.kd.hesaplar || [])[0] || null; g.unuttum = true } }
        }
    }
    Dugme { id: devam; visible: g.kip === "giris"; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 20; birincil: true
            yazi: g.bekliyor ? g.t("Denetleniyor…") : g.t("Devam"); etkin: !!g.secili && parolaAlan.text.length > 0 && !g.bekliyor
            onTiklandi: { if (!etkin) return; g.bekliyor = true; g.hata = ""; g.bildiri = ""
                          Kurtarma.calistir("dogrula", { kullanici: g.secili.kullanici, sifre: parolaAlan.text }) } }

    // Parola sıfırlama
    Column {
        visible: g.kip === "unuttum"; anchors.horizontalCenter: parent.horizontalCenter; y: 36; width: parent.width - 96; spacing: 10
        Text { text: g.t("Parolayı sıfırla"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; lineHeight: 1.2
               text: g.kd && g.kd.sifreli ? g.t("Disk parolasıyla kilidi açtığınız için hesap parolasını değiştirebilirsiniz.")
                                          : g.t("Bu bilgisayarın diski şifreli değil; bu yüzden bilgisayarın başındaki herkes hesap parolasını buradan değiştirebilir. Korunmak için AngoraOS'u diski şifreleyerek yükleyin.") }
        Row {
            spacing: 10
            Repeater {
                model: g.kd ? (g.kd.hesaplar || []) : []
                Rectangle {
                    required property var modelData
                    readonly property bool sec: g.sifirlanan && g.sifirlanan.kullanici === modelData.kullanici
                    width: 120; height: 34; radius: 8; color: sec ? Tema.vurgu : sm.containsMouse ? Tema.uzerinde : Tema.yuzey; border.color: Tema.cizgi
                    Text { anchors.centerIn: parent; width: parent.width - 12; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                           text: modelData.ad; color: parent.sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                    MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; onClicked: g.sifirlanan = modelData }
                }
            }
        }
        Grid {
            columns: 2; columnSpacing: 12; rowSpacing: 8; verticalItemAlignment: Grid.AlignVCenter
            Text { text: g.t("Yeni parola"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
            Alan { id: yeni1; width: 240; echoMode: TextInput.Password; ad: g.t("Yeni parola") }
            Text { text: g.t("Yeniden yazın"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
            Alan { id: yeni2; width: 240; echoMode: TextInput.Password; ad: g.t("Yeniden yazın") }
        }
        Rectangle {
            width: parent.width; height: kz.height + 18; radius: 8; color: Tema.saydam(Tema.turuncu, 0.14)
            Text { id: kz; x: 10; y: 9; width: parent.width - 20; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12
                   text: g.t("Anahtar Zinciri'ndeki kayıtlı parolalar (Wi-Fi, web siteleri, hesaplar) eski parolanızla kilitli kalır. Eski parolanızı hatırlarsanız girişten sonra açabilirsiniz; hatırlamazsanız yeni, boş bir Anahtar Zinciri oluşturulur.") }
        }
        Text { visible: g.hata !== ""; text: g.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
        Text { visible: yeni2.text.length > 0 && yeni1.text !== yeni2.text; text: g.t("İki parola aynı değil."); color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
    }
    Dugme { visible: g.kip === "unuttum"; anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 20; yazi: g.t("Geri"); onTiklandi: g.unuttum = false }
    Dugme { visible: g.kip === "unuttum"; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 20; birincil: true
            yazi: g.bekliyor ? g.t("Değiştiriliyor…") : g.t("Parolayı Sıfırla")
            etkin: !!g.sifirlanan && yeni1.text.length > 0 && yeni1.text === yeni2.text && !g.bekliyor
            onTiklandi: { if (!etkin) return; g.bekliyor = true; g.hata = ""
                          Kurtarma.calistir("parola", { kullanici: g.sifirlanan.kullanici, sifre: yeni1.text }) } }
}
