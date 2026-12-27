"""IMAP ve SMTP bağlantıları (yalnız standart kitaplık). Bağlantı her zaman TLS'lidir, sertifika her zaman denetlenir."""
import base64
import imaplib
import re
import select
import smtplib
import socket
import ssl
import time

imaplib._MAXLINE = max(imaplib._MAXLINE, 20_000_000)      # büyük kutularda UID SEARCH tek satır döner


class PostaHata(Exception):
    """Kullanıcıya gösterilecek düz cümle. giris=True: parola/oturum sorunu (yinelemek işe yaramaz)."""

    def __init__(self, ileti, giris=False):
        super().__init__(ileti)
        self.giris = giris


BAGLANTI_HATALARI = (OSError, EOFError, imaplib.IMAP4.abort, smtplib.SMTPServerDisconnected, smtplib.SMTPConnectError)


def hata_yazisi(e, sunucu=""):
    if isinstance(e, PostaHata):
        return str(e)
    if isinstance(e, ssl.SSLCertVerificationError):
        return "%s sunucusunun güvenlik sertifikası geçerli değil. Parolanız gönderilmedi." % (sunucu or "Posta")
    if isinstance(e, socket.gaierror):
        return "%s sunucusu bulunamadı. Adresi ve internet bağlantınızı denetleyin." % (sunucu or "Posta")
    if isinstance(e, (TimeoutError, socket.timeout)):
        return "%s sunucusu yanıt vermiyor." % (sunucu or "Posta")
    if isinstance(e, BAGLANTI_HATALARI):
        return "%s sunucusuna bağlanılamadı." % (sunucu or "Posta")
    return "Posta sunucusu isteği kabul etmedi: " + _sade_yanit(e)


def _sade_yanit(e):
    a = e.args[0] if getattr(e, "args", None) else e
    if isinstance(e, smtplib.SMTPResponseException):
        a = e.smtp_error
    if isinstance(a, bytes):
        a = a.decode("utf-8", "replace")
    return re.sub(r"\s+", " ", str(a)).strip()[:200]


def _xoauth2(kullanici, belirtec):
    return ("user=%s\x01auth=Bearer %s\x01\x01" % (kullanici, belirtec)).encode()


# ── IMAP ────────────────────────────────────────────────────────
def imap_baglan(h, sir, zaman=30):
    """h: hesap kaydı, sir: {"parola"} ya da {"belirtec"} → giriş yapılmış IMAP4."""
    s, ctx = h["imap"], ssl.create_default_context()
    if s["guvenlik"] == "ssl":
        m = imaplib.IMAP4_SSL(s["sunucu"], int(s["port"]), ssl_context=ctx, timeout=zaman)
    else:
        m = imaplib.IMAP4(s["sunucu"], int(s["port"]), timeout=zaman)
        if "STARTTLS" not in m.capabilities:
            m.shutdown()
            raise PostaHata("%s şifreli bağlantı sunmuyor. Parolanız gönderilmedi." % s["sunucu"])
        m.starttls(ctx)
    try:
        if sir.get("belirtec"):
            m.authenticate("XOAUTH2", lambda _y: _xoauth2(h["kullanici"], sir["belirtec"]) if not _y else b"")
        elif "AUTH=PLAIN" in m.capabilities:
            m.authenticate("PLAIN", lambda _y: ("\0%s\0%s" % (h["kullanici"], sir.get("parola", ""))).encode("utf-8"))
        else:
            m.login(h["kullanici"], sir.get("parola", ""))
    except imaplib.IMAP4.abort:
        raise
    except (imaplib.IMAP4.error, UnicodeEncodeError) as e:
        try:
            m.shutdown()
        except OSError:
            pass
        y = _sade_yanit(e).upper()
        if "UNAVAILABLE" in y or "TRY AGAIN" in y or "TOO MANY" in y:
            raise OSError("geçici") from e
        raise PostaHata("Kullanıcı adı ya da parola kabul edilmedi.", giris=True) from e
    m.capability()       # girişten sonra yetenekler değişebilir (MOVE, IDLE…)
    m.capabilities = tuple((m.untagged_responses.get("CAPABILITY") or [b""])[-1].decode("ascii", "replace").upper().split()) or m.capabilities
    m.untagged_responses.pop("CAPABILITY", None)
    return m


def tamam(yanit, ne="işlem"):
    if yanit[0] != "OK":
        raise PostaHata("Posta sunucusu isteği kabul etmedi (%s)." % ne)
    return yanit[1]


def q(yol):
    """Klasör yolu sunucudan geldiği (değiştirilmiş UTF-7) haliyle saklanır; yalnız tırnaklanır."""
    return '"' + yol.replace("\\", "\\\\").replace('"', '\\"') + '"'


def utf7_coz(s):
    def c(m):
        if not m.group(1):
            return "&"
        b = m.group(1).replace(",", "/")
        try:
            return base64.b64decode(b + "=" * (-len(b) % 4)).decode("utf-16-be")
        except ValueError:
            return m.group(0)
    return re.sub(r"&([^-]*)-", c, s)


