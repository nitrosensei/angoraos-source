"""Uygulama kapalıyken yeni posta bildirimi: angora-posta-bekci.service (kullanıcı hizmeti). Qt kullanmaz, ileti indirmez;
Gelen Kutusu'nu salt okunur açar, yeni iletinin yalnız gönderen ve konu başlığını okur."""
import email
import email.policy
import os
import subprocess
import sys
import threading
import time

from . import depo, ileti, kimlik, sunucu


def bildir(h, uid, kimden, konu):
    """Tıklanınca iletiyi açar. notify-send -A yanıt gelene kadar bekler: her bildirim kendi iş parçacığında."""
    def is_():
        r = subprocess.run(["notify-send", "-a", "Posta", "-i", "angora-posta", "-h", "string:desktop-entry:angora-posta", "-A", "default=Aç", "--",
                            kimden or "Yeni e-posta", konu or "(konu yok)"], capture_output=True, text=True)
        if r.returncode == 0 and r.stdout.strip() == "default":
            # Ayrı bir kapsamda: bu servisin içinde açılırsa servis yeniden başlayınca Posta da kapanır
            # (run: kapanınca süreç toplanır, artık süreç kalmaz)
            subprocess.run(["systemd-run", "--user", "--scope", "--quiet", "--collect", "angora-posta", "--ileti", h["kimlik"], str(uid)],
                           start_new_session=True)
    threading.Thread(target=is_, daemon=True).start()


def hesap_ayni(h):
    return any(x == h for x in depo.hesaplar())


def izle(h):
    son, bekleme = None, 10          # son: görülen en büyük UID; ilk bağlantıda var olanlar bildirilmez
    dur = [False]

    def denetle():
        while not dur[0]:
            time.sleep(10)
            dur[0] = dur[0] or not hesap_ayni(h)
    threading.Thread(target=denetle, daemon=True).start()
    while not dur[0]:
        m = None
        try:
            m = sunucu.imap_baglan(h, kimlik.oku(h, sor=False))
            sunucu.tamam(m.select("INBOX", readonly=True))
            uv = m.response("UIDVALIDITY")[1]
            while not dur[0]:
                r = sunucu.tamam(m.uid("SEARCH", "UNDELETED", "UID", "%d:*" % ((son[1] + 1) if son and son[0] == uv else 1)))
                uidler = sorted(int(x) for x in b" ".join(x for x in r if x).split())
                if son and son[0] == uv:
                    yeni = [u for u in uidler if u > son[1]]
                    if yeni:
                        haberler(m, h, yeni)
                son = (uv, max(uidler + ([son[1]] if son and son[0] == uv else [0])))
                bekleme = 10
                sunucu.bekle(m, dur=lambda: dur[0])
        except sunucu.PostaHata as e:
            bekleme = 300 if e.giris else 30        # anahtarlık henüz açılmadıysa kısa aralıkla yeniden
        except Exception:  # noqa: BLE001 — ağ yok, uyku sonrası kopma…
            bekleme = min(300, bekleme * 2)
        finally:
            if m:
                try:
                    m.shutdown()
                except Exception:  # noqa: BLE001
                    pass
        son_ = time.time() + bekleme
        while not dur[0] and time.time() < son_:
            time.sleep(1)


def uygulama_onde():
    try:
        with open(depo.onde_dosyasi(), encoding="ascii") as f:
            pid = int(f.read())
        with open("/proc/%d/cmdline" % pid, "rb") as f:       # kapanmış (artık) süreçte boştur; numarayı başka uygulama almış olabilir
            return b"posta" in f.read().split(b"\0")
    except (OSError, ValueError):
        return False


def haberler(m, h, uidler):
    if depo.ayar_oku().get("bildirim", True) is False or uygulama_onde():
        return
    r = sunucu.yanitlar(sunucu.tamam(m.uid("FETCH", sunucu.kume(uidler[-20:]), "(UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)])")))
    l = []
    for ust, g in r:
        if "\\seen" in sunucu.bayraklar(ust):
            continue
        msj = email.message_from_bytes(g or b"", policy=email.policy.compat32)
        k = (ileti.adresler(msj.get("From")) or [("", "")])[0]
        l.append((sunucu.sayi(ust, "UID"), k[0] or k[1], ileti.baslik(msj.get("Subject"))))
    if not l:
        return
    if len(l) > 3:
        bildir(h, l[-1][0], "%d yeni e-posta" % len(l), h["eposta"])
    else:
        for x in l:
            bildir(h, *x)


def main():
    calisan = {}
    while True:
        if not os.path.exists(__file__):
            return 0        # Posta kaldırıldı
        hesaplar = depo.hesaplar()
        if not hesaplar and not calisan:
            return 0        # hesap yok: hizmet boşuna beklemez; uygulama hesap eklenince yeniden başlatır
        for h in hesaplar:
            t = calisan.get(h["kimlik"])
            if t is None or not t.is_alive():
                calisan[h["kimlik"]] = threading.Thread(target=izle, args=(h,), daemon=True)
                calisan[h["kimlik"]].start()
        for k in [k for k in calisan if k not in {h["kimlik"] for h in hesaplar}]:
            if not calisan[k].is_alive():
                del calisan[k]
        time.sleep(15)


if __name__ == "__main__":
    os.umask(0o077)
    sys.exit(main())
