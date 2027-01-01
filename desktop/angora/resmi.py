"""Mağaza: Flathub'da olmayan, yapımcısının kendi apt deposundan kurulan uygulamalar (ve yapay zekâ web uygulamaları).

AngoraOS bu paketleri dağıtmaz; "AL" düğmesi yapımcının imzalı deposunu ekler ve oradan kurar (angora-yonetici
resmi-kur <paket>). Depo adresi ve imza anahtarı angora-yonetici'dedir; güncellemeler Yazılım Güncelleme'den gelir."""
import os

from . import webuyg

# Kurulu sistemde bu klasörler /usr/share/angora altındadır; kaynaktan çalışırken bu dosyanın yanındaki klasörde
_KOKLER = [os.path.join(k, "uygulamalar", "magaza")
           for k in (os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "/usr/share/angora")]


def _dosya(tur, ad):
    return next((y for y in (os.path.join(k, tur, ad) for k in _KOKLER) if os.path.isfile(y)), "")


UYGULAMALAR = {
    "angora-posta": {
        "paket": "angora-posta", "ad": "Posta", "gelistirici": "NitroByte", "kendi": True,
        "ozet": "Bütün e-posta hesaplarınız tek pencerede",
        "kategoriler": ("Office", "Network"), "arama": "posta eposta e-posta mail email outlook thunderbird gmail imap ileti",
        "lisans": "Açık kaynak", "site": "https://angora.org.tr",
        "aciklama": "AngoraOS'un e-posta uygulaması. Gmail, iCloud, Yandex, Yahoo, Fastmail ve kendi alan adınızdaki hesaplar "
                    "(IMAP) aynı gelen kutusunda.\n\n"
                    "Adresinizi yazmanız yeter, sunucu ayarlarını kendisi bulur. Yeni ileti anında düşer, uygulama kapalıyken "
                    "de bildirim gelir. Gönderdiğinizi birkaç saniye içinde geri alabilirsiniz.\n\n"
                    "Gizlilik: gizli izleme resimleri siz izin verene kadar engellenir, yazdığından başka siteye giden bağlantılar "
                    "açılmadan uyarılır. İletileriniz ve parolanız yalnız bu bilgisayarda durur, bize hiçbir şey gelmez.\n\n"
                    "Outlook.com, Hotmail ve Microsoft 365 hesapları henüz eklenemiyor. Gmail, iCloud ve Yahoo uygulama parolası ister.",
    },
    # Kimlik .desktop adıyla aynıdır (Koday.desktop): Yüklü sayfasındaki satır ve "Aç" düğmesi onu bulur
    "Koday": {
        "paket": "koday", "ad": "Koday", "gelistirici": "NitroByte Labs", "kendi": True,
        "ozet": "Türkçe yapay zekâ: sor, yaptır, konuş",
        "kategoriler": ("Office", "Development"), "arama": "koday kuzgun yapay zeka zekâ ai asistan sohbet jarvis kod ses pdf",
        "lisans": "Sahipli", "site": "https://koday.com.tr",
        "aciklama": "Koday, NitroByte Labs'ın yapay zekâ uygulaması. İçindeki model Kuzgun Türkçe konuşur: soruları cevaplar, internette "
                    "araştırır, kod yazar, resim çizer. PDF, metin ve kod dosyalarını okur.\n\n"
                    "Bilgisayarda da iş yapar: dosya bulur, düzenler, komut çalıştırır. Bir şeyi değiştirmeden önce size sorar. Jarvis "
                    "kipinde konuşarak iş verirsiniz, cevabı sesli dinlersiniz.\n\n"
                    "Kullanmak için Koday hesabı ve internet gerekir; beta boyunca ücretsizdir. Yazdıklarınız ve eklediğiniz dosyaların "
                    "içeriği cevap üretilsin diye Koday sunucularına gider. 13 yaşından küçükler kullanamaz.\n\n"
                    "Açık kaynak değildir. AngoraOS'la gelen Kuzgun yardımcısından ayrı bir uygulamadır.",
    },
    "angora-torrent": {
        "paket": "angora-torrent", "ad": "Torrent", "gelistirici": "NitroByte", "kendi": True,
        "ozet": "Torrent indirin, paylaşın ve oluşturun",
        "kategoriler": ("Network", "Utility"), "arama": "torrent magnet bittorrent indir indirme paylaş p2p tixati qbittorrent utorrent transmission deluge",
        "lisans": "Açık kaynak", "site": "https://angora.org.tr",
        "aciklama": "AngoraOS için yazılmış ayrıntılı torrent istemcisi. Reklam yok, hesap yok, bize hiçbir veri gelmez.\n\n"
                    "Her torrentin parça haritası, dosyaları, bağlı eşleri, izleyicileri, hız grafiği ve günlüğü elinizin altında. Torrent "
                    "içinden istediğiniz dosyaları seçin, öncelik verin, sırayla indirin. Magnet bağlantısında dosya listesini indirmeden görün.\n\n"
                    "Hız ve paylaşım oranı sınırı, saatli yavaş kip, indirme sırası, etiketler, izlenen klasör, IP süzgeci, vekil sunucu ve torrent "
                    "oluşturma vardır. Bir VPN arabirimi seçerseniz eş trafiği yalnız oradan geçer, VPN koparsa indirme durur.\n\n"
                    "Pencere kapansa da indirme arka planda sürer. Bağlandığınız eşler IP adresinizi görür; yalnız paylaşma hakkınız olan "
                    "içerikleri indirin ve paylaşın. RSS aboneliği ve arama motoru yoktur. Aktarımı açık kaynaklı libtorrent kütüphanesi yapar.",
    },
    "angora-grafik": {
        "paket": "angora-grafik", "ad": "Ekran Kartı", "gelistirici": "NitroByte", "kendi": True,
        "ozet": "AMD ve NVIDIA ekran kartınızı ayarlayın",
        "kategoriler": ("Settings", "Utility"), "arama": "ekran kartı gpu amd radeon adrenalin nvidia geforce fan hız aşırtma overclock voltaj fps freesync gsync",
        "lisans": "Açık kaynak", "site": "https://angora.org.tr",
        "aciklama": "Ekran kartınızı tanır; görünümü ve ayarları karta göre değişir.\n\n"
                    "Kullanım, sıcaklık, güç, saat hızı, fan ve bellek canlı izlenir. Sessiz, Dengeli ve Performans kipleri ya da kendi "
                    "ayarınız: güç sınırı, saat hızı, voltaj düşürme (AMD), fan eğrisi. Kartınızın desteklemediği ayar gösterilmez.\n\n"
                    "Oyunlar için FPS sınırı, oyun içi gösterge, keskinleştirme ve FreeSync / G-SYNC (Vulkan ve Proton oyunları).\n\n"
                    "Saat ve voltaj değişikliği 15 saniye içinde onaylanmazsa geri alınır. Kipler, güç sınırı ve fan Radeon RX 6700 XT "
                    "üzerinde denendi; saat ve voltaj ayarı ile NVIDIA desteği henüz gerçek kartta denenmedi. AMD ya da NVIDIA'nın resmî uygulaması değildir.",
    },
    "angora-isik": {
        "paket": "angora-isik", "ad": "Işıklar", "gelistirici": "NitroByte", "kendi": True,
        "ozet": "MSI anakart ve bellek ışıklarını yönetin",
        "kategoriler": ("Settings", "Utility"), "arama": "ışık isik rgb argb led msi mystic light anakart aydınlatma openrgb kasa",
        "lisans": "Açık kaynak", "site": "https://angora.org.tr",
        "aciklama": "MSI anakartların Mystic Light ışıklarını AngoraOS'tan yönetir. Anakart çiziminde bir bölgeye tıklayın, rengini ve "
                    "etkisini seçin: kart üstü ışıklar, RGB ve ARGB başlıkları birlikte ya da ayrı ayrı ayarlanır. 19 etki, renk "
                    "çemberi ve hazır görünümler vardır.\n\n"
                    "ENE denetleyicili ışıklı DDR4 bellekleri (ör. ADATA XPG D35G) de yönetebilir.\n\n"
                    "150'ye yakın MSI kartın düzenini bilir (2018 ve sonrası, USB denetleyicili). Yalnız MPG B550 GAMING PLUS üzerinde "
                    "denendi; başka kartta uygulama önce sorar, siz onaylamadan bir şey yazmaz.\n\n"
                    "Ayarlar kartın kalıcı belleğine yazılmaz, oturum açılınca yeniden uygulanır. MSI klavye, fare ve ekran kartı "
                    "ışıkları desteklenmez. MSI'ın resmî uygulaması değildir; protokol bilgisi OpenRGB projesinden gelir.",
    },
    "com.anthropic.Claude": {
        "paket": "claude-desktop", "ad": "Claude", "gelistirici": "Anthropic",
        "ozet": "Claude yapay zekâ asistanının resmî masaüstü uygulaması",
        "kategoriler": ("Development", "Office"), "arama": "claude anthropic yapay zeka zekâ ai asistan sohbet code",
        "lisans": "Sahipli", "site": "https://claude.ai/download",
        "aciklama": "Anthropic'in Claude uygulaması: sohbet, dosyalarla çalışma ve kod yazma.\n\n"
                    "Anthropic'in kendi deposundan kurulur ve Yazılım Güncelleme ile güncellenir. Kurulum yaklaşık "
                    "200 MB indirir ve parolanızı ister. Kullanmak için bir Claude hesabı gerekir.\n\n"
                    "Linux sürümü beta aşamasındadır. Açık kaynak değildir; AngoraOS'un parçası değildir ve "
                    "NitroByte tarafından denetlenmez.",
    },
    "chatgpt": {
        "paket": "chatgpt", "ad": "ChatGPT", "gelistirici": "OpenAI",
        "ozet": "ChatGPT ve Codex'in resmî masaüstü uygulaması",
        "kategoriler": ("Development", "Office"), "arama": "chatgpt gpt openai codex yapay zeka zekâ ai asistan sohbet",
        "lisans": "Sahipli", "site": "https://chatgpt.com/download/",
        "aciklama": "OpenAI'nin ChatGPT uygulaması: sohbet, dosyalarla çalışma ve Codex ile kod yazma.\n\n"
                    "OpenAI'nin kendi deposundan kurulur ve Yazılım Güncelleme ile güncellenir. Kurulum yaklaşık "
                    "540 MB indirir, diskte 1,6 GB yer kaplar ve parolanızı ister. Kullanmak için bir OpenAI hesabı gerekir.\n\n"
                    "Linux sürümü önizleme aşamasındadır. Açık kaynak değildir; AngoraOS'un parçası değildir ve "
                    "NitroByte tarafından denetlenmez.",
    },
}


