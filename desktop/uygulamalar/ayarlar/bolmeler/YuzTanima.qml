import QtQuick
import QtQuick.Window
import Angora

// Yüz Tanıma ve Kod (AngoraOS Mobile; iPadOS "Face ID ve Parola" gibi üst düzey bölme, Hesap'tan da açılır):
// yüz kaydı, yeniden kayıt, kapatma ve kilit ekranı kodu. Kayıtta ön kameranın görüntüsü yuvarlak çerçevede
// görünür; baş çevrildikçe çevredeki çentikler yeşile döner. Yalnız yüz izleri (sayı dizisi) saklanır.
// Aygıtta ön kamera/model yoksa yalnız kod bölümü görünür.
Kaydirma {
    id: k
    property bool kayitta: Yuz.calisiyor === "kaydet"
    property bool bitti: false
    property string hata: ""
    property bool kodVar: Yuz.kodVar()
    // Ayarlar penceresi yatay mı (ön kameranın görüntüsü buna göre döndürülür)
    readonly property bool yatay: Screen.width > Screen.height
    Component.onDestruction: if (Yuz.calisiyor !== "") Yuz.durdur()
    Timer { interval: 2000; repeat: true; running: !k.kodVar; onTriggered: k.kodVar = Yuz.kodVar() }
    Connections {
        target: Yuz
        function onSonuc(is_, ok, ileti) {
            if (is_ !== "kaydet") return
            if (ok) { k.bitti = true; k.hata = "" } else k.hata = ileti
        }
    }
    function basla() { bitti = false; hata = ""; Yuz.kaydet(yatay) }

    Column {
        width: parent.width; spacing: 18

        Column {
            visible: Yuz.destekleniyor
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, 460); spacing: 14
            YuzCercevesi {
                anchors.horizontalCenter: parent.horizontalCenter
                boyut: 230
                kaynak: Yuz.onizleme
                ilerleme: k.kayitta ? Yuz.ilerleme : (Yuz.kayitli ? 1 : 0)
                tamam: k.bitti
                sonuk: Tema.koyu ? "#4DFFFFFF" : "#40000000"
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                text: k.kayitta ? (Yuz.ileti || "Kamera açılıyor…")
                      : k.bitti ? "Yüz Tanıma ayarlandı"
                      : k.hata !== "" ? "Yüz kaydedilemedi"
                      : Yuz.kayitli ? "Yüz Tanıma açık" : "Yüz Tanıma"
                color: k.hata !== "" && !k.kayitta ? Tema.kirmizi : Tema.metin
                font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.DemiBold
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                visible: text !== ""
                text: k.kayitta ? "Tableti yüzünüzün karşısında, kol mesafesinde tutun."
                      : k.hata !== "" ? k.hata
                      : k.bitti ? "Ekran açıldığında tablet yüzünüzü tanır ve kilidi kod sormadan açar."
                      : Yuz.kayitli ? "Ekran açıldığında tablet yüzünüzü tanır ve kilidi kod sormadan açar. Tanımazsa kodunuzu sorar."
                      : "Ekran açıldığında ön kamera yüzünüzü tanır ve kilidi kod sormadan açar. Kilit kodunuz her zaman yedek olarak kalır."
                color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
                Dugme { visible: !k.kayitta && !Yuz.kayitli && k.kodVar; birincil: true; simge: 0xF0C7B
                        yazi: k.hata !== "" ? "Yeniden Dene" : "Yüz Tanıma'yı Ayarla"; onTiklandi: k.basla() }
                Dugme { visible: !k.kayitta && !k.kodVar; birincil: true; simge: Tema.i.kilit
                        yazi: "Önce Kilit Kodu Ayarlayın"; onTiklandi: Sistem.kabugaIstek("kilit-kodu") }
                Dugme { visible: k.kayitta; yazi: "Vazgeç"; onTiklandi: Yuz.durdur() }
            }
        }

        // iPadOS gibi: Yüz Tanıma'nın nerede kullanılacağı (Kilidi Aç: kilit ekranı; Parolalar: Anahtar Zinciri)
        Grup {
            visible: Yuz.kayitli && !k.kayitta
            baslik: "Yüz Tanıma'yı şunlar için kullan"
            Satir { baslik: "Kilidi Aç"; aciklama: "Ekran açıldığında tablet yüzünüzü tanıyınca kilit kod sormadan açılır."
                    Anahtar { acik: Yuz.kilitIcin; onDegisti: (x) => Yuz.kullanimAyarla("kilit", x) } }
            Satir { baslik: "Parolalar"; cizgi: false
                    aciklama: "Anahtar Zinciri yüzünüzle açılır. Tablet yeniden başladıktan sonra ilk seferde yine kilit kodunuz sorulur."
                    Anahtar { acik: Yuz.parolalarIcin; onDegisti: (x) => Yuz.kullanimAyarla("parolalar", x) } }
        }

        Grup {
            visible: Yuz.kayitli && !k.kayitta
            baslik: "Kayıtlı yüz"
            Satir { baslik: "Yüzü Yeniden Kaydet"; aciklama: "Görünümünüz değiştiyse (gözlük, sakal) yeniden kaydedin."
                    Dugme { yazi: "Yeniden Kaydet"; onTiklandi: k.basla() } }
            Satir { baslik: "Yüz Tanımayı Kapat"; aciklama: "Kayıtlı yüz izleri silinir; kilit yalnız kodla açılır."; cizgi: false
                    Dugme { yazi: "Kapat"; tehlike: true; onTiklandi: { Yuz.sil(); k.bitti = false } } }
        }

        Grup {
            visible: !k.kayitta
            baslik: "Kilit ekranı kodu"
            Satir {
                cizgi: false
                simge: Tema.i.kilit
                baslik: k.kodVar ? "Kodu Değiştir" : "Kod Ayarla"
                aciklama: k.kodVar ? "Kilidi açmak için kullandığınız rakam kodu. Yüz tanınmadığında her zaman kod sorulur."
                                   : "Tableti bir rakam koduyla koruyun. Yüz Tanıma için önce kod gerekir."
                Dugme { yazi: k.kodVar ? "Değiştir…" : "Ayarla…"; birincil: !k.kodVar; onTiklandi: Sistem.kabugaIstek("kilit-kodu") }
            }
        }

        Grup {
            visible: Yuz.destekleniyor
            baslik: "Güvenlik ve gizlilik"
            Satir {
                cizgi: false
                baslik: "Kilit kodu kadar güvenli değildir"
                aciklama: "Yüz Tanıma derinlik algılayıcısı olmadan, yalnız ön kamerayla çalışır: yüzünüzün net bir fotoğrafı "
                          + "ya da size çok benzeyen biri kilidi açabilir. Fotoğraf saklanmaz; yalnız yüzünüzden çıkarılan sayılar "
                          + "bu tablette, yalnız sizin okuyabileceğiniz bir dosyada durur ve hiçbir yere gönderilmez."
            }
        }
    }
}
