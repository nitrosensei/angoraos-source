# Mağaza

Amaç: kullanıcı hiçbir zaman "depo", "paket", "Flatpak", "sudo" kelimelerini görmeden uygulama bulur, kurar,
günceller ve kaldırır. App Store kadar sade, Linux'un tüm uygulama dünyasına açık.

## Tek katalog, çok kaynak (kullanıcıya görünmez)

| Kaynak | Ne için | Kullanıcı ne görür |
|---|---|---|
| **Flatpak** (Flathub + Angora uzak deposu) | Masaüstü uygulamalarının varsayılan yolu: yalıtılmış, sürüm bağımsız | "Yükle" |
| **apt** (repo.angoraos.org) | Sistem bileşenleri, sürücüler, kernel, sistem araçları | "Yükle" (gerekirse tek yönetici onayı) |
| **APK** (Android) | Android uygulamaları, masaüstünde pencere olarak | "Yükle", Android rozeti |
| **Steam / Heroic** | Oyunlar | Mağazada vitrin, kurulum kendi istemcisinde |

Aynı uygulama birden fazla kaynakta varsa Mağaza en iyisini seçer (önce Flatpak, sonra apt); kullanıcı
isterse ayrıntılardan değiştirebilir.

## Deneyim
- **Vitrin:** editör seçimleri, kategoriler, "AngoraOS'a yeni gelenler", Türkiye'den geliştiriciler.
- **Uygulama sayfası:** ekran görüntüleri, açıklama (Türkçe), puan ve yorumlar, izinler ("Dosyalarınıza erişir",
  "Mikrofon kullanır") sade dille, boyut, geliştirici, lisans, doğrulanmış geliştirici rozeti.
- **Tek tık:** Yükle → ilerleme halkası → Aç. İndirme Dock'ta da görünür.
- **Güncellemeler:** arka planda; uygulamalar sessiz, sistem güncellemeleri tek ekranda ("Şimdi yeniden başlat / bu gece").
- **Kaldırma:** Launchpad'de basılı tut ya da Mağaza'dan; verileri de silme seçeneği.
- **Geri alma:** sistem güncellemesi sorun çıkarırsa önceki sürüme dönüş (anlık görüntü, btrfs).

## Teknik
- AppStream meta verisi + kendi editoryal katmanımız (Türkçe açıklama, ekran görüntüsü, vitrin) `store.angoraos.org` API'si.
- Arka uç: libflatpak, PackageKit (apt), Android kapsayıcısının paket yöneticisi.
- Arayüz: Angora UI Kit (QML).
- Geliştiriciler için: uygulama gönderme ve doğrulanmış geliştirici süreci (Flathub'daki uygulamalar otomatik gelir).
- Topluluk duvar kâğıtları ve (ileride) temalar da Mağaza'nın "Kişiselleştir" bölümünde.
