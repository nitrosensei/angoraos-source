# AngoraOS Mobile çekirdeği — Lenovo TB-X606F

Lenovo Tab M10 FHD Plus (TB-X606F, kod adı `achilles6_row_wifi`, MediaTek MT6765 / Helio P22, arm64)
için tek, birleşik çekirdek. `uname -r` = **`4.9.302-angora-mark6-mobil`**.

Üç şey tek ağaçta birleşir:

1. **Taban — Lenovo kaynağı + upstream stable 4.9.302**
   <https://github.com/Dawnace01/Lenovo_TB-X606F_kernel> (`master`),
   sabit işleme `c9ee1431fb9d03d0b34002f9b538228db4b17fe8` ("Linux 4.9.302").
   Lenovo'nun resmi 4.9.117 kaynağı (kök işleme `78f6168cd49d`) üzerine 4.9.118…4.9.302 kararlı yamaları.
2. **Halium / Ubuntu Touch 24.04 değişiklikleri**
   <https://gitlab.com/ykms/kernel-lenovo-x606> — `master..halium-9.0` arasındaki 12 işleme
   (`master` = `81ba9d05980c3e21b379a545cdb8beaf40b370b4`, `halium-9.0` = `66283b094b154fccbc37f0a36f40c191a5c6d95e`).
3. **AngoraOS eki** — [`angora-mobil.config`](angora-mobil.config), defconfig'in sonuna eklenir.

## Derleme

```sh
./derle.sh            # araçlar + kaynak + yamalar + ayar + derleme
./derle.sh hazirla    # yalnızca kaynak ağacı (yamalı)
./derle.sh derle      # var olan ağaçta ayar + derleme
```

Ortam: `IS=<çalışma dizini>` (varsayılan `./is`), `ARAC_DIZINI=<hazır araç zinciri>` (verilmezse indirilir),
`IS_SAYISI=<paralel iş>`. Gerekli paketler: `git bc bison flex libssl-dev cpio python3 xz-utils curl make gcc perl kmod`.

Derleme, `halium-generic-adaptation-build-tools` `build-kernel.sh` ile aynıdır: `ARCH=arm64`, `CC=clang`
(Google clang `pie-gsi` rev 4691093), `CLANG_TRIPLE=aarch64-linux-gnu-`, `CROSS_COMPILE=aarch64-linux-android-`,
`CROSS_COMPILE_ARM32=arm-linux-androideabi-` (GCC 4.9 prebuilts), `achilles6_row_wifi_defconfig`, `O=out`,
ardından `modules_install`. Yeni dağıtımlar için iki yerel ek (sisteme kurulmaz, sha256 doğrulanır):
`libtinfo.so.5` (clang için, Debian bookworm) ve python2.7 (MTK DrvGen `cust.dtsi` üreticisi için, Debian bullseye).

Çıktılar: `$IS/out/arch/arm64/boot/Image.gz-dtb` (önyükleme görüntüsüne giren), `Image`, `Image.gz`,
modüller `$IS/moduller/lib/modules/4.9.302-angora-mark6-mobil/`.

## Yamalar (`yamalar/`)

Sıra: `1-taban` → `2-halium` → `3-uyum`. Hepsi `git am` ile uygulanır. Yamalı ağacın git ağaç
özeti (tree) `3247a025f10858f8a7a0757d8ee53e9785978f8b`; `derle.sh` sıfırdan aynı ağacı üretir.

**1-taban — Dawnace tabanının onarımı.** Dawnace'in 4.9.302 güncellemesi denetlendi: her dosya
Lenovo 4.9.117 / vanilla v4.9.117 / vanilla v4.9.302 üçlüsüyle `git merge-file` ile yeniden birleştirilip
Dawnace sonucuyla karşılaştırıldı. Bulgular: çakışan 81 dosyada satıcı (Lenovo/MTK/Android ortak) kodu
çoğunlukla düşürülmüş, 10 dosyada çakışma işaretleri (`<<<<<<<`) bırakılmış, binder.c tümüyle upstream'in
eski binder'ıyla değiştirilmiş, bazı upstream düzeltmeleri geri alınmış.

| Yama | İçerik |
|---|---|
| 0001 | `drivers/android/binder.c`: Lenovo'nun Android ortak binder'ı geri (hwbinder/vndbinder, Halium için şart) |
| 0002 | Upstream sürümüyle ezilen satıcı değişiklikleri: usb config sınır denetimi, `compiler-clang.h` (CFI/KASAN), `cpu.h` idle_notifier, ip6_tunnel `flowi6_uid` |
| 0003 | Derlenen çakışmalı dosyaların parça parça çözümü (~50 dosya; her kararın gerekçesi yama mesajında). Öne çıkanlar: `proc.S` uyku kaydı düzeni (10 yerine 12 yazmaç), `sock.h` `sk_uid`, `arm-smccc.h` clang uyumlu `xN` yazmaç adları, ion ve squashfs çakışma işaretleri, MTK `traps.c`/`fault.c`/aee kancaları, configfs Android alanları, fscrypt/ext4 Android geri taşıması, `fib_rules` FRA_UID_RANGE, `fib_frontend` in_dev düzeltmesi, `futex.h` FUTEX_MAX_LOOPS + satıcı uaccess |

