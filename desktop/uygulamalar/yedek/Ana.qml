import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora
import AngoraHesap

// Yedekleme: rclone üstünde zamanlanmış yedekleme işleri, geri yükleme ve geçmiş.
// Hesaplar Sistem Ayarları → İnternet Hesapları ile ortaktır (Hesaplar = hesaplar_arka.py). Yedekleme isteğe bağlıdır.
Pencere {
    id: p
    title: "Yedekleme"
    width: 900; height: 600
    minimumWidth: 780; minimumHeight: 560
    kenarCubuguVar: true
    kenarGenislik: 210
    baslikGoster: false

    property string sayfa: "genel"          // genel, isler, hesaplar, geri, gecmis
    readonly property var isler: Yedek.isler
    readonly property var canli: Yedek.canli
    readonly property var tumHesaplar: Hesaplar.hesaplar
    // Yedekleme hedefi olabilen ve İnternet Hesapları'nda "Yedekleme" açık olan hesaplar
    readonly property var hesaplar: tumHesaplar.filter(function (h) { return h.yedekleme })
    readonly property bool calisanVar: isler.some(function (i) { return p.durumu(i).durum === "calisiyor" })
    readonly property bool hataVar: isler.some(function (i) { return i.durum && i.durum.durum === "hatali" })
    // Elle başlatılan ya da zamanı gelen yedekleme bitince "tamamlandı" sesi (uygulama açıkken; hata uyarısını Iletisim çalar)
    onCalisanVarChanged: if (!calisanVar && !hataVar && _hazir) Sistem.sesCal("tamam")
    property double simdi: Date.now()
    property var hesapEklenince: null       // yeni hesap eklenince çağrılır (sihirbaz seçsin diye)
    property var baglaniyor: ({})           // hesap adı → true (bağlama/çözme sürerken)

    readonly property var aylar: ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]
    readonly property var gunAdlari: ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"]
    readonly property var saatler: { var l = []; for (var s = 0; s < 24; s++) { l.push(ikiHane(s) + ":00"); l.push(ikiHane(s) + ":30") } return l }

    Timer { interval: 30000; running: true; repeat: true; onTriggered: p.simdi = Date.now() }

    // ── Biçimlendirme ─────────────────────────────────────────
    function ikiHane(n) { return (n < 10 ? "0" : "") + n }
    function boyut(b) { return Tema.boyutYazi(Math.max(0, b || 0)) }
    function hizYazi(h) { return h > 0 ? Tema.boyutYazi(h) + "/sn" : "" }
    function sureYazi(sn) {
        if (sn < 0 || sn === undefined) return ""
        if (sn < 60) return Math.max(1, Math.round(sn)) + " sn"
        if (sn < 3600) return Math.round(sn / 60) + " dk"
        var sa = Math.floor(sn / 3600), dk = Math.round((sn % 3600) / 60)
        return sa + " sa" + (dk ? " " + dk + " dk" : "")
    }
    function saatYazi(d) { return ikiHane(d.getHours()) + ":" + ikiHane(d.getMinutes()) }
    function oncesi(t) {
        if (!t) return ""
        var fark = p.simdi / 1000 - t
        if (fark < 60) return "az önce"
        if (fark < 3600) return Math.floor(fark / 60) + " dk önce"
        var d = new Date(t * 1000), bugun = new Date(p.simdi), dun = new Date(p.simdi - 86400000)
        if (d.toDateString() === bugun.toDateString()) return Math.floor(fark / 3600) + " sa önce"
        if (d.toDateString() === dun.toDateString()) return "dün " + saatYazi(d)
        return d.getDate() + " " + aylar[d.getMonth()] + (d.getFullYear() !== bugun.getFullYear() ? " " + d.getFullYear() : "") + " " + saatYazi(d)
    }
    function sonrakiYazi(t) {
        if (!t) return ""
        var d = new Date(t * 1000), bugun = new Date(p.simdi), yarin = new Date(p.simdi + 86400000)
        if (d.toDateString() === bugun.toDateString()) return "bugün " + saatYazi(d)
        if (d.toDateString() === yarin.toDateString()) return "yarın " + saatYazi(d)
        return gunAdlari[(d.getDay() + 6) % 7] + " " + saatYazi(d)
    }
    function zamanYazi(z) {
        if (!z || z.tur === "elle") return "Elle"
        if (z.tur === "saatlik") return "Her saat"
        if (z.tur === "gunluk") return "Her gün " + z.saat
        return "Her " + gunAdlari[(z.gun || 1) - 1] + " " + z.saat
    }
    function modYazi(m) { return m === "esitle" ? "Eşitleme" : m === "cift" ? "Çift yönlü eşitleme" : "Yedekleme" }
    function durumu(i) { return p.canli[i.id] || i.durum || {} }
    function sonDurumYazi(i) {
        var d = i.durum || {}
        if (d.hazirlaniyor) d = d.son || {}
        if (!d.durum) return "Henüz yedeklenmedi"
        if (d.durum === "basarili") return "Son yedekleme " + oncesi(d.bitis)
        if (d.durum === "uyari") return "Son yedekleme " + oncesi(d.bitis) + " · " + d.ileti
        if (d.durum === "iptal") return "Son yedekleme iptal edildi"
        if (d.durum === "calisiyor") return "Yedekleniyor…"
        return "Son yedekleme başarısız" + (d.ileti ? ": " + d.ileti : "")
    }
    function sonDurumRenk(i) {
        var d = i.durum || {}
        return d.durum === "hatali" ? Tema.kirmizi : d.durum === "uyari" ? Tema.turuncu : Tema.metin2
    }
    function ilerlemeYazi(d) {
        if (d.hazirlaniyor || !d.asama) return "Hazırlanıyor…"
        var s = d.asama + (d.asamaSayi > 1 ? " (" + d.asamaNo + "/" + d.asamaSayi + ")" : "")
        if (d.toplamBayt > 0) s += " · " + boyut(d.bayt) + " / " + boyut(d.toplamBayt)
        else s += " · değişiklikler denetleniyor"
        return s
    }
    function ilerlemeAlt(d) {
        if (d.duraklatildi) return "Duraklatıldı"
        var l = []
        if (d.hiz > 0) l.push(hizYazi(d.hiz))
        if (d.eta > 0) l.push("yaklaşık " + sureYazi(d.eta) + " kaldı")
        if (d.toplamAktarim > 0) l.push(d.aktarilan + " / " + d.toplamAktarim + " dosya")
        return l.join(" · ")
    }
    function hesapBul(ad) { for (var i = 0; i < tumHesaplar.length; i++) if (tumHesaplar[i].ad === ad) return tumHesaplar[i]; return null }

    // ── Eylemler ──────────────────────────────────────────────
    function git(s) { sayfa = s; if (s === "geri") geriSayfa.baslat("") }
    function hepsiniBaslat() { for (var i = 0; i < isler.length; i++) if (durumu(isler[i]).durum !== "calisiyor") Yedek.isBaslat(isler[i].id) }
    function hizliKur(kimlik) {
        hesapEkle.hizmetAdi = Hesaplar.saglayici(kimlik).ad
        var h = Yedek.hizliBaslat(kimlik)
        if (h) iletisim.bilgi("Başlatılamadı", h)
    }
    function isMenusu(i, oge) {
        var q = oge.mapToItem(menu.parent, 0, oge.height + 4)
        var calisiyor = durumu(i).durum === "calisiyor"
        var l = [
            { yazi: calisiyor ? "Yedekleniyor…" : "Şimdi Yedekle", simge: 0xF0167, devre: calisiyor, eylem: function () { Yedek.isBaslat(i.id) } },
            { yazi: "Geri Yükle…", simge: 0xF006F, eylem: function () { p.sayfa = "geri"; geriSayfa.baslat(i.id) } },
            { yazi: "Düzenle…", simge: Tema.i.duzenle, eylem: function () { sihirbaz.duzenle(i) } }
        ]
        if (i.durum && i.durum.gunluk) l.push({ yazi: "Son Günlüğü Göster", simge: Tema.i.belge, eylem: function () { gunlukSayfasi.goster(i.ad, i.durum.gunluk) } })
        if (i.mod === "cift") l.push({ yazi: "Yeniden Eşitle", simge: 0xF04E6, devre: calisiyor, eylem: function () {
            iletisim.soru("Çift yönlü eşitleme baştan kurulsun mu?", "İki taraftaki dosyalar karşılaştırılıp birleştirilir; hiçbir dosya silinmez. Uzun sürebilir.",
                          "Yeniden Eşitle", function () { Yedek.yenidenEsitle(i.id) }) } })
        if (i.hedefTur === "yerel") l.push({ yazi: "Hedef Klasörü Aç", simge: Tema.i.klasor, eylem: function () { Sistem.ac(i.yerelYol) } })
        l.push({ ayrac: true })
        l.push({ yazi: "Sil…", simge: Tema.i.cop, tehlike: true, eylem: function () {
            iletisim.soru("“" + i.ad + "” silinsin mi?", "Zamanlanmış yedeklemeler durur. Daha önce alınmış yedekler hedefte kalır; silinmez.",
                          "Sil", function () { Yedek.isSil(i.id) }, { tehlike: true }) } })
        menu.goster(q.x - 200, q.y, l)
    }

    Connections {
        target: Yedek
        function onHizliHazir(id) { p.sayfa = "genel" }
        function onIslemBitti(tur, basari, ileti) {
            if (!basari) iletisim.bilgi(tur === "zamanla" ? "Zamanlama kurulamadı" : tur === "baslat" ? "Yedekleme başlatılamadı" : "İşlem tamamlanamadı", ileti)
        }
    }
    Connections {
        target: Hesaplar
        function onIslemBitti(tur, basari, ileti) {
            if (tur === "bagla" || tur === "baglantiyiKes") p.baglaniyor = ({})
            if (tur === "hesap" || basari) return
            iletisim.bilgi(tur === "bagla" ? "Klasör olarak bağlanamadı" : tur === "hesapSil" ? "Hesap kaldırılamadı" : "İşlem tamamlanamadı", ileti)
        }
    }

    // ── Ortak bileşenler ──────────────────────────────────────
    component Cubuk: Item {
        id: cb
        property real oran: 0
        property bool belirsiz: false
        property color renk: Tema.vurgu
        implicitHeight: 6
        Rectangle { anchors.fill: parent; radius: height / 2; color: Tema.koyu ? "#3A3A3D" : "#E3E3E8" }
        Rectangle {
            visible: !cb.belirsiz
            height: parent.height; radius: height / 2; color: cb.renk
            width: Math.max(height, parent.width * Math.min(1, Math.max(0, cb.oran)))
            Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
        }
        Item {
            visible: cb.belirsiz; anchors.fill: parent; clip: true
            Rectangle {
                width: parent.width * 0.3; height: parent.height; radius: height / 2; color: cb.renk
                SequentialAnimation on x { running: cb.belirsiz && cb.visible; loops: Animation.Infinite
                    NumberAnimation { from: -cb.width * 0.3; to: cb.width; duration: 1300; easing.type: Easing.InOutQuad } }
            }
        }
    }

    component Isaret: Rectangle {
        property bool secili: false
        width: 20; height: 20; radius: 10
        color: secili ? Tema.vurgu : "transparent"
        border.width: secili ? 0 : 1.5; border.color: Tema.koyu ? "#5A5A5E" : "#C7C7CC"
        Simge { anchors.centerIn: parent; visible: parent.secili; kod: Tema.i.tik; boyut: 14; color: "white" }
    }

    component Metin: Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; wrapMode: Text.WordWrap; lineHeight: 1.15 }

    // Canlı ilerleme bloğu (kart içinde)
    component Ilerleme: Column {
        id: il
        property var is_: ({})
        readonly property var d: p.durumu(is_)
        spacing: 6
        Item { width: parent.width; height: 18
            Text { text: p.ilerlemeYazi(il.d); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; width: parent.width - dg.width - 8; elide: Text.ElideRight
                   anchors.verticalCenter: parent.verticalCenter }
            Row { id: dg; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                SimgeDugme { kod: il.d.duraklatildi ? 0xF040A : 0xF03E4; boyut: 16; height: 22; visible: !il.d.hazirlaniyor
                             onTiklandi: il.d.duraklatildi ? Yedek.isSurdur(il.is_.id) : Yedek.isDuraklat(il.is_.id) }
                SimgeDugme { kod: Tema.i.kapat; boyut: 16; height: 22
                             onTiklandi: iletisim.soru("Yedekleme durdurulsun mu?", "Şimdiye kadar aktarılan dosyalar hedefte kalır; bir sonraki yedeklemede kalan yerden devam edilir.",
                                                       "Durdur", function () { Yedek.isIptal(il.is_.id) }, { tehlike: true }) } }
        }
        Cubuk { width: parent.width; oran: il.d.oran || 0; belirsiz: !!il.d.hazirlaniyor || !(il.d.toplamBayt > 0)
                renk: il.d.duraklatildi ? Tema.gri : Tema.vurgu }
        Item { width: parent.width; height: 15
            Text { id: ia; text: p.ilerlemeAlt(il.d); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
            Text { anchors.left: ia.right; anchors.leftMargin: 10; anchors.right: parent.right; horizontalAlignment: Text.AlignRight
                   text: il.d.dosya || ""; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; elide: Text.ElideMiddle } }
    }

    // Yedekleme işi kartı
    component IsKarti: Rectangle {
        id: ik
        property var is_: ({})
        readonly property bool calisiyor: p.durumu(is_).durum === "calisiyor"
        width: parent ? parent.width : 400
        height: ic.height + 28; radius: 12
        color: Tema.yuzey; border.color: Tema.cizgi
        Column {
            id: ic; x: 14; y: 14; width: parent.width - 28; spacing: 12
            Item { width: parent.width; height: 40
                HizmetSimgesi { id: iks; logo: ik.is_.logo || ""; renk: ik.is_.renk || Tema.gri; kod: ik.is_.simge || 0; harf: ik.is_.harf || ""; boyut: 40 }
                Column { anchors.left: iks.right; anchors.leftMargin: 12; anchors.right: iksag.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                    Row { spacing: 6; width: parent.width
                        Text { text: ik.is_.ad || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold; elide: Text.ElideRight
                               width: Math.min(implicitWidth, parent.width - (kl.visible ? kl.width + 6 : 0)) }
                        Simge { id: kl; visible: !!ik.is_.sifrele; kod: Tema.i.kilit; boyut: 13; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter } }
                    Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                           text: (ik.is_.kaynakAdlari || []).join(", ") + "  →  " + (ik.is_.hedefYazi || "") }
                }
                Row { id: iksag; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                    Dugme { visible: !ik.calisiyor; yazi: "Şimdi Yedekle"; onTiklandi: Yedek.isBaslat(ik.is_.id) }
                    SimgeDugme { id: ikm; kod: 0xF01D8; onTiklandi: p.isMenusu(ik.is_, ikm) } }
            }
            Ilerleme { visible: ik.calisiyor; width: parent.width; is_: ik.is_ }
            Row { visible: !ik.calisiyor; width: parent.width; spacing: 14
                Repeater {
                    model: [[0xF04E6, p.modYazi(ik.is_.mod)], [Tema.i.saat, p.zamanYazi(ik.is_.zaman) + (ik.is_.sonraki ? " · sonraki " + p.sonrakiYazi(ik.is_.sonraki) : "")]]
                    Row { required property var modelData; spacing: 5
                        Simge { kod: modelData[0]; boyut: 13; color: Tema.metin3; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: modelData[1]; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                }
            }
            Rectangle { visible: !ik.calisiyor; width: parent.width; height: 1; color: Tema.cizgi }
            Item { visible: !ik.calisiyor; width: parent.width; height: 16
                Row { spacing: 6; anchors.verticalCenter: parent.verticalCenter; width: parent.width - (ikg.visible ? ikg.width + 10 : 0)
                    Simge { kod: ik.is_.hesapYok ? 0xF0026 : (ik.is_.durum || {}).durum === "hatali" ? 0xF0028 : (ik.is_.durum || {}).durum === "basarili" ? 0xF05E0 : Tema.i.bilgi
                            boyut: 14; color: ik.is_.hesapYok ? Tema.turuncu : (ik.is_.durum || {}).durum === "hatali" ? Tema.kirmizi : (ik.is_.durum || {}).durum === "basarili" ? Tema.yesil : Tema.metin3
                            anchors.verticalCenter: parent.verticalCenter }
                    Text { width: parent.width - 20; elide: Text.ElideRight; font.family: Tema.yazi; font.pixelSize: 12
                           text: ik.is_.hesapYok ? "Bulut hesabı bulunamadı. Hesaplar bölümünden yeniden ekleyin." : p.sonDurumYazi(ik.is_)
                           color: ik.is_.hesapYok ? Tema.turuncu : p.sonDurumRenk(ik.is_) } }
                Text { id: ikg; visible: (ik.is_.durum || {}).durum === "hatali" && !!(ik.is_.durum || {}).gunluk
                       anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                       text: "Ayrıntılar"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12
                       MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: gunlukSayfasi.goster(ik.is_.ad, ik.is_.durum.gunluk) } }
            }
        }
    }

    component BosDurum: Column {
        id: bd
        property int kod: Tema.i.bulut
        property string baslik
        property string metin
        property string dugme: ""
        signal tiklandi
        spacing: 10
        width: parent ? parent.width : 400
        Item { width: 1; height: 40 }
        Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: bd.kod; boyut: 54; color: Tema.metin3 }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: bd.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold }
        Metin { anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(parent.width, 380); horizontalAlignment: Text.AlignHCenter; text: bd.metin }
        Item { width: 1; height: 4 }
        Dugme { visible: bd.dugme !== ""; anchors.horizontalCenter: parent.horizontalCenter; yazi: bd.dugme; birincil: true; onTiklandi: bd.tiklandi() }
    }

    // ── Tabaka (sheet) temeli ─────────────────────────────────
    component Tabaka: C.Popup {
        id: tb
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

    // ── Kenar çubuğu ──────────────────────────────────────────
    kenarIcerik: [
        Column {
            x: 8; y: 6; width: parent.width - 16; spacing: 2
            Repeater {
                model: [["genel", "Genel Bakış", Tema.i.kalkan], ["isler", "Yedekleme İşleri", 0xF04E6], ["hesaplar", "Hesaplar", Tema.i.bulut],
                        ["geri", "Geri Yükle", 0xF006F], ["gecmis", "Geçmiş", 0xF02DA]]
                delegate: Rectangle {
                    id: ko
                    required property var modelData
                    readonly property bool secili: p.sayfa === modelData[0]
                    width: parent.width; height: 30; radius: 7
                    color: secili ? Tema.secim : km.containsMouse ? Tema.uzerinde : "transparent"
                    Row { x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 9
                        Simge { kod: ko.modelData[2]; boyut: 16; color: ko.secili ? "white" : Tema.vurgu }
                        Text { text: ko.modelData[1]; color: ko.secili ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 } }
                    Rectangle { visible: modelData[0] === "isler" && p.hataVar; width: 8; height: 8; radius: 4; color: Tema.kirmizi
                                anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter }
                    Donen { visible: modelData[0] === "isler" && p.calisanVar && !p.hataVar; boyut: 14; color: ko.secili ? "white" : Tema.metin2
                            anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter }
                    MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; onClicked: p.git(modelData[0]) }
                }
            }
            // Aynı bilgisayardaki Windows'tan dosya, yer imi ve duvar kâğıdı getirme (ayrı uygulama: angora-tasi)
            Item { width: 1; height: 10 }
            Rectangle {
                width: parent.width; height: 30; radius: 7
                color: wt.containsMouse ? Tema.uzerinde : "transparent"
                Accessible.role: Accessible.Button; Accessible.name: "Windows'tan Taşı"
                Row { x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 9
                    Simge { kod: Tema.i.indir; boyut: 16; color: Tema.metin2 }
                    Text { text: "Windows'tan Taşı…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
                MouseArea { id: wt; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Sistem.baslat("angora-tasi") }
            }
        }
    ]

    // ── rclone yoksa ──────────────────────────────────────────
    Item {
        anchors.fill: parent
        visible: !Hesaplar.rcloneVar
        z: 5
        Rectangle { anchors.fill: parent; color: Tema.zemin }
        Column {
            anchors.centerIn: parent; width: 420; spacing: 12
            HizmetSimgesi { anchors.horizontalCenter: parent.horizontalCenter; renk: Tema.gri; kod: Tema.i.bulut; boyut: 64 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "rclone kurulu değil"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
            Metin { width: parent.width; horizontalAlignment: Text.AlignHCenter
                    text: "Yedekleme, bulut hizmetlerine bağlanmak için rclone'u kullanır. Terminalde aşağıdaki komutla kurup yeniden deneyin." }
            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: kk.implicitWidth + 28; height: 32; radius: 7; color: Tema.yuzey2; border.color: Tema.cizgi
                Text { id: kk; anchors.centerIn: parent; text: "sudo apt install rclone fuse3"; color: Tema.metin; font.family: Tema.mono; font.pixelSize: 12 } }
            Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                Dugme { yazi: "Komutu Kopyala"; simge: Tema.i.kopyala; onTiklandi: Sistem.panoyaYaz("sudo apt install rclone fuse3") }
                Dugme { yazi: "Yeniden Dene"; birincil: true; onTiklandi: Hesaplar.yenile() } }
        }
    }

    // ── Genel Bakış ───────────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "genel"
        bosluk: 28
        Column {
            width: parent.width; spacing: 18
            Rectangle {
                visible: Hesaplar.konfigSifreli
                width: parent.width; height: kb.height + 20; radius: 10; color: Tema.saydam(Tema.turuncu, 0.14); border.color: Tema.saydam(Tema.turuncu, 0.4)
                Metin { id: kb; x: 14; y: 10; width: parent.width - 28; color: Tema.metin
                        text: "rclone yapılandırma dosyanız parolayla şifrelenmiş. Yedekleme bu dosyaya hesap ekleyemez; şifrelemeyi kaldırın (rclone config → s) ya da hesapları rclone ile ekleyin." }
            }

            // Yedekleme kapalı ve tanıtım geçildi: sakin boş durum, hiçbir şey çalışmaz
            BosDurum {
                visible: p.isler.length === 0 && Yedek.tanitimGizli
                kod: 0xF0167; baslik: "Yedekleme kapalı"
                metin: "Siz bir yedekleme işi oluşturmadıkça hiçbir şey yedeklenmez ya da zamanlanmaz."
                dugme: "Yedeklemeyi Kur…"; onTiklandi: sihirbaz.yeni("")
            }

            // İlk açılış: hiç iş yok
            Column {
                visible: p.isler.length === 0 && !Yedek.tanitimGizli
                width: parent.width; spacing: 18
                Item { width: 1; height: 8 }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 84; height: 84; radius: 22
                    gradient: Gradient { GradientStop { position: 0; color: "#5AC8FA" } GradientStop { position: 1; color: "#0A6CFF" } }
                    Simge { anchors.centerIn: parent; kod: 0xF0167; boyut: 48; color: "white" }
                }
                Column { width: parent.width; spacing: 6
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Dosyalarınızı güvende tutun"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 24; font.weight: Font.Bold }
                    Metin { anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(parent.width, 460); horizontalAlignment: Text.AlignHCenter
                            text: "Belgeleriniz, masaüstünüz ve fotoğraflarınız kendiliğinden buluta ya da bir diske yedeklenir. Bir şey kaybolursa birkaç tıkla geri getirirsiniz." } }
                Item { width: 1; height: 2 }
                // Tek tıkla Google Drive
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 480); height: 76; radius: 14
                    color: gd.containsMouse ? Qt.darker(Tema.vurgu, 1.08) : Tema.vurgu
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Rectangle { x: 14; anchors.verticalCenter: parent.verticalCenter; width: 48; height: 48; radius: 12; color: "white"
                        HizmetSimgesi { anchors.centerIn: parent; logo: Hesaplar.saglayici("drive").logo || ""; renk: "#1A73E8"; boyut: 34 } }
                    Column { x: 76; anchors.verticalCenter: parent.verticalCenter; spacing: 3; width: parent.width - 110
                        Text { text: "Google Drive'a yedekle"; color: "white"; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.DemiBold }
                        Text { width: parent.width; elide: Text.ElideRight; text: "Belgeler, Masaüstü ve Resimler · her gün 20:00 · eski sürümler saklanır"
                               color: "#D9FFFFFF"; font.family: Tema.yazi; font.pixelSize: 12 } }
                    Simge { anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.ileri; boyut: 22; color: "white" }
                    MouseArea { id: gd; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: p.hizliKur("drive") }
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 12
                    Repeater {
                        model: [[Tema.i.disk, "Harici diske yedekle", "USB disk ya da ikinci sürücü", "yerel"],
                                [Tema.i.bulut, "Başka bir hizmet", "OneDrive, Dropbox, Nextcloud…", "bulut"]]
                        Rectangle {
                            required property var modelData
                            width: Math.min(234, (Math.min(p.width - 260, 480) - 12) / 2); height: 64; radius: 12
                            color: sm.containsMouse ? Tema.yuzey2 : Tema.yuzey; border.color: Tema.cizgi
                            Simge { x: 14; anchors.verticalCenter: parent.verticalCenter; kod: modelData[0]; boyut: 24; color: Tema.vurgu }
                            Column { x: 48; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 58; spacing: 2
                                Text { text: modelData[1]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
                                Text { text: modelData[2]; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; width: parent.width; elide: Text.ElideRight } }
                            MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sihirbaz.yeni(modelData[3]) }
                        }
                    }
                }
                Metin { anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(parent.width, 460); horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: 11; color: Tema.metin3
                        text: "Google Drive için tarayıcınızda oturum açmanız istenir. Parolanız Angora'ya hiç ulaşmaz." }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Şimdi değil"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                       MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: Yedek.tanitimiGizle() } }
            }

            // İşler varken: durum özeti
            Column {
                id: ozetK
                visible: p.isler.length > 0
                width: parent.width; spacing: 18
                readonly property var ozet: {
                    var enSon = 0, sonraki = 0
                    for (var i = 0; i < p.isler.length; i++) {
                        var d = p.isler[i].durum || {}
                        if (d.durum === "basarili" || d.durum === "uyari") enSon = Math.max(enSon, d.bitis || 0)
                        var s = p.isler[i].sonraki
                        if (s && (!sonraki || s < sonraki)) sonraki = s
                    }
                    return { enSon: enSon, sonraki: sonraki }
                }
                Rectangle {
                    width: parent.width; height: 104; radius: 14
                    color: Tema.yuzey; border.color: Tema.cizgi
                    Rectangle {
                        id: oz; x: 20; anchors.verticalCenter: parent.verticalCenter; width: 60; height: 60; radius: 30
                        color: Tema.saydam(p.calisanVar ? Tema.vurgu : p.hataVar ? Tema.kirmizi : Tema.yesil, 0.16)
                        Donen { visible: p.calisanVar; anchors.centerIn: parent; kod: 0xF04E6; boyut: 30; color: Tema.vurgu }
                        Simge { visible: !p.calisanVar; anchors.centerIn: parent; kod: p.hataVar ? 0xF0028 : 0xF05E0; boyut: 32; color: p.hataVar ? Tema.kirmizi : Tema.yesil }
                    }
                    Column {
                        anchors.left: oz.right; anchors.leftMargin: 16; anchors.right: hb.left; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                        Text { text: p.calisanVar ? "Yedekleniyor…" : p.hataVar ? "Bir yedekleme tamamlanamadı" : ozetK.ozet.enSon ? "Dosyalarınız yedekli" : "Yedeklemeye hazır"
                               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold; width: parent.width; elide: Text.ElideRight }
                        Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                               text: { var o = ozetK.ozet; var l = []
                                       if (o.enSon) l.push("Son yedekleme " + p.oncesi(o.enSon))
                                       if (o.sonraki) l.push("sonraki " + p.sonrakiYazi(o.sonraki))
                                       return l.length ? l.join(" · ") : "Henüz yedekleme yapılmadı" } }
                    }
                    Dugme { id: hb; anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter
                            yazi: "Şimdi Yedekle"; birincil: true; simge: 0xF0167; etkin: !p.calisanVar; onTiklandi: p.hepsiniBaslat() }
                }
                Item { width: parent.width; height: 20
                    Text { text: "Yedekleme İşleri"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                    Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: "Yeni İş…"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13
                           MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sihirbaz.yeni("") } } }
                Column { width: parent.width; spacing: 12
                    Repeater { model: p.isler; IsKarti { required property var modelData; is_: modelData } } }
            }
        }
    }

    // ── Yedekleme İşleri ──────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "isler"
        bosluk: 28
        Column {
            width: parent.width; spacing: 14
            Item { width: parent.width; height: 32
                Baslik { text: "Yedekleme İşleri"; anchors.verticalCenter: parent.verticalCenter }
                Dugme { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; yazi: "Yeni İş"; simge: Tema.i.arti; birincil: true; onTiklandi: sihirbaz.yeni("") } }
            BosDurum { visible: p.isler.length === 0; kod: 0xF04E6; baslik: "Henüz yedekleme işi yok"
                       metin: "Hangi klasörlerin nereye, ne sıklıkla yedekleneceğini belirleyen bir iş oluşturun."
                       dugme: "İş Oluştur"; onTiklandi: sihirbaz.yeni("") }
            Repeater { model: p.isler; IsKarti { required property var modelData; is_: modelData } }
        }
    }

    // ── Hesaplar ──────────────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "hesaplar"
        bosluk: 28
        Column {
            width: parent.width; spacing: 14
            Item { width: parent.width; height: 32
                Baslik { text: "Hesaplar"; anchors.verticalCenter: parent.verticalCenter }
                Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                    Dugme { yazi: "İnternet Hesapları…"; onTiklandi: Sistem.calistir(["angora-ayarlar", "hesaplar"]) }
                    Dugme { yazi: "Hesap Ekle"; simge: Tema.i.arti; birincil: true; onTiklandi: hesapEkle.ac("") } } }
            Metin { width: parent.width; font.pixelSize: 12
                    text: "Hesaplar Sistem Ayarları'ndaki İnternet Hesapları ile ortaktır: burada eklediğiniz hesap orada da görünür." }
            BosDurum { visible: p.tumHesaplar.length === 0; kod: Tema.i.bulut; baslik: "Bulut hesabı eklenmedi"
                       metin: "Google Drive, OneDrive, Dropbox ya da kendi sunucunuzu ekleyin. Yedeklemenin yanı sıra bulutu Dosyalar'da bir klasör olarak da açabilirsiniz."
                       dugme: "Hesap Ekle"; onTiklandi: hesapEkle.ac("") }
            Grid {
                id: hgrid
                width: parent.width; columns: width > 640 ? 2 : 1; columnSpacing: 14; rowSpacing: 14
                Repeater {
                    model: p.tumHesaplar
                    Rectangle {
                        id: hk
                        required property var modelData
                        readonly property var k: modelData.kota || {}
                        width: (hgrid.width - hgrid.columnSpacing * (hgrid.columns - 1)) / hgrid.columns
                        height: hc.height + 28; radius: 12; color: Tema.yuzey; border.color: Tema.cizgi
                        Column {
                            id: hc; x: 14; y: 14; width: parent.width - 28; spacing: 12
                            Item { width: parent.width; height: 40
                                HizmetSimgesi { id: hks; logo: hk.modelData.logo; renk: hk.modelData.renk; kod: hk.modelData.simge; harf: hk.modelData.harf; boyut: 40 }
                                Column { anchors.left: hks.right; anchors.leftMargin: 12; anchors.right: hkm.left; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                                    Text { text: hk.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
                                    Text { text: hk.modelData.eposta || hk.modelData.tipAd; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; width: parent.width; elide: Text.ElideRight } }
                                SimgeDugme { id: hkm; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; kod: 0xF01D8
                                    onTiklandi: { var h = hk.modelData; var q = hkm.mapToItem(menu.parent, 0, hkm.height + 4)
                                        menu.goster(q.x - 200, q.y, [
                                            { yazi: "Alan Bilgisini Yenile", simge: 0xF0450, eylem: function () { Hesaplar.kotaAl(h.ad); Hesaplar.yenile() } },
                                            { yazi: "Bu Hesaba Yedekle…", simge: 0xF0167, devre: !h.yedekleme, eylem: function () { sihirbaz.yeni("bulut", h.ad) } },
                                            { ayrac: true },
                                            { yazi: "Hesabı Kaldır…", simge: Tema.i.cop, tehlike: true, eylem: function () {
                                                if (h.kullananlar.length) { iletisim.bilgi("Bu hesap kullanılıyor", "“" + h.kullananlar.join("”, “") + "” bu hesaba yedekliyor. Önce o işleri silin."); return }
                                                iletisim.soru("“" + h.ad + "” kaldırılsın mı?", "Bu bilgisayarın hesaba erişimi kaldırılır. Buluttaki dosyalarınız silinmez.",
                                                              "Kaldır", function () { var hata = Hesaplar.hesapSil(h.ad); if (hata) iletisim.bilgi("Kaldırılamadı", hata) }, { tehlike: true }) } }
                                        ]) } }
                            }
                            // Kota
                            Column { width: parent.width; spacing: 6
                                Cubuk { visible: hk.k.durum === "var"; width: parent.width; oran: hk.k.toplam ? hk.k.kullanilan / hk.k.toplam : 0
                                        renk: hk.k.toplam && hk.k.kullanilan / hk.k.toplam > 0.9 ? Tema.turuncu : Tema.vurgu }
                                Row { spacing: 6
                                    Donen { visible: hk.k.durum === "yukleniyor"; boyut: 13; color: Tema.metin3; anchors.verticalCenter: parent.verticalCenter }
                                    Text { color: hk.k.durum === "hata" ? Tema.kirmizi : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                                           text: hk.k.durum === "var" ? p.boyut(hk.k.kullanilan) + " / " + p.boyut(hk.k.toplam) + " kullanılıyor · " + p.boyut(hk.k.bos) + " boş"
                                               : hk.k.durum === "sinirsiz" ? p.boyut(hk.k.kullanilan) + " kullanılıyor"
                                               : hk.k.durum === "yok" ? "Bu hizmet alan bilgisi vermiyor"
                                               : hk.k.durum === "hata" ? "Bağlanılamadı" : "Alan bilgisi alınıyor…" }
                                    Text { visible: hk.k.durum === "hata"; text: "Yeniden dene"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12
                                           MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Hesaplar.kotaAl(hk.modelData.ad) } } }
                            }
                            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
                            Item { width: parent.width; height: 26
                                Column { anchors.verticalCenter: parent.verticalCenter; width: parent.width - hsag.width - 10
                                    Text { text: "Klasör olarak göster"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                                    Text { width: parent.width; elide: Text.ElideMiddle; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
                                           text: p.baglaniyor[hk.modelData.ad] ? "Bağlanıyor…" : hk.modelData.bagli ? hk.modelData.yol.replace(Dosya.ev(""), "~") : "Dosyalar'da ~/Bulut altında açılır" } }
                                Row { id: hsag; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                                    Dugme { visible: hk.modelData.bagli; yazi: "Aç"; implicitHeight: 26; onTiklandi: Sistem.ac(hk.modelData.yol) }
                                    Anahtar { anchors.verticalCenter: parent.verticalCenter; acik: hk.modelData.dosyalar; etkin: !p.baglaniyor[hk.modelData.ad]
                                        onDegisti: (a) => { var b = Object.assign({}, p.baglaniyor); b[hk.modelData.ad] = true; p.baglaniyor = b
                                                            Hesaplar.ozellikAyarla(hk.modelData.ad, "dosyalar", a) } } }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Geri Yükle ────────────────────────────────────────────
    Item {
        id: geriSayfa
        anchors.fill: parent
        visible: p.sayfa === "geri"
        property string isId: ""
        property string yol: ""
        property var yollar: []             // [{ad, yol}] kırıntı
        property var liste: []
        property bool yukleniyor: false
        property string hata: ""
        property var secili: ({})          // yol → öğe
        property var durum: ({})           // geri yükleme ilerlemesi
        readonly property int seciliSayisi: Object.keys(secili).length
        readonly property var is_: { for (var i = 0; i < p.isler.length; i++) if (p.isler[i].id === isId) return p.isler[i]; return null }
        property string isAnahtar: p.isler.map(function (i) { return i.id + "\u0001" + i.ad }).join("\u0002")
        property var isSecenekleri: []
        onIsAnahtarChanged: isSecenekleri = p.isler.map(function (i) { return { ad: i.ad, deger: i.id } })
        Component.onCompleted: isSecenekleri = p.isler.map(function (i) { return { ad: i.ad, deger: i.id } })
        onIsSecenekleriChanged: seciciGuncelle()
        onIsIdChanged: seciciGuncelle()
        function seciciGuncelle() {
            for (var i = 0; i < isSecenekleri.length; i++) if (isSecenekleri[i].deger === isId) { isSecici.currentIndex = i; return }
            isSecici.currentIndex = -1
        }

        function baslat(id) {
            if (id) isId = id
            if (!is_ && p.isler.length) isId = p.isler[0].id
            yollar = []
            ac("")
        }
        function ac(y) {
            if (!is_) return
            yol = y; secili = ({}); hata = ""; liste = []; yukleniyor = true
            Yedek.gozat(isId, y)
        }
        function iceri(o) {
            yollar = yollar.concat([{ ad: o.gorunen, yol: o.yol }])
            ac(o.yol)
        }
        function kirintiya(i) { yollar = yollar.slice(0, i + 1); ac(i < 0 ? "" : yollar[i].yol) }
        function sec(o) { var s = Object.assign({}, secili); if (s[o.yol]) delete s[o.yol]; else s[o.yol] = o; secili = s }
        function yukle(hedef) {
            var l = Object.keys(secili).map(function (k) { return { yol: secili[k].yol, klasor: secili[k].klasor } })
            var h = Yedek.geriYukle(isId, l, hedef)
            if (h) iletisim.bilgi("Geri yüklenemedi", h)
            else durum = { calisiyor: true, oran: 0, sira: 1, toplam: l.length }
        }
        Connections {
            target: Yedek
            function onGozatSonuc(id, y, l) { if (id === geriSayfa.isId && y === geriSayfa.yol) { geriSayfa.liste = l; geriSayfa.yukleniyor = false } }
            function onGozatHata(id, y, h) { if (id === geriSayfa.isId && y === geriSayfa.yol) { geriSayfa.hata = h; geriSayfa.yukleniyor = false } }
            function onGeriYukleDurumu(d) {
                geriSayfa.durum = d
                if (d.calisiyor) return
                geriSayfa.secili = ({})
                if (d.basari) Sistem.sesCal("tamam")
                if (d.basari) iletisim.soru("Geri yükleme tamamlandı", d.hedef ? "Dosyalar seçtiğiniz klasöre kopyalandı."
                                            : "Dosyalar özgün yerlerine geri yüklendi." + (d.yedek ? " Üzerine yazılan dosyaların eski hâlleri ayrı bir klasörde saklandı." : ""),
                                            d.hedef ? "Klasörü Aç" : "Tamam", function () { if (d.hedef) Sistem.ac(d.hedef) })
                else if (d.ileti !== "İptal edildi.") iletisim.bilgi("Geri yükleme tamamlanamadı", d.ileti)
            }
        }

        BosDurum {
            visible: p.isler.length === 0
            anchors.centerIn: parent; width: parent.width - 56
            kod: 0xF006F; baslik: "Geri yüklenecek yedek yok"; metin: "Bir yedekleme işi oluşturduğunuzda yedeklerinize buradan göz atabilirsiniz."
        }
        Column {
            visible: p.isler.length > 0
            x: 28; y: 24; width: parent.width - 56; height: parent.height - 24 - alt.height
            spacing: 12
            Item { width: parent.width; height: 32
                Baslik { text: "Geri Yükle"; anchors.verticalCenter: parent.verticalCenter }
                Secici { id: isSecici; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: 240
                         secenekler: geriSayfa.isSecenekleri
                         onActivated: (i) => geriSayfa.baslat(geriSayfa.isSecenekleri[i].deger) } }
            // Kırıntı
            Row {
                spacing: 4; width: parent.width; height: 22
                Repeater {
                    model: [{ ad: geriSayfa.is_ ? geriSayfa.is_.ad : "", yol: "" }].concat(geriSayfa.yollar)
                    Row { required property var modelData; required property int index; spacing: 4
                        Simge { visible: index > 0; kod: Tema.i.ileri; boyut: 14; color: Tema.metin3; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: modelData.ad; font.family: Tema.yazi; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter
                               color: index === geriSayfa.yollar.length ? Tema.metin : Tema.vurgu; font.weight: index === geriSayfa.yollar.length ? Font.DemiBold : Font.Normal
                               MouseArea { anchors.fill: parent; enabled: index < geriSayfa.yollar.length; cursorShape: Qt.PointingHandCursor; onClicked: geriSayfa.kirintiya(index - 1) } } }
                }
            }
            Rectangle {
                width: parent.width; height: parent.height - 90; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi; clip: true
                ListView {
                    id: gl
                    anchors.fill: parent; anchors.margins: 1
                    model: geriSayfa.liste
                    boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: C.ScrollBar {}
                    delegate: Rectangle {
                        id: go
                        required property var modelData
                        required property int index
                        readonly property bool secili: !!geriSayfa.secili[modelData.yol]
                        width: gl.width; height: 40
                        color: secili ? Tema.secimSoluk : gom.containsMouse ? Tema.uzerinde : (index % 2 ? (Tema.koyu ? "#06FFFFFF" : "#05000000") : "transparent")
                        Isaret { id: gi; x: 12; anchors.verticalCenter: parent.verticalCenter; secili: go.secili; visible: !go.modelData.eski && geriSayfa.yol !== ".eski" }
                        Simge { id: gs; x: 42; anchors.verticalCenter: parent.verticalCenter; boyut: 20
                                kod: go.modelData.eski || geriSayfa.yol === ".eski" ? 0xF02DA : go.modelData.klasor ? Tema.i.klasor : Tema.i.dosya
                                color: go.modelData.eski || geriSayfa.yol === ".eski" ? Tema.mor : go.modelData.klasor ? Tema.vurgu : Tema.metin2 }
                        Text { anchors.left: gs.right; anchors.leftMargin: 10; anchors.right: gt.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                               text: go.modelData.gorunen; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; elide: Text.ElideMiddle }
                        Text { id: gt; anchors.right: gb.left; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; width: 120; horizontalAlignment: Text.AlignRight
                               text: geriSayfa.yol === ".eski" ? "" : go.modelData.tarih; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
                        Text { id: gb; anchors.right: gok.left; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; width: 70; horizontalAlignment: Text.AlignRight
                               text: go.modelData.boyut >= 0 ? p.boyut(go.modelData.boyut) : ""; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
                        SimgeDugme { id: gok; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.ileri
                                     opacity: go.modelData.klasor ? 1 : 0; etkin: go.modelData.klasor; onTiklandi: geriSayfa.iceri(go.modelData) }
                        MouseArea { id: gom; anchors.fill: parent; anchors.rightMargin: 44; hoverEnabled: true
                            onClicked: (go.modelData.eski || geriSayfa.yol === ".eski") ? geriSayfa.iceri(go.modelData) : geriSayfa.sec(go.modelData)
                            onDoubleClicked: if (go.modelData.klasor) geriSayfa.iceri(go.modelData) }
                        Rectangle { visible: go.modelData.eski; width: parent.width; height: 1; color: Tema.cizgi; anchors.top: parent.top }
                    }
                }
                Column {
                    anchors.centerIn: parent; spacing: 8; width: parent.width - 60
                    visible: geriSayfa.yukleniyor || geriSayfa.hata !== "" || geriSayfa.liste.length === 0
                    Donen { visible: geriSayfa.yukleniyor; anchors.horizontalCenter: parent.horizontalCenter; boyut: 24; color: Tema.metin3 }
                    Metin { width: parent.width; horizontalAlignment: Text.AlignHCenter
                            color: geriSayfa.hata ? Tema.kirmizi : Tema.metin2
                            text: geriSayfa.yukleniyor ? "Yedek okunuyor…" : geriSayfa.hata ? geriSayfa.hata
                                  : geriSayfa.yol === "" ? "Bu işin henüz yedeği yok. İlk yedekleme bittiğinde dosyalarınız burada görünür." : "Bu klasör boş." }
                    Dugme { visible: geriSayfa.hata !== ""; anchors.horizontalCenter: parent.horizontalCenter; yazi: "Yeniden Dene"; onTiklandi: geriSayfa.ac(geriSayfa.yol) }
                }
            }
        }
        // Alt çubuk: seçim ve geri yükleme ilerlemesi
        Rectangle {
            id: alt
            visible: p.isler.length > 0
            anchors.bottom: parent.bottom; width: parent.width; height: 56
            color: Tema.zemin
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Item {
                visible: !geriSayfa.durum.calisiyor
                anchors.fill: parent; anchors.leftMargin: 28; anchors.rightMargin: 28
                Text { anchors.verticalCenter: parent.verticalCenter; font.family: Tema.yazi; font.pixelSize: 12; color: Tema.metin2
                       text: geriSayfa.seciliSayisi ? geriSayfa.seciliSayisi + " öğe seçildi" : geriSayfa.yol === ".eski" ? "Bir tarih seçin; o anda üzerine yazılan ya da silinen dosyaları görürsünüz."
                             : "Geri yüklemek istediğiniz dosya ve klasörleri seçin." }
                Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    Dugme { yazi: "Başka Yere…"; etkin: geriSayfa.seciliSayisi > 0; onTiklandi: { klasorSec.geri = function (y) { geriSayfa.yukle(y) }; klasorSec.open() } }
                    Dugme { yazi: "Geri Yükle"; birincil: true; etkin: geriSayfa.seciliSayisi > 0
                            onTiklandi: iletisim.soru(geriSayfa.seciliSayisi === 1 ? "Seçilen öğe özgün yerine geri yüklensin mi?" : geriSayfa.seciliSayisi + " öğe özgün yerlerine geri yüklensin mi?",
                                                      "Bilgisayarınızdaki aynı adlı dosyalar yedekteki hâlleriyle değiştirilir. Değiştirilen dosyaların bir kopyası saklanır.",
                                                      "Geri Yükle", function () { geriSayfa.yukle("") }) } }
            }
            Item {
                visible: !!geriSayfa.durum.calisiyor
                anchors.fill: parent; anchors.leftMargin: 28; anchors.rightMargin: 28
                Column { anchors.left: parent.left; anchors.right: gi2.left; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                    Text { width: parent.width; elide: Text.ElideMiddle; font.family: Tema.yazi; font.pixelSize: 12; color: Tema.metin
                           text: "Geri yükleniyor" + (geriSayfa.durum.toplam > 1 ? " (" + geriSayfa.durum.sira + "/" + geriSayfa.durum.toplam + ")" : "")
                                 + (geriSayfa.durum.toplamBayt ? " · " + p.boyut(geriSayfa.durum.bayt) + " / " + p.boyut(geriSayfa.durum.toplamBayt) : "")
                                 + (geriSayfa.durum.hiz ? " · " + p.hizYazi(geriSayfa.durum.hiz) : "") + (geriSayfa.durum.dosya ? " · " + geriSayfa.durum.dosya : "") }
                    Cubuk { width: parent.width; oran: geriSayfa.durum.oran || 0; belirsiz: !geriSayfa.durum.toplamBayt } }
                Dugme { id: gi2; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; yazi: "Durdur"; onTiklandi: Yedek.geriYukleIptal() }
            }
        }
    }

    // ── Geçmiş ────────────────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "gecmis"
        bosluk: 28
        Column {
            width: parent.width; spacing: 14
            Item { width: parent.width; height: 32
                Baslik { text: "Geçmiş"; anchors.verticalCenter: parent.verticalCenter }
                Dugme { visible: Yedek.gecmis.length > 0; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; yazi: "Geçmişi Temizle"
                        onTiklandi: iletisim.soru("Geçmiş temizlensin mi?", "Yalnızca bu liste silinir; yedekleriniz etkilenmez.", "Temizle", function () { Yedek.gecmisiTemizle() }) } }
            BosDurum { visible: Yedek.gecmis.length === 0; kod: 0xF02DA; baslik: "Henüz kayıt yok"; metin: "Her yedeklemenin sonucu burada listelenir." }
            Grup {
                visible: Yedek.gecmis.length > 0
                Repeater {
                    model: Yedek.gecmis.slice(0, 150)
                    Satir {
                        required property var modelData
                        required property int index
                        simge: modelData.durum === "basarili" ? 0xF05E0 : modelData.durum === "uyari" ? 0xF0026 : modelData.durum === "iptal" ? 0xF0159 : 0xF0028
                        simgeRenk: modelData.durum === "basarili" ? Tema.yesil : modelData.durum === "uyari" ? Tema.turuncu : modelData.durum === "iptal" ? Tema.gri : Tema.kirmizi
                        baslik: modelData.ad + "  ·  " + modelData.tarihYazi
                        aciklama: modelData.durum === "iptal" ? "İptal edildi" : modelData.durum === "hatali" ? (modelData.ileti || "Başarısız")
                                  : modelData.aktarilan + " dosya · " + p.boyut(modelData.bayt) + (modelData.silinen ? " · " + modelData.silinen + " silindi" : "")
                                    + " · " + p.sureYazi(modelData.sure) + (modelData.durum === "uyari" ? " · " + modelData.ileti : "")
                        cizgi: index < Math.min(Yedek.gecmis.length, 150) - 1
                        ok: !!modelData.gunluk
                        onTiklandi: gunlukSayfasi.goster(modelData.ad + " · " + modelData.tarihYazi, modelData.gunluk)
                    }
                }
            }
        }
    }

    // ── Yeni iş sihirbazı ─────────────────────────────────────
    Tabaka {
        id: sihirbaz
        width: Math.min(600, p.width - 260); height: Math.min(520, p.height - 72)
        property int adim: 0
        property string duzenlenen: ""
        property var kaynaklar: []
        property var oneriler: []
        property string hedefTur: "bulut"
        property string hesap: ""
        property string uzakKlasor: ""
        property string yerelYol: ""
        property var diskler: []
        property string mod: "yedekle"
        property string zamanTur: "gunluk"
        property string saat: "20:00"
        property int gun: 1
        property bool eskiSurum: true
        property bool sifrele: false
        property bool bantAcik: false
        property string bant: "2M"
        property string ad: ""
        property bool adElle: false
        property string hata: ""
        property string parola: ""
        property string parola2: ""
        property string haricMetin: ""
        readonly property var adimlar: ["Kaynak", "Hedef", "Yöntem", "Zaman", "Seçenekler"]
        readonly property bool hedefHazir: hedefTur === "bulut" ? hesap !== "" && uzakKlasor.trim() !== "" : yerelYol !== ""
        readonly property string onerilenAd: {
            if (hedefTur === "yerel") return "Disk yedeği"
            var h = p.hesapBul(hesap)
            return h ? h.tipAd + " yedeği" : "Yedekleme"
        }

        function sifirla() {
            adim = 0; duzenlenen = ""; hata = ""; adElle = false; ad = ""
            oneriler = Yedek.onerilenKaynaklar()
            kaynaklar = Yedek.varsayilanKaynaklar().map(function (k) { return k.yol }).filter(function (y) { return y !== "" })
            hedefTur = "bulut"; hesap = p.hesaplar.length ? p.hesaplar[0].ad : ""; uzakKlasor = "AngoraYedek/" + Yedek.bilgisayarAdi; yerelYol = ""
            mod = "yedekle"; zamanTur = "gunluk"; saat = "20:00"; gun = 1; eskiSurum = true; sifrele = false
            bantAcik = false; bant = "2M"; parola = ""; parola2 = ""; haricMetin = Yedek.varsayilanHaric.join("\n")
        }
        function yeni(tur, hesapAdi) {
            sifirla()
            if (tur) hedefTur = tur
            if (hesapAdi) hesap = hesapAdi
            Yedek.diskleriBul()
            open()
        }
        function duzenle(i) {
            sifirla()
            duzenlenen = i.id; ad = i.ad; adElle = true
            kaynaklar = i.kaynaklar.slice()
            hedefTur = i.hedefTur; hesap = i.hesap || ""; uzakKlasor = i.uzakKlasor || ""; yerelYol = i.yerelYol || ""
            mod = i.mod; zamanTur = i.zaman.tur; saat = i.zaman.saat || "20:00"; gun = i.zaman.gun || 1
            eskiSurum = !!i.eskiSurum; sifrele = !!i.sifrele; bantAcik = !!i.bant; bant = i.bant || "2M"
            haricMetin = (i.haric || []).join("\n")
            open()
        }
        function kaynakDegistir(y) {
            var l = kaynaklar.slice(), n = l.indexOf(y)
            if (n >= 0) l.splice(n, 1); else l.push(y)
            kaynaklar = l
        }
        function adimGecerli() {
            if (adim === 0) return kaynaklar.length > 0
            if (adim === 1) return hedefHazir
            return true
        }
        function ileri() {
            hata = ""
            if (adim === 1 && !duzenlenen && !adElle) ad = onerilenAd
            if (adim < adimlar.length - 1) { adim++; return }
            if (sifrele && !duzenlenen) {
                if (parola.length < 8) { hata = "Parola en az 8 karakter olmalı."; return }
                if (parola !== parola2) { hata = "Parolalar eşleşmiyor."; return }
            }
            var r = Yedek.isKaydet({
                id: duzenlenen, ad: ad.trim() || onerilenAd, kaynaklar: kaynaklar, hedefTur: hedefTur, hesap: hesap, uzakKlasor: uzakKlasor,
                yerelYol: yerelYol, mod: mod, zaman: { tur: zamanTur, saat: saat, gun: gun }, eskiSurum: eskiSurum, sifrele: sifrele,
                parola: sifrele && !duzenlenen ? parola : "", bant: bantAcik ? bant : "",
                haric: haricMetin.split("\n").map(function (s) { return s.trim() }).filter(function (s) { return s !== "" })
            })
            if (r.hata) { hata = r.hata; return }
            parola = ""; parola2 = ""
            var yeniIs = !duzenlenen
            close()
            if (yeniIs) { Yedek.isBaslat(r.id); p.sayfa = "genel" }
        }
        Connections { target: Yedek; function onDisklerGeldi(l) { sihirbaz.diskler = l } }
        onClosed: { parola = ""; parola2 = "" }

        // İçerik her açılışta baştan kurulur: anahtarlar ve seçiciler önceki oturumdan kalmış değer göstermesin
        contentItem: Loader { active: sihirbaz.visible; sourceComponent: sihirbazIcerik }
    }
    Component {
        id: sihirbazIcerik
        Item {
            Connections { target: sihirbaz; function onAdimChanged() { sk.contentY = 0 } }
            // Adım göstergesi
            Row {
                id: sa
                anchors.horizontalCenter: parent.horizontalCenter; y: 20; spacing: 4
                Repeater {
                    model: sihirbaz.adimlar
                    Row { required property var modelData; required property int index; spacing: 5
                        Rectangle { width: 20; height: 20; radius: 10; anchors.verticalCenter: parent.verticalCenter
                                    color: index <= sihirbaz.adim ? Tema.vurgu : "transparent"; border.width: index <= sihirbaz.adim ? 0 : 1.5; border.color: Tema.cizgi
                            Simge { anchors.centerIn: parent; visible: index < sihirbaz.adim; kod: Tema.i.tik; boyut: 13; color: "white" }
                            Text { anchors.centerIn: parent; visible: index >= sihirbaz.adim; text: index + 1; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold
                                   color: index === sihirbaz.adim ? "white" : Tema.metin3 } }
                        Text { text: modelData; anchors.verticalCenter: parent.verticalCenter; font.family: Tema.yazi; font.pixelSize: 12
                               color: index === sihirbaz.adim ? Tema.metin : Tema.metin3; font.weight: index === sihirbaz.adim ? Font.DemiBold : Font.Normal }
                        Rectangle { visible: index < sihirbaz.adimlar.length - 1; width: 10; height: 1; color: Tema.cizgi; anchors.verticalCenter: parent.verticalCenter } }
                }
            }
            Rectangle { y: 56; width: parent.width; height: 1; color: Tema.cizgi }

            Kaydirma {
                id: sk
                y: 57; width: parent.width; height: parent.height - 57 - sAlt.height
                bosluk: 24
                Column {
                    width: parent.width; spacing: 14

                    // 1 — Kaynak
                    Column {
                        visible: sihirbaz.adim === 0; width: parent.width; spacing: 12
                        Baslik { seviye: 2; text: "Neleri yedeklemek istiyorsunuz?" }
                        Grup {
                            Repeater {
                                id: krRep
                                model: sihirbaz.oneriler.concat(sihirbaz.kaynaklar.filter(function (y) { return !sihirbaz.oneriler.some(function (o) { return o.yol === y }) })
                                                                         .map(function (y) { return { ad: y.split("/").pop() || y, yol: y, simge: Tema.i.klasor, elle: true } }))
                                Item {
                                    id: kr
                                    required property var modelData
                                    required property int index
                                    readonly property bool secili: sihirbaz.kaynaklar.indexOf(modelData.yol) >= 0
                                    width: parent.width; height: 44
                                    Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 9; color: krm.containsMouse ? Tema.uzerinde : "transparent" }
                                    Isaret { x: 12; anchors.verticalCenter: parent.verticalCenter; secili: kr.secili }
                                    Simge { x: 44; anchors.verticalCenter: parent.verticalCenter; kod: kr.modelData.simge; boyut: 18; color: Tema.vurgu }
                                    Column { x: 72; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 90
                                        Text { text: kr.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                                        Text { width: parent.width; text: kr.modelData.yol.replace(Dosya.ev(""), "~"); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; elide: Text.ElideMiddle } }
                                    MouseArea { id: krm; anchors.fill: parent; hoverEnabled: true; onClicked: sihirbaz.kaynakDegistir(kr.modelData.yol) }
                                    Rectangle { visible: kr.index < krRep.count - 1; height: 1; color: Tema.cizgi
                                                anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.leftMargin: 44; anchors.right: parent.right; anchors.rightMargin: 12 }
                                }
                            }
                        }
                        Dugme { yazi: "Klasör Ekle…"; simge: Tema.i.arti
                                onTiklandi: { klasorSec.geri = function (y) { if (sihirbaz.kaynaklar.indexOf(y) < 0) sihirbaz.kaynakDegistir(y) }; klasorSec.open() } }
                    }

                    // 2 — Hedef
                    Column {
                        visible: sihirbaz.adim === 1; width: parent.width; spacing: 12
                        Baslik { seviye: 2; text: "Nereye yedeklensin?" }
                        Metin { visible: sihirbaz.duzenlenen !== ""; width: parent.width; font.pixelSize: 12
                                text: "Mevcut bir işin hedefi değiştirilemez. Başka bir yere yedeklemek için yeni bir iş oluşturun." }
                        Grup {
                            baslik: "Bulut"
                            Repeater {
                                model: p.hesaplar
                                Satir {
                                    id: hsat
                                    required property var modelData
                                    readonly property bool secili: sihirbaz.hedefTur === "bulut" && sihirbaz.hesap === modelData.ad
                                    baslik: modelData.ad; aciklama: modelData.tipAd + (modelData.kota && modelData.kota.durum === "var" ? " · " + p.boyut(modelData.kota.bos) + " boş" : "")
                                    uygSimge: modelData.logo
                                    tiklanir: !sihirbaz.duzenlenen
                                    onTiklandi: { sihirbaz.hedefTur = "bulut"; sihirbaz.hesap = modelData.ad }
                                    Isaret { secili: hsat.secili; anchors.verticalCenter: parent.verticalCenter }
                                }
                            }
                            Satir { baslik: "Hesap ekle…"; simge: Tema.i.arti; simgeRenk: Tema.gri; cizgi: false; tiklanir: !sihirbaz.duzenlenen
                                    onTiklandi: { p.hesapEklenince = function (ad) { sihirbaz.hedefTur = "bulut"; sihirbaz.hesap = ad }; hesapEkle.yalnizYedekleme = true; hesapEkle.ac("") } }
                        }
                        Column {
                            visible: sihirbaz.hedefTur === "bulut" && sihirbaz.hesap !== ""; width: parent.width; spacing: 6
                            Text { text: "Buluttaki klasör"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; leftPadding: 4 }
                            Alan { width: parent.width; simge: Tema.i.klasor; enabled: !sihirbaz.duzenlenen; Component.onCompleted: text = sihirbaz.uzakKlasor
                                   onTextEdited: sihirbaz.uzakKlasor = text }
                        }
                        Grup {
                            baslik: "Disk"
                            Repeater {
                                model: sihirbaz.diskler
                                Satir {
                                    id: dsat
                                    required property var modelData
                                    readonly property bool secili: sihirbaz.hedefTur === "yerel" && sihirbaz.yerelYol.indexOf(modelData.yol + "/") === 0
                                    baslik: modelData.ad; aciklama: p.boyut(modelData.bos) + " boş" + (modelData.tasinabilir ? " · harici disk" : "")
                                    simge: modelData.tasinabilir ? Tema.i.usb : Tema.i.disk; simgeRenk: Tema.gri
                                    tiklanir: !sihirbaz.duzenlenen
                                    onTiklandi: { sihirbaz.hedefTur = "yerel"; sihirbaz.yerelYol = modelData.yol + "/AngoraYedek" }
                                    Isaret { secili: dsat.secili; anchors.verticalCenter: parent.verticalCenter }
                                }
                            }
                            Satir { baslik: "Başka bir klasör seç…"; aciklama: sihirbaz.hedefTur === "yerel" && !sihirbaz.diskler.some(function (d) { return sihirbaz.yerelYol.indexOf(d.yol + "/") === 0 }) ? sihirbaz.yerelYol : ""
                                    simge: Tema.i.klasor; simgeRenk: Tema.gri; cizgi: false; tiklanir: !sihirbaz.duzenlenen
                                    onTiklandi: { klasorSec.geri = function (y) { sihirbaz.hedefTur = "yerel"; sihirbaz.yerelYol = y }; klasorSec.open() } }
                        }
                        Metin { visible: sihirbaz.hedefTur === "yerel" && sihirbaz.yerelYol !== ""; width: parent.width; font.pixelSize: 12
                                text: "Yedekler şuraya yazılır: " + sihirbaz.yerelYol }
                    }

                    // 3 — Yöntem
                    Column {
                        visible: sihirbaz.adim === 2; width: parent.width; spacing: 10
                        Baslik { seviye: 2; text: "Nasıl yedeklensin?" }
                        Repeater {
                            model: [["yedekle", 0xF0167, "Yedekle", "Yeni ve değişen dosyalar hedefe kopyalanır. Bilgisayarınızda sildiğiniz dosyalar yedekte kalır. Çoğu kişi için en iyisi."],
                                    ["esitle", 0xF04E1, "Eşitle", "Hedef, kaynağın tıpatıp aynısı olur."],
                                    ["cift", 0xF04E6, "Çift yönlü eşitle", "İki taraftaki değişiklikler birbirine aktarılır; bir bilgisayarla ortak klasör kullanmak için."]]
                            Rectangle {
                                required property var modelData
                                readonly property bool secili: sihirbaz.mod === modelData[0]
                                width: parent.width; height: yc.height + 24; radius: 10
                                color: secili ? Tema.secimSoluk : ym.containsMouse ? Tema.uzerinde : Tema.yuzey
                                border.width: secili ? 2 : 1; border.color: secili ? Tema.vurgu : Tema.cizgi
                                Isaret { x: 14; y: 14; secili: parent.secili }
                                Simge { x: 44; y: 12; kod: modelData[1]; boyut: 22; color: Tema.vurgu }
                                Column { id: yc; x: 78; y: 12; width: parent.width - 92; spacing: 3
                                    Text { text: modelData[2]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                                    Metin { width: parent.width; font.pixelSize: 12; text: modelData[3] } }
                                MouseArea { id: ym; anchors.fill: parent; hoverEnabled: true; onClicked: sihirbaz.mod = modelData[0] }
                            }
                        }
                        Rectangle {
                            visible: sihirbaz.mod !== "yedekle"
                            width: parent.width; height: uy.height + 20; radius: 10
                            color: Tema.saydam(Tema.turuncu, 0.13); border.color: Tema.saydam(Tema.turuncu, 0.45)
                            Simge { x: 12; y: 11; kod: 0xF0026; boyut: 18; color: Tema.turuncu }
                            Metin { id: uy; x: 40; y: 10; width: parent.width - 52; font.pixelSize: 12; color: Tema.metin
                                    text: sihirbaz.mod === "esitle"
                                          ? "Bilgisayarınızda sildiğiniz dosyalar hedeften de silinir. Hedef klasörde başka dosyalar varsa onlar da silinir." + (sihirbaz.eskiSurum ? " Silinenler “Eski Sürümler”de saklanır." : "")
                                          : "Bir tarafta sildiğiniz dosya öbür taraftan da silinir. İlk çalıştırmada iki taraf birleştirilir; hiçbir şey silinmez. Eski sürümler bu yöntemde saklanmaz." }
                        }
                    }

                    // 4 — Zaman
                    Column {
                        visible: sihirbaz.adim === 3; width: parent.width; spacing: 14
                        Baslik { seviye: 2; text: "Ne zaman yedeklensin?" }
                        Sekmeler { secenekler: ["Elle", "Saatlik", "Günlük", "Haftalık"]
                                   secili: ["elle", "saatlik", "gunluk", "haftalik"].indexOf(sihirbaz.zamanTur)
                                   onSecildi: (i) => sihirbaz.zamanTur = ["elle", "saatlik", "gunluk", "haftalik"][i] }
                        Row {
                            visible: sihirbaz.zamanTur === "gunluk" || sihirbaz.zamanTur === "haftalik"; spacing: 10
                            Secici { visible: sihirbaz.zamanTur === "haftalik"; width: 150; secenekler: p.gunAdlari; currentIndex: sihirbaz.gun - 1
                                     onActivated: (i) => sihirbaz.gun = i + 1 }
                            Secici { readonly property var liste: p.saatler.indexOf(sihirbaz.saat) >= 0 ? p.saatler : p.saatler.concat([sihirbaz.saat])
                                     width: 110; secenekler: liste
                                     currentIndex: Math.max(0, liste.indexOf(sihirbaz.saat)); onActivated: (i) => sihirbaz.saat = liste[i] }
                        }
                        Metin { width: parent.width; font.pixelSize: 12
                                text: sihirbaz.zamanTur === "elle" ? "Yalnızca “Şimdi Yedekle”ye bastığınızda yedeklenir."
                                      : sihirbaz.zamanTur === "saatlik" ? "Her saat başı yalnızca değişen dosyalar aktarılır; genellikle birkaç saniye sürer."
                                      : "Bilgisayar o saatte kapalıysa yedekleme bir sonraki açılışta yapılır. Uygulamanın açık olması gerekmez." }
                    }

                    // 5 — Seçenekler
                    Column {
                        visible: sihirbaz.adim === 4; width: parent.width; spacing: 14
                        Baslik { seviye: 2; text: "Son dokunuşlar" }
                        Column { width: parent.width; spacing: 6
                            Text { text: "Ad"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; leftPadding: 4 }
                            Alan { width: parent.width; placeholderText: sihirbaz.onerilenAd; onVisibleChanged: if (visible) text = sihirbaz.ad
                                   onTextEdited: { sihirbaz.ad = text; sihirbaz.adElle = true } } }
                        Grup {
                            Satir { baslik: "Eski sürümleri sakla"; aciklama: sihirbaz.mod === "cift" ? "Çift yönlü eşitlemede kullanılamaz" : "Değişen ve silinen dosyaların önceki hâlleri tarihli olarak saklanır"
                                    simge: 0xF02DA; simgeRenk: Tema.mor
                                    Anahtar { acik: sihirbaz.eskiSurum && sihirbaz.mod !== "cift"; etkin: sihirbaz.mod !== "cift"; onDegisti: (a) => sihirbaz.eskiSurum = a } }
                            Satir { baslik: "Şifrele"; aciklama: sihirbaz.duzenlenen ? "Oluşturulduktan sonra değiştirilemez" : "Dosyalar bilgisayardan çıkmadan şifrelenir; hizmet içeriği göremez"
                                    simge: Tema.i.kilit; simgeRenk: Tema.yesil
                                    Anahtar { acik: sihirbaz.sifrele; etkin: !sihirbaz.duzenlenen; onDegisti: (a) => sihirbaz.sifrele = a } }
                            Satir { baslik: "Bant genişliğini sınırla"; aciklama: "Yedekleme sürerken internetiniz yavaşlamasın"; simge: 0xF04C5; simgeRenk: Tema.turuncu; cizgi: false
                                    Alan { visible: sihirbaz.bantAcik; width: 70; placeholderText: "2M"; Component.onCompleted: text = sihirbaz.bant; onTextEdited: sihirbaz.bant = text }
                                    Anahtar { acik: sihirbaz.bantAcik; anchors.verticalCenter: parent.verticalCenter; onDegisti: (a) => sihirbaz.bantAcik = a } }
                        }
                        Metin { visible: sihirbaz.bantAcik; width: parent.width; font.pixelSize: 11; color: Tema.metin3
                                text: "Saniyedeki en yüksek hız: 500K = 500 KB/sn, 2M = 2 MB/sn." }
                        Column {
                            visible: sihirbaz.sifrele && !sihirbaz.duzenlenen; width: parent.width; spacing: 8
                            Alan { width: parent.width; echoMode: TextInput.Password; placeholderText: "Şifreleme parolası (en az 8 karakter)"; simge: Tema.i.kilit
                                   onTextEdited: sihirbaz.parola = text }
                            Alan { width: parent.width; echoMode: TextInput.Password; placeholderText: "Parolayı yineleyin"; simge: Tema.i.kilit
                                   onTextEdited: sihirbaz.parola2 = text }
                            Rectangle {
                                width: parent.width; height: pu.height + 20; radius: 10
                                color: Tema.saydam(Tema.kirmizi, 0.11); border.color: Tema.saydam(Tema.kirmizi, 0.4)
                                Metin { id: pu; x: 12; y: 10; width: parent.width - 24; font.pixelSize: 12; color: Tema.metin
                                        text: "<b>Bu parola kurtarılamaz.</b> Unutursanız yedeklerinizi hiç kimse — Angora da — açamaz. Parolayı güvenli bir yere not edin." }
                            }
                        }
                        Column { width: parent.width; spacing: 6
                            Text { text: "Hariç tutulanlar"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; leftPadding: 4 }
                            Rectangle {
                                width: parent.width; height: 86; radius: 7
                                color: Tema.koyu ? "#1C1C1E" : "#FFFFFF"
                                border.width: haric.activeFocus ? 3 : 1
                                border.color: haric.activeFocus ? Tema.saydam(Tema.vurgu, 0.55) : (Tema.koyu ? "#48484A" : "#D1D1D6")
                                C.ScrollView { anchors.fill: parent; anchors.margins: 2
                                    C.TextArea { id: haric; color: Tema.metin; font.family: Tema.mono; font.pixelSize: 12; selectionColor: Tema.secim; selectedTextColor: "white"
                                                 wrapMode: TextEdit.NoWrap; background: null; placeholderText: "Her satıra bir desen"; placeholderTextColor: Tema.metin3
                                                 Component.onCompleted: text = sihirbaz.haricMetin; onTextChanged: sihirbaz.haricMetin = text } }
                            }
                            Text { text: "Her satıra bir desen; örn. *.iso ya da Oyunlar/**"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; leftPadding: 4 }
                        }
                    }
                }
            }

            // Alt düğmeler
            Item {
                id: sAlt
                anchors.bottom: parent.bottom; width: parent.width; height: 60 + (sihirbaz.hata ? sh.height + 6 : 0)
                Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
                Text { id: sh; visible: sihirbaz.hata !== ""; x: 20; y: 10; width: parent.width - 40; wrapMode: Text.WordWrap
                       text: sihirbaz.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
                Dugme { x: 20; anchors.bottom: parent.bottom; anchors.bottomMargin: 15; yazi: "Vazgeç"; onTiklandi: sihirbaz.close() }
                Row { anchors.right: parent.right; anchors.rightMargin: 20; anchors.bottom: parent.bottom; anchors.bottomMargin: 15; spacing: 8
                    Dugme { visible: sihirbaz.adim > 0; yazi: "Geri"; onTiklandi: { sihirbaz.hata = ""; sihirbaz.adim-- } }
                    Dugme { yazi: sihirbaz.adim < sihirbaz.adimlar.length - 1 ? "Devam" : sihirbaz.duzenlenen ? "Kaydet" : "Oluştur ve Yedekle"
                            birincil: true; etkin: sihirbaz.adimGecerli(); onTiklandi: sihirbaz.ileri() } }
            }
        }
    }

    // ── Hesap ekleme (Sistem Ayarları ile ortak akış) ─────────
    HesapEkleme {
        id: hesapEkle
        onEklendi: (ad) => {
            var h = p.hesapBul(ad)
            if (p.hesapEklenince && (!h || h.yedekleme)) p.hesapEklenince(ad)
            p.hesapEklenince = null; yalnizYedekleme = false
        }
        onVazgecildi: { p.hesapEklenince = null; yalnizYedekleme = false }
    }

    // ── Günlük görüntüleyici ──────────────────────────────────
    Tabaka {
        id: gunlukSayfasi
        width: Math.min(680, p.width - 240); height: Math.min(460, p.height - 72)
        property string baslik: ""
        function goster(b, yol) { baslik = b; gm.text = Yedek.gunlukOku(yol); open(); gf.contentY = Math.max(0, gm.height - gf.height) }
        closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
        contentItem: Item {
            Text { x: 20; y: 18; width: parent.width - 140; elide: Text.ElideRight; text: gunlukSayfasi.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold }
            Row { anchors.right: parent.right; anchors.rightMargin: 16; y: 12; spacing: 6
                Dugme { yazi: "Kopyala"; simge: Tema.i.kopyala; onTiklandi: Sistem.panoyaYaz(gm.text) }
                Dugme { yazi: "Kapat"; birincil: true; onTiklandi: gunlukSayfasi.close() } }
            Rectangle {
                x: 16; y: 52; width: parent.width - 32; height: parent.height - 68; radius: 8
                color: Tema.koyu ? "#1C1C1E" : "#F7F7F9"; border.color: Tema.cizgi; clip: true
                Flickable {
                    id: gf; anchors.fill: parent; anchors.margins: 10
                    contentWidth: gm.width; contentHeight: gm.height; boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: C.ScrollBar {}
                    C.ScrollBar.horizontal: C.ScrollBar {}
                    TextEdit { id: gm; readOnly: true; selectByMouse: true; color: Tema.metin; font.family: Tema.mono; font.pixelSize: 11
                               selectionColor: Tema.secim; selectedTextColor: "white"; textFormat: TextEdit.PlainText }
                }
            }
        }
    }

    FolderDialog {
        id: klasorSec
        property var geri: null
        title: "Klasör seçin"
        currentFolder: Dosya.url(Dosya.ev(""))
        onAccepted: if (geri) geri(Yedek.yolAl(String(selectedFolder)))
    }

    AcilirMenu { id: menu }
    Iletisim { id: iletisim }
}
