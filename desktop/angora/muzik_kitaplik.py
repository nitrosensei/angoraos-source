"""Müzik kitaplığı: SQLite veritabanı, etiket okuma (mutagen), kapak önbelleği, çalma listeleri.
Qt'ye bağlı değildir (yalnız kapak küçültmede QImage kullanılır); arka iş parçacığından güvenle çağrılır.

Veritabanı: ~/.local/share/angora/muzik/kitaplik.db
Kapaklar:   ~/.cache/angora/muzik/kapak/<anahtar>.jpg (512 px) ve <anahtar>_k.jpg (128 px)"""
import hashlib
import json
import os
import random
import re
import sqlite3
import threading
import time
import uuid

VERI = os.path.expanduser("~/.local/share/angora/muzik")
ONBELLEK = os.path.expanduser("~/.cache/angora/muzik/kapak")
VT_YOLU = os.path.join(VERI, "kitaplik.db")

UZANTILAR = {".mp3", ".m4a", ".m4b", ".aac", ".flac", ".ogg", ".oga", ".opus", ".wav", ".aif", ".aiff",
             ".wma", ".ape", ".wv", ".mpc", ".alac"}
KAYIPSIZ = {".flac", ".wav", ".aif", ".aiff", ".ape", ".wv", ".alac"}
KAPAK_ADLARI = ("cover", "folder", "front", "album", "kapak", "albumart", "albumartsmall")

SEMA = """
CREATE TABLE IF NOT EXISTS sarki (
    id INTEGER PRIMARY KEY,
    yol TEXT UNIQUE NOT NULL,
    mtime REAL, boyut INTEGER,
    baslik TEXT, sanatci TEXT, album_sanatci TEXT, album TEXT, tur TEXT,
    yil INTEGER DEFAULT 0, parca INTEGER DEFAULT 0, disk INTEGER DEFAULT 0,
    sure REAL DEFAULT 0, bit_hizi INTEGER DEFAULT 0, bicim TEXT,
    kapak TEXT DEFAULT '', soz INTEGER DEFAULT 0,
    ozet TEXT DEFAULT '',
    eklenme REAL, calma INTEGER DEFAULT 0, son_calma REAL DEFAULT 0, atlama INTEGER DEFAULT 0,
    begeni INTEGER DEFAULT 0
);
CREATE INDEX IF NOT EXISTS sarki_album ON sarki(album_sanatci, album);
CREATE INDEX IF NOT EXISTS sarki_ozet ON sarki(ozet);
CREATE TABLE IF NOT EXISTS liste (
    id INTEGER PRIMARY KEY, kimlik TEXT UNIQUE, ad TEXT NOT NULL,
    olusturma REAL, degisme REAL
);
CREATE TABLE IF NOT EXISTS liste_sarki (
    liste INTEGER NOT NULL, sira REAL NOT NULL, sarki INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS liste_sarki_l ON liste_sarki(liste, sira);
CREATE TABLE IF NOT EXISTS kapak (anahtar TEXT PRIMARY KEY, renk TEXT);
CREATE TABLE IF NOT EXISTS yoksay (yol TEXT PRIMARY KEY);
CREATE TABLE IF NOT EXISTS ayar (anahtar TEXT PRIMARY KEY, deger TEXT);
"""

ALANLAR = ("id", "yol", "baslik", "sanatci", "album_sanatci", "album", "tur", "yil", "parca", "disk", "sure",
           "bit_hizi", "bicim", "kapak", "soz", "eklenme", "calma", "son_calma", "begeni", "boyut", "ozet")


def kucuk(s):
    """Türkçe uyumlu küçük harf (İ→i, I→ı)."""
    return (s or "").replace("İ", "i").replace("I", "ı").lower()


def _sira_anahtari(s):
    """Sıralama: baştaki "The " yok sayılır, Türkçe harfler doğru yere düşer."""
    s = kucuk(s).strip()
    if s.startswith("the "):
        s = s[4:]
    return s.translate(str.maketrans({"ç": "c~", "ğ": "g~", "ı": "h~", "ö": "o~", "ş": "s~", "ü": "u~"}))


