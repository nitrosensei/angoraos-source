"""Akış servisleri: Spotify, YouTube Music, Deezer. Apple Music, TIDAL ve SoundCloud kişisel kitaplık için anahtarsız
bir okuma arayüzü sunmadığından onlar için yalnız web oynatıcısı açılır (WEB_OYNATICILAR).

Kullanıcı hiçbir teknik ayar görmez: yalnız "… ile giriş yap" düğmesi vardır.
  Spotify: Nitrobyte'ın kayıtlı istemci kimliğiyle (muzik_anahtarlar.py) tarayıcıda giriş, PKCE. Kimlik tanımlı değilse
           giriş düğmesi gizlenir; bu bilgisayardaki Spotify uygulamasından okunabilenler (oturumdaki kullanıcı, şu an
           çalan) yine gösterilir.
  YouTube Music: uygulama içindeki web görünümünde music.youtube.com'a normal giriş; oturum çerezleri uygulamanın kendi
           web profilinde (~/.local/share/angora/muzik/web, 0700) kalır. Kitaplık, web oynatıcısının kullandığı iç uçlardan
           okunur (muzik_ytmusic.py). Çıkış = profili temizlemek.

Her servis `AkisServisi` alt sınıfıdır ve aynı sözlüğü üretir (QML tek bir sayfa şablonuyla gösterir):
    {kimlik, ad, renk, simge, durum, hata, hesap:{ad, resim}, sayilar:[{ad, deger}], listeler:[...],
     sanatcilar:[...], albumler:[...], guncelleme}
durum: "yerel" (giriş bu sürümde kapalı; yalnız yerel bilgiler), "hazir" (giriş yapılmamış), "baglaniyor", "bagli", "hata".

Belirteçler ~/.config/angora/muzik/<servis>.json içinde (klasör 0700, dosya 0600) tutulur. Bu katman ileride ortak
"İnternet Hesapları" arka ucuna (hesaplar_arka.py) taşınabilsin diye JetonDeposu ve OAuth yardımcıları ayrı tutuldu:
taşınınca yalnız JetonDeposu'nun okuma/yazma uçları değişir."""
import base64
import hashlib
import http.server
import json
import os
import re
import secrets
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

from . import muzik_anahtarlar as A

DEPO = os.path.expanduser("~/.config/angora/muzik")
# Marka simgeleri: geliştirme ağacında desktop/simgeler/muzik, kurulu sistemde /usr/share/angora/muzik
_YEREL = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "simgeler", "muzik"))
SIMGE_DIZINI = _YEREL if os.path.isdir(_YEREL) else "/usr/share/angora/muzik"


def simge_url(ad):
    from PySide6.QtCore import QUrl
    return QUrl.fromLocalFile(os.path.join(SIMGE_DIZINI, ad + ".svg")).toString()
UA = "AngoraOS-Muzik/1.0"