def _sade(m):
    """Aramada büyük/küçük harf ve ı/i farkı gözetilmez."""
    return m.replace("İ", "i").lower().replace("ı", "i")


def ozet(kimlik):
    """Mağaza kartının kullandığı alanlar (Flathub sonuçlarıyla aynı biçim)."""
    u = UYGULAMALAR[kimlik]
    yol = _dosya("simgeler", kimlik + ".png")
    return {"id": kimlik, "ad": u["ad"], "ozet": u["ozet"], "simge": "file://" + yol if yol else "",
            "indirme": 0, "gelistirici": u["gelistirici"], "dogrulanmis": True, "kategori": u["kategoriler"][0], "kendi": bool(u.get("kendi"))}


def gorseller(ad):
    """Pakete konan önizleme resimleri: gorseller/<ad>-1.jpg, -2.jpg…"""
    return ["file://" + y for y in (_dosya("gorseller", f"{ad}-{i}.jpg") for i in range(1, 5)) if y]


# ── Yapay zekâ servisleri: resmî Linux uygulaması olmayanlar web uygulaması olarak (webuyg.HAZIR) eklenir ──
WEB = "web:"


def web_bul(kimlik):
    k = kimlik[len(WEB):] if kimlik.startswith(WEB) else None
    return next((h for h in webuyg.HAZIR if h["kimlik"] == k), None) if k else None


