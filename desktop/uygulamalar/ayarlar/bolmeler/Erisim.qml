import QtQuick
import Angora

// Ayarlar → Erişilebilirlik (macOS düzeni): Görme · İşitme · Hareket · Genel.
// Her seçenek gerçekten uygulanır: angora/erisim.py (KWin, PipeWire, Orca, mpv) ve Tema.qml (karşıtlık, metin boyutu).
// Donanıma bağlı olanlar (ses çıkışı, mikrofon, Canlı Altyazı modeli, renk filtresi efekti) yoksa görünmez.
Kaydirma {
    id: k
    readonly property var a: Sistem.ayarlar
    readonly property bool erisimVar: typeof ErisimHizmeti !== "undefined" && ErisimHizmeti !== null
    function ac(anahtar, vars) { return a[anahtar] === undefined ? !!vars : a[anahtar] === true }
    function sayi(anahtar, vars) { return a[anahtar] === undefined ? vars : Number(a[anahtar]) }
    component Bolum: Text {
        topPadding: 6
        color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(20); font.weight: Font.Bold
        Accessible.role: Accessible.Heading; Accessible.name: text
    }
    component Kisayol: Text {
        color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
        Accessible.role: Accessible.StaticText; Accessible.name: text
    }

    Column {
        width: parent.width; spacing: 18

        // ═══════════════ GÖRME ═══════════════
        Bolum { text: "Görme" }
        Grup {
            baslik: "Sesli Anlatım"
            visible: k.erisimVar && ErisimHizmeti.ekranOkuyucuVar
            altyazi: "Sesli Anlatım ekrandaki düğmeleri, menüleri ve yazıları sesli okur; Tab ile öğeler arasında gezinin, Boşluk ya da Enter ile seçin. Her yerden açıp kapatmak için " + (k.erisimVar ? ErisimHizmeti.kisayollar.sesli + " ya da " + ErisimHizmeti.kisayollar.sesli2 : "") + "."
            Satir { simge: 0xF05CB; simgeRenk: "#0A84FF"; baslik: "Sesli Anlatım"; aciklama: "Ekrandakileri sesli okur"
                    Anahtar { acik: k.ac("sesli_anlatim"); onDegisti: ErisimHizmeti.degistir("sesli_anlatim") } }
            Satir { baslik: "Konuşma hızı"
                    Kaydirici { width: 220; solSimge: 0xF04C3; deger: k.sayi("sesli_hiz", 50) / 100
                                onBirakildi: (d) => { Sistem.ayarla("sesli_hiz", Math.round(d * 100)); ErisimHizmeti.soyle("Konuşma hızı") } } }
            Satir { baslik: "Yazarken seslendir"; aciklama: "Sesli Anlatım açıkken yazdıklarınız okunur"
                    Secici { width: 200; secenekler: ["Kapalı", "Harfler", "Sözcükler", "Harfler ve sözcükler"]
                             currentIndex: k.sayi("yazarken_konus", 1)
                             onActivated: (i) => Sistem.ayarla("yazarken_konus", i) } }
            Satir { baslik: "Sesi dinleyin"; cizgi: false
                    Dugme { yazi: "Örnek dinle"; simge: 0xF057E
                            onTiklandi: ErisimHizmeti.soyle("Merhaba. Ben AngoraOS Sesli Anlatım. Bu hızda konuşuyorum.") } }
        }
        Grup {
            baslik: "Sesli İçerik"
            visible: k.erisimVar
            Satir { simge: 0xF0B78; simgeRenk: "#5E5CE6"; baslik: "Seçili metni oku"
                    aciklama: "Herhangi bir uygulamada metni seçip " + (k.erisimVar ? ErisimHizmeti.kisayollar.oku : "") + " tuşlarına basın"
                    Anahtar { acik: k.ac("secili_oku", true); onDegisti: (x) => Sistem.ayarla("secili_oku", x) } }
            Satir { baslik: "Seçili metni şimdi oku"; cizgi: false
                    Dugme { yazi: "Oku"; etkin: k.ac("secili_oku", true); onTiklandi: ErisimHizmeti.oku() } }
        }
        Grup {
            baslik: "Büyüteç"
            altyazi: "Açıkken de istediğiniz an " + (k.erisimVar ? ErisimHizmeti.kisayollar.yakin : "Süper + = / Süper + -") + " ile yakınlaştırıp uzaklaştırabilir, Süper + 0 ile normale dönebilirsiniz."
            Satir { simge: 0xF034B; simgeRenk: "#5E5CE6"; baslik: "Büyüteç"; aciklama: "Ekranı büyütür, imleci izler"
                    Anahtar { acik: k.ac("buyutec"); onDegisti: (x) => Sistem.ayarla("buyutec", x) } }
            Satir { baslik: "Büyütme"
                    Kaydirici { width: 220; solSimge: 0xF06ED
                                // 1,5× – 6×
                                deger: (k.sayi("buyutec_duzey", 2) - 1.5) / 4.5
                                onBirakildi: (d) => Sistem.ayarla("buyutec_duzey", Math.round((1.5 + d * 4.5) * 4) / 4) }
                    Text { text: String(Math.round(k.sayi("buyutec_duzey", 2) * 100) / 100).replace(".", ",") + "×"; color: Tema.metin2
                           font.family: Tema.yazi; font.pixelSize: Tema.yz(12); anchors.verticalCenter: parent.verticalCenter } }
            Satir { baslik: "Büyütülen alan"; cizgi: false
                    Secici { width: 220; secenekler: ["İmleçle birlikte kayar", "İmleç ortada kalır", "İmleç kenara gelince kayar"]
                             currentIndex: k.sayi("buyutec_izle", 0)
                             onActivated: (i) => Sistem.ayarla("buyutec_izle", i) } }
        }
        Grup {
            baslik: "Ekran"
            Satir { simge: 0xF027F; simgeRenk: "#30B0C7"; baslik: "Metin boyutu"; aciklama: "Angora uygulamaları ve diğer uygulamalar"
                    Secici { width: 160; secenekler: ["Küçük", "Varsayılan", "Büyük", "Çok büyük"]; currentIndex: k.sayi("yazi_boyutu", 1)
                             onActivated: (i) => Sistem.ayarla("yazi_boyutu", i) } }
            Satir { simge: 0xF0197; simgeRenk: "#1C1C1E"; baslik: "Yüksek karşıtlık"; aciklama: "Yazılar ve çizgiler daha belirgin, paneller opak"
                    Anahtar { acik: k.ac("yuksek_karsitlik"); onDegisti: (x) => Sistem.ayarla("yuksek_karsitlik", x) } }
            Satir { simge: 0xF1853; simgeRenk: "#8E8E93"; baslik: "Saydamlığı azalt"; aciklama: "Menüler ve paneller buzlu cam yerine düz renk"
                    Anahtar { acik: k.ac("saydamlik_azalt"); onDegisti: (x) => Sistem.ayarla("saydamlik_azalt", x) } }
            Satir { simge: 0xF0301; simgeRenk: "#636366"; baslik: "Renkleri ters çevir"
                    Anahtar { acik: k.ac("renk_ters"); onDegisti: (x) => Sistem.ayarla("renk_ters", x) } }
            Satir { simge: 0xF03D8; simgeRenk: "#FF9F0A"; baslik: "Renk filtresi"; aciklama: "Renk körlüğünde renkler ayırt edilebilir olur"
                    visible: k.erisimVar && ErisimHizmeti.renkFiltresiVar
                    Secici { width: 200; secenekler: ["Kapalı", "Kırmızı körlüğü", "Yeşil körlüğü", "Mavi körlüğü", "Gri tonlama"]
                             currentIndex: k.sayi("renk_filtresi", 0)
                             onActivated: (i) => Sistem.ayarla("renk_filtresi", i) } }
            Satir { baslik: "Filtre gücü"
                    visible: k.erisimVar && ErisimHizmeti.renkFiltresiVar && k.sayi("renk_filtresi", 0) >= 1 && k.sayi("renk_filtresi", 0) <= 3
                    Kaydirici { width: 200; deger: k.sayi("renk_yogunluk", 1); onBirakildi: (d) => Sistem.ayarla("renk_yogunluk", Math.max(0.1, d)) } }
            Satir { simge: 0xF0F32; simgeRenk: "#0A84FF"; baslik: "Odak vurgusu"; aciklama: "Klavyeyle seçili öğenin çevresi kalın çerçeveyle gösterilir"; cizgi: false
                    Anahtar { acik: k.ac("odak_vurgu"); onDegisti: (x) => Sistem.ayarla("odak_vurgu", x) } }
        }
        Grup {
            baslik: "İmleç"
            Satir { simge: 0xF01C0; simgeRenk: "#8E8E93"; baslik: "İmleç boyutu"
                    Kaydirici { width: 200; deger: ((a.imlec || 24) - 24) / 40; onBirakildi: (d) => Sistem.ayarla("imlec", Math.round(24 + d * 40)) } }
            Satir { baslik: "İmleç rengi"; cizgi: false
                    visible: k.erisimVar && ErisimHizmeti.beyazImlecVar
                    Sekmeler { secenekler: ["Siyah", "Beyaz"]; secili: k.sayi("imlec_renk", 0)
                               onSecildi: (i) => Sistem.ayarla("imlec_renk", i) } }
        }
        Grup {
            baslik: "Hareket"
            Satir { simge: 0xF1592; simgeRenk: "#34C759"; baslik: "Hareketi azalt"; aciklama: "Animasyonları ve büyütmeyi sadeleştirir"; cizgi: false
                    Anahtar { acik: k.ac("hareket_azalt"); onDegisti: (x) => { Sistem.ayarla("hareket_azalt", x); if (x) Sistem.ayarla("buyutme", false) } } }
        }

        // ═══════════════ İŞİTME ═══════════════
        Bolum { text: "İşitme" }
        Grup {
            baslik: "Görsel Uyarılar"
            Satir { simge: 0xF0EF7; simgeRenk: "#FF9F0A"; baslik: "Uyarıda ekranı yanıp söndür"
                    aciklama: "Uyarı, bildirim ve gelen arama sesinde ekran kısa süre parlar"
                    Anahtar { acik: k.ac("gorsel_uyari"); onDegisti: (x) => Sistem.ayarla("gorsel_uyari", x) } }
            Satir { simge: 0xF0E54; simgeRenk: "#0A84FF"; baslik: "Bildirimde Dock simgesi zıplasın"
                    aciklama: "Bildirim gönderen uygulamanın simgesi Dock'ta zıplar"
                    Anahtar { acik: k.ac("bildirim_ziplat"); onDegisti: (x) => Sistem.ayarla("bildirim_ziplat", x) } }
            Satir { baslik: "Görsel uyarıyı deneyin"; cizgi: false
                    Dugme { yazi: "Dene"; etkin: k.ac("gorsel_uyari"); onTiklandi: Sistem.sesCal("uyari") } }
        }
        Grup {
            baslik: "Ses"
            visible: Sistem.durum.sesVar === true
            Satir { simge: 0xF07C5; simgeRenk: "#FF375F"; baslik: "Tek kanal ses (mono)"
                    aciklama: "Sol ve sağ kanal birleşir; tek kulaklıkta her şey duyulur"
                    Anahtar { acik: k.ac("mono_ses"); onDegisti: (x) => Sistem.ayarla("mono_ses", x) } }
            Satir { baslik: "Sol / sağ denge"; cizgi: false
                    Text { text: "Sol"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); anchors.verticalCenter: parent.verticalCenter }
                    Kaydirici { width: 200; ad: "Sol sağ denge"; deger: (k.sayi("ses_denge", 0) + 1) / 2
                                onBirakildi: (d) => Sistem.ayarla("ses_denge", Math.abs(d - 0.5) < 0.04 ? 0 : Math.round((d * 2 - 1) * 100) / 100) }
                    Text { text: "Sağ"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); anchors.verticalCenter: parent.verticalCenter } }
        }
        Grup {
            id: altyaziGrup
            baslik: "Altyazılar"
            altyazi: "Video oynatıcıdaki altyazılar bu biçimde gösterilir."
            readonly property var renkler: ["#FFFFFF", "#FFE34D", "#7CF2FF", "#9CFF8A"]
            Satir { baslik: "Yazı boyutu"
                    Secici { width: 180; secenekler: ["Küçük", "Orta", "Büyük", "Çok büyük"]; currentIndex: k.sayi("altyazi_boyut", 1)
                             onActivated: (i) => Sistem.ayarla("altyazi_boyut", i) } }
            Satir { baslik: "Yazı rengi"
                    Secici { width: 180; secenekler: k.erisimVar ? ErisimHizmeti.altyaziRenkleri : ["Beyaz"]; currentIndex: k.sayi("altyazi_renk", 0)
                             onActivated: (i) => Sistem.ayarla("altyazi_renk", i) } }
            Satir { baslik: "Arka plan"
                    Secici { width: 180; secenekler: ["Yok (gölgeli)", "Yarı saydam", "Siyah"]; currentIndex: k.sayi("altyazi_zemin", 1)
                             onActivated: (i) => Sistem.ayarla("altyazi_zemin", i) } }
            Item {
                width: parent.width; height: 92
                Accessible.ignored: true
                Rectangle {
                    anchors.fill: parent; anchors.margins: 10; radius: 8; clip: true
                    gradient: Gradient { GradientStop { position: 0; color: "#3A4A5C" } GradientStop { position: 1; color: "#7A8B6A" } }
                    Rectangle {
                        anchors.centerIn: ornek; width: ornek.implicitWidth + 16; height: ornek.implicitHeight + 6; radius: 3
                        visible: k.sayi("altyazi_zemin", 1) > 0
                        color: k.sayi("altyazi_zemin", 1) === 2 ? "black" : "#B3000000"
                    }
                    Text {
                        id: ornek
                        anchors.centerIn: parent
                        text: "Altyazı böyle görünecek"
                        color: altyaziGrup.renkler[k.sayi("altyazi_renk", 0) % 4]
                        font.family: Tema.yazi; font.weight: Font.Bold
                        font.pixelSize: [13, 16, 20, 25][k.sayi("altyazi_boyut", 1) % 4]
                        style: k.sayi("altyazi_zemin", 1) === 0 ? Text.Outline : Text.Normal; styleColor: "black"
                    }
                }
            }
        }
        Grup {
            baslik: "Canlı Altyazı"
            visible: k.erisimVar && ErisimHizmeti.canliAltyaziVar
            altyazi: "Konuşmalar ekranın altında yazıya dökülür. Tamamen bu bilgisayarda çalışır; ses hiçbir yere gönderilmez."
            Satir { simge: 0xF0A16; simgeRenk: "#64D2FF"; baslik: "Canlı Altyazı"
                    Anahtar { acik: k.ac("canli_altyazi"); onDegisti: (x) => Sistem.ayarla("canli_altyazi", x) } }
            Satir { baslik: "Dinlenecek ses"; cizgi: false
                    visible: Sistem.durum.mikrofonVar === true
                    Secici { width: 200; secenekler: ["Bilgisayarın sesi", "Mikrofon"]
                             currentIndex: (a.canli_altyazi_kaynak || "sistem") === "mikrofon" ? 1 : 0
                             onActivated: (i) => Sistem.ayarla("canli_altyazi_kaynak", i === 1 ? "mikrofon" : "sistem") } }
        }

        // ═══════════════ HAREKET VE KLAVYE ═══════════════
        Bolum { text: "Klavye ve Fare" }
        Grup {
            baslik: "Klavye"
            Satir { simge: 0xF097B; simgeRenk: "#8E8E93"; baslik: "Yapışkan tuşlar"
                    aciklama: "Ctrl, Alt, Shift ve Süper'e sırayla basarak kısayol yapın"
                    Anahtar { acik: k.ac("yapiskan_tuslar"); onDegisti: (x) => Sistem.ayarla("yapiskan_tuslar", x) } }
            Satir { simge: 0xF09FA; simgeRenk: "#8E8E93"; baslik: "Yavaş tuşlar"; visible: ErisimHizmeti.yavasTuslarVar
                    aciklama: "Tuş ancak yarım saniye basılı tutulunca yazılır"
                    Anahtar { acik: k.ac("yavas_tuslar"); onDegisti: (x) => Sistem.ayarla("yavas_tuslar", x) } }
            Satir { simge: 0xF12A8; simgeRenk: "#8E8E93"; baslik: "Tekrarlanan basışları yok say"; cizgi: false
                    aciklama: "Aynı tuşa art arda yanlışlıkla basılınca bir kez yazılır"
                    Anahtar { acik: k.ac("sicrama_tuslari"); onDegisti: (x) => Sistem.ayarla("sicrama_tuslari", x) } }
        }
        Grup {
            baslik: "Fare"
            Satir { simge: 0xF037F; simgeRenk: "#8E8E93"; baslik: "Fare tuşları"; cizgi: false
                    aciklama: "İmleci sayı tuş takımıyla yönetin (5 tıklar)"
                    Anahtar { acik: k.ac("fare_tuslari"); onDegisti: (x) => Sistem.ayarla("fare_tuslari", x) } }
        }

        // ═══════════════ GENEL ═══════════════
        Bolum { text: "Genel" }
        Grup {
            baslik: "Erişilebilirlik Kısayolları"
            visible: k.erisimVar
            altyazi: "Bu kısayollar kurulum ekranında, giriş ekranında ve masaüstünde her zaman çalışır."
            Satir { simge: 0xF02E6; simgeRenk: "#0A84FF"; baslik: "Erişilebilirlik menüsü"
                    Kisayol { text: k.erisimVar ? ErisimHizmeti.kisayollar.menu : "" } }
            Satir { baslik: "Sesli Anlatım aç / kapat"
                    Kisayol { text: k.erisimVar ? ErisimHizmeti.kisayollar.sesli + "  ·  " + ErisimHizmeti.kisayollar.sesli2 : "" } }
            Satir { baslik: "Seçili metni oku"
                    Kisayol { text: k.erisimVar ? ErisimHizmeti.kisayollar.oku : "" } }
            Satir { baslik: "Yakınlaştır / uzaklaştır"; cizgi: false
                    Kisayol { text: k.erisimVar ? ErisimHizmeti.kisayollar.yakin : "" } }
        }
        Grup {
            baslik: "Konuşma"
            visible: Sistem.durum.dikteVar === true          // dikte motoru (whisper + model) yoksa bölüm hiç görünmez
            Satir { simge: Tema.i.mikrofon; baslik: "Dikte"; aciklama: "Meta+D ile konuşun, yazıya dökülsün"; ok: true; cizgi: false
                    onTiklandi: p.git("klavye") }
        }
    }
}
