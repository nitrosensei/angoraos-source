"""IMAP Notes eşitlemesi (iCloud, Fastmail ve Apple Notlar'ın "posta hesabı notları" biçimini kullanan her sunucu).

Her not, "Notes" klasöründe (alt klasörler: "Notes/<ad>") bir HTML e-posta iletisidir:
  X-Uniform-Type-Identifier: com.apple.mail-note
  X-Universally-Unique-Identifier: <UUID>        (notun kalıcı kimliği; düzenlemede ileti yenilenir, kimlik kalır)
Resimler multipart/related içinde Content-ID ile gelir ("cid:" adresleri).
Ağ işlemleri engelleyicidir: arka planda çağrılır. Dönüştürücüler (HTML ↔ özet) notlar_arka'dan verilir."""
import email
import email.policy
import email.utils
import html as htmlmod
import imaplib
import mimetypes
import os
import re
import time
import uuid
from email.message import EmailMessage

from . import notlar_depo as depo

SUNUCULAR = {"icloud": ("imap.mail.me.com", 993), "fastmail": ("imap.fastmail.com", 993)}
KOK_KUTU = "Notes"
TUR = "com.apple.mail-note"


class ImapHata(Exception):
    pass


# ── İleti ↔ not ─────────────────────────────────────────────────
def ileti_olustur(kimlik, baslik, html, kimden, olusturma=None, degisme=None):
    """Not → RFC 822 bayt. html içindeki file:// resimleri cid: ekine çevrilir."""
    resimler = []

    def degistir(m):
        yol = m.group(2)
        yerel = yol[7:] if yol.startswith("file://") else yol
        if not os.path.isfile(yerel):
            return m.group(0)
        cid = uuid.uuid4().hex + "@angoraos"
        resimler.append((cid, yerel))
        return m.group(1) + "cid:" + cid + m.group(3)
    govde = re.sub(r'(<img[^>]*?src=")([^"]+)(")', degistir, html)
    msj = EmailMessage(policy=email.policy.SMTP)
    msj["Subject"] = baslik or "Yeni Not"
    msj["From"] = kimden
    msj["Date"] = email.utils.formatdate(degisme or time.time(), localtime=True)
    msj["X-Uniform-Type-Identifier"] = TUR
    msj["X-Universally-Unique-Identifier"] = kimlik
    msj["X-Mail-Created-Date"] = email.utils.formatdate(olusturma or time.time(), localtime=True)
    msj["Mime-Version"] = "1.0"
    msj.set_content(govde, subtype="html", charset="utf-8")
    for cid, yol in resimler:
        tur = (mimetypes.guess_type(yol)[0] or "application/octet-stream").split("/")
        with open(yol, "rb") as f:
            msj.add_related(f.read(), maintype=tur[0], subtype=tur[1], cid="<" + cid + ">",
                            filename=os.path.basename(yol), disposition="inline")
    return msj.as_bytes()


def ileti_coz(ham, ek_dizini):
    """RFC 822 → {kimlik, baslik, html, degisme, olusturma}. Resimler ek_dizini'ne yazılır, cid: → file://."""
    msj = email.message_from_bytes(ham, policy=email.policy.default)
    kimlik = (msj.get("X-Universally-Unique-Identifier") or "").strip().upper()
    govde, duz, cidler = None, None, {}
    for p in msj.walk():
        if p.is_multipart():
            continue
        tur = p.get_content_type()
        if tur == "text/html" and govde is None:
            govde = p.get_content()
        elif tur == "text/plain" and duz is None:
            duz = p.get_content()
        elif p.get_content_maintype() == "image":
            cid = (p.get("Content-ID") or "").strip("<> ")
            ad = depo.guvenli_ad(p.get_filename() or (uuid.uuid4().hex + (mimetypes.guess_extension(tur) or ".bin")))
            if cid:
                os.makedirs(ek_dizini, exist_ok=True)
                yol = os.path.join(ek_dizini, ad)
                with open(yol, "wb") as f:
                    f.write(p.get_payload(decode=True) or b"")
                cidler[cid] = "file://" + yol.replace("\\", "/")
    if govde is None:
        govde = "<p>" + htmlmod.escape(duz or "").replace("\n", "<br>") + "</p>"
    for cid, url in cidler.items():
        govde = govde.replace("cid:" + cid, url)

    def zaman(baslik):
        try:
            return email.utils.parsedate_to_datetime(msj.get(baslik)).timestamp()
        except (TypeError, ValueError):
            return None
    return {"kimlik": kimlik or str(uuid.uuid4()).upper(), "baslik": str(msj.get("Subject") or ""), "html": govde,
            "degisme": zaman("Date") or time.time(), "olusturma": zaman("X-Mail-Created-Date") or zaman("Date") or time.time()}