def album_anahtari(album_sanatci, album):
    return (album_sanatci or "") + "\x1f" + (album or "")


def icerik_ozeti(yol, boyut=None):
    """Hızlı içerik özeti: boyut + ilk/son 64 KB SHA-1. Senkronda aynı dosyayı yol bağımsız tanır."""
    h = hashlib.sha1()
    try:
        boyut = boyut if boyut is not None else os.path.getsize(yol)
        h.update(str(boyut).encode())
        with open(yol, "rb") as f:
            h.update(f.read(65536))
            if boyut > 131072:
                f.seek(-65536, os.SEEK_END)
                h.update(f.read(65536))
    except OSError:
        return ""
    return h.hexdigest()


# ── Etiket okuma ─────────────────────────────────────────────────
def _ilk(d, *anahtarlar):
    for a in anahtarlar:
        v = d.get(a)
        if v:
            if isinstance(v, (list, tuple)):
                v = v[0] if v else ""
            v = str(v).strip()
            if v:
                return v
    return ""


def _sayi(v):
    m = re.match(r"\s*(\d+)", str(v or ""))
    return int(m.group(1)) if m else 0


def etiket_oku(yol):
    """mutagen ile etiketleri okur. {baslik, sanatci, ..., resim: bytes|None, soz: bool}"""
    sonuc = {"baslik": "", "sanatci": "", "album_sanatci": "", "album": "", "tur": "", "yil": 0, "parca": 0, "disk": 0,
             "sure": 0.0, "bit_hizi": 0, "bicim": os.path.splitext(yol)[1][1:].upper(), "resim": None, "soz": False}
    try:
        import mutagen
    except ImportError:
        mutagen = None
    if mutagen is not None:
        try:
            ham = mutagen.File(yol)
        except Exception:
            ham = None
        if ham is not None:
            bilgi = getattr(ham, "info", None)
            if bilgi is not None:
                sonuc["sure"] = float(getattr(bilgi, "length", 0) or 0)
                sonuc["bit_hizi"] = int((getattr(bilgi, "bitrate", 0) or 0) / 1000)
            try:
                kolay = mutagen.File(yol, easy=True)
            except Exception:
                kolay = None
            t = dict(kolay.tags or {}) if kolay is not None and kolay.tags is not None else {}
            t = {k.lower(): v for k, v in t.items()}
            if "title" not in t and hasattr(getattr(ham, "tags", None), "getall"):   # kolay kipi olmayan ID3 (wav, aiff)
                t = {}
                for cerceve, ad in (("TIT2", "title"), ("TPE1", "artist"), ("TPE2", "albumartist"), ("TALB", "album"),
                                    ("TCON", "genre"), ("TDRC", "date"), ("TRCK", "tracknumber"), ("TPOS", "discnumber")):
                    c = ham.tags.getall(cerceve)
                    if c and c[0].text:
                        t[ad] = [str(x) for x in c[0].text]
            sonuc["baslik"] = _ilk(t, "title")
            sonuc["sanatci"] = _ilk(t, "artist", "performer")
            sonuc["album_sanatci"] = _ilk(t, "albumartist", "album artist", "album_artist")
            sonuc["album"] = _ilk(t, "album")
            sonuc["tur"] = _ilk(t, "genre")
            sonuc["yil"] = _sayi(_ilk(t, "date", "originaldate", "year"))
            sonuc["parca"] = _sayi(_ilk(t, "tracknumber", "track"))
            sonuc["disk"] = _sayi(_ilk(t, "discnumber", "disc"))
            sonuc["resim"], sonuc["soz"] = _resim_ve_soz(ham)
    if not sonuc["baslik"]:
        ad = os.path.splitext(os.path.basename(yol))[0]
        m = re.match(r"^\s*(\d{1,3})[\s.\-_]+(.+)$", ad)
        if m and not sonuc["parca"]:
            sonuc["parca"] = int(m.group(1))
            ad = m.group(2)
        if " - " in ad and not sonuc["sanatci"]:
            sonuc["sanatci"], ad = [x.strip() for x in ad.split(" - ", 1)]
        sonuc["baslik"] = ad.strip()
    if not sonuc["album"]:
        sonuc["album"] = os.path.basename(os.path.dirname(yol))
        if not sonuc["sanatci"]:                                       # Sanatçı/Albüm/parça düzeni
            ust = os.path.basename(os.path.dirname(os.path.dirname(yol)))
            if ust and ust.lower() not in ("müzik", "music", "muzik", "indirilenler", "downloads"):
                sonuc["sanatci"] = ust
    if not sonuc["album_sanatci"]:
        sonuc["album_sanatci"] = sonuc["sanatci"]
    return sonuc


