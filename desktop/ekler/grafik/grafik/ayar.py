"""Ekran kartı ayarı: biçim, sınır denetimi, hazır kipler ve fan eğrisi. Donanıma dokunmaz.

Sayılarda 0 = fabrika değeri. Her değer kartın kendi bildirdiği aralığa (kart.yetenek) kıstırılır."""

PROFILLER = {"BOOTUP_DEFAULT": "Otomatik", "3D_FULL_SCREEN": "Oyun", "POWER_SAVING": "Güç tasarrufu", "VIDEO": "Video", "VR": "Sanal gerçeklik",
             "COMPUTE": "Hesaplama"}
KIPLER = ("dengeli", "sessiz", "performans", "ozel")
EGRI = [[40, 20], [55, 35], [70, 55], [80, 75], [90, 100]]
VARSAYILAN = {"kip": "dengeli", "profil": "BOOTUP_DEFAULT", "guc": 0, "saat": 0, "bellek": 0, "volt": 0, "ofset": 0, "bellekOfset": 0,
              "fan": "oto", "egri": EGRI}
SAYILAR = ("guc", "saat", "bellek", "volt", "ofset", "bellekOfset")
RISKLI = ("saat", "bellek", "volt", "ofset", "bellekOfset")     # donma yapabilenler: önce denenir, onaylanırsa kaydedilir
ACIL = 92                                                # °C: bu sıcaklıkta eğri ne derse desin fan %100


def _sayi(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and v == v and abs(v) < 1e6


def egri_duzelt(e):
    """5 nokta; sıcaklık ve hız artan sırada, 90 °C ve üstünde en az %80."""
    if not isinstance(e, list) or len(e) != 5 or not all(isinstance(n, (list, tuple)) and len(n) == 2 and all(map(_sayi, n)) for n in e):
        return [list(n) for n in EGRI]
    s, ot, of = [], 24, 0
    for i, (t, f) in enumerate(e):
        ot = int(max(ot + 1, min(96 + i, t)))
        of = int(max(of, min(100, f), 80 if ot >= 90 else 0))
        s.append([ot, of])
    s[-1][1] = max(s[-1][1], 80)
    return s


def duzelt(a, y):
    a = a if isinstance(a, dict) else {}
    s = dict(VARSAYILAN, egri=egri_duzelt(a.get("egri")))
    if a.get("kip") in KIPLER:
        s["kip"] = a["kip"]
    if y.get("profil") and isinstance(a.get("profil"), str) and a["profil"] in PROFILLER:
        s["profil"] = a["profil"]
    for k in SAYILAR:
        if y.get(k) and _sayi(a.get(k)) and a[k]:
            s[k] = int(max(y[k][0], min(y[k][1], a[k])))
    if y.get("fan") and a.get("fan") == "egri":
        s["fan"] = "egri"
    return s


def hazir(kip, y):
    """Hazır kip → ayar. Saat ve voltaja dokunmaz."""
    a = {"kip": kip}
    g = y.get("guc")
    if kip == "sessiz":
        a.update(profil="POWER_SAVING", guc=max(g[0], round(g[2] * 0.75)) if g else 0)
    elif kip == "performans":
        a.update(profil="3D_FULL_SCREEN", guc=g[1] if g else 0)
    return duzelt(a, y)


def riskli_mi(yeni, eski):
    return any(yeni[k] and yeni[k] != eski[k] for k in RISKLI)


def fan_hizi(egri, sicaklik):
    """Eğride sıcaklığın karşılığı (%); ölçüm yoksa ya da çok sıcaksa tam hız."""
    if sicaklik is None or sicaklik >= ACIL:
        return 100
    if sicaklik <= egri[0][0]:
        return egri[0][1]
    for (t0, f0), (t1, f1) in zip(egri, egri[1:]):
        if sicaklik <= t1:
            return round(f0 + (f1 - f0) * (sicaklik - t0) / (t1 - t0))
    return egri[-1][1]
