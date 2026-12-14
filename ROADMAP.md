# AngoraOS Yol Haritası

İlk hedef: kurulabilir, düz masaüstü sürümü (Desktop). Diğer ürünler bunun üzerine kurulur.

## Faz 0 — Temel ve kimlik
- [x] Logo (SVG, beyaz/siyah)
- [x] Stok duvar kâğıtları: Gece, Tiftik, Kapadokya, Boğaz, Açık (1080p → 8K)
- [x] Açılış ekranı tasarımı (Rust prototipte doğrulandı: logo, çubuk, kısayollar, sessiz açılış)
- [x] Test sanal makinesi (sanal makine ortamı) ve yerel bilgisayarlarda deneme
- [x] Dağıtım kimliği: os-release / lsb-release / issue → "Angora GNU/Linux"
- [x] Mark6 kernel ayar parçası (`-angora-mark6`; Mark1 → Mark6, 2026-11-15)
- [x] Plymouth açılış teması (logo + çubuk + şifreli disk parolası)
- [x] Lisans modeli kararı: kaynak kod GNU GPL v3, marka (AngoraOS/Angora/Vaşak, logo) ayrı marka politikasıyla korunur (`LICENSE`, `TRADEMARKS.md`; 2026-12-14)
- [x] Türkiye fotoğrafçılarından 38 fotoğraf işlendi (`branding/wallpapers/fotograflar`, künye + boyutlar)
- [ ] Fotoğrafçı adları/yazılı izinler künyede tamamlanacak; 1080p altı 7 fotoğrafın büyük aslı
- [ ] Topluluk duvar kâğıdı gönderimi (`docs/community-wallpapers.md`; ön kontrol betiği hazır)
- [ ] Sistem sesleri, zil ve bildirim sesleri: Apple tarzı, FL Studio ile
- [ ] Angora Emoji (COLRv1) + Angomoji avatar (`docs/emoji.md`)

## Faz 1 — İlk açılan imaj
- [ ] Derleme hattı (WSL): mmdebstrap ile kök dosya sistemi, Angora paketleri, canlı ISO
- [x] Mark6 kernel derlemesi (Linux 7.3.4 kararlı + ayar parçası, `linux-image-7.3.4-angora-mark6` + `angora-cekirdek` üst paketi)
- [ ] Kimlik paketi `angora-base-files`: hiçbir yerde "Debian" görünmesin (os-release, issue, motd, GRUB/önyükleyici adları)
- [ ] Sessiz açılış: önyükleyici menüsüz, `quiet splash`, Plymouth teması
- [ ] Test sanal makinesinde canlı ISO'dan açılış

## Faz 2 — Masaüstü ortamı (macOS tarzı, `docs/desktop.md`)
- [x] Karar: KWin görünmez motor + tamamen bizim kabuk (QML) + Angora UI Kit
- [x] UI Kit tasarım belirteçleri (`desktop/ui-kit/tokens.json`)
- [ ] Kabuk: menü çubuğu, dock, Launchpad, Görev Görünümü, Denetim/Bildirim Merkezi, Arama
- [ ] Pencere süslemeleri ve efektler (gölge, bulanıklık, animasyon)
- [ ] Tüm dosya sistemleri ve biçimler (AVIF, HEIC, JXL, RAW, APFS, NTFS…) + önizleme (`docs/file-support.md`)
- [ ] Oturum açılışı: parolasızsa doğrudan, "Hoş geldiniz" (hesap/parola ayarları burada)
- [ ] Sistem Ayarları, Dosyalar, Uygulama Mağazası (Flatpak + apt)
- [ ] Türkçe Q klavye ve yerelleştirme varsayılan

## Faz 3 — Kurulum ve kurtarma
- [ ] macOS tarzı kurulum ekranı (ayrıntılar mobil hazırlanırken netleşecek)
- [ ] Disk şifreleme (LUKS, BitLocker benzeri): açılışta parola yalnızca şifreli diskte
- [ ] Network Recovery: ağ üzerinden kurtarma/yeniden kurma (macOS Internet Recovery gibi)
- [ ] Güncelleme sistemi ve kendi paket deposu (repo.angoraos.org)
- [ ] Sürüm politikası: sürüm başına güncelleme akışı (markN), format atmadan isteğe bağlı yükseltme, yeni sürümden 90 gün sonra destek sonu (`docs/surum-politikasi.md`; kod hazır, yayına alınmadı)
- [ ] Secure Boot (imzalı shim + imzalı Mark6)

## Faz 3b — Ekosistem (`docs/ecosystem.md`)
- [x] NitroDrop alt modül olarak eklendi (`ecosystem/nitrodrop`)
- [ ] NitroDrop çekirdeği Linux'ta (LAN paylaşımı), BlueZ arka ucu (bildirim, mesaj, arama sesi), nl80211 AWDL
- [ ] Android uyumu (Quick Share + NitroDrop Android)
- [ ] Angora Senkron: uçtan uca şifreli cihazlar arası eşitleme

## Faz 3c — Mağaza (`docs/app-store.md`)
- [ ] Tek katalog: Flatpak + apt + APK, Türkçe vitrin, tek tık kurulum, sessiz güncelleme

