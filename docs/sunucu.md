# AngoraOS Server ve AngoraOS Hypervisor

> **Durum (2026-11-15):** Faz 1 başladı. Paket setleri, üst paketler, metin kipinde kurucu, konsol ekranı (DCUI)
> ve ISO derleme betiği `distro/sunucu/` altında. Hiçbir sunucu ISO'su henüz bir makinede açılıp denenmedi.

Sunucu ailesi masaüstüyle **aynı tabanı** kullanır: Debian 13 (trixie) paketleri, Mark çekirdeği
(şu an Mark6, Linux 7.3.4-angora-mark6; `distro/kernel`), aynı imzalı Angora deposu, aynı Secure Boot anahtarı. Ürünler arasındaki fark yalnız
paket seti ve ayarlardır (`docs/architecture.md`, ilke 5: "Tek taban, çok ürün").

## 1. Ürünler

### AngoraOS Server
Ubuntu Server'ın yerini tutan, ekransız (masaüstü yok) genel amaçlı sunucu.

- Metin kipinde kurulum (5 soru: ürün, disk, makine adı, yönetici hesabı, SSH anahtarı).
- SSH açık; kök girişi kapalı, yönetici `sudo` ile çalışır.
- Güvenlik güncellemeleri kendiliğinden kurulur; sunucu **kendiliğinden yeniden başlatılmaz** (yönetici karar verir).
- Bulut kalıpları için cloud-init (NoCloud, ConfigDrive, OpenStack, EC2, GCE, Azure, Hetzner). ISO'dan kurulumda kapalı.
- tty1'de konsol ekranı: makine adı, IP adresleri, sürüm, yönetim adresi; ağ, makine adı, parola, SSH,
  yeniden başlatma, kapatma.
- İsteğe bağlı web yönetimi (kurulumda sorulur): `https://<ip>:9090`.

### AngoraOS Hypervisor
Çıplak donanıma kurulan sanallaştırma sunucusu.

- Server'ın her şeyi + KVM/QEMU, UEFI ve sanal TPM'li sanal makineler (Windows 11 dahil).
- Köprü ağ (`vmbr0`): sanal makineler yerel ağda kendi adreslerini alır.
- Disk düzeni: sistem 64 GB, kalan alan LVM-thin havuzu (sanal makine diskleri).
- tty1'de konsol ekranı "Bu sunucuyu yönetin: `https://<ip>:8006`" der; donanım sanallaştırması BIOS'ta kapalıysa uyarır.
- Web yönetimi her zaman açık, `8006` kapısında.

İki ürün **tek ISO**'dadır (`angoraos-sunucu-<sürüm>-mark<N>-d<derleme>.iso`); kurulumun ilk sorusu hangisinin
kurulacağıdır. Server seçilince sanallaştırma paketleri kurulum sırasında kaldırılır (çevrimdışı, yalnız silme).

## 2. Mimari

```
┌───────────────────────── tarayıcı ─────────────────────────┐
│  Faz 1: Cockpit + Makineler (:8006)   Faz 2: Angora Yönetim  │
└──────────────┬──────────────────────────────┬──────────────┘
               │ HTTPS + WebSocket            │
┌──────────────┴──────────────────────────────┴──────────────┐
│ Faz 1: cockpit-ws/bridge → libvirt-dbus      Faz 2: angora-paneld │
│                                              → Incus REST API     │
├─────────────────────────────────────────────────────────────┤
│ QEMU/KVM · libvirt (Faz 1) / Incus (Faz 2: VM + kapsayıcı + küme) │
│ Depolama: LVM-thin (öntanımlı) · btrfs · ZFS (Faz 2) · NFS/iSCSI  │
│ Ağ: systemd-networkd (köprü, VLAN, bağ) · nftables               │
├─────────────────────────────────────────────────────────────┤
│ Konsol ekranı (angora-dcui, tty1) · SSH · unattended-upgrades     │
├─────────────────────────────────────────────────────────────┤
│ Mark çekirdeği: KVM, vhost-net, VFIO, köprü, dm-thin, BTF/sched_ext │
│ shim (Microsoft) → GRUB (Debian imzalı) → Mark (AngoraOS imzalı)  │
└─────────────────────────────────────────────────────────────┘
```

