# AngoraOS sürüm ve destek politikası

## Kısaca (kullanıcı için)

- Her AngoraOS sürümü (0.6 Mark6, 0.8 Mark8 …) **kendi güncelleme akışından** güvenlik ve hata düzeltmelerini alır.
- Yeni sürüm çıkınca bilgisayarınız sizi **zorla yükseltmez**. Ayarlar → Yazılım Güncelleme'de
  "Yeni sürüm: AngoraOS 0.8 (Mark8) — Yükselt" kartı çıkar. Yükseltme ücretsizdir, yeniden kurmak (format) gerekmez;
  dosyalarınız, ayarlarınız ve uygulamalarınız korunur.
- Yeni sürüm çıktığı gün, bir önceki sürümün **son destek günü** ilan edilir: yeni sürümün yayınından **90 gün** sonra.
  Son 30 günde uyarı (bildirim + turuncu kart), destek bitince kırmızı kart ve iki günde bir hatırlatma gelir.
- Destek biten sürüm çalışmaya devam eder, ama yeni güvenlik açıkları kapatılmaz. Yükseltme her zaman tek dokunuştur.

## Sayılar ve gerekçe

| Kural | Değer | Neden |
|---|---|---|
| Önceki sürümün desteği | yeni sürümden sonra **90 gün** | Küçük ekip; sürümler arası geçiş ücretsiz ve yerinde. 3 ay, tatil/sınav dönemi gibi ertelemelere yeter; Fedora/Ubuntu ara sürümlerine göre kısa ama yükseltme bir dokunuş. |
| Uyarı başlangıcı | son destek gününden **30 gün** önce | Bir ay: kullanıcı uygun bir günü seçebilsin. |
| İlan edilen tarih | **öne çekilmez** (`--eol` öne çekmeyi `--zorla` olmadan reddeder) | Tarih kullanıcıya verilmiş sözdür. Tek istisna: Debian tabanının desteği biterse. |
| Aynı anda desteklenen | pratikte 2 (en yeni + bir önceki) | Herkese açık sürümler en çok ~2 ayda bir çıkarsa 90 gün kuralı bunu sağlar. Deneme ISO'ları sürüm sayılmaz (listeye `--surum-ac` ile girmeyen sürüm "yayımlanmamış"tır). |
| Yükseltme engelleri | pilde ve şarj < **%50**, kökte boş yer < **4 GB** (ya da indirmenin 2 katı + 1 GB) | Yarıda kalan yükseltme en kötü senaryo; prizde sınırsız. |

Debian tabanı: bugün tüm sürümler Debian 13 (trixie). Debian'ın güvenlik güncellemeleri doğrudan Debian'dan gelir;
bizim akışlarımız yalnız Angora paketlerini ve **AngoraOS çekirdeğini** (şu an linux-image-…-angora-mark6 + angora-cekirdek) taşır. Asıl yük çekirdektir: çekirdek
düzeltmesi `--ek … --tum-desteklenen` ile desteği süren **bütün** akışlara aynı anda konur. Bir sürümün desteği,
tabanının Debian güvenlik desteğini (trixie: 2028 ortası) aşamaz.

## Depo düzeni (https://angora.org.tr/depo)

| Akış (Suite = Codename) | İçerik |
|---|---|
| `mark6`, `mark8`, … | Her sürümün kendi akışı. Kurulu sistem `Suites: markN` ile buna bakar. |
| `kararli` | **Eski ad, değişmez.** 0.6 ve öncesi kurulumlar buna bakıyor. `surumler.json`'daki `kararli_takma_ad` sürümünün (0.6) akışının birebir kopyasıdır; yalnız o sürümün paketlerini alır. Origin/Label/Codename değiştirilmez (apt, Codename değişince güncellemeyi reddeder). |
| `deneme` | En yeni, sınanmamış paketler. Sürüm önerisi yapılmaz (hep en yeniyi alır). |

Tümünde `Origin: Angora`, `Label: Angora`, aynı imza anahtarı. Akış adı paketlerin X.Y.n sürümüyle uyumludur:
0.6.20 < 0.8.0, bu yüzden yükseltme hep ileri gider.

### surumler.json (+ surumler.json.asc)

Depo kökünde, depo anahtarıyla ayrık imzalı (istemci `sqv`, yoksa `gpgv` ile doğrular; imzasız/bozuk liste
yok sayılır; `olusturma` zamanı eldekinden eskiyse yok sayılır → eski listeyle uyarı gizlenemez).

