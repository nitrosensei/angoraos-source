# Angora widget sistemi

Widget'lar üç yerde yaşar:

| Yer | Nasıl açılır | Not |
|---|---|---|
| **Bildirim Merkezi** (sağ) | Saate tıklama, `Meta+N`, dokunmatik yüzeyde iki parmakla sağ kenardan sola kaydırma | Bildirimlerin altında widget sütunu |
| **Bugün** (sol) | `Meta+W`, iki parmakla sol kenardan sağa kaydırma | Büyük saat/tarih başlığı + widget sütunu |
| **Masaüstü** | Masaüstüne sağ tık → *Widget'ları Düzenle…* | 90 px ızgara, sürükleyerek taşınır, duvar kâğıdının bulanığından cam |

*Widget'ları Düzenle* galerisinden widget seçilir. Tıklanan widget seçili yere eklenir. Bir widget'ı sütuna ya da masaüstünde istediğiniz hücreye sürükleyip de bırakabilirsiniz. Düzenleme kipinde widget'lar titrer. (−) düğmesi widget'ı kaldırır, sürüklemek yerini değiştirir, dokunmak *Widget'ı Düzenle* sayfasını açar. Sağ tık menüsünden boyutu değiştirebilir ya da widget'ı bir **Akıllı Yığın**a katabilirsiniz.

## Paket biçimi

Her widget bir klasördür:

```
<id>/
  manifest.json
  Widget.qml
  (isteğe bağlı başka .qml / .js dosyaları)
```

Yerleşik widget'lar `/usr/share/angora/kabuk/widget/` altındadır. Üçüncü taraf widget'lar `~/.local/share/angora/widget/<id>/` altına konur. Klasör izlenir; yeni widget, oturumu yeniden başlatmadan galeride görünür. Aynı `id` iki yerde de varsa kullanıcınınki geçerli olur.

> **Güvenlik:** Widget QML'i kabuğun içinde, kabukla aynı yetkiyle çalışır (`Sistem` nesnesine erişebilir). Yalnızca güvendiğiniz kaynaktan widget kurun.

### manifest.json

```json
{
  "id": "hava",
  "ad": "Hava Durumu",
  "aciklama": "Şimdiki hava, saatlik ve 10 günlük tahmin.",
  "kategori": "Hava",
  "simge": "F0595",
  "renk": "#2F80ED",
  "sira": 20,
  "boyutlar": ["k", "o", "b", "cb"],
  "ayarlar": [
    { "ad": "konum", "tur": "konum", "baslik": "Konum" },
    { "ad": "birim", "tur": "secim", "baslik": "Birim", "varsayilan": "c",
      "secenekler": [{ "deger": "c", "yazi": "°C" }, { "deger": "f", "yazi": "°F" }] }
  ]
}
```

| Alan | Açıklama |
|---|---|
| `id` | Klasör adıyla aynı, küçük harf ve tire |
| `ad`, `aciklama` | Galeride görünür |
| `kategori` | Saat, Takvim, Hava, Fotoğraflar, Verimlilik, Medya, Sistem, Finans, Yaşam, Ev ya da kendi kategoriniz |
| `simge` | Material Design Icons v7 kod noktası (onaltılık) |
| `renk` | Galerideki simge zemini |
| `sira` | Galeride sıralama (varsayılan 500) |
| `boyutlar` | `k` Küçük 158×158, `o` Orta 338×158, `b` Büyük 338×354, `cb` Çok Büyük 718×354 (yalnız masaüstü) |
| `ayarlar` | *Widget'ı Düzenle* formu bu şemadan otomatik üretilir |

### Ayar türleri

Her ayar `{ "ad", "tur", "baslik", "varsayilan"?, "kosul"? }` biçimindedir. `kosul: { "ad": "mod", "deger": "klasor" }` verilirse alan yalnız o koşulda görünür. `deger` bir dizi de olabilir.

| `tur` | Değer | Ek alanlar |
|---|---|---|
| `secim` | seçeneğin `deger`i | `secenekler: [{deger, yazi}]` |
| `coklu` | dizi | `secenekler` |
| `anahtar` | true/false | |
| `metin`, `uzunMetin` | metin | `ipucu` |
| `sayi` | sayı | `enAz`, `enCok`, `adim`, `birim` |
| `tarih` | `"YYYY-AA-GG"` | |
| `renk` | `"#RRGGBB"` | `secenekler` (isteğe bağlı palet) |
| `konum` | `{ad, alt, enlem, boylam, tz}` | `bos`: boş bırakılırsa gösterilecek yazı (ör. "Bu Bilgisayar"). Varsayılan verilmezse genel widget konumu kullanılır |
| `konumlar` | konum dizisi | `enCok` |
| `uygulamalar` | uygulama kimlikleri dizisi | `enCok` |
| `klasor` | klasör yolu (Resimler altındaki klasörlerden seçilir) | |
| `foto` / `fotolar` | yol / yol dizisi (kendi seçicisiyle) | |

Ayarlar her widget örneğine özeldir. `~/.config/angora/ayarlar.json` içinde `widget_ayar.<örnek kimliği>` altında saklanır. Yerleşimin kendisi `widgetlar` anahtarındadır.

## Widget.qml

```qml
import QtQuick
import Angora
import AngoraWidget

WidgetKutu {
    id: w
    readonly property var h: veri("hava", { enlem: ayar.konum.enlem, boylam: ayar.konum.boylam })
    yenileme: 5 * 60000

    Bos { visible: !h.simdi; simge: 0xF0595; yazi: "Yükleniyor…" }
    WYazi { visible: !!h.simdi; text: w.derece(h.simdi.sicaklik); boyut: 44; kalinlik: Font.Light }
}
```

