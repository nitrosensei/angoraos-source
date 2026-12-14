# Mimari

> **Karar (2026-11-08):** AngoraOS **Linux tabanlı**, açık kaynak ve ücretsiz bir dağıtım. Hedef,
> Ubuntu ve Linux Mint ile kafa kafaya yarışan, bilgisayara doğrudan kurulan bir işletim sistemi.
> Docker ya da macOS altında çalışan bir araç değil. Kendi kernelimizi sıfırdan yazma denemesi
> (Rust Mark1) `legacy/mark1-rust/` altında arşivde. "Mark" adı artık bizim Linux kernel derlememizin adı (şu an Mark6).

## Temel ilkeler

1. **Linux ekosistemiyle tam uyum.** Linux sürücüleri, kütüphaneleri, Steam/Proton, Flatpak,
   GTK/Qt uygulamaları ve sunucu yazılımları olduğu gibi çalışır. Redox gibi uyumsuz bir sistem değil.
2. **Kimlik bizim.** Paket tabanı Debian, ama sistem her yerde **Angora GNU/Linux** olarak görünür:
   `os-release`, `lsb_release`, `uname`, açılış ekranı, önyükleyici girdisi, oturum açılışı. Kullanıcı hiçbir
   yerde "Debian GNU/Linux" görmez. `ID_LIKE=debian` yalnızca uyumluluk için durur.
3. **Mark6 kernel.** En güncel kararlı Linux (şu an 7.3.4, `distro/kernel/VERSION`) + bizim ayar parçamız (`distro/kernel/angora-mark6.config`)
   + gerektiğinde kendi yamalarımız. `uname -r` → `7.3.y-angora-mark6`. Masaüstü tepkiselliği,
   binder (Android), KVM (Server/Pro), dm-crypt (disk şifreleme) baştan açık.
4. **macOS kalitesinde arayüz.** Açılıştan masaüstüne tek tasarım dili, sessiz açılış, log spam yok.
5. **Tek taban, çok ürün.** Desktop, Server, Raspberry, Siber Güvenlik, Mobile ve WSL aynı paket
   tabanı ve kernelden, profil (paket seti + ayar) farklarıyla üretilir.

## Katmanlar

```
┌──────────────────────────────────────────────────────────────┐
│  AngoraOS masaüstü: kendi kabuğumuz (Wayland), menü çubuğu, dock │
├──────────────┬──────────────┬──────────────┬─────────────────┤
│ Linux        │ Steam/Proton │ Android/APK  │ Sanal makineler  │
│ uygulamaları │ Heroic (Epic)│ (binder +    │ (KVM, VDS)       │
│ GTK/Qt/Flatpak│             │  kapsayıcı)  │                  │
├──────────────┴──────────────┴──────────────┴─────────────────┤
│  Sistem: systemd, PipeWire, NetworkManager, Mesa, apt + Flatpak │
├──────────────────────────────────────────────────────────────┤
│  Açılış: önyükleyici (menüsüz) → Plymouth "angora" teması        │
├──────────────────────────────────────────────────────────────┤
│  Mark6 kernel (Linux, -angora-mark6) + standart Linux sürücüleri │
└──────────────────────────────────────────────────────────────┘
```

## Paketler ve depo

- Kendi depomuz: `repo.angoraos.org` (Debian stable tabanı aynalanır, Angora paketleri üstte).
- Angora paketleri: `angora-base-files` (kimlik), `angora-cekirdek` (güncel çekirdeği çeker), `angora-plymouth-theme`,
  `angora-desktop` (kabuk), `angora-wallpapers`, `angora-installer`, `angora-recovery`.
- Uygulama mağazası: apt + Flatpak tek arayüzde.

## Açılış ve oturum akışı

