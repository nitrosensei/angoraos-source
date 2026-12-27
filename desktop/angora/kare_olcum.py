"""Kare ölçümü (geliştirme): ~/.cache/angora-kare-olc dosyası varken kabuğun pencerelerinde art arda çizilen kareler
arasındaki süreler toplanır; 5 saniyede bir pencere başına özet günlüğe yazılır. 100 ms'den uzun aralar beklemedir.
Arayüz iş parçacığı 40 ms'den uzun yanıt vermezse o an çalışan Python satırları da yazılır ("donma")."""
import os
import sys
import threading
import time
import traceback

from PySide6.QtCore import Qt, QTimer

DOSYA = os.path.expanduser("~/.cache/angora-kare-olc")


def kur(uyg):
    if not os.path.exists(DOSYA):
        return
    veri, son = {}, {}

    def bagla():
        for p in uyg.allWindows():
            if id(p) in son or not hasattr(p, "frameSwapped"):
                continue
            son[id(p)] = 0.0

            def kare(n=id(p), ad=p.title() or p.objectName()):
                t = time.monotonic()
                f, son[n] = (t - son[n]) * 1000, t
                if f < 100:
                    veri.setdefault(ad, []).append(f)
            p.frameSwapped.connect(kare, Qt.ConnectionType.DirectConnection)

    def yaz():
        bagla()
        for ad in list(veri):
            v = sorted(veri.pop(ad))
            if len(v) > 5:
                print(f"kare {ad}: {len(v)} kare, ort {sum(v) / len(v):.1f} ms, %95 {v[int(len(v) * .95)]:.1f}, "
                      f"en uzun {v[-1]:.1f}, 25 ms üstü {sum(x > 25 for x in v)}", flush=True)
    z = QTimer(uyg)
    z.timeout.connect(yaz)
    z.start(5000)
    bagla()
    _donma_izle(uyg)


def _donma_izle(uyg):
    ana, atis = threading.get_ident(), [time.monotonic()]
    n = QTimer(uyg)
    n.setTimerType(Qt.TimerType.PreciseTimer)
    n.timeout.connect(lambda: atis.__setitem__(0, time.monotonic()))
    n.start(8)

    def izle():
        yazilan = 0.0
        while True:
            time.sleep(0.008)
            a = atis[0]
            if time.monotonic() - a > 0.04 and a != yazilan:
                yazilan = a
                k = sys._current_frames().get(ana)
                yer = [f"{os.path.basename(x.filename)}:{x.lineno} {x.name}" for x in traceback.extract_stack(k)[-4:]] if k else []
                while atis[0] == a:
                    time.sleep(0.004)
                print(f"donma {(time.monotonic() - a) * 1000:.0f} ms: " + " < ".join(reversed(yer)), flush=True)
    threading.Thread(target=izle, daemon=True).start()
