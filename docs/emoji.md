# Angora Emoji ve avatar seti

macOS'un kendi emoji seti ve Memoji'si gibi, AngoraOS'un da kendine özgü emoji seti ve kişisel avatar sistemi olacak.

## Angora Emoji
- **Kapsam:** Unicode Emoji'nin tamamı (güncel sürüm, ten rengi ve cinsiyet varyantları dahil, ~3.900 dizi).
  Eksik karakter olmamalı: Noto Color Emoji yalnızca geçiş döneminde yedek.
- **Üslup:** tek tasarım dili. Yumuşak hacim, sıcak ışık, sade çizgi, AngoraOS renk paletiyle uyumlu.
  Küçük boyutta (16 px) okunurluk öncelikli; her emojinin 16/32/160 px kontrol çıktısı alınır.
- **Teknik hat:** her emoji bir SVG kaynak dosyası (`branding/emoji/svg/emoji_u1f600.svg`) →
  `nanoemoji` → **COLRv1** renkli yazı tipi (vektör, her boyutta keskin) + eski uygulamalar için CBDT (bitmap) sürümü.
  Paket: `fonts-angora-emoji`, fontconfig ile sistem genelinde varsayılan emoji yazı tipi.
- **Türkiye'ye özel ek çizimler** (standart dışı karakter eklenemez): çıkartma (sticker) paketi olarak
  (çay bardağı, simit, nazar boncuğu, Ankara keçisi/tavşanı, lale…); mesajlaşma uygulamalarında ve Emoji seçicide.
- **Emoji seçici:** Super+. kısayolu, arama Türkçe anahtar kelimelerle ("gülen", "kalp", "çay").
- **Sıra:** 1) üslup rehberi + 50 temel emoji, 2) yüzler ve eller, 3) tüm set, 4) ten/cinsiyet varyantları.
  Lisans: SIL OFL 1.1 (açık kaynak, başka projeler de kullanabilsin).

## Angomoji (çalışma adı) — kişisel avatar
- Kullanıcı kendi avatarını oluşturur: yüz şekli, ten, saç, göz, kaş, sakal/bıyık, gözlük, başlık, kıyafet, aksesuar.
- **Kullanım yerleri:** giriş ekranı ve hesap resmi, mesajlaşma çıkartmaları (hazır pozlar), NitroDrop'ta
  cihaz/kişi resmi, Angora Senkron ile tüm cihazlarda aynı.
- **Teknik:** parçalı vektör/3B model (glTF) + poz/ifade kütüphanesi; çıkartmalar sistem tarafından PNG/WebP olarak
  üretilir. Mobilde kamera ile yüz ifadesi takibi (Memoji gibi) sonraki faz.
- Avatar verisi yalnızca kullanıcıda ve uçtan uca şifreli senkronda; sunucuda yüz verisi tutulmaz.
