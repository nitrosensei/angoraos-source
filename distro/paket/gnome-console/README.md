# gnome-console (Terminal) yamaları

Debian 13'ün `gnome-console` 48.0.1-2 paketine üç düzeltme (sürüm `48.0.1-3~angoraN`, GPL-3.0-or-later):

- `angora-custom-liveries.patch`: özel renk düzenleri `a{sv}` sözlüğünden okunurken yanlış biçim (`(&sv)`) kullanıldığı
  için hiç yüklenmiyordu.
- `angora-translucent-body.patch`: saydamlık açıkken tema uç birimin zeminini dolu boyuyordu, masaüstü görünmüyordu.
- `angora-translucent-always.patch`: pencere büyütülünce, yaslanınca ya da tam ekran olunca saydamlık kapanıyordu.

Kullanan: Sistem Ayarları > Terminal (`desktop/angora/terminal_arka.py`).

Derleme (Debian 13): `apt-get source gnome-console`, yamaları `debian/patches`e ve `series`e ekle, `debian/changelog`a sürüm
yaz, `apt-get build-dep .`, `DEB_BUILD_OPTIONS=nocheck dpkg-buildpackage -b -uc -us`. Çıkan .deb `yayinla.sh --ek` ile yayınlanır.