1. **Önyükleyici:** menü ve yazı yok (Secure Boot için imzalı shim + imzalı Mark6 hedefleniyor).
2. **Plymouth "angora" teması** (`distro/plymouth/angora`): siyah zemin, logo, ince ilerleme çubuğu,
   yükleme sürerken altta "Esc Günlük" ipucu (Esc, açılış kayıtlarını gösterir).
3. **Disk şifreliyse** (LUKS, BitLocker benzeri): parola Plymouth ekranında sorulur.
   Disk şifreli değilse açılışta parola sorulmaz.
4. **Yükleme biter:** çubuk ve ipucu kalkar, sadece logo kalır.
5. **Masaüstü ortamı devralır:** oturum açılışı ("Hoş geldiniz"), hesap ve parola ayarları masaüstü
   ortamının işidir.

Bu akış önce Rust prototipte tasarlanıp sanal makinede denendi; Linux tarafında Plymouth ile birebir yeniden yapıldı.

## Masaüstü ortamı

Ayrıntı: [desktop.md](desktop.md). Motor: KWin (görünmez altyapı), kabuk ve UI Kit bizim (Qt/QML).

GNOME/KDE tarzı değil, **macOS gibi oturaklı**: üstte global menü çubuğu, altta dock, tek tutarlı
tasarım dili, sakin animasyonlar, az ama özenli ayar. Kabuk tamamen bizim (Wayland üzerinde), mevcut
bir Linux masaüstü yeniden boyanmaz. Uygulamalar standart Linux uygulamaları olarak çalışır.
Stok duvar kâğıtları `branding/wallpapers/` (1080p'den 8K'ya).

## Kurulum ve kurtarma

- **Kurulum:** macOS kurulum ekranı gibi (ayrıntıları Emre mobil hazırlanırken belirtecek).
- **Network Recovery:** macOS Internet Recovery benzeri. Diskteki kurtarma bölümü (küçük Angora +
  kurtarma uygulaması: yeniden kur, disk aracı, yedekten geri yükle, terminal). Bölüm bozuksa
  UEFI HTTP Boot ile kurtarma imajı ağdan (`recovery.angoraos.org`) indirilip açılır.

## Ürünler

### Desktop (3 varyant)

| Varyant | Hedef | Öne çıkanlar |
|---|---|---|
| **Desktop** | Günlük işler | Ofis, tarayıcı, medya; APK desteği; sade kurulum. **İlk çıkacak sürüm.** |
| **Console** | Oyun konsolu deneyimi (SteamOS benzeri) | Steam, Epic (Heroic); TV/gamepad arayüzü; açılışta oyun kabuğu |
| **Pro** | Oyun PC'leri, ileri mühendislik | Performans profili; GPU hesaplama; CAD/simülasyon/geliştirici araçları |

Tüm masaüstü varyantlar APK çalıştırır (Android uygulamaları masaüstünde yerel pencere olarak).

### Server

- Sanallaştırma sistemin parçası (KVM + kendi yönetim katmanımız).
- Kurulumda kullanım alanı seçilir, sistem buna göre şekillenir. Örnek: "hosting sağlayıcıyım +
  sanallaştırma yapacağım" → VDS oluşturma/yönetme açılır.
- **AngoraOS hosting yönetim paneli:** kendi panelimiz, isteğe bağlı.
- *Durum: kayıt altında, dalları sonraki fazlarda.*

### Raspberry, Siber Güvenlik, Mobile, WSL

- **Raspberry:** aarch64, Pi sürücüleri (GPIO, I2C, SPI, kamera), hafif profil.
- **Siber Güvenlik:** ayrı dağıtım; güvenlik araç seti, adli bilişim modu (diske yazmayan canlı açılış).
- **Mobile:** aarch64, Android uygulama uyumu, macOS tarzı kurulum.
- **WSL:** Windows içinde AngoraOS (rootfs dağıtımı).

## Geliştirme ve test ortamı

- **Derleme:** derleme makinesi (Debian 13).
- **Test:** sanal makine ortamında test sanal makinesi (UEFI) ve yerel bilgisayarlar.
