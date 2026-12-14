import QtQuick
import Angora

// Yazılım Güncelleme: AngoraOS, sistem (Debian), donanım yazılımı (fwupd/LVFS) ve Mağaza uygulamaları tek yerde.
// Veriler arka uçtan (desktop/bin/angora-guncelleme) gelir: denetim sonucu ve yükleme ilerlemesi dosyadan okunur,
// yükleme systemd'de sürer; bölme kapatılıp açılsa da kaldığı yerden gösterir.
Kaydirma {
    id: k
    property var bilgi: Ayar.guncellemeBilgi()
    property string istek: ""            // "denetle" | "yukle" | "ayar" : bu pencereden başlatılan, sonucu beklenen iş
    readonly property var d: bilgi.durum || ({})
    readonly property var il: bilgi.ilerleme || ({})
    readonly property bool canli: bilgi.canli === true
    readonly property bool yukleniyor: il.calisiyor === true || istek === "yukle"
    readonly property bool denetleniyor: istek === "denetle"
    readonly property var magaza: (d.magaza || []).concat(bilgi.kullaniciMagaza || [])
    readonly property int angoraSayi: d.angora ? d.angora.sayi || 0 : 0
    readonly property int sistemSayi: d.sistem ? d.sistem.sayi || 0 : 0
    readonly property int toplam: angoraSayi + sistemSayi + (d.aygit || []).length + magaza.length
    // Son yükleme bu açılışta bitti ve yeniden başlatma istiyor (ilerleme dosyası /run'da: yeniden başlayınca silinir)
    readonly property bool yenidenGerek: !yukleniyor && (il.yeniden === true || d.yeniden === true)
    // Son denetimden sonra biten yükleme başarısızsa (yeni bir denetim yapılınca uyarı kalkar)
    readonly property bool yuklemeHatasi: !yukleniyor && il.bitti === true && il.basarili === false && (il.zaman || 0) >= (d.zaman || 0)
    // Sürüm akışı (docs/surum-politikasi.md): yeni sürüm, destek sonu. Arka uç: angora/surum_politika.py
    readonly property var sv: d.surum || ({})
    readonly property var hedef: sv.hedef || null
    readonly property var mevcut: sv.mevcut || null
    readonly property bool surumKarti: !canli && bilgi.destek === true && !yukleniyor
                                       && (sv.durum === "yukseltme" || sv.durum === "eol-yakin" || sv.durum === "eol")
    function surumAdi(s) { return s ? "AngoraOS " + s.ad + (s.mark ? " (Mark" + s.mark + ")" : "") : "AngoraOS" }
    function tarihYazi(iso) {
        var p = (iso || "").split("-")
        if (p.length !== 3) return ""
        var aylar = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
        return parseInt(p[2], 10) + " " + aylar[parseInt(p[1], 10) - 1] + " " + p[0]
    }
    readonly property string yukseltmeHataMetni: ({
        pil: "Bilgisayarınızı prize takın ya da pil en az %50 dolu olunca yeniden deneyin. Bilgisayarınızda hiçbir şey değişmedi.",
        disk: "Diskte yeterli boş yer yok. Ayarlar → Depolama'dan yer açıp yeniden deneyin. Bilgisayarınızda hiçbir şey değişmedi.",
        baglanti: "Yeni sürüm indirilemedi. Bilgisayarınızda hiçbir şey değişmedi; internet bağlantınızı denetleyip yeniden deneyin.",
        cozulemedi: "Yeni sürüm bu bilgisayardaki bazı uygulamalarla uyuşmadı. Bilgisayarınızda hiçbir şey değişmedi; bir sonraki düzeltmeden sonra yeniden deneyin.",
        hedef: "Bu yükseltme artık geçerli değil. Güncellemeleri yeniden denetleyin.",
        kaynak: "AngoraOS güncelleme kaydı bu bilgisayarda bulunamadı.",
        yarim: "Yükseltme yarıda kaldı. Bilgisayarı yeniden başlatıp “Şimdi Güncelle” ile bitirin. Sorun sürerse AngoraOS Kurtarma'daki “Zamanda Geri Dön” ile yükseltmeden önceki hâline dönebilirsiniz."
    })[il.hata] || "Yükseltme tamamlanamadı. İnternet bağlantınızı denetleyip yeniden deneyin."

    function yukseltSor() {
        if (!k.hedef) return
        iletisim.soru(k.surumAdi(k.hedef) + " sürümüne yükseltilsin mi?",
                      "Dosyalarınız, ayarlarınız ve uygulamalarınız korunur; yeniden kurmanız gerekmez. "
                      + "Yükseltme sürerken bilgisayarınızı kullanabilirsiniz; bitince yeniden başlatmanız istenir. "
                      + "Bilgisayar prizde değilse pilin en az %50 dolu olması gerekir.",
                      "Yükselt", function () { k.istek = "yukle"; Ayar.guncellemeYukselt(k.hedef.ad) })
    }

    function yenile(b) {
        k.bilgi = b
        denetleAnahtar.acik = !!(b.ayarlar && b.ayarlar.denetle)
        guvenlikAnahtar.acik = !!(b.ayarlar && b.ayarlar.guvenlik)
        otomatikAnahtar.acik = !!(b.ayarlar && b.ayarlar.otomatik)
    }
    function surumYazi(s) { return (s || "").replace(/[-+~].*$/, "") }
    function boyutYazi(b) {
        if (!b) return ""
        if (b < 1048576) return Math.max(1, Math.round(b / 1024)) + " KB"
        if (b < 1073741824) return Math.round(b / 1048576) + " MB"
        return (b / 1073741824).toFixed(1).replace(".", ",") + " GB"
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

    Connections {
        target: Ayar
        function onGuncellemeBilgisi(b) { k.istek = ""; k.yenile(b) }
    }
    // Yükleme sürerken ilerlemeyi oku (dosyadan; parola ya da ağ gerektirmez)
    Timer { interval: 1000; repeat: true; running: k.il.calisiyor === true || k.istek === "yukle"
            onTriggered: { var b = Ayar.guncellemeBilgi(); k.bilgi = b } }
    Component.onCompleted: {
        yenile(bilgi)
        // Son denetim 6 saatten eskiyse bölme açılınca kendiliğinden denetle (macOS gibi)
        if (!canli && bilgi.destek && !yukleniyor && (!d.zaman || Date.now() / 1000 - d.zaman > 6 * 3600)) {
            istek = "denetle"; Ayar.guncellemeDenetle()
        }
    }

    Column {
        width: parent.width; spacing: 18
        Grup {
            Item { width: parent.width; height: ust.height + 40
                Row { id: ust; x: 18; y: 20; spacing: 16; width: parent.width - 36
                    Rectangle { width: 64; height: 64; radius: 16
                        color: k.yuklemeHatasi ? Tema.turuncu : (k.yenidenGerek ? Tema.yesil : Tema.vurgu)
                        Simge { anchors.centerIn: parent; kod: k.yenidenGerek ? Tema.i.tik : Tema.i.guncelle; boyut: 36; color: "white"
                                RotationAnimation on rotation { running: k.denetleniyor || k.yukleniyor; loops: Animation.Infinite; from: 0; to: 360; duration: 1400 } } }
                    Column { anchors.verticalCenter: parent.verticalCenter; spacing: 5; width: parent.width - 80
                        Text { width: parent.width; wrapMode: Text.WordWrap
                               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.Bold
                               text: k.canli ? "Canlı oturumdasınız"
                                   : !k.bilgi.destek ? "Yazılım güncelleme hazır değil"
                                   : k.yukleniyor ? (k.il.metin || (k.istek === "yukle" && !k.il.calisiyor ? "Parolanız bekleniyor…" : "Güncellemeler yükleniyor…"))
                                   : k.denetleniyor ? "Güncellemeler denetleniyor…"
                                   : k.yuklemeHatasi ? (k.il.yukseltme ? "Yükseltme yapılamadı" : "Güncellemeler yüklenemedi")
                                   : k.yenidenGerek ? "Yeniden başlatma gerekiyor"
                                   : k.toplam > 0 ? (k.angoraSayi && k.d.angora.surum ? "AngoraOS " + k.surumYazi(k.d.angora.surum) + " hazır"
                                                     : k.toplam + " güncelleme hazır")
                                   : k.d.hata === "baglanti" ? "Güncellemeler denetlenemedi"
                                   : k.d.hata === "depo" ? "AngoraOS güncelleme sunucusuna ulaşılamadı"
                                   : k.d.zaman ? "AngoraOS güncel"
                                   : "Güncellemeleri denetleyin" }
                        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                               text: k.canli ? "Güncellemeler AngoraOS bu bilgisayara kurulduktan sonra yüklenebilir."
                                   : !k.bilgi.destek ? "Güncelleme bileşeni bu sistemde bulunamadı."
                                   : k.yukleniyor ? "Bu sırada bilgisayarınızı kullanmaya devam edebilirsiniz. Bilgisayar, yükleme bitene kadar kapanmaz."
                                   : k.yuklemeHatasi ? (k.il.yukseltme ? k.yukseltmeHataMetni : "İnternet bağlantınızı denetleyip yeniden deneyin. Sorun sürerse bilgisayarı yeniden başlatıp tekrar deneyin.")
                                   : k.yenidenGerek ? (k.il.yukseltme && k.il.basarili ? "AngoraOS " + k.il.yukseltme + " yüklendi. Bitirmek için bilgisayarınızı yeniden başlatın. Açık belgelerinizi kaydetmeyi unutmayın." : "Güncellemeleri bitirmek için bilgisayarınızı yeniden başlatın. Açık belgelerinizi kaydetmeyi unutmayın.")
                                   : k.toplam > 0 ? (k.d.boyut ? "İndirilecek: " + k.boyutYazi(k.d.boyut) : "Yüklemeye hazır")
                                                    + (k.d.sistem && k.d.sistem.guvenlik ? " · Güvenlik düzeltmeleri içeriyor" : "")
                                   : k.d.hata === "baglanti" ? "İnternete bağlı olduğunuzdan emin olun ve yeniden deneyin."
                                   : k.d.hata === "depo" ? "İnternet bağlantınız çalışıyor; sorun AngoraOS sunucusunda. Sistem güncellemeleri denetlendi, AngoraOS güncellemeleri için daha sonra yeniden deneyin."
                                   : k.d.zaman ? "AngoraOS " + (Sistem.durum.surum || "") + (k.d.kurulu ? " (" + k.surumYazi(k.d.kurulu) + ")" : "")
                                                 + " · Son denetim: " + k.zamanYazi(k.d.zaman)
                                   : "AngoraOS " + (Sistem.durum.surum || "") }
                        // İlerleme çubuğu
                        Rectangle { visible: k.yukleniyor; width: parent.width; height: 6; radius: 3; color: Tema.cizgi
                            Rectangle { height: parent.height; radius: 3; color: Tema.vurgu
                                        width: parent.width * Math.max(0.02, Math.min(1, (k.il.yuzde || 0) / 100))
                                        Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } } } }
                    } } }
            Satir { cizgi: false; visible: !k.canli && k.bilgi.destek && !k.yukleniyor
                    Dugme { visible: k.yenidenGerek; yazi: "Yeniden Başlat"; birincil: true; onTiklandi: Sistem.guc("yeniden") }
                    Dugme { visible: k.toplam > 0; yazi: "Şimdi Güncelle"; birincil: !k.yenidenGerek; etkin: !k.denetleniyor
                            onTiklandi: { k.istek = "yukle"; Ayar.guncellemeYukle() } }
                    Dugme { visible: k.toplam === 0; yazi: "Şimdi Denetle"; etkin: !k.denetleniyor
                            onTiklandi: { k.istek = "denetle"; Ayar.guncellemeDenetle() } } }
        }

        // Yeni sürüm / destek sonu (macOS'taki "macOS … hazır" kartı gibi). Yükseltme isteğe bağlıdır; destek bitince
        // güvenlik düzeltmeleri gelmez, kart bunu açıkça söyler ve tek dokunuşla yükseltir.
        Grup {
            visible: k.surumKarti
            Item { id: surumKart; width: parent.width; height: kart.height + 36
                readonly property bool eol: k.sv.durum === "eol"
                readonly property bool yakin: k.sv.durum === "eol-yakin"
                Row { id: kart; x: 18; y: 18; spacing: 14; width: parent.width - 36
                    Rectangle { width: 44; height: 44; radius: 11
                        color: surumKart.eol ? Tema.kirmizi : (surumKart.yakin ? Tema.turuncu : Tema.vurgu)
                        Simge { anchors.centerIn: parent; boyut: 26; color: "white"
                                kod: surumKart.eol || surumKart.yakin ? 0xF0026 : Tema.i.guncelle } }
                    Column { spacing: 6; width: parent.width - 58
                        Text { width: parent.width; wrapMode: Text.WordWrap
                               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold
                               text: k.sv.durum === "eol" ? "Bu sürüm artık güncelleme almıyor"
                                   : k.sv.durum === "eol-yakin" ? "Bu sürümün desteği bitiyor"
                                   : "Yeni sürüm: " + k.surumAdi(k.hedef) }
                        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                               lineHeight: 1.1
                               text: k.sv.durum === "eol"
                                     ? k.surumAdi(k.mevcut) + " için güvenlik düzeltmeleri " + k.tarihYazi(k.sv.eol_tarihi)
                                       + " tarihinde sona erdi. Bilgisayarınız çalışmaya devam eder, ancak yeni bulunan güvenlik açıkları artık kapatılmaz."
                                       + (k.hedef ? " Ücretsiz yükseltmeyle güvende kalın." : " Güvende kalmak için angora.org.tr adresinden yeni AngoraOS'u indirip kurun.")
                                     : k.sv.durum === "eol-yakin"
                                     ? k.surumAdi(k.mevcut) + " için güncellemeler " + k.tarihYazi(k.sv.eol_tarihi) + " tarihinde sona eriyor"
                                       + (k.sv.kalan_gun > 0 ? " (" + k.sv.kalan_gun + " gün kaldı)" : "") + "."
                                       + (k.hedef ? " O tarihe kadar " + k.surumAdi(k.hedef) + " sürümüne yükseltmeniz önerilir." : "")
                                     : (k.hedef && k.hedef.notlar ? k.hedef.notlar + " " : "")
                                       + (k.sv.eol_tarihi ? "Şu anki sürümünüz " + k.tarihYazi(k.sv.eol_tarihi) + " tarihine kadar güncelleme almaya devam eder."
                                                          : "Şu anki sürümünüz güncelleme almaya devam eder.") }
                        Text { visible: !!k.hedef; width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin3
                               font.family: Tema.yazi; font.pixelSize: 11
                               text: "Dosyalarınız, ayarlarınız ve uygulamalarınız korunur; yeniden kurmanız gerekmez." }
                        Row { visible: !!k.hedef; spacing: 8; topPadding: 4
                            Dugme { yazi: "Yükselt"; birincil: true; etkin: !k.denetleniyor
                                    onTiklandi: k.yukseltSor() }
                        }
                    }
                }
            }
        }

        Grup {
            visible: k.toplam > 0 && !k.yukleniyor && !k.canli
            baslik: "Güncellemeler"
            altyazi: (k.d.aygit || []).length ? "Donanım yazılımı güncellemeleri bilgisayarınızın üreticisinden gelir; bazıları bir sonraki açılışta yüklenir. Bu sırada bilgisayarı kapatmayın." : ""
            Satir { visible: k.angoraSayi > 0; simge: Tema.i.guncelle; simgeRenk: Tema.vurgu
                    baslik: "AngoraOS " + k.surumYazi(k.d.angora ? k.d.angora.surum : "")
                    aciklama: "Yeni özellikler, iyileştirmeler ve düzeltmeler" }
            Satir { visible: k.sistemSayi > 0; simge: Tema.i.kalkan; simgeRenk: Tema.yesil
                    baslik: "Sistem güncellemeleri"
                    aciklama: k.sistemSayi + " güncelleme" + (k.d.sistem && k.d.sistem.guvenlik ? " · " + k.d.sistem.guvenlik + " güvenlik düzeltmesi" : "") }
            Repeater { model: k.d.aygit || []
                Satir { required property var modelData; simge: Tema.i.enerji; simgeRenk: Tema.turuncu
                        baslik: "Donanım yazılımı: " + modelData.ad
                        aciklama: (modelData.eski ? modelData.eski + " → " : "Sürüm ") + modelData.yeni
                                  + (modelData.yeniden ? " · Yeniden başlatma gerekir" : "") } }
            Repeater { model: k.magaza.slice(0, 30)
                Satir { required property var modelData; simge: Tema.i.magaza; simgeRenk: "#FF9F0A"
                        baslik: modelData.ad
                        aciklama: "Mağaza uygulaması" + (modelData.yeni ? " · yeni sürüm " + modelData.yeni : "") } }
        }

        Grup {
            visible: !k.canli && k.bilgi.destek
            baslik: "Otomatik güncellemeler"
            altyazi: "Değiştirmek için yönetici parolası istenir. Donanım yazılımı güncellemeleri her zaman size sorulur."
            Satir { baslik: "Güncellemeleri her gün denetle"; aciklama: "Güncelleme bulununca bildirim gelir"
                    Anahtar { id: denetleAnahtar; onDegisti: (a) => { k.istek = "ayar"; Ayar.guncellemeAyarla("denetle", a) } } }
            Satir { baslik: "Güvenlik düzeltmelerini kendiliğinden yükle"; aciklama: "Önerilir; arka planda, bilgisayar prizdeyken"
                    Anahtar { id: guvenlikAnahtar; onDegisti: (a) => { k.istek = "ayar"; Ayar.guncellemeAyarla("guvenlik", a) } } }
            Satir { cizgi: false; baslik: "Tüm güncellemeleri kendiliğinden yükle"; aciklama: "Prizdeyken ve mobil veri kullanmıyorken; yeniden başlatma size sorulur"
                    Anahtar { id: otomatikAnahtar; onDegisti: (a) => { k.istek = "ayar"; Ayar.guncellemeAyarla("otomatik", a) } } }
        }
    }
}
