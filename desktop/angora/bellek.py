"""Kabuğun açılışta kullanıp bıraktığı belleği sisteme geri verir (glibc malloc_trim). Qt'ye bağımlı değildir.

Açılışta QML derlenir, simgeler ve görseller çözülür; bunların belleği serbest kalsa da glibc'nin havuzlarında durur.
İşlem ayrı iş parçacığında yapılır: ctypes çağrı boyunca Python kilidini bırakır, arayüz beklemez."""
import ctypes
import threading

ANLAR = (20, 90)          # kabuk açıldıktan kaç saniye sonra
SIK = 30 * 60             # sonra yarım saatte bir


def geri_ver():
    """Başardıysa True. glibc yoksa (musl, Windows ön izlemesi) sessizce geçer."""
    try:
        return bool(ctypes.CDLL(None).malloc_trim(ctypes.c_size_t(0)))
    except (AttributeError, OSError, TypeError):
        return False


def _dongu(dur, anlar, sik):
    gecen = 0
    for an in anlar:
        if dur.wait(an - gecen):
            return
        gecen = an
        geri_ver()
    while not dur.wait(sik):
        geri_ver()


def kur(anlar=ANLAR, sik=SIK):
    """Arka planda başlatır; dönen olay set() edilince biter."""
    dur = threading.Event()
    threading.Thread(target=_dongu, args=(dur, anlar, sik), name="angora-bellek", daemon=True).start()
    return dur