Mark çekirdeğinin yapılandırmasında sanallaştırma için gerekenler hazır (`/root/k` içindeki `7.3.3-angora-mark1 7.3.3-6` paketinden okundu; Mark6 aynı Debian tabanını ve ayar parçasını kullanıyor, yeni pakette yeniden denetlenmeli):
`KVM`, `KVM_INTEL`, `KVM_AMD`, `VHOST_NET`, `VFIO`, `VFIO_PCI`, `BRIDGE`, `TUN`, `MACVTAP`, `VXLAN`,
`DM_THIN_PROVISIONING`, `BLK_DEV_NBD`, `OVERLAY_FS`, `USER_NS`, `CGROUP_BPF`. Ayrı bir sunucu çekirdeği gerekmez.

## 3. Karar kaydı: web yönetimi

**Soru:** Hypervisor'ın web arayüzünü kendimiz mi yazalım, var olan açık kaynak parçaları mı kullanalım?

| Seçenek | Lisans / depo | Artı | Eksi |
|---|---|---|---|
| Proxmox VE paketleri | AGPLv3 [1]; kendi deposu (`download.proxmox.com`) [2] | En olgun özellik seti (küme, yedek, Ceph) | **Kendi çekirdeğini ister**: "First you need to install and boot the Proxmox VE kernel… keeping the Debian default kernel can lead to trouble" [2] → Mark kimliğimizle çatışır. Debian üstüne kurulumda Secure Boot desteklenmiyor [2]. "Proxmox" tescilli marka, logo değiştirilemez [3] → tüm arayüzü (ExtJS) yeniden markalayıp çatallamak ve her sürümde bakımını yapmak gerekir. Tasarım dili bizim değil. |
| Cockpit + cockpit-machines | LGPL-2.1+ (ve diğer serbest lisanslar) [4]; Debian ana deposunda (trixie: 332, backports: 343+) [5] | Bugün hazır, Debian'da, çekirdek istemez, Secure Boot sorunu yok, PAM girişi, TLS, birden çok sunucu (SSH) [4] | Sanal makine özellikleri temel düzeyde (yedek, küme, şablon kataloğu, izinler yok). Ağ sayfası NetworkManager ister. |
| Incus (+ incus-ui-canonical) | Incus Apache-2.0 [6][7], Debian trixie'de; arayüz GPL-3, Canonical'ın LXD arayüzünün yeniden markalanmışı, yalnız Zabbly deposunda [8] | Tek REST API ile VM + sistem kapsayıcısı + küme, depolama havuzları, ağlar, projeler [6] | Arayüz Debian'da yok; Zabbly deposu Debian'ın Incus paketlerinin yerine geçiyor [8]. Arayüz bizim tasarım dilimizde değil. |
| Kendi arayüzümüz | Bizim | ESXi/Proxmox düzeyi özellik + Angora tasarım dili + sade Türkçe | Arka uç (küme, yedek, izin) sıfırdan yazılırsa yıllar sürer |

**Karar:**
1. **Faz 1 — Cockpit + cockpit-machines, `8006` kapısında.** Bugün çalışan, Debian'dan gelen, imzalı
   depomuzdan ayrı bir depo gerektirmeyen yol. Konsol ekranı bu adresi gösterir.
2. **Faz 2 — Angora Yönetim (kendi panelimiz), arka uç Incus.** Ön yüzü biz yazarız (AngoraOS tasarım dili),
   ama sanal makine/kapsayıcı/küme/depolama/ağ/anlık görüntü/yedek dışa aktarma işlerini Incus'un REST API'si yapar.
   Böylece "kendi arayüzümüz"ün en pahalı kısmı (orkestrasyon) yazılmaz, yalnız ürün (akışlar, tasarım) bizim olur.