def utf7(s):
    def c(m):
        return "&" + base64.b64encode(m.group(0).encode("utf-16-be")).decode().rstrip("=").replace("/", ",") + "-"
    return re.sub(r"[^\x20-\x7e]+", c, s.replace("&", "&-"))


_OZEL = {"\\sent": "gonderilen", "\\drafts": "taslak", "\\trash": "cop", "\\junk": "istenmeyen", "\\archive": "arsiv", "\\all": "tumu",
         "\\flagged": "yildizli"}
_ADLAR = {"gonderilen": {"sent", "sent items", "sent messages", "sent mail", "gönderilmiş öğeler", "gönderilenler", "gönderilmiş postalar", "gönderilen öğeler"},
          "taslak": {"drafts", "draft", "taslaklar"},
          "cop": {"trash", "deleted items", "deleted messages", "bin", "silinmiş öğeler", "çöp kutusu", "çöp", "silinen öğeler"},
          "istenmeyen": {"junk", "spam", "junk email", "junk e-mail", "bulk mail", "önemsiz e-posta", "gereksiz e-posta", "istenmeyen posta"},
          "arsiv": {"archive", "archives", "arşiv"}}
GORUNEN = {"gelen": "Gelen Kutusu", "gonderilen": "Gönderilmiş", "taslak": "Taslaklar", "cop": "Çöp Kutusu", "istenmeyen": "İstenmeyen",
           "arsiv": "Arşiv", "tumu": "Tüm Postalar"}


def klasorler_coz(satirlar):
    """LIST yanıtı → [(yol, görünen ad, tür)]. Özel klasör önce sunucunun işaretinden, yoksa adından bulunur."""
    l, turler = [], set()
    for s in satirlar:
        if s is None:
            continue
        if isinstance(s, tuple):       # ad literal geldiyse
            bas, yol = s[0], s[1].decode("utf-8", "replace")
            m = re.match(rb'\((.*?)\) (NIL|"(?:\\.|[^"])*") ', bas)
        else:
            m = re.match(rb'\((.*?)\) (NIL|"(?:\\.|[^"])*") (.*)$', s)
            yol = m.group(3).decode("utf-8", "replace") if m else ""
            if yol.startswith('"'):
                yol = re.sub(r"\\(.)", r"\1", yol[1:-1])
        if not m or not yol:
            continue
        bayrak = m.group(1).decode("ascii", "replace").lower().split()
        ayrac = m.group(2).decode().strip('"').replace("\\\\", "\\") if m.group(2) != b"NIL" else ""
        if "\\noselect" in bayrak or "\\nonexistent" in bayrak:
            continue
        tur = "gelen" if yol.upper() == "INBOX" else next((_OZEL[b] for b in bayrak if b in _OZEL), "")
        l.append([yol, ayrac, tur])
        turler.add(tur)
    for k in l:
        if not k[2]:
            ad = utf7_coz(k[0])
            if k[1] and ad.upper().startswith("INBOX" + k[1]):
                ad = ad[6:]
            for tur, adlar in _ADLAR.items():
                if tur not in turler and ad.lower().replace("i̇", "i") in adlar:
                    k[2] = tur
                    turler.add(tur)
                    break
    cikan = []
    for yol, ayrac, tur in l:
        ad = utf7_coz(yol)
        if ayrac and ad.upper().startswith("INBOX" + ayrac):
            ad = ad[6:]
        ad = re.sub(r"^\[(Gmail|Google Mail)\]/", "", ad)
        cikan.append((yol, GORUNEN.get(tur) or (ad.replace(ayrac, " / ") if ayrac else ad), "" if tur == "yildizli" else tur))
    return cikan


def yanitlar(veri):
    """imaplib FETCH yanıtı → [(üst bilgi baytları, literal ya da None)]; ileti başına tek kayıt."""
    l = []
    for p in veri or []:
        if p is None:
            continue
        ust, govde = p if isinstance(p, tuple) else (p, None)
        if re.match(rb"^\d+ \(", ust):
            l.append([ust, govde])
        elif l:
            l[-1][0] += b" " + ust
            if govde is not None and l[-1][1] is None:
                l[-1][1] = govde
    return l


def sayi(ust, ad):
    m = re.search(ad.encode() + rb" (\d+)", ust)
    return int(m.group(1)) if m else 0


def bayraklar(ust):
    m = re.search(rb"FLAGS \(([^)]*)\)", ust)
    return {b.lower() for b in m.group(1).decode("ascii", "replace").split()} if m else set()


def kume(uidler):
    """[1,2,3,7] → "1:3,7" (uzun listeler komut satırını taşırmasın)."""
    l, p = sorted(uidler), []
    for u in l:
        if p and u == p[-1][1] + 1:
            p[-1][1] = u
        else:
            p.append([u, u])
    return ",".join("%d:%d" % (a, b) if a != b else str(a) for a, b in p)


def tasi(m, uidler, hedef):
    """Seçili kutudan hedefe taşır. UIDPLUS yoksa EXPUNGE yapılmaz: başka yerde silinmeye işaretlenmiş iletiler de giderdi."""
    k = kume(uidler)
    if "MOVE" in m.capabilities:
        tamam(m.uid("MOVE", k, q(hedef)), "taşıma")
        return
    tamam(m.uid("COPY", k, q(hedef)), "taşıma")
    sil(m, uidler)


