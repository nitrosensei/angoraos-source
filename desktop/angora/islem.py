"""Geri alınabilir dosya işlemleri: günlük (journal), üzerine yazmayan taşıma, geri alma. Yalnız standart kitaplık.

Bir beceri (ör. Kuzgun'un "masaüstümü topla"sı) taşımaları adım listesi olarak verir:
    uygula(dizin, ad, beceri, kok, adimlar)   adim = {"kaynak": "a.pdf", "hedef": "Belgeler/a.pdf", "kimlik": kimlik(st)}
    geri_al(dizin, kimlik)      liste(dizin)      toparla(dizin)  (açılışta: yarıda kalanları tutarlı kılar)

Güvenceler
- Hiçbir şey silinmez ve hiçbir dosyanın üzerine yazılmaz: tek değiştiren çağrı renameat2(RENAME_NOREPLACE). Bunu
  desteklemeyen dosya sisteminde taşıma yapılmaz (bağla+sil gibi yedek yol bilerek yok). Yalnız işlemin kendi
  oluşturduğu ve boş kalan klasör kaldırılır (rmdir).
- Yollar kök klasöre görelidir ve her basamak O_NOFOLLOW ile açılır: araya konan sembolik bağ dışarı çıkaramaz.
- Taşımadan hemen önce dosyanın planlanan dosya olduğu (aygıt, inode, boyut, değişiklik zamanı) doğrulanır; yeniden
  adlandırmadan sonra bir kez daha bakılır, araya başka dosya girdiyse geri konur.
- Günlük taşımadan ÖNCE diske yazılır (fsync). Yeniden adlandırma inode'u değiştirmediği için yarıda kesilen işlemde
  hangi dosyanın taşındığı günlük + inode'dan kesin olarak anlaşılır.

Günlük: <dizin>/<zaman>-<rastgele>.jsonl (0600, dizin 0700), satır satır eklenir, SAKLA_GUN sonra silinir. Aygıt numarası
yazılmaz: btrfs ve LVM'de yeniden başlatınca değişebilir; geri alırken kökün o anki aygıtı aranır.
"""
import ctypes
import errno
import json
import os
import re
import stat
import time
import uuid

DIZIN = os.path.expanduser("~/.local/share/angora/islemler")
SAKLA_GUN = 30
_AD = re.compile(r"^(\d{1,12})-[0-9a-f]{8}$")
_RENAME_NOREPLACE = 1


class IslemHatasi(Exception):
    """Kullanıcıya gösterilebilir Türkçe neden."""


# ── Küçük parçalar ──────────────────────────────────────────────
def kimlik(st):
    return [st.st_ino, st.st_size, st.st_mtime_ns]


def acik_dosyalar():
    """Başka süreçlerde açık dosyalar: {(aygıt, inode)}. Yalnız okuma izni olan (kullanıcının kendi) süreçler görülür."""
    acik, ben = set(), str(os.getpid())
    try:
        surecler = [p for p in os.listdir("/proc") if p.isdigit() and p != ben]
    except OSError:
        return acik
    for p in surecler:
        try:
            fdler = os.listdir(f"/proc/{p}/fd")
        except OSError:
            continue
        for fd in fdler:
            try:
                st = os.stat(f"/proc/{p}/fd/{fd}")
            except OSError:
                continue
            if stat.S_ISREG(st.st_mode):
                acik.add((st.st_dev, st.st_ino))
    return acik


def numarali(ad, n):
    """('rapor.pdf', 2) → 'rapor (2).pdf'; '.tar.gz' gibi çift uzantı bölünmez."""
    kok, uzanti = os.path.splitext(ad)
    if kok.lower().endswith(".tar"):
        kok, uzanti = kok[:-4], kok[-4:] + uzanti
    return f"{kok} ({n}){uzanti}"


def _bos_ad(ad, dolu):
    """Klasördeki adlarla (dolu) çakışmayan ad; bulunan ad ayrılır."""
    aday, n = ad, 2
    while aday in dolu:
        aday, n = numarali(ad, n), n + 1
    dolu.add(aday)
    return aday