```json
{
 "bicim": 1,
 "olusturma": "2026-11-15T10:00:00Z",
 "politika": {"destek_gun_sonraki_surumden_sonra": 90, "eol_uyari_gun": 30},
 "kararli_takma_ad": "0.6",
 "surumler": [
  {"ad": "0.6", "mark": 6, "kod": "mark6", "debian": "trixie", "durum": "destekleniyor",
   "yayin_tarihi": null, "eol_tarihi": "2027-02-13", "yukseltme_hedefi": "0.8", "notlar": "", "ara_adim": false},
  {"ad": "0.8", "mark": 8, "kod": "mark8", "debian": "trixie", "durum": "destekleniyor",
   "yayin_tarihi": "2026-11-15", "eol_tarihi": null, "yukseltme_hedefi": null, "notlar": "…", "ara_adim": false}
 ]
}
```

- `durum`: `destekleniyor` | `eol` (istemci ayrıca `eol_tarihi`ne bakar).
- `yukseltme_hedefi`: desteği süren en yeni sürüm; aradaki bir sürüm `ara_adim: true` ise (Debian tabanı değişir)
  önce ona (atlanamaz).
- Ana kopya LXC'de `/root/iso/surumler.json`; `yayinla.sh` her yayında depoya kopyalar ve imzalar.
  Yönetim: `distro/build/lxc/surumler.py`.

## İstemci (kurulu sistem)

- Kimlik: `angora-surum` paketi → `/usr/share/angora/surum` (SURUM, MARK, KOD, DEBIAN) ve os-release / lsb-release /
  issue / motd. Debian `base-files` os-release'i ezerse dosya tetikleyicisiyle yeniden yazılır.
- Akış: `angora-archive-keyring` paketi derlendiği sürümün akışını bilir (`@AKIS@`); kayıt yoksa `Suites: markN`
  ile oluşturur, "# angora-yonetir" duruyorsa `kararli`/başka `markN` kaydını kendi akışına çevirir, `deneme`'ye
  dokunmaz. Keyring `angora-surum`'a bağlıdır (köprüyle eski sürüme de kimlik gelir).
