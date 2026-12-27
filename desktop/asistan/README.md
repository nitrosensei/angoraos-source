# Kuzgun Asistan

AngoraOS'un Siri benzeri yardımcısı: **Süper+K** (ya da menü çubuğundaki ışıltı simgesi) ekranın alt ortasında bir
katman açar; yazarak ya da konuşarak sorulur, Esc kapatır. Süper+Shift+K açar ve hemen dinler.

Terminaldeki **`kuzgun` CLI ayrı bir üründür**; asistan onun ajanını (dosya yazan, kabuk çalıştıran kodlama ajanı)
çalıştırmaz, yalnız ortak çekirdeğini (`kuzgun.llm`: OpenAI uyumlu akışlı, araç çağırmalı sohbet) kullanır.

## Mimari

```
Süper+K / simge / .desktop ──D-Bus──▶ org.angoraos.Asistan ──(etkinleştirme)──▶ angora-asistan.service
                                                                                 (angora-asistan.slice)
  hizmet.py   Qt + QML katmanı (layer-shell, alt orta), D-Bus arayüzü, boşta kendini kapatır
  niyet.py    Türkçe kural tabanlı niyet çözücü: modelsiz, milisaniyede (ayar, uygulama, zamanlayıcı…)
  araclar.py  araçlar + Yurutucu (geri alınamaz işler onay jetonu olmadan ÇALIŞMAZ)
  topla.py    "masaüstümü topla": sabit kurallarla plan (uzantı/ad), onaylanınca angora/islem.py ile taşıma
  cekirdek.py Beyin: önce niyet, olmazsa model (kuzgun.llm; yoksa yerleşik urllib istemcisi), ≤4 araç adımı
  model.py    yerel llama-server: ilk istekte yüklenir, 5 dk boşta kalınca bellekten atılır; indirme+sha256
  ses.py      kayıt (pw-record), enerji kapısı, Dikte'nin whisper.cpp'si ile yazıya dökme, sesli yanıt
  uyandirma.py "Kuzgun" uyandırma sözcüğü (Vosk, yalnız konuşma bölütlerinde; varsayılan KAPALI)
  kaynak.py   dilim sınırları (çekirdek/RAM'e göre), nice/ionice
```

- **Kastırmama:** hizmet oturumla açılmaz; ilk çağrıda D-Bus başlatır, katman kapalı + model yok + uyandırma kapalıyken
  10 dk sonra kendini kapatır. Süreç `Nice=10`, `IOSchedulingClass=idle`, `CPUSchedulingPolicy=batch`; dilim
  `CPUWeight=20`, `CPUQuota=max(100, çekirdek×50)%`, `MemoryHigh=min(%45 RAM, 5 GiB)`. Tam Angora `Sistem` nesnesi yerine
  yoklama yapmayan `HafifSistem` kullanılır.
- **Arka uçlar** (ilk açılışta sorulur; varsayılan dışarı veri göndermez):
  - *Yalnız komutlar*: model yok; komutlar yine çalışır.
  - *Bu bilgisayarda küçük model*: Qwen3-4B Q4_K_M (2,5 GB, Apache-2.0) Ayarlar'dan indirilir, sha256 doğrulanır,
    `/usr/lib/angora/llama/llama-server` ile 127.0.0.1'de çalışır (Vulkan varsa GPU). ISO'ya girmez. RAM < 6 GB ise uyarır.
  - *Ağdaki Kuzgun sunucusu*: OpenAI uyumlu herhangi bir uç (adres + isteğe bağlı anahtar, anahtar 0600 dosyada).
- **Araçlar:** uygulama aç, dosya ara, Wi-Fi / Bluetooth / parlaklık / ses / karanlık kip / rahatsız etme,
  zamanlayıcı ve hatırlatıcı (`systemd-run --user`), pil/disk/bellek/güncelleme, tarih-saat, panoyu özetle/çevir,
  ekran görüntüsü. **Onay isteyen:** kapat/yeniden başlat/oturum kapat, paket kurma (pkexec), dosya silme (yalnız ev
  dizininde, çöpe). Onay kartı tek kullanımlık jeton taşır (120 sn); model onay veremez.
- **Geri alınabilir işler:** "masaüstümü topla", "indirilenleri topla" önce plan kartı gösterir (satır çıkarılabilir); düğme,
  yazı ya da sesle "uygula" / "evet" yalnız plan ekrandayken geçerlidir. "geri al" son işi, "son işlemler" listeyi açar.
  Model en çok planı açabilir: uygulayamaz, geri alamaz, dosya adlarını görmez. Dosya içeriği okunmaz, hiçbir şey silinmez.
