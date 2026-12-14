# AngoraOS Desktop

Debian tabanlı, tamamen rebrand edilmiş masaüstü işletim sistemi.

## Hızlı başlangıç

```bash
# 1. Toolchain kontrolü
make setup

# 2. Desktop kök dosya sistemi + kernel + boot imajı
make build

# 3. QEMU'da test et
make run-desktop
```

## Dizin yapısı

```
desktop/
├── kernel/
│   ├── patches/     AngoraOS'a özgü kernel patch'leri
│   └── config/      Kernel derleme yapılandırmaları + README
├── branding/         os-release, issue şablonları
└── build/            Build betikleri
```

## Build süreçleri

### Kök dosya sistemi
```bash
bash scripts/build-rootfs.sh desktop build-output/rootfs
```
Debian stable minimal kurulum + AngoraOS branding uygulanır.

### Kernel derleme
```bash
bash scripts/fetch-kernel.sh    # Kernel kaynağını çek
bash scripts/build-kernel.sh    # LOCALVERSION=-angoraos ile derle
```

### Boot imajı
```bash
bash scripts/create-boot-image.sh   # Disk imajı + initramfs oluştur
```

### QEMU test
```bash
bash scripts/run-qemu.sh desktop bios    # BIOS modu
bash scripts/run-qemu.sh desktop efi     # EFI modu
```

## Rebrand noktaları

| Dosya | Konum |
|-------|-------|
| os-release | `branding/os-release.template` |
| issue | `branding/issue.template` |
| kernel | `LOCALVERSION=-angoraos` |
| hostname | `angoraos` |

Detaylar: `docs/branding.md`