def web_simge(kimlik):
    """Paketle gelen logo (dosya yolu); yoksa boş."""
    return _dosya("simgeler", "web-" + kimlik + ".png") if webuyg.kimlik_gecerli(kimlik) else ""


def web_ozet(h):
    yol = web_simge(h["kimlik"])
    return {"id": WEB + h["kimlik"], "ad": h["ad"], "ozet": h["ozet"], "simge": "file://" + yol if yol else "", "web": True,
            "renk": h["renk"], "indirme": 0, "gelistirici": h.get("gelistirici", ""), "dogrulanmis": False, "kategori": "Office"}


def web_ayrinti(h):
    return dict(web_ozet(h), gorseller=gorseller("web-" + h["kimlik"]), lisans="Web", site=h["adres"], surum="",
                aciklama=f"{h['ad']} web uygulaması: {h['gelistirici']} hizmetinin kendi sitesi ayrı bir pencerede, kendi "
                         "Dock simgesiyle açılır. Parola istemez, hemen eklenir.\n\nOturumunuz ve çerezleriniz yalnız bu "
                         "uygulamada kalır. Hesap ve ücret koşulları hizmetin kendisine aittir.")


def _webler():
    return [h for h in webuyg.HAZIR if h.get("yapayzeka")]


def ayrinti(kimlik):
    u = UYGULAMALAR[kimlik]
    return dict(ozet(kimlik), aciklama=u["aciklama"], gorseller=gorseller(kimlik), lisans=u["lisans"], site=u["site"], surum="")


