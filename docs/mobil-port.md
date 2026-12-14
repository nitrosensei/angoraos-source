# AngoraOS Mobile'ı yeni bir tablete ya da telefona taşımak

AngoraOS Mobile ilk olarak Lenovo Tab M10 FHD Plus (TB-X606F) üstünde çalıştı. Bu belge, aynı sistemi başka bir
arm64 tablete ya da telefona nasıl taşıyacağınızı anlatır: neyi doldurmanız gerektiğini, çekirdekten ne
beklendiğini, nasıl deneyeceğinizi ve kurtarma (AVB) tuzaklarını.

Kısaca: **ortak olan her şey ortak katmanda, aygıta özgü her şey bir "aygıt profilinde" durur.** Yeni bir aygıt için
kod yazmanız gerekmez; bir profil dizini doldurursunuz.

---

## 1. Hangi aygıtlar uygun?

| Koşul | Neden |
|---|---|
| arm64 (aarch64) işlemci | Kök dosya sistemi arm64 derlenir. |
| Önyükleyici kilidi açılabiliyor | `boot` bölümüne kendi görüntümüzü yazmak gerekir. |
| Android 9, 10, 11, 12 ya da 13 satıcı yazılımı (vendor) | Donanım Android sürücüleriyle (Halium + libhybris) kullanılır. Droidian deposunda API 28, 29, 30, 32 ve 33 için paketler var. |
| Halium uyumlu çekirdek | Aygıtın çekirdeği Halium/Droidian seçenekleriyle derlenmiş olmalı (bölüm 5). |
| En iyisi: Droidian'ın zaten desteklediği aygıt | Uyarlama paketi (`adaptation-…-configs`) hazırsa taşıma birkaç saatlik iştir. |

Droidian'ın 101.20261023 anlık görüntüsünde hazır uyarlaması olan aygıtlardan bazıları: Volla Phone (yggdrasil,
mimameid, algiz, vidofnir), Fxtec Pro1/Pro1X, Sony Xperia 10 II/10 III/5 (bahamut, griffin, kumano), OnePlus 3,
Samsung Galaxy S9 (starqlte), Lenovo bronco, Google Pixel 3a (sargo), Xiaomi miatoll ailesi. Liste:
`apt-cache search adaptation-` (Droidian deposu ekli bir arm64 kökte) ya da depodaki `Packages` dosyası.

---

## 2. Katmanlar: ne ortak, ne aygıta özgü?