# ── Belirteç deposu ──────────────────────────────────────────────
class JetonDeposu:
    def __init__(self, kimlik, dizin=DEPO):
        self.yol = os.path.join(dizin, kimlik + ".json")
        self._dizin = dizin

    def oku(self):
        try:
            with open(self.yol, encoding="utf-8") as f:
                return json.load(f)
        except (OSError, ValueError):
            return {}

    def yaz(self, veri):
        os.makedirs(self._dizin, mode=0o700, exist_ok=True)
        try:
            os.chmod(self._dizin, 0o700)
        except OSError:
            pass
        gecici = self.yol + ".yeni"
        fd = os.open(gecici, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(veri, f, ensure_ascii=False)
        try:
            os.chmod(gecici, 0o600)
        except OSError:
            pass
        os.replace(gecici, self.yol)

    def sil(self):
        try:
            os.remove(self.yol)
        except OSError:
            pass


# ── HTTP ve OAuth yardımcıları ───────────────────────────────────
class ServisHatasi(Exception):
    def __init__(self, ileti, kod=0):
        super().__init__(ileti)
        self.kod = kod


def istek(url, veri=None, jeton=None, basliklar=None, zaman=15):
    b = {"User-Agent": UA, "Accept": "application/json"}
    if jeton:
        b["Authorization"] = "Bearer " + jeton
    b.update(basliklar or {})
    govde = None
    if veri is not None:
        govde = urllib.parse.urlencode(veri).encode()
        b["Content-Type"] = "application/x-www-form-urlencoded"
    r = urllib.request.Request(url, data=govde, headers=b, method="POST" if veri is not None else "GET")
    try:
        with urllib.request.urlopen(r, timeout=zaman) as y:
            return json.loads(y.read().decode() or "{}")
    except urllib.error.HTTPError as e:
        try:
            j = json.loads(e.read().decode())
            hata = j.get("error")
            ileti = (hata.get("message") if isinstance(hata, dict) else j.get("error_description") or hata) or str(e)
        except Exception:
            ileti = str(e)
        raise ServisHatasi(str(ileti), e.code)
    except (urllib.error.URLError, OSError) as e:
        raise ServisHatasi("Sunucuya ulaşılamadı. İnternet bağlantınızı denetleyin.", 0) from e


def pkce_cifti():
    dogrulayici = base64.urlsafe_b64encode(secrets.token_bytes(48)).rstrip(b"=").decode()
    meydan = base64.urlsafe_b64encode(hashlib.sha256(dogrulayici.encode()).digest()).rstrip(b"=").decode()
    return dogrulayici, meydan


_SAYFA = """<!doctype html><meta charset="utf-8"><title>Müzik</title>
<style>body{{font-family:Inter,system-ui,sans-serif;background:#1E1E20;color:#F5F5F7;display:grid;place-items:center;height:100vh;margin:0}}
div{{text-align:center}}h1{{font-size:22px;margin:0 0 8px}}p{{color:#A1A1A6;font-size:14px}}</style>
<div><h1>{baslik}</h1><p>{metin}</p></div>"""


class YerelDinleyici:
    """Giriş süresince 127.0.0.1'de açılan tek seferlik geri dönüş sunucusu. Kod gelince ya da süre dolunca kapanır."""

    def __init__(self, port=0, yol="/"):
        self.yol = yol
        self.sonuc = {}
        self._olay = threading.Event()
        dis = self

        class Isleyici(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                u = urllib.parse.urlparse(self.path)
                if u.path.rstrip("/") != dis.yol.rstrip("/"):
                    self.send_response(404)
                    self.end_headers()
                    return
                q = {k: v[0] for k, v in urllib.parse.parse_qs(u.query).items()}
                tamam = "code" in q
                govde = _SAYFA.format(baslik="Bağlandı" if tamam else "Bağlantı kurulamadı",
                                      metin="Bu sekmeyi kapatıp Müzik'e dönebilirsiniz." if tamam else "Müzik'e dönüp yeniden deneyin.")
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.end_headers()
                self.wfile.write(govde.encode())
                dis.sonuc = q
                dis._olay.set()

            def log_message(self, *a):
                pass

        self._sunucu = http.server.HTTPServer(("127.0.0.1", port), Isleyici)
        self.port = self._sunucu.server_address[1]
        self._is = threading.Thread(target=self._sunucu.serve_forever, kwargs={"poll_interval": 0.3}, daemon=True)
        self._is.start()

    def bekle(self, zaman=300):
        self._olay.wait(zaman)
        self.kapat()
        return self.sonuc

    def kapat(self):
        self._olay.set()
        try:
            self._sunucu.shutdown()
            self._sunucu.server_close()
        except Exception:
            pass


def tarayicida_ac(url):
    from .servis import baslat_arka
    import shutil
    if shutil.which("xdg-open"):
        return baslat_arka(["xdg-open", url])
    import webbrowser
    return webbrowser.open(url)


def _gorsel(resimler, tercih=300):
    if not resimler:
        return ""
    if isinstance(resimler, dict):                   # YouTube thumbnails
        for k in ("medium", "high", "standard", "default"):
            if resimler.get(k):
                return resimler[k].get("url", "")
        return ""
    en = sorted(resimler, key=lambda r: abs((r.get("width") or tercih) - tercih))
    return en[0].get("url", "") if en else ""


# ── Temel servis ─────────────────────────────────────────────────
class AkisServisi:
    kimlik = ""
    ad = ""
    renk = "#888888"
    simge = 0xF075A                     # MDI music
    aciklama = ""
    uygulama_uri = ""                   # "Aç" düğmesi
    logo = ""                           # simgeler/muzik/<logo>.svg

    def __init__(self):
        self.depo = JetonDeposu(self.kimlik)
        v = self.depo.oku()
        self._jeton = v.get("jeton") or {}
        self._ozet = v.get("ozet") or {}
        self.durum = "bagli" if self._jeton else ("hazir" if self.hazir() else "yerel")
        self.hata = ""
        self._dinleyici = None

    def hazir(self):
        """Bağlanmak mümkün mü (OAuth servislerinde istemci kimliği tanımlı mı)."""
        return True

    def _kaydet(self):
        self.depo.yaz({"jeton": self._jeton, "ozet": self._ozet})

    def sozluk(self):
        d = {"kimlik": self.kimlik, "ad": self.ad, "renk": self.renk, "simge": self.simge, "aciklama": self.aciklama,
             "durum": self.durum, "hata": self.hata, "uygulama": self.uygulama_uri,
             "logo": simge_url(self.logo) if self.logo else "",
             "hesap": {}, "sayilar": [], "listeler": [], "sanatcilar": [], "albumler": [], "guncelleme": 0}
        d.update(self._ozet)
        d["durum"], d["hata"] = self.durum, self.hata
        return d

    def kes(self):
        self.iptal()
        self.depo.sil()
        self._jeton, self._ozet = {}, {}
        self.durum = "hazir" if self.hazir() else "yerel"
        self.hata = ""

    def iptal(self):
        if self._dinleyici:
            self._dinleyici.kapat()
            self._dinleyici = None

    # Alt sınıflar: baglan() (engelleyici; arka iş parçacığında), _ozet_al()
    def yenile(self):
        if not self._jeton:
            return
        try:
            self._ozet = dict(self._ozet_al(), guncelleme=time.time())
            self.durum, self.hata = "bagli", ""
            self._kaydet()
        except ServisHatasi as e:
            if e.kod in (400, 401, 403):
                self.durum = "hata"
                self.hata = "Oturumunuz sona ermiş. Yeniden giriş yapın."
            else:
                self.durum = "bagli"            # önbellekteki özet gösterilmeye devam eder
                self.hata = "Bilgiler güncellenemedi. İnternet bağlantınızı denetleyip tekrar deneyin."

    def _ozet_al(self):
        raise NotImplementedError


class OAuthServisi(AkisServisi):
    yetki_url = ""
    jeton_url = ""
    kapsamlar = ()
    port = 0
    geri_yol = "/"
    ek_yetki = {}

    resmi_istemci = ""                  # Nitrobyte'ın kayıtlı istemci kimliği (muzik_anahtarlar.py)
    resmi_gizli = ""

    def istemci(self):
        return self.resmi_istemci

    def gizli(self):
        return self.resmi_gizli

    def hazir(self):
        return bool(self.istemci())

    def _yonlendirme(self, port):
        return f"http://127.0.0.1:{port}{self.geri_yol}"

    def baglan(self):
        if not self.hazir():
            self.durum = "yerel"
            return
        self.durum, self.hata = "baglaniyor", ""
        dogrulayici, meydan = pkce_cifti()
        durum_anahtari = secrets.token_urlsafe(16)
        try:
            self._dinleyici = YerelDinleyici(self.port, self.geri_yol)
        except OSError:
            self.durum, self.hata = "hazir", "Giriş başlatılamadı. Biraz sonra tekrar deneyin."
            return
        yonlendirme = self._yonlendirme(self._dinleyici.port)
        q = {"client_id": self.istemci(), "response_type": "code", "redirect_uri": yonlendirme,
             "code_challenge_method": "S256", "code_challenge": meydan, "state": durum_anahtari,
             "scope": " ".join(self.kapsamlar)}
        q.update(self.ek_yetki)
        tarayicida_ac(self.yetki_url + "?" + urllib.parse.urlencode(q))
        dinleyici = self._dinleyici
        sonuc = dinleyici.bekle(300)
        self._dinleyici = None
        if sonuc.get("state") != durum_anahtari or "code" not in sonuc:
            self.durum = "hazir"
            self.hata = "" if not sonuc else "Giriş tamamlanamadı, tekrar deneyin."
            return
        veri = {"grant_type": "authorization_code", "code": sonuc["code"], "redirect_uri": yonlendirme,
                "client_id": self.istemci(), "code_verifier": dogrulayici}
        if self.gizli():
            veri["client_secret"] = self.gizli()
        try:
            j = istek(self.jeton_url, veri)
        except ServisHatasi:
            self.durum, self.hata = "hazir", "Giriş tamamlanamadı, tekrar deneyin."
            return
        self._jeton_al(j)
        self.durum = "bagli"
        self._kaydet()
        self.yenile()

    def _jeton_al(self, j):
        eski = self._jeton.get("yenileme", "")
        self._jeton = {"erisim": j.get("access_token", ""), "yenileme": j.get("refresh_token") or eski,
                       "bitis": time.time() + int(j.get("expires_in", 3600)) - 60}

    def erisim(self):
        """Geçerli erişim belirteci; süresi dolmuşsa yeniler."""
        if not self._jeton:
            raise ServisHatasi("Bağlı değil", 401)
        if time.time() < self._jeton.get("bitis", 0):
            return self._jeton["erisim"]
        veri = {"grant_type": "refresh_token", "refresh_token": self._jeton.get("yenileme", ""), "client_id": self.istemci()}
        if self.gizli():
            veri["client_secret"] = self.gizli()
        self._jeton_al(istek(self.jeton_url, veri))
        self._kaydet()
        return self._jeton["erisim"]


# ── Spotify ──────────────────────────────────────────────────────
class _HamSpotify:
    """spotipy kurulu değilse kullanılan küçük Web API istemcisi (aynı yöntem adları)."""
    KOK = "https://api.spotify.com/v1"

    def __init__(self, jeton):
        self._j = jeton

    def _al(self, yol, **q):
        return istek(self.KOK + yol + ("?" + urllib.parse.urlencode(q) if q else ""), jeton=self._j)

    def current_user(self):
        return self._al("/me")

    def current_user_saved_tracks(self, limit=20, offset=0):
        return self._al("/me/tracks", limit=limit, offset=offset)

    def current_user_playlists(self, limit=50, offset=0):
        return self._al("/me/playlists", limit=limit, offset=offset)

    def current_user_followed_artists(self, limit=20, after=None):
        q = {"type": "artist", "limit": limit}
        if after:
            q["after"] = after
        return self._al("/me/following", **q)

    def current_user_saved_albums(self, limit=20, offset=0):
        return self._al("/me/albums", limit=limit, offset=offset)

    def next(self, sonuc):
        return istek(sonuc["next"], jeton=self._j) if sonuc.get("next") else None


class Spotify(OAuthServisi):
    logo = "spotify"
    kimlik = "spotify"
    ad = "Spotify"
    renk = "#1DB954"
    simge = 0xF04C7
    aciklama = "Beğendiğiniz şarkılar, çalma listeleriniz ve takip ettiğiniz sanatçılar"
    uygulama_uri = "spotify:"
    yetki_url = "https://accounts.spotify.com/authorize"
    jeton_url = "https://accounts.spotify.com/api/token"
    kapsamlar = ("user-library-read", "playlist-read-private", "playlist-read-collaborative", "user-follow-read", "user-read-private")
    port = 8890
    geri_yol = "/callback"
    resmi_istemci = A.SPOTIFY_ISTEMCI

    def yenile(self):
        """Spotify uygulaması geliştirme kipindeyken listede olmayan hesaplar giriş yapabilir ama verileri okunamaz (403):
        bu durumda oturum kapatılır ve sade bir ileti gösterilir."""
        if not self._jeton:
            return
        try:
            self._ozet = dict(self._ozet_al(), guncelleme=time.time())
            self.durum, self.hata = "bagli", ""
            self._kaydet()
        except ServisHatasi as e:
            if e.kod == 403:
                self.kes()
                self.hata = "Spotify bu hesabın girişine henüz izin vermiyor."
            elif e.kod in (400, 401):
                self.durum, self.hata = "hata", "Oturumunuz sona ermiş. Yeniden giriş yapın."
            else:
                self.durum = "bagli"
                self.hata = "Bilgiler güncellenemedi. İnternet bağlantınızı denetleyip tekrar deneyin."

    def sozluk(self):
        d = super().sozluk()
        d["yerel"] = getattr(self, "_yerel", {})
        return d

    def yerel_tazele(self):
        """Bu bilgisayardaki Spotify uygulamasından API'siz okunabilenler: oturumdaki kullanıcı adı (prefs) ve
        şu an çalan parça (MPRIS). Değiştiyse True döner."""
        y = {}
        for yol in ("~/.config/spotify/prefs", "~/.var/app/com.spotify.Client/config/spotify/prefs",
                    "~/snap/spotify/current/.config/spotify/prefs"):
            try:
                with open(os.path.expanduser(yol), encoding="utf-8", errors="replace") as f:
                    m = dict(re.findall(r'^autologin\.(canonical_username|username)="([^"]*)"', f.read(), re.M))
                if m:
                    y["kullanici"] = m.get("username") or m.get("canonical_username", "")
                    break
            except OSError:
                continue
        try:
            import dbus
            o = dbus.SessionBus().get_object("org.mpris.MediaPlayer2.spotify", "/org/mpris/MediaPlayer2")
            oz = dbus.Interface(o, "org.freedesktop.DBus.Properties")
            md = oz.Get("org.mpris.MediaPlayer2.Player", "Metadata")
            y["calan"] = {"baslik": str(md.get("xesam:title", "")),
                          "sanatci": ", ".join(str(x) for x in md.get("xesam:artist", [])),
                          "album": str(md.get("xesam:album", "")), "resim": str(md.get("mpris:artUrl", "")),
                          "durum": str(oz.Get("org.mpris.MediaPlayer2.Player", "PlaybackStatus"))}
        except Exception:                                # dbus yok ya da Spotify açık değil
            pass
        degisti = y != getattr(self, "_yerel", {})
        self._yerel = y
        return degisti

    def _istemci_api(self):
        jeton = self.erisim()
        try:
            import spotipy
            return spotipy.Spotify(auth=jeton, requests_timeout=15, retries=2)
        except ImportError:
            return _HamSpotify(jeton)

    def _ozet_al(self):
        try:
            sp = self._istemci_api()
            ben = sp.current_user()
            begeni = sp.current_user_saved_tracks(limit=1).get("total", 0)
            listeler, sayfa = [], sp.current_user_playlists(limit=50)
            while sayfa and len(listeler) < 200:
                for l in sayfa.get("items") or []:
                    if not l:
                        continue
                    parca = l.get("tracks") or l.get("items") or {}
                    listeler.append({"ad": l.get("name", ""), "sayi": parca.get("total", 0) if isinstance(parca, dict) else 0,
                                     "resim": _gorsel(l.get("images")), "uri": l.get("uri", ""),
                                     "url": (l.get("external_urls") or {}).get("spotify", ""),
                                     "sahip": (l.get("owner") or {}).get("display_name", "")})
                sayfa = sp.next(sayfa) if sayfa.get("next") else None
            toplam_liste = len(listeler)
            sanat = sp.current_user_followed_artists(limit=30).get("artists", {})
            albumler = sp.current_user_saved_albums(limit=30)
        except ServisHatasi:
            raise
        except Exception as e:                                  # spotipy kendi hata türlerini atar
            kod = getattr(e, "http_status", 0) or 0
            raise ServisHatasi(getattr(e, "msg", None) or str(e), kod)
        return {
            "hesap": {"ad": ben.get("display_name") or ben.get("id", ""), "resim": _gorsel(ben.get("images"), 128),
                      "ayrinti": "Premium" if ben.get("product") == "premium" else "Spotify hesabı"},
            "sayilar": [{"ad": "Beğenilen Şarkılar", "deger": begeni}, {"ad": "Çalma Listeleri", "deger": toplam_liste},
                        {"ad": "Takip Edilen Sanatçılar", "deger": sanat.get("total", 0)},
                        {"ad": "Kaydedilen Albümler", "deger": albumler.get("total", 0)}],
            "ozelListe": {"ad": "Beğenilen Şarkılar", "sayi": begeni, "uri": "spotify:collection:tracks",
                          "url": "https://open.spotify.com/collection/tracks"},
            "listeler": listeler,
            "sanatcilar": [{"ad": a.get("name", ""), "resim": _gorsel(a.get("images"), 200), "uri": a.get("uri", ""),
                            "url": (a.get("external_urls") or {}).get("spotify", "")} for a in sanat.get("items") or []],
            "albumler": [{"ad": (x.get("album") or {}).get("name", ""), "sanatci": ", ".join(s.get("name", "") for s in (x.get("album") or {}).get("artists", [])),
                          "resim": _gorsel((x.get("album") or {}).get("images")), "uri": (x.get("album") or {}).get("uri", ""),
                          "url": ((x.get("album") or {}).get("external_urls") or {}).get("spotify", "")} for x in albumler.get("items") or []],
        }


# ── YouTube Music (uygulama içi web girişi) ──────────────────────
class YouTubeMuzik(AkisServisi):
    """Giriş ve oturum uygulamanın web profilinde; MuzikArka çerezleri `cerezler` sözlüğüne aktarır."""
    logo = "youtube-music"
    kimlik = "youtube"
    ad = "YouTube Music"
    renk = "#FF0033"
    simge = 0xF05C3
    aciklama = "Kitaplığınız, çalma listeleriniz ve beğendiğiniz müzikler"
    uygulama_uri = ""

    def __init__(self):
        super().__init__()
        self.cerezler = {}
        self.durum = "hazir"                 # oturum çerezleri yüklenince "bagli" olur

    def oturum_var(self):
        from .muzik_ytmusic import oturum_var
        return oturum_var(self.cerezler)

    def yenile(self):
        if not self.oturum_var():
            return
        try:
            self._ozet = dict(self._ozet_al(), guncelleme=time.time())
            self.durum, self.hata = "bagli", ""
            self._kaydet()
        except ServisHatasi as e:
            self.durum = "bagli"
            self.hata = ("Oturumunuz sona ermiş. Yeniden giriş yapın." if e.kod in (401, 403)
                         else "Bilgiler güncellenemedi. İnternet bağlantınızı denetleyip tekrar deneyin.")

    def _ozet_al(self):
        from .muzik_ytmusic import kitaplik_ozeti
        return kitaplik_ozeti(self.cerezler)

    def kes(self):
        self.depo.sil()
        self._ozet, self.cerezler = {}, {}
        self.durum, self.hata = "hazir", ""


# ── Deezer (herkese açık profil, belirteç gerekmez) ──────────────
class Deezer(AkisServisi):
    logo = "deezer"
    kimlik = "deezer"
    ad = "Deezer"
    renk = "#A238FF"
    simge = 0xF0F70                                  # MDI 7'de Deezer markası yok: sol anahtarı
    aciklama = "Herkese açık Deezer profilinizdeki listeler ve favoriler"
    uygulama_uri = "https://www.deezer.com"
    KOK = "https://api.deezer.com"

    def __init__(self):
        super().__init__()
        if self._jeton.get("profil"):
            self.durum = "bagli"
            self.uygulama_uri = "https://www.deezer.com/profile/" + str(self._jeton["profil"])

    def baglan(self, profil=""):
        m = re.search(r"(\d{3,})", profil or "")
        if not m:
            self.durum, self.hata = "hazir", "Bu bağlantı tanınmadı. Deezer'daki profil sayfanızın adresini yapıştırın."
            return
        self._jeton = {"profil": m.group(1)}
        self.durum, self.hata = "baglaniyor", ""
        try:
            self._ozet = dict(self._ozet_al(), guncelleme=time.time())
        except ServisHatasi as e:
            self._jeton, self.durum = {}, "hazir"
            self.hata = "Bu profil gizli ya da bulunamadı." if e.kod == 404 else "Profil açılamadı, tekrar deneyin."
            return
        self.durum = "bagli"
        self.uygulama_uri = "https://www.deezer.com/profile/" + m.group(1)
        self._kaydet()

    def _al(self, yol, **q):
        j = istek(self.KOK + yol + ("?" + urllib.parse.urlencode(q) if q else ""))
        if isinstance(j, dict) and j.get("error"):
            e = j["error"]
            raise ServisHatasi("Profil gizli ya da bulunamadı." if e.get("code") in (800, 300, 200) else e.get("message", "Deezer hatası"),
                               404 if e.get("code") == 800 else 0)
        return j

    def _toplam(self, yol):
        try:
            return int(self._al(yol, limit=1).get("total", 0))
        except ServisHatasi:
            return 0

    def _ozet_al(self):
        p = self._jeton["profil"]
        ben = self._al(f"/user/{p}")
        l = self._al(f"/user/{p}/playlists", limit=100)
        listeler = [{"ad": x.get("title", ""), "sayi": x.get("nb_tracks", 0), "resim": x.get("picture_medium", ""),
                     "uri": "", "url": x.get("link", "")} for x in l.get("data") or [] if not x.get("is_loved_track")]
        sevilen = [x for x in l.get("data") or [] if x.get("is_loved_track")]
        favori = sevilen[0].get("nb_tracks", 0) if sevilen else self._toplam(f"/user/{p}/tracks")
        sanat = self._al(f"/user/{p}/artists", limit=30)
        alb = self._al(f"/user/{p}/albums", limit=30)
        return {"hesap": {"ad": ben.get("name", ""), "resim": ben.get("picture_medium", ""), "ayrinti": "Herkese açık profil"},
                "sayilar": [{"ad": "Favori Parçalar", "deger": favori}, {"ad": "Çalma Listeleri", "deger": l.get("total", len(listeler))},
                            {"ad": "Favori Sanatçılar", "deger": sanat.get("total", 0)}, {"ad": "Favori Albümler", "deger": alb.get("total", 0)}],
                "ozelListe": {"ad": "Favori Parçalar", "sayi": favori, "uri": "", "url": sevilen[0].get("link", "") if sevilen else ""},
                "listeler": listeler,
                "sanatcilar": [{"ad": a.get("name", ""), "resim": a.get("picture_medium", ""), "uri": "", "url": a.get("link", "")}
                               for a in sanat.get("data") or []],
                "albumler": [{"ad": a.get("title", ""), "sanatci": (a.get("artist") or {}).get("name", ""), "resim": a.get("cover_medium", ""),
                              "uri": "", "url": a.get("link", "")} for a in alb.get("data") or []]}

    def yenile(self):
        if self._jeton.get("profil"):
            super().yenile()


# ── Yalnız web oynatıcısı olanlar ────────────────────────────────
# Bu servisler kişisel kitaplık için anahtarsız okuma API'si sunmuyor; bağlantı taklidi yerine web oynatıcısı açılır.
WEB_OYNATICILAR = [
    {"kimlik": "apple", "ad": "Apple Music", "logo": "apple-music", "url": "https://music.apple.com/library"},
    {"kimlik": "tidal", "ad": "TIDAL", "logo": "tidal", "url": "https://listen.tidal.com/my-collection"},
    {"kimlik": "soundcloud", "ad": "SoundCloud", "logo": "soundcloud", "url": "https://soundcloud.com/you/library"},
]


SERVISLER = [Spotify, YouTubeMuzik, Deezer]
