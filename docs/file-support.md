# Dosya sistemi ve dosya biçimi desteği

Kural: kullanıcı bir disk taktığında ya da bir dosyaya çift tıkladığında "bu desteklenmiyor" görmemeli.
Her biçim kutudan çıktığı gibi açılır, Dosyalar'da küçük resmi görünür, boşluk tuşuyla önizlenir (Quick Look gibi).

## Dosya sistemleri

| Dosya sistemi | Destek | Nasıl |
|---|---|---|
| **Btrfs** | Okuma/yazma, **varsayılan** | Anlık görüntü, güncelleme geri alma, sıkıştırma |
| ext4, XFS, F2FS | Okuma/yazma | Mark6 kernel |
| **NTFS** | Okuma/yazma | Kernel `ntfs3` |
| **exFAT**, FAT32 | Okuma/yazma | Kernel |
| **APFS** (Mac) | Okuma (yazma deneysel) | `apfs` kernel modülü (DKMS) |
| HFS+ (eski Mac) | Okuma/yazma (günlüksüz) | Kernel |
| **ZFS** | Okuma/yazma | OpenZFS (DKMS, isteğe bağlı paket; Server'da hazır) |
| bcachefs | Okuma/yazma | Kernel dışı modül (DKMS) |
| ISO 9660, UDF | Okuma (UDF yazma) | Kernel |
| LUKS, BitLocker | Kilit açma | cryptsetup (BitLocker diskleri parolayla açılır) |
| ReFS (Windows Server) | Araştırılacak | Linux'ta olgun sürücü yok |
| **Ağ ve bulut** | SMB, NFS, WebDAV, SFTP, FTP; Google Drive, OneDrive, Dropbox | GVfs/KIO + rclone, Dosyalar'da kenar çubuğunda |
| **Telefonlar** | Android (MTP), iPhone (fotoğraflar ve dosya paylaşımı) | libmtp, libimobiledevice; NitroDrop |

Takılan diskler otomatik bağlanır; Windows'un hızlı başlatmayla kilitli bıraktığı NTFS diskleri için açıklayıcı uyarı
ve "salt okunur aç" seçeneği.

## Dosya biçimleri

| Tür | Biçimler |
|---|---|
| **Görsel** | **AVIF**, **HEIC/HEIF** (iPhone), **JPEG XL**, WebP, PNG, JPEG, GIF (animasyonlu), TIFF, BMP, ICO, SVG, PSD/XCF (önizleme), **RAW** (CR2/CR3, NEF, ARW, RAF, ORF, DNG), OpenEXR, HDR |
| **Video** | AV1, VP9, H.264, H.265/HEVC, ProRes, MPEG-2; MP4, MOV, MKV, WebM, AVI; donanım çözme (VA-API/Vulkan Video) |
| **Ses** | FLAC, ALAC, Opus, AAC, MP3, Vorbis, WAV, AIFF, DSD, WMA |
| **Belge** | PDF, DOCX/XLSX/PPTX, ODF, **Pages/Numbers/Keynote** (içe aktarma), RTF, EPUB, Markdown, TXT |
| **Arşiv** | ZIP, 7z, RAR, TAR (gz/xz/zst/bz2), ISO, DMG (okuma), CAB, AppImage |
| **Paket/uygulama** | .deb, Flatpak (.flatpakref), APK (Android), AppImage: çift tıkla → Mağaza açılır |
| **Yazı tipi** | TTF, OTF, WOFF2, COLRv1 renkli |
| **3B** | glTF, OBJ, STL, FBX (önizleme) |

## Uygulama
- Kütüphaneler: libavif, libheif, libjxl, libwebp, libraw, FFmpeg (tüm çözücüler), GStreamer, Poppler, libarchive,
  LibreOffice (belgeler), libetonyek (Apple belgeleri).
- Patentli biçimler (HEVC vb.) için çözücüler kurulumda hazır gelir; donanım hızlandırma Mesa ve sürücülerle.
- Küçük resimler ve önizleme: tek "Önizleme" servisi tüm biçimler için (Dosyalar, NitroDrop, Mağaza, kabuk ortak kullanır).
- Duvar kâğıtları ve sistem görselleri AVIF/JPEG XL olarak da paketlenebilir (aynı kalitede çok daha küçük).