def _resim_ve_soz(ham):
    """Gömülü kapak (en büyük ön kapak) ve sözlerin varlığı."""
    resim, soz = None, False
    try:
        etiket = ham.tags
        if etiket is not None and hasattr(etiket, "getall"):          # ID3 (mp3, wav, aiff)
            resimler = etiket.getall("APIC")
            on = [r for r in resimler if getattr(r, "type", 3) == 3] or resimler
            if on:
                resim = max(on, key=lambda r: len(r.data)).data
            soz = any(str(u.text).strip() for u in etiket.getall("USLT"))
        elif etiket is not None and "covr" in etiket:                  # MP4
            resim = bytes(etiket["covr"][0])
            soz = bool(etiket.get("\xa9lyr"))
        else:
            resimler = getattr(ham, "pictures", None)                  # FLAC
            if resimler:
                on = [r for r in resimler if r.type == 3] or resimler
                resim = on[0].data
            if etiket is not None:
                anahtarlar = {k.lower() for k in etiket.keys()}
                if not resim and "metadata_block_picture" in anahtarlar:   # Ogg/Opus
                    import base64
                    from mutagen.flac import Picture
                    for v in etiket.get("metadata_block_picture") or etiket.get("METADATA_BLOCK_PICTURE") or []:
                        try:
                            resim = Picture(base64.b64decode(v)).data
                            break
                        except Exception:
                            pass
                soz = bool({"lyrics", "unsyncedlyrics"} & anahtarlar)
    except Exception:
        pass
    return resim, soz


def sozleri_oku(yol):
    """Gömülü şarkı sözleri; yoksa aynı adlı .lrc/.txt dosyası. Zaman damgaları ([00:12.34]) atılır."""
    metin = ""
    try:
        import mutagen
        ham = mutagen.File(yol)
        t = getattr(ham, "tags", None)
        if t is not None:
            if hasattr(t, "getall"):
                metin = "\n\n".join(str(u.text) for u in t.getall("USLT") if str(u.text).strip())
            elif "\xa9lyr" in t:
                metin = str(t["\xa9lyr"][0])
            else:
                for k in ("LYRICS", "lyrics", "UNSYNCEDLYRICS", "unsyncedlyrics"):
                    if k in t:
                        metin = str(t[k][0])
                        break
    except Exception:
        pass
    if not metin.strip():
        kok = os.path.splitext(yol)[0]
        for u in (".lrc", ".txt"):
            try:
                with open(kok + u, encoding="utf-8", errors="replace") as f:
                    metin = f.read()
                break
            except OSError:
                pass
    metin = re.sub(r"\[\d{1,2}:\d{2}(?:[.:]\d{1,3})?\]", "", metin)
    metin = re.sub(r"^\[(?:ar|ti|al|by|offset|length|re|ve):.*\]$", "", metin, flags=re.M)
    return re.sub(r"\n{3,}", "\n\n", metin.replace("\r\n", "\n")).strip()


# ── Kapak önbelleği ──────────────────────────────────────────────
def _klasor_kapagi(dizin, _onbellek={}):
    if dizin in _onbellek:
        return _onbellek[dizin]
    bulunan = ""
    try:
        adaylar = []
        for ad in os.listdir(dizin):
            kok, uz = os.path.splitext(ad)
            if uz.lower() in (".jpg", ".jpeg", ".png", ".webp"):
                k = kucuk(kok)
                oncelik = KAPAK_ADLARI.index(k) if k in KAPAK_ADLARI else (50 if "cover" in k or "front" in k else 99)
                adaylar.append((oncelik, ad))
        adaylar.sort()
        if adaylar and adaylar[0][0] < 99:
            bulunan = os.path.join(dizin, adaylar[0][1])
    except OSError:
        pass
    if len(_onbellek) > 512:
        _onbellek.clear()
    _onbellek[dizin] = bulunan
    return bulunan


