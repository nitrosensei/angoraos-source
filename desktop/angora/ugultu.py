"""Sabit uğultu bulucu: fan, sunucu, buzdolabı, trafo… tek notada vızıldayan sesler.

WebRTC gürültü temizleyicisi sabit bir notayı konuşmanın ünlüsü sanıp bırakıyor (2026-12-22: sunucu odasında mikrofona
gelen enerjinin %78'i 322 Hz'teydi). Burada o notalar bulunur, süzgeç yalnız onları keser."""
import array
import cmath
import math

HIZ = 16000
N = 4096


def _fft(x):
    n = len(x)
    if n == 1:
        return x
    c, t = _fft(x[0::2]), _fft(x[1::2])
    k = [_DON[n][i] * t[i] for i in range(n // 2)]
    return [c[i] + k[i] for i in range(n // 2)] + [c[i] - k[i] for i in range(n // 2)]


_DON = {1 << b: [cmath.exp(-2j * math.pi * i / (1 << b)) for i in range((1 << b) // 2)] for b in range(1, 13)}
_PENCERE = [0.5 - 0.5 * math.cos(2 * math.pi * i / N) for i in range(N)]


def notalar(ornek, en_cok=8, esik=14.0):
    """s16le tek kanal 16 kHz bayt → kesilecek [(Hz, dB fazlalık)], güçlüden zayıfa. Konuşma sürekli değiştiği için
    zaman içinde hep var olan (karelerin %25'lik en sessiz değerinde bile duran) dar tepeler uğultudur."""
    a = array.array("h")
    a.frombytes(ornek[:len(ornek) // 2 * 2])
    kareler = []
    for i in range(0, len(a) - N + 1, N):
        s = _fft([a[i + j] * _PENCERE[j] for j in range(N)])
        kareler.append([abs(z) ** 2 for z in s[:N // 8]])        # 2 kHz'e kadar
    if len(kareler) < 6:
        return []
    m = [sorted(k[i] for k in kareler)[len(kareler) // 4] for i in range(N // 8)]
    toplam, alt, bulunan = sum(m) or 1.0, int(80 * N / HIZ), []
    for i in sorted(range(alt, len(m) - 2), key=lambda i: -m[i]):
        if len(bulunan) >= en_cok:
            break
        cevre = sorted(m[max(alt, i - 30):i + 31])
        fazla = 10 * math.log10((m[i] + 1e-9) / (cevre[len(cevre) // 2] + 1e-9))
        if m[i] < toplam * 0.002:
            break
        hz = i * HIZ / N
        if fazla >= esik and m[i] >= m[i - 1] and m[i] >= m[i + 1] and all(abs(hz - b[0]) > 12 for b in bulunan):
            bulunan.append((hz, fazla))
    return bulunan


def denetimler(liste, adet=8):
    """Süzgecin canlı ayarı (pw-cli Props params): boşta kalan bantlar 0 dB, yani etkisiz."""
    p = []
    for i in range(adet):
        hz, db = liste[i] if i < len(liste) else (1000.0, 0.0)
        kazanc = -min(36.0, db + 8) if i < len(liste) else 0.0
        q = max(4.0, hz / 22)                                    # ~22 Hz genişlik: fan devri biraz oynar
        p += [f'"n{i}:Freq" {hz:.1f}', f'"n{i}:Q" {q:.1f}', f'"n{i}:Gain" {kazanc:.1f}']
    return "{ params = [ " + " ".join(p) + " ] }"
