# AngoraOS Mobile — ana hat çekirdek deneme hattı (Mark10-ana)

**Durum: deneme.** Üretim tablet çekirdeği değişmedi: o hâlâ satıcı 4.9.302 + halium
(`distro/mobil/cekirdek/`). Bu hat, aynı tablette (Lenovo Tab M10 FHD Plus, TB-X606F, kod adı
`achilles6_row_wifi`) **masaüstüyle aynı Linux 7.3.4 (Mark6)** çekirdeğini çalıştırmayı dener. Amaç,
satıcı sürücülerini kaynak alarak donanımı adım adım ana hatta taşımak.

| | |
|---|---|
| SoC | MediaTek MT8768 (Helio P22T) = MT6765 ailesi, 4× A53 2,3 GHz + 4× A53 1,8 GHz |
| PMIC | MT6357 (pwrap üzerinden) |
| GPU | PowerVR GE8320 (Rogue, BVNC 22.x.54.x ailesi) |
| Ekran | 1200×1920 MIPI-DSI video; iki panel sürümü: FocalTech FT8201 ya da Himax HX83102E (TDDI, dokunmatik aynı yongada) |
| Çekirdek | Linux 7.3.4 + 24 taşınmış MT6765 yaması + 1 AngoraOS yaması, `-angora-mark10-ana` |
| Dosyalar | `distro/mobil/cekirdek-ana/` (derle.sh, yamalar/, dts/, ayar parçası, tani/) |
| Büyük ağaçlar | derleme kapsayıcısı `/root/mobil/cekirdek-ana/` (kaynak, build/, cikti/, ref/) |

## Kaynaklar

- **adomerle/linux-mt6765** (`mt6765-next` dalı, linux-next 20240613 = 6.10-rc3 tabanlı, 2024-07'de
  arşivlendi). Arseniy Velikanov'un 25 yaması: saat, eMMC/SD, güç alanları, SMI, M4U, GCE, wdt, mmsys,
  mutex, mediatek-drm girdileri, `mt6765.dtsi`, Nokia 3.1 Plus dts. 24'ü 7.3.4'e taşındı
  (`yamalar/0001…0024`); 5 yamada çakışma elle çözüldü (pm-domains, mtk_wdt, mtk-mutex `u8` tablo,
  iki bağlama belgesi). "panel test" yaması bilerek alınmadı.
- Görevde adı geçen **EvilSoCute/linux-mt6765** GitHub'da yok (API 404, kullanıcıda böyle bir depo yok).
  adomerle çatallarından en güncel çalışan: **CastorDYvaine/linux-mt6765** (`mt6765-next`, 6.19-rc5 üstüne
  taşınmış, Ocak 2026, Moto E7 "Malta" dts'i ekli). Taban olarak adomerle alındı (yamaları ayrık ve
  açıklamalı). Castor dalını çekme denemesi (blobless, 25 dk) zaman aşımına uğradı; `castor` uzak adı
  LXC'de `ref/adomerle` deposuna eklendi, sonraki adımda yalnız MT6765 dosyaları (`--depth`/yol süzgeci)
  çekilip oradaki düzeltmeler karşılaştırılacak.
- **Satıcı 4.9**: Dawnace01/Lenovo_TB-X606F_kernel (Lenovo 4.9.117 + 4.9.302). Cihaz dts'i
  `arch/arm64/boot/dts/mediatek/achilles6_row_wifi.dts`, pin tablosu
  `drivers/misc/mediatek/dws/mt6765/achilles6_row_wifi.dws`, defconfig `achilles6_row_wifi_defconfig`.
- **Tablette çalışan Ubuntu Touch boot.img** (`/root/mobil/yedek/boot.img`): başlık v2, çekirdeğe eklenmiş
  dtb + dtb alanında Android DT tablosu; yükleme adresleri. Bizim boot.img aynı düzeni izler.

## Ana hat 7.3.4'te MT6765 için ne var (yamasız)

