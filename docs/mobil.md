# AngoraOS Mobile

> **Karar (2026-11-15):** AngoraOS Mobile, **Debian 13 (trixie) + Droidian 101 donanım katmanı (Halium)** üzerine
> kurulur. Ekranı **phoc** (wlroots, Android'in ekran sürücüsüyle çalışan sürüm) yönetir, arayüz **Angora Kabuk**'un
> mobil hâlidir (PySide6 + QML, layer-shell). İlk aygıt **Lenovo Tab M10 FHD Plus (TB-X606F)**. Telefonlar aynı
> yapıyla gelir: aygıta özgü her şey ayrı bir "aygıt katmanında" durur, gerisi ortaktır.
>
> Bu belge eski AOSP planının (`mobile/README.md`) yerini alır.
>
> **Başka tablet/telefona taşıma:** aygıt profilleri (`distro/mobil/aygit/`: `x606f`, genel `halium-genel`, şablon
> `ornek`) ve adım adım rehber → [`docs/mobil-port.md`](mobil-port.md).

İşaretler: **[D]** doğrulandı (kaynak bağlantısı ya da bu gece yapılan ölçüm var) · **[V]** varsayım (tablette denenecek).

---

## 1. Tasarım hedefi: dokunmatik, iOS'taki kadar kolay

AngoraOS Mobile'ın arayüzü, iOS'un **etkileşim modelinden** ilham alır: kimse kılavuz okumadan kullanabilmeli.
Apple'ın adları, simgeleri, görselleri **kullanılmaz**; yalnız "nasıl davrandığı" örnek alınır. Görünüm AngoraOS'un
kendi tasarım dilidir (Tema.qml renkleri, Inter yazı tipi, Angora simgeleri).

| Etkileşim | Davranış |
|---|---|
| **Ana ekran** | Sayfalara bölünmüş uygulama simgesi ızgarası + altta sabit **dock** (4–6 uygulama). Sayfalar arası yatay kaydırma. Widget'lar ızgaraya yerleşebilir (masaüstündeki widget sistemi). |
| **Üstten çekme** | Sol/orta üst kenardan aşağı: **Bildirim Merkezi**. Sağ üst kenardan aşağı: **Denetim Merkezi** (Wi-Fi, Bluetooth, parlaklık, ses, döndürme kilidi, Rahatsız Etme). |
| **Alttan kaydırma** | Alttaki ince çizgiden yukarı kaydır → ana ekrana dön. Yukarı kaydırıp parmağı kısa süre bekletince → **uygulama değiştirici** (açık uygulamalar kart kart; yukarı atınca kapanır). Alt çizgide sağa/sola kaydırma → önceki/sonraki uygulama. |
| **Kilit ekranı** | Saat, tarih, bildirimler; yukarı kaydır → PIN tuş takımı (büyük tuşlar). Güç düğmesi ekranı kilitler. |
| **Arama** | Ana ekranda aşağı kaydırma → arama (masaüstündeki Spotlight paneli). |
| **Dokunma hedefleri** | En az 48×48 mantıksal piksel; satır yükseklikleri 52+; metin en az 15 px. Uzun basış = bağlam menüsü (simge düzenleme, widget ekleme). |
| **Ekran klavyesi** | Yazı alanına dokununca kendiliğinden açılır, kapanınca içerik yukarı kaymaz, klavye içeriği iter. Alan dışına dokununca, ana ekrana/değiştiriciye geçince iner (aynı uygulamaya dönünce geri gelir); sağ üstündeki hapla ya da aşağı kaydırarak gizlenir. Fiziksel klavye bağlıyken kendiliğinden açılmaz. Ayarlar > Klavye: Türkçe Q/F, English (US), renk, tuş biçimi, boyut, bölünmüş klavye, tuş sesi, titreşim (`desktop/angora/klavye_arka.py`). |
| **Gezinti** | Ayarlar > Gezinti: Hareketler (iPadOS ev çizgisi), üç düğme (Geri · Ana Ekran · Son Uygulamalar) ya da iki düğme (Geri + ev hapı); anında uygulanır (`kabuk/mobil/EvCubugu.qml`). Geri: klavyeyi/paneli kapatır, uygulamada Alt+← (wtype). |
| **Tek kabuk, uyarlanabilir yerleşim** | Aynı kabuk telefonda ve tablette çalışır. Mantıksal genişlik < 600 px → telefon düzeni (tek sütun, 4 sütunlu ızgara). ≥ 600 px → tablet düzeni (6 sütunlu ızgara, Denetim Merkezi kayan panel, uygulamalar yan yana açılabilir). Ekran döndüğünde düzen anında uyar. |

### Masaüstü kabuğundan neler kullanılır, neler yeniden yazılır

| Parça (desktop/…) | Mobilde | Not |
|---|---|---|
| `angora/*.py` (Sistem arka ucu: ayarlar, Wi-Fi, Bluetooth, ses, parlaklık, bildirim, konum, hesaplar) | **Aynen** | KWin/kscreen çağrıları mobilde boş geçer (aşağıda "KWin'e bağlı yerler"). |
| `qml/Angora/*` (Tema, Cam, düğmeler, listeler, Pencere) | **Aynen** + dokunmatik ölçek | `Tema.qml`'e dokunma boyu jetonları eklenir (aşağıda). `Bulanik.qml` KWin'siz zaten sessizce kapalı. |
| `kabuk/Bildirimler.qml` (bildirim balonları) | **Aynen** | Konum: üstte ortalı; kaydırarak kapatma eklenir. |
| `kabuk/Katman.qml` → Denetim Merkezi, Bildirim Merkezi, Spotlight, Wi-Fi/ses panelleri | **Parçalanıp yeniden kullanılır** | 1360 satırlık dosya panellere bölünür (`kabuk/panel/*.qml`); masaüstü ve mobil aynı panelleri çağırır. Mobilde açılış hareketi parmağı izler (sürükledikçe iner). |
| `kabuk/Katman.qml` → Launchpad (uygulama ızgarası) | **Temel alınır** | Mobil ana ekranın ızgarası Launchpad'den türer; sayfalama ve sürükle-bırak düzenleme eklenir. |
| `kabuk/Widget*.qml`, `kabuk/widget/*` | **Aynen** | Ana ekranda ızgara hücresine yerleşir. |
| `kabuk/SesGosterge.qml`, `KonumIzni.qml`, `ErisimKatmani.qml` | **Aynen** | |
| `uygulamalar/kilit` (kilit ekranı) | **Uyarlanır** | PIN tuş takımı + kaydırma; parola yerine 4–6 haneli kod. |
| `uygulamalar/*` (Ayarlar, Dosyalar, Müzik, Notlar…) | **Aynen**, uyarlanabilir yerleşim | `Pencere.qml` dar ekranda kenar çubuğunu "geri" düğmeli tek sütun gezinmeye çevirir. |
| `kabuk/UstCubuk.qml` (menü çubuğu, uygulama menüleri) | **Kullanılmaz** | Yerine `DurumCubugu.qml`: saat, pil, Wi-Fi, çekmeceleri açan dokunma alanları. |
| `kabuk/Dock.qml` (büyütmeli dock, küçültülen pencereler) | **Kullanılmaz** | Mobil dock ana ekranın parçası, büyütme yok. |
| `kabuk/Masaustu.qml` (masaüstü simgeleri, sağ tık) | **Kullanılmaz** | Duvar kâğıdı katmanı alınır. |
| `kabuk/EkranKucukResim.qml`, `kwin/*` (KWin betikleri, çerçeve, bulanıklık) | **Kullanılmaz** | phoc'ta KWin yok. |
| **Yeni** `kabuk/mobil/MobilKabuk.qml` | Yazılacak | Kökte telefon/tablet kararını verir, katmanları kurar. |
| **Yeni** `AnaEkran.qml`, `DurumCubugu.qml`, `EvCizgisi.qml` (alt kenar hareketi), `UstCekmece.qml`, `UygulamaDegistirici.qml`, `KilitEkrani.qml` | Yazılacak | Hepsi layer-shell pencereleri (masaüstündeki gibi). |
| **Yeni** pencere listesi (wlr-foreign-toplevel) | Yazılacak | Masaüstünde açık pencereler KWin betiğinden gelir; phoc'ta standart `zwlr_foreign_toplevel_manager_v1` protokolüyle (etkinleştir/kapat). Küçük bir C++ QML eklentisi ya da Python (pywayland) yardımcı. |

---

## 2. Mimari

```
┌──────────────────────────────────────────────────────────────────────────┐
│ Angora Mobil Kabuk (PySide6 + QML, layer-shell) · Angora uygulamaları     │  ORTAK
│ squeekboard (ekran klavyesi) · Waydroid (Android uygulamaları, sonra)     │  (telefon + tablet)
├──────────────────────────────────────────────────────────────────────────┤
│ phoc: Wayland bileşik pencere yöneticisi (wlroots 0.17 + hwcomposer ucu)   │
├──────────────────────────────────────────────────────────────────────────┤
│ Debian 13 trixie (Qt 6.8.2, PySide6 6.8.2 — masaüstüyle AYNI paketler)    │
│ + Droidian 101: libhybris, lxc-android, gbinder, ses/Bluetooth/ağ köprüleri│
├──────────────────────────────────────────────────────────────────────────┤
│ Halium: initramfs (açılış), Android "system" görüntüsü (GSI, kap içinde)  │
├──────────────────────────────────────────────────────────────────────────┤
│ AYGIT KATMANI  distro/mobil/aygit/<aygıt>/                               │  AYGITA ÖZGÜ
│   satıcı çekirdeği (boot.img'den), /vendor (Android sürücüleri),         │
│   udev kuralları, Wi-Fi açma, ekran ölçeği/yönü, cmdline                 │
└──────────────────────────────────────────────────────────────────────────┘
```

- **Neden Android sürücüleri?** Ucuz telefon/tabletlerin ekran kartı (bu tablette PowerVR GE8320), Wi-Fi, ses,
  kamera sürücüleri yalnız Android için kapalı kaynak olarak gelir. **libhybris** bu Android kütüphanelerini
  normal Linux (glibc) programlarından kullanılabilir yapar; Android'in donanım hizmetleri küçük bir **LXC kabında**
  çalışır, kullanıcı hiç görmez. [D: [libhybris](https://github.com/libhybris/libhybris), [Droidian](https://docs.droidian.org/)]
- **Telefonlara genelleme:** Droidian'ın Halium 9+ (Android 9 ve üstü) desteklediği her aygıt aday. Yeni aygıt =
  `aygit/<ad>/aygit.conf` + `kok/` + o aygıtın çekirdeği. Telefon için ek paket: `adaptation-hybris-api<NN>-phone`
  (oFono ile arama/SMS, Droidian'da hazır). [D: [Droidian porting](https://docs.droidian.org/docs/porting/)]
- **Paket paylaşımı:** Debian trixie tabanı masaüstüyle aynı (Qt 6.8.2, PySide6 6.8.2.1, layer-shell-qt 6.3.4 —
  Droidian 101 anlık görüntüsünde ölçüldü [D]). Bugün kabuk `distro/mobil/kabuk-kur.sh` ile kopyalanıyor; sonraki
  adım `angora-masaustu` paketini ikiye bölmek: `angora-kabuk-ortak` (Architecture: all — Python, QML, simgeler) ve
  `angora-masaustu-kwin` (amd64 — KWin eklentileri). Mobil görüntü ortak paketi apt ile alır, güncellemeler tek yerden.

### Açılış zinciri (X606F)

1. Lenovo önyükleyicisi (LK) `boot` bölümünü yükler: **satıcı çekirdeği 4.9.117** (Ubuntu Touch boot.img'inden aynen
   alınır) + **Angora initramfs'i** (Droidian'ın genel Halium initramfs'i + 3 küçük yama, `initramfs.sh`).
2. initramfs `userdata` bölümünü bağlar, **`/userdata/angora/rootfs.img`** varsa onu kök yapar (yama 1).
   Ubuntu Touch'ın `/userdata/ubuntu.img`'i ve Android verisi dokunulmadan yerinde kalır (yama 2:
   bizim Android verimiz `/userdata/angora/android-data`).
3. Kök içindeki Android system görüntüsü (`/var/lib/lxc/android/android-rootfs.img`, Droidian `android-system-gsi-29`)
   bağlanır, `lxc@android` Android donanım hizmetlerini başlatır (hwcomposer, ses, Wi-Fi…).
4. `angora-mobil.service` → `phoc` (hwcomposer ile ekrana çizer) → `mobil-ici` → squeekboard + **Angora Kabuk**.

---

## 3. Karar kaydı

### Seçilen: Droidian 101 (Debian trixie) + Halium + phoc

| Gerekçe | Kanıt |
|---|---|
| Debian trixie tabanlı, bakımı sürüyor | Droidian üretim deposu `trixie` dalı 12 Kasım 2026'da güncellenmiş; "101" anlık görüntüsü 23 Ekim 2026 [D: production.repo.droidian.org/dists/trixie/Release, releases.droidian.org/snapshots/current/dists/rolling/droidian-current] |
| Android 10 (API 29) ve Android 9 (API 28) satıcıları destekleniyor | `adaptation-hybris-api29`, `android-system-gsi-29`, `droidian-quirks-api29` (ve 28) paketleri depoda [D]. Droidian görüntü belgesi: "Android 10 vendor: api29" [D: [droidian-images/droidian](https://github.com/droidian-images/droidian)] |
| Masaüstüyle aynı Qt/PySide6 | Anlık görüntüde Qt 6.8.2, PySide6 6.8.2.1, layer-shell-qt 6.3.4, Android GPU için GLES derlemesi `libqt6gui6-gles` [D] |
| layer-shell destekleyen, Android ekran sürücüsüyle çalışan bileşik pencere yöneticisi hazır | `phoc 0.47` → `libwlroots12a 0.17.4` (libhybris + libdroid bağımlı, hwcomposer arka ucu); `wayfire 0.9` aynı wlroots'la [D: paket bağımlılıkları]. Ortam değişkenleri `WLR_BACKENDS=hwcomposer,libinput`, `EGL_PLATFORM=hwcomposer` [D: phosh-config-hwcomposer paketi] |
| Eski çekirdekte çalışıyor | Droidian'ın resmî aygıtları arasında 4.x çekirdekli Halium 9/10 aygıtları var (ör. Volla Phone); trixie'nin systemd 257'si 4.9'da "eski çekirdek" uyarısıyla çalışır, sınır 258'de 5.4'e çıkıyor [D: [LWN systemd 257](https://lwn.net/Articles/1001657), [systemd 258](https://linuxiac.com/systemd-258-drops-cgroup-v1-raises-kernel-baseline-to-5-4/)] |

**Önemli sonuç:** Bu tablet için **Debian 13 son durak**. Debian 14'ün systemd'si (258+) en az Linux 5.4 istiyor;
X606F'nin satıcı çekirdeği 4.9. Uzun vadede ya Droidian trixie çizgisinde kalınır ya da (yeni telefonlar için)
5.4+ çekirdekli aygıtlar seçilir.

### KWin mi, phoc/wlroots mu? (dürüst değerlendirme)

| | KWin (masaüstünde kullandığımız) | phoc (wlroots + hwcomposer) | Wayfire |
|---|---|---|---|
| Android ekran sürücüsü (hwcomposer) | **Yok.** KWin'in hwcomposer arka ucu 2020-21'de kaldırıldı; Plasma Mobile Halium desteğini bıraktı [D: [KWin MR 551 "Drop hwcomposer backend"](https://invent.kde.org/plasma/kwin/-/merge_requests/551)]. Droidian'daki Plasma Mobile bile KWin değil **Wayfire** üstünde çalışıyor [D: [Droidian GUI belgesi](https://docs.droidian.org/docs/gui/)] | **Var** (Droidian'ın varsayılanı, en çok denenen) | Var (Droidian'ın deneysel Plasma Mobile'ı) |
| layer-shell (kabuğumuzun temeli) | Var | Var (Phosh tümüyle layer-shell istemcisi) | Var |
| Ekran klavyesi (input-method-v2) | Var | Var (squeekboard) | Var |
| Pencere listesi | KWin betiği (bugünkü kabuk) | wlr-foreign-toplevel (yazılacak) | wlr-foreign-toplevel |
| Dokunmatik hareketler | — | Yok (kabuk kendisi yapar) | Yapılandırılabilir |
| Bulanık cam | Var | Yok (opak paneller) | Eklentiyle |

**Seçim: phoc.** KWin bu donanımda çalıştırılamaz (sürücü yolu yok); Wayfire yedek seçenek olarak duruyor (değişim
`mobil-oturum`'da tek satır). Kabuk layer-shell kullandığı için ikisinde de çalışır.

### Reddedilenler

- **Ubuntu Touch / Lomiri (eylülde denediğimiz):** Ubuntu tabanı (Debian değil), arayüz Lomiri/Mir — kabuğumuz
  çalışmaz, paketlerimizi paylaşamaz. Yine de X606F donanım bilgisinin kaynağı onun topluluk portu
  [D: [UBports x606 portu](https://gitlab.com/ubports/porting/community-ports/android9/lenovo-tab-m10-fhd-plus/lenovo-x606),
  [Noble güncellemesi](https://gitlab.com/aminesedki/lenovo-x606)].
- **AOSP çatalı (`mobile/README.md`):** Linux değil, Debian paketlerimizi ve kabuğumuzu kullanamaz.
- **Ana hat (mainline) Linux / postmarketOS:** MT6765'in ekran ve PowerVR GPU'su için ana hat sürücü yok →
  hızlandırmasız, yavaş bir ekran. [V: 2026 itibarıyla MT6765 ana hat desteği deneysel]
- **Debian + kendi libhybris derlememiz:** Droidian'ın yaptığı işin (wlroots yamaları, ses/Bluetooth köprüleri,
  quirk paketleri) kopyası olur; bakım yükü bize kalır.

---

## 4. X606F planı

| Bilgi | Değer |
|---|---|
| Aygıt | Lenovo TB-X606F, kod adı `achilles6_row_wifi`, MediaTek MT6765 (Helio P22T), PowerVR GE8320 [D] |
| Bölümler | A-only; `boot` 32 MiB [D: Noble portu deviceinfo]; eMMC donanım yazma koruması: `boot`/`system` Linux'tan yazılamaz (dd "başarılı" der ama yazmaz) → **fastboot** ya da **SP Flash Tool** [D: eylül notları] |
| Çekirdek | 4.9.117, Halium 9 dalı, binderfs yok [D: eylül notları]; kaynak: [ykms/kernel-lenovo-x606 (halium-9.0, "Ubuntu Touch 24.04 requirements")](https://gitlab.com/ykms/kernel-lenovo-x606) |
| Satıcı (vendor) | **[V]** Notlar "Android 10" diyor, ama topluluk portları Android 9'a düşürmeyi şart koşuyor. Yarın `/vendor/build.prop` okunur → `API=28` ya da `29`. |
| Lenovo tuzakları | (1) LK komut satırına `init=/bin/false` ekler → initramfs yaması [D: [Noble portu "Lenovo sentinel"](https://gitlab.com/ykms/lenovo-x606/-/commit/5d57988a0186026b04339198ae1af84f30baf9b3)]. (2) LK başlıkta `second_addr` dolu ister → boot.img sıfırdan değil, çalışan görüntüden üretilir (`bootimg.py` başlığı aynen korur) [D: [Noble portu](https://gitlab.com/ykms/lenovo-x606/-/commit/5eb69517c386608eca8da261c7d22f63169e889f)]. (3) `systempart=` cmdline'dan çıkarılır [D: eylül notları] |
| Wi-Fi | `/dev/wmtWifi`'ye `1` yazılır (`angora-mtk-wifi.service`) [D: Noble portu] |
| Ses | Eylülde `module-droid-card-30` çöktü, `-28` çalıştı [D]. Droidian api29 `pulseaudio-modules-droid-jb2q` kullanıyor [V: bu tablette davranışı] |
| Ekran | Dikey 1200×1920 [D]; phoc ölçeği 2 (mantıksal 600×960) ile başlanır [V] |

### Yapılacaklar sırası

1. **Yarın:** bilgi topla + yedek + ilk açılış denemesi (bölüm 6). Hedef: phoc ekrana bir şey çiziyor, kabuk açılıyor.
2. Ekran, dokunmatik, Wi-Fi, ses, pil, uyku tek tek denetlenir; aygıt katmanı düzeltilir.
3. Mobil kabuk (bölüm 7) — önce ana ekran + alt kenar hareketi + Denetim Merkezi.
4. `angora-masaustu` paketinin bölünmesi (ortak paket), Angora deposuna arm64 dalı.
5. Kurulum: rootfs + boot.img'i tek seferde yazan "AngoraOS Mobile Yükleyici" (Windows, NitroDrop gibi sade).
6. Waydroid (Android uygulamaları) — cmdline'da binder aygıtları şimdiden hazır.

---

## 5. Derleme ortamı ve bu gecenin sonuçları

Her şey **derleme kapsayıcısı** içinde, **`/root/mobil`** altında (ISO derlemesinin `/root/iso`, `/root/k`, `/root/scx`
dizinlerine dokunulmaz).

| Dosya | Görev |
|---|---|
| `distro/mobil/derle.sh <aygıt> [ozgun_boot.img]` | Hepsini sırayla çalıştırır |
| `distro/mobil/rootfs.sh` | mmdebstrap ile arm64 kök dosya sistemi (Droidian 101 anlık görüntüsü, imzalı) |
| `distro/mobil/ozellestir.sh` | Kullanıcı, dil, oturum, aygıt katmanı, depo ayarı (mmdebstrap kancası) |
| `distro/mobil/kabuk-kur.sh` | Angora Kabuk + uygulamalar (masaüstü `kur.sh`'ın mimariden bağımsız kısmı) |
| `distro/mobil/imaj.sh` | `rootfs.img` (ext4, mke2fs -d; döngü aygıtı gerekmez) + `.gz` + sha256 |
| `distro/mobil/initramfs.sh` | Droidian initramfs + Angora yamaları (ek cpio arşivi; özgün arşiv açılmaz) |
| `distro/mobil/bootimg.py` | boot.img aç / paketle / cmdline düzenle (başlık v0–v2) |
| `distro/mobil/boot-hazirla.sh` | Çalışan boot.img + Angora initramfs + yeni cmdline → `angora-boot.img` |
| `distro/mobil/oturum/` | `angora-mobil.service`, `mobil-oturum` (phoc), `mobil-ici` (klavye + kabuk) |
| `distro/mobil/aygit/x606f/` | `aygit.conf` (API, cmdline, ekran, bölüm boyu) + `kok/` (udev, Wi-Fi, güç düğmesi) |

**arm64 çalıştırma (binfmt):** LXC yetkisiz olduğu için qemu kaydı **ana makinede** yapılır; kalıcı değildir
(ana makine yeniden başlayınca silinir, yeniden başlatma gerekmez). 15 Kasım gecesi yapıldı:

```sh
# Ana makinede (paket kurmaz, yalnız çalışma anı kaydı; "F" = yorumlayıcı kayıt anında açılır,
# böylece kapların içinde de çalışır)
mkdir -p /usr/local/lib/angora-mobil
cp <kapsayıcı_kökü>/usr/bin/qemu-aarch64 /usr/local/lib/angora-mobil/qemu-aarch64-static
printf '%s' ':qemu-aarch64:M::\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xb7\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:/usr/local/lib/angora-mobil/qemu-aarch64-static:FP' > /proc/sys/fs/binfmt_misc/register
# Kaldırmak için:  echo -1 > /proc/sys/fs/binfmt_misc/qemu-aarch64
```

**Bu gece doğrulananlar:** _(derleme bitince güncellenir — bkz. bölüm 5.1)_

### 5.1 Derleme sonucu

<!-- DERLEME-SONUCU -->

---

## 6. Yarın tablette deneme

Amaç: Ubuntu Touch'ı **silmeden**, AngoraOS Mobile'ı yanına koyup bir kez açmak. Her adımın sonunda "ne
görmelisin" yazıyor; görmezsen dur, bir sonrakine geçme.

**Altın kurallar**
- Tableti **duvar şarjından** besle; bilgisayarın USB'si yalnız veri için (bu bilgisayarın USB'si gürültülü).
- `adb` ve `fastboot` komutları **PowerShell**'de çalıştırılır (Git Bash yolları bozuyor).
- Bölüm yazma yalnız iki yoldan: `fastboot` ya da SP Flash Tool. Linux'tan `dd` ile `boot`a yazmak **işe yaramaz**.
- Yazdığın her şeyi geri **okuyup** sha256 ile karşılaştır.

### Adım 0 — Hazırlık (bilgisayar)
- `C:\AngoraMobil\` klasörü aç. İçine `yedek\` ve `yeni\` klasörleri.
- `adb version` ve `fastboot --version` çalışıyor olmalı.
- Ne görmelisin: iki komut da sürüm yazar.

### Adım 1 — Tableti tanı ve yedek al (Ubuntu Touch açıkken) — **yazma yok, yalnız okuma**
Tablet Ubuntu Touch'ta açık, USB takılı. PowerShell:

```powershell
adb devices                                   # tablet listede görünmeli
adb shell "grep -E 'ro.vendor.build.version.(sdk|release)|ro.product.vendor.device' /vendor/build.prop"
adb shell "df -h /userdata; cat /proc/cmdline"
adb shell "sudo mkdir -p /userdata/yedek && for p in boot recovery dtbo vbmeta lk; do sudo dd if=/dev/disk/by-partlabel/`$p of=/userdata/yedek/`$p.img bs=1M 2>/dev/null; done; sudo sha256sum /userdata/yedek/*.img"
adb pull /userdata/yedek C:\AngoraMobil\yedek
```
(`sudo` parola sorarsa Ubuntu Touch kilit kodunu yaz.) Ardından bilgisayarda:
`Get-FileHash C:\AngoraMobil\yedek\yedek\*.img -Algorithm SHA256` → tablettekilerle aynı olmalı.

Ne görmelisin:
- `ro.vendor.build.version.sdk=29` (Android 10) ya da `=28` (Android 9). **Bu sayıyı not et** — derleme ona göre.
- `/userdata`'da en az **8 GB boş** yer.
- `boot.img` yaklaşık 32 MB. Bu dosya **geri dönüş anahtarın**: iki ayrı yere kopyala (ör. bir de USB belleğe).

### Adım 2 — AngoraOS boot.img'ini üret (Claude yapar, sen yalnız onaylarsın)
`boot.img` yedeği LXC'ye gönderilir, `derle.sh` çalışır:

```sh
# derleme kapsayıcısı:  (vendor 28 çıktıysa önce: API=28 ADIMLAR="rootfs imaj initramfs" derle.sh x606f)
ADIMLAR=boot bash /root/mobil/repo/distro/mobil/derle.sh x606f /root/mobil/yedek/boot.img
```
Çıktı: `angora-boot.img`, `ozgun-boot.img` (yedeğin kopyası), `rootfs.img.gz` ve sha256 dosyaları →
`C:\AngoraMobil\yeni\`'ye indirilir. Araç önce yedeği **bayt bayt aynı** yeniden üretebildiğini denetler;
üretemezse durur [D: araç v0/v1/v2 deneme görüntüleriyle doğrulandı; gerçek görüntüyle V].

### Adım 3 — Kök dosya sistemini tablete koy (Ubuntu Touch açıkken)

```powershell
adb push C:\AngoraMobil\yeni\rootfs.img.gz /home/phablet/
adb shell "sudo mkdir -p /userdata/angora && gunzip -c /home/phablet/rootfs.img.gz | sudo tee /userdata/angora/rootfs.img >/dev/null && sudo sha256sum /userdata/angora/rootfs.img && rm /home/phablet/rootfs.img.gz"
```
Ne görmelisin: yazdırılan sha256, `rootfs.img.sha256` dosyasındakiyle **aynı**. (Ubuntu Touch'ın
`ubuntu.img`'ine dokunulmadı; Ubuntu Touch hâlâ açılır.)

### Adım 4 — Önce yazmadan dene (`fastboot boot`)
Bu yöntem `boot` bölümüne **hiçbir şey yazmaz**; tablet yalnız bir kez AngoraOS ile açılır, yeniden başlayınca
Ubuntu Touch'a döner.

```powershell
adb reboot bootloader                          # ekranda FASTBOOT yazısı
fastboot devices                               # görünmüyorsa: MTK sürücü ayarı (VID_0E8D&PID_201C → Android Bootloader Interface)
fastboot boot C:\AngoraMobil\yeni\angora-boot.img
```
- "unknown command" / "not supported" derse → Lenovo önyükleyicisi bunu desteklemiyor [V]; Adım 5'e geç.
- Ne görmelisin: Lenovo logosu → bir süre siyah ekran (ilk açılış 1–3 dk) → AngoraOS arayüzü.

### Adım 5 — (Gerekirse) boot bölümüne yaz

```powershell
fastboot flash boot C:\AngoraMobil\yeni\angora-boot.img
fastboot reboot
```
Fastboot olmazsa: **SP Flash Tool v5.1912** → "Download Only", yalnız `boot` işaretli, preloader işaretsiz,
`Checksum.ini` yeniden adlandırılmış (eylüldeki gibi).

### Adım 6 — Açıldı mı?
- **Arayüz geldi:** dokun, kaydır, Ayarlar'ı aç; Wi-Fi'ye bağlanmayı dene. Ne çalışıyor, ne çalışmıyor not al.
- **3 dakikadan uzun siyah ekran:** USB ile bilgisayara bağlı kalsın. Droidian USB ağı açar:
  `ssh angora@10.15.19.82` (parola `1234`). Windows yeni bir "ağ bağdaştırıcısı" (RNDIS) görmeli [V].
  Bağlanınca: `journalctl -b > /home/angora/gunluk.txt; dmesg > /home/angora/dmesg.txt` → Claude'a ver.
- **Lenovo logosunda takılı / sürekli yeniden başlıyor:** Adım 7.

### Adım 7 — Geri dönüş (her durumda çalışır)
- Adım 4'le açtıysan: **uzun basıp yeniden başlat** → Ubuntu Touch geri gelir. Başka bir şey gerekmez.
- Adım 5'le yazdıysan: Güç + Ses Kısma ile fastboot'a gir (ya da `adb reboot bootloader`), sonra
  ```powershell
  fastboot flash boot C:\AngoraMobil\yedek\yedek\boot.img
  fastboot reboot
  ```
  Ubuntu Touch eskisi gibi açılır (kök dosya sistemi ve verisi hiç değişmedi).
- Fastboot'a da girilemiyorsa: SP Flash Tool ile **yedekteki boot.img** (Adım 5'teki ayarlarla).
- Yazdıktan sonra doğrula: Ubuntu Touch açılınca
  `adb shell "sudo dd if=/dev/disk/by-partlabel/boot bs=1M 2>/dev/null | head -c <boyut> | sha256sum"` → yedeğinkiyle aynı.
- AngoraOS'u tamamen kaldırmak: Ubuntu Touch'ta `sudo rm -rf /userdata/angora`.

| Adım | Durum |
|---|---|
| Okuma ile yedek (dd okuma çalışır, yazma korumalı) | [D: eylül notları] |
| `fastboot boot` desteği | [V] |
| `fastboot flash boot` | [D: eylül notları] |
| initramfs'in `angora/rootfs.img`'i bulması | [V: yama betikte doğrulandı, tablette denenmedi] |
| İlk açılışta ekran görüntüsü | [V] |
| USB ağı 10.15.19.82 | [V: Droidian varsayılanı] |

---

## 7. Tablet kipi: kabukta neler değişmeli

Bugünkü kabuk fare + klavye için tasarlandı. Mobil kabuğun (bölüm 1) ilk adımları ve dokunulacak dosyalar:

| Konu | Dosya | Yapılacak |
|---|---|---|
| Kip bilgisi | `angora/servis.py` (Sistem), `angora/calistir.py` | `ANGORA_MOBIL=1` (oturum zaten veriyor) → QML'e `Sistem.mobil`, `Sistem.genis` (mantıksal genişlik ≥ 600). `calistir.py` kabuk için `kabuk/mobil/MobilKabuk.qml`'i yükler. |
| Dokunma boyları | `qml/Angora/Tema.qml` | `dokunma: mobil ? 48 : 28`, `satir: mobil ? 52 : 32`, `yaziTaban: mobil ? 15 : 13` jetonları; düğme/liste bileşenleri bunları kullanır. |
| Ölçek ve yön | `/etc/angora/phoc.ini` (aygit.conf), `kabuk/mobil/MobilKabuk.qml` | phoc tam sayı ölçek (2) ile başla; Qt `Screen.orientation` ile düzen değişir. Döndürme: `iio-sensor-proxy` (Droidian'da `hadess-sensorfw-proxy`) + `wlr-randr --transform` [V]. Döndürme kilidi Denetim Merkezi'nde. |
| Ekran klavyesi | `oturum/mobil-ici`, `ozellestir.sh` | squeekboard + `screen-keyboard-enabled` (yapıldı). Qt tarafı `QT_IM_MODULE=textinputv3` + `qt6-text-input-v3` (yapıldı). Kabuğun arama alanları `Katman.qml`'de klavye açılınca yukarı kaymalı. |
| Hareketler | Yeni `kabuk/mobil/EvCizgisi.qml`, `UstCekmece.qml` | Kenarlarda ince layer-shell şeritleri (alt 16 px, üst 24 px) `DragHandler` ile parmağı izler. Masaüstündeki `kwin/betik/hareketler.qml` kullanılmaz. |
| Pencere listesi | Yeni yardımcı (wlr-foreign-toplevel) | `Sistem.pencereler` aynı biçimde (id, sinif, ad, etkin) doldurulur → Dock/uygulama değiştirici değişmeden çalışır. |
| KWin'e bağlı yerler | `angora/servis.py` (`_kwin_betigi_yukle`, `_hareketleri_kur`, `_kwin_yenile`, kscreen-doctor), `angora/ekran_arka.py` | `ANGORA_MOBIL` iken atlanır (şimdi D-Bus hatası verip geçiyorlar; zararsız ama günlüğü kirletir). Ekran ayarı `wlr-randr` ile. |
| Uygulama pencereleri | `qml/Angora/Pencere.qml` | Dar ekranda kenar çubuğu → tek sütun + geri düğmesi; başlık çubuğundaki trafik ışıkları gizlenir (phoc pencereleri zaten tam ekran açar: `auto-maximize`, yapıldı). |
| Güç düğmesi | `aygit/x606f/kok/etc/systemd/logind.conf.d/` (yapıldı) + kabuk | logind kısa basışı yok sayar; kabuk evdev'den `KEY_POWER`'ı dinleyip ekranı kapatır + kilitler. |

Bu gece kabuk koduna dokunulmadı: amaç önce masaüstü kabuğunun phoc üstünde **olduğu gibi** açıldığını görmek
(layer-shell + hybris EGL zincirinin kanıtı). Değişiklikler o kanıttan sonra.

---

## 8. Riskler

| Risk | Etki | Önlem |
|---|---|---|
| Satıcı sürümü 28/29 yanlış seçilir | Android kabı açılmaz, ekran gelmez | Adım 1'de `/vendor/build.prop`; yanlışsa `API=28` ile yeniden derleme (~1 saat) |
| Ubuntu Touch çekirdeğinde Droidian/systemd 257'nin istediği bir seçenek kapalı | Açılış yarıda kalır | SSH ile günlük; gerekirse çekirdeği [ykms/kernel-lenovo-x606](https://gitlab.com/ykms/kernel-lenovo-x606)'dan Droidian ayarlarıyla derlemek (Python 2'li eski araç zinciri gerekir) |
| cgroup v1 (`systemd.unified_cgroup_hierarchy=0`) Droidian'da sorun çıkarır | Hizmetler başlamaz | `aygit.conf`'tan iki parametreyi çıkarıp yeni boot.img (tek komut) |
| boot.img 32 MiB'a sığmaz (initramfs ~17 MB + çekirdek) | Üretim durur (araç sınırı denetler) | initramfs'teki şifreleme ekranı (`minienv`, ~20 MB açık) çıkarılır |
| `fastboot boot` desteklenmez | Yazmadan deneme yapılamaz | `fastboot flash boot` + yedekle geri dönüş |
| PowerVR + libhybris + Qt GLES çizim hataları (Noble portunda çizgi hatası görüldü) | Arayüzde bozukluk | `QT_QUICK_BACKEND=software` ile karşılaştırma; Droidian quirk'leri |
| Ses modülü çökmesi (eylülde card-30) | Ses yok | Droidian jb2q modülü; olmazsa eylüldeki card-28 ayarı aygıt katmanına |
| LayerShellQt'nin istediği layer-shell sürümü ile phoc'unki uyuşmaz | Kabuk pencereleri açılmaz | [V] Wayfire'ı denemek; gerekirse sürüm yaması |
| Ubuntu Touch ile Android verisinin karışması | Ubuntu Touch'ta Wi-Fi/ses ayarları bozulur | initramfs yaması 2: ayrı `android-data` [D: betikte] |
| Droidian'ın kendi markası (açılış teması, `droidian-branding`) görünür | Kimlik karışık | Sonraki derlemede Angora Plymouth teması ve `os-release` (distro/plymouth, distro/branding) |

---

## 9. Kaynaklar

- Droidian belgeleri: <https://docs.droidian.org/>, GUI seçimi <https://docs.droidian.org/docs/gui/>, port <https://docs.droidian.org/docs/porting/>, sürümler <https://docs.droidian.org/docs/versions/>
- Droidian depoları: <https://production.repo.droidian.org/dists/trixie/Release>, anlık görüntü <http://releases.droidian.org/snapshots/101.20261023/dists/rolling/Release>
- Droidian görüntü tarifleri: <https://github.com/droidian-images/droidian>, <https://github.com/droidian-releng/rootfs-templates>
- Droidian initramfs: <https://github.com/droidian/initramfs-tools-halium> (`scripts/halium`, `identify_file_layout`)
- libhybris: <https://github.com/libhybris/libhybris> · Halium: <https://halium.org/>
- KWin hwcomposer arka ucunun kaldırılması: <https://invent.kde.org/plasma/kwin/-/merge_requests/551>
- systemd 257/258 çekirdek sınırı: <https://lwn.net/Articles/1001657>, <https://linuxiac.com/systemd-258-drops-cgroup-v1-raises-kernel-baseline-to-5-4/>
- X606 Ubuntu Touch portları: <https://gitlab.com/ubports/porting/community-ports/android9/lenovo-tab-m10-fhd-plus/lenovo-x606>, Noble: <https://gitlab.com/aminesedki/lenovo-x606>, <https://gitlab.com/ykms/lenovo-x606> (Lenovo `init=/bin/false` ve `second_addr` düzeltmeleri), çekirdek <https://gitlab.com/ykms/kernel-lenovo-x606>
- UBports forumu (X606, Android 9 düşürme deneyimleri): <https://forums.ubports.com/topic/9912/can-t-boot-with-my-lenovo-tab-m10-fhd-plus-x606f?page=2>

---

## 10. Angora Kurtarma ve Donanım Testi

Tablet açılmazsa, güncelleme yüklemek ya da donanımı denemek için kendi kurtarma sistemimiz. Lenovo'nun
recovery bölümüne yazılır (stok recovery'nin yerine); AngoraOS'un kendisi `boot` bölümünde kalır, ikisi ayrıdır.

### Nasıl açılır
| Yol | Nasıl |
|---|---|
| Sistemden | Donanım Testi → **Kurtarmada Test Et** (test ekranıyla açılır) ya da uçbirimde `sudo systemctl reboot --reboot-argument=recovery` |
| Tuşlarla | Tablet kapalıyken **Güç + Ses Açma** basılı tutulur, önyükleyici menüsünden Recovery seçilir (Lenovo/MTK; X606F'te henüz denenmedi) |
| Kendiliğinden | Sistem art arda 3 kez açılamazsa (bkz. "Başarısız açılış sayacı"); ana ekranda kırmızı bir not çıkar |

### Ekranlar (dokunarak ya da tuşlarla: Ses +/− seçer, Güç onaylar; ilk tuş yalnız seçimi gösterir)
- **Sistemi Başlat**, **Kapat**, **Fastboot'a Geç** (yazılım yüklemek için bilgisayar bağlantısı)
- **Güncelleme Yükle**: `.angora` paketi önce imza, sonra aygıt, en son sha256 denetlenir; biri tutmazsa hiçbir şeye
  dokunulmaz. Kişisel veriler yeni sürüme taşınır, eski sistem `rootfs.img.onceki` olarak saklanır →
  aynı ekranda **Önceki sürüme dön**.
- **Sistemi Onar**: diski denetle ve onar (e2fsck: dahili bellek + AngoraOS sistem dosyası), ana ekran/kabuk
  ayarlarını sıfırla (eski ayarlar `~/.config/*.yedek-<tarih>` olarak kalır).
- **Yedekle ve Geri Yükle**: kişisel dosyalar ve ayarlar `angora/yedekler/*.tar.gz`; geri yüklemeden önce o anki
  durum ayrıca yedeklenir. Bilgisayardan da indirilebilir/yüklenebilir.
- **Fabrika Ayarları** (iki adımlı onay). **Silinen:** ev klasörü (`/home/angora`, `/etc/skel`'den yeniden
  oluşur), kayıtlı Wi-Fi ağları, Bluetooth eşleşmeleri, `/var/lib/angora` ayarları, günlükler, Android uygulama
  verileri (`/userdata/angora/android-data` boşaltılır), açılış sayacı; kullanıcı parolası **1234** olur.
  **Kalan:** AngoraOS sistemi (`rootfs.img`) ve önceki sürümü, `angora/yedekler` içindeki yedekler,
  `angora/guncelleme` içindeki paketler, Ubuntu Touch gibi `/userdata`'daki başka her şey.
- **Donanım Testi**: dokunmatik (16×10 ızgara + çoklu dokunma), ekran renkleri, ekran ışığı, tuşlar (güç
  dahil), titreşim, pil ve şarj, USB. Ses, mikrofon, algılayıcılar, Wi-Fi/Bluetooth Android donanım katmanı
  ister: onlar sistemdeki **Donanım Testi** uygulamasında.
- **Günlükler**: önceki açılışlardan saklanan çekirdek kayıtları (pstore, `/var/lib/systemd/pstore`), şu anki
  pstore, son açılışın sistem günlüğü (kalıcı günlük varsa), kurtarma ve işlem geçmişi.
- **Pil**, **Bilgisayar Bağlantısı** (USB ağı, adres ekranda).

### Bilgisayardan (USB kablosu)
Tablet USB ağı açar: **tablet 10.15.19.82**, bilgisayar kendiliğinden 10.15.19.100–254 arası adres alır.
- Tarayıcı: `http://10.15.19.82` → durum, güncelleme gönder, yedek indir/yükle, günlükler, `ekran.png`.
- SSH: `ssh root@10.15.19.82` (anahtar: sistemdeki `~angora/.ssh/authorized_keys` ve
  `/userdata/angora/kurtarma/authorized_keys`; parola ile giriş yok). SFTP de çalışır.
- Telnet: `telnet 10.15.19.82` (parolasız kök kabuk; yalnız USB kablosundan erişilir — kablo çekilince kapanır).
- İşlemler kabukta da çalışır: `/usr/lib/kurtarma/islem.sh <komut>` (yedek-al, disk-onar, guncelle <paket>…).

### Güncelleme paketi (`.angora`)
Düz tar: `bilgi.txt` (tur, aygit, surum, mark, boyut, sha256, acik_boyut), `bilgi.txt.sig` (Ed25519, İnternet
Kurtarma ile aynı anahtar çifti: genel anahtar `distro/kurtarma/kurtarma-genel.pem`), `rootfs.img.gz`.
Hazırlama (gizli anahtar depoda yok): `distro/mobil/kurtarma/paket-hazirla.sh x606f rootfs.img.gz <gizli.pem>`.
Paket tablete `angora/guncelleme/` klasörüne konur ya da tarayıcıdan gönderilir.

### Başarısız açılış sayacı
Sistem initramfs'i (`initramfs.sh` yama 6) her açılışta `/userdata/angora/acilis-sayaci`'yı artırır; ekran 30 sn
ayakta kalınca `angora-acilis-tamam.service` siler. Sayaç `ACILIS_DENEME` (aygit.conf, X606F: 3) olunca aygıt
kurtarmayla açılır. Yalnız Angora Kurtarma kuruluysa (`/userdata/angora/kurtarma/kurulu`) çalışır.

### Derleme ve yazma
```
# derleme kapsayıcısı (tek başına ya da derle.sh'ın isteğe bağlı adımı olarak)
API=28 bash /root/mobil/repo/distro/mobil/kurtarma/derle.sh x606f
API=28 ADIMLAR="initramfs kurtarma" bash /root/mobil/repo/distro/mobil/derle.sh x606f
# çıktı: /root/mobil/is/x606f-api28/cikti/
#   angora-kurtarma-dene.img  (~20 MB) yalnız RAM'den deneme: fastboot boot (hiçbir bölüme yazmaz)
#   angora-kurtarma.img       (32 MB) aynı görüntü + AVB dipnotu: recovery bölümüne yalnız bu yazılır
```
**`fastboot boot` bu LK'da kullanılamaz** (2026-11-16 denendi): "Booting OKAY" der, ama çekirdeğimiz hiç çalışmaz
(pstore'a tek satır düşmez), birkaç saniye sonra aygıt sıfırlanıp boot bölümündeki sistemle açılır. Ana hat
çekirdeğinde de aynı görülmüştü (docs/mobil-ana-cekirdek.md). RAM'den deneme yolu yok.

**Yazma sırası (atlanmaz), her adım geri alınabilir — geri dönüş aşağıda:**
1. AVB sınaması, çekirdek riski sıfır: `fastboot flash recovery stok-recovery-testanahtar.img` (stok recovery'nin
   aynısı, yalnız dipnotu Android test anahtarıyla) → `fastboot reboot`. Sistem açılıyorsa LK test anahtarlı
   dipnotu kabul ediyor demektir (`/proc/pl_lk`'da `recovery: Public key ... does not match` görünür, döngü olmaz).
2. Ancak sonra: `fastboot flash recovery angora-kurtarma.img` (dipnotlu olan!) → `fastboot reboot` → sistem normal
   açılmalı; ardından `sudo systemctl reboot --reboot-argument=recovery` ile kurtarmaya girip **Sistemi Başlat** ile
   çıkılır (iki kez).

İçerik: kendi çekirdeğimiz + ~10 MB initramfs (busybox, `angora-kurtarma` ekran/tarayıcı programı — durağan C,
FreeType + libpng —, `islem.sh`, e2fsck, openssl, dropbear). Aygıta özgü her şey `aygit/<aygıt>/aygit.conf`'tan.

### 2026-11-15 döngüsü ve AVB kuralı
İlk sürüm recovery'ye yazılınca tablet sonsuz döngüye girdi (bilgisayar yalnız "MediaTek PreLoader USB VCOM"u görüp
kaybediyordu). Neden kurtarma programı değil, **önyükleyiciydi**: LK her açılışta — normal açılışta da — vbmeta'da
zincirli `recovery` bölümünü AVB ile denetler. Görüntümüzde AVB dipnotu yoktu; bölümün sonunda stok recovery'nin eski
dipnotu kalmıştı ve gösterdiği yerde (14,7 MB) artık bizim verimiz vardı → libavb `recovery: Error verifying vbmeta
image: invalid vbmeta header` (kilit açık olsa da ölümcül) → LK hiçbir görüntü yüklemedi, `ASSERT
g_boot_info.img_loaded` ile durdu, 10 sn sonra bekçi köpeği yeniden başlattı. Kanıt: `expdb` bölümündeki LK kayıtları
(14 tur, hepsi "Kernel Enter Normal Boot" → aynı hata). Çekirdek hiç çalışmadı.
**Kural:** `recovery` (ve zincirli her bölüm) ya geçerli AVB dipnotuyla yazılır ya hiç. derle.sh dipnotu
`avbtool add_hash_footer` ile ekler (Android test anahtarı: kilidi açık aygıtta "anahtar tutmuyor" izin verilen
hatadır, TWRP/OrangeFox da böyle) ve denetler. `boot` da zincirli ama bu LK onu denetlemiyor gibi; yine de boot
görüntülerine de dipnot eklemek güvenli olur.

### Döngüye karşı korumalar
- `/init` (betik) ilk iş BCB'deki `boot-recovery` komutunu siler: kurtarma sonra ne olursa olsun bir sonraki açılış
  normal sistemdir. Sistemden "kurtarmayla aç" RTC bayrağıyla gelir, onu LK tek seferlik siler.
- Bekçi köpeği: MTK çekirdeği (wdk, `kwdt_thread`) donanım bekçisini kendisi besler; kullanıcı alanı gerekmez.
  "hang detect" yalnız Android `system_server` varken çalışır. Kurtarmada yapılacak bir şey yok.
- Takılabilecek işler (USB ağı, veri bölümü, SSH anahtarları) arka planda; ekran en çok ~15 sn bekler.
- Kayıtlar `/dev/kmsg`'ye de yazılır (`angora-kurtarma:` satırları): kurtarma açılamazsa sonraki açılışta
  `/var/lib/systemd/pstore`'da okunur. Başlangıç kaydı `angora/kurtarma/son-baslat.log`, çıkarken oturum kayıtları
  `angora/kurtarma/son-oturum/`.
- Bilgisayar Bağlantısı ekranı: "Tanılama portu (sistem açılınca): Açık/Kapalı" (sistemdeki `etc/angora/usb-modu`
  kaydı, bkz. bölüm 11). Kurtarmanın kendisinde USB ağı her zaman açık.

### Stok recovery'ye geri dönüş
Yedek: `D:\AngoraOS\tablet\yedek\stok-recovery.img` (sha256 `f8014be2…5a92c67`; Lenovo S100015 yazılımındaki
`recovery.img` ile aynı). Tablet bootloader'dayken:
```
C:\adb\fastboot.exe flash recovery D:\AngoraOS\tablet\yedek\stok-recovery.img
C:\adb\fastboot.exe reboot
```

## 11. USB ve şarj (Yalnızca şarj / Tanılama portu)

### Şarj neden yavaş? (ölçüm, X606F, 2026-11-16)
Şarj yongası (TI bq25601 + MediaTek şarj sürücüsü) akımı **kablonun türüne** göre seçer; USB veri bağlantısı (gadget)
bunu etkilemez:

| Kablo nereye takılı | Çekirdeğin gördüğü tür | İzin verilen akım (aygıt ağacı) |
|---|---|---|
| Bilgisayar USB portu | SDP (`chr_type=1`) | **500 mA** (`usb_charger_current`) |
| Bilgisayarın şarj portu | CDP | 1500 mA |
| Şarj adaptörü | DCP (`ac` online) | 2050 mA |

Bilgisayara takılıyken ölçüm: `usb/current_max=500000`, VBUS 4,65 V, pil `status=Charging` ama `current_now` ≈ −0,55…−0,85 A
(ekran açık, açılış sonrası yük): bilgisayar portunun verdiği ~2,3 W ekran açık tabletin harcamasına yetmiyor, pil yavaşça
azalıyor. Gadget USB denetleyicisinden ayrılınca (Yalnızca şarj) akım ve pil davranışı **hiç değişmedi** (aynı ölçüm,
40 sn). Yani engelleyen bir ayarımız yok; hızlı şarj için şarj adaptörü gerekir. Kabuk bunu dürüstçe yazar
(kilit ekranı "Bilgisayardan yavaş şarj", USB kartı ve Ayarlar > Hakkında > USB "en çok 0,5 A").

### Kipler
- **Yalnızca şarj (`sarj`)**: Droidian'ın kurduğu gadget (`/sys/kernel/config/usb_gadget/g1`, RNDIS) USB denetleyicisinden
  ayrılır (`UDC` boş). Bilgisayar cihazı görmez, şarj sürer.
- **Tanılama portu (`tani`)**: Samsung'daki gibi acil durum/geliştirme portu. USB ağı (RNDIS) + DHCP:
  tablet `10.15.19.82`, `ssh angora@10.15.19.82`. Gadget'ı `usb-tethering.service` (Droidian) kurar; `usb-modu` yalnız bağlar.
- **Dosya aktarımı (MTP)**: şimdilik **yok** (arayüzde gösterilmez). Çekirdekte `CONFIG_USB_CONFIGFS_F_MTP=y` ve
  `F_FS=y`, `/usr/bin/mtp-server` var; ama `/usr/lib/droidian/device/mtp-supported` yok, `/dev/mtp_usb` oluşmuyor ve
  `umtp-responder` ozellestir.sh'ta kapalı. Ayrı iş: mtp-configfs ya da umtp-responder (FunctionFS) denenip ölçülmeli.

### Bileşenler
| Dosya (depo → aygıt) | Görev |
|---|---|
| `distro/mobil/oturum/usb-modu` → `/usr/lib/angora/usb-modu` | Tek giriş noktası (kök). Kabuk, Ayarlar ve kurtarma bunu kullanır |
| `distro/mobil/oturum/angora-usb-modu.service` | Açılışta kayıtlı kipi uygular (`usb-tethering.service`'ten sonra) |
| `/etc/angora/usb-modu` | Kayıt: tek sözcük `sarj` ya da `tani`. Yoksa `tani` (eski davranış) |
| `/etc/sudoers.d/angora-usb-modu` | `%sudo` → `usb-modu sarj` / `usb-modu tani` parolasız |
| `desktop/angora/usb_modu.py` | Python: `bilgi()` (yetkisiz okur), `ayarla(kip)` (sudo -n, olmazsa pkexec) |
| `mobil_arka.py` (`Mobil.usb`, `usbTakildi`, `usbModuAyarla`) | `udevadm monitor` power_supply olayı → kablo bilgisayara takılınca sinyal |
| `kabuk/mobil/UsbSecimi.qml` | "USB bağlandı — ne yapılsın?" kartı. Kilit ekranında sorulmaz, kilit açılınca sorulur |
| Ayarlar > Hakkında > USB | Kablo durumu + "Tanılama portu" anahtarı (açarken onay sorar) |

Görüntü varsayılanı: `ozellestir.sh` `/etc/angora/usb-modu`'ya `${USB_MODU:-tani}` yazar. Geliştirme görüntüleri
tanılama açık gelir (USB ağı tek bağlantımız); son kullanıcı görüntüsü `USB_MODU=sarj` ile derlenir.

### Komut arayüzü (`/usr/lib/angora/usb-modu`)
```
usb-modu durum              # sarj | tani | yok (gadget yok)
usb-modu bilgi              # modu= kayitli= kablo=bilgisayar|adaptor|yok akim_ma= ip=
usb-modu sarj [--gecici]    # kök; --gecici: kaydetmez, yeniden başlatınca kayıtlı kip döner
usb-modu tani [--gecici]
usb-modu uygula             # kayıtlı kipi uygular (açılış birimi)
usb-modu yaz <sarj|tani> [kök_dizin]   # yalnız kaydı yazar, uygulamaz (kurtarma için)
```
Denerken bağlantıyı kaybetmemek için önce geri dönüş kurulur:
`sudo systemd-run --on-active=60 /usr/lib/angora/usb-modu tani --gecici; sudo usb-modu sarj --gecici`.

### Kurtarma için kanca
Kurtarma kendi USB ağını açar (bkz. §10); sistemin kipine dokunmaz. Sistemin tanılama portunu açmak/kapatmak için
kurtarma yalnız **kayıt dosyasını** yazar; sistem bir sonraki açılışta `angora-usb-modu.service` ile uygular:
```
# userdata /userdata'ya bağlı; sistem kökü ext4 görüntüsü:
mkdir -p /mnt/sistem && mount -o loop /userdata/angora/rootfs.img /mnt/sistem
echo tani > /mnt/sistem/etc/angora/usb-modu     # ya da: echo sarj > …   (tek sözcük, sonda satır sonu)
sync; umount /mnt/sistem
```
Durumu göstermek için aynı dosya okunur (yoksa `tani` sayılır). Önerilen kurtarma ekranı satırı: "Tanılama portu
(sistem açılınca): Açık/Kapalı" — dokununca değiştirir. Kurtarmanın sistem betiğini çalıştırması gerekmez, dosyayı
yazmak yeter (bash olan bir ortamda `usb-modu yaz <kip> /mnt/sistem` aynı işi yapar).

## 12. Kablosuz güncelleme (OTA) — Ayarlar → Genel → Yazılım Güncelleme

iPadOS'taki gibi: "AngoraOS Mobile 0.8 · 979 MB · notlar" kartı → **İndir ve Kur** → indirme + doğrulama →
**Şimdi Yükle** ya da **Bu Gece Yükle**. Tablet Angora Kurtarma'yla açılır, güncellemeyi yükler, yeni sürümle açılır.
Yeni sürüm art arda açılamazsa kurtarma **kendiliğinden** önceki sürüme (ve önceki çekirdeğe) döner.

### Karar: iki katman
| Katman | Ne taşır | Nasıl | Durum |
|---|---|---|---|
| **(b) Sistem görüntüsü** | kök dosya sistemi (`rootfs.img`), isteğe bağlı çekirdek (`boot.img`) | imzalı `.angora` paketi, Angora Kurtarma'da kurulur; önceki sistem + çekirdek saklanır | **Bugün tek yol.** Uçtan uca sınandı (yükleme hariç, aşağıda) |
| **(a) Paket (apt)** | Angora paketleri (kabuk, uygulamalar), Debian güvenlik düzeltmeleri | imzalı apt deposu (`markN` akışı), canlı uygulanır / gerekirse yeniden başlatma | **Kapalı.** Açılması için: 1) `angora-masaustu` → `angora-kabuk-ortak` (Architecture: all) bölünmesi (bkz. §2 "Paket paylaşımı"), depoda arm64/all paketler; 2) tablette `angora.sources` (+ `debian.sources`; bugün yalnız donmuş Droidian anlık görüntüsü var, Debian kaydı yok); 3) kökte yer (bugün 6 GB görüntüde 44 MB boş — `angora-kok-buyut` işi). O zaman `mobil_guncelleme.py` masaüstündeki apt yolunu (desktop/bin/angora-guncelleme `denetle`/`yukle`) ikinci satır olarak çağırır. |

Neden önce (b): tek dosya = atomik, her zaman geri dönülebilir (önceki görüntü + çekirdek), çekirdek modülleri ile
çekirdek hep birlikte değişir, kökteki yer sorunu yok (paket `/userdata`'ya iner). Bedeli boyut (~1 GB, Wi-Fi'de).

### Akış ve güvenlik
1. **Denetle** (saatlik zamanlayıcı 6 saatte bir, ya da bölme açılınca): `<sunucu>/<aygıt>/<kanal>/son.json` +
   `son.json.asc`. İmza **depo anahtarının açık yarısıyla** (`sqv`, `/usr/share/angora/guncelleme/angora-archive-keyring.asc`)
   doğrulanır; aygıt/kanal/biçim tutmalı; `olusturma` elimizdekinden eskiyse yok sayılır (eski bildirimle güncelleme
   gizlenemez). `sqv --not-after şimdi+2 gün`: saati geri kalan tablet yeni bildirimi "imza tutmuyor" sanmasın
   (sınamada tablet saati LXC'den birkaç saniye gerideydi ve yeni imzalı bildirim tam bu yüzden reddedildi).
2. **İndir** (`angora-guncelleme-yukle.service`): `/userdata/angora/guncelleme/<paket>.angora.indiriliyor`, kaldığı
   yerden sürer (HTTP Range), bitince sha256 bildirimle, `bilgi.txt` imzası **kurtarma anahtarıyla** (Ed25519,
   `kurtarma-genel.pem`, openssl) ve aygıt/sürüm/boyut bildirimle karşılaştırılır. Tutmazsa dosya silinir.
3. **Yükle** (`angora-guncelleme kur`): pil ≥ %50, Angora Kurtarma kurulu, `/userdata`'da yer → `guncelleme/kur.istek`
   (paket adı + sha256) ve `kurtarma/acilis-kipi=guncelle` yazılır, `systemctl reboot --reboot-argument=recovery`.
4. **Kurtarma** (`islem.sh otomatik-guncelle`): isteği siler (bir kerelik), dosyanın sha256'sını istekle karşılaştırır,
   sonra olağan `guncelle`: imza → aygıt → rootfs sha256 → (varsa) çekirdek sha256 → yeni görüntü açılır, kişisel
   veriler taşınır → **çekirdek**: bölümün tamamı `angora/boot.img.onceki`'ye saklanır, yeni yazılır, geri okunup
   karşılaştırılır; tutmazsa eskisi geri yazılır ve hiçbir şey değişmeden durulur → görüntüler yer değiştirir →
   `kurtarma/deneme` işareti + `guncelleme/son-kurulum` (sistem bildirimi okur) → 10 sn sonra sistemle açılır
   (başarısızsa 30 sn; ekrana dokunulursa beklenir; çekirdek geri yazılamadıysa ekranda kalınır).
5. **Açılış denetimi**: initramfs sayacı (§10) + `deneme` işareti: kabuk 30 sn ayakta kalırsa `angora-acilis-tamam`
   ikisini de siler. Art arda 3 açılış olmazsa kurtarma açılır, `baslat.sh` işareti görür → `otomatik-geri`: önceki
   çekirdek + önceki sistem (kişisel veri taşınmaz: yeni sürüm hiç ayakta kalmadı), sonuç "geri-alindi" → sistemde
   "Önceki sürüme dönüldü" bildirimi.

Anahtarlar: bildirimi depo anahtarı imzalar (`/root/iso/imza/gnupg`, yalnız LXC'de; yalnız depo üst verisi:
Release, surumler.json, son.json). Paket bilgisini kurtarma anahtarı imzalar (`/root/iso/anahtar/kurtarma-gizli.pem`).
Tablette yalnız iki **açık** anahtar var. Secure Boot anahtarları bu hatta hiç kullanılmaz.

### Dosyalar
| Yer | Görev |
|---|---|
| `desktop/angora/mobil_guncelleme.py` | Arka uç (denetle, yukle, baslat, kur [--sinama], gece, zamanli, ayar, sunucu, kanal, bildir). `angora-guncelleme` mobilde buna devreder |
| `desktop/uygulamalar/ayarlar/bolmeler/GuncellemeMobil.qml` | Ayarlar bölmesi (Ana.qml mobilde bunu yükler); `ayar_arka.py`: `guncellemeKur`, `guncellemeGece`, `pil` |
| `distro/mobil/ota/istemci-kur.sh` | Görüntüye (ozellestir.sh) ya da tablete: açık anahtarlar, birimler (denetle, yukle, saatlik zamanlayıcı, oturum bildirimi), polkit (sahibi parolasız günceller) |
| `distro/mobil/ota/yayinla.sh` | LXC: paketi ağaca koyar, `son.json` yazar, depo anahtarıyla imzalar, tabletin yaptığı gibi doğrular. Sunucuya göndermez |
| `distro/mobil/kurtarma/paket-hazirla.sh` | `.angora` (+ `BOOT_IMG=` çekirdek, AVB dipnotu zorunlu; `PAKET_SURUM`, `DERLEME`) |
| `distro/mobil/kurtarma/islem.sh`, `baslat.sh`, `kurtarma.c` | `otomatik-guncelle`, `otomatik-geri`, çekirdek yazma/geri alma, kendiliğinden yeniden başlatma |
| `/etc/angora/guncelleme.conf` | `DENETLE`, `INDIR` (Wi-Fi + şarjda indir), `GECE` (02–05 arası şarjda ve pil ≥ %50 kur), `MOBIL_SUNUCU`, `MOBIL_KANAL` |

### Sunucu düzeni ve yayın
```
mobil/<aygıt>/paketler/angoraos-mobil-x606f-0.8-mark8.angora
mobil/<aygıt>/<kanal>/son.json         {"bicim":1,"olusturma","aygit","kanal","surum","mark","derleme","dosya":"../paketler/…",
mobil/<aygıt>/<kanal>/son.json.asc       "boyut","sha256","acik_boyut","cekirdek","notlar"}
```
```
# derleme kapsayıcısı
PAKET_SURUM=0.8 PAKET_MARK=8 [BOOT_IMG=…/angora-boot.img] bash distro/mobil/kurtarma/paket-hazirla.sh x606f \
    /root/mobil/is/x606f-api28/cikti/rootfs.img.gz /root/iso/anahtar/kurtarma-gizli.pem /root/ota/paket
bash distro/mobil/ota/yayinla.sh x606f kararli /root/ota/paket/angoraos-mobil-x606f-0.8-mark8.angora --not "Kısa Türkçe yenilikler"
bash distro/mobil/ota/yayinla.sh --dogrula x606f kararli
```
**Yayına alma (henüz yapılmadı):** `/root/ota/agac/` → `https://angora.org.tr/depo/mobil/` (yayinla.sh'taki gibi rsync,
Windows üzerinden; sunucuda `.angora` için Range desteği — Apache/nginx dosya sunumunda hazır). Tabletin öntanımlısı
`MOBIL_SUNUCU=https://angora.org.tr/depo/mobil`, `MOBIL_KANAL=kararli`; yayında yoksa (404) "AngoraOS güncel" görünür.

### Sınama (2026-11-16)
- Yerel sunucu (LXC `python3 ota-sunucu.py /root/ota/agac 8088`, Range destekli), kanal `yerel-deneme`, 979 MB paket
  (tablette kurulu 15 Kasım sistemi, deneme için 0.8 etiketli): denetim + imza, indirme ~11 MB/sn, durdurup kaldığı yerden
  sürme (206), sha256 + Ed25519 doğrulama, Ayarlar ekranları (kart, ilerleme, "pil %8" engeli, Bu Gece Yükle).
- Olumsuz: imzası bozulmuş bildirim → "imza"; sunucuda bir baytı bozulmuş paket → "bozuk", silindi; yabancı Ed25519
  anahtarıyla imzalı paket → "imza", silindi (yayinla.sh da reddetti); eski tarihli imzalı bildirim → yok sayıldı.
- Kurtarma `islem.sh`: WSL'de loop aygıtlarıyla (veri + 32 MiB "boot"), busybox sh ile 23/23: çekirdekli güncelleme,
  otomatik geri dönüş (çekirdek dahil), bozuk istek, doğru istek, yazmaya kapalı boot (hiçbir şey değişmedi), bozuk paket.
- **Sınanmadı (yeniden başlatma/yazma ister):** gerçek kurtarmada kendiliğinden yükleme ekranı, X606F'te kurtarmadan
  boot bölümüne yazılabilmesi (sistemden yazılamıyor: LK eMMC yazma koruması), sayaçla otomatik geri dönüş.

---

## Devir notu (2026-11-15)

**Bitti (repo, commit yok):** `docs/mobil.md` (bu belge), `distro/mobil/` iskeleti: `derle.sh`, `rootfs.sh`,
`ozellestir.sh`, `kabuk-kur.sh`, `imaj.sh`, `initramfs.sh`, `bootimg.py`, `boot-hazirla.sh`, `oturum/*`,
`aygit/x606f/*`, `anahtar/droidian-bootstrap.gpg`. `mobile/README.md` eski AOSP planı (bu belge geçerli).

**Doğrulanan:** `bootimg.py` mkbootimg ile üretilmiş v0/v1/v2 görüntülerinde bayt bayt aynı yeniden paketliyor,
`second_addr` korunuyor, cmdline düzenlemesi `unpack_bootimg` ile aynı okunuyor. LXC'de arm64 çalışıyor (`arch-test arm64: ok`).

**Çalışan iş (derleme kapsayıcısı):** kök dosya sistemi derlemesi
- Komut: `cd /root/mobil && ADIMLAR="rootfs imaj initramfs" nohup bash /root/mobil/repo/distro/mobil/derle.sh x606f > /root/mobil/derle.log 2>&1 &`
- Günlük: `/root/mobil/derle.log` · çıktı: `/root/mobil/is/x606f-api29/cikti/` (`rootfs.img`, `rootfs.img.gz`, `initrd-angora.img`, sha256)
- Repo kopyası LXC'de: `/root/mobil/repo` (Windows'tan tar ile; CRLF temizlendi). Durum: `tail /root/mobil/derle.log`
- Yarıda kaldıysa yeniden: aynı komut (rootfs dizinini kendisi silip baştan kurar).
- Ana makinedeki qemu binfmt kaydı kalıcı değil; ana makine yeniden başlarsa bölüm 5'teki komut yeniden çalıştırılır.

**Sırada:** derleme sonucunu (boyut, içerik, hata) bölüm 5.1'e yaz; tablet yedeği gelince
`ADIMLAR=boot derle.sh x606f <boot.img>`; ardından mobil kabuk (bölüm 7).

**Yarın tablette (kısa):** bölüm 6'daki adımlar sırayla — 1) Ubuntu Touch açıkken yalnız OKUMA ile yedek
(`boot.img` vb.) ve `/vendor/build.prop`'tan SDK sayısı; 2) Claude `angora-boot.img` üretir; 3) `rootfs.img.gz`
→ `/userdata/angora/rootfs.img`; 4) `fastboot boot angora-boot.img` (yazmadan dene); 5) gerekirse
`fastboot flash boot`; 6) açılmazsa `ssh angora@10.15.19.82` (parola 1234) ile günlük; 7) geri dönüş:
`fastboot flash boot` yedek `boot.img`.