def _tasi(kfd, kad, hfd, had):
    """Üzerine yazmayan yeniden adlandırma (atomik). Hedef doluysa FileExistsError."""
    try:
        f = ctypes.CDLL(None, use_errno=True).renameat2
    except (OSError, AttributeError, TypeError) as e:
        raise IslemHatasi("bu sistemde güvenli taşıma desteklenmiyor") from e
    if f(ctypes.c_int(kfd), ctypes.c_char_p(os.fsencode(kad)), ctypes.c_int(hfd), ctypes.c_char_p(os.fsencode(had)),
         ctypes.c_uint(_RENAME_NOREPLACE)) != 0:
        no = ctypes.get_errno()
        if no in (errno.EINVAL, errno.ENOSYS):
            raise IslemHatasi("bu disk güvenli taşımayı desteklemiyor")
        raise OSError(no, os.strerror(no))


def _neden(e):
    if isinstance(e, IslemHatasi):
        return str(e)
    return {errno.EACCES: "izin yok", errno.EPERM: "izin yok", errno.EROFS: "disk salt okunur",
            errno.ENOSPC: "diskte yer yok", errno.EDQUOT: "disk kotası dolu", errno.EXDEV: "başka diskte",
            errno.ENAMETOOLONG: "adı çok uzun", errno.ENOENT: "bulunamadı"}.get(getattr(e, "errno", None), "taşınamadı")


