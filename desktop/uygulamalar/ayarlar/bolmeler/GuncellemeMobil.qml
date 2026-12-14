import QtQuick
import Angora

// AngoraOS Mobile → Ayarlar → Genel → Yazılım Güncelleme (iPadOS'taki gibi). Masaüstündeki Guncelleme.qml'in mobil
// karşılığı: aynı Ayar yuvaları, aynı dosyalar (durum.json, ilerleme.json); arka uç angora/mobil_guncelleme.py.
// Akış: denetle → "İndir ve Kur" (Wi-Fi'den indirir, imza ve bütünlüğü doğrular) → "Şimdi Yükle" (tablet Angora
// Kurtarma'yla açılır, yükler, yeni sürümle açılır) ya da "Bu Gece Yükle". Ayrıntı: docs/mobil.md §12.
Kaydirma {
    id: k
    property var bilgi: Ayar.guncellemeBilgi()
    property string istek: ""            // "denetle" | "indir" | "kur" | "ayar"
    property bool kurSor: false          // "İndir ve Kur": indirme bitince "Şimdi mi, bu gece mi?" diye sor
    readonly property var d: bilgi.durum || ({})
    readonly property var il: bilgi.ilerleme || ({})
    readonly property var pil: bilgi.pil || ({})
    readonly property int pilSinir: bilgi.pilSinir || 50
    readonly property var g: d.mobil ? d.guncelleme || null : null
    readonly property var ki: d.kimlik || ({})
    readonly property var kurtarma: d.kurtarma || ({})
    readonly property bool calisiyor: il.calisiyor === true
    readonly property bool yenidenBasliyor: calisiyor && il.asama === "kur"
    readonly property bool indiriliyor: (calisiyor && il.asama !== "kur") || istek === "indir"
    readonly property bool denetleniyor: istek === "denetle"
    readonly property bool indirildi: d.indirildi === true
    readonly property bool pilYetmez: pil.yuzde !== undefined && pil.yuzde !== null && pil.yuzde < pilSinir
    // Son işlem başarısız bittiyse (yeni bir denetim ya da işlem başlayınca kalkar)
    readonly property bool hataVar: !calisiyor && istek === "" && il.bitti === true && il.basarili === false
                                    && (il.zaman || 0) >= (d.zaman || 0) && !!il.hata
    readonly property var sk: d.son_kurulum || null
    readonly property bool sonKurulumGoster: !!sk && (Date.now() / 1000 - (sk.zaman || 0)) < 7 * 86400

    function surumAdi(s) { return "AngoraOS Mobile " + (s && s.surum ? s.surum : "") }
    function boyutYazi(b) {
        if (!b) return ""
        if (b < 1e6) return Math.max(1, Math.round(b / 1e3)) + " KB"
        if (b < 1e9) return Math.round(b / 1e6) + " MB"
        return (b / 1e9).toFixed(1).replace(".", ",") + " GB"
    }
    function sureYazi(sn) {
        if (sn === undefined || sn === null) return ""
        if (sn < 60) return "1 dakikadan az kaldı"
        if (sn < 3600) return "yaklaşık " + Math.round(sn / 60) + " dakika kaldı"
        return "yaklaşık " + Math.floor(sn / 3600) + " sa " + Math.round((sn % 3600) / 60) + " dk kaldı"
    }
    function zamanYazi(t) {
        if (!t) return ""
        var z = new Date(t * 1000), bugun = new Date()
        var gun = Math.round((new Date(bugun.getFullYear(), bugun.getMonth(), bugun.getDate()) -
                              new Date(z.getFullYear(), z.getMonth(), z.getDate())) / 86400000)
        var saat = Qt.formatTime(z, "HH:mm")
        if (gun === 0) return "bugün " + saat
        if (gun === 1) return "dün " + saat
        return Qt.formatDate(z, "d MMMM") + " " + saat
    }
    readonly property string hataMetni: ({
        baglanti: "Güncelleme indirilemedi. İnternet bağlantınızı denetleyip yeniden deneyin; indirme kaldığı yerden sürer.",
        disk: "Tablette yeterli boş yer yok. Güncelleme için " + boyutYazi(g ? g.boyut + g.acik_boyut : 0) + " kadar yer gerekiyor; birkaç büyük dosyayı silip yeniden deneyin.",
        imza: "Güncelleme AngoraOS imzasıyla doğrulanamadı, bu yüzden yüklenmedi. Tabletinizde hiçbir şey değişmedi.",
        bozuk: "İndirilen dosya bozuk çıktı ve silindi. Yeniden deneyin.",
        yok: "Bu güncelleme artık yayında değil. Güncellemeleri yeniden denetleyin.",
        pil: "Yüklemek için pil en az %" + pilSinir + " dolu olmalı. Tableti şarja takıp biraz bekleyin.",
        kurtarma: "Bu tablette Angora Kurtarma kurulu değil; sistem güncellemesi yüklenemez.",
        indirilmedi: "Önce güncellemeyi indirin.",
        durduruldu: "İndirme durdu. Yeniden denediğinizde kaldığı yerden sürer.",
        baslatilamadi: "Güncelleme başlatılamadı. Tableti yeniden başlatıp tekrar deneyin."
    })[il.hata] || "Güncelleme tamamlanamadı. Yeniden deneyin."

    function yenile(b) {
        k.bilgi = b
        var a = b.ayarlar || {}
        indirAnahtar.acik = a.indir !== false
        geceAnahtar.acik = a.gece === true
    }
    function denetle() { k.istek = "denetle"; Ayar.guncellemeDenetle() }
    function indir() { k.istek = "indir"; k.kurSor = true; Ayar.guncellemeYukle() }
    function kurSoru() {
        iletisim.soru(surumAdi(k.g) + " yüklensin mi?",
                      "Tablet yeniden başlar ve güncelleme Angora Kurtarma'da yüklenir. Yaklaşık 10 dakika sürer; bu sırada "
                      + "tablet kullanılamaz. Dosyalarınız, ayarlarınız ve uygulamalarınız korunur, önceki sürüm geri dönüş için saklanır."
                      + (k.kurtarma.otomatik ? "" : " Tablet Angora Kurtarma'da açılınca “Güncelleme Yükle”ye dokunup bu güncellemeyi seçin."),
                      "Şimdi Yükle", function () { k.istek = "kur"; Ayar.guncellemeKur() })
    }

    Connections {
        target: Ayar
        function onGuncellemeBilgisi(b) {
            var indirdi = k.istek === "indir"
            k.istek = ""
            k.yenile(b)
            // "İndir ve Kur": indirme bittiyse ve sayfa hâlâ açıksa sor (iPadOS: "Şimdi Yükle / Bu Gece")
            if (indirdi && k.kurSor && b.durum && b.durum.indirildi && k.visible) {
                k.kurSor = false
                if (!k.pilYetmez && k.kurtarma.kurulu) k.kurSoru()
            }
        }
    }
    // İndirme sürerken ilerlemeyi (dosyadan) oku; indirilmiş güncelleme beklerken pili izle (Şimdi Yükle düğmesi)
    Timer { interval: k.indiriliyor || k.yenidenBasliyor ? 1000 : 5000; repeat: true
            running: k.visible && (k.indiriliyor || k.yenidenBasliyor || (k.indirildi && !!k.g))
            onTriggered: k.bilgi = Ayar.guncellemeBilgi() }
    Component.onCompleted: {
        yenile(bilgi)
        // Son denetim 6 saatten eskiyse (ya da hiç yoksa) sayfa açılınca denetle (iPadOS gibi)
        if (bilgi.destek && !calisiyor && (!d.mobil || !d.zaman || Date.now() / 1000 - d.zaman > 6 * 3600)) denetle()
    }

    Column {
        width: parent.width; spacing: 18

        // ── Durum: güncel / denetleniyor / denetlenemedi ──
        Grup {
            visible: !k.g || k.denetleniyor
            Item { width: parent.width; height: ust.height + 40
                Row { id: ust; x: 18; y: 20; spacing: 16; width: parent.width - 36
                    Rectangle { width: 60; height: 60; radius: 15
                        color: k.d.hata && !k.denetleniyor ? Tema.turuncu : Tema.vurgu
                        Simge { anchors.centerIn: parent; kod: Tema.i.guncelle; boyut: 34; color: "white"
                                RotationAnimation on rotation { running: k.denetleniyor; loops: Animation.Infinite; from: 0; to: 360; duration: 1400 } } }
                    Column { anchors.verticalCenter: parent.verticalCenter; spacing: 5; width: parent.width - 76
                        Text { width: parent.width; wrapMode: Text.WordWrap
                               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold
                               text: !k.bilgi.destek ? "Yazılım güncelleme hazır değil"
                                   : k.denetleniyor ? "Güncellemeler denetleniyor…"
                                   : k.d.hata === "baglanti" ? "Güncellemeler denetlenemedi"
                                   : k.d.hata === "imza" ? "Güncelleme doğrulanamadı"
                                   : k.d.mobil && k.d.zaman ? "AngoraOS güncel"
                                   : "Güncellemeleri denetleyin" }
                        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                               text: !k.bilgi.destek ? "Güncelleme bileşeni bu sistemde bulunamadı."
                                   : k.d.hata === "baglanti" && !k.denetleniyor ? "Wi‑Fi'ye bağlı olduğunuzdan emin olun ve yeniden deneyin."
                                   : k.d.hata === "imza" && !k.denetleniyor ? "Sunucudaki bilgi AngoraOS imzasıyla doğrulanamadığı için kullanılmadı. Tabletinizde hiçbir şey değişmedi."
                                   : (k.ki.surum ? k.surumAdi(k.ki) + (k.ki.mark ? " (Mark" + k.ki.mark + ")" : "") : "AngoraOS Mobile")
                                     + (k.d.mobil && k.d.zaman ? " · Son denetim: " + k.zamanYazi(k.d.zaman) : "") }
                    } } }
            Satir { cizgi: false; visible: k.bilgi.destek && !k.denetleniyor && !k.calisiyor
                    Dugme { yazi: "Şimdi Denetle"; onTiklandi: k.denetle() } }
        }

        // ── Güncelleme kartı (iPadOS: logo, ad, boyut, notlar, İndir ve Yükle / Şimdi Yükle) ──
        Grup {
            visible: !!k.g && !k.denetleniyor
            Item { width: parent.width; height: kart.height + 40
                Column { id: kart; x: 18; y: 20; spacing: 14; width: parent.width - 36
                    Row { spacing: 16; width: parent.width
                        UygSimge { boyut: 64; ad: Sistem.kaynakYolu("angora-simge.svg") }
                        Column { anchors.verticalCenter: parent.verticalCenter; spacing: 4; width: parent.width - 80
                            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi
                                   font.pixelSize: 17; font.weight: Font.Bold; text: k.surumAdi(k.g) }
                            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                                   text: (k.g && k.g.mark ? "Mark" + k.g.mark + " · " : "") + "Angora · " + k.boyutYazi(k.g ? k.g.boyut : 0)
                                         + (k.g && k.g.cekirdek ? " · Yeni çekirdek" : "") }
                        } }
                    Text { width: parent.width; visible: !!(k.g && k.g.notlar); wrapMode: Text.WordWrap; lineHeight: 1.15
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; text: k.g ? k.g.notlar || "" : "" }
                    // İlerleme
                    Column { width: parent.width; spacing: 6; visible: k.indiriliyor || k.yenidenBasliyor
                        Rectangle { width: parent.width; height: 6; radius: 3; color: Tema.cizgi
                            Rectangle { height: parent.height; radius: 3; color: Tema.vurgu
                                        width: parent.width * Math.max(0.02, Math.min(1, (k.il.yuzde || 0) / 100))
                                        Behavior on width { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } } } }
                        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                               text: k.yenidenBasliyor ? "Yeniden başlatılıyor…"
                                   : k.il.asama === "dogrula" ? "Güncelleme doğrulanıyor…"
                                   : k.il.toplam ? k.boyutYazi(k.il.alinan) + " / " + k.boyutYazi(k.il.toplam)
                                                   + (k.il.kalan_sn !== undefined && k.il.kalan_sn !== null ? " · " + k.sureYazi(k.il.kalan_sn) : "")
                                   : (k.il.metin || "Hazırlanıyor…") } }
                    // Durum ve engeller (dürüst: neden yüklenemediği yazılır)
                    Text { width: parent.width; wrapMode: Text.WordWrap; font.family: Tema.yazi; font.pixelSize: 13
                           visible: text !== ""
                           color: k.hataVar || (k.indirildi && k.pilYetmez) || !k.kurtarma.kurulu ? Tema.turuncu : Tema.metin2
                           text: k.indiriliyor || k.yenidenBasliyor ? ""
                               : !k.kurtarma.kurulu ? "Bu tablette Angora Kurtarma kurulu değil; sistem güncellemesi yüklenemez."
                               : k.hataVar && !(k.indirildi && k.pilYetmez) ? k.hataMetni
                               : k.indirildi && k.pilYetmez ?"İndirildi. Yüklemek için pil en az %" + k.pilSinir + " dolu olmalı (şu an %" + k.pil.yuzde + "). Tableti şarja takın."
                               : k.indirildi && k.d.gece ? "İndirildi. Bu gece 02.00–05.00 arasında, tablet şarjdayken yüklenecek."
                               : k.indirildi ? "İndirildi ve doğrulandı. Yüklemeye hazır."
                               : k.d.kismi > 0 ? "İndirmenin " + k.boyutYazi(k.d.kismi) + " kadarı hazır; kaldığı yerden sürer."
                               : "" }
                    Row { spacing: 10; visible: !k.indiriliyor && !k.yenidenBasliyor
                        Dugme { visible: !k.indirildi; birincil: true
                                yazi: k.d.kismi > 0 ? "İndirmeye Devam Et" : "İndir ve Kur"; onTiklandi: k.indir() }
                        Dugme { visible: k.indirildi; birincil: true; yazi: "Şimdi Yükle"
                                etkin: !k.pilYetmez && k.kurtarma.kurulu === true && k.istek === ""
                                onTiklandi: k.kurSoru() }
                        Dugme { visible: k.indirildi && k.kurtarma.kurulu === true
                                yazi: k.d.gece ? "Bu Gece Yüklenmesin" : "Bu Gece Yükle"; etkin: k.istek === ""
                                onTiklandi: { k.istek = "ayar"; Ayar.guncellemeGece(!k.d.gece) } } }
                    Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12
                           text: (k.ki.surum ? "Şu anki sürüm: " + k.surumAdi(k.ki) + (k.ki.mark ? " (Mark" + k.ki.mark + ")" : "") + ". " : "")
                                 + "Güncellemeler AngoraOS imzasıyla doğrulanır. Yükleme sırasında tablet yeniden başlar; dosyalarınız ve "
                                 + "ayarlarınız korunur. Yeni sürüm açılamazsa tablet kendiliğinden önceki sürüme döner." }
                } }
        }

        // ── Son yükleme sonucu (Angora Kurtarma yazar) ──
        Grup {
            visible: k.sonKurulumGoster
            Satir { cizgi: false
                    simge: k.sk && k.sk.durum === "basarili" ? Tema.i.tik : 0xF0026
                    simgeRenk: k.sk && k.sk.durum === "basarili" ? Tema.yesil : Tema.turuncu
                    baslik: !k.sk ? "" : k.sk.durum === "basarili" ? "AngoraOS Mobile " + (k.sk.surum || "") + " yüklendi"
                          : k.sk.durum === "geri-alindi" ? "Önceki sürüme dönüldü" : "Son güncelleme yüklenemedi"
                    aciklama: !k.sk ? "" : (k.sk.durum === "basarili" ? "" : (k.sk.ileti || "") + " ")
                              + k.zamanYazi(k.sk.zaman) }
        }

        Grup {
            visible: k.bilgi.destek === true
            baslik: "Otomatik Güncellemeler"
            altyazi: "Yüklemeden önce tablet yeniden başlar. Pil en az %" + k.pilSinir + " dolu değilse yükleme ertelenir."
            Satir { baslik: "Güncellemeleri kendiliğinden indir"; aciklama: "Wi‑Fi'ye bağlı ve şarjdayken"
                    Anahtar { id: indirAnahtar; onDegisti: (a) => { k.istek = "ayar"; Ayar.guncellemeAyarla("indir", a) } } }
            Satir { cizgi: false; baslik: "Gece kendiliğinden yükle"; aciklama: "02.00–05.00 arasında, tablet şarjdayken"
                    Anahtar { id: geceAnahtar; onDegisti: (a) => { k.istek = "ayar"; Ayar.guncellemeAyarla("gece", a) } } }
        }

        // Deneme kanalındaysa söylenir (kararlı kanalda gösterilmez)
        Text { visible: !!k.d.kanal && k.d.kanal !== "kararli"; width: parent.width; horizontalAlignment: Text.AlignHCenter
               color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12; text: "Güncelleme kanalı: " + (k.d.kanal || "") }
    }
}
