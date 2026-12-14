import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Kişiler / Takvim / Hatırlatıcılar / Mesajlar hesabı ekleme (Sistem Ayarları → İnternet Hesapları).
// Arka uç: 'PimHesaplar' (angora/pim_hesap.py). Kullanım: PimHesapEkleme { id: e }  →  e.ac()  ya da  e.ac("icloud")
// Tek pencere, üç hâl: hizmet seçimi → bilgiler → bekleyiş (tarayıcıda onay / bağlanıyor / eklendi / hata).
C.Popup {
    id: k
    parent: C.Overlay.overlay
    signal eklendi(string kimlik)
    property var sec: null
    property string hal: "secim"          // secim | form | bekle
    property string durum: ""             // bekliyor | tarayici | basarili | hatali
    property string hata: ""
    readonly property real hedefY: parent ? Math.max(12, Math.min(40, (parent.height - height) / 2)) : 40

    function ac(kimlik) {
        sec = null; hal = "secim"; hata = ""; durum = ""
        if (kimlik) { var s = PimHesaplar.saglayici(kimlik); if (s.kimlik) sagSec(s) }
        open()
    }
    function sagSec(s) { sec = s; hal = "form"; hata = ""; parolaBos = true }
    function deger(ad) { for (var i = 0; i < alanlar.count; i++) { var o = alanlar.itemAt(i); if (o && o.anahtar === ad) return o.deger } return "" }
    readonly property bool tarayiciIle: !!sec && (sec.yontem === "google" || sec.yontem === "nextcloud" || (sec.yontem === "matrix" && parolaBos))
    property bool parolaBos: true
    function ekle() {
        var d = {}
        for (var i = 0; i < alanlar.count; i++) { var o = alanlar.itemAt(i); if (o) d[o.anahtar] = o.deger }
        var h = PimHesaplar.ekle(sec.kimlik, d)
        if (h) { hata = h; return }
        hata = ""; hal = "bekle"; durum = "bekliyor"
    }

    Connections {
        target: PimHesaplar
        function onEklemeDurumu(d, ileti) {
            if (k.hal !== "bekle") return
            if (d === "iptal") { k.hal = "form"; return }
            k.durum = d
            if (d === "hatali") k.hata = ileti
            if (d === "basarili") { kapatici.start(); k.eklendi(ileti) }
        }
    }
    Timer { id: kapatici; interval: 1100; onTriggered: k.close() }

    width: 540; height: Math.min(hal === "bekle" ? 300 : 560, parent ? parent.height - 48 : 560)
    modal: true; dim: true; padding: 0
    x: parent ? (parent.width - width) / 2 : 0
    y: hedefY
    closePolicy: hal === "bekle" ? C.Popup.NoAutoClose : C.Popup.CloseOnEscape
    onClosed: { if (hal === "bekle" && durum !== "basarili" && durum !== "hatali") PimHesaplar.iptal(); for (var i = 0; i < alanlar.count; i++) { var o = alanlar.itemAt(i); if (o) o.temizle() } }
    C.Overlay.modal: Rectangle { color: "#40000000" }
    enter: Transition { NumberAnimation { property: "y"; from: k.hedefY - 24; to: k.hedefY; duration: 180; easing.type: Easing.OutCubic }
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120 } }
    background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }

    component Metin: Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; wrapMode: Text.WordWrap; lineHeight: 1.15 }

    contentItem: Item {
        // Başlık
        Item { id: hu; visible: k.hal !== "bekle"; width: parent.width; height: 56
            SimgeDugme { visible: k.hal === "form"; x: 12; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.geri
                         onTiklandi: { k.hal = "secim"; k.sec = null; k.hata = "" } }
            Text { anchors.centerIn: parent; text: k.hal === "form" && k.sec ? k.sec.ad : "Kişiler, Takvim ve Mesajlar"; color: Tema.metin
                   font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Tema.cizgi } }

        // ── Hizmet seçimi ──
        Kaydirma {
            visible: k.hal === "secim"
            y: hu.height; width: parent.width; height: parent.height - hu.height - 60
            bosluk: 20
            Column {
                width: parent.width; spacing: 10
                Metin { width: parent.width; text: "Kişileriniz, takvimleriniz ve mesajlarınız bu hesapta durur; telefonunuz ve diğer bilgisayarlarınız aynı hesapla eşitlenir." }
                Repeater {
                    model: PimHesaplar.saglayicilar
                    Rectangle {
                        id: sk
                        required property var modelData
                        width: parent.width; height: 62; radius: 10
                        color: sm.containsMouse ? Tema.uzerinde : Tema.yuzey2; border.color: Tema.cizgi
                        HizmetSimgesi { id: ss; logo: sk.modelData.logoYolu; x: 12; anchors.verticalCenter: parent.verticalCenter; boyut: 36 }
                        Column { anchors.left: ss.right; anchors.leftMargin: 12; anchors.right: oks.left; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                            Text { width: parent.width; elide: Text.ElideRight; text: sk.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                            Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                                   text: sk.modelData.hizmetler.map(function (h) { return ({ kisiler: "Kişiler", takvim: "Takvim", hatirlatici: "Hatırlatıcılar", notlar: "Notlar", mesajlar: "Mesajlar" })[h] }).join(" · ") } }
                        Simge { id: oks; kod: Tema.i.ileri; boyut: 18; color: Tema.metin3; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter }
                        MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: k.sagSec(sk.modelData) }
                    }
                }
            }
        }

        // ── Bilgiler ──
        Kaydirma {
            visible: k.hal === "form"
            y: hu.height; width: parent.width; height: parent.height - hu.height - 60
            bosluk: 22
            Column {
                width: parent.width; spacing: 12
                Row { spacing: 14; width: parent.width
                    HizmetSimgesi { logo: k.sec ? k.sec.logoYolu : ""; boyut: 48 }
                    Column { width: parent.width - 62; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                        Metin { width: parent.width; text: k.sec ? k.sec.not : "" }
                        Text { visible: !!k.sec && !!k.sec.baglanti; text: k.sec && k.sec.kimlik === "matrix" ? "Hesap aç" : "Parola oluşturma sayfasını aç"
                               color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12
                               MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Sistem.ac(k.sec.baglanti) } } } }
                Repeater {
                    id: alanlar
                    model: k.sec ? k.sec.alanlar : []
                    Column {
                        id: ac_
                        required property var modelData
                        readonly property string anahtar: modelData.ad
                        readonly property string deger: al.text
                        function temizle() { al.text = ac_.modelData.varsayilan || "" }
                        width: parent.width; spacing: 5
                        Text { text: ac_.modelData.etiket + (k.sec && k.sec.yontem === "matrix" && ac_.modelData.ad !== "sunucu" ? "  (tarayıcıyla girişte boş bırakın)" : "")
                               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold; leftPadding: 2 }
                        Alan { id: al; width: parent.width; text: ac_.modelData.varsayilan || ""; placeholderText: ac_.modelData.ipucu || ""
                               echoMode: ac_.modelData.tur === "parola" ? TextInput.Password : TextInput.Normal
                               onTextChanged: if (ac_.modelData.ad === "parola") k.parolaBos = text === ""
                               onAccepted: k.ekle() }
                    }
                }
                Text { visible: k.hata !== ""; width: parent.width; wrapMode: Text.WordWrap; text: k.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
            }
        }

        // ── Bekleyiş ──
        Column {
            visible: k.hal === "bekle"
            anchors.centerIn: parent; width: parent.width - 60; spacing: 12
            Item { width: parent.width; height: 56
                Donen { visible: k.durum === "bekliyor" || k.durum === "tarayici"; anchors.centerIn: parent; boyut: 44; color: Tema.vurgu }
                Simge { visible: k.durum === "basarili"; anchors.centerIn: parent; kod: 0xF05E0; boyut: 50; color: Tema.yesil }
                Simge { visible: k.durum === "hatali"; anchors.centerIn: parent; kod: 0xF0028; boyut: 50; color: Tema.kirmizi } }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.Bold; wrapMode: Text.WordWrap
                   text: k.durum === "basarili" ? "Hesap eklendi" : k.durum === "hatali" ? "Hesap eklenemedi"
                         : k.durum === "tarayici" ? "Tarayıcıda onaylayın…" : "Bağlanıyor…" }
            Metin { width: parent.width; horizontalAlignment: Text.AlignHCenter
                    text: !k.sec ? "" : k.durum === "basarili" ? k.sec.ad + " hesabınız artık bu bilgisayarda kullanılabilir."
                          : k.durum === "hatali" ? k.hata
                          : k.durum === "tarayici" ? "Tarayıcınızda " + k.sec.ad + " sayfası açıldı. Giriş yapıp izin verin; ardından buraya dönün."
                          : k.sec.ad + " ile bağlantı kuruluyor ve hizmetler aranıyor." }
            Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                Dugme { visible: k.durum === "bekliyor" || k.durum === "tarayici"; yazi: "Vazgeç"; onTiklandi: { PimHesaplar.iptal(); k.hal = "form" } }
                Dugme { visible: k.durum === "hatali"; yazi: "Geri"; onTiklandi: { k.hal = "form" } }
                Dugme { visible: k.durum === "hatali"; yazi: "Tamam"; birincil: true; onTiklandi: k.close() } }
        }

        // Alt çubuk
        Item {
            visible: k.hal !== "bekle"
            anchors.bottom: parent.bottom; width: parent.width; height: 60
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Text { visible: !PimHesaplar.sirDeposu; x: 20; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 260; wrapMode: Text.WordWrap
                   text: "Parola deposu (anahtarlık) kapalı; hesap eklenemez."; color: Tema.turuncu; font.family: Tema.yazi; font.pixelSize: 11 }
            Row { anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                Dugme { yazi: "Vazgeç"; onTiklandi: k.close() }
                Dugme { visible: k.hal === "form"; birincil: true; etkin: PimHesaplar.sirDeposu
                        yazi: k.tarayiciIle ? (k.sec && k.sec.yontem === "google" ? "Google ile Giriş Yap" : "Tarayıcıda Giriş Yap") : "Giriş Yap"
                        onTiklandi: k.ekle() } }
        }
    }
}