- **Yeni geri alınabilir beceri:** `Arac(..., plan=f)`; `f(ortam, arg)` `metin()` (dosya adı içermez), `kart()`, `sec()` ve
  `uygula(dizin)` olan bir nesne döner. Taşımaları `angora.islem.uygula()`'ya adım listesi olarak verir; günlük, yarıda
  kesilme, geri alma ve 30 günlük saklama oradan gelir (`~/.local/share/angora/islemler`, 0600).
- **Geçmiş** yalnız yerelde: `~/.local/share/angora/asistan/gecmis.jsonl` (0600, 500 kayıt), Ayarlar'dan kapatılır/silinir.
- **Ses:** yazıya dökme Angora Dikte'nin whisper.cpp'si (ikinci STT yok). Sesli yanıt varsayılan kapalı; motor eSpeak NG.
  Piper yalnız lisansı uygun (`<ses>.lisans`) bir Türkçe ses varsa kullanılır (bkz. LISANSLAR.md).

## Paketleme kararı: ortak `python3-kuzgun`

Çekirdek tek kopya olarak `python3-kuzgun` paketinde durur (`/usr/lib/python3/dist-packages/kuzgun`); `kuzgun` CLI paketi
ona bağlıdır ve CLI bağımlılıklarını (rich, prompt-toolkit, mcp…) ekler. Asistan `python3-kuzgun`'u yalnız **önerir**:
yoksa aynı OpenAI protokolünü konuşan küçük yerleşik istemciye (urllib, akışsız) düşer. Böylece

- CLI ile asistan aynı çekirdeği paylaşır, sürüm ayrışması olmaz, CLI güncellemesi asistanı da iyileştirir;
- asistan, Kuzgun'un lisansı seçilmeden de dağıtılabilir (Kuzgun kodu ISO'ya girmez);
- asistan CLI'nin ağır bağımlılıklarını çekmez.

`/usr/lib/angora` altına tek kopya gömmek reddedildi: CLI ayrı paket olarak kurulunca iki kopya oluşurdu.

`kuzgun-paketle.sh <KUZGUN_DEPOSU> <ÇIKTI>` iki .deb üretir; **`KUZGUN_LISANS` verilmeden çalışmaz.** `kur.sh` de çekirdeği
yalnız `KUZGUN_LISANS` varsa ISO'ya koyar. (Not: `python3-mcp` Debian trixie'de yoksa CLI paketi için ayrıca
paketlenmeli; doğrulanmadı.)

## Kısayol

Süper+Boşluk zaten Spotlight'ta (servis.py KWin betiği), bu yüzden asistan **Süper+K** kullanır; Ctrl+Süper+Boşluk
Emoji'de. Ayarlar → Klavye kısayol listesine eklendi. Siri'deki gibi Süper+Boşluk istenirse Spotlight'ın taşınması gerekir.

## Kurulum ve derleme

- `kur.sh <KÖK>`: `desktop/kur.sh` sonunda çağrılır (`angora-masaustu` paketi de aynı yolu izler, `paketle.sh` dizini kopyalar).
- `derle-llama.sh SÜRÜM SHA256 [MODELLER]`: llama-server'ı whisper.cpp ile aynı biçimde derler (CPU varyantları + Vulkan);
  çıktı `LLAMA_IKILI` ile `kur.sh`'a verilir. Henüz derlenmedi, sürüm/özet sabitlenmedi.
- Model: `angora-asistan model-indir` ya da Ayarlar → Kuzgun Asistan.

## Komutlar

```
angora-asistan goster|degistir|dinle|gizle     katman (hizmet kapalıysa D-Bus başlatır)
angora-asistan sor "wifi'yi kapat"             tek soru, yanıt JSON
angora-asistan durum                           bellek, model, arka uç
angora-asistan onizleme                        D-Bus/layer-shell olmadan pencere (geliştirme)
```

## Testler

```
python3 -m unittest discover -s desktop/asistan/testler -p "test_*.py"          # 28 test
KUZGUN_KAYNAK=yok python3 -m unittest discover -s desktop/asistan/testler ...    # Kuzgun çekirdeği olmadan
QT_QPA_PLATFORM=offscreen python3 desktop/asistan/testler/goruntu.py ÇIKTI [mdi.ttf]   # katman görüntüleri
QT_QPA_PLATFORM=offscreen python3 desktop/asistan/testler/goruntu_topla.py ÇIKTI [acik|koyu]   # plan ve geri alma
```

Kapsam: niyet/araç eşlemesi, onaysız tehlikeli işin çalışmaması, paket adı/silme yolu doğrulaması, sahte OpenAI
sunucusuyla uçtan uca (kuzgun.llm ve yedek istemci), modelin ilk istekte yüklenip boşta atılması, indirmenin özet
doğrulaması ve kaldığı yerden sürmesi, dilim değerleri ve birim dosyaları, ses lisans listesi, enerji kapısı.
