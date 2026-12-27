import QtQuick
import Angora

// Ayarlar → Kuzgun Asistan. Arka uç: AsistanAyar (desktop/asistan/angora_asistan/ayar_arka.py).
// Asistan kurulu değilse (paket yok) bölme bilgilendirme gösterir.
Kaydirma {
    id: s
    readonly property bool kurulu: typeof AsistanAyar !== "undefined" && AsistanAyar !== null
    readonly property var a: kurulu ? AsistanAyar.ayarlar : ({})
    readonly property var m: kurulu ? AsistanAyar.modelBilgi : ({})
    readonly property string arka: a.arka_uc || "kapali"
    Connections {
        target: s.kurulu ? AsistanAyar : null
        function onSonuc(tur, ok, ileti) {
            if (tur === "kuzgun") { iletisim.bilgi("Kuzgun", ileti); return }
            if (tur === "ag") { agSonuc.text = ileti; agSonuc.color = ok ? Tema.yesil : Tema.turuncu }
            else iletisim.bilgi(ok ? "Tamam" : "Olmadı", ileti)
        }
    }

    Component.onCompleted: if (s.kurulu) AsistanAyar.yenile()
    Component.onDestruction: if (s.kurulu) AsistanAyar.mikDene(false)
    Column {
        width: parent.width; spacing: 18

        Text { visible: !s.kurulu; width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi
               font.pixelSize: 13; text: "Kuzgun Asistan bu sistemde kurulu değil (angora-asistan paketi)." }

        Grup {
            visible: s.kurulu
            Satir { simge: 0xF0674; simgeRenk: "#1C1C1E"; baslik: "Kuzgun Asistan"
                    aciklama: "Meta+K ya da menü çubuğundaki simgeyle açılır. Yazarak ya da konuşarak sor; Esc kapatır."
                    Dugme { yazi: "Aç"; onTiklandi: AsistanAyar.asistaniAc() } }
            Satir { baslik: "Menü çubuğunda göster"
                    Anahtar { acik: s.a.menu_simgesi !== false; onDegisti: (x) => AsistanAyar.ayarla("menu_simgesi", x) } }
            Satir { baslik: "Yanıtları sesli oku"; cizgi: dogalSes.visible
                    aciklama: "Ses: " + (AsistanAyar.sesMotoru === "dogal" ? "doğal Türkçe ses, bu bilgisayarda üretilir" : AsistanAyar.sesMotoru === "piper" ? "doğal Türkçe ses (Piper)" : AsistanAyar.sesMotoru === "espeak-ng" ? "eSpeak NG" : "kurulu değil")
                    Anahtar { acik: s.a.sesli_yanit === true; onDegisti: (x) => AsistanAyar.ayarla("sesli_yanit", x) } }
            Satir { id: dogalSes; visible: s.kurulu && AsistanAyar.sesMotoru === "dogal"; cizgi: false
                    baslik: "Konuşma sesi"; aciklama: "Seçince kısa bir örnek duyarsın."
                    Secici { id: sesSec; width: 160
                             readonly property var kodlar: ["F1", "F2", "F3", "F4", "F5", "M1", "M2", "M3", "M4", "M5"]
                             secenekler: kodlar.map(function (k) { return { ad: (k[0] === "F" ? "Kadın " : "Erkek ") + k[1], deger: k } })
                             currentIndex: s.kurulu ? Math.max(0, kodlar.indexOf(AsistanAyar.konusmaSesi())) : 0
                             onActivated: (i) => AsistanAyar.sesDene(kodlar[i]) } }
        }

        Grup {
            visible: s.kurulu
            baslik: "Model"
            altyazi: "Basit komutlar (uygulama açma, ayarlar, zamanlayıcı, hatırlatıcı) her seçenekte bu bilgisayarda ve modelsiz çalışır. Model serbest sohbet, özet ve çeviri içindir; gerektiğinde internette arama yapıp sayfa okur (DuckDuckGo, Bing)."
            Satir { baslik: "Çalışma biçimi"
                    Secici { width: 240
                             secenekler: [{ ad: "Yalnız komutlar (model yok)", deger: "kapali" }, { ad: "Bu bilgisayarda küçük model", deger: "yerel" },
                                          { ad: "Kuzgun hesabı (ücretsiz)", deger: "kuzgun" }, { ad: "Ağdaki Kuzgun sunucusu", deger: "ag" }]
                             currentIndex: ["kapali", "yerel", "kuzgun", "ag"].indexOf(s.arka)
                             onActivated: (i) => AsistanAyar.ayarla("arka_uc", ["kapali", "yerel", "kuzgun", "ag"][i]) } }

            // Kuzgun hesabı
            Satir { visible: s.arka === "kuzgun"; simge: 0xF0674; simgeRenk: "#1C1C1E"; cizgi: false
                    baslik: AsistanAyar.kuzgunGirisli ? "Kuzgun hesabına giriş yapıldı" : "Kuzgun hesabı"
                    aciklama: AsistanAyar.kuzgunGirisli
                              ? "Sorular NitroByte'ın Kuzgun sunucusuna (kuzgun.nitrobyte.com.tr) gider. Terminaldeki kuzgun komutu da aynı hesabı kullanır."
                              : (AsistanAyar.kuzgunCliVar ? "Ücretsiz. Giriş yap'a basınca terminal açılır; tarayıcıda onayladığında hesap bu bilgisayara bağlanır."
                                                          : "Kuzgun bu sistemde kurulu değil (kuzgun paketi).")
                    Dugme { visible: !AsistanAyar.kuzgunGirisli; etkin: AsistanAyar.kuzgunCliVar; yazi: "Giriş yap"; birincil: true; onTiklandi: AsistanAyar.kuzgunGiris() }
                    Dugme { visible: AsistanAyar.kuzgunGirisli; yazi: "Çıkış yap"; onTiklandi: AsistanAyar.kuzgunCikis() } }
            Satir { visible: s.arka === "kapali"; cizgi: false; simge: Tema.i.kilit; simgeRenk: "#8E8E93"
                    baslik: "Sorular bu bilgisayardan çıkmaz"
                    aciklama: "Yalnız hava durumu sorulunca şehrin Open-Meteo'ya sorulur." }

            // Yerel model
            Satir { visible: s.arka === "yerel"; simge: Tema.i.indir; simgeRenk: "#30D158"
                    baslik: (s.m.ad || "") + (s.m.hazir ? " · indirildi" : "")
                    aciklama: (s.m.boyut / 1e9).toFixed(1).replace(".", ",") + " GB, lisans " + s.m.lisans
                              + ". İlk soruda belleğe yüklenir, kullanılmayınca bellekten atılır."
                              + (s.m.yeterli ? "" : " Bu bilgisayarda " + String(s.m.bellek_gib).replace(".", ",") + " GB bellek var; en az " + s.m.en_az + " GB önerilir.")
                              + (s.m.sunucu ? "" : " Model sunucusu (llama.cpp) bu sistemde kurulu değil.")
                    Dugme { visible: !s.m.hazir && !AsistanAyar.indiriliyor; yazi: "İndir"; birincil: true; onTiklandi: AsistanAyar.indir() }
                    Dugme { visible: AsistanAyar.indiriliyor; yazi: "Durdur"; onTiklandi: AsistanAyar.indirmeIptal() }
                    Dugme { visible: s.m.hazir; yazi: "Sil"; tehlike: true
                            onTiklandi: iletisim.soru("Model silinsin mi?", "Yeniden kullanmak için tekrar indirmen gerekir.", "Sil", function () { AsistanAyar.modelSil() }, { tehlike: true }) } }
            Satir { visible: s.arka === "yerel" && AsistanAyar.indiriliyor; baslik: "İndiriliyor %" + Math.round(AsistanAyar.ilerleme * 100)
                    Kaydirici { width: 200; deger: AsistanAyar.ilerleme; enabled: false; ad: "İndirme ilerlemesi" } }
            Satir { visible: s.arka === "yerel" && AsistanAyar.indirmeHata !== ""; baslik: "İndirilemedi"; aciklama: AsistanAyar.indirmeHata
                    simge: 0xF0026; simgeRenk: Tema.turuncu }
            Satir { visible: s.arka === "yerel"; baslik: "Bellekten atma süresi"; cizgi: false
                    Secici { width: 160; secenekler: [{ ad: "1 dakika", deger: 60 }, { ad: "5 dakika", deger: 300 }, { ad: "15 dakika", deger: 900 }]
                             currentIndex: [60, 300, 900].indexOf(s.a.model_bosta_sn || 300)
                             onActivated: (i) => AsistanAyar.ayarla("model_bosta_sn", [60, 300, 900][i]) } }

            // Ağ sunucusu
            Satir { visible: s.arka === "ag"; baslik: "Sunucu adresi"; aciklama: "OpenAI uyumlu uç (Kuzgun Meydan, llama-server…)"
                    Alan { id: agAdres; width: 240; text: s.a.ag_adres || ""; placeholderText: "http://192.168.1.10:8080"
                           onEditingFinished: AsistanAyar.ayarla("ag_adres", text.trim()) } }
            Satir { visible: s.arka === "ag"; baslik: "API anahtarı"; aciklama: AsistanAyar.anahtarVar ? "Kayıtlı (yalnız senin okuyabildiğin dosyada)" : "Gerekmiyorsa boş bırak"
                    Alan { width: 240; echoMode: TextInput.Password; placeholderText: AsistanAyar.anahtarVar ? "••••••••" : ""
                           onEditingFinished: if (text !== "") { AsistanAyar.anahtarYaz(text); text = "" } } }
            Satir { visible: s.arka === "ag"; cizgi: false; baslik: "Bağlantıyı dene"
                    Text { id: agSonuc; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter
                           width: 260; elide: Text.ElideRight }
                    Dugme { yazi: "Dene"; onTiklandi: { AsistanAyar.ayarla("ag_adres", agAdres.text.trim()); agSonuc.text = "Deneniyor…"; AsistanAyar.agSina() } } }
        }

        Grup {
            visible: s.kurulu
            baslik: "Ses ve gizlilik"
            Satir { baslik: "“Kuzgun” deyince dinle"
                    aciklama: AsistanAyar.uyandirmaVar ? "Mikrofon sürekli açık kalır; ses bu bilgisayarda işlenir, hiçbir yere gönderilmez."
                                                       : "Bu sistemde uyandırma sözcüğü algılayıcısı (Vosk) kurulu değil."
                    Anahtar { acik: s.a.uyandirma === true; etkin: AsistanAyar.uyandirmaVar; onDegisti: (x) => AsistanAyar.ayarla("uyandirma", x) } }
            Satir { baslik: "Eller serbest sohbet"
                    aciklama: "Sesle sorduğunda yanıt okunur, sonra yeniden dinlenir. Susunca ya da “teşekkürler” deyince biter."
                    Anahtar { acik: s.a.eller_serbest !== false; onDegisti: (x) => AsistanAyar.ayarla("eller_serbest", x) } }
            Satir { baslik: "Mikrofonu dene"
                    aciklama: AsistanAyar.mikDeneniyor ? (AsistanAyar.mikYorum || "Dinleniyor…") + (AsistanAyar.sonAday ? " " + AsistanAyar.sonAday + "." : "")
                                                       : "Ses düzeyini canlı gösterir; kayıt tutulmaz."
                    Rectangle { visible: AsistanAyar.mikDeneniyor; width: 120; height: 6; radius: 3; color: Tema.cizgi; anchors.verticalCenter: parent.verticalCenter
                                Accessible.role: Accessible.ProgressBar; Accessible.name: "Mikrofon düzeyi"
                                Rectangle { width: parent.width * AsistanAyar.mikSeviye; height: parent.height; radius: 3; color: AsistanAyar.mikSeviye > 0.9 ? Tema.turuncu : Tema.yesil } }
                    Dugme { yazi: AsistanAyar.mikDeneniyor ? "Durdur" : "Dene"; onTiklandi: AsistanAyar.mikDene(!AsistanAyar.mikDeneniyor) } }
            Satir { baslik: "Sohbet geçmişini tut"; aciklama: "Yalnız bu bilgisayarda (" + AsistanAyar.gecmisSayisi + " kayıt)"
                    Anahtar { acik: s.a.gecmis !== false; onDegisti: (x) => AsistanAyar.ayarla("gecmis", x) } }
            Satir { baslik: "Geçmişi sil"; cizgi: false
                    Dugme { yazi: "Sil…"; etkin: AsistanAyar.gecmisSayisi > 0
                            onTiklandi: iletisim.soru("Sohbet geçmişi silinsin mi?", "Bu işlem geri alınamaz.", "Sil", function () { AsistanAyar.gecmisSil() }, { tehlike: true }) } }
        }

        Text {
            visible: s.kurulu
            width: parent.width; wrapMode: Text.WordWrap; leftPadding: 4; rightPadding: 4
            color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
            text: "Kuzgun Asistan, terminaldeki Kuzgun ajanından ayrıdır; ikisi aynı Kuzgun çekirdeğini paylaşır"
                  + (AsistanAyar.kuzgunCekirdegi ? "." : " (bu sistemde çekirdek kurulu değil, yerleşik küçük istemci kullanılıyor).")
                  + " Kapatma, paket kurma ve dosya silme her zaman senin onayını ister."
        }
    }
}