3. **Proxmox VE paketleri kullanılmaz.** Lisans engel değil (AGPLv3 uyumlu dağıtılabilir), ama kendi çekirdeği,
   Debian üstünde Secure Boot desteği olmaması ve marka nedeniyle tüm arayüzü çatallama zorunluluğu tek-taban/Mark
   ilkemizle çelişir.
4. Faz 1 sanal makineleri (libvirt) Faz 2'de `incus-migrate` ile Incus'a taşınır; geçiş aracı panelde tek düğme olur.

Kaynaklar:
[1] https://pve.proxmox.com/wiki/Licencing ·
[2] https://pve.proxmox.com/wiki/Install_Proxmox_VE_on_Debian_13_Trixie ·
[3] https://github.com/proxmox ·
[4] https://github.com/cockpit-project/cockpit ·
[5] https://tracker.debian.org/cockpit-machines ·
[6] https://linuxcontainers.org/incus/introduction/ ·
[7] https://sources.debian.org/src/incus/6.0.5-8/debian/copyright ·
[8] https://github.com/zabbly/incus , https://discuss.linuxcontainers.org/t/debian-13-incus-web-ui-best-install-option/25103

## 4. Angora Yönetim paneli (Faz 2–3)

Hedef: ESXi ve Proxmox VE'nin yaptığı her şey, ama **daha az tıkla, sade Türkçe, AngoraOS tasarım diliyle**
(`desktop/ui-kit/tokens.json`). Arayüzde rakip ürünlerin adı ve logosu geçmez.

### 4.1 Tasarım ilkeleri
- Her ana iş en fazla 3 adım. Ayrıntılar "Gelişmiş" altında, öntanımlılar doğru.
- Jargon yok: "vCPU" yerine "işlemci çekirdeği", "thin provisioning" yerine "yer kaplamayan disk".
- Canlı durum: listeler ve grafikler WebSocket olaylarıyla anında güncellenir; "yenile" düğmesi gerekmez.
- Bitmemiş özellik görünmez (sahte veri, "Yakında" yok).
- Klavye: `/` arama, `N` yeni makine, `K` konsol, `S` anlık görüntü.
- Her yıkıcı işlemde (silme, geri alma) ne kaybolacağı tek cümleyle yazılır; geri alınabiliyorsa geri al düğmesi.

### 4.2 Ekranlar (bilgi mimarisi)
| Ekran | İçerik |
|---|---|
| **Özet** | Sunucunun sağlığı (işlemci, bellek, disk, ağ grafikleri), çalışan/duran makine sayıları, uyarılar (güncelleme, dolan disk, SMART, yeniden başlatma gerekiyor) |
| **Makineler** | Sanal makineler ve kapsayıcılar tek listede; durum, kaynak kullanımı, hızlı eylemler (başlat, durdur, konsol, anlık görüntü). Etiket ve klasörle gruplama |
| ↳ Makine ayrıntısı | Özet + grafikler · Konsol (ekran ve metin) · Donanım (işlemci, bellek, diskler, ağ kartları, PCI/GPU/USB aktarma) · Anlık görüntüler · Yedekler · Seçenekler (açılışta başlat, sıra, koruma) · Günlük |
| **Görüntüler** | ISO yükleme / bağlantıdan indirme, hazır işletim sistemi kataloğu (AngoraOS Server, Debian, Ubuntu…), şablonlar |
| **Depolama** | Havuzlar (LVM-thin, ZFS, dizin, NFS/SMB, iSCSI), diskler ve SMART, havuz büyütme |
| **Ağ** | Köprüler, VLAN, bağlar (bond), NAT ağları, güvenlik duvarı kuralları |
| **Yedekleme** | Zamanlanmış işler, hedefler (yerel, NFS, S3), geri yükleme |
| **Kullanıcılar** | Hesaplar, roller (Yönetici / İşletmen / Salt okur / makine bazlı), iki adımlı doğrulama, API anahtarları |
| **Sistem** | Güncellemeler (kanal: kararlı/deneme), saat, sertifika, kayıtlar, destek paketi, yeniden başlat/kapat |
| **Küme** (Faz 3) | Sunucu ekleme (tek kod ile), canlı taşıma, yüksek erişilebilirlik |

