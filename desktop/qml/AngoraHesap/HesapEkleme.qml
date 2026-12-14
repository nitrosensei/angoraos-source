import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// İnternet hesabı ekleme akışı (Sistem Ayarları → İnternet Hesapları ve Yedekleme ortak kullanır).
// Arka uç: 'Hesaplar' bağlam nesnesi (angora/hesaplar_arka.py). Kullanım:
//   HesapEkleme { id: hesapEkle; onEklendi: (ad) => ... }   →   hesapEkle.ac()  ya da  hesapEkle.ac("drive")
// Üç tabaka: hizmet seçimi / bilgiler, tarayıcıda oturum açma bekleyişi, ek doğrulama sorusu (iki aşamalı kod).
Item {
    id: k
    property bool yalnizYedekleme: false        // yalnız yedekleme hedefi olabilen hizmetleri göster
    property string hizmetAdi: ""               // oturum tabakasında gösterilen hizmet adı
    signal eklendi(string ad)
    signal vazgecildi()

    function ac(kimlik) {
        secim.sec = null; secim.hata = ""; secim.deneniyor = false
        if (kimlik) { var s = Hesaplar.saglayici(kimlik); if (s.kimlik) secim.saglayiciSec(s) }
        secim.open()
    }
    readonly property bool mesgul: secim.deneniyor || oturum.opened

    Connections {
        target: Hesaplar
        function onOturumDurumu(durum, url, ileti) {
            if (durum === "bekliyor") { if (!oturum.opened) oturum.ac(); if (url) oturum.url = url; oturum.soru = null }
            else if (durum === "basarili") { if (oturum.opened) oturum.basarili(); k.eklendi(ileti) }
            else if (durum === "hatali") { if (!oturum.opened) oturum.ac(); oturum.hata = ileti || "Hesap eklenemedi." }
            else oturum.close()
        }
        function onSoruGeldi(s) { if (!oturum.opened) oturum.ac(); oturum.soru = s }
        function onIslemBitti(tur, basari, ileti) {
            if (tur !== "hesap") return
            secim.deneniyor = false
            if (basari) { secim.close(); k.eklendi(ileti) }
            else secim.hata = ileti
        }
    }

    component Metin: Text {
        color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; wrapMode: Text.WordWrap; lineHeight: 1.15
    }
    component Tabaka: C.Popup {
        id: tb
        parent: C.Overlay.overlay
        readonly property real hedefY: parent ? Math.max(12, Math.min(40, (parent.height - height) / 2)) : 40
        modal: true; dim: true
        padding: 0
        x: parent ? (parent.width - width) / 2 : 0
        y: hedefY
        closePolicy: C.Popup.CloseOnEscape
        C.Overlay.modal: Rectangle { color: "#40000000" }
        enter: Transition { NumberAnimation { property: "y"; from: tb.hedefY - 24; to: tb.hedefY; duration: 180; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
        exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120 } }
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
    }

    // ── Hizmet seçimi ve bilgiler ─────────────────────────────
    Tabaka {
        id: secim
        width: 540; height: Math.min(560, parent ? parent.height - 48 : 560)
        property var sec: null
        property string hata: ""
        property bool deneniyor: false
        readonly property var liste: Hesaplar.saglayicilar.filter(function (s) { return !k.yalnizYedekleme || s.yedekleme })
        readonly property var gruplar: { var g = []; for (var i = 0; i < liste.length; i++) if (g.indexOf(liste[i].grup) < 0) g.push(liste[i].grup); return g }
        readonly property bool tarayici: !!sec && sec.yontem === "oauth"
        function saglayiciSec(s) { sec = s; hata = ""; deneniyor = false; Qt.callLater(function () { if (hesapAdi) hesapAdi.text = Hesaplar.adOner(s.kimlik) }) }
        function ekle() {
            hata = ""
            var d = {}
            for (var i = 0; i < alanlar.count; i++) { var o = alanlar.itemAt(i); if (o) d[o.anahtar] = o.deger }
            k.hizmetAdi = sec.ad
            var h = Hesaplar.hesapEkle(sec.kimlik, hesapAdi.text, d)
            if (h) { hata = h; return }
            if (sec.yontem === "form") { deneniyor = true; return }
            close()                 // oauth / etkileşimli: oturum tabakası devralır
        }
        onClosed: { for (var i = 0; i < alanlar.count; i++) { var o = alanlar.itemAt(i); if (o) o.temizle() } }

        contentItem: Item {
            Item { id: hu; width: parent.width; height: 56
                SimgeDugme { visible: !!secim.sec; x: 12; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.geri
                             onTiklandi: { secim.sec = null; secim.hata = ""; secim.deneniyor = false } }
                Text { anchors.centerIn: parent; text: secim.sec ? secim.sec.ad : "Hesap Ekle"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Tema.cizgi } }

            // Hizmetler (gruplu)
            Kaydirma {
                visible: !secim.sec
                y: hu.height; width: parent.width; height: parent.height - hu.height - 60
                bosluk: 20
                Column {
                    width: parent.width; spacing: 16
                    Repeater {
                        model: secim.gruplar
                        Column {
                            id: gk
                            required property var modelData
                            width: parent.width; spacing: 8
                            Text { text: gk.modelData; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold; leftPadding: 2 }
                            Grid {
                                id: gg
                                width: parent.width; columns: 2; columnSpacing: 10; rowSpacing: 10
                                Repeater {
                                    model: secim.liste.filter(function (s) { return s.grup === gk.modelData })
                                    Rectangle {
                                        id: sk
                                        required property var modelData
                                        width: (gg.width - gg.columnSpacing) / 2; height: 58; radius: 10
                                        color: sgm.containsMouse ? Tema.uzerinde : Tema.yuzey2; border.color: Tema.cizgi
                                        HizmetSimgesi { id: sgs; logo: sk.modelData.logo; x: 12; anchors.verticalCenter: parent.verticalCenter; renk: sk.modelData.renk; kod: sk.modelData.simge; harf: sk.modelData.harf; boyut: 34 }
                                        Column { anchors.left: sgs.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; spacing: 1
                                            Text { width: parent.width; elide: Text.ElideRight; text: sk.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                                            Text { width: parent.width; elide: Text.ElideRight; text: sk.modelData.aciklama; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                                        MouseArea { id: sgm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: secim.saglayiciSec(sk.modelData) }
                                    }
                                }
                            }
                        }
                    }
                    Metin { visible: secim.liste.length === 0; width: parent.width; horizontalAlignment: Text.AlignHCenter
                            text: Hesaplar.rcloneVar ? "Kurulu rclone sürümü hiçbir hizmeti desteklemiyor." : "Hesap eklemek için rclone gerekli: sudo apt install rclone fuse3" }
                }
            }

            // Hesap bilgileri
            Kaydirma {
                visible: !!secim.sec
                y: hu.height; width: parent.width; height: parent.height - hu.height - 60
                bosluk: 22
                Column {
                    width: parent.width; spacing: 12
                    Row { spacing: 14; width: parent.width
                        HizmetSimgesi { logo: secim.sec ? secim.sec.logo : ""; renk: secim.sec ? secim.sec.renk : Tema.gri; kod: secim.sec ? secim.sec.simge : 0; harf: secim.sec ? secim.sec.harf : ""; boyut: 48 }
                        Metin { width: parent.width - 62; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12
                                text: !secim.sec ? "" : secim.tarayici
                                      ? "“Tarayıcıda Oturum Aç”a bastığınızda tarayıcınızda " + secim.sec.ad + " sayfası açılır. Oturum açıp izin verdikten sonra buraya dönün. Parolanız Angora'ya hiç ulaşmaz."
                                      : secim.sec.yontem === "etkilesimli"
                                        ? "Hesabınız iki aşamalı doğrulama kullanıyorsa bir sonraki adımda size gönderilen kodu soracağız. Parola bu bilgisayarda düz metin olarak tutulmaz."
                                        : "Bilgiler bu bilgisayardaki rclone yapılandırmasında saklanır; parolalar düz metin olarak tutulmaz." } }
                    Column { width: parent.width; spacing: 5
                        Text { text: "Bu bilgisayardaki adı"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold; leftPadding: 2 }
                        Alan { id: hesapAdi; width: parent.width; maximumLength: 32; validator: RegularExpressionValidator { regularExpression: /[A-Za-z0-9][A-Za-z0-9_-]*/ } } }
                    Repeater {
                        id: alanlar
                        model: secim.sec ? secim.sec.alanlar : []
                        Column {
                            id: ac_
                            required property var modelData
                            readonly property string anahtar: modelData.ad
                            readonly property string deger: modelData.tur === "secim" ? (sc.currentValue || "") : al.text
                            function temizle() { al.text = "" }
                            width: parent.width; spacing: 5
                            Text { text: ac_.modelData.etiket + (ac_.modelData.zorunlu ? "" : "  (isteğe bağlı)"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold; leftPadding: 2 }
                            Alan { id: al; visible: ac_.modelData.tur !== "secim"; width: parent.width; text: ac_.modelData.varsayilan || ""
                                   placeholderText: ac_.modelData.ipucu || ""; echoMode: ac_.modelData.tur === "parola" || ac_.modelData.tur === "gizli" ? TextInput.Password : TextInput.Normal
                                   inputMethodHints: ac_.modelData.tur === "sayi" ? Qt.ImhDigitsOnly : Qt.ImhNone }
                            Secici { id: sc; visible: ac_.modelData.tur === "secim"; width: parent.width; secenekler: ac_.modelData.secenekler || []
                                     Component.onCompleted: { var l = ac_.modelData.secenekler || []; for (var i = 0; i < l.length; i++) if (l[i].deger === ac_.modelData.varsayilan) currentIndex = i } }
                        }
                    }
                    Text { visible: secim.hata !== ""; width: parent.width; wrapMode: Text.WordWrap; text: secim.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
                }
            }

            Item {
                anchors.bottom: parent.bottom; width: parent.width; height: 60
                Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
                Row { visible: secim.deneniyor; x: 20; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    Donen { boyut: 16; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "Bağlantı deneniyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter } }
                Row { anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    Dugme { yazi: "Vazgeç"; etkin: !secim.deneniyor; onTiklandi: { secim.close(); k.vazgecildi() } }
                    Dugme { visible: !!secim.sec; birincil: true; etkin: !secim.deneniyor && hesapAdi.text.length > 0
                            yazi: secim.tarayici ? "Tarayıcıda Oturum Aç" : secim.sec && secim.sec.yontem === "etkilesimli" ? "Oturum Aç" : "Ekle"
                            onTiklandi: secim.ekle() } }
            }
        }
    }

    // ── Oturum açma: bekleyiş, ek soru, hata ──────────────────
    Tabaka {
        id: oturum
        width: 420; height: oc.implicitHeight
        property string url: ""
        property bool tamam: false
        property string hata: ""
        property var soru: null              // {baslik, aciklama, parola, varsayilan, hata, secenekler}
        function ac() { url = ""; tamam = false; hata = ""; soru = null; open() }
        function basarili() { tamam = true; soru = null; kapatici.start() }
        onSoruChanged: if (soru) { yanit.text = soru.varsayilan || ""; Qt.callLater(yanit.forceActiveFocus) }
        Timer { id: kapatici; interval: 1100; onTriggered: oturum.close() }
        contentItem: Column {
            id: oc
            padding: 24; spacing: 12
            readonly property int g: 372
            Item { width: oc.g; height: 56
                Donen { visible: !oturum.tamam && !oturum.hata && !oturum.soru; anchors.centerIn: parent; boyut: 44; color: Tema.vurgu }
                Simge { visible: oturum.tamam; anchors.centerIn: parent; kod: 0xF05E0; boyut: 50; color: Tema.yesil }
                Simge { visible: oturum.hata !== ""; anchors.centerIn: parent; kod: 0xF0028; boyut: 50; color: Tema.kirmizi }
                Simge { visible: !!oturum.soru && !oturum.hata; anchors.centerIn: parent; kod: 0xF099D; boyut: 46; color: Tema.vurgu } }
            Text { width: oc.g; horizontalAlignment: Text.AlignHCenter; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.Bold; wrapMode: Text.WordWrap
                   text: oturum.tamam ? "Hesap eklendi" : oturum.hata ? "Hesap eklenemedi" : oturum.soru ? oturum.soru.baslik
                         : oturum.url !== "" || secim.tarayici ? "Tarayıcıda oturum açın…" : "Bağlanıyor…" }
            Metin { width: oc.g; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 12
                    visible: text !== ""
                    text: oturum.tamam ? (k.hizmetAdi || "Hesap") + " artık bu bilgisayarda kullanılabilir."
                          : oturum.hata ? oturum.hata
                          : oturum.soru ? (oturum.soru.aciklama || "")
                          : oturum.url !== "" || secim.tarayici
                            ? "Tarayıcınızda " + (k.hizmetAdi || "hizmetin") + " sayfası açıldı. Oturum açıp izin verin, ardından buraya dönün."
                            : (k.hizmetAdi || "Hizmet") + " ile bağlantı kuruluyor." }
            // Ek soru (örn. Apple / Proton iki aşamalı doğrulama kodu)
            Column { visible: !!oturum.soru && !oturum.hata && !oturum.tamam; width: oc.g; spacing: 8
                Text { visible: !!oturum.soru && oturum.soru.hata !== ""; width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                       text: oturum.soru ? oturum.soru.hata : ""; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
                Secici { id: ss; visible: !!oturum.soru && oturum.soru.secenekler.length > 0; width: parent.width; secenekler: oturum.soru ? oturum.soru.secenekler : [] }
                Alan { id: yanit; visible: !ss.visible; width: parent.width; horizontalAlignment: TextInput.AlignHCenter
                       echoMode: oturum.soru && oturum.soru.parola ? TextInput.Password : TextInput.Normal
                       onAccepted: if (text !== "") { Hesaplar.soruYanitla(text); oturum.soru = null } } }
            Text { visible: !oturum.tamam && !oturum.hata && !oturum.soru && oturum.url !== ""; width: oc.g; horizontalAlignment: Text.AlignHCenter
                   text: "Tarayıcı açılmadı mı? Sayfayı aç"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12
                   MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Sistem.ac(oturum.url) } }
            Item { width: oc.g; height: 34
                Row { anchors.centerIn: parent; spacing: 8
                    Dugme { visible: !oturum.tamam && !oturum.hata; yazi: "Vazgeç"; onTiklandi: { Hesaplar.oturumIptal(); k.vazgecildi() } }
                    Dugme { visible: !!oturum.soru && !oturum.hata && !oturum.tamam; yazi: "Devam"; birincil: true
                            etkin: ss.visible || yanit.text !== ""
                            onTiklandi: { Hesaplar.soruYanitla(ss.visible ? String(ss.currentValue) : yanit.text); yanit.text = ""; oturum.soru = null } }
                    Dugme { visible: oturum.hata !== ""; yazi: "Tamam"; birincil: true; onTiklandi: oturum.close() } } }
        }
    }
}