def sil(m, uidler):
    k = kume(uidler)
    tamam(m.uid("STORE", k, "+FLAGS.SILENT", "(\\Deleted)"), "silme")
    if "UIDPLUS" in m.capabilities:
        tamam(m.uid("EXPUNGE", k), "silme")


def _tamponda(m, soket):
    """select yalnız çekirdek tamponunu görür: TLS katmanında ya da okuma tamponunda bekleyen satır da var sayılır."""
    if getattr(soket, "pending", lambda: 0)():
        return True
    soket.setblocking(False)
    try:
        return bool(m.file.peek(1))
    except (BlockingIOError, ssl.SSLWantReadError):
        return False
    finally:
        soket.settimeout(30)


def bekle(m, sure=1500, dur=lambda: False):
    """IDLE: seçili kutuda değişiklik olunca True, süre dolunca False. Bağlantı koparsa istisna yükselir."""
    if "IDLE" not in m.capabilities:
        son = time.time() + 120
        while time.time() < son and not dur():
            time.sleep(1)
        return True
    etiket = m._new_tag()
    m.send(etiket + b" IDLE\r\n")
    degisti, son = False, time.time() + sure
    while True:
        s = m.readline()
        if not s:
            raise EOFError("bağlantı kapandı")
        if s.startswith(b"+"):
            break
        if s.startswith(etiket):
            raise PostaHata("Sunucu anında bildirimi kabul etmedi.")
    soket = m.socket()
    while time.time() < son and not dur():
        hazir = _tamponda(m, soket) or select.select([soket], [], [], 1)[0]
        if not hazir:
            if degisti:
                break
            continue
        s = m.readline()
        if not s:
            raise EOFError("bağlantı kapandı")
        if re.match(rb"\* (\d+ (EXISTS|EXPUNGE|FETCH)|VANISHED)", s):
            degisti = True
        elif s.startswith(b"* BYE"):
            raise EOFError("sunucu kapattı")
    m.send(b"DONE\r\n")
    while True:
        s = m.readline()
        if not s:
            raise EOFError("bağlantı kapandı")
        if s.startswith(etiket):
            return degisti
        degisti = degisti or bool(re.match(rb"\* \d+ EXISTS", s))


# ── SMTP ────────────────────────────────────────────────────────
def smtp_baglan(h, sir, zaman=60):
    """local_hostname sabit: bilgisayarın adı gönderilen iletinin başlıklarına yazılmaz."""
    s, ctx = h["smtp"], ssl.create_default_context()
    if s["guvenlik"] == "ssl":
        m = smtplib.SMTP_SSL(s["sunucu"], int(s["port"]), local_hostname="[127.0.0.1]", timeout=zaman, context=ctx)
    else:
        m = smtplib.SMTP(s["sunucu"], int(s["port"]), local_hostname="[127.0.0.1]", timeout=zaman)
        m.ehlo()
        if not m.has_extn("starttls"):
            m.close()
            raise PostaHata("%s şifreli bağlantı sunmuyor. Parolanız gönderilmedi." % s["sunucu"])
        m.starttls(context=ctx)
    m.ehlo()
    try:
        if sir.get("belirtec"):
            kod, y = m.docmd("AUTH", "XOAUTH2 " + base64.b64encode(_xoauth2(h["kullanici"], sir["belirtec"])).decode())
            if kod == 334:
                kod, y = m.docmd("")
        elif "PLAIN" in m.esmtp_features.get("auth", "").upper().split():
            kod, y = m.docmd("AUTH", "PLAIN " + base64.b64encode(("\0%s\0%s" % (h["kullanici"], sir.get("parola", ""))).encode()).decode())
        else:
            kod, y = m.login(h["kullanici"], sir.get("parola", ""))
        if kod not in (235, 503):
            raise smtplib.SMTPAuthenticationError(kod, y)
    except (smtplib.SMTPAuthenticationError, smtplib.SMTPNotSupportedError, UnicodeEncodeError) as e:
        m.close()
        raise PostaHata("Gönderme sunucusu kullanıcı adını ya da parolayı kabul etmedi.", giris=True) from e
    return m


def _idna(a):
    y, _, d = a.rpartition("@")
    try:
        return y + "@" + d.encode("idna").decode()
    except UnicodeError:
        return a


def gonder(m, kimden, alicilar, ham):
    """→ kabul edilmeyen alıcılar {adres: neden}."""
    try:
        r = m.sendmail(_idna(kimden), [_idna(a) for a in alicilar], ham)
    except smtplib.SMTPRecipientsRefused as e:
        raise PostaHata("Alıcı kabul edilmedi: " + "; ".join("%s (%s)" % (a, _sade_yanit(smtplib.SMTPResponseException(*n))) for a, n in e.recipients.items()))
    except smtplib.SMTPResponseException as e:
        raise PostaHata("Sunucu iletiyi reddetti: " + _sade_yanit(e))
    return {a: _sade_yanit(smtplib.SMTPResponseException(*n)) for a, n in r.items()}