def kapak_kaydet(veri=None, dosya=None):
    """Kapak resmini küçültüp önbelleğe yazar; (anahtar, baskın renk) döner. Zaten varsa yeniden üretmez."""
    try:
        if veri is None and dosya:
            with open(dosya, "rb") as f:
                veri = f.read()
    except OSError:
        return "", ""
    if not veri:
        return "", ""
    anahtar = hashlib.sha1(veri).hexdigest()[:20]
    buyuk = os.path.join(ONBELLEK, anahtar + ".jpg")
    if os.path.exists(buyuk):
        return anahtar, None
    try:
        from PySide6.QtGui import QImage, QColor
        from PySide6.QtCore import Qt
        r = QImage.fromData(veri)
        if r.isNull():
            return "", ""
        os.makedirs(ONBELLEK, exist_ok=True)
        kenar = min(r.width(), r.height())
        r = r.copy((r.width() - kenar) // 2, (r.height() - kenar) // 2, kenar, kenar)
        r.scaled(512, 512, Qt.IgnoreAspectRatio, Qt.SmoothTransformation).save(buyuk + ".yeni", "JPG", 88)
        os.replace(buyuk + ".yeni", buyuk)
        r.scaled(128, 128, Qt.IgnoreAspectRatio, Qt.SmoothTransformation).save(os.path.join(ONBELLEK, anahtar + "_k.jpg"), "JPG", 85)
        # Baskın renk: kenarlar hariç ortalama, koyu/açık arayüzde okunur kalsın diye doygunluğu sınırlı
        o = r.scaled(8, 8, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
        top = [0, 0, 0]
        for y in range(1, 7):
            for x in range(1, 7):
                c = QColor(o.pixel(x, y))
                top[0] += c.red(); top[1] += c.green(); top[2] += c.blue()
        c = QColor(top[0] // 36, top[1] // 36, top[2] // 36)
        h, s, v, _ = c.getHsv()
        c = QColor.fromHsv(max(h, 0), min(s, 170), max(60, min(v, 200)))
        return anahtar, c.name()
    except Exception as e:
        print("muzik: kapak üretilemedi", e)
        return "", ""


def kapak_yolu(anahtar, kucuk_mu=False):
    if not anahtar:
        return ""
    return os.path.join(ONBELLEK, anahtar + ("_k" if kucuk_mu else "") + ".jpg")


# ── Kitaplık ─────────────────────────────────────────────────────
class Kitaplik:
    def __init__(self, yol=VT_YOLU):
        os.makedirs(os.path.dirname(yol), exist_ok=True)
        self._kilit = threading.RLock()
        self._vt = sqlite3.connect(yol, check_same_thread=False, timeout=10)
        self._vt.row_factory = sqlite3.Row
        self._vt.execute("PRAGMA journal_mode=WAL")
        self._vt.executescript(SEMA)
        self.iptal = False

    # ── Ayarlar ───────────────────────────────────────────────
    def ayar(self, anahtar, varsayilan=None):
        with self._kilit:
            r = self._vt.execute("SELECT deger FROM ayar WHERE anahtar=?", (anahtar,)).fetchone()
        if not r:
            return varsayilan
        try:
            return json.loads(r[0])
        except ValueError:
            return varsayilan

    def ayar_yaz(self, anahtar, deger):
        with self._kilit, self._vt:
            self._vt.execute("INSERT OR REPLACE INTO ayar VALUES (?, ?)", (anahtar, json.dumps(deger, ensure_ascii=False)))

    def klasorler(self):
        return self.ayar("klasorler", None)

    # ── Tarama ────────────────────────────────────────────────
    def tara(self, kokler, ilerleme=None, yalniz=None):
        """Klasörleri artımlı tarar: yeni/değişen dosyalar okunur, silinenler çıkarılır.
        yalniz: verilirse yalnız bu alt klasörler (izleyiciden gelen değişiklik). Dönüş: (eklenen, guncellenen, silinen)."""
        self.iptal = False
        with self._kilit:
            mevcut = {r["yol"]: (r["mtime"], r["boyut"]) for r in self._vt.execute("SELECT yol, mtime, boyut FROM sarki")}
            yoksay = {r[0] for r in self._vt.execute("SELECT yol FROM yoksay")}
        bulunan = set()
        is_listesi = []
        taranan_kokler = [os.path.abspath(k) for k in (yalniz or kokler) if os.path.isdir(k)]
        for kok in taranan_kokler:
            for dizin, altlar, dosyalar in os.walk(kok, followlinks=False):
                altlar[:] = [a for a in altlar if not a.startswith(".")]
                for ad in dosyalar:
                    if os.path.splitext(ad)[1].lower() not in UZANTILAR or ad.startswith("."):
                        continue
                    yol = os.path.join(dizin, ad)
                    if yol in yoksay:
                        continue
                    try:
                        st = os.stat(yol)
                    except OSError:
                        continue
                    bulunan.add(yol)
                    eski = mevcut.get(yol)
                    if eski is None or abs((eski[0] or 0) - st.st_mtime) > 0.5 or eski[1] != st.st_size:
                        is_listesi.append((yol, st, eski is None))
        eklenen = guncellenen = 0
        simdi = time.time()
        toplu = []
        for i, (yol, st, yeni) in enumerate(is_listesi):
            if self.iptal:
                break
            e = etiket_oku(yol)
            anahtar, renk = kapak_kaydet(veri=e["resim"]) if e["resim"] else ("", "")
            if not anahtar:
                k = _klasor_kapagi(os.path.dirname(yol))
                if k:
                    anahtar, renk = kapak_kaydet(dosya=k)
            if anahtar and renk:
                with self._kilit, self._vt:
                    self._vt.execute("INSERT OR REPLACE INTO kapak VALUES (?, ?)", (anahtar, renk))
            toplu.append((yol, st.st_mtime, st.st_size, e["baslik"], e["sanatci"], e["album_sanatci"], e["album"], e["tur"],
                          e["yil"], e["parca"], e["disk"], e["sure"], e["bit_hizi"], e["bicim"], anahtar, int(e["soz"]),
                          icerik_ozeti(yol, st.st_size), min(st.st_mtime, simdi) if yeni and not mevcut else simdi))
            if yeni:
                eklenen += 1
            else:
                guncellenen += 1
            if len(toplu) >= 50 or i == len(is_listesi) - 1:
                self._toplu_yaz(toplu)
                toplu = []
                if ilerleme:
                    ilerleme(i + 1, len(is_listesi))
        if toplu:
            self._toplu_yaz(toplu)
        # Taranan köklerin altında artık bulunmayanlar silinir
        silinen = 0
        if not self.iptal:
            onekler = tuple(k.rstrip(os.sep) + os.sep for k in taranan_kokler)
            # Kitaplık kökü olmaktan çıkan klasörlerin şarkıları da gider (tam taramada)
            tum = tuple(os.path.abspath(k).rstrip(os.sep) + os.sep for k in kokler)
            gidecek = [y for y in mevcut if (y.startswith(onekler) and y not in bulunan) or
                       (yalniz is None and not y.startswith(tum) and not os.path.exists(y))]
            if gidecek:
                with self._kilit, self._vt:
                    for i in range(0, len(gidecek), 500):
                        parca = gidecek[i:i + 500]
                        ids = [r[0] for r in self._vt.execute(f"SELECT id FROM sarki WHERE yol IN ({','.join('?' * len(parca))})", parca)]
                        if ids:
                            self._vt.execute(f"DELETE FROM liste_sarki WHERE sarki IN ({','.join('?' * len(ids))})", ids)
                        self._vt.execute(f"DELETE FROM sarki WHERE yol IN ({','.join('?' * len(parca))})", parca)
                silinen = len(gidecek)
        return eklenen, guncellenen, silinen

    def _toplu_yaz(self, satirlar):
        with self._kilit, self._vt:
            for s in satirlar:
                r = self._vt.execute("UPDATE sarki SET mtime=?, boyut=?, baslik=?, sanatci=?, album_sanatci=?, album=?, tur=?, yil=?, "
                                     "parca=?, disk=?, sure=?, bit_hizi=?, bicim=?, kapak=?, soz=?, ozet=? WHERE yol=?",
                                     s[1:17] + (s[0],))
                if r.rowcount == 0:
                    self._vt.execute("INSERT INTO sarki (yol, mtime, boyut, baslik, sanatci, album_sanatci, album, tur, yil, parca, disk, "
                                     "sure, bit_hizi, bicim, kapak, soz, ozet, eklenme) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", s)

    def dosya_ekle(self, yollar):
        """Kitaplık klasörleri dışındaki tek tek dosyalar (sürükle-bırak, "Birlikte Aç")."""
        eklenecek = []
        for y in yollar:
            y = os.path.abspath(y)
            if os.path.isfile(y) and os.path.splitext(y)[1].lower() in UZANTILAR:
                eklenecek.append(y)
        with self._kilit, self._vt:
            for y in eklenecek:
                self._vt.execute("DELETE FROM yoksay WHERE yol=?", (y,))
        simdi = time.time()
        satirlar = []
        for y in eklenecek:
            st = os.stat(y)
            e = etiket_oku(y)
            anahtar, renk = kapak_kaydet(veri=e["resim"]) if e["resim"] else ("", "")
            if not anahtar and _klasor_kapagi(os.path.dirname(y)):
                anahtar, renk = kapak_kaydet(dosya=_klasor_kapagi(os.path.dirname(y)))
            if anahtar and renk:
                with self._kilit, self._vt:
                    self._vt.execute("INSERT OR REPLACE INTO kapak VALUES (?, ?)", (anahtar, renk))
            satirlar.append((y, st.st_mtime, st.st_size, e["baslik"], e["sanatci"], e["album_sanatci"], e["album"], e["tur"],
                             e["yil"], e["parca"], e["disk"], e["sure"], e["bit_hizi"], e["bicim"], anahtar, int(e["soz"]),
                             icerik_ozeti(y, st.st_size), simdi))
        self._toplu_yaz(satirlar)
        with self._kilit:
            return [r[0] for r in self._vt.execute(
                f"SELECT id FROM sarki WHERE yol IN ({','.join('?' * len(eklenecek))})", eklenecek)] if eklenecek else []

    def kaldir(self, ids, yoksay=True):
        if not ids:
            return
        with self._kilit, self._vt:
            q = ",".join("?" * len(ids))
            if yoksay:
                for r in self._vt.execute(f"SELECT yol FROM sarki WHERE id IN ({q})", ids).fetchall():
                    self._vt.execute("INSERT OR IGNORE INTO yoksay VALUES (?)", (r[0],))
            self._vt.execute(f"DELETE FROM liste_sarki WHERE sarki IN ({q})", ids)
            self._vt.execute(f"DELETE FROM sarki WHERE id IN ({q})", ids)

    # ── Okuma ─────────────────────────────────────────────────
    def renkler(self):
        with self._kilit:
            return {r[0]: r[1] for r in self._vt.execute("SELECT anahtar, renk FROM kapak")}

    def sarkilar(self):
        with self._kilit:
            return [dict(r) for r in self._vt.execute(f"SELECT {', '.join(ALANLAR)} FROM sarki")]

    def sarki(self, i):
        with self._kilit:
            r = self._vt.execute(f"SELECT {', '.join(ALANLAR)} FROM sarki WHERE id=?", (i,)).fetchone()
        return dict(r) if r else None

    def calindi(self, i, atlandi=False):
        with self._kilit, self._vt:
            if atlandi:
                self._vt.execute("UPDATE sarki SET atlama=atlama+1 WHERE id=?", (i,))
            else:
                self._vt.execute("UPDATE sarki SET calma=calma+1, son_calma=? WHERE id=?", (time.time(), i))

    def begen(self, i, deger):
        with self._kilit, self._vt:
            self._vt.execute("UPDATE sarki SET begeni=? WHERE id=?", (1 if deger else 0, i))

    def sayac_birlestir(self, ozet, calma, son_calma):
        """Senkron: karşı cihazdaki çalma sayısı farkı eklenir (iki yönlü birleştirme muzik_aygit'te)."""
        with self._kilit, self._vt:
            self._vt.execute("UPDATE sarki SET calma=calma+?, son_calma=MAX(son_calma, ?) WHERE ozet=?", (calma, son_calma, ozet))

    # ── Çalma listeleri ───────────────────────────────────────
    def listeler(self):
        with self._kilit:
            return [dict(r) for r in self._vt.execute(
                "SELECT l.id, l.kimlik, l.ad, l.olusturma, l.degisme, COUNT(ls.sarki) AS sayi, COALESCE(SUM(s.sure), 0) AS sure "
                "FROM liste l LEFT JOIN liste_sarki ls ON ls.liste=l.id LEFT JOIN sarki s ON s.id=ls.sarki "
                "GROUP BY l.id ORDER BY l.olusturma")]

    def liste_olustur(self, ad, kimlik=None):
        simdi = time.time()
        with self._kilit, self._vt:
            c = self._vt.execute("INSERT INTO liste (kimlik, ad, olusturma, degisme) VALUES (?, ?, ?, ?)",
                                 (kimlik or uuid.uuid4().hex, ad, simdi, simdi))
            return c.lastrowid

    def liste_adlandir(self, i, ad):
        with self._kilit, self._vt:
            self._vt.execute("UPDATE liste SET ad=?, degisme=? WHERE id=?", (ad, time.time(), i))

    def liste_sil(self, i):
        with self._kilit, self._vt:
            self._vt.execute("DELETE FROM liste_sarki WHERE liste=?", (i,))
            self._vt.execute("DELETE FROM liste WHERE id=?", (i,))

    def listeye_ekle(self, i, sarkilar):
        with self._kilit, self._vt:
            r = self._vt.execute("SELECT COALESCE(MAX(sira), 0) FROM liste_sarki WHERE liste=?", (i,)).fetchone()
            sira = r[0]
            for s in sarkilar:
                sira += 1
                self._vt.execute("INSERT INTO liste_sarki VALUES (?, ?, ?)", (i, sira, s))
            self._vt.execute("UPDATE liste SET degisme=? WHERE id=?", (time.time(), i))

    def listeden_cikar(self, i, siralar):
        """siralar: listedeki konumlar (0'dan). Aynı şarkı listede birden çok kez olabilir."""
        with self._kilit, self._vt:
            rowids = [r[0] for r in self._vt.execute("SELECT rowid FROM liste_sarki WHERE liste=? ORDER BY sira", (i,))]
            sil = [rowids[k] for k in siralar if 0 <= k < len(rowids)]
            if sil:
                self._vt.execute(f"DELETE FROM liste_sarki WHERE rowid IN ({','.join('?' * len(sil))})", sil)
            self._vt.execute("UPDATE liste SET degisme=? WHERE id=?", (time.time(), i))

    def liste_tasi(self, i, kaynak, hedef):
        with self._kilit, self._vt:
            satirlar = [r[0] for r in self._vt.execute("SELECT rowid FROM liste_sarki WHERE liste=? ORDER BY sira", (i,))]
            if not (0 <= kaynak < len(satirlar)):
                return
            r = satirlar.pop(kaynak)
            satirlar.insert(max(0, min(hedef, len(satirlar))), r)
            for n, rid in enumerate(satirlar):
                self._vt.execute("UPDATE liste_sarki SET sira=? WHERE rowid=?", (n + 1, rid))

    def liste_sarkilari(self, i):
        with self._kilit:
            return [r[0] for r in self._vt.execute("SELECT sarki FROM liste_sarki WHERE liste=? ORDER BY sira", (i,))]

    def liste_kimligi(self, i):
        with self._kilit:
            r = self._vt.execute("SELECT kimlik FROM liste WHERE id=?", (i,)).fetchone()
        return r[0] if r else ""


def karistir(ids, ilk=None):
    """Karıştırılmış sıra; ilk verilirse başa alınır."""
    l = [x for x in ids if x != ilk]
    random.shuffle(l)
    return ([ilk] if ilk is not None and ilk in ids else []) + l
