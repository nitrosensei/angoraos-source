# Marka / Rebrand Stratejisi

Hedef: kullanıcı hiçbir noktada "bu aslında Debian/AOSP" izlenimine kapılmamalı. Bunun emsalleri var — SteamOS (Arch tabanlı, hiçbir yerde "Arch" yazmaz) ve Pop!_OS (Ubuntu tabanlı, tamamen kendi markası) tam olarak bunu başarıyor.

## Masaüstü rebrand kontrol listesi

| Nokta | Varsayılan (Debian) | AngoraOS |
|---|---|---|
| `uname -r` çıktısı | `...-amd64` | `...-angoraos` (kernel `LOCALVERSION` ile) |
| `/proc/version` | "Debian ..." derleyici bilgisi | AngoraOS derleme bilgisi |
| `/etc/os-release` | `NAME="Debian GNU/Linux"` | `NAME="AngoraOS"` |
| `/etc/issue`, `/etc/motd` | Debian karşılama mesajı | AngoraOS karşılama mesajı |
| Boot splash (Plymouth) | Debian logosu | AngoraOS logosu |
| Kurulum sihirbazı | Debian installer teması | AngoraOS installer teması |
| Paket yöneticisi banner'ı | apt/dpkg varsayılanı | AngoraOS depo görünümü |

## Mobil rebrand kontrol listesi

| Nokta | Varsayılan (AOSP) | AngoraOS |
|---|---|---|
| `build.prop` (`ro.product.brand`, `ro.product.model` vb.) | Generic AOSP değerleri | AngoraOS değerleri |
| Boot animasyonu | AOSP varsayılan animasyonu | AngoraOS animasyonu |
| "Telefon hakkında" ekranı | AOSP/Android sürüm bilgisi | AngoraOS sürüm bilgisi |
| Launcher / varsayılan duvar kağıdı | AOSP varsayılanı | AngoraOS kimliği |

## Henüz karar verilmemiş

- Logo, renk paleti, tipografi
- Tam ürün isimlendirmesi (örn. "AngoraOS Desktop" mu "Angora Linux" mu, mobil için "AngoraOS Mobile" mu "Angora Mobile" mu)
- Marka tescili / domain durumu (TÜRKPATENT ve angoraos.* domain kontrolü henüz yapılmadı)