| Parça | 7.3.4'te | Not |
|---|---|---|
| Saat (topckgen/infra/mm/audio/cam/img/vcodec/mipi) | var | `clk-mt6765*.c` |
| Pin denetleyici | var | `pinctrl-mt6765.c` |
| pwrap + MT6357 (regülatörler, tuşlar, RTC, auxadc) | var | `mtk-pmic-wrap.c`, `mt6357-regulator.c`, `mtk-pmic-keys.c`, `mt6357.dtsi` |
| MT6357 ses kodeki | var | `sound/soc/codecs/mt6357.c` (yalnız MT8365 AFE ile bağlı) |
| SoC dtsi | **yok** | adomerle yaması 0022 ekliyor |
| eMMC/SD (mtk-sd), güç alanları, SMI, M4U, GCE, wdt, mmsys, mutex | **yok** | adomerle yamaları |
| USB (MUSB glue `mediatek,mtk-musb`, T-PHY) | var | uyumlu dizgisi genel |
| mediatek-drm (OVL/RDMA/DSI) MT6765 | **yok** | adomerle 0021 veri ekliyor, panel sürücüsü yok |
| PowerVR (`drivers/gpu/drm/imagination`) | GE8320 **desteklenmiyor** | aşağıya bak |

**GPU — dürüst durum.** Ana hat `pvr` sürücüsü 7.3.4'te yalnız üç çekirdeği tanıyor:
`33.15.11.3` (AXE-1-16M), `36.52.104.182` (BXS-4-64), `36.53.104.796`. Diğer her BVNC "Unknown GPU"
ile reddedilir; `exp_hw_support=1` yalnız denetimi atlar, gereken iki şeyi sağlamaz: (1) çekirdeğe
özgü özellik/kusur tablosu, (2) `powervr/rogue_<BVNC>_v1.fw` aygıt yazılımı. linux-firmware'de 22.x
ailesi için aygıt yazılımı yok; tabletteki satıcı aygıt yazılımı (DDK 1.10, `m1.10ED5130912`
"doma") farklı arayüzle konuşur, ana hat sürücüsüyle kullanılamaz. Satıcı ağacı GE8320 için sabit BVNC
tutmuyor (çalışırken okunuyor; ağaçta `rgxconfig_km_22.V.54.{25,30,38,330}.h` adayları var) — kesin
değer tablette `dmesg | grep -i bvnc` ile alınmalı. Sonuç: GPU hızlandırma **yok**; görüntü simpledrm +
CPU ile (pixman / llvmpipe) çizilir.

## Bileşen bileşen taşıma tablosu

Durum: **çalışır** = ana hat sürücüsü var ve dts'te bağlandı · **kısmen** = çalışan bir yol var ama tam değil
· **yok** = ana hat karşılığı yok. Emek: S (saatler), O (günler), Y (haftalar), ÇY (aylar / dış engel).

