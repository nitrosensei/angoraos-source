# Memoji — Mark 2 tasarımı

Durum: tasarım (2026-11-09). Mark 1'deki 2D Memoji kaldırılacak, Mark 2'de bu yapı gelecek.
Nitro: NB-0016#31 (görev 269).

## Hedef

iOS Memoji kalitesinde, çizgi film tarzı 3D avatar:
- Kullanıcı saç, ten, göz, kaş, burun, ağız, kulak, gözlük, şapka, sakal gibi parçaları seçer.
- Kamera varsa avatar kullanıcının yüzünü canlı taklit eder: baş hareketi, göz kırpma, gülümseme, kaş, ağız.
- Kamera yoksa uyarı verilir, ifadeler elle seçilir.
- Emoji seçicide çıkartma olarak kullanılır (12+ hazır ifade); profil resmi yapılabilir.

Elle (prosedürel) model üretilmeyecek. Model bir 3D sanatçının işi olacak.

## Neden ARKit 52

Apple Memoji ve Animoji, ARKit'in 52 yüz ifadesi (blendshape) standardını kullanıyor:
`eyeBlinkLeft`, `jawOpen`, `mouthSmileLeft`, `browInnerUp` ve diğerleri.
Bu standart üç şeyi sağlıyor:
- MediaPipe Face Landmarker kameradan doğrudan aynı 52 değeri veriyor, yani eşleme gerekmiyor.
- 3D pazar yerlerinde ve sanatçılarda bu standart yaygın; sipariş verirken net bir şartname oluyor.
- İleride ifade kaydı ya da paylaşımı aynı veri biçimiyle yapılabiliyor.

## Mimari

```
Kamera (V4L2, OpenCV)
  → yüz algılama + 478 nokta + 52 blendshape   [ONNX modelleri, python3-onnxruntime]
  → yumuşatma (tek kutuplu filtre, ~60 ms)
  → KameraArka.ifade sinyali {blendshapes[52], başDönüşü(quat)}
  → QML: Qt Quick 3D View3D
       Model { morphTargets: 52 × MorphTarget { weight: ... } }
       Node rotation ← baş dönüşü
```

### Bileşenler ve Debian paketleri (trixie)

