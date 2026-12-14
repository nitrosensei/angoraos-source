# Mimari

## Genel felsefe

AngoraOS ailesi tek bir ortak prensip etrafında kurulur: **kanıtlanmış, geniş donanım desteği olan bir çekirdek üzerine derin özelleştirme**. Sıfırdan bir kernel yazmak (bellek yönetimi, scheduler, sürücü modeli dahil) donanım desteği ekosistemini yeniden inşa etmek anlamına gelir ve bu, küçük/orta ölçekli bir ekip için gerçekçi bir zaman diliminde tamamlanamaz. Bunun yerine üç varyant da Linux çekirdeğini temel alır, ama:

- Kernel derleme parametreleri (`LOCALVERSION`, `EXTRAVERSION`) ve tüm kullanıcı arayüzü marka unsurları AngoraOS kimliğine göre değiştirilir.
- Belirli alt sistemler (init süreci, güvenlik politikaları, gerekirse özel scheduler ayarları) AngoraOS'a özgü şekilde yeniden yazılır/yapılandırılır.
- Hiçbir yerde alt yapı olarak kullanılan Debian/AOSP ismi kullanıcıya görünmez.

## AngoraOS Desktop

- **Taban:** Debian (stable dalı, kararlılık önceliği nedeniyle)
- **Paket yönetimi:** apt tabanlı, ama kendi paket deposu/isimlendirmesiyle sarmalanmış
- **Rebrand noktaları:** kernel version string, `/etc/os-release`, `/etc/issue`, boot splash (Plymouth teması), installer, paket yöneticisi motd/banner

## AngoraOS Mobile

- **Taban:** AOSP (Android Open Source Project) fork'u
- **Tasarım hedefi:** "Linux gibi davranan" bir Android — gereksiz Google servisleri, arka plan telemetri süreçleri ve ağır katmanlar ayıklanır; hedef, düşük/orta segment telefon ve tabletlerde bile akıcı çalışmak
- **Rebrand noktaları:** `build.prop`, boot animasyonu, "Hakkında telefon" ekranı, launcher varsayılanları

## AngoraOS Server

- **Taban:** AngoraOS Desktop ile aynı çekirdek tabanı, headless/minimal profil
- **Hedef:** düşük ayak izi, konteyner ve sanallaştırma dostu, uzaktan yönetim öncelikli

## Sektör profilleri (tüm varyantların üzerine bindirilir)

Üç sektör (son kullanıcı, savunma sanayi, siber güvenlik) ayrı imaj olarak değil, ortak çekirdek üzerine **profil katmanı** olarak kurgulanır — böylece tek bir kod tabanı üç pazarda da bakım yapılabilir kalır. Detaylar `docs/sectors/` altında.