| Bileşen | Satıcı 4.9 sürücüsü | Ana hat karşılığı | Durum (dts'te) | Emek | Sonraki somut adım |
|---|---|---|---|---|---|
| Ekran görüntüsü | `drivers/misc/mediatek/video/mt6765` (mtkfb/disp), `lcm/panel_mipi_ft8201_video_1200p`, `lcm/panel_mipi_hx83102e_video_1200p` | simple-framebuffer + simpledrm; tam yol için mediatek-drm (adomerle 0021) + yeni panel sürücüsü | **kısmen** — LK'nın açtığı tampon devralınır (`mtk-lk-fb` yaması), parlaklık/uyku yok | S (ilk görüntü) / Y (DRM+panel) | Tablette açılışta `dmesg | grep mtk-lkfb` → adres/biçim doğru mu; sonra satıcı LCM init dizisinden `panel-focaltech-ft8201` ve `panel-himax-hx83102` için yeni girdi |
| LCD bias | `drivers/misc/mediatek/i2c/ocp2131.c` (i2c5@3e, EN GPIO167/168) | `tps65132` (OCP2131 yazmaç uyumlu) [V] | yok (bilerek; LK açık bırakıyor) | S | DRM paneliyle birlikte `ti,tps65132` düğümü |
| Arka ışık | `drivers/misc/mediatek/i2c/sgm37604a_driver.c` (i2c5@36, EN GPIO154) | yok | yok (LK açık bırakıyor, sabit parlaklık) | O | Küçük `backlight` sürücüsü (SGM37604A: 12 bit parlaklık, 2 yazmaç) |
| Dokunmatik (FT8201 sürümü) | `drivers/input/touchscreen/mediatek/focaltech_mmi/` (i2c0@38) | `edt-ft5x06` (`focaltech,ft8201`) | **çalışır** [V] | S | Tablette `evtest`; eksen ters/döndürülmüş ise `touchscreen-inverted-*` |
| Dokunmatik (HX83102E sürümü) | `drivers/input/touchscreen/mediatek/himax_mmi/` (i2c0@48) | yok (`himax_hx83112b` yalnız HX83100A/HX83112B) | yok | O | `himax_hx83112b`'ye HX83102E kimliği + olay biçimi |
| eMMC | `drivers/mmc/host/mediatek` (MMC_MTK_PRO), `cust_mt6765_msdc.dtsi` | `mtk-sd` (adomerle 0004) | **çalışır** (HS200, 8 bit; HS400 kapalı) | S | HS400 + `hs400-ds-delay` ayarı |
| microSD | aynı (msdc1) | `mtk-sd` | **çalışır** | — | — |
| USB 2.0 OTG | `drivers/misc/mediatek/usb20/mt6765` (MUSB QMU) | `musb` + `mediatek` glue + `phy-mtk-tphy` | **çalışır** [V] (aygıt kipi: USB ağı) | S | Ana makine (host) kipi için VBUS (bq25601 boost) regülatörü |
| USB-C (CC) | `drivers/misc/mediatek/usb20/mt6765/wusb3801x.c` (i2c5@60) | `wusb3801` | **kısmen** [V] — kesme GPIO'su belirsiz (152 / 41) | S | Tablette `/sys/class/typec`; kesme yoksa 41 dene |
| Şarj | `drivers/power/supply/mediatek/charger/bq2560x.c` (i2c5@6b) | `bq256xx_charger` (`ti,bq25601`) | **çalışır** [V] (1,5 A, 4,4 V; düşük tutuldu) | S | Kesme hattı (satıcı `sw-charger` EINT) ve JEITA/ısı politikası |
| Yakıt göstergesi | `drivers/power/supply/mediatek/battery/mm8013.c` (i2c6@55) | `mm8013` | **çalışır** | — | — |
| PMIC MT6357 yakıt ölçer/şarj | `drivers/misc/mediatek/pmic/mt6357/v1/mt6357_{gauge,charger}.c` | yok | kullanılmıyor (MM8013 + BQ25601 yeterli) | — | — |
| Tuşlar | MTK kpd (DWS: satır0 = Ses+/Ses−), PMIC güç tuşu | `mt6779-keypad`, `mtk-pmic-keys` | **çalışır** [V] | — | — |
| Kapak (Hall) | `hall,switch` GPIO4 | `gpio-keys` SW_LID | **çalışır** [V: kutup] | — | — |
| SAR algılayıcı | (satıcıda `mediatek,sx9311`) i2c3@28 | `iio/proximity/sx9310` | **çalışır** (modül) | — | — |
| Bildirim LED | `drivers/leds/leds-aw2016.c` (i2c6@64) | yok (`leds-aw2013` farklı yazmaç düzeni) | yok | S | `leds-aw2013`'e AW2016 girdisi ya da küçük sürücü |
| Wi-Fi / BT / GPS / FM (MT6631 + connsys, WMT) | ağaçta yalnız uyarlama katmanı: `drivers/misc/mediatek/connectivity/common/*_build_in_adapter.c`; asıl `wmt_drv` + `wlan_drv_gen4m` Android `vendor/mediatek/kernel_modules` içinde (bu depoda yok) | yok (mt76 bu "connac1 SoC" Wi-Fi'yi kapsamıyor) | yok | ÇY | Ara çözüm: USB Wi-Fi çubuğu (USB host kipi). Uzun vade: connsys açma dizisi + gen4m'in ana hat mt76 benzeri yeniden yazımı |
| Ses (AFE + MT6357 kodek, akıllı amfi, accdet) | `sound/soc/mediatek/mt6765`, `drivers/misc/mediatek/accdet`, `smartpa` (I2S3, GPIO17-20) | kodek var (`snd-soc-mt6357`), MT6765 AFE yok | yok | Y | MT8183/MT8186 AFE'sinden MT6765 AFE platform sürücüsü + `mt6765-mt6357` makine sürücüsü |
| GPU PowerVR GE8320 | `drivers/misc/mediatek/gpu/gpu_rgx/m1.10ED5130912` (DDK 1.10) | `drm/imagination` — BVNC desteklenmiyor, aygıt yazılımı yok | yok | ÇY (Imagination'a bağlı) | BVNC'yi tablette oku; Imagination/Mesa'da 22.x desteği çıkarsa al |
| Isı (thermal) | `drivers/misc/mediatek/thermal/mt6765` | `auxadc_thermal` MT6765 girdisi yok | yok | O | `auxadc_thermal`'a MT6765 kalibrasyonu (efuse) + `thermal-zones`; sonra CPU DVFS |
| CPU frekansı / cpu4-7 | MTK CPU DVFS (MCUPM/EEM) | yok; cpu4-7 stok ATF ile açılmıyor [NOK] | yok (ön yükleyici frekansında, 4 çekirdek) | O | PSCI ile cpu4-7 denemesi (`maxcpus` kaldır); `mediatek-cpufreq` MT6765 girdisi |
| Algılayıcılar (ivme, ışık/yakınlık) | `drivers/misc/mediatek/sensors-1.0/*hub` (SCP algılayıcı merkezi) | yok (SCP remoteproc MT6765 yok) | yok | Y | SCP'yi `mtk_scp` ile açmak + algılayıcı merkezi protokolü |
| Kamera (S5K4H7YX, GC5035, OV13B10) | `drivers/misc/mediatek/imgsensor/src/common/v1/*`, `cameraisp` | sensör sürücüleri yok, MT6765 ISP yok | yok | ÇY | — |
| Video kodek | `drivers/misc/mediatek/videocodec/mt6765` | `mtk-vcodec` MT6765 girdisi yok | yok | Y | MT8183 VPU'suz yol incelenecek |
| Watchdog / RTC / efuse / socinfo | `mtk_wdt`, `rtc-mt6397`, efuse | var (+ adomerle 0017/0024) | **çalışır** | — | — |
| Çökme günlüğü | `ram_console` + ramoops 0x47C90000 | `ramoops` aynı yer ve düzen | **çalışır** | — | — |

## İlk açılışta beklenen

- LK, boot.img'teki `Image.gz-dtb`'yi yükler; 4 çekirdek, ön yükleyicinin bıraktığı CPU frekansı.
- **Ekran**: `mtk-lk-fb`, LK'nın `/chosen` etiketlerinden tamponu ayırır, OVL0 yazmaçlarından gerçek tarama
  adresini/biçimini okur; simpledrm `/dev/dri/card0` + fbcon açar. Ekranda çekirdek günlüğü ve tanı kabuğu.
  Biçim/kayma yanlışsa komut satırından düzeltilir (yeniden derlemeden):
  `mtk_lkfb.offset=…`, `mtk_lkfb.stride=…`, `mtk_lkfb.format=a8b8g8r8`, `mtk_lkfb.ovl=0`.
- **eMMC + microSD** görünür (tanı kabuğu yalnız okur).
- **USB ağı** (NCM + RNDIS): bilgisayardan `telnet 172.16.42.1`, `http://172.16.42.1/dmesg.txt`.
- **Dokunmatik** (FT8201 panelde), **tuşlar**, **kapak anahtarı**, **pil yüzdesi**, **şarj**.
- **Çalışmayacak**: Wi-Fi/BT, ses, GPU, kamera, algılayıcılar, ısı denetimi, parlaklık ayarı, ekran kapatma.

## Önyükleyici riskleri (tablette denemeden önce bilinmeli)

1. **dtbo bindirmesi**: LK, `dtbo` bölümündeki satıcı bindirmesini bizim dtb'ye uygulamaya çalışır. Bizim
   dtb'de satıcı etiketleri yok; Nokia 3.1 Plus portu aynı LK ailesinde en az `__symbols__/gpio` ile
   açılıyor, biz de aynısını koyduk. LK uygulamayı reddedip durursa çözüm boş bir dtbo'dur (flaşlamak
   gerektirir — ayrı karar).
2. **`/chosen` etiketleri**: LK ekranı açtıysa `atag,videolfb-*` yazar (satıcı 4.9 mtkfb bunları okur). Etiket
   gelmezse `mtk_lkfb.base=… mtk_lkfb.size=…` ile elle verilir.
3. **Bellek**: LK `memory` düğümünü ve kendi ayırdığı bölgeleri (ATF, TEE…) `reserved-memory` altına yazar;
   dts'te yer tutucular ve boş `reserved-memory` bunun için var.
4. **Deneme yolu flaşsız**: `fastboot boot angora-ana-boot.img` (RAM'den bir kez açar). Açılmazsa tablet
   kendiliğinden eski sisteme döner; ana hat çekirdeği çöktüyse günlük, Ubuntu Touch altında
   `/sys/fs/pstore/console-ramoops*` içindedir (aynı ramoops yeri, sıcak yeniden başlatma).

## İlk tablet denemesi (2026-11-15) ve tanı varyantları

**Gözlem** (crDroid kurulu, `fastboot boot angora-ana-boot.img`, flaş yok): "Booting OKAY" → LK logosu →
birkaç saniye bekleme → yeniden başlama (PC'de MediaTek PreLoader VCOM) → crDroid. USB ağı gelmedi, ekranda
logo dışında bir şey yok, pstore'da bizim çekirdekten kayıt yok (crDroid'in eski oturumunun kaydı duruyor,
yani ramoops bölgesine hiç yazılmadı → çekirdek ramoops'a kadar gelmedi ya da hiç çalışmadı).

**En olası neden (düzeltildi):** `derle.sh` boot.img'in komut satırını tümüyle değiştiriyordu; özgün satırdaki
`bootopt=64S3,32N2,64N2` silinmişti. MTK LK, çekirdeğe 64 bit (AArch64) mi 32 bit mi atlayacağına bu
anahtarla karar verir; yokken arm64 çekirdeğe 32 bit kipte atlar → ilk komutta çöküş, LK'nın açık bıraktığı
TOPRGU bekçisi birkaç saniye sonra sıfırlar. Belirtilerle birebir uyuşuyor. Artık `bootopt=` özgün
görüntüden okunup korunuyor.

Diğer değerlendirilen olasılıklar:
- *LK dtb/dtbo reddi*: MTK LK bindirme hatasında genelde ekrana/fastboot'a hata basıp durur; logo + sessiz
  sıfırlama buna daha az uyar. Varyant 2 bunu ayırır.
- *Bellek düğümü / ATF-PSCI*: aynı dtsi ve LK ailesiyle Nokia 3.1 Plus açılıyor; `memory` adı satıcıyla aynı.
  Varyant 3 ile çevre birimleri dışarıda bırakılarak sınanır.
- *ramoops bölgesi*: satıcıyla birebir aynı yer/düzen; LK'nın kendi ayırdığı bölgelerle çakışırsa ramoops
  açılmaz ama çekirdeği öldürmez.
- *Earlycon*: dışarıdan erişilebilir UART yok; görünür işaret olarak renk bantları eklendi.

**Tanı varyantları** (`tani-varyant.sh`, çıktılar `cikti/tani-*.img`): hepsinde `bootopt`, renk bantları
(`mtk_lkfb.isaret=1`), bekçi kapalı (`mtk_lkfb.wdt_kapat=1`, kilitlenirse ekran olduğu gibi kalır; kapatmak
için güç tuşuna ~10-15 sn basılır), `panic=0`, earlycon UART0. Bantlar LK tamponunun her sayfasında yukarıdan
aşağı: **kırmızı** = setup_arch (çekirdeğin ilk C kodu), **sarı** = early_initcall, **yeşil** = arch_initcall,
**beyaz** = late_initcall_sync (ardından /init, fbcon yazısı, USB ağı).

| Görüntü | dtb | Ayırt ettiği |
|---|---|---|
| `tani-1-tam.img` | bizim tam dts | hedef yapı; hangi banda kadar geldiği ölüm aşamasını gösterir |
| `tani-2-satici.img` | özgün boot.img'in dtb'si aynen (eklenmiş + dtb alanı) | 2 bant boyuyor ama 1 hiç boyamıyorsa sorun bizim dtb'de (LK reddi / chosen-memory düzeni) |
| `tani-3-asgari.img` | yalnız SoC çekirdeği (PMIC, eMMC, USB, I2C kapalı) | 3 ilerliyor 1 duruyorsa bir çevre birimi sürücüsü öldürüyor |

Hiç bant yoksa: ya çekirdek C koduna ulaşmadı ya da LK `atag,videolfb-*` etiketlerini yazmadı (tampon adresi
bilinmez). Ayrım için varyant 2 (satıcı dtb'sinde LK etiketleri kesin yazılıyor) belirleyicidir.

### İkinci deneme (2026-11-15): 1 ve 2 "transmission ok" yazısında kaldı, yeniden başlamadı

Stok boot.img aynı yolla normal açılıyor. Önemli ipucu: **bekçi kapanmış** (ilk denemede ~10 sn'de sıfırlama
vardı, şimdi yok) ve bekçiyi kapatan şey **bizim çekirdeğin setup_arch kodu** (`mtk_lkfb.wdt_kapat=1`).
LK'nın fastboot ekranındaki bekçiyi kendisi beslediği de olası; bu yüzden kesin değil, ama en olası okuma:
çekirdek çalıştı, bantlar çizilmedi çünkü fastboot boot yolunda LK `atag,videolfb-*` yazmıyor. Yamaya,
etiket yoksa tampon yerini doğrudan OVL0 yazmaçlarından okuyan yol eklendi.

Başlık karşılaştırması (stok ↔ tani-1): magic, kernel/ramdisk/second/tags/dtb adresleri, sayfa boyu (2048),
başlık sürümü (2), os_version, header_size (1660) **aynı**. Farklar: kernel/ramdisk/dtb boyları, cmdline
(bootopt her ikisinde var), `id`, dosya boyu (stok 32 MiB doldurulmuş + AVB dipnotu; bizimki 12,9 MB, dipnotsuz).
Boyut: stok Image 36,1 MB (gz 9,4 MB, text_offset 0x80000); bizimki 27,7 MB (gz 11,8 MB, text_offset 0) —
açılmış çekirdek stoktan **küçük**, yalnız gzip büyük. Ana hat Image'ı 2 MB hizalı yükleme ister, LK 0x40080000'e
koyuyor; `RELOCATABLE=y` iken head.S bu kaymayı KASLR kayması gibi ele alır, sorun olması beklenmez.
MT6765 LK kaynağı (decompress sınırı) açık kaynakta bulunamadı.

| Görüntü | Ne değişti | Ayırt ettiği |
|---|---|---|
| `tani-4-kucuk.img` | gereksiz alt sistemler kapalı: Image 19,1 MB, gz 7,85 MB (ikisi de stoktan küçük) | 1 takılıyor 4 ilerliyorsa LK'da gzip/boyut sınırı |
| `tani-5-avb.img` | 1 ile aynı içerik, stokla aynı kap: 32 MiB'a doldurulmuş + stoğun vbmeta'sı + AVB dipnotu | 1 takılıyor 5 ilerliyorsa LK kısa/dipnotsuz görüntüde takılıyor |
| `tani-6-sifirla.img` | 1 + `mtk_lkfb.sifirla=0`: setup_arch'ta TOPRGU ile anında SoC sıfırlaması | "transmission ok"tan hemen sonra yeniden başlıyorsa çekirdeğin C kodu ÇALIŞIYOR (sorun yalnız ekran/etiket); başlamıyorsa LK çekirdeğe hiç atlamıyor |

Bu turda 1–3 de OVL0 yedek yoluyla yeniden üretildi. `mtk_lkfb.sifirla=N` (N = 0-3) bant aşamalarında
sıfırlatarak ekransız ikili arama da sağlar.

## Derleme

```sh
# derleme kapsayıcısı, root. Kaynak /root/mobil/cekirdek-ana/linux-7.3.4 yoksa /root/k tar'ından açılır.
bash distro/mobil/cekirdek-ana/derle.sh                          # Image.gz, dtb, Image.gz-dtb, dt.img, tanı initramfs
bash distro/mobil/cekirdek-ana/derle.sh /root/mobil/yedek/boot.img  # + angora-ana-boot.img (FLAŞLANMAZ)
```

Araç zinciri: Debian clang/lld 19 (`LLVM=1`), `gcc-aarch64-linux-gnu` gerekmez.
Çıktılar: `/root/mobil/cekirdek-ana/cikti/`.

### İlk derleme (2026-11-15)

`7.3.4-angora-mark10-ana` hatasız derlendi (24 çekirdek, ~25 dk soğuk): `Image.gz` 11,8 MB,
dtb 29,7 KB, `dt.img`, tanı initramfs'i 1,0 MB (Debian busybox-static 1.37 arm64),
`angora-ana-boot.img` 12,9 MB (başlık v2, adresler özgün boot.img'den: kernel 0x40080000,
ramdisk 0x51b00000, tags 0x47880000; AVB dipnotu yok — kilidi açık önyükleyici zaten yok sayıyor).
Hiçbir şey tablete yazılmadı.