# ── Bağlantı ────────────────────────────────────────────────────
def _q(kutu):
    """IMAP kutu adı: değiştirilmiş UTF-7 + tırnak."""
    return '"' + _utf7(kutu).replace("\\", "\\\\").replace('"', '\\"') + '"'


def _utf7(s):
    out, tampon = [], []

    def bosalt():
        if tampon:
            import base64
            b = base64.b64encode("".join(tampon).encode("utf-16-be")).decode().rstrip("=").replace("/", ",")
            out.append("&" + b + "-")
            tampon.clear()
    for ch in s:
        if 0x20 <= ord(ch) <= 0x7E:
            bosalt()
            out.append("&-" if ch == "&" else ch)
        else:
            tampon.append(ch)
    bosalt()
    return "".join(out)


def _utf7_coz(s):
    import base64

    def coz(m):
        if m.group(1) == "":
            return "&"
        b = m.group(1).replace(",", "/")
        return base64.b64decode(b + "=" * (-len(b) % 4)).decode("utf-16-be")
    return re.sub(r"&([^-]*)-", coz, s)


class Baglanti:
    def __init__(self, saglayici, kullanici, parola):
        sunucu = SUNUCULAR.get(saglayici)
        if not sunucu:
            raise ImapHata("Bu hesap türü notları desteklemiyor.")
        try:
            self.c = imaplib.IMAP4_SSL(sunucu[0], sunucu[1], timeout=40)
            self.c.login(kullanici, parola)
        except imaplib.IMAP4.error as e:
            raise ImapHata("Kullanıcı adı ya da parola kabul edilmedi.") from e
        except OSError as e:
            raise ImapHata("Not sunucusuna bağlanılamadı.") from e
        self.kullanici = kullanici

    def kapat(self):
        try:
            self.c.logout()
        except Exception:
            pass

    def _tamam(self, r, ileti="Sunucu isteği reddetti."):
        if r[0] != "OK":
            raise ImapHata(ileti + " " + " ".join(x.decode(errors="replace") if isinstance(x, bytes) else str(x) for x in r[1] if x)[:160])
        return r[1]

    def kutular(self):
        """Notes ve alt klasörleri: [(imap adı, görünen ad)]."""
        satirlar = self._tamam(self.c.list('""', '"' + KOK_KUTU + '*"'))
        l = []
        for s in satirlar:
            if not s:
                continue
            s = s.decode(errors="replace") if isinstance(s, bytes) else str(s)
            m = re.match(r'\((?P<b>[^)]*)\)\s+(?P<a>"[^"]*"|NIL)\s+(?P<ad>.+)$', s)
            if not m or "\\Noselect" in m.group("b"):
                continue
            ad = m.group("ad").strip()
            if ad.startswith('"'):
                ad = ad[1:-1].replace('\\"', '"').replace("\\\\", "\\")
            ayrac = m.group("a").strip('"') if m.group("a") != "NIL" else "/"
            gorunen = _utf7_coz(ad)
            if gorunen == KOK_KUTU:
                l.append((ad, "Notlar"))
            elif gorunen.startswith(KOK_KUTU + ayrac):
                l.append((ad, gorunen[len(KOK_KUTU) + len(ayrac):]))
        if not l:      # hiç not yazılmamış hesap: kök klasörü aç
            self.c.create(_q(KOK_KUTU))
            l.append((KOK_KUTU, "Notlar"))
        return l

    def olustur(self, gorunen):
        ayrac = "/"
        ad = KOK_KUTU + ayrac + gorunen
        self._tamam(self.c.create(_q(ad)), "Klasör oluşturulamadı.")
        return _utf7(ad)

    def sec(self, kutu):
        r = self._tamam(self.c.select('"' + kutu + '"'), "Klasör açılamadı.")
        gecerlilik = self.c.untagged_responses.get("UIDVALIDITY", [b"0"])[0]
        return int(r[0] or 0), int(gecerlilik)

    def basliklar(self):
        """{imap uid: UUID} — silinmemiş tüm notlar."""
        r = self._tamam(self.c.uid("SEARCH", None, "UNDELETED"))
        uidler = (r[0] or b"").split()
        sonuc = {}
        for i in range(0, len(uidler), 200):
            parca = b",".join(uidler[i:i + 200]).decode()
            v = self._tamam(self.c.uid("FETCH", parca, "(UID BODY.PEEK[HEADER.FIELDS (X-UNIVERSALLY-UNIQUE-IDENTIFIER)])"))
            for o in v:
                if not isinstance(o, tuple):
                    continue
                m = re.search(rb"UID (\d+)", o[0])
                k = re.search(rb"X-Universally-Unique-Identifier:\s*(\S+)", o[1], re.I)
                if m:
                    sonuc[int(m.group(1))] = (k.group(1).decode().upper() if k else "IMAP-" + m.group(1).decode())
        return sonuc

    def al(self, uid):
        v = self._tamam(self.c.uid("FETCH", str(uid), "(BODY.PEEK[])"))
        for o in v:
            if isinstance(o, tuple):
                return o[1]
        raise ImapHata("Not indirilemedi.")

    def ekle(self, kutu, ham):
        """İletiyi kutuya ekler; yeni UID (UIDPLUS) ya da None."""
        r = self.c.append('"' + kutu + '"', r"(\Seen)", imaplib.Time2Internaldate(time.time()), ham)
        self._tamam(r, "Not sunucuya yazılamadı.")
        m = re.search(rb"APPENDUID \d+ (\d+)", b" ".join(x for x in r[1] if isinstance(x, bytes)))
        return int(m.group(1)) if m else None

    def sil(self, uid):
        self._tamam(self.c.uid("STORE", str(uid), "+FLAGS.SILENT", r"(\Deleted)"))
        try:
            self.c.uid("EXPUNGE", str(uid))
        except imaplib.IMAP4.error:
            self.c.expunge()

    def uuid_bul(self, kimlik):
        r = self._tamam(self.c.uid("SEARCH", None, "HEADER", "X-Universally-Unique-Identifier", kimlik))
        l = (r[0] or b"").split()
        return int(l[-1]) if l else None


