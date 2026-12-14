# Stok duvar kâğıtları

Logolu, prosedürel olarak üretilen 5 tasarım. Her biri 8K'da çizilip küçültülür:
7680×4320 (8K), 5120×2880 (5K), 3840×2160 (4K), 2560×1440, 1920×1080.

| Tasarım | Tema |
|---|---|
| `gece` | Lacivert-mor gece, parlayan logo (varsayılan koyu) |
| `tiftik` | Altın-krem ipeksi dalgalar (Ankara tiftiği) |
| `kapadokya` | Gün batımında peri bacaları |
| `bogaz` | Boğaz mavisi dalgalar |
| `acik` | Açık tema, kabartma logo (varsayılan açık) |

Önizlemeler `onizleme/` altında. Tam set (JPEG, kalite 95) depoya konmaz:
`<çıktı_klasörü>/<tasarım>/angoraos-<tasarım>-<G>x<Y>.jpg`.

Yeniden üretmek (derleme makinesinde):

```bash
apt install python3-numpy python3-pil python3-scipy librsvg2-bin
python3 generate.py <çıktı_klasörü> onizleme            # hepsi
python3 generate.py <çıktı_klasörü> onizleme kapadokya  # tek tasarım
```

Fotoğraflar: Emre, Türkiye fotoğrafçılarının ücretsiz verdiği fotoğrafları `C:\Users\Emre\Desktop\angora-wp`
klasöründe topluyor. Hepsi gelince oradan alınıp `fotograflar/` altına,
fotoğrafçı adı ve izin bilgisiyle eklenecek.
