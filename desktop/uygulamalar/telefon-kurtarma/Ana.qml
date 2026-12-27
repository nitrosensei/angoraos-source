import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora

// Telefon Kurtarma: bağlı iPhone ve Android telefonun durumu, bilgisayara yedek, dosya kopyası.
// Telefona yazılım yüklemez, silmez, sıfırlamaz (iş mantığı: angora/telefon_kurtarma.py, arka uç: Telefon).
Pencere {
    id: p
    title: "Telefon Kurtarma"
    width: 940; height: 660
    minimumWidth: 760; minimumHeight: 540
    kenarCubuguVar: true
    kenarGenislik: 230
    baslikGoster: false

    property string sayfa: "aygit"            // aygit | yedekler
    property string secili: ""
    property int sekme: 0
    property var kapali: ({})                 // yedeklenmeyecek kategoriler ("apk" dahil)
    readonly property var servis: Dosya.telefon   // iPhone eşleştirmesini yapan angora-telefon servisini açar
    readonly property var aygitlar: Telefon.aygitlar
    readonly property var aygit: aygitlar.find(function (a) { return a.kimlik === p.secili }) || aygitlar[0] || null
    readonly property string kimlik: aygit ? aygit.kimlik : ""
    readonly property var bilgi: Telefon.bilgiler[kimlik] || ({})
    readonly property bool iphone: aygit !== null && aygit.tur === "iphone"
    readonly property bool hazir: aygit !== null && aygit.kip === "hazir"
    readonly property var is_: Telefon.isDurumu
    readonly property bool mesgul: is_.tur !== undefined
    readonly property var tarama: bilgi.tarama || null
    readonly property var sonYedek: aygit ? Telefon.yedekler.find(function (y) { return y.anahtar === p.aygit.yedekAnahtar && y.tam }) || null : null
    readonly property var oneriler: { void Telefon.yedekler; return bilgi.okundu ? Telefon.oneriler(kimlik) : [] }
    readonly property var gun: ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]

    Component.onCompleted: { if (Uyg.argumanlar.indexOf("--yedekler") >= 0) sayfa = "yedekler"
                             if (Uyg.argumanlar.indexOf("--yedekle") >= 0) sekme = 1; taramaIste() }
    onSekmeChanged: taramaIste()
    onHazirChanged: taramaIste()
    onKimlikChanged: taramaIste()
    onBilgiChanged: taramaIste()
    function taramaIste() { if (sekme === 1 && hazir && !iphone && bilgi.okundu && !tarama && !mesgul) Telefon.androidTara(kimlik) }

    function boyut(b) { return Tema.boyutYazi(Math.max(0, b || 0)) }
    function tarih(t) {
        if (!t) return "Tarih bilinmiyor"
        var d = new Date(t * 1000)
        return d.getDate() + " " + gun[d.getMonth()] + " " + d.getFullYear() + " " + ("0" + d.getHours()).slice(-2) + ":" + ("0" + d.getMinutes()).slice(-2)
    }
    function yamaYazi(y) { var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(y || ""); return m ? Number(m[3]) + " " + gun[Number(m[2]) - 1] + " " + m[1] : "" }
    function seviyeRenk(s) { return s === "iyi" ? Tema.yesil : s === "bekle" || s === "uyari" ? Tema.turuncu : s === "bilgi" ? Tema.vurgu : Tema.kirmizi }
    function altAd(a) { return a.kip === "hazir" ? (Telefon.bilgiler[a.kimlik] || {}).surum || a.kipAd : a.kipAd }
    function adi(a) { var b = Telefon.bilgiler[a.kimlik] || {}; return a.tur === "android" || a.kip === "kurtarma" ? b.ad || a.ad : a.ad }

    function korumali(fn) {
        if (Telefon.klasorVar && !Telefon.klasorGizli())
            iletisim.soru("Bu diskte dosya izinleri çalışmıyor", "Seçilen disk (çoğunlukla exFAT ya da FAT) dosyaları gizleyemez: diski takan herkes yedeği okuyabilir. "
                          + (p.iphone && p.bilgi.sifreli ? "iPhone yedeğiniz parolayla şifreli olduğu için içeriği yine korunur." : ""), "Yine de Yedekle", fn)
        else fn()
    }
    function iphoneYedekle() {
        var y = Telefon.iphoneYer(kimlik), k = kimlik
        if (y.karar === "supheli")
            iletisim.soru("Yer yetmeyebilir", "Telefonda yaklaşık " + boyut(y.gereken) + " veri var, yedek klasörünün diskinde " + boyut(Telefon.bosYer)
                          + " boş. Uygulamaların kendisi yedeğe girmediği için sığabilir; yer biterse yedek güvenle durdurulur.",
                          "Yine de Yedekle", function () { korumali(function () { Telefon.iphoneYedekle(k) }) })
        else korumali(function () { Telefon.iphoneYedekle(k) })
    }
    function androidYedekle() {
        var k = kimlik, l = tarama.kategoriler.map(function (x) { return x.anahtar }).filter(function (x) { return !p.kapali[x] })
        korumali(function () { Telefon.androidYedekle(k, l, !p.kapali.apk) })
    }
    function normalAc() {
        var k = kimlik
        if (iphone) iletisim.soru("iPhone normal açılsın mı?", "iPhone'a kurtarma kipinden çıkıp yeniden başlaması söylenir. Hiçbir veri silinmez ve yazılım yüklenmez. "
                                  + "Yazılımı bozulmuşsa aynı ekrana geri dönebilir.", "Normal Aç", function () { Telefon.normalAc(k) })
        else iletisim.soru("Telefon yeniden başlatılsın mı?", "Telefon fastboot'tan çıkıp normal açılır. Hiçbir veri silinmez ve yazılım yüklenmez.",
                           "Yeniden Başlat", function () { Telefon.normalAc(k) })
    }

    onClosing: (e) => {
        if (mesgul && is_.tur !== "normal" && !cikisOnayli) {
            e.accepted = false
            iletisim.soru("İşlem durdurulup çıkılsın mı?", "Süren işlem yarıda kalır. Yeniden başlattığınızda alınan dosyalardan devam eder.", "Durdur ve Çık",
                          function () { p.cikisOnayli = true; p.close() }, { tehlike: true })
        }
    }
    property bool cikisOnayli: false

    Connections {
        target: Telefon
        function onIslemBitti(tur, durum, baslik, ileti) {
            iletisim.soru(baslik, ileti, "Tamam", null, { tek: true })
            Sistem.sesCal(durum === "tamam" ? "tamam" : "uyari")
        }
    }

    // ── Ortak bileşenler ─────────────────────────────────────
    component Yazi: Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); wrapMode: Text.WordWrap; lineHeight: 1.15 }
    component Cubuk: Rectangle {
        property real oran: 0
        property bool belirsiz: false
        property color renk: Tema.vurgu
        implicitHeight: 8; radius: 4; color: Tema.koyu ? "#3A3A3D" : "#E3E3E8"; clip: true
        Accessible.role: Accessible.ProgressBar
        Rectangle { visible: !parent.belirsiz; height: parent.height; radius: 4; color: parent.renk; width: parent.width * Math.min(1, Math.max(0, parent.oran)) }
        Rectangle { id: kayan; visible: parent.belirsiz; height: parent.height; radius: 4; color: parent.renk; width: parent.width * 0.3
            NumberAnimation on x { running: kayan.visible; loops: Animation.Infinite; from: -kayan.width; to: kayan.parent.width; duration: 1400; easing.type: Easing.InOutQuad } }
    }
    // Ölçüm kutusu: ad, büyük değer, küçük açıklama, isteğe bağlı doluluk çubuğu
    component Olcum: Rectangle {
        id: ol
        property string ad
        property string deger
        property string alt
        property real oran: -1
        property color renk: Tema.vurgu
        height: 104; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
        Accessible.role: Accessible.StaticText
        Accessible.name: ad + ": " + deger + ". " + alt
        Column {
            x: 14; y: 12; width: parent.width - 28; spacing: 4
            Text { text: ol.ad; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
            Text { text: ol.deger; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(19); font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
            Text { visible: text !== ""; text: ol.alt; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); width: parent.width; elide: Text.ElideRight }
        }
        Cubuk { visible: ol.oran >= 0; oran: ol.oran; renk: ol.renk; height: 5; x: 14; width: parent.width - 28; anchors.bottom: parent.bottom; anchors.bottomMargin: 12 }
    }
    component Tabaka: C.Popup {
        id: tb
        modal: true; dim: true; padding: 22; width: 400; focus: true
        x: parent ? (parent.width - width) / 2 : 0; y: 60
        closePolicy: C.Popup.CloseOnEscape
        C.Overlay.modal: Rectangle { color: "#40000000" }
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
    }

    // ── Kenar çubuğu ─────────────────────────────────────────
    kenarIcerik: [
        Column {
            x: 8; y: 6; width: parent.width - 16; spacing: 2
            Text { text: "Telefonlar"; leftPadding: 10; bottomPadding: 4; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); font.weight: Font.DemiBold }
            Text { visible: p.aygitlar.length === 0; text: "Bağlı telefon yok"; leftPadding: 10; topPadding: 4; bottomPadding: 8; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
            Repeater {
                model: p.aygitlar
                delegate: KenarOge {
                    required property var modelData
                    yukseklik: 46; resim: modelData.simge; yazi: p.adi(modelData); alt: p.altAd(modelData)
                    altRenk: modelData.kip === "hazir" ? Tema.metin2 : p.seviyeRenk(modelData.seviye)
                    secili: p.sayfa === "aygit" && p.kimlik === modelData.kimlik
                    onTiklandi: { p.secili = modelData.kimlik; p.sayfa = "aygit" }
                }
            }
            Item { width: 1; height: 10 }
            KenarOge { yazi: "Yedekler"; kod: 0xF0167; secili: p.sayfa === "yedekler"; onTiklandi: { p.sayfa = "yedekler"; Telefon.yedekleriOku() } }
        }
    ]
    component KenarOge: Rectangle {
        id: ko
        property string yazi
        property string alt
        property color altRenk: Tema.metin2
        property string resim
        property int kod: 0
        property int yukseklik: 30
        property bool secili: false
        signal tiklandi
        width: parent ? parent.width : 200; height: yukseklik; radius: 7
        color: secili ? Tema.secim : km.containsMouse ? Tema.uzerinde : "transparent"
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: yazi + (alt ? ", " + alt : "")
        Accessible.onPressAction: ko.tiklandi()
        Keys.onSpacePressed: ko.tiklandi()
        Keys.onReturnPressed: ko.tiklandi()
        OdakHalkasi { }
        Row {
            x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 9
            Image { visible: ko.resim !== ""; source: ko.resim ? Dosya.url(ko.resim) : ""; width: 30; height: 30; sourceSize: Qt.size(60, 60); anchors.verticalCenter: parent.verticalCenter }
            Simge { visible: ko.kod !== 0; kod: ko.kod; boyut: 16; color: ko.secili ? "white" : Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                Text { text: ko.yazi; color: ko.secili ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); width: ko.width - 60; elide: Text.ElideRight }
                Text { visible: ko.alt !== ""; text: ko.alt; color: ko.secili ? "white" : ko.altRenk; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); width: ko.width - 60; elide: Text.ElideRight }
            }
        }
        MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; onClicked: ko.tiklandi() }
    }

    // ── Telefon yok ──────────────────────────────────────────
    Column {
        visible: p.sayfa === "aygit" && p.aygit === null
        anchors.centerIn: parent; width: Math.min(parent.width - 80, 430); spacing: 12
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; spacing: 6
            Repeater { model: ["iphone.svg", "android.svg"]
                Image { required property string modelData; source: Dosya.url(Telefon.simgeDizini + modelData); width: 72; height: 72; sourceSize: Qt.size(144, 144) } }
        }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: p.mesgul ? "Telefonun yeniden açılması bekleniyor" : "Telefonunuzu kabloyla bağlayın"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(20); font.weight: Font.Bold; wrapMode: Text.WordWrap }
        Yazi { width: parent.width; horizontalAlignment: Text.AlignHCenter
               text: p.mesgul ? "Kabloyu çıkarmayın. Telefon açılınca burada yeniden görünür." : "iPhone'da ekranın kilidini açıp “Güven”e dokunun. Android'de yapmanız gerekenler telefonu takınca burada yazar. Kurtarma ekranında ya da fastboot'ta kalmış telefonlar da burada görünür." }
        Cubuk { visible: p.mesgul; width: parent.width; belirsiz: true }
        Yazi { visible: !p.mesgul; width: parent.width; horizontalAlignment: Text.AlignHCenter; font.pixelSize: Tema.yz(11); color: Tema.metin3
               text: "Telefon görünmüyorsa başka bir kablo deneyin; bazı kablolar yalnızca şarj eder." }
    }

    // ── Telefon sayfası ──────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "aygit" && p.aygit !== null
        bosluk: 28
        Column {
            width: parent.width; spacing: 18
            Item {
                width: parent.width; height: 64
                Image { id: buyukSimge; source: p.aygit ? Dosya.url(p.aygit.simge) : ""; width: 64; height: 64; sourceSize: Qt.size(128, 128) }
                Column {
                    anchors.left: buyukSimge.right; anchors.leftMargin: 12; anchors.right: sekmeler.left; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                    Text { text: p.aygit ? p.adi(p.aygit) : ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(22); font.weight: Font.Bold; width: parent.width; elide: Text.ElideRight
                           Accessible.role: Accessible.Heading; Accessible.name: text }
                    Row {
                        spacing: 6
                        Rectangle { width: 8; height: 8; radius: 4; color: p.aygit ? p.seviyeRenk(p.aygit.seviye) : Tema.gri; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: p.aygit ? [p.aygit.kipAd, p.iphone ? p.aygit.model : "", p.bilgi.surum || ""].filter(function (x) { return x && x !== p.adi(p.aygit) }).join(" · ") : ""
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
                    }
                }
                Sekmeler { id: sekmeler; visible: p.hazir; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; ad: "Bölüm"
                           secenekler: ["Durum", "Yedekleme"]; secili: p.sekme; onSecildi: (i) => p.sekme = i }
            }

            // Süren iş (hangi sekmede olursa olsun)
            Rectangle {
                visible: p.mesgul
                width: parent.width; height: isIc.height + 28; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
                Column {
                    id: isIc; x: 16; y: 14; width: parent.width - 32; spacing: 9
                    Item {
                        width: parent.width; height: Math.max(isBas.height, 30)
                        Text { id: isBas; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 100; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(14); font.weight: Font.DemiBold
                               text: p.is_.durduruluyor ? "Durduruluyor…" : p.is_.tur === "normal" ? "Telefonun yeniden açılması bekleniyor…"
                                     : p.is_.asama === "parola" || p.is_.tur === "sifre" ? "Telefonda ekran parolanızı girin"
                                     : p.is_.asama === "hazirlik" ? (p.is_.ad || "Telefon") + " hazırlanıyor…"
                                     : p.is_.asama === "apk" ? "Uygulamalar kopyalanıyor" : (p.is_.ad || "Telefon") + " yedekleniyor" }
                        Dugme { visible: p.is_.tur !== "normal"; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; yazi: "Durdur"; etkin: !p.is_.durduruluyor; onTiklandi: Telefon.durdur() }
                    }
                    Cubuk { width: parent.width; oran: p.is_.oran || 0; belirsiz: p.mesgul && p.is_.asama !== "kopya" && p.is_.asama !== "apk" }
                    Item {
                        width: parent.width; height: isYazi.height; visible: isYazi.text !== ""
                        Text { id: isYazi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                               text: p.is_.asama === "parola" || p.is_.tur === "sifre" ? "Onay telefonunuzun ekranında istenir; parolayı buraya yazmayın."
                                     : p.is_.asama === "kopya" || p.is_.asama === "apk" ? "Yüzde " + Math.floor(100 * (p.is_.oran || 0)) + (p.is_.yazi ? " · " + p.is_.yazi : " · Kabloyu çıkarmayın") : "" }
                        Text { anchors.left: isYazi.right; anchors.leftMargin: 14; anchors.right: parent.right; horizontalAlignment: Text.AlignRight; elide: Text.ElideMiddle
                               text: p.is_.dosya || ""; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
                    }
                }
            }

            // ── Hazır değil: ne yapmalı ──
            Rectangle {
                visible: p.aygit !== null && !p.hazir
                readonly property color renk: p.aygit ? p.seviyeRenk(p.aygit.seviye) : Tema.gri
                width: parent.width; height: kipIc.height + 32; radius: 10; color: Tema.saydam(renk, 0.11); border.color: Tema.saydam(renk, 0.38)
                Column {
                    id: kipIc; x: 18; y: 16; width: parent.width - 36; spacing: 10
                    Text { text: p.aygit ? p.aygit.kipAd : ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.DemiBold }
                    Yazi { width: parent.width; color: Tema.metin; text: p.aygit ? p.aygit.kipMetin : "" }
                    Yazi { visible: p.aygit !== null && p.aygit.kip === "fastboot" && !!p.bilgi.model; width: parent.width; font.pixelSize: Tema.yz(12)
                           text: "Model kodu: " + (p.bilgi.model || "") + (p.bilgi.kilitAcik ? " · önyükleyici kilidi açık" : " · önyükleyici kilitli") }
                    Dugme { visible: p.aygit !== null && (p.aygit.kip === "kurtarma" || p.aygit.kip === "fastboot"); birincil: true; etkin: !p.mesgul
                            yazi: p.iphone ? "Normal Aç…" : "Yeniden Başlat…"; onTiklandi: p.normalAc() }
                }
            }
            Grup {
                visible: p.aygit !== null && p.aygit.kip === "ayiklama-kapali"
                baslik: "USB hata ayıklamasını açma"
                altyazi: "Yalnızca kendi telefonunuzda açın ve işiniz bitince kapatın."
                Satir { simge: 0xF0B3A; baslik: "Ayarlar → Telefon hakkında"; aciklama: "“Yapım numarası” (Xiaomi'de “MIUI/OS sürümü”) satırına 7 kez dokunun." }
                Satir { simge: 0xF0B3B; baslik: "Ayarlar → Sistem → Geliştirici seçenekleri"; aciklama: "“USB hata ayıklaması” anahtarını açın." }
                Satir { simge: 0xF0B3C; baslik: "Telefondaki soruda “İzin ver”e dokunun"; aciklama: "Soru gelmezse kabloyu çıkarıp yeniden takın."; cizgi: false }
            }
            Dugme { visible: p.aygit !== null && p.aygit.kip === "ayiklama-kapali" && p.aygit.dosyaVar; yazi: "Fotoğrafları İçe Aktar…"; simge: Tema.i.resim; onTiklandi: Telefon.fotoAktar(p.kimlik) }

            // ── Durum ──
            Yazi { visible: p.hazir && p.sekme === 0 && !p.bilgi.okundu; text: "Telefonun durumu okunuyor…" }
            Grid {
                id: olcumler
                visible: p.hazir && p.sekme === 0 && !!p.bilgi.okundu
                width: parent.width; columns: width > 560 ? 4 : 2; spacing: 10
                readonly property real en: (width - (columns - 1) * spacing) / columns
                Olcum { width: olcumler.en; ad: "Yazılım"; deger: p.bilgi.surum || "Okunamadı"
                        alt: p.iphone ? (p.bilgi.yapi ? "Yapı " + p.bilgi.yapi : "") : p.yamaYazi(p.bilgi.yama) ? "Yama: " + p.yamaYazi(p.bilgi.yama) : "Yama tarihi yok" }
                Olcum { width: olcumler.en; ad: "Pil"; deger: p.bilgi.pil !== undefined ? "%" + p.bilgi.pil : "Okunamadı"
                        alt: [p.bilgi.sarjda ? "Şarj oluyor" : "", p.bilgi.pilIsi ? Math.round(p.bilgi.pilIsi) + " °C" : ""].filter(Boolean).join(" · ")
                        oran: p.bilgi.pil !== undefined ? p.bilgi.pil / 100 : -1; renk: p.bilgi.pil < 20 ? Tema.kirmizi : Tema.yesil }
                Olcum { width: olcumler.en; ad: "Pil sağlığı"; deger: p.bilgi.saglik ? "Yaklaşık %" + p.bilgi.saglik : "Bilinmiyor"
                        alt: p.bilgi.dongu !== undefined ? p.bilgi.dongu + " şarj döngüsü" : p.bilgi.saglik ? "" : "Bu telefon bildirmiyor" }
                Olcum { width: olcumler.en; ad: "Boş depolama"; deger: p.bilgi.depoToplam ? p.boyut(p.bilgi.depoBos) : "Okunamadı"; alt: p.bilgi.depoToplam ? "Toplam " + p.boyut(p.bilgi.depoToplam) : ""
                        readonly property real dolu: p.bilgi.depoToplam ? 1 - p.bilgi.depoBos / p.bilgi.depoToplam : -1
                        oran: dolu; renk: dolu > 0.95 ? Tema.kirmizi : dolu > 0.9 ? Tema.turuncu : Tema.vurgu }
            }
            Grup {
                visible: p.hazir && p.sekme === 0 && p.oneriler.length > 0
                baslik: "Değerlendirme"
                Repeater {
                    model: p.oneriler
                    Item {
                        id: on
                        required property var modelData
                        required property int index
                        width: parent ? parent.width : 0; height: onIc.height + 24
                        AyarKaro { x: 12; y: 12; boyut: 26; renk: p.seviyeRenk(on.modelData.seviye); kod: on.modelData.seviye === "iyi" ? Tema.i.tik : on.modelData.seviye === "bilgi" ? Tema.i.bilgi : 0xF0026 }
                        Column {
                            id: onIc; x: 50; y: 12; width: parent.width - 66; spacing: 3
                            Text { text: on.modelData.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.Medium; width: parent.width; wrapMode: Text.WordWrap }
                            Yazi { text: on.modelData.metin; font.pixelSize: Tema.yz(12); width: parent.width }
                        }
                        Rectangle { visible: on.index < p.oneriler.length - 1; x: 50; width: parent.width - 62; height: 1; color: Tema.cizgi; anchors.bottom: parent.bottom }
                    }
                }
            }
            Row {
                visible: p.hazir && p.sekme === 0 && !!p.bilgi.okundu; spacing: 8
                Dugme { yazi: "Yedekle"; birincil: true; onTiklandi: p.sekme = 1 }
                Dugme { visible: p.aygit !== null && p.aygit.dosyaVar; yazi: "Fotoğrafları İçe Aktar…"; onTiklandi: Telefon.fotoAktar(p.kimlik) }
                Dugme { yazi: "Yeniden Oku"; etkin: !p.mesgul; onTiklandi: Telefon.yenile(p.kimlik) }
            }

            // ── Yedekleme ──
            Grup {
                visible: p.hazir && p.sekme === 1
                baslik: "Yedek klasörü"
                Satir {
                    simge: Tema.i.klasor; cizgi: false
                    baslik: Telefon.klasor.replace(Dosya.ev(""), "Ev klasörü").replace(/\/+/g, "/")
                    aciklama: Telefon.klasorVar ? p.boyut(Telefon.bosYer) + " boş" : "Bulunamadı. Harici diskteyse takın ya da başka klasör seçin."
                    Dugme { yazi: "Değiştir…"; etkin: !p.mesgul; onTiklandi: klasorSec.open() }
                }
            }
            // iPhone
            Grup {
                visible: p.hazir && p.sekme === 1 && p.iphone
                baslik: "iPhone yedeği"
                altyazi: "Fotoğraflar, mesajlar, kişiler, ayarlar ve uygulama verileri yedeklenir. Uygulamaların kendisi ve iCloud'da duran öğeler yedeğe girmez. Bu sürüm yedeği telefona geri yüklemez; yedek Finder, Apple Aygıtları ve iTunes ile uyumludur."
                Satir {
                    simge: Tema.i.kilit; simgeRenk: p.bilgi.sifreli ? Tema.yesil : Tema.turuncu
                    baslik: p.bilgi.sifreli ? "Yedek şifreli" : "Yedek şifreli değil"
                    aciklama: p.bilgi.sifreli ? "Sağlık verileri ve kayıtlı parolalar da yedeğe girer." : "Açarsanız Sağlık verileri ve kayıtlı parolalar da yedeklenir."
                    Dugme { yazi: p.bilgi.sifreli ? "Şifrelemeyi Kapat…" : "Şifrelemeyi Aç…"; etkin: !p.mesgul && !!p.bilgi.okundu; onTiklandi: sifre.ac(!p.bilgi.sifreli) }
                }
                Satir { simge: Tema.i.saat; simgeRenk: Tema.gri; cizgi: false; baslik: "Son yedek"; aciklama: p.sonYedek ? p.tarih(p.sonYedek.zaman) + " · " + p.boyut(p.sonYedek.boyut) : "Bu klasörde henüz yok" }
            }
            Dugme { visible: p.hazir && p.sekme === 1 && p.iphone; yazi: "Şimdi Yedekle"; birincil: true; etkin: !p.mesgul && !!p.bilgi.okundu && Telefon.klasorVar; onTiklandi: p.iphoneYedekle() }

            // Android
            Yazi { visible: p.hazir && p.sekme === 1 && !p.iphone && p.tarama === null; text: "Telefondaki dosyalar listeleniyor…" }
            Rectangle {
                visible: p.hazir && p.sekme === 1 && p.tarama !== null && !p.tarama.erisim
                width: parent.width; height: erisimYok.height + 24; radius: 10; color: Tema.saydam(Tema.turuncu, 0.13); border.color: Tema.saydam(Tema.turuncu, 0.4)
                Yazi { id: erisimYok; x: 14; y: 12; width: parent.width - 28; color: Tema.metin; text: "Telefondaki dosyalara ulaşılamadı. Telefonun kilidini açıp “Yeniden Tara”ya basın." }
            }
            Grup {
                visible: p.hazir && p.sekme === 1 && !p.iphone && p.tarama !== null && p.tarama.erisim
                baslik: "Neler yedeklensin?"
                altyazi: "Daha önce kopyalanan dosyalar yeniden kopyalanmaz. Telefondan sildikleriniz yedekten silinmez."
                Repeater {
                    model: p.tarama ? p.tarama.kategoriler : []
                    Satir {
                        required property var modelData
                        simge: ({ foto: Tema.i.resim, belge: Tema.i.belge, ses: Tema.i.muzik, whatsapp: 0xF0361 })[modelData.anahtar]
                        simgeRenk: ({ foto: Tema.vurgu, belge: Tema.turuncu, ses: Tema.mor, whatsapp: Tema.yesil })[modelData.anahtar]
                        baslik: modelData.ad
                        aciklama: modelData.sayi + " dosya, " + p.boyut(modelData.boyut) + (modelData.yeni === 0 ? " · hepsi yedekte" : modelData.yeni < modelData.sayi ? " · " + modelData.yeni + " yeni, " + p.boyut(modelData.yeniBoyut) : "")
                        Anahtar { acik: !p.kapali[modelData.anahtar]; etkin: !p.mesgul; onDegisti: (x) => { var y = Object.assign({}, p.kapali); y[modelData.anahtar] = !x; p.kapali = y } }
                    }
                }
                Satir {
                    readonly property int adet: p.tarama ? p.tarama.uygulamalar.length : 0
                    readonly property int yeni: p.tarama ? p.tarama.uygulamalar.filter(function (u) { return !u.yedekte }).length : 0
                    simge: Tema.i.uygulama; simgeRenk: Tema.gri; cizgi: false
                    baslik: "Uygulama kurulum dosyaları (APK)"
                    aciklama: adet + " uygulama" + (adet && !yeni ? " · hepsi yedekte" : "")
                    Dugme { yazi: "Listele"; etkin: parent.parent.adet > 0; onTiklandi: uygListe.open() }
                    Anahtar { ad: "Uygulama kurulum dosyaları"; acik: !p.kapali.apk; etkin: !p.mesgul; anchors.verticalCenter: parent.verticalCenter
                              onDegisti: (x) => { var y = Object.assign({}, p.kapali); y.apk = !x; p.kapali = y } }
                }
            }
            Row {
                visible: p.hazir && p.sekme === 1 && !p.iphone; spacing: 8
                Dugme { yazi: "Şimdi Yedekle"; birincil: true; etkin: !p.mesgul && p.tarama !== null && p.tarama.erisim && Telefon.klasorVar; onTiklandi: p.androidYedekle() }
                Dugme { yazi: "Yeniden Tara"; etkin: !p.mesgul && p.tarama !== null; onTiklandi: Telefon.androidTara(p.kimlik) }
                Yazi { visible: p.sonYedek !== null; text: p.sonYedek ? "Son yedek: " + p.tarih(p.sonYedek.zaman) : ""; font.pixelSize: Tema.yz(12); anchors.verticalCenter: parent.verticalCenter; leftPadding: 6 }
            }
            Rectangle {
                visible: p.hazir && p.sekme === 1 && !p.iphone
                width: parent.width; height: veriNot.height + 24; radius: 10; color: Tema.saydam(Tema.vurgu, 0.10); border.color: Tema.saydam(Tema.vurgu, 0.32)
                Yazi { id: veriNot; x: 14; y: 12; width: parent.width - 28; color: Tema.metin; font.pixelSize: Tema.yz(12)
                       text: "Android, uygulamaların içindeki verileri bilgisayara vermez: oturumlar, oyun kayıtları, mesajlar ve WhatsApp sohbetleri bu yedekte yoktur. WhatsApp için uygulamanın kendi sohbet yedeğini, kişiler ve SMS için Google ya da üretici hesabının yedeğini açık tutun." }
            }
        }
    }

    // ── Yedekler ─────────────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "yedekler"
        bosluk: 28
        Column {
            width: parent.width; spacing: 18
            Text { text: "Yedekler"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(22); font.weight: Font.Bold; Accessible.role: Accessible.Heading; Accessible.name: text }
            Yazi { width: parent.width; text: "Yedekler yalnızca bu bilgisayarda, seçtiğiniz klasörde durur. Bir yedeği kaldırmak için klasörünü Dosyalar'dan silin." }
            Grup {
                Satir { visible: Telefon.yedekler.length === 0; cizgi: false; baslik: "Bu klasörde telefon yedeği yok"; aciklama: "Telefonunuzu bağlayıp Yedekleme bölümünden ilk yedeği alın." }
                Repeater {
                    model: Telefon.yedekler
                    Item {
                        id: yd
                        required property var modelData
                        required property int index
                        width: parent ? parent.width : 0; height: 62
                        Image { id: ydR; x: 12; anchors.verticalCenter: parent.verticalCenter; width: 36; height: 36; sourceSize: Qt.size(72, 72); source: Dosya.url(yd.modelData.simge) }
                        Column {
                            anchors.left: ydR.right; anchors.leftMargin: 12; anchors.right: ydD.left; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                            Text { text: yd.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
                            Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11)
                                   text: [p.tarih(yd.modelData.zaman), p.boyut(yd.modelData.boyut), yd.modelData.surum, yd.modelData.sifreli ? "şifreli" : "",
                                          yd.modelData.tur === "android" ? yd.modelData.dosya + " dosya" : ""].filter(Boolean).join(" · ") }
                            Text { visible: !yd.modelData.tam; text: yd.modelData.tur === "iphone" ? "Yarım kalmış, kullanılamaz. Yeniden yedekleyin." : "Tamamlanmadı; yeniden başlatınca kalan yerden sürer."
                                   color: Tema.turuncu; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
                        }
                        Dugme { id: ydD; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; yazi: "Klasörü Aç"; onTiklandi: Telefon.klasorAc(yd.modelData.yol) }
                        Rectangle { visible: yd.index < Telefon.yedekler.length - 1; x: 60; width: parent.width - 72; height: 1; color: Tema.cizgi; anchors.bottom: parent.bottom }
                    }
                }
            }
            Row { spacing: 8
                Dugme { yazi: "Yedek Klasörünü Değiştir…"; etkin: !p.mesgul; onTiklandi: klasorSec.open() } }
        }
    }

    // ── Pencereler ───────────────────────────────────────────
    FolderDialog { id: klasorSec; title: "Yedeklerin duracağı klasörü seçin"; currentFolder: Dosya.url(Dosya.ev("")); onAccepted: Telefon.klasorSec(String(selectedFolder)) }

    // Yedek parolası: yalnızca bellekte; gönderilince ve kapanınca alanlar silinir
    Tabaka {
        id: sifre
        property bool acilacak: true
        readonly property bool uygun: pr1.text.length > 0 && (!acilacak || (pr1.text.length >= 6 && pr1.text === pr2.text))
        function ac(x) { acilacak = x; open(); pr1.forceActiveFocus() }
        function gonder() { if (!uygun) return; var x = pr1.text; close(); Telefon.sifrele(p.kimlik, acilacak, x) }
        onClosed: { pr1.clear(); pr2.clear() }
        contentItem: Column {
            spacing: 12
            Text { text: sifre.acilacak ? "Yedek şifrelemesini aç" : "Yedek şifrelemesini kapat"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.Bold; width: parent.width; wrapMode: Text.WordWrap }
            Yazi { width: parent.width; text: sifre.acilacak ? "Yeni bir yedek parolası belirleyin. Bu, telefonun ekran parolası değildir. Unutursanız yedek açılamaz; güvenli bir yere yazın."
                                                             : "Şu anki yedek parolasını girin. Sonraki yedeklere Sağlık verileri ve kayıtlı parolalar girmez." }
            Alan { id: pr1; width: parent.width; echoMode: TextInput.Password; ad: "Yedek parolası"; placeholderText: sifre.acilacak ? "Yeni yedek parolası (en az 6 karakter)" : "Yedek parolası"
                   onAccepted: sifre.acilacak ? pr2.forceActiveFocus() : sifre.gonder() }
            Alan { id: pr2; visible: sifre.acilacak; width: parent.width; echoMode: TextInput.Password; ad: "Yedek parolası yeniden"; placeholderText: "Yeniden yazın"; onAccepted: sifre.gonder() }
            Text { visible: sifre.acilacak && pr2.text !== "" && pr1.text !== pr2.text; text: "Parolalar aynı değil"; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
            Row { anchors.right: parent.right; spacing: 8
                Dugme { yazi: "Vazgeç"; onTiklandi: sifre.close() }
                Dugme { yazi: sifre.acilacak ? "Şifrelemeyi Aç" : "Şifrelemeyi Kapat"; birincil: true; etkin: sifre.uygun; onTiklandi: sifre.gonder() } }
        }
    }

    Tabaka {
        id: uygListe
        width: 460
        contentItem: Column {
            spacing: 12
            Text { text: "Telefona yüklenen uygulamalar"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.Bold }
            ListView {
                width: parent.width; height: Math.min(340, contentHeight); clip: true; model: p.tarama ? p.tarama.uygulamalar : []
                C.ScrollBar.vertical: C.ScrollBar { }
                delegate: Item {
                    required property var modelData
                    width: ListView.view.width; height: 28
                    Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 90; elide: Text.ElideMiddle; text: modelData.paket; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                    Text { visible: modelData.yedekte; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; text: "Yedekte"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
                }
            }
            Yazi { width: parent.width; font.pixelSize: Tema.yz(11); text: "Uygulama adları yerine paket adları gösterilir. Bu liste yedek klasörüne de yazılır." }
            Dugme { anchors.right: parent.right; yazi: "Kapat"; onTiklandi: uygListe.close() }
        }
    }
    Iletisim { id: iletisim }
}
