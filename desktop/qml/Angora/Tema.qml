pragma Singleton
import QtQuick

// Angora görsel dili: renkler, yazı tipleri, simge yazı tipi. Sistem.ayarlar değişince her yer güncellenir.
QtObject {
    readonly property var ayar: typeof Sistem !== "undefined" ? Sistem.ayarlar : ({})
    readonly property bool koyu: ayar.koyu !== false
    // Ayarlar → Pil/Güç → Hafif kip (angora/hafif.py): düşük donanımda buzlu cam, gölge katmanları ve uzun hareketler
    // kapalı, panel penceresi kapanınca grafik belleğini bırakır. Hareketi azalt ve Saydamlığı azalt'ı da kapsar.
    readonly property bool hafif: ayar.hafif_kip === true
    // Ayarlar → Görünüm → Simge görünümü: 0 Otomatik (temayı izler), 1 Açık, 2 Koyu.
    readonly property bool simgeKoyu: ayar.simge_gorunumu === 2 || (ayar.simge_gorunumu !== 1 && koyu)
    // image://simge adresi. Koyu sürüm adresin içindedir: tema değişince bağlı her Image kendiliğinden yenilenir;
    // öbür uygulamaların simgesi değişmez ama plakası koyulaşır. Plakasız istenen üçüncü taraf simgenin adresi aynı kalır.
    function simgeAdresi(ad, plaka) {
        if (!ad) return ""
        var ek = []
        var plakali = plaka && ad.charAt(0) !== "/"
        if (plakali) ek.push("plaka")
        if (simgeKoyu && (plakali || /(^|\|)angora-|^application-x-executable/.test(ad))) ek.push("koyu")
        return "image://simge/" + ad + (ek.length ? "?" + ek.join("&") : "")
    }
    // Erişilebilirlik → Hareketi azalt: kayma/ölçek animasyonları kısalır (yalnız saydamlık geçişi kalır)
    readonly property bool azHareket: ayar.hareket_azalt === true || hafif
    // Kabuk: KWin gerçek bulanıklığı çalışıyorsa (Angora.Bulanik) paneller daha saydam çizilir; uygulamalarda false
    property bool bulanik: false
    function sure(ms) { return azHareket ? Math.min(ms, 90) : ms }
    // Erişilebilirlik → Ekran: yüksek karşıtlık (daha belirgin yazı ve çizgiler), saydamlığı azalt (opak paneller),
    // odak vurgusu (Tab ile gelinen denetimin kalın çerçevesi her zaman görünür), metin boyutu (yz: ortak bileşenler)
    readonly property bool yuksekKarsitlik: ayar.yuksek_karsitlik === true
    readonly property bool saydamlikAzalt: ayar.saydamlik_azalt === true || yuksekKarsitlik || hafif
    readonly property bool odakVurgu: ayar.odak_vurgu === true
    readonly property real olcek: [0.9, 1.0, 1.15, 1.3][ayar.yazi_boyutu >= 0 && ayar.yazi_boyutu < 4 ? ayar.yazi_boyutu : 1]
    function yz(n) { return Math.round(n * olcek) }
    readonly property color vurgu: ayar.vurgu || "#0A84FF"
    function saydam(r, a) { return Qt.rgba(r.r, r.g, r.b, a) }

    readonly property color zemin: koyu ? "#1E1E20" : "#F5F5F7"
    readonly property color yuzey: koyu ? "#2B2B2E" : "#FFFFFF"
    readonly property color yuzey2: koyu ? "#333336" : "#F0F0F2"
    readonly property color kenarCubugu: koyu ? "#262628" : "#E8E8EB"
    readonly property color cizgi: yuksekKarsitlik ? (koyu ? "#9A9AA2" : "#5E5E66") : koyu ? "#3A3A3D" : "#DCDCE0"
    readonly property color metin: yuksekKarsitlik ? (koyu ? "#FFFFFF" : "#000000") : koyu ? "#F5F5F7" : "#1D1D1F"
    readonly property color metin2: yuksekKarsitlik ? (koyu ? "#E2E2E8" : "#26262A") : koyu ? "#A1A1A6" : "#6E6E73"
    readonly property color metin3: yuksekKarsitlik ? (koyu ? "#C4C4CC" : "#45454C") : koyu ? "#6E6E73" : "#AEAEB2"
    readonly property color kenar: yuksekKarsitlik ? (koyu ? "#C8C8D0" : "#3A3A40") : koyu ? "#4A4A4E" : "#D1D1D6"   // düğme/alan çerçevesi
    readonly property color dugme: koyu ? "#3E3E41" : "#FFFFFF"
    readonly property color uzerinde: koyu ? "#14FFFFFF" : "#0F000000"
    readonly property color secim: saydam(vurgu, koyu ? 0.85 : 0.9)
    readonly property color secimSoluk: saydam(vurgu, 0.22)
    readonly property color kirmizi: "#FF453A"
    readonly property color yesil: "#30D158"
    readonly property color sari: "#FFD60A"
    readonly property color turuncu: "#FF9F0A"
    readonly property color mor: "#BF5AF2"
    readonly property color gri: "#8E8E93"

    readonly property string yazi: "Inter"
    readonly property string mono: "JetBrains Mono"
    readonly property string mdi: _mdi.status === FontLoader.Ready ? _mdi.name : "Material Design Icons"   // önizlemede uygulama yazı tipi
    property FontLoader _mdi: FontLoader { source: typeof Sistem !== "undefined" && Sistem.kaynak ? Sistem.kaynak("fonts/materialdesignicons-webfont.ttf") : "file:///usr/share/angora/fonts/materialdesignicons-webfont.ttf" }
    function ikon(kod) { return String.fromCodePoint(kod) }
    function boyutYazi(b) {
        var b2 = b, birimler = ["bayt", "KB", "MB", "GB", "TB"], i = 0
        while (b2 >= 1000 && i < 4) { b2 /= 1000; i++ }
        return (i === 0 ? b2.toFixed(0) : b2.toFixed(1).replace(".", ",")) + " " + birimler[i]
    }

    // Sık kullanılan MDI 7 kodları
    readonly property var i: ({
        ara: 0xF0349, ayar: 0xF0493, wifi: 0xF05A9, wifiYok: 0xF05AA, wifi1: 0xF091F, wifi2: 0xF0922, wifi3: 0xF0925,
        bt: 0xF00AF, btBagli: 0xF00B1, ses: 0xF057E, sesAz: 0xF057F, sesYok: 0xF075F, parlak: 0xF00E0,
        pil: 0xF0079, pilSarj: 0xF0084, ay: 0xF0594, gunes: 0xF05A8, kilit: 0xF033E, guc: 0xF0425,
        yenidenBaslat: 0xF0709, uyku: 0xF04B2, kapat: 0xF0156, arti: 0xF0415, eksi: 0xF0374, ileri: 0xF0142,
        geri: 0xF0141, yukari: 0xF0143, asagi: 0xF0140, klasor: 0xF024B, dosya: 0xF0214, cop: 0xF0A7A,
        izgara: 0xF0570, liste: 0xF0279, ev: 0xF02DC, indir: 0xF01DA, belge: 0xF0219, resim: 0xF021F,
        muzik: 0xF075A, video: 0xF0567, masaustu: 0xF0379, disk: 0xF02CA, usb: 0xF0553, cikar: 0xF01EA,
        ag: 0xF0317, ethernet: 0xF0200, kullanici: 0xF0004, klavye: 0xF030C, saat: 0xF0954, ekran: 0xF0379,
        boya: 0xF03D8, bildirim: 0xF009A, rahatsizEtme: 0xF009B, gizlilik: 0xF0483, guncelle: 0xF06B0,
        bilgi: 0xF02FC, dil: 0xF05CA, erisim: 0xF02E6, fare: 0xF037D, yazici: 0xF042A, mikrofon: 0xF036C,
        mikrofonYok: 0xF036D, dock: 0xF0E54, uygulama: 0xF003B, magaza: 0xF0110, tik: 0xF012C, yildiz: 0xF04CE,
        paylas: 0xF0497, kalp: 0xF02D1, telefon: 0xF011C, kulaklik: 0xF02CB, saatKol: 0xF0897, tablet: 0xF04F6,
        hoparlor: 0xF04C3, kopyala: 0xF018F, kes: 0xF0190, yapistir: 0xF0192, duzenle: 0xF03EB, terminal: 0xF018D,
        zip: 0xF05C4, gozat: 0xF0208, gizle: 0xF0209, sirala: 0xF04BA, bulut: 0xF015F, takvim: 0xF00ED,
        hesap: 0xF00EC, enerji: 0xF140B, kalkan: 0xF0565, ucak: 0xF001D, yansit: 0xF0C85, fareKablosuz: 0xF0F3D,
        klavyeKablosuz: 0xF0F3E, oyun: 0xF0297, pencere: 0xF05AF, pilYok: 0xF0091, odak: 0xF0F32, ekranGoruntusu: 0xF0100,
        parmakIzi: 0xF0237, parmakIziYok: 0xF0EB1, dokunmatik: 0xF07F8, buyukHarf: 0xF0632
    })
}
