"""Oyun ve Windows Merkezi'nin (Mağaza) veri tarafı: oyun bileşenlerinin durumu, ipuçları.

Oyun paketi AngoraOS masaüstü kalıbında hazır gelir (distro/build/rootfs.sh; üst paket angora-oyun). Vaşak sürümünde
isteğe bağlıdır: eksikse Merkez "Eksikleri Kur" ile tek tıkla kurar (angora-yonetici oyun-paketi: i386 mimarisi,
32 bit sürücüler, paketler). Heroic ve Bottles Flathub'dan gelir (Mağaza kuyruğu). Bu modülde Qt yok."""
import shutil
import subprocess

# tür: deb (dpkg paketi), flatpak (Flathub kimliği), komut (PATH'te çalıştırılabilir)
BILESENLER = [
    {"kimlik": "steam", "ad": "Steam", "tur": "deb", "paket": "steam-installer", "simge": "steam",
     "ozet": "Steam kütüphaneniz; Windows oyunları Proton ile kendiliğinden çalışır", "komut": "steam", "zorunlu": True},
    {"kimlik": "heroic", "ad": "Heroic Games Launcher", "tur": "flatpak", "paket": "com.heroicgameslauncher.hgl",
     "simge": "com.heroicgameslauncher.hgl", "ozet": "Epic Games, GOG ve Amazon Prime Gaming oyunları", "zorunlu": True},
    {"kimlik": "lutris", "ad": "Lutris", "tur": "deb", "paket": "lutris", "simge": "lutris", "komut": "lutris",
     "ozet": "Battle.net, EA, Ubisoft ve diğer başlatıcılar için hazır kurulum betikleri", "zorunlu": True},
    {"kimlik": "umu", "ad": "Proton çalıştırıcı (umu)", "tur": "deb", "paket": "umu-launcher", "simge": "wine",
     "ozet": "Windows programlarını Steam dışında Proton ile çalıştırır (.exe/.msi çift tık)", "zorunlu": True},
    {"kimlik": "gamemode", "ad": "GameMode", "tur": "deb", "paket": "gamemode", "simge": "applications-games",
     "ozet": "Oyun açıkken işlemciyi ve ekran kartını en yüksek performansa alır", "zorunlu": True},
    {"kimlik": "mangohud", "ad": "MangoHud", "tur": "deb", "paket": "mangohud", "simge": "applications-games",
     "ozet": "Oyun içinde FPS, sıcaklık ve kullanım göstergesi", "zorunlu": True},
    {"kimlik": "gamescope", "ad": "Gamescope", "tur": "deb", "paket": "gamescope", "simge": "applications-games",
     "ozet": "Oyuna özel çözünürlük ölçekleme (FSR) ve kare sınırı", "zorunlu": True},
    {"kimlik": "vulkan32", "ad": "32 bit Vulkan ve OpenGL", "tur": "deb", "paket": "mesa-vulkan-drivers:i386",
     "simge": "applications-games", "ozet": "Eski (32 bit) oyunlar ve Steam'in kendisi için gerekli sürücüler", "zorunlu": True},
    {"kimlik": "vkbasalt", "ad": "vkBasalt", "tur": "deb", "paket": "vkbasalt", "simge": "applications-games",
     "ozet": "Keskinleştirme ve renk süzgeçleri (isteğe bağlı)", "zorunlu": False},
    {"kimlik": "bottles", "ad": "Bottles", "tur": "flatpak", "paket": "com.usebottles.bottles", "simge": "com.usebottles.bottles",
     "ozet": "Windows programları için ayrıntılı ortam yönetimi (isteğe bağlı)", "zorunlu": False},
]

IPUCLARI = [
    {"baslik": "Steam'de Windows oyunları", "metin": "Steam Play (Proton) tüm oyunlar için açık gelir. Bir oyun açılmazsa: "
     "oyuna sağ tıklayın → Özellikler → Uyumluluk → başka bir Proton sürümü (ör. GE-Proton) seçin."},
    {"baslik": "FPS göstergesi", "metin": "Steam'de oyunun Başlatma Seçenekleri'ne  mangohud %command%  yazın. "
     "Performans için:  gamemoderun %command%  (ikisi birlikte:  gamemoderun mangohud %command%)."},
    {"baslik": "Düşük çözünürlükte keskin görüntü", "metin": "Başlatma Seçenekleri:  gamescope -w 1280 -h 720 -W 1920 -H 1080 -F fsr -- %command%  "
     "(oyun 720p çizer, ekrana FSR ile 1080p ölçeklenir)."},
    {"baslik": "Epic ve GOG", "metin": "Heroic'te Ayarlar → Wine/Proton sürümü olarak GE-Proton'u seçin; Merkez'den kurduğunuz "
     "sürümler orada da görünür."},
    {"baslik": "Bir oyun uyumlu mu?", "metin": "protondb.com'da oyunun adını aratın: Platinum/Gold oyunlar sorunsuz çalışır, "
     "kullanıcı yorumlarında gerekiyorsa başlatma seçenekleri yazar."},
]

HILE_KORUMASI = ("Dürüst olalım: Proton tek oyunculu oyunların çok büyük kısmını çalıştırır, ama bazı çok oyunculu "
                 "oyunların hile koruması Linux'u bilerek engeller. Valorant (Vanguard), League of Legends, Fortnite, "
                 "Call of Duty (yeni sürümler), PUBG, Rainbow Six Siege, Battlefield 2042 ve EA FC şu an Linux'ta "
                 "çalışmaz; bu bir sürücü ya da AngoraOS eksikliği değil, yayıncının kararıdır. Elden Ring, "
                 "Counter-Strike 2, Dota 2 ve Helldivers 2 gibi oyunlar ise çalışır. Güncel liste: areweanticheatyet.com")


def deb_durumlari(paketler, calistir=subprocess.run):
    """{paket[:mimari]: True/False} — dpkg-query tek çağrıda."""
    sonuc = {p: False for p in paketler}
    if not shutil.which("dpkg-query"):
        return sonuc
    try:
        r = calistir(["dpkg-query", "-W", "-f=${Package}:${Architecture} ${db:Status-Status}\n"] + list(paketler),
                     capture_output=True, text=True, timeout=20)
        cikti = r.stdout or ""
    except (OSError, subprocess.TimeoutExpired):
        return sonuc
    return deb_cikti_coz(cikti, paketler)


def deb_cikti_coz(cikti, paketler):
    kurulu = set()
    for s in cikti.splitlines():
        p = s.split()
        if len(p) == 2 and p[1] == "installed":
            ad, _, mimari = p[0].partition(":")
            kurulu.add(ad)
            kurulu.add(ad + ":" + mimari)
    return {p: p in kurulu for p in paketler}


def durumlar(flatpak_kurulu):
    """Her bileşen için {..., kurulu}. flatpak_kurulu(kimlik) → bool (Mağaza'nın yüklü listesinden)."""
    debler = deb_durumlari([b["paket"] for b in BILESENLER if b["tur"] == "deb"])
    l = []
    for b in BILESENLER:
        d = dict(b)
        if b["tur"] == "deb":
            d["kurulu"] = debler.get(b["paket"], False) or bool(b.get("komut") and shutil.which(b["komut"]))
        else:
            d["kurulu"] = bool(flatpak_kurulu(b["paket"]))
        l.append(d)
    return l


def eksik_debler(durum_listesi):
    return [d["paket"] for d in durum_listesi if d["tur"] == "deb" and d["zorunlu"] and not d["kurulu"]]
