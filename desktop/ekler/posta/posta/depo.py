"""Yerel posta deposu: SQLite dizin + ileti dosyaları (.eml). Çevrimdışı okuma, arama ve bekleyen işler buradan çalışır.

  ~/.config/angora/posta.json             hesapların açık bilgileri ve tercihler (parola yok)
  ~/.local/share/angora/posta/dizin.db    klasörler, ileti başlıkları, bekleyen işler, giden kutusu
  ~/.local/share/angora/posta/iletiler/   indirilen iletiler (yalnız kullanıcı okuyabilir)
  Secret Service (angora.gizli, tür "posta")   parola / OAuth belirteci"""
import json
import os
import shutil
import sqlite3
import threading
import time

from . import ileti

SEMA = """
CREATE TABLE IF NOT EXISTS klasor(id INTEGER PRIMARY KEY, hesap TEXT, yol TEXT, ad TEXT, tur TEXT DEFAULT '', uidvalidity INTEGER DEFAULT 0,
  okunmamis INTEGER DEFAULT 0, toplam INTEGER DEFAULT 0, bitti INTEGER DEFAULT 0, esitlendi REAL DEFAULT 0, UNIQUE(hesap, yol));
CREATE TABLE IF NOT EXISTS ileti(id INTEGER PRIMARY KEY, klasor INTEGER, uid INTEGER, mid TEXT, kimden_ad TEXT, kimden TEXT, kime TEXT,
  konu TEXT, tarih REAL, okundu INTEGER, yildiz INTEGER, yanitlandi INTEGER DEFAULT 0, ek INTEGER DEFAULT 0, boyut INTEGER DEFAULT 0,
  ozet TEXT DEFAULT '', ara TEXT DEFAULT '', indi INTEGER DEFAULT 0, UNIQUE(klasor, uid));
CREATE INDEX IF NOT EXISTS ileti_sira ON ileti(klasor, tarih DESC);
CREATE TABLE IF NOT EXISTS isler(id INTEGER PRIMARY KEY, hesap TEXT, tur TEXT, veri TEXT, deneme INTEGER DEFAULT 0);
CREATE TABLE IF NOT EXISTS giden(id INTEGER PRIMARY KEY, hesap TEXT, yol TEXT, kimden TEXT, alicilar TEXT, konu TEXT, zaman REAL,
  durum TEXT DEFAULT 'bekliyor', hata TEXT DEFAULT '', ek TEXT DEFAULT '{}');
CREATE TABLE IF NOT EXISTS adres(eposta TEXT PRIMARY KEY, ad TEXT, sayi INTEGER, son REAL);
"""


def _xdg(d, y):
    return os.path.join(os.environ.get(d) or os.path.expanduser(y), "angora")


def ayar_yolu():
    return os.path.join(_xdg("XDG_CONFIG_HOME", "~/.config"), "posta.json")


def veri_dizini():
    return os.path.join(_xdg("XDG_DATA_HOME", "~/.local/share"), "posta")


def onde_dosyasi():
    return os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "angora-posta-onde")