def kurulu(calistir):
    """Kurulu olanların kimlikleri. Paketten sorulur: kullanıcının ~/.local'daki kısayolu sistemdekini gizleyebilir."""
    l = set()
    for k, u in UYGULAMALAR.items():
        kod, c = calistir(["dpkg-query", "-W", "-f=${db:Status-Status}", u["paket"]], zaman=10)
        if kod == 0 and c.strip() == "installed":
            l.add(k)
    return l


def kisayol(kimlik):
    """Açılacak .desktop: kullanıcınınki varsa o (masaüstünün geri kalanıyla aynı öncelik)."""
    ad = kimlik + ".desktop"
    kendi = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "applications", ad)
    return kendi if os.path.isfile(kendi) else "/usr/share/applications/" + ad


def hepsi():
    return [ozet(k) for k in UYGULAMALAR] + [web_ozet(h) for h in _webler()]


def ara(sorgu):
    s = _sade(sorgu).strip()

    def uyar(metin):
        return len(s) >= 2 and any(w.startswith(s) for w in _sade(metin).split())
    return ([ozet(k) for k, u in UYGULAMALAR.items() if uyar(u["arama"] + " " + u["ad"])]
            + [web_ozet(h) for h in _webler() if uyar(h["ad"] + " " + h["gelistirici"] + " yapay zeka zekâ ai asistan")])


def kategoride(kat):
    return [ozet(k) for k, u in UYGULAMALAR.items() if kat in u["kategoriler"]]


def one_al(ilk, liste):
    """Resmî uygulamalar başta; Flathub'da aynı kimlik varsa yinelenmez."""
    kimlikler = {u["id"] for u in ilk}
    return ilk + [u for u in liste if u["id"] not in kimlikler]
