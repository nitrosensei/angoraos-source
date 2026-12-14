# AngoraOS Server

AngoraOS Desktop ile aynı çekirdek tabanını kullanan, headless/minimal ayak izli sunucu varyantı.

## Hızlı başlangıç

```bash
# 1. Server kök dosya sistemi + kernel + boot imajı
make build

# 2. QEMU'da test et
make run-server
```

## Farkları (Desktop'a kıyasla)

| Özellik | Desktop | Server |
|---------|---------|--------|
| Masaüstü ortamı | Var | Yok |
| Gereksiz paketler | Dahil | Hariç |
| Varsayılan profil | Son kullanıcı | Headless |
| Paket boyutu | ~2GB | ~800MB |

## Kök dosya sistemi
```bash
bash scripts/build-rootfs.sh server build-output/rootfs-server
```
Minimal paket seti: systemd, networking, SSH, kernel image.

## Server'a özgü yapılandırma
- Headless kurulum (masaüstü yok)
- SSH erişimi varsayılan açık
- Konteyner desteği (Docker/Podman ready)
- Düşük kaynak tüketimi (256MB RAM yeterli)

## Durum

v1 iskelet hazır. Desktop ile aynı build pipeline'ını kullanır.
