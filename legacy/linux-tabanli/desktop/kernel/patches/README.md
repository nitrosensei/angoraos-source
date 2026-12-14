# AngoraOS Kernel Patch'leri

Bu dizin, AngoraOS'a özgü Linux kernel değişikliklerini içerir.

## Format

Her patch dosyası `git format-patch` formatında olmalıdır:
```
0001-angoraos-add-custom-sysctl.patch
0002-angoraos-brand-kernel-version.patch
```

## Uygulama

```bash
cd /path/to/linux-source
git am /path/to/patches/*.patch
```

## Kurallar

- Her patch tek bir mantıksal değişikliği içermeli
- Commit mesajı neyin neden değiştirildiğini açıklamalı
- AngoraOS markası ile ilgili patch'ler: `angoraos-brand-*` ön eki
- Güvenlik sertleştirmeleri: `angoraos-hardened-*` ön eki
- Sürüm bilgisi değişiklikleri: `angoraos-version-*` ön eki
