# Topluluk duvar kâğıtları

AngoraOS kullanıcıları kendi çektikleri fotoğrafları gönderir; seçilenler işletim sisteminde, fotoğrafçının
adıyla yayımlanır. Türkiye'nin her köşesi AngoraOS masaüstlerinde.

## Gönderme yolları
1. **Sistemin içinden:** Sistem Ayarları → Duvar Kâğıdı → "Fotoğrafını gönder". Dosya seçilir, ad/konum/lisans
   onayı alınır, yüklenir. Hesap gerekmez (e-posta ile doğrulama).
2. **Web:** `angoraos.org/duvar-kagidi` formu.
3. **Geliştiriciler için:** depoya çekme isteği (`branding/wallpapers/topluluk/`).

## Kurallar (gönderirken gösterilir)
- Fotoğraf **sizin çektiğiniz** olmalı. Başkasının eseri, yapay zekâ üretimi ya da filigranlı fotoğraf kabul edilmez.
- En az **3840×2160** (4K); yatay. 5K/8K tercih edilir. Kırpılmamış, sıkıştırılmamış asıl dosya.
- Tanınabilir kişi yüzü, logo/marka, plaka olmamalı.
- **Lisans:** CC BY 4.0 (adınızla serbestçe kullanılabilir) ya da CC0. Adınız Ayarlar'da ve künyede görünür.
- Konum bilgisi (il/ilçe/yer adı) ve isteğe bağlı kısa açıklama.

## Akış
```
Gönderim → otomatik kontrol → topluluk oylaması (isteğe bağlı) → editör onayı → yayın
```
- **Otomatik kontrol** (`branding/wallpapers/topluluk-kontrol.py`): çözünürlük, oran, dosya bütünlüğü,
  EXIF'ten kamera bilgisi (yapay zekâ/indirme şüphesi için ipucu), tersine görsel arama ile kopya denetimi,
  konum ve kişisel verilerin temizlenmesi (GPS EXIF silinir).
- **Editör onayı:** kalite, çeşitlilik (bölge, mevsim, gece/gündüz), açık/koyu tema uyumu.
- **Yayın:** `angora-wallpapers-topluluk` paketi + Mağaza'nın "Kişiselleştir" bölümü. Her sürümde yeni
  "Ayın fotoğrafları" koleksiyonu. Fotoğrafçıya e-posta ile haber verilir.

## Künye
Her fotoğrafın künyesi `kunye.json`'da: başlık, fotoğrafçı, lisans, konum, kaynak çözünürlük. Ayarlar'da
duvar kâğıdının altında "📷 Fotoğraf: Ad Soyad · Kaçkar Dağı, Rize" olarak görünür.

## İlk koleksiyon
Emre'nin fotoğrafçı arkadaşlarından gelen 38 fotoğraf (`branding/wallpapers/fotograflar/`).
Fotoğrafçı adları ve yazılı izinler künyede tamamlanacak; 1080p altındaki 7 fotoğrafın büyük aslı istenecek.
