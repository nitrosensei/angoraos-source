# Açılış logosu

`boot-logo.png` dosyasını bu klasöre koyup yeniden derleyin (`make iso`), açılış ekranında o çizilir.
Dosya yoksa geçici "AngoraOS" yazısı kullanılır.

- Biçim: PNG, şeffaf arka plan (RGBA). Arka plan siyah (#000000) olacak.
- Önerilen boyut: 512×512 veya daha büyük kare. Kernel, ekran yüksekliğinin ~%22'sine sığacak şekilde küçültür.
- Tek renk (beyaz) logo, macOS tarzı açılışta en iyi sonucu verir.