# ── Eşitleme ────────────────────────────────────────────────────
def esitle(h, sir, coz_ozet):
    """Bir hesabı eşitler. coz_ozet(html) → {baslik, onizleme, duz, resim}.
    Kural: sunucuda değişmiş ve yerelde de değişmiş not → sunucu sürümü asıl, yerel sürüm "çakışan kopya" olur."""
    hesap = h["kimlik"]
    b = Baglanti(h.get("saglayici"), sir.get("kullanici") or h.get("kullanici", ""), sir.get("parola", ""))
    sayac = {"alinan": 0, "gonderilen": 0}
    try:
        uzak_kutular = b.kutular()
        # Yerelde yeni açılan klasörler (uzak adı yok) → sunucuda oluştur
        for kimlik, k in list(depo.klasorler().items()):
            if k.get("hesap") == hesap and not k.get("uzak"):
                k2 = depo.klasorler()
                k2[kimlik]["uzak"] = b.olustur(k["ad"])
                depo.klasorleri_yaz(k2)
                uzak_kutular.append((k2[kimlik]["uzak"], k["ad"]))
        gorulen = set()
        for kutu, gorunen in uzak_kutular:
            kl = depo.klasor_bul(hesap, kutu) or depo.klasor_ekle("Notlar" if kutu == KOK_KUTU else gorunen, hesap, kutu)
            gorulen.add(kl)
            _kutu_esitle(b, kl, kutu, coz_ozet, sayac)
        # Sunucuda silinen klasörler
        for kimlik, k in list(depo.klasorler().items()):
            if k.get("hesap") == hesap and k.get("uzak") and kimlik not in gorulen:
                depo.klasor_sil_kalici(kimlik)
    finally:
        b.kapat()
    return sayac