def ayar_oku():
    try:
        with open(ayar_yolu(), encoding="utf-8") as f:
            d = json.load(f)
            return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def ayar_yaz(d):
    y = ayar_yolu()
    os.makedirs(os.path.dirname(y), exist_ok=True)
    with open(y + ".yeni", "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False, indent=2)
    os.chmod(y + ".yeni", 0o600)
    os.replace(y + ".yeni", y)


def hesaplar():
    return ayar_oku().get("hesaplar", [])


class Depo:
    def __init__(self, dizin=None):
        self.dizin = dizin or veri_dizini()
        os.makedirs(os.path.join(self.dizin, "iletiler"), exist_ok=True)
        os.chmod(self.dizin, 0o700)
        self.kilit = threading.RLock()
        self.b = sqlite3.connect(os.path.join(self.dizin, "dizin.db"), check_same_thread=False, isolation_level=None)
        self.b.row_factory = sqlite3.Row
        self.b.execute("PRAGMA journal_mode=WAL")
        self.b.execute("PRAGMA synchronous=NORMAL")
        self.b.executescript(SEMA)
        # Uygulama gönderirken kapandıysa sonucu bilinmez: kendiliğinden yinelenmez (iki kez gitmesin), kullanıcıya sorulur
        self.b.execute("UPDATE giden SET durum='hata', hata='Gönderim yarıda kaldı. Gitmiş olabilir; Gönderilmiş klasörüne bakın.' WHERE durum='gonderiliyor'")

    def sor(self, s, *a):
        with self.kilit:
            return [dict(r) for r in self.b.execute(s, a)]

    def bir(self, s, *a):
        l = self.sor(s, *a)
        return l[0] if l else None

    def yap(self, s, *a):
        with self.kilit:
            return self.b.execute(s, a).lastrowid

    def toplu(self, is_):
        """is_() tek işlemde (transaction) çalışır."""
        with self.kilit:
            self.b.execute("BEGIN")
            try:
                r = is_()
                self.b.execute("COMMIT")
                return r
            except BaseException:
                self.b.execute("ROLLBACK")
                raise

    # ── Klasör ─────────────────────────────────────────────────
    def klasorleri_yaz(self, hesap, liste):
        """liste: [(yol, ad, tur)]. Sunucuda olmayan klasör yerelden de kalkar."""
        def is_():
            for yol, ad, tur in liste:
                self.yap("INSERT INTO klasor(hesap,yol,ad,tur) VALUES(?,?,?,?) ON CONFLICT(hesap,yol) DO UPDATE SET ad=excluded.ad, tur=excluded.tur",
                         hesap, yol, ad, tur)
            yollar = {x[0] for x in liste}
            for k in self.sor("SELECT id,yol FROM klasor WHERE hesap=?", hesap):
                if k["yol"] not in yollar:
                    self.klasor_bosalt(k["id"])
                    self.yap("DELETE FROM klasor WHERE id=?", k["id"])
        self.toplu(is_)

    def klasor(self, kid):
        return self.bir("SELECT * FROM klasor WHERE id=?", kid)

    def klasor_turu(self, hesap, tur):
        return self.bir("SELECT * FROM klasor WHERE hesap=? AND tur=?", hesap, tur)

    def klasor_bosalt(self, kid):
        self.yap("DELETE FROM ileti WHERE klasor=?", kid)
        self.yap("UPDATE klasor SET bitti=0 WHERE id=?", kid)
        shutil.rmtree(os.path.join(self.dizin, "iletiler", str(kid)), ignore_errors=True)

    # ── İleti ──────────────────────────────────────────────────
    def yol(self, i):
        return os.path.join(self.dizin, "iletiler", str(i["klasor"]), "%d.eml" % i["uid"])

    def ham(self, i):
        try:
            with open(self.yol(i), "rb") as f:
                return f.read()
        except OSError:
            return None

    def ham_yaz(self, i, ham):
        y = self.yol(i)
        os.makedirs(os.path.dirname(y), exist_ok=True)
        with open(y + ".yeni", "wb") as f:
            f.write(ham)
        os.replace(y + ".yeni", y)
        d = ileti.coz(ham)
        ara = ileti.sade(" ".join([i["konu"] or "", i["kimden_ad"] or "", i["kimden"] or "", i["kime"] or "", ileti.duz_metin(d)[:20000]]))
        self.yap("UPDATE ileti SET ozet=?, ara=?, indi=1, ek=? WHERE id=?", ileti.ozet(d), ara, int(any(not e["ici"] for e in d["ekler"])), i["id"])
        return d

    def ileti(self, iid):
        return self.bir("SELECT * FROM ileti WHERE id=?", iid)

    def ileti_sil(self, iid):
        i = self.ileti(iid)
        if i:
            self.yap("DELETE FROM ileti WHERE id=?", iid)
            try:
                os.remove(self.yol(i))
            except OSError:
                pass

    def liste(self, klasorler, suzgec="", arama="", sinir=200):
        if not klasorler:
            return []
        kosul, a = ["i.klasor IN (%s)" % ",".join("?" * len(klasorler))], list(klasorler)
        if suzgec == "okunmamis":
            kosul.append("i.okundu=0")
        elif suzgec == "yildiz":
            kosul.append("i.yildiz=1")
        elif suzgec == "ek":
            kosul.append("i.ek=1")
        for s in ileti.sade(arama).split()[:8]:
            kosul.append("i.ara LIKE ? ESCAPE '\\'")
            a.append("%" + s.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%")
        return self.sor("SELECT i.*, k.hesap, k.tur AS klasor_tur, k.ad AS klasor_ad FROM ileti i JOIN klasor k ON k.id=i.klasor WHERE "
                        + " AND ".join(kosul) + " ORDER BY i.tarih DESC, i.uid DESC LIMIT ?", *a, sinir)

    # ── Adresler (otomatik tamamlama) ──────────────────────────
    def adres_ekle(self, ad, eposta, puan=1):
        self.yap("INSERT INTO adres VALUES(?,?,?,?) ON CONFLICT(eposta) DO UPDATE SET sayi=sayi+?, son=excluded.son, "
                 "ad=CASE WHEN excluded.ad!='' THEN excluded.ad ELSE ad END", eposta.lower(), ad, puan, time.time(), puan)

    def adres_ara(self, s, n=6):
        s = ileti.sade(s)
        l = [x for x in self.sor("SELECT * FROM adres ORDER BY sayi DESC, son DESC LIMIT 4000")
             if any(w.startswith(s) for w in ileti.sade(x["ad"]).split()) or x["eposta"].startswith(s)] if s else []
        return l[:n]

    # ── Hesap silme ────────────────────────────────────────────
    def hesap_sil(self, hesap):
        for k in self.sor("SELECT id FROM klasor WHERE hesap=?", hesap):
            self.klasor_bosalt(k["id"])
        for t in ("klasor", "isler", "giden"):
            self.yap("DELETE FROM %s WHERE hesap=?" % t, hesap)