### 4.3 Ana akışlar
- **Yeni sanal makine — 3 adım:** (1) *Ne kurulacak?* Katalogdan işletim sistemi ya da ISO; sistem tanınır
  (Windows seçilince UEFI + sanal TPM + sürücü diski kendiliğinden eklenir). (2) *Boyut:* Küçük / Orta / Büyük
  (işlemci, bellek, disk önerili), "Gelişmiş" ile ince ayar. (3) *Ad ve ağ:* öntanımlı köprü seçili →
  **Oluştur ve konsolu aç**.
- **Kapsayıcı — 2 adım:** kalıp seç (Debian, AngoraOS Server…) → ad → başlar, konsol ve IP görünür.
- **Anlık görüntü — 1 tık** (makine satırında); geri dönüş 2 tık ve ne kaybolacağı yazılı.
- **Yedekten geri yükleme — 2 adım:** yedeği seç → aynı makinenin üstüne ya da yeni makine olarak.
- **VLAN'lı ağ — 2 adım:** köprüyü seç → VLAN numarası; makinenin ağ kartında açılır listeden seçilir.
- **Sunucuyu kümeye ekleme (Faz 3) — 2 adım:** ana sunucuda "Sunucu ekle" bir kod gösterir → yeni sunucunun
  konsol ekranında kod girilir.