- Karar (`desktop/angora/surum_politika.py`): akış `markN` ise o sürüm, `kararli` ise `kararli_takma_ad`, `deneme`
  ise öneri yok. Sonuç: `guncel | yukseltme | eol-yakin | eol | deneme | bilinmiyor`. Listede olmayan (yayımlanmamış
  deneme ISO'su) sürüm: daha yeni yayımlanmış sürüm varsa yükseltme önerilir.
- `angora-guncelleme denetle` (günlük, kök) listeyi indirir, doğrular, `/var/lib/angora/guncelleme/surumler.json`'a
  saklar, kararı `durum.json` → `surum` alanına yazar. `bildir` (kullanıcı oturumu) bildirimi gönderir
  (yükseltme: 14 günde bir; son 30 gün: haftada bir, son 7 gün: her gün; bitti: 2 günde bir). Ayarlar simgesi rozeti +1.
- Yükseltme: Ayarlar → Yükselt → onay → `pkexec angora-guncelleme baslat --yukselt 0.8` (aynı polkit eylemi) →
  `angora-guncelleme-yukle.service` → `yukselt`:
  1. hedef geçerli mi, pil/disk engeli var mı (varsa hiçbir şey değişmeden neden gösterilir);
  2. `angora.sources` (ve taban değişiyorsa `debian.sources`) yedeklenir → `/var/lib/angora/guncelleme/yukseltme/<zaman>/`
     (+ paket listesi, `son.json` aşama kaydı);
  3. akış `markN`'e çevrilir, `apt-get update`; yeni akış yoksa/ağ yoksa → **kayıtlar geri, sistem değişmedi**;
  4. çözümleme (`apt-get -s full-upgrade`) ve gerçek indirme boyutuyla yer denetimi → olmazsa geri;
  5. her şey önce indirilir (`-d`) → bağlantı koparsa geri;
  6. btrfs anlık görüntü (`angora-anlik`, Kurtarma → Zamanda Geri Dön);
  7. `full-upgrade` (kapanma/uyku engelli, ilerleme yüzdesi). Hata: `dpkg --configure -a` + `-f install` + bir kez
     daha. Yine olmazsa yeni akışta kalınır ("yarım": "Şimdi Güncelle" bitirir; Kurtarma'dan geri dönülebilir).
     Kurulum başladıktan sonra depo kaydıyla geri dönülmez, çünkü paketler geri indirilemez.
  8. yeniden başlatma istenir.

## Debian tabanı değişince (ör. forky)

Taban değiştiren sürüm `--surum-ac X.Y --debian forky --ara-adim` ile açılır: eski sürümler önce ona yükselir.
İstemci `debian.sources`'taki `trixie`, `trixie-updates`, `trixie-security` adlarını değiştirir; o sürümün
`kur-sistem.sh`'ı da (her güncellemede `debian.sources` ve `52angora-unattended`'ı yeniden yazar) yeni tabanı
yazmalıdır — **taban değiştiren sürümde bu iki dosyadaki `trixie` güncellenmeli**. Taban yükseltmesi büyük
indirmedir; sınırlar (pil/disk) aynı kalır, yer denetimi gerçek indirme boyutunu kullanır.

## Yayın işleri (derleme kapsayıcısı / Windows `bash distro/build/yayinla.sh …`)

| İş | Komut |
|---|---|
| Günlük düzeltme (şimdiki sürüm) | `--kanal kararli` (→ deneme + markN) ya da önce deneme, sonra `--terfi` |
| Yeni sürümü yayımla (ISO sitede) | `--surum-ac 0.8 --not "Kısa Türkçe yenilikler"` (öncekine +90 gün, hedef 0.8) |
| Eski sürüme köprü (Yükselt kartı + kimlik) | `--kopru 0.6` |
| Eski sürüme düzeltme | `--surum 0.6 --kaynak /root/angora-0.6` (o sürümün git worktree'si) |
| Çekirdek/güvenlik .deb'i tüm sürümlere | `--derlemeden --tum-desteklenen --ek /root/k/linux-image-…deb` |
| Son destek günü | `--eol 0.6 2027-02-13` (öne çekme: `--zorla`) |
| Listeyi gör / dizinleri yenile | `--surumler` / `--tazele` |

Her yayımlanan sürümde git'te etiket açın (`git tag surum-0.8`): eski sürüme kaynaktan düzeltme ancak böyle derlenir.
0.6'nın kaynağı git'te yok; 0.6'ya yalnız köprü, çekirdek ve `--ek` paketleri gider.

## Geçiş (bir kerelik, sıra önemli)

Bugünkü durum: yayında `kararli` = 0.6.19 (doğru). **Yereldeki** (`/root/iso/depo`) `kararli` ise ISO derlemelerinden
0.8.0 paketlerini içeriyor. Eski yayinla.sh ile bir sonraki gönderimde 0.6 kullanıcılarına zorla 0.8 kodu gider.
**Geçişten önce hiçbir şey göndermeyin.**

Her adım Windows'tan `bash distro/build/yayinla.sh …` ile yapılır (LXC'de derler, sonra sunucuya yükler):

1. `--gecis`: yereldeki kararli'daki 0.8 paketleri `mark8`'e kopyalanır. kararli, yayındaki 0.6.19 paketlerine
   döner (apt ile indirilir, imzası ve özeti doğrulanır); aynısı `mark6`'ya da konur. Liste 0.6'yı kaydeder.
2. `--kanal kararli`: 0.8.x derlemesi `mark8` + deneme'ye gider. Böylece `mark8`'de `angora-surum` 0.8.x ve akışı
   `mark8` olan keyring bulunur. **Köprüden önce şart:** bu yapılmazsa yükseltilen sistem kendini 0.6 olarak gösterir.
3. 0.8 ISO'su sitede yayımlanınca `--surum-ac 0.8 --not "Kısa Türkçe yenilikler"` çalıştırın. Bu komut 0.6'nın son
   destek gününü bugün + 90 gün olarak ilan eder ve 0.6'nın yükseltme hedefini 0.8 yapar.
4. `--kopru 0.6`: `mark6` ve `kararli`'ya angora-masaustu 0.6.20 gider (0.6.19 + yalnız güncelleme istemcisi).
   angora-surum ile angora-archive-keyring 0.6.20 da gider; keyring akışı `kararli`dan `mark6`'ya çevirir. 0.6
   kullanıcıları bu güncellemeyi alınca "Yeni sürüm: AngoraOS 0.8 (Mark8) — Yükselt" kartını görür.
5. İsteğe bağlı: çekirdeği tüm akışlara göndermek için
   `--derlemeden --tum-desteklenen --ek /root/k/linux-image-7.3.4-angora-mark6_7.3.4-2_amd64.deb /root/k/angora-cekirdek_7.3.4-1_amd64.deb`
   Bu, 0.6 kullanıcılarına da Mark6 çekirdeğini verir; bu bir karar konusudur.
6. Yeni ISO derlemelerinde `dene.sh` içindeki `--kanal kararli` artık deneme + kendi akışına (markN) gider ve
   kararli'ya dokunmaz. dene.sh'da değişiklik gerekmez.

## Devir notu (2026-11-15, güncel)

**Değişen / yeni dosyalar**
- `desktop/angora/surum_politika.py` (yeni): kimlik, akış, liste indirme + imza, karar.
- `desktop/bin/angora-guncelleme`: `surum` alanı, `baslat --yukselt`, `yukselt` (geri alma / yarım), pil ve disk
  engeli, sürüm bildirimi, `kanal kararli` → kendi akışı.
- `desktop/angora/ayar_arka.py`: `guncellemeYukselt` yuvası. `desktop/angora/servis.py`: rozet +1.
- `desktop/uygulamalar/ayarlar/bolmeler/Guncelleme.qml`: Yeni sürüm / destek sonu kartı, onay penceresi, hata metinleri.
- `distro/paket/paketle.sh`: `angora-surum` paketi, keyring `@AKIS@`, keyring → angora-surum bağımlılığı,
  `ANGORA_YALNIZ_KIMLIK`, üst paket bağımlılığı.
- `distro/paket/betikler/angora-surum.postinst` ve `angora-surum.triggers` (yeni), `angora-archive-keyring.postinst`.
- `distro/build/lxc/yayinla.sh`: akışlar, liste, köprü, eski sürüm, geçiş, `--tazele`. Paketleme yarıda kalırsa
  artık yayın yapmaz (üst paket denetimi).
- `distro/build/lxc/surumler.py` (yeni).
- `distro/build/yayinla.sh` (Windows): seçenekleri geçirir, surumler.json(.asc) dosyasını yükler, `--tazele`.

**Sınananlar** (derleme kapsayıcısı, `/root/surum-deneme` kopyasında; `/root/iso/depo` değişmedi, sunucuya hiçbir şey gitmedi)
- `--gecis`: kararli = mark6 = yayındaki 0.6.19; mark8 = yereldeki 0.8.0. İkinci çalıştırmada bozulmuyor.
- `--surum-ac 0.8`: 0.6'nın son destek günü 2027-02-13, hedefi 0.8.
- `--kopru 0.6`: mark6 ve kararli'ya 0.6.20 üçlüsü gitti. Değişen dosyalar yalnız güncelleme istemcisi (0.6.19'daki
  aynı dosyalarla farkı yalnız bu iş).
