# AngoraOS logosu

Tavşan amblemi (Emre'nin seçimi, 2026-11-08). Kaynak görsel potrace ile vektöre çevrildi, arka plan şeffaf.

| Dosya | Kullanım |
|---|---|
| `angoraos-logo-beyaz.svg` | Koyu zemin (açılış ekranı, koyu tema) |
| `angoraos-logo-siyah.svg` | Açık zemin (dokümanlar, açık tema) |
| `kaynak-orijinal.png` | Orijinal (siyah arka planlı) görsel |

Açılış ekranı için PNG üretimi (WSL'de):

```bash
rsvg-convert -h 1024 branding/logo/angoraos-logo-beyaz.svg -o kernel/assets/boot-logo.png
```