class _Kok:
    """Kök klasör ve altındaki klasörlerin, bağ izlenmeden açılmış tanıtıcıları."""

    def __init__(self, yol):
        try:
            self.fd = os.open(yol, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
        except OSError as e:
            raise IslemHatasi("klasör açılamadı: " + _neden(e)) from e
        st = os.fstat(self.fd)
        self.aygit, self.ino = st.st_dev, st.st_ino
        self._alt = {"": self.fd}

    def __enter__(self):
        return self

    def __exit__(self, *_):
        for fd in self._alt.values():
            os.close(fd)

    def dizin(self, goreli, olustur=None):
        """Göreli klasörün tanıtıcısı. olustur(goreli, st): yoksa oluşturulur ve bu geri çağrı günlüğe yazar."""
        if goreli in self._alt:
            return self._alt[goreli]
        ust, ad = os.path.split(goreli)
        ufd = self.dizin(ust, olustur)
        yeni = False
        if olustur:
            try:
                os.mkdir(ad, dir_fd=ufd)
                yeni = True
            except FileExistsError:
                pass
        try:
            fd = os.open(ad, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC, dir_fd=ufd)
        except OSError as e:
            if e.errno in (errno.ELOOP, errno.ENOTDIR):
                raise IslemHatasi(f"“{ad}” gerçek bir klasör değil") from e
            raise
        self._alt[goreli] = fd
        if yeni:
            olustur(goreli, os.fstat(fd))
        return fd

    def bak(self, goreli):
        """lstat (bağ izlenmez); yoksa None."""
        d, ad = os.path.split(goreli)
        try:
            return os.stat(ad, dir_fd=self.dizin(d), follow_symlinks=False)
        except (OSError, IslemHatasi):
            return None

    def ayni(self, goreli, k):
        st = self.bak(goreli)
        return st is not None and stat.S_ISREG(st.st_mode) and st.st_dev == self.aygit and kimlik(st) == list(k)

    def tasi(self, kaynak, hedef, k, olustur=None):
        """Doğrula, taşı, yeniden doğrula. FileExistsError: hedef dolu."""
        if not self.ayni(kaynak, k):
            raise IslemHatasi("dosya sonradan değişmiş ya da taşınmış")
        kd, ka = os.path.split(kaynak)
        hd, ha = os.path.split(hedef)
        kfd, hfd = self.dizin(kd), self.dizin(hd, olustur)
        _tasi(kfd, ka, hfd, ha)
        st = os.stat(ha, dir_fd=hfd, follow_symlinks=False)
        if (st.st_dev, st.st_ino) != (self.aygit, k[0]):      # denetimle taşıma arasında kaynak değiştirildi
            try:
                _tasi(hfd, ha, kfd, ka)
            except (OSError, IslemHatasi) as e:
                raise IslemHatasi(f"taşınırken başka bir dosyayla değiştirildi; o dosya şimdi “{hedef}”") from e
            raise IslemHatasi("taşınırken başka bir dosyayla değiştirildi")


def _guvenli(goreli):
    """Günlükten okunan yol: göreli, boş basamaksız, '..' içermez."""
    return isinstance(goreli, str) and goreli != "" and "\0" not in goreli and \
        all(p not in ("", ".", "..") for p in goreli.split("/"))


# ── Günlük ──────────────────────────────────────────────────────
class _Kilit:
    """Aynı anda tek işlem (iki asistan süreci ya da geri alma ile toparlama çakışmasın)."""

    def __init__(self, dizin):
        os.makedirs(dizin, mode=0o700, exist_ok=True)
        os.chmod(dizin, 0o700)
        self.yol = os.path.join(dizin, ".kilit")

    def __enter__(self):
        import fcntl
        self.fd = os.open(self.yol, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600)
        fcntl.flock(self.fd, fcntl.LOCK_EX)

    def __exit__(self, *_):
        os.close(self.fd)


class _Gunluk:
    def __init__(self, dizin, kim, yeni=False):
        ek = os.O_CREAT | os.O_EXCL if yeni else 0
        self.fd = os.open(os.path.join(dizin, kim + ".jsonl"),
                          os.O_RDWR | os.O_APPEND | os.O_NOFOLLOW | os.O_CLOEXEC | ek, 0o600)
        boy = os.fstat(self.fd).st_size
        if boy and os.pread(self.fd, 1, boy - 1) != b"\n":     # elektrik kesintisinde yarım kalmış son satır
            os.write(self.fd, b"\n")

    def __enter__(self):
        return self

    def __exit__(self, *_):
        os.close(self.fd)

    def yaz(self, kalici=False, **kayit):
        veri = (json.dumps(kayit) + "\n").encode("ascii")       # ascii: UTF-8 olmayan adlar da kayıpsız saklanır
        while veri:
            veri = veri[os.write(self.fd, veri):]
        if kalici:
            os.fsync(self.fd)

    def dene(self, **kayit):
        """Yazılamasa da olur (disk doldu): sonuç, niyet satırı ve inode'dan sonradan da çıkarılır (toparla)."""
        try:
            self.yaz(**kayit)
        except OSError:
            try:
                os.write(self.fd, b"\n")                      # yarım satır sonrakine yapışmasın
            except OSError:
                pass


def _oku(dizin, kim):
    """Günlüğü durum sözlüğüne çevirir; okunamıyorsa None."""
    if not _AD.match(kim or ""):
        return None
    try:
        with open(os.path.join(dizin, kim + ".jsonl"), encoding="ascii") as f:
            satirlar = f.read().split("\n")
    except (OSError, ValueError):
        return None
    d = None
    for s in satirlar:
        try:
            k = json.loads(s)
            t = k["t"]
            if t == "baslik":
                adimlar = [{"kaynak": a[0], "hedefler": [a[1]], "kimlik": a[2], "sonuc": None, "geri": False}
                           for a in k["adimlar"]]
                if not all(_guvenli(a["kaynak"]) and _guvenli(a["hedefler"][0]) for a in adimlar):
                    return None
                d = {"id": kim, "ad": k["ad"], "beceri": k["beceri"], "kok": k["kok"], "zaman": k["zaman"],
                     "adimlar": adimlar, "klasorler": {}, "bitti": False, "yarim": False, "geri": None}
            elif d is None:
                continue
            elif t == "hedef" and _guvenli(k["hedef"]):
                d["adimlar"][k["n"]]["hedefler"].append(k["hedef"])
            elif t == "sonuc":
                a = d["adimlar"][k["n"]]
                a["sonuc"] = bool(k["oldu"])
                if "hedef" in k and _guvenli(k["hedef"]):
                    a["hedefler"].append(k["hedef"])
            elif t == "klasor" and _guvenli(k["yol"]):
                d["klasorler"][k["yol"]] = k["ino"]
            elif t == "bitti":
                d["bitti"], d["yarim"] = True, bool(k.get("yarim"))
            elif t == "geri":
                d["adimlar"][k["n"]]["geri"] = True
            elif t in ("geri_basla", "geri_bitti"):
                d["geri"] = t
        except (ValueError, KeyError, IndexError, TypeError):
            continue
    return d


def _kimlikler(dizin):
    try:
        return sorted((a[:-6] for a in os.listdir(dizin) if a.endswith(".jsonl") and _AD.match(a[:-6])), reverse=True)
    except OSError:
        return []


def _ozet(d):
    tasinan = [a for a in d["adimlar"] if a["sonuc"]]
    kalan = sum(not a["geri"] for a in tasinan)
    if not kalan and tasinan:
        durum = "geri_alindi"
    elif d["geri"]:
        durum = "kismen"
    else:
        durum = "yarim" if d["yarim"] or not d["bitti"] else "uygulandi"
    return {"id": d["id"], "ad": d["ad"], "beceri": d["beceri"], "kok": d["kok"], "zaman": d["zaman"],
            "tasinan": len(tasinan), "kalan": kalan, "durum": durum}


def liste(dizin=DIZIN, en_cok=20):
    """Son işlemler, yeniden eskiye. durum: uygulandi | yarim | kismen | geri_alindi. Hiç dosya taşımamışlar görünmez."""
    sonuc = []
    for kim in _kimlikler(dizin):
        d = _oku(dizin, kim)
        if d and any(a["sonuc"] for a in d["adimlar"]):
            sonuc.append(_ozet(d))
            if len(sonuc) >= en_cok:
                break
    return sonuc


def _buda(dizin, simdi=None):
    sinir = (simdi or time.time()) - SAKLA_GUN * 86400
    for kim in _kimlikler(dizin):
        if int(kim.split("-")[0]) < sinir:
            os.unlink(os.path.join(dizin, kim + ".jsonl"))


# ── Uygulama ────────────────────────────────────────────────────
def uygula(dizin, ad, beceri, kok, adimlar, kok_ino=None, acik=None):
    """Adımları taşır. → {"id", "tasinan": [(kaynak, hedef)], "atlanan": [(kaynak, neden)]}. Kök açılamaz ya da günlük
    yazılamazsa IslemHatasi (o ana dek hiçbir şey değişmemiştir)."""
    acik = acik_dosyalar() if acik is None else acik
    tasinan, atlanan = [], []
    try:
        kilit = _Kilit(dizin)
    except OSError as e:
        raise IslemHatasi("geri alma günlüğü yazılamadı: " + _neden(e)) from e
    with kilit, _Kok(kok) as k:
        if kok_ino is not None and k.ino != kok_ino:
            raise IslemHatasi("klasör plandan sonra değişmiş")
        _buda(dizin)
        # Adlar baştan ayrılır; böylece günlüğün ilk satırı (tek fsync) bütün niyetleri kesin hedefleriyle içerir
        dolu, plan = {}, []
        for a in adimlar:
            if not (_guvenli(a["kaynak"]) and _guvenli(a["hedef"])):
                raise IslemHatasi("geçersiz yol")
            hd, ha = os.path.split(a["hedef"])
            if hd not in dolu:
                try:
                    dolu[hd] = set(os.listdir(k.dizin(hd)))
                except (OSError, IslemHatasi):
                    dolu[hd] = set()
            plan.append([a["kaynak"], os.path.join(hd, _bos_ad(ha, dolu[hd])), list(a["kimlik"])])

        kim = f"{int(time.time())}-{uuid.uuid4().hex[:8]}"
        try:
            g = _Gunluk(dizin, kim, yeni=True)
            g.yaz(kalici=True, t="baslik", surum=1, ad=ad, beceri=beceri, kok=kok, zaman=int(time.time()), adimlar=plan)
            dfd = os.open(dizin, os.O_RDONLY | os.O_DIRECTORY)
            os.fsync(dfd)
            os.close(dfd)
        except OSError as e:
            raise IslemHatasi("geri alma günlüğü yazılamadı: " + _neden(e)) from e
        klasorler = {}

        def klasor_yaz(goreli, st):
            klasorler[goreli] = st.st_ino
            g.yaz(kalici=True, t="klasor", yol=goreli, ino=st.st_ino)

        with g:
            for n, (kaynak, hedef, kml) in enumerate(plan):
                hd, ha = os.path.split(adimlar[n]["hedef"])
                try:
                    if (k.aygit, kml[0]) in acik:
                        raise IslemHatasi("başka bir uygulamada açık")
                    for _ in range(50):
                        try:
                            k.tasi(kaynak, hedef, kml, klasor_yaz)
                            break
                        except FileExistsError:                   # ad, plandan sonra doldu: yeni ad önce günlüğe
                            hedef = os.path.join(hd, _bos_ad(ha, dolu[hd]))
                            g.yaz(kalici=True, t="hedef", n=n, hedef=hedef)
                    else:
                        raise IslemHatasi("boş ad bulunamadı")
                except (OSError, IslemHatasi) as e:
                    atlanan.append((kaynak, _neden(e)))
                    g.dene(t="sonuc", n=n, oldu=False)
                    continue
                tasinan.append((kaynak, hedef))
                g.dene(t="sonuc", n=n, oldu=True, hedef=hedef)
            _bos_klasorleri_kaldir(k, klasorler)
            g.dene(kalici=True, t="bitti")
    return {"id": kim, "tasinan": tasinan, "atlanan": atlanan}


def _bos_klasorleri_kaldir(k, klasorler):
    """Yalnız bu işlemin oluşturduğu (inode'u tutan) ve boş klasörler; doluysa çekirdek reddeder."""
    n = 0
    for goreli in sorted(klasorler, key=lambda y: y.count("/"), reverse=True):
        st = k.bak(goreli)
        if st is None or not stat.S_ISDIR(st.st_mode) or st.st_ino != klasorler[goreli]:
            continue
        ust, ad = os.path.split(goreli)
        try:
            os.rmdir(ad, dir_fd=k.dizin(ust))
            n += 1
        except OSError:
            pass
    return n


def _yer_bul(k, a):
    """Taşınan dosya hangi hedefte? (son yazılan ad önce)"""
    return next((h for h in reversed(a["hedefler"]) if k.ayni(h, a["kimlik"])), None)


def toparla(dizin=DIZIN):
    """Yarıda kesilen işlemlerin günlüğünü diskteki gerçek duruma göre tamamlar; dosyalara dokunmaz.
    → toparlanan ve en az bir dosyası taşınmış işlemlerin özetleri."""
    sonuc = []
    if not _kimlikler(dizin):
        return sonuc
    with _Kilit(dizin):
        _buda(dizin)
        for kim in _kimlikler(dizin):
            d = _oku(dizin, kim)
            if not d or d["bitti"]:
                continue
            try:
                with _Kok(d["kok"]) as k, _Gunluk(dizin, kim) as g:
                    for n, a in enumerate(d["adimlar"]):
                        if a["sonuc"] is None:
                            h = _yer_bul(k, a)
                            g.yaz(t="sonuc", n=n, oldu=h is not None, **({"hedef": h} if h else {}))
                    g.yaz(kalici=True, t="bitti", yarim=True)
            except (OSError, IslemHatasi):
                continue                                     # klasör şu an yok (ör. disk takılı değil): sonra denenir
            o = _ozet(_oku(dizin, kim))
            if o["tasinan"]:
                sonuc.append(o)
    return sonuc


def geri_al(dizin, kim, acik=None):
    """→ {"id", "ad", "donen": n, "atlanan": [(eski ad, neden)], "klasor": kaldırılan boş klasör}. Kullanıcının sonradan
    dokunduğu hiçbir şey ezilmez; atlananlar yerinde kalır ve işlem yeniden geri alınabilir."""
    acik = acik_dosyalar() if acik is None else acik
    donen, atlanan = 0, []
    with _Kilit(dizin):
        d = _oku(dizin, kim)
        if d is None:
            raise IslemHatasi("bu işlemin kaydı bulunamadı")
        with _Kok(d["kok"]) as k, _Gunluk(dizin, kim) as g:
            g.yaz(kalici=True, t="geri_basla")
            for n in range(len(d["adimlar"]) - 1, -1, -1):
                a = d["adimlar"][n]
                if a["geri"] or a["sonuc"] is False:
                    continue
                kml, h = a["kimlik"], _yer_bul(k, a)
                try:
                    if h is None:
                        if k.ayni(a["kaynak"], kml):              # zaten yerinde (yarım geri alma ya da elle konmuş)
                            if a["sonuc"]:
                                donen += 1
                                g.dene(t="geri", n=n)
                            continue
                        if a["sonuc"] is None:
                            continue
                        raise IslemHatasi("sonradan değiştirilmiş" if any(k.bak(x) for x in a["hedefler"])
                                          else "yeni yerinde yok, taşınmış ya da silinmiş")
                    if (k.aygit, kml[0]) in acik:
                        raise IslemHatasi("başka bir uygulamada açık")
                    try:
                        k.tasi(h, a["kaynak"], kml)
                    except FileExistsError as e:
                        raise IslemHatasi("eski yerinde aynı adlı başka bir dosya var") from e
                except (OSError, IslemHatasi) as e:
                    atlanan.append((a["kaynak"], _neden(e)))
                    continue
                donen += 1
                g.dene(t="geri", n=n)
            klasor = _bos_klasorleri_kaldir(k, d["klasorler"])
            g.dene(kalici=True, t="geri_bitti")
    atlanan.reverse()
    return {"id": kim, "ad": d["ad"], "donen": donen, "atlanan": atlanan, "klasor": klasor}