### 4.4 Teknoloji
- **Arka uç `angora-paneld`:** Python 3 (`python3-aiohttp`, Debian'da; ekip zaten Python yazıyor). Görevleri:
  TLS (8006), PAM ile giriş + oturum + iki adımlı doğrulama, rol → Incus projesi/izin eşlemesi, Incus REST API'sine
  ve olay akışına (WebSocket) vekâlet, sunucunun kendi ayarları için D-Bus (systemd-networkd, hostnamed, timedated,
  udisks2, PackageKit). Yedekleme zamanlayıcısı (systemd timer) ve hedefleri.
- **Sanallaştırma/orkestrasyon:** Incus (VM: QEMU/KVM; kapsayıcı: LXC; küme; depolama: lvm-thin, btrfs, zfs, ceph;
  ağ: bridge, macvlan, OVN). Faz 1'de libvirt.
- **Ön yüz:** tek sayfa uygulama (Svelte), AngoraOS UI Kit belirteçleri, Inter yazı tipi; konsol için noVNC/SPICE
  (Incus'un konsol WebSocket'i) ve xterm.js. Grafikler için hafif SVG çizimi; derlenmiş dosyalar pakete girer
  (çalışan sunucuda Node gerekmez).
- **Paket:** `angora-panel` (aynı imzalı depo). Hypervisor üst paketi Faz 2'de Cockpit yerine buna bağlanır.

### 4.5 Özellik karşılaştırması

ESXi ve Proxmox VE sütunları rakiplerin genel yeteneğini gösterir (ayrıntı sürüme ve lisansa göre değişir).
Son sütun AngoraOS Hypervisor'ın hangi fazda karşılayacağıdır.

| Özellik | ESXi (vSphere) | Proxmox VE | AngoraOS Hypervisor |
|---|---|---|---|
| Konsol ekranı (IP, yönetim adresi, ağ/parola) | Var | Yalnız giriş mesajı | **Faz 1** (yapıldı: prototip) |
| VM oluştur/başlat/durdur/sil, web konsol | Var | Var | **Faz 1** (Cockpit) → Faz 2 (3 adımlı akış) |
| UEFI + Secure Boot'lu VM, sanal TPM | Var | Var | **Faz 1** (OVMF, swtpm) |
| Anlık görüntü | Var | Var | **Faz 1** (qcow2) → Faz 2 (Incus) |
| Şablon / klon | Var | Var | Faz 2 |
| Zamanlanmış yedek, geri yükleme | Ayrı ürün / üçüncü taraf | Var (+ ayrı yedek sunucusu) | Faz 2 (Incus dışa aktarma + zamanlayıcı) |
| Sistem kapsayıcıları | Yok | Var (LXC) | Faz 2 (Incus) |
| Uygulama (OCI) kapsayıcıları | Ayrı ürün | Yok | Faz 2 (Incus) |
| Depolama: LVM-thin | — | Var | **Faz 1** (kurulumda) |
| Depolama: ZFS | — | Var | Faz 2 (imzalı kendi modül paketimiz) |
| NFS / iSCSI | Var | Var | Faz 2 |
| Dağıtık depolama (vSAN / Ceph) | Var | Var (Ceph) | Faz 3 (Incus + Ceph) |
| Köprü ağ | Var (vSwitch) | Var | **Faz 1** (`vmbr0`) |
| VLAN, bağ (bond) | Var | Var | Faz 2 |
| Yazılım tanımlı ağ (SDN/OVN) | Ayrı ürün | Var | Faz 3 (OVN) |
| Güvenlik duvarı (makine bazlı) | Ayrı ürün | Var | Faz 2 (nftables / Incus ACL) |
| Kaynak grafikleri | Var | Var | Faz 1 (Cockpit) → Faz 2 |
| Kullanıcılar, roller, 2FA | Var | Var | Faz 2 |
| PCI / GPU aktarma | Var | Var | Faz 2 (VFIO çekirdekte hazır) |
| REST API | Var | Var | Faz 2 (Incus + angora-paneld) |
| Küme, canlı taşıma | Var (vCenter) | Var | Faz 3 |
| Yüksek erişilebilirlik (HA) | Var | Var | Faz 3 |
| Sunucu Secure Boot ile açılır | Var | Debian üstünde yok | **Faz 1** (Mark imzalı) |
| Kendiliğinden güvenlik güncellemesi | Yok | Yok | **Faz 1** |

## 5. Paket setleri ve üst paketler

`distro/sunucu/paketler/*.liste` tek kaynak: hem ISO kök dosya sistemi (`derle.sh`) hem üst paketlerin
bağımlılıkları (`paketle.sh`) bu listelerden üretilir.

| Paket | İçerik | Bağımlılık listesi |
|---|---|---|
| `angora-sunucu` | Konsol ekranı, sistem ayarları (`sistem/kur-sunucu.sh`), sunucu paket seti | `sunucu.liste` + `angora-archive-keyring` |
| `angora-sunucu-web` | Web yönetimi (Cockpit) | `web.liste` |
| `angora-hipervizor` | Server + web + KVM/QEMU/libvirt/OVMF/swtpm | `hipervizor.liste` |
| `angora-sunucu-kur` | Metin kipinde kurucu (yalnız ISO'nun canlı ortamında) | `canli.liste` |

Masaüstü paketlerindeki ilke aynen geçerli: dosyalar `/usr/share/angora/sunucu` altına gelir, `postinst`
`kur-sunucu.sh / <profil>` çalıştırır; ISO derlemesi de aynı paketleri kurar. ISO ile güncelleme tek yoldan geçer.
`kur-sunucu.sh` yalnız AngoraOS'un kendi dosyalarını yazar (`sshd_config.d/10-angora.conf`,
`apt.conf.d/52angora-unattended`, `cloud.cfg.d/90-angora.cfg`, `cockpit.socket.d/10-angora.conf`…);
kullanıcının ağ ayarına dokunmaz.

## 6. Kurucu

`distro/sunucu/kur/angora-sunucu-kur` (Python, yalnız standart kitaplık + curses). Canlı ortamda
`angora-sunucu-kur.service` tty1'de açar; Alt+F2 komut satırıdır (`angora`/`angora`).

- **Masaüstü kurucusundan alınanlar** (`desktop/bin/angora-kur`): disk düzeni (GPT · EFI 512M · BIOS 1M ·
  `/boot` 1G ext4 · kök btrfs `AngoraOS`, alt birimler `@`, `@home`), squashfs'ten `unsquashfs` ile kopyalama,
  ilerleme protokolü (`ILERLEME / HATA / BITTI`), hata mesajı biçimi, shim + GRUB kurulumu (Secure Boot),
  canlı ortam kalıntılarının temizliği. Aynı düzen sayesinde masaüstünün "Yeniden Yükle" kipi sunucuya da taşınabilir.
- **Bilerek ayrı tutulanlar:** SDDM, Kurulum Yardımcısı, sürücü tanıma, Windows'un yanına kurulum, hazırda
  bekletme masaüstüne özgü. Masaüstü kurucusu şu an tek dosya; ortak kısım Faz 2'de `angora_kurulum` modülüne
  taşınacak (iki kurucu da onu çağıracak). O zamana kadar disk düzeni değişirse iki dosya birlikte değişmeli.
- **Hypervisor disk düzeni:** kök 64 GB; kalan alan LVM (`angora` VG) → ince havuz `veri` → tek ince birim
  `gorseller` (XFS) → `/var/lib/libvirt/images` (Cockpit'in öntanımlı havuzu). Faz 2'de makine başına ince birim.
- **Ağ:** systemd-networkd. Server: kablosu takılı ilk kart DHCP. Hypervisor: o kart `vmbr0` köprüsüne (MAC ile
  eşleşir), adres köprüde. Konsol ekranı aynı `10-angora-yonetim.network` dosyasını yazar.
- **Otomatik kurulum:** `angora-sunucu-kur --otomatik ayar.json` (alanlar dosyanın başında). Faz 2'de ISO'ya
  `angora.otomatik=<url>` açılış parametresi.
- **Bilinen eksikler (Faz 1):** disk şifreleme yok (uzaktan kilit açma — dropbear-initramfs — ile Faz 2), RAID
  kurulum ekranında yok (mdadm kurulu), statik IP kurulumda sorulmuyor (kurulumdan sonra konsol ekranından).

## 7. Konsol ekranı (DCUI)

`distro/sunucu/dcui/angora-dcui` — Python curses, ek paket yok. `angora-dcui.service` tty1'deki giriş isteminin
yerini alır; Alt+F2…F6 normal giriş istemidir.

- Ana ekran (parolasız görünür): ürün ve sürüm, makine adı, yönetim adresi (`https://<ip>:8006` ya da
  `ssh <kullanıcı>@<ip>`), arayüzlerin IP'leri, ağ geçidi, DNS, çekirdek, bellek, açık kalma süresi; 5 saniyede
  bir tazelenir. Hypervisor'da donanım sanallaştırması kapalıysa uyarı.
- **F2 Ayarlar** yönetici parolası ister (sudo grubundaki bir hesap; parola `libcrypt` ile `/etc/shadow`'a karşı
  denetlenir, 3 yanlışta 30 sn bekleme). Menü: Ağ ayarları (DHCP / sabit IP, ağ geçidi, DNS), Makine adı,
  Parola değiştir, SSH aç/kapat, Yeniden başlat, Kapat.
- `angora-dcui --durum [--json]` aynı bilgiyi düz yazı/JSON verir; SSH giriş mesajı (`update-motd.d/50-angora`) bunu kullanır.

## 8. Güncelleme kanalı

- Aynı imzalı depo (`https://angora.org.tr/depo`, `kararli` / `deneme`), aynı anahtar (`angora-archive-keyring`).
  Sunucu paketleri `yayinla.sh --ek` ile aynı depoya girer; masaüstü paketlerine bağımlılık yoktur.
- `unattended-upgrades`: Debian güvenlik deposu + Angora `kararli` (Mark çekirdeği ve sunucu paketleri).
  Kendiliğinden yeniden başlatma kapalı; gerekirse giriş mesajı söyler.
- Sürüm: sunucu, masaüstünün son derlemesinin sürümünü taşır (`/root/iso/SURUM` salt okunur okunur); kendi derleme
  sayacı `/root/sunucu/SAYAC`. Paket sürümü `<sürüm>.<derleme>` (ör. `0.8.1`).

## 9. Secure Boot

Masaüstüyle aynı zincir ve aynı anahtar (`distro/build/lxc/guvenli-acilis.sh`): Microsoft imzalı shim → Debian
imzalı GRUB → AngoraOS anahtarıyla imzalı Mark. `distro/sunucu/iso-yaz.sh` aynı betiği çağırır (anahtar
salt okunur); bir bilgisayara bir kez kaydedilen anahtar iki ürünü de açar. Sunucu ISO menüsü metin kipinde,
seri konsol (IPMI/SOL, `ttyS0,115200`) açık, Türkçe harfler menüde düz yazılır (seri hatlar için).
Ağaç dışı modüller (Faz 2: ZFS) DKMS ile kullanıcı makinesinde değil, bizim derleyip AngoraOS anahtarıyla
imzaladığımız paketle gelir (NVIDIA ve scx'teki yöntem).

## 10. Derleme

```bash
# derleme kapsayıcısı (masaüstü hattından ayrı dizin: /root/sunucu)
bash /root/sunucu/repo/distro/sunucu/derle.sh
```
Mark çekirdeği `/root/k`'dan, depo anahtarı paketi `/root/iso/depo`'dan, Secure Boot anahtarı
`/root/iso/anahtar`'dan **salt okunur** alınır. Betik diskte 8 GB'tan az yer varsa durur (masaüstü derlemesi
aynı diski kullanıyor).

## 11. Yol haritası

**Faz 1 — Temel (başladı)**
- [x] Ürün tanımları, mimari, web yönetimi kararı (bu belge)
- [x] Paket setleri ve üst paketler (`angora-sunucu`, `angora-sunucu-web`, `angora-hipervizor`, `angora-sunucu-kur`)
- [x] Konsol ekranı prototipi (durum, F2 ayarları, parola denetimi); etkileşimsiz kısımlar LXC'de sınandı
- [x] Metin kipinde kurucu (Server / Hypervisor, LVM-thin, köprü ağ) — yazıldı, **gerçek diskte denenmedi**
- [x] ISO derleme betiği (tek ISO, BIOS + UEFI/Secure Boot, seri konsol)
- [ ] ISO'yu sanal makinede uçtan uca kurmak (Server ve Hypervisor), Secure Boot açıkken
- [ ] Sunucu paketlerini imzalı depoya (deneme kanalı) yayınlamak
- [ ] Bulut kalıbı (qcow2 + cloud-init açık)

**Faz 2 — Kullanılabilir Hypervisor**
- [ ] Angora Yönetim paneli (angora-paneld + Svelte ön yüz), Incus arka ucu, 3 adımlı akışlar
- [ ] Yedekleme (zamanlanmış), şablonlar, VLAN/bond, kullanıcı/rol/2FA, PCI/GPU aktarma
- [ ] ZFS (imzalı kendi modül paketimiz; OpenZFS'in Linux 7.3 desteği doğrulanacak)
- [ ] Ortak kurulum modülü (`angora_kurulum`), disk şifreleme + uzaktan kilit açma, RAID, otomatik kurulum URL'si
- [ ] Cockpit'ten panele ve libvirt'ten Incus'a geçiş aracı

**Faz 3 — Veri merkezi**
- [ ] Küme (kod ile sunucu ekleme), canlı taşıma, yüksek erişilebilirlik
- [ ] Ceph, OVN tabanlı ağ, çok kiracılı projeler
- [ ] İsteğe bağlı hosting paneli ve VDS satış altyapısı (Faz 5 "Server" girdisi)

## 12. Riskler
- Mark her derlemede değişiyor; sunucuda çekirdek güncellemesi yeniden başlatma ister ve kendiliğinden yapılmaz.
  Uzun süre açık kalan sunucularda çekirdek ile modüller uyuşmazlığına karşı (masaüstünde yaşandı) güncellemeden sonra
  "yeniden başlatma gerekiyor" uyarısı şart.
- Cockpit'in ağ sayfası NetworkManager ister; Faz 1'de networkd kullandığımız için web'den ağ ayarı yok
  (konsol ekranından var). Faz 2'de panel networkd'yi D-Bus ile yönetir.
- Incus'un VM desteği libvirt kadar geniş değil (ör. bazı eski aygıt modelleri); Windows sanal makineleri Faz 2'de
  ayrıca denenmeli.
- OpenZFS'in Linux 7.3 ile derlenmesi doğrulanmadı.
- Kurucu, masaüstü kurucusunun disk düzeninin kopyası; ortak modüle taşınana dek iki yerde bakım gerekir.

## Devir notu (2026-11-15)
**Bitti (depoda, commit yok):** `docs/sunucu.md`, `ROADMAP.md` "Sunucu ailesi" bölümü, `distro/sunucu/`:
`paketler/{sunucu,web,hipervizor,canli}.liste`, `paketle.sh` (4 üst paket; LXC'de üretildi, Depends doğru),
`dcui/angora-dcui` + `.service`, `kur/angora-sunucu-kur` + `.service`, `sistem/kur-sunucu.sh`, `derle.sh`, `iso-yaz.sh`.
LXC'de sınananlar: `bash -n` (tüm betikler), `py_compile`, `angora-dcui --durum/--json`, `--bir-kare` (80x25 sahte
uçbirimde çıkış 0), ağ/makine adı/parola doğrulamaları, libcrypt parola denetimi (doğru/yanlış), kurucu `--diskler`.
**Dikkat:** LXC ayrıcalıklı; `angora-sunucu-kur --diskler` ana makinenin disklerini (sda, nvme0n1) görür.
`--otomatik` LXC'de ASLA gerçek diskle çalıştırılmaz.

**Çalışıyor:** ISO derlemesi, derleme kapsayıcısı:
`systemd-run --unit=sunucu-derle --working-directory=/root/sunucu bash -c "bash /root/sunucu/repo/distro/sunucu/derle.sh > /root/sunucu/derle.log 2>&1"`
(oturumdan bağımsız; durum: `systemctl status sunucu-derle`. Önce `systemctl reset-failed sunucu-derle`.)
Durum: `tail /root/sunucu/derle.log`; çıktı `/root/sunucu/out/angoraos-sunucu-*.iso` (+ `angoraos-sunucu-son.iso`).
İlk deneme bağlamalar çözülmediği için durduruldu (düzeltildi: `umount -R -l`, `bagli_degil` koruması). Depo
kopyası `/root/sunucu/repo` (Windows'tan `tar | ssh` ile eşitlenir).

**Sırada:** derleme sonucunu ve ISO boyutunu not etmek; ara dosyaları temizlemek (`/root/sunucu/rootfs`,
`/root/sunucu/out/iso-work`, ISO kalır); ISO'yu VM'de denemek (mevcut test sanal makinesi başka işe ayrılmış — yeni bir test sanal makinesi
gerekir); Mark6 çekirdek paketi `/root/k`'ya gelince yeniden derlemek (derle.sh en yeni `-angora-mark*` paketini alır);
sunucu paketlerini `yayinla.sh --ek` ile deneme kanalına koymak.
