# AngoraOS

[English](#english) · [Türkçe](#türkçe)

---

## English

AngoraOS is a free and open-source Linux distribution developed by NitroByte. It uses the Debian package base, with
its own kernel build (Mark), boot splash, desktop shell (QML on top of KWin), applications, installer and recovery.
Everywhere in the system it presents itself as **Angora GNU/Linux**.

Website and downloads: https://angora.org.tr

This repository is the public source snapshot of AngoraOS. Development happens in a private repository; each
snapshot here is taken from it without history. Bug reports and patches are welcome as issues and pull requests.

### Repository layout

| Path | Contents |
|------|----------|
| `desktop/` | Desktop shell, applications, session, themes, icons, sounds (`desktop/kur.sh` installs them into a root file system) |
| `distro/build/` | Root file system and live ISO build scripts |
| `distro/kernel/` | Angora kernel (Mark) configuration fragment, patches, build scripts |
| `distro/paket/` | Debian packaging of the Angora parts (`angora-*` packages) |
| `distro/plymouth/`, `distro/branding/` | Boot splash and system identity |
| `distro/kurtarma/`, `distro/mobil/`, `distro/sunucu/` | Recovery, mobile (tablet) port, server edition |
| `branding/` | Logo and procedurally generated stock wallpapers |
| `ecosystem/nitrodrop` | NitroDrop (git submodule, https://github.com/nitrosensei/nitrodrop) |
| `docs/` | Architecture and design documents (mostly Turkish) |
| `legacy/` | Archive: Rust "Mark1" kernel prototype and the old build skeleton |

### Building

Everything is built on a **Debian 13 (trixie)** machine or container, as root. Network access to the Debian mirrors
and kernel.org is required.

```bash
git clone --recurse-submodules https://github.com/nitrosensei/angoraos-source.git
cd angoraos-source

# 1) Kernel (optional; without it the ISO uses Debian's kernel)
distro/kernel/fetch.sh /root/cekirdek          # download and verify the kernel source (distro/kernel/VERSION)
distro/kernel/build.sh /root/cekirdek          # build linux-image-*-angora-markN .deb packages

# 2) Root file system (Debian base via mmdebstrap)
apt install mmdebstrap
distro/build/rootfs.sh /root/rootfs

# 3) Turn it into AngoraOS and produce the live ISO
distro/build/iso.sh /root/rootfs /root/angoraos.iso [/root/cekirdek]

# Angora packages for updates (angora-masaustu, angora-sistem, ...)
distro/paket/paketle.sh 0.10.0 /root/paketler
```

Notes:

- **Secure Boot signing** uses NitroByte's private key, which is not part of this repository. Create your own with
  `distro/build/lxc/guvenli-acilis.sh anahtar` or build without signing; your builds will then not boot with
  Secure Boot unless you enroll your own key (MOK).
- Publishing scripts (`distro/build/yayinla.sh`, `distro/build/lxc/yayinla.sh`) read server addresses from a local
  `distro/build/yerel.conf` (see `yerel.conf.ornek`); they are only needed for official releases.
- The photographic wallpapers contributed by Turkish photographers are not included here (they are distributed with
  the release images under their own permissions); the procedurally generated wallpapers are (`branding/wallpapers/generate.py`).

### Licence

The AngoraOS-specific source code is licensed under the **GNU General Public License version 3**, see
[LICENSE](LICENSE). Copyright (C) 2026 NitroByte. Third-party components (Linux, Debian packages, KWin, Qt, Papirus,
AI models, fonts and others) keep their own licences; some folders carry separate licence files
(`desktop/yuz/LISANS`, `desktop/memoji3b/LISANS-RAIN.txt`, `distro/modeller/lisans/`).

"AngoraOS", "Angora", "Vaşak" and the logos are trademarks of NitroByte and are not covered by the GPL.
Unmodified releases may be redistributed freely; modified versions may not be distributed under these names or
logos. See [TRADEMARKS.md](TRADEMARKS.md).

---

## Türkçe

AngoraOS, NitroByte'ın geliştirdiği ücretsiz ve açık kaynak bir Linux dağıtımıdır. Debian paket tabanını kullanır;
çekirdek derlemesi (Mark), açılış ekranı, masaüstü kabuğu (KWin üstünde QML), uygulamalar, kurulum ve kurtarma
bizimdir. Sistem her yerde **Angora GNU/Linux** olarak görünür.

Site ve indirme: https://angora.org.tr

Bu depo AngoraOS'un herkese açık kaynak anlık görüntüsüdür. Geliştirme özel bir depoda sürer; buradaki her anlık
görüntü oradan geçmişsiz olarak alınır. Hata bildirimi ve yamalar issue ve pull request olarak gönderilebilir.

### Derleme

Tüm derleme **Debian 13 (trixie)** makinesinde ya da kapsayıcısında, root olarak yapılır. Adımlar yukarıdaki
İngilizce bölümle aynıdır:

1. Çekirdek (isteğe bağlı): `distro/kernel/fetch.sh <dizin>` ardından `distro/kernel/build.sh <dizin>`.
2. Kök dosya sistemi: `apt install mmdebstrap`, sonra `distro/build/rootfs.sh <rootfs>`.
3. Canlı ISO: `distro/build/iso.sh <rootfs> <çıktı.iso> [çekirdek_deb_dizini]`.
4. Güncelleme paketleri: `distro/paket/paketle.sh <sürüm> <çıktı_dizini>`.

Güvenli Önyükleme imzası NitroByte'ın gizli anahtarıyla yapılır ve bu depoda yoktur; kendi anahtarınızı
`distro/build/lxc/guvenli-acilis.sh anahtar` ile üretebilir ya da imzasız derleyebilirsiniz. Yayın betikleri sunucu
bilgilerini depoya girmeyen `distro/build/yerel.conf` dosyasından okur ve yalnız resmî sürümler için gerekir.
Türkiye fotoğrafçılarının verdiği fotoğraf duvar kâğıtları bu depoda yer almaz.

### Lisans

AngoraOS'a özgü kaynak kod **GNU Genel Kamu Lisansı sürüm 3** ile lisanslanmıştır: [LICENSE](LICENSE).
Telif Hakkı (C) 2026 NitroByte. Üçüncü taraf bileşenler kendi lisanslarıyla gelir.

"AngoraOS", "Angora", "Vaşak" adları ve logolar NitroByte'ın markasıdır, GPL kapsamında değildir. Değiştirilmemiş
sürümleri yeniden dağıtmak serbesttir; değiştirilmiş sürümler bu adlar ve logolarla dağıtılamaz:
[TRADEMARKS.md](TRADEMARKS.md).