## Faz 4 — Uygulama uyumu
- [ ] Steam/Proton, Epic (Heroic) hazır
- [ ] APK/Android uygulamaları gömülü (binder + kapsayıcı, masaüstünde pencere olarak)

## Sunucu ailesi (`docs/sunucu.md`, `distro/sunucu/`)
Aynı taban (Debian 13 + Mark6 + aynı imzalı depo ve Secure Boot anahtarı), farklı paket seti. Server ve Hypervisor tek ISO'da.

### AngoraOS Server
- [x] Ürün tanımı ve mimari; paket setleri (`paketler/*.liste`) ve üst paketler (`angora-sunucu`, `angora-sunucu-web`)
- [x] Konsol ekranı (DCUI) prototipi: makine adı, IP, sürüm, yönetim adresi; F2 → ağ, makine adı, parola, SSH, yeniden başlat, kapat
- [x] Metin kipinde kurucu (masaüstü kurucusunun disk düzeni ve ilerleme protokolü); SSH, kendiliğinden güvenlik güncellemeleri, cloud-init
- [x] ISO derleme betiği (`derle.sh`, LXC'de `/root/sunucu`; BIOS + UEFI/Secure Boot, seri konsol)
- [ ] ISO'yu sanal makinede uçtan uca kurmak; sunucu paketlerini deneme kanalına yayınlamak
- [ ] Bulut kalıbı (qcow2, cloud-init açık); otomatik kurulum adresi; disk şifreleme + uzaktan kilit açma; RAID
- [ ] Ortak kurulum modülü (masaüstü + sunucu aynı disk kodunu kullansın)

### AngoraOS Hypervisor
- [x] Karar: Faz 1 Cockpit + Makineler (:8006); Faz 2 kendi panelimiz (Angora Yönetim) + Incus; Proxmox paketleri kullanılmaz (kendi çekirdeği, Secure Boot, marka)
- [x] Üst paket `angora-hipervizor` (KVM/QEMU, UEFI + sanal TPM, libvirt); kurulumda köprü ağ (`vmbr0`) ve LVM-thin havuzu
- [ ] Angora Yönetim paneli: 3 adımda sanal makine, kapsayıcılar, konsol, anlık görüntü, yedek, şablonlar, depolama, VLAN/bond, kullanıcı/rol/2FA, grafikler
- [ ] ZFS (kendi imzalı modül paketimiz), PCI/GPU aktarma, NFS/iSCSI
- [ ] Küme, canlı taşıma, yüksek erişilebilirlik, Ceph, OVN (Faz 3)

## Mobil (AngoraOS Mobile — tablet/telefon, `docs/mobil.md`)
- [x] İlk açılış X606F'de: kendi 4.9.302-angora-mark6-mobil çekirdeği, Android 9 donanım katmanı, ekran kartı ile çizim, USB ağ + SSH
- [ ] iPadOS kıvamında mobil kabuk: kilit ekranı, sayfalı ana ekran + dock, Kontrol Merkezi, Bildirim Merkezi, ev çubuğu ve uygulama değiştirici
- [ ] Uygulama desteği: Linux uygulamaları (Debian/Flatpak, dokunmatik uyumlu) + Android uygulamaları (APK, Waydroid; çekirdekte binder aygıtları hazır), ikisi aynı ana ekranda ve Mağaza'da
- [ ] DeX benzeri masaüstü modu: harici ekran algılanınca (görüntü çıkışlı cihazlar) masaüstü kabuğu dış ekranda; PC'ye bağlanınca AngoraOS bağlantı programıyla PC'de pencere (USB/Wi-Fi, NitroDrop altyapısı; X606F'nin USB-C'si görüntü vermiyor, bu yol onda da çalışır); Kontrol Merkezi'nden elle geçiş
- [ ] Telefonlar: aynı kabuk dikey düzende
- [ ] Angora Kurtarma (mobil): kendi recovery görüntümüz — Sistemi Başlat/Kapat/Fastboot, imzalı güncelleme + önceki sürüme dönüş, Sistemi Onar, yedekle/geri yükle, fabrika ayarları, günlükler, pil, USB ağı (10.15.19.82: tarayıcı, SSH, telnet), başarısız açılış sayacı; Donanım Testi hem kurtarmada hem sistemde (`docs/mobil.md` bölüm 10)

## Faz 5 — Diğer ürünler
- [ ] Desktop Console, Desktop Pro
- [ ] Server: VDS ve isteğe bağlı hosting paneli (temel Server/Hypervisor yukarıda "Sunucu ailesi"nde)
- [ ] Raspberry, Siber Güvenlik, Mobile, WSL

## Mark7 planları
- [ ] **OEM üreticiler** — Emre'nin fikri; Emre düşünüp planlayacak (Nitro NB-0016#51). Plan netleşmeden iş yapılmaz.

## Arşiv
- Rust Mark1 prototipi (`legacy/mark1-rust`): Limine ile açılan kendi kernel; açılış/arayüz tasarımlarını
  denemek için kullanıldı, artık geliştirilmiyor.