| İş | Paket | Not |
|---|---|---|
| 3D çizim | `qml6-module-qtquick3d` 6.8.2 | glTF, MorphTarget.weight QML'den canlı değişir |
| glTF içe aktarma | `balsam` (qt6-quick3d-dev-tools) ya da çalışma zamanında `RuntimeLoader` | Derlemede `.mesh`'e çevirmek daha hızlı |
| Yüz modeli çalıştırma | `python3-onnxruntime` 1.21 | Debian main'de; pip gerekmez |
| Kamera | `python3-opencv` (zaten ISO'da) | Haar algılayıcıları kalkar |

MediaPipe'ın pip paketi (1.2.2, `py3-none-manylinux` tekerleği) Python 3.13'te çalışabilir, ama dağıtıma pip paketi gömmek yerine Debian paketleriyle gitmek daha sağlam.
`face_landmarker.task` dosyası üç TFLite model içeren bir zip:
1. `face_detector.tflite`
2. `face_landmarks_detector.tflite`
3. `face_blendshapes.tflite`

Bunlar geliştirme makinesinde bir kez ONNX'e çevrilir (`tf2onnx` / `tflite2onnx`) ve doğrulama testinden sonra ISO'ya `/usr/share/angora/yuz/` altında girer.
Modellerin lisansı Apache-2.0 (MediaPipe). İndirme izni gerekiyor.

## Model şartnamesi (sanatçıya verilecek)

**Biçim**
- glTF 2.0 (`.glb`), Blender kaynak dosyasıyla birlikte.

**Bütçe**
- Kafa + boyun: en çok 15 bin üçgen. Saç, gözlük ve diğer parçalar ayrı ayrı en çok 8 bin üçgen.

**Blendshape**
- ARKit'in 52 ifadesinin tamamı, Apple'ın isimleriyle.
- Tek ağda (kafa) toplanmalı; gözler, dişler ve dil kendi ağlarında aynı isimlerle bulunmalı.

**Tarz**
- Memoji / Pixar benzeri: büyük gözler, yumuşak hatlar, abartılı ifadeler.
- Gerçekçi değil, anime de değil.

**Kişiselleştirme**
- Ten: tek ana renk, malzeme parametresi. Doku boyaması yok.
- Saç: en az 20 model.
- Kaş: 8 tip.
- Göz: 6 şekil ve renk parametresi.
- Burun: 6, ağız/dudak: 6, kulak: 4.
- Sakal ve bıyık: 8.
- Gözlük: 8.
- Başlık: 10 (şapka, bere, başörtüsü dahil).
- Küpe: 6.
- Yaş çizgileri ve çiller: malzeme katmanı.

**Uyum**
- Saç ve şapka parçaları her kafa şekline otursun. Kafa şekli değişikliği blendshape ile yapılsın (yüz genişliği, çene, alın).

**Lisans**
- Telif devri ya da sınırsız ticari ve açık kaynak dağıtım hakkı.
- Angora açık kaynak olacak: modeller depoda dağıtılacak, kullanıcılar türev üretebilecek.
- Pazar yerlerindeki standart "Royalty Free" lisansları genelde ham dosyanın yeniden dağıtımını yasaklıyor. Bu yüzden sipariş + telif devri tercih ediliyor.

## Seçenekler: model nereden

1. **Sipariş, önerilen.** Freelance 3D karakter sanatçısı (ArtStation, Fiverr, yerel stüdyo). Şartname yukarıda. Lisans sorunu kalmaz, tarz Angora'ya özgü olur.
2. **Pazar yeri.** Fab, CGTrader, Superhive ve TurboSquid'de ARKit 52'li çizgi film karakterleri var. Ancak bunlar tek karakter; kişiselleştirme parçaları yok ve lisansları açık kaynak dağıtıma çoğunlukla uymuyor. Ancak prototip için kullanılabilir.

## Uygulama planı (Mark 2)

1. **Yüz izleme.** ONNX modelleri + `yuz_izleyici.py`. Masaüstünde webcam ile doğrulanır; 52 değer grafikle izlenir.
2. **Prototip görüntüleyici.** Qt Quick 3D `MemojiGorunum.qml`. Prototip modeli (pazar yerinden lisanslı ya da ücretsiz test kafası) ile canlı takip.
3. **Stüdyo.** Parça seçimi ve renkler. Kayıt biçimi JSON'da parça kimlikleri ve renkler. Önizleme küçük resmi.
4. **Çıkartmalar.** Hazır ifade seti (52 değerlik kalıplar), şeffaf PNG. Emoji seçici ve pano entegrasyonu Mark 1'den kalıyor.
5. **Asıl model.** Siparişle gelen model takılır. Performans ölçülür: llvmpipe'ta 30 fps hedefi, düşükse çıkartma moduna düşülür.

## Mark 1'den kalan/kalkacak

- **Kalacak:**
  - `emoji_arka.py`: memojiler, memojiKaydet, cikartmaSec, profilResmiYap.
  - Emoji seçicideki Memoji sekmesi.
- **Kalkacak:**
  - `qml/Angora/Memoji.qml` (2D Canvas).
  - `kamera_arka.py` içindeki Haar algılama.
  - `opencv-data` paketi.

## Gizlilik

- Kamera görüntüsü yalnızca bellekte işlenir; diske yazılmaz, ağa gönderilmez.
- Modeller yerel çalışır; internet gerekmez.
- Kamera açıkken üst çubukta yeşil gösterge olur.

## Rain atfı ve başörtüsü (Mark 4 sonrası)

Memoji'nin kafası, gözleri, kaşları, kirpikleri, dişleri, saç tabanı, atlet/fuları ve dokuları Blender Studio'nun
"Rain" karakterinden uyarlanmıştır: Rain Rig © Blender Foundation | cloud.blender.org, CC BY 4.0
(`desktop/memoji3b/LISANS-RAIN.txt`; Ayarlar → Hakkında'da da yazar).

Başörtüsü `rain_uret.py` → `basortusu_olustur()` ile Rain kafasına (kulaklar köküne çekilmiş hâlde) ve Rain gövdesi +
kıyafet ağlarına oturtulur: sütun × satır kumaş ağı, en dış yüzey + pay, çeneden aşağı içbükey zarf (boyna yapışmaz),
yüz açıklığı oval eğride tam kırpılır, iki kat kumaş ve yuvarlak kenar. Omuza dökülen kısım başı değil gövdeyi izler
(köşe ağırlığı UV0.y + `Memoji3B.qml` `ortuDuzelt`); yüz biçimi, yaş ve çene anahtarları kafadan aktarılır.
