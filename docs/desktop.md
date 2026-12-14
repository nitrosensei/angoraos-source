# Masaüstü mimarisi

> **Karar (2026-11-08):** Olgun pencere motoru + tamamen bizim kabuğumuz. GNOME, XFCE ya da KDE görüntüsü
> hiçbir yerde yok. Pencere motoru macOS'taki WindowServer gibi görünmez bir altyapı; kullanıcının gördüğü
> her piksel AngoraOS tasarım dilinde ve kendi arayüz setimizle (Angora UI Kit) çizilir.

## Katmanlar

```
┌────────────────────────────────────────────────────────────────────┐
│ Uygulamalar: bizim uygulamalar (UI Kit) · GTK/Qt/Flatpak · APK · Steam │
├────────────────────────────────────────────────────────────────────┤
│ Angora Kabuk (QML): Menü çubuğu · Dock · Launchpad · Görev Görünümü     │
│ Denetim Merkezi · Bildirim Merkezi · Arama (Spotlight gibi) · Giriş/Kilit │
├────────────────────────────────────────────────────────────────────┤
│ Angora UI Kit: tasarım belirteçleri, bileşenler, malzemeler, hareket    │
├────────────────────────────────────────────────────────────────────┤
│ Pencere motoru: KWin (Wayland) + bizim efektlerimiz ve betiklerimiz     │
│ (görünmez altyapı; HDR, VRR, çoklu ekran, kesirli ölçek, erişilebilirlik)│
├────────────────────────────────────────────────────────────────────┤
│ Mesa · PipeWire · BlueZ · NetworkManager · systemd · Mark6 kernel       │
└────────────────────────────────────────────────────────────────────┘
```

### Neden KWin motoru
Ubuntu/Mint ile yarışmak için ilk günden şunlar sorunsuz olmalı: Wayland, HDR, VRR, oyunlar (tam ekran,
doğrudan tarama), çoklu ve karışık DPI ekran, tablet/dokunmatik, ekran okuyucu, ekran paylaşımı (xdg-desktop-portal),
X11 uygulamaları (Xwayland). Bunları sıfırdan yazmak yıllar alır. KWin bunları olgun biçimde verir ve
kabuk/efekt/betik ile tamamen özelleştirilebilir. KWin'in kendi kabuğu (Plasma) **kullanılmaz**.

Kabuk motordan bağımsız yazılır (Wayland protokolleri + D-Bus arayüzleri üzerinden). İleride kendi motorumuza
geçmek istersek kabuk ve uygulamalar değişmeden kalır.

## Angora Kabuk

| Bileşen | macOS karşılığı | Not |
|---|---|---|
| Menü çubuğu | Menu bar | Global uygulama menüsü (D-Bus AppMenu; GTK/Qt/Electron), sağda durum simgeleri, saat |
| Dock | Dock | Büyüteç, çalışan göstergesi, son kullanılanlar, çöp kutusu, sürükle-bırak |
| Launchpad | Launchpad | Tam ekran uygulama ızgarası, klasörler, arama |
| Görev Görünümü | Mission Control | KWin efekti olarak: tüm pencereler, masaüstleri |
| Denetim Merkezi | Control Center | Wi-Fi, Bluetooth, NitroDrop, ses, parlaklık, odak modu |
| Bildirim Merkezi | Notification Center | Gruplu bildirimler + bileşenler (widget) |
| Arama | Spotlight | Uygulama, dosya, ayar, hesap makinesi, Mağaza sonuçları |
| Giriş ve kilit ekranı | Login window | Parolasız hesapta doğrudan "Hoş geldiniz"; şifreli diskte parola zaten açılışta sorulur |
| Sistem Ayarları | System Settings | Kenar çubuklu, tek pencere, arama |
| Kurulum Yardımcısı | Setup Assistant | İlk açılış: dil, Wi-Fi, hesap, gizlilik, görünüm |

Pencere süslemeleri (başlık çubuğu, trafik ışığı düğmeleri sola), gölgeler, köşe yuvarlama, arka plan
bulanıklığı (vibrancy) ve açılma/küçülme animasyonları KWin efektleri olarak bizim tarafımızdan yazılır.

## Angora UI Kit (AppKit/SwiftUI karşılığı)

- **Teknoloji:** Qt 6 / Qt Quick (QML), GPU hızlandırmalı, LGPL. Bizim uygulamalar ve kabuk bununla yazılır.
- **Tasarım belirteçleri:** `desktop/ui-kit/tokens.json` (renkler açık/koyu, yazı ölçeği, köşe, boşluk,
  malzemeler, hareket eğrileri). Tek kaynak; QML teması, GTK teması ve Qt Widgets stili bundan üretilir.
- **Bileşenler:** pencere, kenar çubuğu, araç çubuğu, düğme, anahtar, kaydırıcı, liste, tablo, sayfa (sheet),
  açılır pencere (popover), uyarı, arama alanı, sekme, ilerleme, renk seçici, dosya iletişim kutusu.
- **Yazı tipi:** Inter (arayüz, Türkçe karakterler tam), JetBrains Mono (kod). Emoji: Angora Emoji (`docs/emoji.md`).
- **Üçüncü taraf uygulamalar da uyumlu görünsün:** GTK3/GTK4 teması, Qt Widgets stili, ikon teması ve imleç
  seti aynı belirteçlerden üretilir. libadwaita uygulamaları için vurgu rengi ve açık/koyu tercihi portal üzerinden verilir.

## Çalışma sırası
1. UI Kit belirteçleri + temel bileşenler
2. Kabuk iskeleti: menü çubuğu, dock, duvar kâğıdı (KWin üzerinde, test sanal makinesinde)
3. Pencere süslemesi ve efektler (gölge, bulanıklık, animasyon)
4. Launchpad, Denetim Merkezi, Bildirim Merkezi, Arama
5. Giriş ve kilit ekranı, Kurulum Yardımcısı
6. Sistem Ayarları, Dosyalar, Mağaza