**2-halium — ykms `master..halium-9.0` (12 yama, sırası korunarak).**
`Makefile: KBUILD_VERBOSE=0`, defconfig ilk Halium değişiklikleri, `(hybris) always boot to initramfs`,
`kernel: module: Ignore all magic mismatches`, Bluetooth seçenekleri, AppArmor (zesty 4.10 değişimi +
4.9 entegrasyonu + `query_label` + defconfig + `SHASH_DESC_ON_STACK`), binder "sender's security context"
geri alması, "enable Ubuntu Touch 24.04 requirements". Çakışma çözümleri:
- 0002 (defconfig yeniden üretimi): taban defconfig'i Lenovo resmisiyle birebir aynı; ykms'in o işlemedeki
  defconfig'i alındı. Sonuç: son defconfig halium-9.0'ınkiyle **bayt bayt aynı** (ykms `master`'ın iki küçük
  düzeltmesi dahil: `CONFIG_MTK_PICKUPHUB` yok, `CONFIG_MTK_ADDITIONAL_BATTERY_TABLE=y`).
- 0012: `scripts/dtc/dtc-lexer.l` / `.lex.c_shipped` kısmı düştü; 4.9.302 `YYLTYPE yylloc` satırını zaten kaldırmış.
- 0006–0010 (AppArmor) 3 yollu temiz uygulandı; upstream `policy_unpack.c` düzeltmesi (`tag[size-1] != '\0'`) korundu.

**3-uyum — 4.9.302 ile uyum.**

| Yama | İçerik |
|---|---|
| 0001 | binder: LSM kancaları `task_struct` yerine `cred` (4.9.302 API'si; CVE-2021-39686 düzeltmesinin Android binder'a taşınması), `sender_euid` cred'den |
| 0002 | binder: `wake_up_pollfree()`, bağlam yöneticisinin desc 0 başvurusu engeli |
| 0003 | zram: MTK zraminfo, atomic `pages_compacted` |
| 0004 | net: `fib_trie.o` için clang 6'nın yanlış `-Wconstant-conversion` uyarısı kapatıldı (net/ altında -Werror) |

## AngoraOS eki ve doğrulama

`derle.sh`, `olddefconfig` sonrası ekteki her satırı son `.config`'te arar; biri bile eksikse durur.
4.9'da bulunmayan `CONFIG_SQUASHFS_ZSTD` ekten çıkarıldı (zstd 4.14'te geldi), yerine `CONFIG_SQUASHFS_LZ4=y`.
Diğer tüm değerler (`LOCALVERSION`, IKCONFIG, VT, AUTOFS4, Waydroid binder aygıtları, VETH/NAT,
HID_MULTITOUCH, ZRAM+LZ4, SQUASHFS/XZ/LZ4) son `.config`'te.

Donanım sürücüleri açık ve derleniyor: PowerVR GE8320 (`CONFIG_MTK_GPU_SUPPORT`, rgx m1.9), ekran
(`CONFIG_MTK_FB`, `CONFIG_MTK_LCM`), dokunmatik (`CONFIG_TOUCHSCREEN_MTK_FT8201`), bağlantı çekirdek tarafı
(`CONFIG_MTK_COMBO` CONSYS_6765, WIFI/BT/GPS, BTIF), ses (`mt6357`, `SND_SOC_NEW_ARCH`), kamera (ISP, imgsensor).

## Bilinen riskler / yapılacaklar

- **Wi-Fi/BT/GPS modülleri ağaç dışı:** `wmt_drv`, `wmt_chrdev_wifi`, `wlan_drv_gen3` vb. Android 9
  `/vendor/lib/modules`'tan 4.9.117'ye göre derlenmiş hazır modüllerdir; Halium yaması sürüm ve CRC
  denetimini kapatır. 4.9.117→4.9.302 arasında çekirdek yapıları değişti (ör. `struct sock`'a `sk_peer_lock`
  eklendi), bu yüzden bu modüller cihazda **mutlaka denenmeli**; kalıcı çözüm MT6765 bağlantı modüllerini
  bu ağaca karşı kaynaktan derlemektir.
- Derlenmeyen alt sistemlerde (F2FS, EFI stub, UFS, MTD NAND, arm32) Dawnace birleştirmesine dokunulmadı;
  `fs/f2fs/` ve `drivers/firmware/efi/libstub/efi-stub-helper.c` hâlâ çakışma işareti içerir — bu
  seçenekler açılmadan önce düzeltilmeli.
- Android ortak çekirdeğin 2020+ binder düzeltmeleri (ör. CVE-2020-0423) Lenovo'nun 2018 binder'ında yok;
  upstream 4.9.y bunları içermediği için bu birleştirmenin kapsamı dışında kaldı.
- Cihazda doğrulanması gerekenler: `thermal_core.c` (MTK yoklamayı durdurmayı kapatmıştı, upstream
  `cancel_delayed_work_sync` geri geldi), `f_fs.c` dequeue sonrası bekleme, `softirq.c`/`sched/core.c`
  satıcı tercihleri.