Widget, taban ölçüsünde (ör. küçük 158×158) çizilir. Ev sahibi onu gerektiği kadar ölçekler. Zemin verilmezse yerin malzemesi görünür: panelde buzlu cam, masaüstünde duvar kâğıdının bulanığı.

### WidgetKutu API'si

| Özellik / işlev | Açıklama |
|---|---|
| `boyut`, `kucuk`, `orta`, `buyuk`, `cokBuyuk` | Seçili boyut |
| `ayar` | Bu örneğin ayarları (manifest varsayılanlarıyla birleşik) |
| `ayarla(ad, deger)` | Ayarı kalıcı olarak yazar. Zamanlayıcı, not metni gibi durumlar da böyle saklanır |
| `duzenle()` | *Widget'ı Düzenle* sayfasını açar. Boş durumdaki "Konum seç", "Fotoğraf seç" eylemleri için kullanılır |
| `gorunur` | Widget şu an ekranda mı (panel açık / masaüstü görünür) |
| `arkaplanda` | Masaüstünde bir uygulama önde. Yenileme 6 kat seyrekleşir, widget tek renge döner |
| `onizleme` | Galerideki önizleme. Eylemler çalışmaz |
| `hedef` | `merkez`, `bugun`, `masaustu` ya da `galeri` |
| `kimlik` | Örnek kimliği |
| `veri(kaynak, secenek)` | Arka uçtan veri (aşağıya bakın). Görünürken bayatsa arka planda yenilenir, gizliyken yalnızca önbellekten okunur |
| `hataVar(kaynak, secenek)` | Son istek başarısız mı oldu |
| `yenileme` | Yeniden okuma aralığı (ms) |
| `ac(hedef)` | Uygulama kimliği, dosya yolu ya da adres açar; paneli kapatır |
| `bildir(baslik, govde, simge)` | Bildirim gösterir |
| `zemin`, `zeminGradyan`, `koyuZemin`, `acikZemin` | Kendi zemininiz |
| `metin`, `metin2`, `metin3`, `ayrac`, `dolgu2`, `vurgu` | Zemine uygun renkler |
| `dolgu` | İç boşluk (varsayılan 16) |
| `sayi`, `derece`, `yuzde`, `bayt`, `hiz`, `onceYazi` | Türkçe biçimlendirme |

Yardımcı bileşenler (`import AngoraWidget`):

| Bileşen | Ne işe yarar |
|---|---|
| `WYazi` | Metin; `tur` 1/2/3 ile birincil, ikincil ya da üçüncül renk |
| `WBaslik` | Renkli simge + başlık |
| `WSimge` | MDI simgesi |
| `HavaSimge` | Çok renkli hava durumu simgesi |
| `Halka` | Halka gösterge |
| `Cizgi` | Çizgi grafiği |
| `WDugme` | Yuvarlak düğme |
| `Foto` | Akıllı kırpma ve geçişli fotoğraf |
| `AnalogSaat` | Analog saat |
| `Bos` | Boş durum |

### Veri kaynakları (`veri()`)

Hepsi ağ dışı iş parçacığında çalışır ve önbelleğe alınır. İnternet kaynakları anahtar istemez. Veri, widget yalnızca görünürken çekilir.

| Kaynak | Seçenekler | Süre | Kaynak |
|---|---|---|---|
| `hava` | `enlem, boylam` | 30 dk | Open-Meteo |
| `havaKalitesi` | `enlem, boylam` | 1 sa | Open-Meteo Air Quality |
| `konum` | `ad` | 1 gün | Open-Meteo Geocoding |
| `doviz` | — | 1 sa | TCMB today.xml + truncgil (altın, değişim) |
| `kripto` | `paralar` | 10 dk | CoinGecko |
| `borsa` | `semboller` | 15 dk | Yahoo Finance grafik uç noktası |
| `namaz` | `enlem, boylam` | 6 sa | Aladhan (Diyanet yöntemi) |
| `tatiller` | `yil` | 30 gün | Resmî tatiller + Aladhan Hicrî takvim |
| `saatler` | `tzler` | 1 sa | Yerel zoneinfo |
| `muzik` | — | 1,5 sn | `playerctl` |
| `sistem` | — | 1,5 sn | /proc, psutil |
| `disk` | — | 1 dk | |
| `sonDosyalar` | — | 20 sn | recently-used.xbel |
| `yedek` | — | 10 sn | Angora Yedekleme durumu |
| `fotolar` | `mod` (`one-cikanlar`/`anilar`/`klasor`/`secilen`), `klasor`, `yollar` | 15 dk | ~/Resimler, EXIF tarihleri |
| `klasorler` | — | 1 dk | ~/Resimler alt klasörleri |
| `odak` | `yol` | kalıcı | OpenCV yüz algılama (akıllı kırpma) |
| `pano` | — | 2 sn | wl-paste geçmişi (parola yöneticisi girdileri atlanır) |

`Sistem.widget.ev` Ev (Home Assistant) arka ucudur. `Sistem.widget.muzik(oyuncu, komut)` çalmayı denetler. `Sistem.widget.panoTemizle()` pano geçmişini siler.

### Kurallar

- Örnek ya da sahte veri gösterilmez. Veri yoksa gerçek bir boş durum ve bir eylem gösterilir ("Konum ayarla", "Fotoğraf seç").
- Bir hizmet, uygulama ya da para birimi gösteriliyorsa gerçek logosu ya da bayrağı görünür.
- Widget hem koyu hem açık temada ve masaüstünün tek renk (soluk) kipinde okunur kalmalıdır.
