@echo off
chcp 65001 >nul
if not defined ANGORA_DENEME (
  net session >nul 2>&1 || (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
  )
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$k = [IO.File]::ReadAllText('%~f0', [Text.Encoding]::UTF8); Invoke-Expression ($k -split '#PS-BASLA#', 3)[2]"
exit /b
#PS-BASLA#
# AngoraOS için Windows'ta yer açar: C: sürücüsü Windows'un kendi aracıyla küçültülür (Disk Yönetimi → Birimi
# Küçült ile aynı). BitLocker açıkken de çalışır; şifreleme, Secure Boot ve dosyalar olduğu gibi kalır.
# Yönetici izni ister. ANGORA_DENEME=1 ile hiçbir şeyi değiştirmeden yalnız hesaplar.
$ErrorActionPreference = 'Stop'
try { $Host.UI.RawUI.WindowTitle = 'AngoraOS için yer aç' } catch {}
function Bitir($kod) { if (-not $env:ANGORA_DENEME) { Write-Host ''; Read-Host 'Kapatmak için Enter' | Out-Null }; exit $kod }
Write-Host ''
Write-Host 'AngoraOS için yer aç' -ForegroundColor Cyan
Write-Host "Windows sürücünüz (C:) Windows'un kendi aracıyla küçültülür."
Write-Host 'BitLocker, Secure Boot, Windows ve dosyalarınız olduğu gibi kalır.'
Write-Host ''
try {
  $p = Get-Partition -DriveLetter C
  $s = Get-PartitionSupportedSize -DriveLetter C
} catch {
  Write-Host "C: sürücüsü okunamadı: $($_.Exception.Message)" -ForegroundColor Red
  Bitir 1
}
$pay = 20GB   # Windows'ta güncellemeler ve yeni dosyalar için bırakılan en az boş alan
$enCok = [math]::Floor(($p.Size - $s.SizeMin - $pay) / 1GB)
if ($enCok -lt 40) {
  Write-Host "Yeterli yer yok: şu an en fazla $([math]::Max(0, $enCok)) GB ayrılabiliyor, AngoraOS için en az 40 GB gerekir." -ForegroundColor Yellow
  Write-Host "Gereksiz dosyaları silin ya da Disk Temizleme'yi çalıştırın, sonra yeniden deneyin."
  Bitir 1
}
$oneri = [math]::Min(100, $enCok)
Write-Host "C: sürücüsü: $([math]::Round($p.Size / 1GB)) GB. AngoraOS'a 40 ile $enCok GB arasında yer ayrılabilir."
$g = if ($env:ANGORA_DENEME) { '' } else { Read-Host "Kaç GB ayrılsın? (yalnız Enter: $oneri GB)" }
if ([string]::IsNullOrWhiteSpace($g)) { $g = $oneri }
$sayi = 0
if (-not [int]::TryParse("$g".Trim(), [ref]$sayi) -or $sayi -lt 40 -or $sayi -gt $enCok) {
  Write-Host "Lütfen 40 ile $enCok arasında bir sayı yazın." -ForegroundColor Yellow
  Bitir 1
}
$yeni = $p.Size - [int64]$sayi * 1GB
if ($env:ANGORA_DENEME) {
  Write-Host "DENEME: C: $([math]::Round($p.Size / 1GB)) GB -> $([math]::Round($yeni / 1GB)) GB olurdu; $sayi GB AngoraOS'a ayrılırdı."
  exit 0
}
Write-Host "C: sürücüsünden $sayi GB ayrılıyor, birkaç dakika sürebilir..."
try {
  Resize-Partition -DriveLetter C -Size $yeni
} catch {
  Write-Host "Küçültülemedi: $($_.Exception.Message)" -ForegroundColor Red
  Write-Host "Aynı işlemi Disk Yönetimi'nde de yapabilirsiniz: C: sürücüsüne sağ tıklayıp 'Birimi Küçült'."
  Bitir 1
}
Write-Host ''
Write-Host "Tamam: $sayi GB boş alan AngoraOS için ayrıldı." -ForegroundColor Green
Write-Host "Bilgisayarı AngoraOS kurulum belleğinden başlatıp kurulumda 'Windows'un yanına kur'u seçin."
Bitir 0
