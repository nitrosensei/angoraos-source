import QtQuick

// Erişilebilirlik Kısayolları (macOS Option-Cmd-F5 paneli): en çok gereken seçenekler tek yerde.
// Kurulum ekranı, Kurulum Yardımcısı (ErisimDugmesi) ve masaüstünde Süper+Alt+F5 (kabuk) aynı içeriği gösterir.
// Her anahtar gerçek ayarı değiştirir (Sistem.ayarla); Sesli Anlatım kısayolla aynı yoldan açılır, sesli onay verir.
Column {
    id: m
    property var ceviri: function (s) { return s }        // kurulumda seçilen dil (ceviri.js)
    property bool tumAyarlar: false                        // "Tüm Erişilebilirlik Ayarları…" bağlantısı (masaüstü)
    signal ayarlarIstendi
    function t(s) { return m.ceviri(s) }
    readonly property var a: Sistem.ayarlar
    readonly property bool erisimVar: typeof Erisim !== "undefined" && Erisim !== null
    function ac(anahtar) { return m.a[anahtar] === true }
    function ayarla(anahtar, deger) { Sistem.ayarla(anahtar, deger) }
    width: 340
    spacing: 12

    Text {
        text: m.t("Erişilebilirlik")
        color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(17); font.weight: Font.Bold
        Accessible.role: Accessible.Heading; Accessible.name: text
    }
    Grup {
        baslik: m.t("Görme")
        Satir {
            visible: m.erisimVar && Erisim.ekranOkuyucuVar
            simge: 0xF05CB; simgeRenk: "#0A84FF"
            baslik: m.t("Sesli Anlatım")
            aciklama: m.erisimVar ? Erisim.kisayollar.sesli : ""
            Anahtar { acik: m.ac("sesli_anlatim"); onDegisti: Erisim.degistir("sesli_anlatim") }
        }
        Satir {
            simge: 0xF034B; simgeRenk: "#5E5CE6"
            baslik: m.t("Büyüteç")
            aciklama: m.t("Yakınlaştır / uzaklaştır: Süper + = ve Süper + -")
            Anahtar { acik: m.ac("buyutec"); onDegisti: (x) => m.ayarla("buyutec", x) }
        }
        Satir {
            simge: 0xF027F; simgeRenk: "#30B0C7"
            baslik: m.t("Metin boyutu")
            Sekmeler { secenekler: ["A−", "A", "A+", "A++"]; secili: m.a.yazi_boyutu === undefined ? 1 : m.a.yazi_boyutu
                       ad: m.t("Metin boyutu")
                       onSecildi: (i) => m.ayarla("yazi_boyutu", i) }
        }
        Satir {
            simge: 0xF0197; simgeRenk: "#1C1C1E"
            baslik: m.t("Yüksek karşıtlık")
            Anahtar { acik: m.ac("yuksek_karsitlik"); onDegisti: (x) => m.ayarla("yuksek_karsitlik", x) }
        }
        Satir {
            simge: 0xF0301; simgeRenk: "#8E8E93"
            baslik: m.t("Renkleri ters çevir")
            Anahtar { acik: m.ac("renk_ters"); onDegisti: (x) => m.ayarla("renk_ters", x) }
        }
        Satir {
            simge: 0xF1592; simgeRenk: "#34C759"; cizgi: false
            baslik: m.t("Hareketi azalt")
            Anahtar { acik: m.ac("hareket_azalt"); onDegisti: (x) => m.ayarla("hareket_azalt", x) }
        }
    }
    Grup {
        baslik: m.t("İşitme")
        Satir {
            simge: 0xF0EF7; simgeRenk: "#FF9F0A"
            baslik: m.t("Görsel uyarılar"); aciklama: m.t("Uyarı sesinde ekran yanıp söner")
            Anahtar { acik: m.ac("gorsel_uyari"); onDegisti: (x) => m.ayarla("gorsel_uyari", x) }
        }
        Satir {
            simge: 0xF07C5; simgeRenk: "#FF375F"; cizgi: !canli.visible
            baslik: m.t("Tek kanal ses"); aciklama: m.t("Sol ve sağ kanal birleşir")
            Anahtar { acik: m.ac("mono_ses"); onDegisti: (x) => m.ayarla("mono_ses", x) }
        }
        Satir {
            id: canli
            visible: m.erisimVar && Erisim.canliAltyaziVar
            simge: 0xF0A16; simgeRenk: "#64D2FF"; cizgi: false
            baslik: m.t("Canlı Altyazı")
            Anahtar { acik: m.ac("canli_altyazi"); onDegisti: (x) => m.ayarla("canli_altyazi", x) }
        }
    }
    Grup {
        baslik: m.t("Klavye ve fare")
        Satir {
            simge: 0xF097B; simgeRenk: "#8E8E93"
            baslik: m.t("Yapışkan tuşlar"); aciklama: m.t("Ctrl, Alt, Shift tek tek basılabilir")
            Anahtar { acik: m.ac("yapiskan_tuslar"); onDegisti: (x) => m.ayarla("yapiskan_tuslar", x) }
        }
        Satir {
            simge: 0xF09FA; simgeRenk: "#8E8E93"
            baslik: m.t("Yavaş tuşlar"); aciklama: m.t("Yanlışlıkla basılan tuşlar yok sayılır")
            visible: typeof Erisim !== "undefined" && Erisim.yavasTuslarVar
            Anahtar { acik: m.ac("yavas_tuslar"); onDegisti: (x) => m.ayarla("yavas_tuslar", x) }
        }
        Satir {
            simge: 0xF037F; simgeRenk: "#8E8E93"; cizgi: false
            baslik: m.t("Fare tuşları"); aciklama: m.t("İmleci sayı tuşlarıyla yönetin")
            Anahtar { acik: m.ac("fare_tuslari"); onDegisti: (x) => m.ayarla("fare_tuslari", x) }
        }
    }
    Dugme {
        visible: m.tumAyarlar
        anchors.right: parent.right
        yazi: m.t("Tüm Erişilebilirlik Ayarları…")
        onTiklandi: m.ayarlarIstendi()
    }
}