def _kutu_esitle(b, kl, kutu, coz_ozet, sayac):
    _, gecerlilik = b.sec(kutu)
    uzak = b.basliklar()                          # uid → UUID
    uuid_uid = {v: k for k, v in uzak.items()}
    yereller = {k: m for _, k, m in depo.notlar(kl)}
    # Taşınan notların eski kopyaları
    for iz in depo.silinecekler(kl, temizle=True):
        if iz.get("uid") and iz.get("gecerlilik") == gecerlilik and iz["uid"] in uzak:
            b.sil(iz["uid"])
            uzak.pop(iz["uid"], None)
    # 1) Sunucudan gelenler
    for uid, kimlik in uzak.items():
        m = yereller.get(kimlik)
        bilinen = m and (m.get("uzak") or {}).get("uid") == uid and (m.get("uzak") or {}).get("gecerlilik") == gecerlilik
        if bilinen:
            continue
        ham = b.al(uid)
        n = ileti_coz(ham, depo.ek_dizini(kl, kimlik))
        if m and m.get("kirli") and (m.get("uzak") or {}).get("uid"):
            # Çakışma: yerel değişikliği kopya olarak sakla
            depo.cakisan_kopya(kl, kimlik, coz_ozet)
        if m and m.get("silinme") and m.get("kirli"):
            pass      # yerelde silinmiş ama sunucuda değişmiş: sunucudaki değişiklik kazanır (geri gelir)
        oz = coz_ozet(n["html"])
        depo.kaydet(kl, kimlik, n["html"], oz, kirli=False, degisme=n["degisme"],
                    ek_meta={"olusturma": n["olusturma"], "silinme": None,
                             "uzak": {"uid": uid, "gecerlilik": gecerlilik}})
        sayac["alinan"] += 1
    # 2) Sunucuda silinenler
    for kimlik, m in yereller.items():
        u = m.get("uzak") or {}
        if u.get("uid") and kimlik not in uuid_uid and u.get("gecerlilik") == gecerlilik:
            if m.get("kirli") and not m.get("silinme"):
                m["uzak"] = {}            # yerelde değişti: yeniden gönderilecek
            elif m.get("silinme"):
                m["uzak"], m["kirli"] = {}, False   # zaten Son Silinenler'de
            else:                         # başka aygıtta silindi: Son Silinenler'e
                m["uzak"], m["kirli"], m["silinme"] = {}, False, time.time()
            depo.meta_yaz(kl, kimlik, m)
    # 3) Yerel değişiklikler
    for _, kimlik, m in depo.notlar(kl):
        if not m.get("kirli"):
            continue
        u = m.get("uzak") or {}
        eski = u.get("uid") if u.get("gecerlilik") == gecerlilik else uuid_uid.get(kimlik)
        if m.get("silinme"):
            if eski:
                b.sil(eski)
            m["uzak"], m["kirli"] = {}, False
            depo.meta_yaz(kl, kimlik, m)
            continue
        ham = ileti_olustur(kimlik, m.get("baslik") or "Yeni Not", depo.icerik(kl, kimlik), b.kullanici,
                            m.get("olusturma"), m.get("degisme"))
        uid = b.ekle(kutu, ham)
        if eski:
            b.sil(eski)
        if uid is None:
            uid = b.uuid_bul(kimlik)
        m = depo.meta(kl, kimlik)
        m["uzak"], m["kirli"] = {"uid": uid, "gecerlilik": gecerlilik}, False
        depo.meta_yaz(kl, kimlik, m)
        sayac["gonderilen"] += 1
