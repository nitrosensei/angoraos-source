# Ekosistem: cihazlar arası süreklilik ve senkron

Hedef, Apple ekosistemindeki "her şey birbirini tanır" hissi; ama yalnız kendi cihazlarımızla değil,
**iPhone/iPad/Mac, Android ve Windows** ile de. Temel taş: **NitroDrop** (`ecosystem/nitrodrop`, MIT, Nitrobyte).

## NitroDrop'un AngoraOS'taki yeri

NitroDrop bugün Windows uygulaması: iPhone/Mac ile AirDrop uyumlu dosya paylaşımı, PC↔PC paylaşım,
iPhone bildirim/mesaj/arama, açık sekme/uygulama sürekliliği, ortak pano. Çekirdeği .NET 10 ve çapraz platform:

| Proje | Platform | AngoraOS'ta |
|---|---|---|
| `AirDrop.Core` (protokol, mDNS, HTTPS aktarım) | net10.0 | Olduğu gibi |
| `Nitro.Awdl` (AWDL, Owly portu) | net10.0 + Windows radyo | Linux radyo arka ucu yazılır (nl80211) |
| `Nitro.Continuity` (ANCS, MAP, PBAP, HFP) | net10.0 | Linux Bluetooth arka ucu: BlueZ D-Bus |
| `Nitro.Sync` (sekme/uygulama sürekliliği) | net10.0 | Olduğu gibi |
| `AirDrop.App` (WPF arayüz) | Windows | Yerine kabuk entegrasyonu (QML) |

AngoraOS'ta NitroDrop bir uygulama değil, **sistem servisidir** (`angora-drop`, systemd kullanıcı servisi):
Denetim Merkezi'nde düğme, Dosyalar'da "NitroDrop ile gönder", paylaşım menüsünde hedef, bildirimler
Bildirim Merkezi'nde, arama ekranı kabuğun parçası.

### Linux'un NitroDrop'a getirdikleri
- **Sürücü imzası sorunu yok.** Windows'ta AWDL için imzasız kernel sürücüsü gerekiyor (Secure Boot kapalı, test
  imzası). Linux'ta AWDL, monitör+enjeksiyon destekli Wi-Fi kartlarında nl80211 üzerinden kullanıcı alanından
  çalışır; kernel sürücüsü yazmak ya da Microsoft'a imzalatmak gerekmez. Gerekirse Mark6'ya kendi yamamızı koyarız
  ve kernel'i kendimiz imzalarız (kendi Secure Boot anahtarımız + shim).
- **Arama sesi bilgisayarda.** Windows'ta SCO sesini kullanıcı alanından açacak API yok. Linux'ta BlueZ + PipeWire
  HFP ses yolunu doğrudan verir: iPhone/Android aramaları bilgisayarın mikrofon ve hoparlöründen yapılabilir.
- BLE reklam, GATT sunucu/istemci, MAP/PBAP: BlueZ'de tam erişim.

### Windows tarafı (sürücü imzası)
Windows'taki NitroDrop için sürücü imzası ayrı bir iştir: EV kod imzalama sertifikası + Microsoft Partner
Center "attestation signing". AngoraOS bunu beklemeden çalışır; Windows kullanıcıları AWDL olmadan da
LAN üzerinden AngoraOS ile tam paylaşım yapar.

## Cihaz matrisi

| Karşı cihaz | Dosya/link | Pano | Bildirim/mesaj | Arama | Süreklilik |
|---|---|---|---|---|---|
| **AngoraOS (masaüstü/mobil)** | NitroDrop (yerel) | Evet | Evet | Evet | Evet |
| **iPhone / iPad** | AirDrop uyumlu (AWDL + BLE) | Kısayol ile | ANCS + MAP | HFP | iOS Kısayolu "Bilgisayarda aç" |
| **Mac** | AirDrop uyumlu | Hayır | — | — | — |
| **Android** | Quick Share uyumlu (planlı) + NitroDrop Android uygulaması | Uygulama ile | Uygulama ile | HFP | Uygulama ile |
| **Windows** | NitroDrop (LAN; AWDL opsiyonel) | Evet | — | — | Evet |

## Angora Senkron (donanımlar arası eşitleme)

Kullanıcının tüm AngoraOS cihazları (masaüstü, mobil, ileride tablet) tek hesapta birbirini tanır:

- **Eşleşme:** aynı Angora hesabı ya da yakındaki cihazla 6 haneli kod (NitroDrop'taki sabitlenmiş TLS modeli).
- **Eşitlenenler:** Wi-Fi parolaları, anahtar zinciri (parolalar, passkey), pano, duvar kâğıdı ve görünüm,
  sistem ayarları, tarayıcı sekmeleri, notlar/hatırlatıcılar, kurulu uygulama listesi, Emoji/avatar.
- **Güvenlik:** uçtan uca şifreli. Anahtarlar cihazda (TPM 2.0 / mobilde güvenli bölge); sunucu yalnızca şifreli
  veri görür. Sunucu yoksa yerel ağda doğrudan cihazdan cihaza eşitler. Kendi sunucusunu kurmak isteyen için
  açık kaynak eşitleme sunucusu (Server ürünüyle birlikte).
- **Süreklilik:** bir cihazda yarım kalan iş (sekme, belge, mesaj taslağı) diğerinde Dock'ta öneri olarak çıkar
  (Handoff gibi). Telefon yakındaysa bilgisayarın kilidini açma.

## Çalışma sırası
1. NitroDrop çekirdeğini Linux'ta derle ve testleri çalıştır (`dotnet test`, Windows'a özel testler hariç)
2. LAN üzerinden AngoraOS ↔ Windows NitroDrop paylaşımı (sürücüsüz yol)
3. BlueZ arka ucu: ANCS bildirimleri, MAP mesajlar, PBAP rehber, HFP arama sesi
4. nl80211 AWDL arka ucu: iPhone/Mac ile AirDrop uyumu (desteklenen Wi-Fi kartları listesi)
5. Kabuk entegrasyonu (Denetim Merkezi, paylaşım menüsü, Bildirim Merkezi)
6. Android: Quick Share uyumluluğu + NitroDrop Android uygulaması
7. Angora Senkron: hesap, eşleşme, uçtan uca şifreli eşitleme