| Katman | Nerede | Aygıta özgü mü? |
|---|---|---|
| Debian trixie + Droidian tabanı, Android kabı (libhybris, GSI) | `distro/mobil/rootfs.sh` | Hayır (yalnız API düzeyi) |
| Angora Kabuk, uygulamalar, oturum (phoc), USB kipleri, OTA istemcisi | `kabuk-kur.sh`, `ozellestir.sh`, `oturum/` | Hayır |
| Açılış ramdisk'i (Droidian'ın genel Halium initramfs'i + küçük yama) | `initramfs.sh` | Hayır |
| boot.img (aygıtın kendi çekirdeği + bizim initramfs + komut satırı) | `boot-hazirla.sh` | **Evet** (aygıtın boot.img'i, bölüm boyu) |
| Aygıt profili | `distro/mobil/aygit/<kod>/aygit.conf` | **Evet** |
| Aygıt katmanı (isteğe bağlı): udev izinleri, Wi‑Fi açma hizmeti… | `distro/mobil/aygit/<kod>/kok/` | **Evet** |
| Aygıt oturum ortamı (isteğe bağlı): GPU'ya özgü Qt/GTK ayarları | `distro/mobil/aygit/<kod>/ortam` | **Evet** |
| Angora Kurtarma (isteğe bağlı) | `distro/mobil/kurtarma/` | **Evet** (çekirdek, recovery bölümü, AVB) |

Hazır profiller:

- `aygit/x606f/` — Lenovo TB-X606F. Çalışan, doğrulanmış profil; örnek olarak okuyun.
- `aygit/halium-genel/` — **genel profil**: Droidian'ın desteklediği herhangi bir aygıtta, aygıtın kendi uyarlama
  paketiyle açılır. Değerleri komut satırından alır; donanım yollarını çalışırken algılar.
- `aygit/ornek/` — boş şablon; her alan açıklamalı. Kalıcı destek için bunu kopyalayın.

### Çalışırken algılama (sabit yol yok)

Kurulu sistemde profil `/etc/angora/aygit` dosyasına yazılır. Kabuk (`desktop/angora/aygit.py`) ve kök betikleri
(`/usr/lib/angora/aygit-yol`) donanım yollarını oradan alır; boş bırakılan değerleri kendileri bulur:

| Ne | Önce profil, sonra sırayla |
|---|---|
| Ekran ışığı | `/sys/class/leds/lcd-backlight` → `/sys/class/backlight/<panel>` |
| Titreşim | `/sys/class/leds/vibrator` (duration + activate) → `/sys/class/timed_output/vibrator` (enable) |
| Pil | `/sys/class/power_supply/battery` → `type=Battery` olan ilk kaynak (kalem/kulaklık pilleri hariç) |
| Ekran çıkışı | `HWCOMPOSER-1` (Droidian'ın hwcomposer arka ucunda her aygıtta bu ad) |
| Ekran ölçeği | `EKRAN_OLCEK=auto`: panelin kısa kenarı / 600 (tablet) ya da / 400 (telefon), 0,25'e yuvarlanır |
| Bluetooth adresi | `ro.bt.bdaddr_path` → `persist.vendor.service.bdroid.bdaddr` → MediaTek NVRAM → makine kimliğinden kalıcı adres |
| Güç/ses tuşları | evdev: `KEY_POWER`, `KEY_VOLUMEUP/DOWN` üreten giriş aygıtları (aygıttan bağımsız) |
| USB ağı | configfs gadget, `rndis0` ya da `usb0` (aygıttan bağımsız) |
| Kök dosya sistemini büyütme | `loop0`'ın arkasındaki görüntü dosyası (aygıttan bağımsız) |

---

## 3. Aygıttan toplanacak bilgiler

Aygıt Android'de (ya da Droidian'da) açıkken, `adb shell` ile — **yalnız okuma**:

```sh
getprop ro.product.device                 # ANDROID_KOD
getprop ro.vendor.build.version.sdk       # API: 28 / 29 / 30 / 32 / 33
getprop ro.boot.slot_suffix               # boş değilse A/B aygıt (boot_a / boot_b)
ls -l /dev/block/by-name/                 # bölüm adları (boot, recovery, misc ya da para, userdata, vbmeta…)
blockdev --getsize64 /dev/block/by-name/boot      # BOOT_BOLUM_BOYU (A/B'de boot_a)
cat /sys/class/graphics/fb0/modes         # panel boyu (ör. U:1200x1920p-0); yoksa /sys/class/drm/*/modes
ls /sys/class/leds /sys/class/backlight /sys/class/timed_output /sys/class/power_supply
cat /proc/cmdline                         # önyükleyicinin eklediği parametreler
```

Ve **yedekler** (geri dönüş anahtarınız): `boot`, `recovery`, `dtbo`, `vbmeta` bölümlerini okuyup bilgisayara
alın, sha256'larını not edin. Yazdığınız her bölümün yedeği olmadan devam etmeyin.

---

## 4. Profili doldurmak

```sh
cp -r distro/mobil/aygit/ornek distro/mobil/aygit/<kod>
# <kod>: küçük harf, rakam, tire (ör. mimameid). Makine adı angora-<kod>, OTA kanalı <kod>/kararli olur.
```

Önemli alanlar (`aygit/ornek/aygit.conf` içinde hepsi açıklamalı):

| Alan | Nereden | Not |
|---|---|---|
| `API` | `ro.vendor.build.version.sdk` | Yanlışsa Android kabı açılmaz, ekran gelmez. |
| `AYGIT_PAKETLER` | Droidian uyarlama paketleri | ör. `adaptation-volla-mimameid-configs`; telefonda modem için `adaptation-hybris-api32-phone`. |
| `AYGIT_DEPO`, `AYGIT_ANAHTAR` | Uyarlama ayrı depodaysa | Tam apt satırı + imza anahtarı (.gpg). Derlemede ve kurulu sistemin güncellemelerinde kullanılır. |
| `BOOT_BOLUM_BOYU` | `blockdev --getsize64` | Görüntü bundan büyükse derleme durur. |
| `CMDLINE_SIL`, `CMDLINE_EKLE` | Çalışan boot.img'in satırı | 4.x çekirdekte Android kabı için `systemd.unified_cgroup_hierarchy=0 SYSTEMD_CGROUP_ENABLE_LEGACY_FORCE=1` gerekebilir. |
| `AYGIT_TUR` | tablet / telefon | Otomatik ölçeğin hedefini belirler. |
| `EKRAN_OLCEK`, `EKRAN_DONME` | Panel | `auto` çoğu aygıtta yeter; açılış yönü panelin doğal yönüne göredir. |
| `KAMERA_DIK_DONUS`, `KAMERA_ARKA`, `KAMERA_ON` | Kamera deneyi | Önizleme yan duruyorsa 0/90/180/270 deneyin. Boyutlar sensörün desteklediği 4:3 boyutlar olmalı. |
| `ARKA_ISIK`, `TITRESIM`, `PIL` | Genelde boş | Yalnız algılama yanlış yolu seçerse doldurun. |

İsteğe bağlı dosyalar:

- `kok/` — rootfs'in köküne olduğu gibi kopyalanır; içindeki `etc/systemd/system/*.service` etkinleştirilir.
  Uyarlama paketi olmayan aygıtta Android `ueventd*.rc` izinleri buraya udev kuralı olarak çevrilir
  (örnek: `aygit/x606f/kok/etc/udev/rules.d/70-x606f.rules`). MediaTek Wi‑Fi gibi "açılışta bir aygıt düğümüne
  yazılması gereken" işler de buraya hizmet olarak konur (örnek: `angora-mtk-wifi.service`).
- `ortam` — kabuktan önce okunur (`/etc/angora/aygit-ortam`). Ortak oturumdaki GPU geçici çözümleri X606F'nin
  PowerVR sürücüsü içindir (`QSG_NO_DEPTH_BUFFER`, gölgelendirici önbelleğinin kapatılması, GTK 4 için yazılım
  çizimi). Başka GPU'da sorun yoksa burada kaldırabilirsiniz (ör. `unset QSG_NO_DEPTH_BUFFER`).

---

## 5. Çekirdekten beklenenler

Aygıtın çekirdeği Halium/Droidian için hazırlanmış olmalı. Droidian'ın çekirdek denetim betiği
(`check-kernel-config`, Halium'un `halium-boot` deposunda) bunu otomatik denetler. Elle bakılacak başlıcaları:

| Seçenek | Neden |
|---|---|
| `CONFIG_DEVTMPFS`, `CONFIG_FHANDLE`, `CONFIG_AUTOFS4_FS`, `CONFIG_CGROUPS`, `CONFIG_NAMESPACES` (+ `USER_NS`, `PID_NS`, `NET_NS`), `CONFIG_SYSVIPC` | systemd ve Android kabı (LXC) |
| `CONFIG_ANDROID_BINDER_IPC` (+ `binder.devices=` ile binder, hwbinder, vndbinder) | Android donanım hizmetleri |
| `CONFIG_VT`, `CONFIG_DUMMY_CONSOLE` | Oturum tty7'de açılır |
| `CONFIG_USB_CONFIGFS`, `CONFIG_USB_CONFIGFS_RNDIS`, `CONFIG_USB_CONFIGFS_ACM` | USB ağı (10.15.19.82) ve COM portu: ekran gelmezse tek erişim yolunuz |
| `CONFIG_BLK_DEV_LOOP`, `CONFIG_EXT4_FS` | Kök dosya sistemi userdata'daki `angora/rootfs.img` görüntüsünden açılır |
| `CONFIG_ANDROID_PARANOID_NETWORK` açıksa | Kullanıcı `android_inet` grubunda olmalı (ozellestir.sh bunu yapar; yoksa internet çalışmaz) |
| `CONFIG_SECURITY_SELINUX` | Açık kalabilir; Halium initramfs'i kapalı (permissive) açar |
| `CONFIG_INPUT_UINPUT` (isteğe bağlı) | Ekran klavyesi ve bazı erişilebilirlik özellikleri |

Notlar:
- Çekirdek ve dtb, aygıtın çalışan Droidian (ya da Halium) boot.img'inden olduğu gibi alınır; `boot-hazirla.sh`
  yalnız ramdisk'i ve komut satırını değiştirir, başlık alanlarına dokunmaz. Kendi derlediğiniz çekirdeği
  `CEKIRDEK=<Image.gz-dtb>` ile verebilirsiniz.
- Önyükleyicinin komut satırına `init=/bin/false` ekleyen aygıtlar (Lenovo) için initramfs yaması zaten var.

---

## 6. Derlemek (derleme makinesi: Debian 13, arm64 için qemu-user + binfmt, root)

Genel profil, Droidian'ın desteklediği bir aygıt (örnek: Volla Phone 22, Android 12):

```sh
API=32 AYGIT_KOD=mimameid AYGIT_AD="Volla Phone 22" AYGIT_TUR=telefon \
AYGIT_PAKETLER="adaptation-volla-mimameid-configs adaptation-hybris-api32-phone" \
ADIMLAR="rootfs imaj initramfs boot" \
  bash distro/mobil/derle.sh halium-genel /yol/aygitin-calisan-boot.img
```

Kendi profilinizle:

```sh
ADIMLAR="rootfs imaj initramfs boot" bash distro/mobil/derle.sh <kod> /yol/aygitin-calisan-boot.img
```

Çıktılar: `/root/mobil/is/<kod>-api<API>/cikti/` → `rootfs.img.gz` (+ sha256), `angora-boot.img` (+ sha256),
`ozgun-boot.img` (verdiğiniz görüntünün kopyası; geri dönüş). Hiçbir aygıta bir şey yazılmaz.

---

## 7. Aygıta koymak

1. Kök dosya sistemi: `rootfs.img.gz`'yi açıp userdata bölümünde `angora/rootfs.img` olarak koyun (Droidian ya da
   Android/TWRP açıkken; ayrıntılı komutlar `docs/mobil.md` bölüm 6, adım 3). Droidian'ın kendi `rootfs.img`'i
   yerinde kalabilir; Android verisi ayrı dizinde (`angora/android-data`) tutulur, iki sistem birbirini bozmaz.
2. Önyükleyici destekliyorsa önce **yazmadan** deneyin: `fastboot boot angora-boot.img`. (X606F'nin önyükleyicisi
   bunu desteklemiyor; desteklemeyen aygıtta bu adım aygıtı sıfırlayıp eski boot bölümüyle açar, zararsızdır.)
3. Olmazsa `fastboot flash boot angora-boot.img` (A/B aygıtta etkin yuva). **Önce `boot` yedeğiniz olsun.**
4. Geri dönüş: `fastboot flash boot ozgun-boot.img` — kök dosya sistemi ve veriler değişmez.
5. İlk açılış 1–3 dk sürebilir. Kök dosya sistemi ilk açılışta userdata'nın tamamına kendiliğinden büyür
   (4 GiB pay bırakır).

---

## 8. Deneme listesi

Her satırı sırayla deneyin; ilk çalışmayanda durup günlüğü alın (`journalctl -b`, `dmesg`):

- [ ] Ekran geliyor (Plymouth logosu → kilit ekranı). Gelmezse: USB ağıyla `ssh angora@10.15.19.82` (parola `1234`).
- [ ] Dokunmatik doğru yerde (yön/ölçek); döndürünce arayüz dönüyor.
- [ ] Güç tuşu ekranı kapatıp açıyor; ses tuşları sesi değiştiriyor (%5 adımlarla).
- [ ] Ekran ışığı kaydırıcısı çalışıyor; yeniden başlatınca son parlaklık geri geliyor.
- [ ] Titreşim (uzun basış, klavye titreşimi açıksa tuşlar).
- [ ] Wi‑Fi ağları listeleniyor, bağlanıyor; Mağaza internet görüyor.
- [ ] Bluetooth: eşleştirme kodu kartı, kulaklık bağlanıyor, yeniden başlatınca kendiliğinden bağlanıyor.
- [ ] Ses çıkışı (dikkat: X606F'de çekirdek yaması olmadan ilk ses çekirdeği düşürüyordu — ses denemesini en sona
      bırakın, aygıt yeniden başlarsa ses yolunu inceleyin).
- [ ] Pil yüzdesi ve şarj durumu; USB takınca "USB bağlandı" kartı (Yalnızca şarj / Tanılama portu).
- [ ] Kamera önizlemesi dik mi, ön kamera ayna mı; fotoğraf kaydediliyor mu (`KAMERA_*` ayarları).
- [ ] Ayarlar → Genel → Hakkında: aygıt adı ve sürüm doğru.
- [ ] Donanım Testi uygulaması: tüm testler.
- [ ] Yeniden başlatma ve kapatma.

---

## 9. Kurtarma ve AVB (önemli)

Angora Kurtarma, `recovery` bölümüne yazılan küçük bir sistemdir (güncelleme paketi kurma, yedek, Donanım Testi).
Genel profilde **kapalıdır**; aygıtın kendi kurtarması (TWRP/OrangeFox) kullanılır. Açmak için profilde
`KURTARMA_DESTEK=1`, `KURTARMA_CEKIRDEK`, `KURTARMA_STOK`, `KURTARMA_BOLUM_BOYU` doldurulur.

X606F'den öğrendiklerimiz:

- **Önyükleyici `recovery`'yi her açılışta, normal açılışta da denetleyebilir.** `recovery` vbmeta'da zincirli
  bir bölümse ve yazdığınız görüntünün sonunda geçerli bir AVB dipnotu yoksa aygıt **hiç açılmaz**, sonsuz
  döngüye girer (2026-11-15'te X606F'de oldu; ayrıntı `docs/mobil.md` bölüm 10).
- Bu yüzden `KURTARMA_AVB=1` iken `kurtarma/derle.sh` görüntüye Android test anahtarıyla AVB dipnotu ekler,
  bölüm boyuna doldurur ve denetler. Kilidi açık aygıtta "anahtar tutmuyor" izin verilen bir hatadır.
- Zincirli mi değil mi: `avbtool info_image --image vbmeta.img` çıktısında "Chain Partition descriptor: recovery"
  varsa zincirlidir.
- Önce yazmadan deneyin (`fastboot boot`), aygıtınız bunu desteklemiyorsa ilk yazımda döngüden nasıl çıkacağınızı
  (fastboot menüsü tuş birleşimi) bilin ve stok recovery yedeğiniz hazır olsun.
- Başarısız açılış sayacı (`ACILIS_DENEME`) yalnız Angora Kurtarma kuruluyken çalışır; genel profilde kapalıdır.
- **Hiçbir zaman** preloader, lk, vbmeta gibi önyükleme zincirinin bölümlerini yazmayın; AngoraOS bunlara gerek
  duymaz.

---

## 10. Bilinen sınırlar

- Arayüz bugün tablet düzenindedir (iPadOS benzeri). Telefonda (`AYGIT_TUR=telefon`) ölçek telefona göre seçilir
  ama telefon için ayrı bir ana ekran düzeni henüz yoktur.
- Arama/SMS (modem) arayüzü yok; `-phone` uyarlama paketleri yalnız donanım katmanını kurar.
- Kamera boyutları ve yönü aygıta göre değişir; profil doldurulmadan X606F değerleri denenir.
- GPU geçici çözümleri PowerVR içindir; başka GPU'da gereksiz olabilir (bölüm 4, `ortam`).
- Angora Kurtarma yalnız X606F için hazır.

---

## 11. Taşınabilirlik için yapılan değişiklikler (0.9)

| Dosya | Ne değişti |
|---|---|
| `desktop/angora/aygit.py` (yeni) | Donanım yolları ve aygıt ayarları tek yerde: profil + sysfs algılama |
| `desktop/angora/mobil_arka.py`, `klavye_arka.py`, `cekim_arka.py`, `servis.py`, `uygulamalar/donanim-testi/calistir.py` | Sabit `lcd-backlight`, `vibrator`, `battery`, `HWCOMPOSER-1`, kamera 270° ve boyutları yerine `aygit.py` |
| `distro/mobil/oturum/aygit-yol`, `arka-isik`, `angora-arkaisik.service`, `90-angora-guc-dugmesi.conf` (yeni) | X606F katmanındaki ekran ışığı ve güç düğmesi ayarları ortak katmana, algılamalı olarak taşındı |
| `distro/mobil/oturum/mobil-oturum` | `EKRAN_OLCEK=auto` için açılışta ölçek hesabı |
| `distro/mobil/oturum/mobil-ici` | İsteğe bağlı aygıt ortamı (`/etc/angora/aygit-ortam`) |
| `distro/mobil/oturum/droid-get-bt-address.sh` | Android özellikleri → MediaTek NVRAM → kalıcı adres sırası |
| `distro/mobil/rootfs.sh`, `ozellestir.sh` | Aygıt uyarlama deposu (`AYGIT_DEPO`/`AYGIT_ANAHTAR`), `/etc/angora/aygit` üretimi, iş dizini `<AYGIT_KOD>-api<API>` |
| `distro/mobil/kurtarma/derle.sh` | X606F'ye özgü çekirdek/stok recovery yolları profile taşındı; profili olmayan aygıtta açık uyarıyla durur |
| `distro/mobil/aygit/halium-genel/`, `aygit/ornek/` (yeni) | Genel profil ve şablon |

X606F'nin davranışı değişmedi: aynı yollar artık profilinden (`aygit/x606f/aygit.conf`) geliyor; algılama da
tablette aynı yolları buluyor (2026-11-17'de tablette salt okuma denetimiyle doğrulandı).