- `--kanal kararli` (0.8.1 / 0.8.2): mark8 ve deneme'ye gitti, kararli'ya dokunmadı. Keyring'de `AKIS="mark8"`.
- `--derlemeden --tum-desteklenen --ek` (Mark6 çekirdeği): kararli, mark6, mark8 ve deneme'ye gitti.
- Yerel http ile `--dogrula`: tüm akışlarda apt update başarılı, surumler.json imzası doğru. Değiştirilmiş liste
  reddediliyor.
- İstemci kararı: kararli/mark6 → yükseltme (90 gün), 30 gün kala eol-yakin, sonra eol; mark7 (yayımlanmamış) →
  0.8'e yükseltme; mark8 → güncel.
- 16 python birim sınaması geçti (`sina.py`, depoda değil). Kapsadıkları: karar, ara adım zinciri, liste denetimi,
  bildirim metinleri, Debian taban değişimi, yükseltmede bağlantı hatası (kayıt geri gelir), pil engeli, geçersiz
  hedef, başarılı yükseltme, kurulum hatası (yarım, ileri gidilir).
- postinst: kararli → mark6 (açıklama satırı da), deneme korunur, yeni kurulumda mark6, yönetilmeyen kayda
  dokunulmaz. angora-surum `triggered` os-release'i yeniden yazar, BUILD_ID korunur.
- apt benzetimi (kurulu 0.6 taklidi): mark8 akışında angora* paketleri 0.8.x'e çözülüyor.
- QML: qmlformat ayrıştırması ve qmllint hatasız.

**Sınanmayanlar:** gerçek bir kurulu sistemde baştan sona Yükselt (test sanal makinesinde 0.6 kurulumu, köprü, sonra yükselt)
ve kartın ekranda görünüşü.

**Yayına alma sırası:** yukarıdaki "Geçiş" adımları 1→6.
