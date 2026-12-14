"""AngoraOS Memoji 3B üreteci — iOS Memoji tarzı, tamamen prosedürel (dış model yok).

Kullanım (Blender 4.3, başsız):
    blender -b --python uret.py -- <çıktı_dizini>
Çıktı:
    memoji3b.glb   bütün parçalar ayrı nesne, ARKit adlı şekil anahtarları (morph target)
    veri.js        QML'nin okuduğu parça listesi, göz konumları ve anahtar sıraları
Sonra derle.sh: balsam ile .mesh dosyalarına çevirir (Qt Quick 3D).

Koordinatlar: glTF gibi X sağ (karakterin solu), Y yukarı, Z öne (bakana doğru). Kafa yarıçapı ~1.
ARKit'te "Left" karakterin solu = +X.
Göz kırpma, göz bakışı (eyeLook*) ve kapak hareketleri döndürmeyle yapılır (QML); kafa ağında yalnızca
gözün çevresindeki deri için hafif anahtarlar vardır.
"""
import json
import math
import os
import sys

import bpy
import bmesh
import numpy as np

CIKTI = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "/root/memoji3b/cikti"
os.makedirs(CIKTI, exist_ok=True)
pi = math.pi

# ════════════════════════ Anahtar listeleri ════════════════════════
ARKIT_GOZ = ["eyeBlinkLeft", "eyeBlinkRight", "eyeSquintLeft", "eyeSquintRight", "eyeWideLeft", "eyeWideRight"]
ARKIT_KAS = ["browDownLeft", "browDownRight", "browInnerUp", "browOuterUpLeft", "browOuterUpRight"]
ARKIT_CENE = ["jawOpen", "jawForward", "jawLeft", "jawRight"]
ARKIT_AGIZ = ["mouthClose", "mouthFunnel", "mouthPucker", "mouthLeft", "mouthRight",
              "mouthSmileLeft", "mouthSmileRight", "mouthFrownLeft", "mouthFrownRight",
              "mouthDimpleLeft", "mouthDimpleRight", "mouthStretchLeft", "mouthStretchRight",
              "mouthRollLower", "mouthRollUpper", "mouthShrugLower", "mouthShrugUpper",
              "mouthPressLeft", "mouthPressRight", "mouthLowerDownLeft", "mouthLowerDownRight",
              "mouthUpperUpLeft", "mouthUpperUpRight"]
ARKIT_DIGER = ["cheekPuff", "cheekSquintLeft", "cheekSquintRight", "noseSneerLeft", "noseSneerRight", "tongueOut"]
# Kişiselleştirme (yüz şekli) anahtarları
SEKIL = ["yuzGenis", "yuzDar", "ceneSivri", "ceneGenis", "yanakDolgun",
         "burunKucuk", "burunBuyuk", "burunGenis", "burunKalkik", "burunUzun",
         "dudakDolgun", "dudakInce", "agizGenis", "agizKucuk"]
KAFA_ANAHTAR = ARKIT_GOZ + ARKIT_KAS + ARKIT_CENE + ARKIT_AGIZ + ARKIT_DIGER + SEKIL
KAS_ANAHTAR = ARKIT_KAS + ["eyeSquintLeft", "eyeSquintRight", "eyeWideLeft", "eyeWideRight", "noseSneerLeft", "noseSneerRight"]
CENE_ANAHTAR = ARKIT_CENE + ["tongueOut"]


# ════════════════════════ Yardımcılar ════════════════════════
def nrm(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def sd_elips(P, c, r):
    q = (P - np.asarray(c)) / np.asarray(r)
    k0 = np.linalg.norm(q, axis=1)
    k1 = np.linalg.norm(q / np.asarray(r), axis=1)
    return k0 * (k0 - 1.0) / np.maximum(k1, 1e-9)


def sd_kure(P, c, r):
    return np.linalg.norm(P - np.asarray(c), axis=1) - r


def sd_kapsul(P, a, b, r):
    a = np.asarray(a, float); b = np.asarray(b, float)
    pa = P - a; ba = b - a
    h = np.clip((pa @ ba) / (ba @ ba), 0, 1)
    return np.linalg.norm(pa - ba * h[:, None], axis=1) - r


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b * (1 - h) + a * h - k * h * (1 - h)


def smax(a, b, k):
    return -smin(-a, -b, k)


def isin(D, sdf, r0=3.2, rmin=0.03, k=0.6):
    """Merkezden D yönünde en dıştaki yüzey kesişimi (yoksa nan)."""
    n = len(D)
    r = np.full(n, r0)
    bitti = np.zeros(n, bool)
    vurdu = np.zeros(n, bool)
    for _ in range(1500):
        a = np.where(~bitti)[0]
        if len(a) == 0:
            break
        d = sdf(D[a] * r[a, None])
        hit = d < 2e-4
        vurdu[a[hit]] = True
        bitti[a[hit]] = True
        kal = a[~hit]
        r[kal] -= np.maximum(d[~hit] * k, 3e-4)
        az = kal[r[kal] < rmin]
        bitti[az] = True
    r[~vurdu] = np.nan
    return r


def egim(sdf, P, h=1e-3):
    g = np.zeros_like(P)
    for i in range(3):
        e = np.zeros(3); e[i] = h
        g[:, i] = sdf(P + e) - sdf(P - e)
    return nrm(g)


def rot_x(P, a):
    c, s = np.cos(a), np.sin(a)
    y = P[:, 1] * c - P[:, 2] * s
    z = P[:, 1] * s + P[:, 2] * c
    return np.stack([P[:, 0], y, z], 1)


def mat_rot(yaw=0.0, pitch=0.0, roll=0.0):
    cy, sy = math.cos(yaw), math.sin(yaw)
    cp, sp = math.cos(pitch), math.sin(pitch)
    cr, sr = math.cos(roll), math.sin(roll)
    Ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    Rx = np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]])
    Rz = np.array([[cr, -sr, 0], [sr, cr, 0], [0, 0, 1]])
    return Ry @ Rx @ Rz


def q2b(P):
    P = np.asarray(P, float)
    return np.stack([P[..., 0], -P[..., 2], P[..., 1]], -1)


def izgara_yuz(nr, na, kapali=True, ters=False):
    """nr×na ızgara (halka×açı) dörtgenleri."""
    F = []
    for i in range(nr - 1):
        for j in range(na if kapali else na - 1):
            j2 = (j + 1) % na
            a, b, c, d = i * na + j, i * na + j2, (i + 1) * na + j2, (i + 1) * na + j
            F.append((a, d, c, b) if ters else (a, b, c, d))
    return F


def yonlendir(V, F, merkez):
    """Yıldız biçimli yüzeylerde yüz yönünü merkezden dışa çevir."""
    out = []
    for f in F:
        p = V[list(f)]
        n = np.cross(p[1] - p[0], p[2] - p[0])
        if len(f) == 4:
            n = n + np.cross(p[2] - p[0], p[3] - p[0])
        if np.dot(n, p.mean(0) - merkez) < 0:
            f = tuple(reversed(f))
        out.append(tuple(f))
    return out


TUM = {}          # ad → nesne
EK = {}           # ad → {"u": (N,2) doku koordinatı, "b": (N,) boyun ağırlığı}  (köşe sırası nesne'yle aynı)


def nesne(ad, V, F, renk=None, konum=(0, 0, 0), duzelt=False, ters=False):
    V = np.asarray(V, float)
    konum = np.asarray(konum, float)
    me = bpy.data.meshes.new(ad)
    me.from_pydata(q2b(V - konum).tolist(), [], [tuple(int(i) for i in f) for f in F])
    me.update()
    if duzelt or ters:
        bm = bmesh.new(); bm.from_mesh(me)
        if duzelt:
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if ters:
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
        bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(ad, me)
    ob.location = tuple(q2b(konum))
    bpy.context.scene.collection.objects.link(ob)
    me.shade_smooth()
    if renk is None:
        renk = np.ones((len(V), 4))
    renk = np.asarray(renk, float)
    if renk.shape[1] == 3:
        renk = np.concatenate([renk, np.ones((len(renk), 1))], 1)
    ca = me.color_attributes.new("Renk", 'FLOAT_COLOR', 'POINT')
    ca.data.foreach_set("color", np.clip(renk, 0, 4).astype(np.float32).ravel())
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = me.color_attributes.active_color_index
    TUM[ad] = ob
    return ob


def anahtarlar(ob, adlar, deltalar):
    ob.shape_key_add(name="Basis", from_mix=False)
    n = len(ob.data.vertices)
    taban = np.zeros(n * 3, np.float32)
    ob.data.vertices.foreach_get("co", taban)
    taban = taban.reshape(-1, 3)
    for ad in adlar:
        k = ob.shape_key_add(name=ad, from_mix=False)
        d = deltalar.get(ad)
        co = taban + (q2b(d) if d is not None else 0)
        k.data.foreach_set("co", co.astype(np.float32).ravel())


# ════════════════════════ Kafa biçimi (SDF) ════════════════════════
def kafa_ham(P):
    """Stilize insan kafası (Samsung AR Emoji / Memoji arası): yumurta biçimli oval yüz, yüksek alın,
    şakak çukuru, elmacık kemikleri, çene kemiği köşeleri ve belirgin çene ucu, ağız çevresi hacmi,
    kaş kemeri. Hepsi tek SDF'de yumuşak birleşim → tek parça sürekli yüzey."""
    d = sd_elips(P, (0, 0.27, -0.14), (0.90, 0.95, 0.97))          # kafatası (yüksek alın)
    d = smin(d, sd_elips(P, (0, -0.08, 0.06), (0.80, 0.80, 0.84)), 0.26)   # yüz kütlesi
    d = smin(d, sd_elips(P, (0, -0.46, 0.14), (0.56, 0.42, 0.62)), 0.22)   # alt yüz
    for s_ in (-1, 1):
        d = smin(d, sd_elips(P, (s_ * 0.42, -0.50, 0.00), (0.22, 0.22, 0.36)), 0.24)    # çene kemiği köşesi
        d = smin(d, sd_elips(P, (s_ * 0.43, -0.10, 0.44), (0.25, 0.15, 0.26)), 0.22)    # elmacık kemiği
        d = smin(d, sd_elips(P, (s_ * 0.37, -0.33, 0.44), (0.27, 0.24, 0.29)), 0.24)    # yanak
        d = smin(d, sd_elips(P, (s_ * 0.31, 0.25, 0.58), (0.27, 0.085, 0.2)), 0.13)     # kaş kemeri
        d = smax(d, -sd_elips(P, (s_ * 0.96, 0.14, 0.32), (0.16, 0.28, 0.30)), 0.18)    # şakak çukuru
    d = smin(d, sd_elips(P, (0, -0.50, 0.62), (0.28, 0.22, 0.24)), 0.16)   # ağız çevresi
    d = smin(d, sd_elips(P, (0, -0.80, 0.40), (0.23, 0.16, 0.22)), 0.13)   # çene ucu
    d = smax(d, -sd_elips(P, (0, -0.665, 0.80), (0.13, 0.02, 0.035)), 0.025)  # dudak altı oluğu
    return d


def on_yuzey_z(x, y, sdf):
    P = np.array([[x, y, 2.5]], float)
    z = 2.5
    for _ in range(400):
        d = sdf(np.array([[x, y, z]]))[0]
        if d < 1e-4:
            break
        z -= max(d * 0.7, 2e-4)
    return z


# Burun
_bz = on_yuzey_z(0, -0.25, kafa_ham)
BURUN_UC = np.array([0, -0.245, _bz + 0.065])
_kz = on_yuzey_z(0, 0.03, kafa_ham)


def burun_sdf(P):
    d = sd_elips(P, BURUN_UC, (0.085, 0.074, 0.075))
    for s in (-1, 1):
        x = s * 0.078
        d = smin(d, sd_elips(P, (x, -0.272, on_yuzey_z.cache[s] + 0.012), (0.052, 0.042, 0.05)), 0.028)
    d = smin(d, sd_kapsul(P, (0, 0.05, _kz - 0.035), BURUN_UC + np.array([0, 0.035, -0.035]), 0.034), 0.06)
    # burun delikleri: ucun altında iki hafif çukur
    for s in (-1, 1):
        d = smax(d, -sd_elips(P, (s * 0.042, -0.305, BURUN_UC[2] - 0.045), (0.024, 0.012, 0.03)), 0.01)
    return d


on_yuzey_z.cache = {s: on_yuzey_z(s * 0.078, -0.272, kafa_ham) for s in (-1, 1)}


def kafa_sdf(P):
    return smin(kafa_ham(P), burun_sdf(P), 0.055)


# ════════════════════════ Göz geometrisi ════════════════════════
RE = 0.196                  # göz küresi (iri Memoji gözü)
RL = RE * 1.075            # üst kapak kabuğu (hacimli kapak)
GOZ_X, GOZ_Y = 0.322, 0.01
_gz = on_yuzey_z(GOZ_X, GOZ_Y, kafa_sdf)
GOZ_Z = _gz - 0.50 * RE
GOZLER = {+1: np.array([GOZ_X, GOZ_Y, GOZ_Z]), -1: np.array([-GOZ_X, GOZ_Y, GOZ_Z])}


def goz_cukuru(P):
    """Göz çevresindeki deriyi kapak kabuğunun içine çek; kapakların altındaki deri göz küresinin içine girer."""
    P = P.copy()
    for s, E in GOZLER.items():
        v = P - E
        d = np.linalg.norm(v, axis=1)
        u = nrm(v + 1e-12)
        ic = d < RL * 1.0
        yeni = d.copy()
        yeni[ic] = np.minimum(d[ic], RE * 0.94)
        kenar = (d >= RL) & (d < RL * 1.4)
        t = (d[kenar] - RL) / (RL * 0.4)
        yeni[kenar] = RL * 1.003 + (d[kenar] - RL * 1.003) * t ** 1.35
        P = E + u * yeni[:, None]
    return P


def goz_agirlik(P):
    w = np.zeros(len(P))
    for E in GOZLER.values():
        d = np.linalg.norm(P - E, axis=1)
        w = np.maximum(w, smoothstep(RL * 1.6, RL * 1.05, d))
    return w


# ════════════════════════ Kafa ağı (ağız merkezli kutup) ════════════════════════
AGIZ_EKSEN = nrm(np.array([0, -0.545, 0.84]))
EX = np.array([1.0, 0, 0])
EY = nrm(np.cross(AGIZ_EKSEN, EX))
_rm = isin(AGIZ_EKSEN[None], kafa_sdf)[0]
M = AGIZ_EKSEN * _rm                        # ağız merkezi (yarık)
A0, B0 = 0.145, 0.0045                      # yarık yarı genişlik / yükseklik (açısal)
W_AGIZ = A0 * _rm


def kafa_agi(NA=92, NR=74):
    t = np.linspace(0, 1, NR + 1)[:-1]
    e = t ** 1.75
    A = A0 + (pi - A0) * e
    B = B0 + (pi - B0) * e
    yarim = NA // 2
    j = np.arange(yarim + 1)
    a_uni = pi * j / yarim
    a_x = np.arccos(1 - 2 * j / yarim)
    rows = []
    for i in range(NR):
        w = smoothstep(0.0, 0.25, A[i] - A0)
        ust = (0.55 * a_x + 0.45 * a_uni) * (1 - w) + a_uni * w
        alfa = np.concatenate([ust, -ust[1:-1][::-1]])          # 0..π, sonra -π..0 arası (alt)
        alfa = np.mod(alfa, 2 * pi)
        rows.append(alfa)
    alfa = np.array(rows)                           # (NR, NA)
    U = A[:, None] * np.cos(alfa)
    Vv = B[:, None] * np.sin(alfa)
    th = np.sqrt(U ** 2 + Vv ** 2)
    ps = np.arctan2(Vv, U)
    D = (np.cos(th)[..., None] * AGIZ_EKSEN + np.sin(th)[..., None] *
         (np.cos(ps)[..., None] * EX + np.sin(ps)[..., None] * EY))
    D = D.reshape(-1, 3)
    r = isin(D, kafa_sdf)
    P = D * r[:, None]
    # Dudak: parametre uzayında maske + kabartma
    s = (B[:, None] - B0) * np.ones_like(alfa)      # yarıktan dikey uzaklık (açısal)
    sn = np.sin(alfa)
    U2 = U / np.maximum(A[:, None], 1e-6)
    kal = np.where(sn > 0, 0.042, 0.06) * np.abs(sn) ** 0.33 + 0.004
    # yay (cupid's bow): üst dudakta iki tepe, ortada çentik
    kal = kal + (sn > 0) * (0.016 * np.exp(-((np.abs(U2) - 0.24) / 0.12) ** 2) - 0.013 * np.exp(-(U2 / 0.075) ** 2))
    dudak = smoothstep(kal + 0.012, kal - 0.006, s)
    tep = np.clip(s / kal, 0, 1)
    kabar = (0.026 * np.sin(pi * np.clip(tep * 0.85 + 0.12, 0, 1)) ** 0.75 + 0.005) * dudak
    kabar *= np.where(sn < 0, 1.15, 0.8) * (1 + np.where(sn < 0, 0.4, 0.2) * np.exp(-(U2 / 0.45) ** 2))        # ortası dolgun
    kabar -= 0.005 * np.exp(-(U2 / 0.08) ** 2) * (sn > 0) * dudak
    kabar -= 0.010 * np.exp(-((np.abs(U) - A0 * 1.15) / 0.035) ** 2) * np.exp(-(Vv / 0.06) ** 2)   # köşe çukuru
    # filtrum: üst dudaktan buruna iki hafif sırt arasında oluk
    ust_b = (sn > 0) * smoothstep(kal, kal + 0.02, s) * smoothstep(0.17, 0.08, s)
    kabar += ust_b * (0.006 * np.exp(-((np.abs(U2 * A[:, None]) - 0.035) / 0.014) ** 2) - 0.004 * np.exp(-((U2 * A[:, None]) / 0.015) ** 2))
    Pn = egim(kafa_sdf, P)
    P = P + Pn * kabar.reshape(-1, 1)
    P = goz_cukuru(P)
    # üst göz kapağı kıvrımı: kapağın üstünde ince bir oluk
    for E in GOZLER.values():
        v = P - E
        d = np.linalg.norm(v, axis=1)
        band = np.exp(-((d - RL * 1.34) / 0.02) ** 2) * smoothstep(0.03, 0.10, v[:, 1]) * smoothstep(0.0, 0.08, v[:, 2])
        P = P - (v / np.maximum(d, 1e-9)[:, None]) * (0.011 * band)[:, None]
    # İç dudak halkaları (ağız içine kıvrılır)
    P0 = P[:NA]
    sgn = np.sign(np.sin(alfa[0])) * np.abs(np.sin(alfa[0])) ** 0.5
    ic = []
    for k in (1, 2, 3):
        ic.append(P0 - AGIZ_EKSEN * 0.022 * k + EY * (sgn * 0.014 * k)[:, None] - EX * (P0[:, 0] * 0.06 * k)[:, None])
    kutup = AGIZ_EKSEN * -1
    rk = isin(kutup[None], kafa_sdf)[0]
    Vt = np.concatenate([P, np.concatenate(ic), (kutup * rk)[None]])
    F = []
    for i in range(NR - 1):
        for jj in range(NA):
            j2 = (jj + 1) % NA
            F.append((i * NA + jj, (i + 1) * NA + jj, (i + 1) * NA + j2, i * NA + j2))
    son = (NR - 1) * NA
    pk = len(Vt) - 1
    for jj in range(NA):
        F.append((son + jj, pk, son + (jj + 1) % NA))
    # iç halkalar: halka0 → ic1 → ic2 → ic3
    taban = NR * NA
    onceki = np.arange(NA)
    for k in range(3):
        simdi = taban + k * NA + np.arange(NA)
        for jj in range(NA):
            j2 = (jj + 1) % NA
            F.append((onceki[jj], onceki[j2], simdi[j2], simdi[jj]))
        onceki = simdi
    # parametreler
    n_dis = NR * NA
    lw = np.zeros(len(Vt))
    dlk = np.zeros(len(Vt))
    Vflat, Uflat = Vv.reshape(-1), U.reshape(-1)
    delta = 0.0035 + 0.55 * np.maximum(0, np.abs(Uflat) - A0) + 0.10 * np.repeat(A - A0, NA)
    lw[:n_dis] = smoothstep(delta, -delta, Vflat)
    dlk[:n_dis] = dudak.reshape(-1)
    ic_lw = smoothstep(0.1, -0.1, np.sin(alfa[0]))
    for k in range(3):
        lw[n_dis + k * NA: n_dis + (k + 1) * NA] = ic_lw
        dlk[n_dis + k * NA: n_dis + (k + 1) * NA] = 1.0
    lw[-1] = 0
    bilgi = dict(NA=NA, NR=NR, s=np.concatenate([s.reshape(-1), np.zeros(3 * NA + 1)]),
                 kal=np.concatenate([kal.reshape(-1), np.ones(3 * NA + 1)]), n_dis=n_dis)
    return Vt, F, lw, dlk, bilgi


# ════════════════════════ İfade alanları (şekil anahtarları) ════════════════════════
def g2(P, c, s):
    q = (P - np.asarray(c)) / np.asarray(s)
    return np.exp(-np.sum(q * q, axis=1))


def on(P, a=-0.2, b=0.35):
    return smoothstep(a, b, P[:, 2])


def uzamsal_lw(P):
    dx = np.maximum(0, np.abs(P[:, 0]) - W_AGIZ)
    delta = 0.004 + 0.6 * dx + 0.25 * np.maximum(0, M[2] - 0.08 - P[:, 2])
    return smoothstep(delta, -delta, P[:, 1] - M[1])


def alanlar(P, lw, dudak=None, tur="kafa"):
    """Her anahtar için yer değiştirme (N,3). Aynı alanlar kaş, sakal, dişler, dil ve ağız içine de uygulanır."""
    D = {}
    n = len(P)
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    gk = 1.0 - goz_agirlik(P)                # göz kapağı bölgesine dokunma
    if dudak is None:
        dudak = g2(P, (0, M[1], M[2]), (0.25, 0.075, 0.2)) * on(P, 0.5, 0.8)
    L = g2(P, (0, M[1], M[2]), (0.26, 0.12, 0.3)) * on(P, 0.3, 0.75)     # dudak çevresi
    agiz = g2(P, (0, M[1] - 0.03, M[2]), (0.36, 0.24, 0.5)) * on(P, 0.0, 0.5)

    def v3(dx=0, dy=0, dz=0, w=1.0):
        out = np.zeros((n, 3))
        out[:, 0] = dx; out[:, 1] = dy; out[:, 2] = dz
        return out * np.asarray(w)[..., None] if np.ndim(w) else out * w

    # ── Çene ──
    J = np.array([0, -0.12, -0.12])
    jm = lw * smoothstep(-0.55, 0.05, z) * smoothstep(0.35, -0.15, y)
    acik = 0.30
    ang = acik * jm
    c, s = np.cos(ang), np.sin(ang)
    q = P - J
    yy = q[:, 1] * c - q[:, 2] * s
    zz = q[:, 1] * s + q[:, 2] * c
    D["jawOpen"] = np.stack([np.zeros(n), yy - q[:, 1], zz - q[:, 2]], 1)
    D["jawLeft"] = v3(0.07, 0, 0, jm)
    D["jawRight"] = v3(-0.07, 0, 0, jm)
    D["jawForward"] = v3(0, -0.005, 0.06, jm)
    if tur == "cene":
        return D
    # ── Ağız ──
    alt = lw * dudak
    ust = (1 - lw) * dudak
    D["mouthClose"] = v3(0, 0.105, 0.035, alt * 0.9) + v3(0, -0.02, 0, ust)
    kx = -0.38 * x
    D["mouthFunnel"] = np.stack([kx * L, (0.035 * ust - 0.05 * alt) * 1.0, 0.045 * L], 1)
    D["mouthPucker"] = np.stack([-0.5 * x * L, -(y - M[1]) * 0.25 * L * dudak, 0.07 * L], 1)
    D["mouthLeft"] = v3(0.075, 0, -0.01, agiz)
    D["mouthRight"] = v3(-0.075, 0, -0.01, agiz)
    for ad, s in (("Left", 1), ("Right", -1)):
        kose = g2(P, (s * W_AGIZ, M[1] + 0.015, M[2] - 0.05), (0.17, 0.14, 0.3)) * on(P, 0.1, 0.6) * smoothstep(-0.06, 0.10, s * x)
        yanak = g2(P, (s * 0.37, -0.28, 0.6), (0.17, 0.14, 0.3)) * on(P, 0.2, 0.6)
        D["mouthSmile" + ad] = v3(s * 0.045, 0.085, -0.03, kose) + v3(s * 0.012, 0.035, 0.04, yanak * gk)
        D["mouthFrown" + ad] = v3(-s * 0.005, -0.07, -0.005, kose)
        D["mouthDimple" + ad] = v3(s * 0.025, 0.006, -0.045, kose)
        D["mouthStretch" + ad] = v3(s * 0.06, -0.03, -0.025, kose)
        taraf = smoothstep(-0.03, 0.12, s * x)
        D["mouthPress" + ad] = np.stack([np.zeros(n), -(y - M[1]) * 0.45 * dudak * taraf, -0.012 * dudak * taraf], 1)
        yanalt = g2(P, (s * 0.075, M[1] - 0.05, M[2]), (0.13, 0.08, 0.3)) * lw * on(P, 0.3, 0.7)
        yanust = g2(P, (s * 0.075, M[1] + 0.05, M[2]), (0.13, 0.08, 0.3)) * (1 - lw) * on(P, 0.3, 0.7)
        D["mouthLowerDown" + ad] = v3(0, -0.07, 0.008, yanalt)
        D["mouthUpperUp" + ad] = v3(0, 0.055, 0.01, yanust)
        D["cheekSquint" + ad] = v3(0, 0.035, 0.012, g2(P, (s * 0.36, -0.20, 0.7), (0.16, 0.085, 0.4)) * on(P, 0.3, 0.6))
        D["noseSneer" + ad] = v3(s * 0.006, 0.032, -0.006, g2(P, (s * 0.085, -0.20, BURUN_UC[2] - 0.05), (0.075, 0.075, 0.2))) + \
            v3(0, 0.02, 0, yanust * 0.6)
        kas = g2(P, (s * 0.30, 0.31, 0.75), (0.21, 0.10, 0.4)) * on(P, 0.2, 0.6) * gk
        D["browDown" + ad] = v3(-s * 0.018, -0.052, 0.012, kas)
        D["browOuterUp" + ad] = v3(0, 0.055, 0, g2(P, (s * 0.45, 0.30, 0.6), (0.13, 0.11, 0.4)) * gk)
        E = GOZLER[s]
        D["eyeBlink" + ad] = v3(0, -0.014, 0.004, g2(P, (E[0], E[1] + 0.26, E[2]), (0.2, 0.07, 0.4)) * gk)
        D["eyeSquint" + ad] = v3(0, 0.026, 0.01, g2(P, (E[0], E[1] - 0.24, E[2]), (0.2, 0.07, 0.4)) * gk)
        D["eyeWide" + ad] = v3(0, 0.016, 0, g2(P, (E[0], E[1] + 0.26, E[2]), (0.2, 0.08, 0.4)) * gk)
    D["browInnerUp"] = v3(0, 0.065, 0.004, (g2(P, (0.15, 0.31, 0.8), (0.12, 0.11, 0.4)) + g2(P, (-0.15, 0.31, 0.8), (0.12, 0.11, 0.4))) * gk)
    D["mouthRollLower"] = v3(0, 0.025, -0.045, alt)
    D["mouthRollUpper"] = v3(0, -0.022, -0.04, ust)
    D["mouthShrugLower"] = v3(0, 0.04, 0.018, g2(P, (0, M[1] - 0.12, M[2]), (0.24, 0.13, 0.3)) * lw * on(P, 0.3, 0.6))
    D["mouthShrugUpper"] = v3(0, 0.028, 0.012, ust)
    yanak = (g2(P, (0.46, -0.36, 0.45), (0.2, 0.19, 0.4)) + g2(P, (-0.46, -0.36, 0.45), (0.2, 0.19, 0.4))) * on(P, 0.0, 0.4)
    D["cheekPuff"] = np.stack([np.sign(x) * 0.075 * yanak, -0.01 * yanak, 0.035 * yanak], 1) + v3(0, 0, 0.02, L * 0.5)
    # ── Yüz şekli (kişiselleştirme) ──
    alt_yuz = smoothstep(0.05, -0.45, y) * on(P, -0.4, 0.2)
    D["yuzGenis"] = np.stack([0.19 * x * alt_yuz, np.zeros(n), 0.0 * x], 1)
    D["yuzDar"] = np.stack([-0.16 * x * alt_yuz, np.zeros(n), np.zeros(n)], 1)
    cu = g2(P, (0, -0.88, 0.4), (0.3, 0.2, 0.4))
    D["ceneSivri"] = np.stack([-0.5 * x * cu, -0.10 * cu, 0.05 * cu], 1)
    ck = g2(P, (0.45, -0.6, 0.1), (0.2, 0.2, 0.4)) + g2(P, (-0.45, -0.6, 0.1), (0.2, 0.2, 0.4))
    D["ceneGenis"] = np.stack([np.sign(x) * 0.12 * ck, -0.045 * ck, 0.015 * ck], 1)
    D["yanakDolgun"] = np.stack([np.sign(x) * 0.075 * yanak, 0.012 * yanak, 0.045 * yanak], 1)
    nb = np.array([0, -0.21, BURUN_UC[2] - 0.11])
    bw = g2(P, (0, -0.15, BURUN_UC[2]), (0.13, 0.19, 0.16)) * on(P, 0.6, 0.85)
    tw = g2(P, BURUN_UC, (0.08, 0.07, 0.1))
    D["burunKucuk"] = (nb - P) * 0.38 * bw[:, None]
    D["burunBuyuk"] = (P - nb) * 0.48 * bw[:, None]
    D["burunGenis"] = np.stack([0.75 * x * bw, np.zeros(n), np.zeros(n)], 1)
    D["burunKalkik"] = v3(0, 0.055, -0.012, tw)
    D["burunUzun"] = v3(0, -0.055, 0.045, tw)
    yon = np.where(lw > 0.5, -1.0, 1.0)
    D["dudakDolgun"] = np.stack([np.zeros(n), yon * 0.014 * dudak, 0.022 * dudak], 1)
    D["dudakInce"] = np.stack([np.zeros(n), -yon * 0.012 * dudak, -0.016 * dudak], 1)
    D["agizGenis"] = np.stack([0.28 * x * L, np.zeros(n), -0.01 * L], 1)
    D["agizKucuk"] = np.stack([-0.24 * x * L, np.zeros(n), 0.01 * L], 1)
    return D


# ════════════════════════ Kafa + boyun ════════════════════════
def kafa_olustur():
    V, F, lw, dlk, b = kafa_agi()
    n = len(V)
    renk = np.ones((n, 4))
    renk[:, 0] = dlk
    # allık: yanaklar + burun ucu
    allik = np.clip(g2(V, (0.43, -0.28, 0.75), (0.17, 0.12, 0.5)) + g2(V, (-0.43, -0.28, 0.75), (0.17, 0.12, 0.5))
                    + 0.5 * g2(V, BURUN_UC, (0.07, 0.06, 0.2)), 0, 1)
    renk[:, 1] = allik
    # çiller: yanak ve burun üstünde rastgele noktalar (A kanalı; 1 = yok)
    rng = np.random.default_rng(7)
    bolge = np.clip(g2(V, (0.30, -0.16, 0.8), (0.17, 0.09, 0.4)) + g2(V, (-0.30, -0.16, 0.8), (0.17, 0.09, 0.4))
                    + g2(V, (0, -0.08, BURUN_UC[2]), (0.07, 0.12, 0.3)), 0, 1)
    sec = rng.random(n) < bolge * 0.22
    renk[sec, 3] = 1 - rng.uniform(0.6, 1.0, sec.sum())
    ob = nesne("bas", V, F, renk, duzelt=True)
    anahtarlar(ob, KAFA_ANAHTAR, alanlar(V, lw, dlk))
    return V, F, lw, dlk, b


def boyun_olustur():
    na, nr = 40, 14
    a = np.linspace(0, 2 * pi, na, endpoint=False)
    V = []
    for i in range(nr):
        t = i / (nr - 1)
        y = -0.5 - 0.95 * t
        r = 0.33 + 0.03 * t + 0.04 * smoothstep(0.6, 1.0, t)
        zc = -0.16 + 0.06 * t
        V.append(np.stack([r * np.sin(a), np.full(na, y), zc + r * 0.93 * np.cos(a)], 1))
    # alt kapak: içe yuvarlanan kenar
    for k, (rr, dy) in enumerate(((0.9, -0.035), (0.6, -0.05), (0.25, -0.055))):
        son = V[nr - 1]
        c = np.array([0, son[0, 1], son[:, 2].mean()])
        V.append(c + (son - c) * rr + np.array([0, dy, 0]))
    V = np.concatenate(V)
    nn = len(V) // na
    F = izgara_yuz(nn, na, ters=True)
    alt = len(V)
    V = np.concatenate([V, [[0, -1.41, -0.08]]])
    for j in range(na):
        F.append(((nn - 1) * na + (j + 1) % na, (nn - 1) * na + j, alt))
    ren = np.ones((len(V), 4)); ren[:, 0] = 0; ren[:, 1] = smoothstep(-1.3, -0.98, V[:, 1])    # G: saydamlık (aşağıda yumuşakça kaybolur)
    ren[:, 2] = 0.55 + 0.45 * smoothstep(-0.62, -1.0, V[:, 1])
    ob = nesne("boyun", V, F, ren, duzelt=True)
    return ob


# ════════════════════════ Gözler ════════════════════════
def kure_kapak(r_fonk, th0, th1, nth, nph=48):
    """+Z kutuplu küre kapağı (yerel). r_fonk(th) yarıçap."""
    th = np.linspace(th0, th1, nth)
    ph = np.linspace(0, 2 * pi, nph, endpoint=False)
    V = []
    for t in th:
        r = r_fonk(t)
        V.append(np.stack([r * np.sin(t) * np.cos(ph), r * np.sin(t) * np.sin(ph), np.full(nph, r * np.cos(t))], 1))
    V = np.concatenate(V)
    F = izgara_yuz(nth, nph)
    if th0 == 0:
        V = np.concatenate([[[0, 0, r_fonk(0)]], V[nph:]])
        F = [(0, 1 + j, 1 + (j + 1) % nph) for j in range(nph)] + [tuple(i + 1 for i in f) for f in izgara_yuz(nth - 1, nph)]
    return V, F


IRIS_A = math.radians(50)
PUPIL_A = math.radians(19)


def gozler_olustur():
    for s, E in GOZLER.items():
        ad = "L" if s > 0 else "R"
        # ak
        V, F = kure_kapak(lambda t: RE, 0, pi, 26, 44)
        ren = np.ones((len(V), 4)) * 0.97
        nesne("goz_ak_" + ad, V + E, yonlendir(V, F, np.zeros(3)), ren, konum=E)
        # iris: halkalı renk
        V, F = kure_kapak(lambda t: RE * 1.004, PUPIL_A * 0.92, IRIS_A, 10, 56)
        th = np.arccos(np.clip(V[:, 2] / np.linalg.norm(V, axis=1), -1, 1))
        ph = np.arctan2(V[:, 1], V[:, 0])
        u = (th - PUPIL_A) / (IRIS_A - PUPIL_A)
        # Memoji irisi: bebeğin çevresinde açık halka, dışa doğru koyulaşan limbus, ince ışınsal çizgiler
        c = 0.70 + 0.62 * smoothstep(0.0, 0.35, u) - 0.25 * smoothstep(0.45, 0.8, u) - 0.62 * smoothstep(0.82, 1.0, u)
        c *= 1 + 0.12 * np.sin(31 * ph) * np.sin(11 * ph + 1.3) * smoothstep(0.1, 0.5, u) * (1 - smoothstep(0.8, 1.0, u))
        c *= 1 - 0.30 * smoothstep(0.0, 0.85, V[:, 1] / RE)   # üst kapak gölgesi
        nesne("goz_iris_" + ad, V + E, yonlendir(V, F, np.zeros(3)), np.stack([c, c, c], 1), konum=E)
        V, F = kure_kapak(lambda t: RE * 1.0045, 0, PUPIL_A, 5, 40)
        nesne("goz_bebek_" + ad, V + E, yonlendir(V, F, np.zeros(3)), np.full((len(V), 3), 0.08), konum=E)
        # kornea: hafif şişkin saydam kubbe
        ca = IRIS_A + math.radians(4)
        V, F = kure_kapak(lambda t: RE * (1.006 + 0.045 * math.cos(min(t / ca, 1) * pi / 2) ** 2), 0, ca, 12, 48)
        nesne("goz_kornea_" + ad, V + E, yonlendir(V, F, np.zeros(3)), None, konum=E)
        # ışık parıltısı (göz yuvasına sabit; göz dönse de yerinde kalır)
        V, F = parilti(E)
        nesne("goz_parilti_" + ad, V, F, None, konum=E)
        V, F, ren = kalp_goz(E)
        nesne("goz_kalp_" + ad, V, F, ren, konum=E)


def kalp_goz(E, n=64, halka=9):
    """'Aşık' çıkartması için göz yerine kabarık kırmızı kalp (ön ve arka yüzü şişkin)."""
    t = np.linspace(0, 2 * pi, n, endpoint=False)
    x = 16 * np.sin(t) ** 3
    y = 13 * np.cos(t) - 5 * np.cos(2 * t) - 2 * np.cos(3 * t) - np.cos(4 * t)
    k = (RE * 1.25) / 17.0
    C = np.stack([x * k, (y + 2.5) * k], 1)
    h = RE * 0.42
    V, F = [], []
    for yon in (1, -1):
        o = len(V)
        for j in range(halka):
            rr = 1 - j / halka
            z = yon * h * math.sqrt(max(0.0, 1 - rr ** 2))
            for p in C:
                V.append([p[0] * rr, p[1] * rr, z])
        V.append([0, 0, yon * h])
        tepe = len(V) - 1
        for j in range(halka - 1):
            for i in range(n):
                a, b = o + j * n + i, o + j * n + (i + 1) % n
                F.append((a, b, b + n, a + n))
        for i in range(n):
            F.append((o + (halka - 1) * n + i, o + (halka - 1) * n + (i + 1) % n, tepe))
    V = np.array(V)
    V[:, 2] += RE * 0.95
    V = V @ mat_rot(roll=0.0).T + E
    F = yonlendir(V, F, E + np.array([0, 0, RE * 0.95]))
    sh = 0.85 + 0.15 * smoothstep(-0.1, 0.2, (V[:, 1] - E[1]))
    return V, F, np.stack([sh, sh, sh], 1)


def parilti(E):
    Vs, Fs = [], []
    k = RE / 0.178
    for (yaw, pit, a, b) in ((-0.26, 0.30, 0.058 * k, 0.05 * k), (0.25, -0.24, 0.012 * k, 0.010 * k)):
        d = nrm(np.array([math.sin(yaw), math.sin(pit), 1.0]))
        r = RE * 1.06
        c = d * r
        t1 = nrm(np.cross([0, 1, 0], d)); t2 = np.cross(d, t1)
        ang = np.linspace(0, 2 * pi, 20, endpoint=False)
        ring = c + (a * np.cos(ang))[:, None] * t1 + (b * np.sin(ang))[:, None] * t2
        o = len(Vs) and sum(len(v) for v in Vs)
        Vs.append(np.concatenate([[c], ring]))
        Fs += [(o, o + 1 + j, o + 1 + (j + 1) % 20) for j in range(20)]
    V = np.concatenate(Vs) + E
    return V, yonlendir(V, Fs, E)


# Kapak: göz merkezli kabuk, X ekseni etrafında döner. Kenar φ=0 (ileri), üst kapak +φ yönünde uzanır.
def kapak_agi(ust=True, nb=46, nf=24, fmax=2.75):
    b = np.linspace(-pi / 2, pi / 2, nb)
    f = (np.linspace(0, 1, nf) ** 1.6) * fmax
    rim = 0.16
    V = []
    for fi in f:
        u = min(fi / rim, 1.0)
        rl = RL if ust else RE * 1.006
        r = RE * 1.006 + (rl - RE * 1.006) * math.sqrt(1 - (1 - u) ** 2)
        sf = fi if ust else -fi
        V.append(np.stack([r * np.sin(b), r * np.cos(b) * math.sin(sf), r * np.cos(b) * math.cos(sf)], 1))
    V = np.concatenate(V)
    F = izgara_yuz(nf, nb, kapali=False)
    F = yonlendir(V, F, np.zeros(3))
    fv = np.repeat(f, nb)
    return V, F, fv


def kapaklar_olustur():
    for s, E in GOZLER.items():
        ad = "L" if s > 0 else "R"
        for ust in (True, False):
            V, F, fv = kapak_agi(ust)
            ren = np.ones((len(V), 4)); ren[:, 0] = 0; ren[:, 1] = 0
            if ust:
                ren[:, 2] = 0.55 + 0.45 * smoothstep(0.05, 0.22, fv)      # kirpik çizgisinin üstü hafif gölgeli
            else:
                ren[:, 2] = 0.88 + 0.12 * smoothstep(0.02, 0.10, fv)
            nesne(("kapak_ust_" if ust else "kapak_alt_") + ad, V + E, F, ren, konum=E)
        # kirpik çizgisi (her gözde): üst kapak kenarında koyu, dış köşeye doğru kalınlaşan yumuşak şerit
        V, F = kirpik_cizgisi(s)
        nesne("kirpik_cizgi_" + ad, V + E, F, np.full((len(V), 3), 1.0), konum=E)
        # kirpikler (yalnız "kirpikli" göz stilinde görünür): dış köşeye doğru uzayan dişler
        V, F = kirpik(s)
        nesne("kirpik_" + ad, V + E, F, np.full((len(V), 3), 0.12), konum=E, duzelt=True)


def kirpik_cizgisi(s, nb=44, nf=7):
    """Üst kapak kenarı boyunca kapalı yassı şerit (kapak düğümüyle birlikte döner).
    Yerel kapak çerçevesi: kenar φ=0 düzleminde (x = r sin b, z = r cos b), kapak +φ yönüne uzanır."""
    b = np.linspace(-1.38, 1.38, nb)
    dis = np.clip(b * s / 1.38, -1, 1)                   # -1 iç köşe, +1 dış köşe
    gen = (0.07 + 0.10 * smoothstep(-0.9, 0.9, dis)) * np.clip(1 - np.abs(b / 1.38) ** 6, 0, 1) ** 0.5
    kal = 0.010 + 0.014 * smoothstep(-0.8, 0.9, dis)
    V = []
    for tarafi in (0, 1):                               # 0 dış yüz, 1 iç yüz
        for j in range(nf):
            t = j / (nf - 1)
            f = -0.035 + (gen + 0.035) * t
            f = f + 0.05 * smoothstep(0.6, 1.0, dis) * (1 - t) * 0     # (kanat yok; yumuşak)
            kab = kal * np.sin(pi * t) ** 0.6 if tarafi == 0 else -0.002 * np.ones(nb)
            r = RL + 0.002 + kab
            # dış köşede çizgi hafif aşağı uzar (kanatçık)
            dusme = -0.06 * smoothstep(0.75, 1.0, dis) * (1 - t)
            ff = f + dusme
            V.append(np.stack([r * np.sin(b), r * np.cos(b) * np.sin(ff), r * np.cos(b) * np.cos(ff)], 1))
    V = np.concatenate(V)
    F = izgara_yuz(nf, nb, kapali=False)
    F += [tuple(i + nf * nb for i in reversed(f)) for f in izgara_yuz(nf, nb, kapali=False)]
    # kenarları kapat
    for j in range(nf - 1):
        for col in (0, nb - 1):
            a, c = j * nb + col, (j + 1) * nb + col
            F.append((a, c, c + nf * nb, a + nf * nb) if col == 0 else (a, a + nf * nb, c + nf * nb, c))
    for row in (0, nf - 1):
        for i in range(nb - 1):
            a, c = row * nb + i, row * nb + i + 1
            F.append((a, c, c + nf * nb, a + nf * nb) if row == 0 else (a, a + nf * nb, c + nf * nb, c))
    F = yonlendir(V, F, np.zeros(3))
    return V, F


def kirpik(s):
    Vs, Fs = [], []
    n = 7
    for i in range(n):
        t = i / (n - 1)
        b = (0.05 + 0.95 * t) * 1.25 * s          # karakterin dış köşesi: sol göz +X
        boy = 0.03 + 0.05 * t ** 1.3
        gen = 0.022
        noktalar = []
        for db, fy in ((-gen, 0), (gen, 0)):
            bb = b + db / RL
            noktalar.append(np.array([RL * math.sin(bb), 0.0, RL * math.cos(bb)]) * 1.0)
        kok = (noktalar[0] + noktalar[1]) / 2
        disa = nrm(kok * np.array([1, 0, 1]))
        uc = kok + disa * boy * 0.55 + np.array([0, boy * 0.85, 0]) + np.array([s * boy * 0.25, 0, 0])
        kal = np.array([0, 0.004, 0])
        o = sum(len(v) for v in Vs)
        Vs.append(np.array([noktalar[0], noktalar[1], uc, noktalar[0] + kal, noktalar[1] + kal, uc + kal * 0.5]))
        Fs += [(o, o + 1, o + 2), (o + 3, o + 5, o + 4), (o, o + 3, o + 4, o + 1), (o + 1, o + 4, o + 5, o + 2), (o + 2, o + 5, o + 3, o)]
    return np.concatenate(Vs), Fs


# ════════════════════════ Ağız içi: diş, dil, ağız boşluğu ════════════════════════
def agiz_ici_olustur():
    # boşluk: içten görülen koyu küre (normaller içe)
    c = M - AGIZ_EKSEN * 0.17 + np.array([0, -0.01, 0])
    V, F = kure_kapak(lambda t: 1.0, 0, pi, 18, 36)
    V = V * np.array([0.215, 0.15, 0.15]) + c
    sh = 0.25 + 0.55 * smoothstep(c[2] - 0.15, c[2] + 0.1, V[:, 2])
    ob = nesne("agiz_ici", V, yonlendir(V - c, F, np.zeros(3)), np.stack([sh, sh, sh], 1), ters=True)
    anahtarlar(ob, KAFA_ANAHTAR, alanlar(V, uzamsal_lw(V)))
    # dişler: kavisli şerit
    for ust in (True, False):
        nu, nv = 40, 12
        u = np.linspace(-1, 1, nu)
        W = 0.145 if ust else 0.125
        z0 = M[2] - (0.075 if ust else 0.092)
        ust_y = M[1] + (0.052 if ust else -0.012)
        boy = 0.064 if ust else 0.048
        V = []
        for k in range(nv):
            a = 2 * pi * k / nv
            ca_, sa = math.cos(a), math.sin(a)
            # kesit: yuvarlatılmış dikdörtgen (yükseklik boy, kalınlık 0.028)
            yy = 0.5 * boy * np.sign(sa) * min(1, abs(sa) * 1.6) ** 0.5
            zz = 0.014 * np.sign(ca_) * min(1, abs(ca_) * 1.6) ** 0.5
            x = W * u * (1 - 0.1 * u ** 2)
            zc = z0 - 0.105 * u ** 2 + zz
            yc = (ust_y - boy * 0.5) + yy
            if ust:
                yc = yc - 0.004 * (np.abs(np.sin(u * pi * 3.5)) ** 0.5) * (sa < 0)
            else:
                yc = yc + 0.003 * (np.abs(np.sin(u * pi * 3.0)) ** 0.5) * (sa > 0)
            V.append(np.stack([x, yc * np.ones(nu), zc], 1))
        V = np.array(V).transpose(1, 0, 2).reshape(-1, 3)    # (nu*nv)
        F = []
        for i in range(nu - 1):
            for k in range(nv):
                k2 = (k + 1) % nv
                F.append((i * nv + k, i * nv + k2, (i + 1) * nv + k2, (i + 1) * nv + k))
        # uç kapakları
        for uc, ters in ((0, True), (nu - 1, False)):
            m = len(V)
            V = np.concatenate([V, V[uc * nv:(uc + 1) * nv].mean(0)[None]])
            for k in range(nv):
                k2 = (k + 1) % nv
                F.append((uc * nv + k2, uc * nv + k, m) if not ters else (uc * nv + k, uc * nv + k2, m))
        aralik = np.abs(np.sin(V[:, 0] / W * pi * (3.5 if ust else 3.0)))
        sh = 0.80 + 0.20 * smoothstep(0.0, 0.35, aralik)
        sh *= 0.55 + 0.45 * smoothstep(0.85, 0.35, np.abs(V[:, 0]) / W)
        ob = nesne("dis_ust" if ust else "dis_alt", V, F, np.stack([sh, sh, sh], 1), duzelt=True)
        if not ust:
            anahtarlar(ob, CENE_ANAHTAR, alanlar(V, np.ones(len(V)), tur="cene"))
    # dil
    c = M - AGIZ_EKSEN * 0.14 + np.array([0, -0.045, 0])
    V, F = kure_kapak(lambda t: 1.0, 0, pi, 14, 32)
    V = V[:, [0, 2, 1]] * np.array([1, 1, -1])           # kutup Y ekseninde
    V = V * np.array([0.105, 0.04, 0.125])
    V[:, 1] -= 0.008 * np.exp(-(V[:, 0] / 0.03) ** 2) * (V[:, 1] > 0)
    V = V + c
    F = yonlendir(V - c, F, np.zeros(3))
    sh = 0.75 + 0.25 * smoothstep(c[2] - 0.1, c[2] + 0.1, V[:, 2])
    ob = nesne("dil", V, F, np.stack([sh, sh, sh], 1))
    D = alanlar(V, np.ones(len(V)), tur="cene")
    f = np.clip((V[:, 2] - (c[2] - 0.12)) / 0.25, 0, 1)
    D["tongueOut"] = np.stack([-(V[:, 0]) * 0.25 * f, -0.06 * f - 0.025, 0.24 * f ** 1.2 + 0.02], 1)
    anahtarlar(ob, CENE_ANAHTAR, D)


# ════════════════════════ Kulaklar ════════════════════════
def kulak_agi(s, olcek=1.0, sivri=0.0, disa=0.0):
    V, F = kure_kapak(lambda t: 1.0, 0, pi, 18, 30)
    V = V[:, [2, 1, 0]]             # kutup X ekseninde (dışa bakan yüz)
    F = yonlendir(V, F, np.zeros(3))
    x, y, z = V[:, 0], V[:, 1], V[:, 2]
    # yerel: x dışa, y yukarı, z öne
    h, w, t = 0.25, 0.155, 0.06
    yy = y * h; zz = z * w
    xx = x * t
    # kepçe (concha) çukuru: dış yüzde içe göçük
    cuk = np.clip(1 - ((y + 0.05) / 0.62) ** 2 - ((z + 0.1) / 0.62) ** 2, 0, 1) * (x > 0)
    xx = xx - 0.065 * cuk ** 0.7
    # kıvrık kenar (helix) hafif dışa
    xx = xx + 0.012 * smoothstep(0.75, 0.95, np.sqrt(y ** 2 + z ** 2)) * (x > -0.2)
    # sivri uç
    yy = yy + sivri * 0.09 * smoothstep(0.3, 1.0, y) ** 2
    zz = zz - sivri * 0.05 * smoothstep(0.3, 1.0, y) ** 2
    L = np.stack([xx, yy, zz], 1) * olcek
    R = mat_rot(yaw=0.0, pitch=0.0, roll=0.0)
    # dışa açı ve geriye eğim
    yaw = math.radians(-22 - 12 * disa)
    Ry = mat_rot(yaw=yaw)
    L = L @ Ry.T
    L = L @ mat_rot(roll=math.radians(-8)).T
    if s < 0:
        L[:, 0] *= -1
        F = [tuple(reversed(f)) for f in F]
    # kafa yüzeyine otur: yanda yüzeyin hemen dışı
    yx = isin(np.array([[1.0, 0, 0]]), lambda P: kafa_sdf(P + np.array([0, -0.08, -0.08])))[0]
    c = np.array([s * (yx + 0.012), -0.08, -0.08])
    sh = 0.62 + 0.38 * np.clip(1 - cuk * 1.2, 0, 1)
    return L + c, F, sh


KULAKLAR = [("normal", "Normal", 1.0, 0.0, 0.0), ("kucuk", "Küçük", 0.82, 0.0, 0.0),
            ("buyuk", "Büyük", 1.22, 0.0, 0.6), ("sivri", "Sivri", 1.0, 1.0, 0.2)]


def kulaklar_olustur():
    for kod, _, ol, sv, ds in KULAKLAR:
        for s in (1, -1):
            V, F, sh = kulak_agi(s, ol, sv, ds)
            ren = np.ones((len(V), 4)); ren[:, 0] = 0; ren[:, 1] = 0.25; ren[:, 2] = sh
            nesne("kulak_%s_%s" % (kod, "L" if s > 0 else "R"), V, F, ren)


# ════════════════════════ Kaşlar ════════════════════════
KASLAR = [("ince", "İnce", dict(w=0.055, h=0.030, kavis=0.035, egim=-0.02)),
          ("normal", "Normal", dict(w=0.085, h=0.042, kavis=0.028, egim=-0.03)),
          ("kalin", "Kalın", dict(w=0.118, h=0.051, kavis=0.015, egim=-0.02)),
          ("kavisli", "Kavisli", dict(w=0.078, h=0.039, kavis=0.07, egim=-0.05)),
          ("duz", "Düz", dict(w=0.088, h=0.041, kavis=0.0, egim=0.0)),
          ("gur", "Gür", dict(w=0.13, h=0.060, kavis=0.022, egim=-0.02, puskul=1))]


def kas_agi(s, p):
    nu, nv = 40, 11
    u = np.linspace(0, 1, nu)
    v = np.linspace(-1, 1, nv)
    xi, xo = 0.11, 0.58
    x = xi + (xo - xi) * u
    yc = 0.29 + p["egim"] * u + p["kavis"] * np.sin(pi * np.clip(u * 1.05, 0, 1) ** 0.8)
    gen = p["w"] * (1 - 0.8 * u ** 1.6) * (0.62 + 0.38 * np.sqrt(np.clip(u / 0.12, 0, 1)))
    V, H = [], []
    for j, vv in enumerate(v):
        g = gen.copy()
        if p.get("puskul") and vv > 0:
            g = g * (1 + 0.22 * np.abs(np.sin(u * 31)) * vv)
        V.append(np.stack([s * x, yc + vv * g * 0.5, np.zeros(nu)], 1))
        H.append(p["h"] * (1 - vv ** 2) ** 0.65 * (0.55 + 0.45 * smoothstep(0, 0.2, u)) * (1 - 0.35 * u))
    V = np.array(V).reshape(-1, 3)
    H = np.array(H).reshape(-1)
    # öne yüzeye izdüşüm (Z ekseni boyunca)
    z = np.full(len(V), 2.5)
    for _ in range(600):
        d = kafa_sdf(np.stack([V[:, 0], V[:, 1], z], 1))
        hareket = d > 1e-4
        if not hareket.any():
            break
        z[hareket] -= np.maximum(d[hareket] * 0.7, 2e-4)
    P = np.stack([V[:, 0], V[:, 1], z], 1)
    P = goz_cukuru(P)
    N = egim(kafa_sdf, P)
    P = P + N * (H - 0.004)[:, None]
    F = izgara_yuz(nv, nu, kapali=False)
    if s < 0:
        F = [tuple(reversed(f)) for f in F]
    F = yonlendir(P, F, np.array([s * 0.3, 0.1, 0.0]))
    uu = np.tile(u, nv); vv_ = np.repeat(v, nu)
    kil = 0.84 + 0.16 * np.sin(uu * 95 + vv_ * 5 + np.sin(uu * 13) * 2)       # kıl tutamı çizgileri
    sh = (0.7 + 0.3 * (H / max(H.max(), 1e-6))) * kil
    return P, F, sh


def kaslar_olustur():
    for kod, _, p in KASLAR:
        Vs, Fs, Ss = [], [], []
        for s in (1, -1):
            V, F, sh = kas_agi(s, p)
            o = sum(len(v) for v in Vs)
            Vs.append(V); Ss.append(sh); Fs += [tuple(i + o for i in f) for f in F]
        V = np.concatenate(Vs); sh = np.concatenate(Ss)
        ren = np.zeros((len(V), 4)); ren[:, 2] = sh; ren[:, 3] = 1
        ob = nesne("kas_" + kod, V, Fs, ren)
        anahtarlar(ob, KAS_ANAHTAR, alanlar(V, uzamsal_lw(V)))


# ════════════════════════ Saç / başlık: yükseklik alanı kabukları ════════════════════════
def kure_yonleri(na, nr):
    th = np.linspace(0, pi, nr + 2)[1:-1]
    ph = np.linspace(-pi, pi, na, endpoint=False)
    T, Pp = np.meshgrid(th, ph, indexing="ij")
    D = np.stack([np.sin(T) * np.sin(Pp), np.cos(T), np.sin(T) * np.cos(Pp)], -1).reshape(-1, 3)
    return D, T.reshape(-1), Pp.reshape(-1)


def kure_yuzleri(na, nr):
    F = izgara_yuz(nr, na)
    ust, alt = nr * na, nr * na + 1
    for j in range(na):
        F.append((ust, (j + 1) % na, j))
        F.append(((nr - 1) * na + j, (nr - 1) * na + (j + 1) % na, alt))
    return F


SAC_NA, SAC_NR = 300, 180
_SD, _ST, _SP = kure_yonleri(SAC_NA, SAC_NR)
_SD_TAM = np.concatenate([_SD, [[0, 1, 0], [0, -1, 0]]])
_RKAFA = None


def r_kafa():
    global _RKAFA
    if _RKAFA is None:
        _RKAFA = isin(_SD_TAM, kafa_sdf)
    return _RKAFA


def gurultu(P, f):
    x, y, z = P[:, 0] * f, P[:, 1] * f, P[:, 2] * f
    return (np.sin(x + 1.7 * np.sin(y * 0.7)) * np.sin(y * 1.13 + 0.5) * np.sin(z * 0.91 + 1.1 * np.sin(x * 0.6)) +
            0.5 * np.sin(1.9 * x + 0.3) * np.sin(2.1 * z + 0.7) * np.sin(1.7 * y + 0.2))


def sac_cizgisi(P, on_=0.56, yan=0.04, arka=-0.55):
    ang = np.arctan2(P[:, 0], P[:, 2])
    B = (on_ - arka) / 2
    A = ((on_ + arka) / 2 + yan) / 2
    C = ((on_ + arka) / 2 - yan) / 2
    return (A + B * np.cos(ang) + C * np.cos(2 * ang)) - P[:, 1]


def perde(P, y_ust, y_alt, rx, rz, kal, z_on, zc=-0.12, dalga=0.0):
    """Kafanın çevresinden aşağı inen saç perdesi (içi boş U)."""
    q = np.sqrt((P[:, 0] / rx) ** 2 + ((P[:, 2] - zc) / rz) ** 2)
    rad = q - 1 + dalga * np.sin(P[:, 1] * 11 + np.arctan2(P[:, 0], P[:, 2]) * 2) / rx
    d = np.abs(rad * min(rx, rz)) - kal
    d = smax(d, -(P[:, 1] - y_alt), 0.06)
    d = smax(d, P[:, 1] - y_ust, 0.1)
    d = smax(d, P[:, 2] - z_on, 0.06)
    return d


def yukseklik_kabugu(ad, hacim_sdf, oluk=None, yuz_maske=None, sinir=-0.004, renk_fonk=None, yumusat=3):
    rk = r_kafa()
    rh = isin(_SD_TAM, hacim_sdf)
    sac = np.isfinite(rh) & (rh > rk + 0.004)
    if yuz_maske is not None:
        sac &= ~yuz_maske(_SD_TAM)
    t = np.where(sac, rh - rk, -0.03)
    t = np.nan_to_num(t, nan=-0.03)
    na, nr = SAC_NA, SAC_NR
    if oluk is not None:
        P0 = _SD_TAM * (rk + np.maximum(t, 0))[:, None]
        ic = sac.astype(float)
        # kenarlara doğru oluk sönsün
        g = ic[:na * nr].reshape(nr, na)
        for _ in range(4):
            g = 0.2 * (g + np.roll(g, 1, 1) + np.roll(g, -1, 1) + np.vstack([g[:1], g[:-1]]) + np.vstack([g[1:], g[-1:]]))
        sond = np.concatenate([g.reshape(-1), ic[-2:]])
        t = t + oluk(P0) * smoothstep(0.35, 0.9, sond) * sac
    # yumuşatma (ızgarada)
    g = t[:na * nr].reshape(nr, na)
    for _ in range(yumusat):
        g = 0.4 * g + 0.15 * (np.roll(g, 1, 1) + np.roll(g, -1, 1) + np.vstack([g[:1], g[:-1]]) + np.vstack([g[1:], g[-1:]]))
    t = np.concatenate([g.reshape(-1), t[-2:]])
    V = _SD_TAM * (rk + t)[:, None]
    F = kure_yuzleri(na, nr)
    gor = t > sinir
    F = [f for f in F if any(gor[list(f)])]
    kul = sorted(set(i for f in F for i in f))
    yeni = -np.ones(len(V), int); yeni[kul] = np.arange(len(kul))
    V = V[kul]
    F = [tuple(yeni[i] for i in f) for f in F]
    F = yonlendir(V, F, np.zeros(3))
    ren = np.ones((len(V), 4)); ren[:, 0] = 0; ren[:, 1] = 0
    if renk_fonk is not None:
        ren[:, 2] = renk_fonk(V)
    return V, F, ren


def meridyen_oluk(K, derin, eksen=(0, 1, 0), egri=0.0):
    ax = nrm(np.array(eksen, float))
    e1 = nrm(np.cross(ax, [0, 0, 1.0]) if abs(ax[2]) < 0.9 else np.cross(ax, [1.0, 0, 0]))
    e2 = np.cross(ax, e1)

    def f(P):
        d = nrm(P)
        psi = np.arctan2(d @ e2, d @ e1) + egri * (d @ ax)
        dalga = 0.5 + 0.5 * np.cos(K * psi)
        return -derin * (1 - dalga ** 0.45)
    return f


def kivircik_oluk(f, derin):
    return lambda P: derin * (np.clip(gurultu(P, f), -1, 1))


def H(P):
    return kafa_sdf(P)


def kabuk_ag(t, sinir=-0.004):
    """Yön ızgarasında kalınlık (t) → kafa yüzeyinin üstünde kabuk ağı (kullanılmayan köşeler atılır)."""
    rk = r_kafa()
    na, nr = SAC_NA, SAC_NR
    V = _SD_TAM * (rk + t)[:, None]
    F = kure_yuzleri(na, nr)
    gor = t > sinir
    F = [f for f in F if any(gor[list(f)])]
    kul = sorted(set(i for f in F for i in f))
    yeni = -np.ones(len(V), int); yeni[kul] = np.arange(len(kul))
    F = [tuple(yeni[i] for i in f) for f in F]
    F = yonlendir(V[kul], F, np.zeros(3))
    return V[kul], F, np.array(kul)


def kenar_uzaklik(maske, n):
    """Izgarada kenardan içeri hücre uzaklığı (0..n), yumuşatılmış: saç çizgisinde kalınlık rampası için."""
    na, nr = SAC_NA, SAC_NR
    m = maske[:na * nr].reshape(nr, na).copy()
    d = np.zeros(m.shape)
    for _ in range(n):
        m = m & np.roll(m, 1, 1) & np.roll(m, -1, 1) & np.vstack([m[:1], m[:-1]]) & np.vstack([m[1:], m[-1:]])
        d += m
    d = np.concatenate([d.reshape(-1), maske[na * nr:] * float(n)])
    return izgara_yumusat(d, 3, 0.4)


def izgara_yumusat(t, n, a=0.4):
    na, nr = SAC_NA, SAC_NR
    g = t[:na * nr].reshape(nr, na)
    for _ in range(n):
        g = a * g + (1 - a) / 4 * (np.roll(g, 1, 1) + np.roll(g, -1, 1) + np.vstack([g[:1], g[:-1]]) + np.vstack([g[1:], g[-1:]]))
    return np.concatenate([g.reshape(-1), t[na * nr:]])


def teget(D, T):
    """T'yi D'ye dik düzleme indir, birimle."""
    T = T - (T * D).sum(1, keepdims=True) * D
    return T / np.maximum(np.linalg.norm(T, axis=1, keepdims=True), 1e-9)


def teget_renk(T, ao):
    """Saç malzemesi için köşe rengi: R,G = teğet x,y; A = 1 - teğet z (kabuk UV0.x'e 1-A olarak gider); B = AO."""
    T = T / np.maximum(np.linalg.norm(T, axis=1, keepdims=True), 1e-9)
    ren = np.ones((len(T), 4))
    ren[:, 0] = T[:, 0] * 0.5 + 0.5
    ren[:, 1] = T[:, 1] * 0.5 + 0.5
    ren[:, 3] = 1 - (T[:, 2] * 0.5 + 0.5)
    ren[:, 2] = ao
    return ren


def fib_kure(n, tohum=0):
    i = np.arange(n) + 0.5
    y = 1 - 2 * i / n
    r = np.sqrt(1 - y * y)
    a = i * pi * (3 - math.sqrt(5)) + tohum
    return np.stack([r * np.sin(a), y, r * np.cos(a)], 1)


# Akış alanları (birim küre üzerinde teğet yön)
def akis_tepeden(C):
    C = nrm(np.asarray(C, float))
    return lambda p: teget(p, p - C[None])


def akis_tepeye(C):
    C = nrm(np.asarray(C, float))
    return lambda p: teget(p, C[None] - p)


def akis_ayrik(x0, egim_asagi=0.45, ileri=0.0):
    """x = x0 düzleminden iki yana (ayrık çizgisi) ve aşağı."""
    def f(p):
        s = np.where(p[:, 0] >= x0, 1.0, -1.0)[:, None]
        v = s * np.array([[1.0, 0, 0]]) + np.array([[0, -egim_asagi, ileri]])
        return teget(p, v)
    return f


def tutam_izle(tohum, akis, boy, adim=12, sapma=0.0, rng=None):
    """Tohum noktalarından akış boyunca küre üstünde çizgiler (n, adim+1, 3)."""
    P = tohum.copy()
    yol = [P]
    h = boy / adim
    for _ in range(adim):
        T = akis(P)
        if sapma and rng is not None:
            T = teget(P, T + sapma * rng.normal(size=T.shape))
        P = nrm(P + T * h[:, None])
        yol.append(P)
    return np.stack(yol, 1)


def tutam_alani(D, yollar, gen, rng):
    """Her tutam yuvarlak kesitli bir şerit: değer 0..1 (en üstteki tutam kazanır) ve teğet yönü."""
    L = np.zeros(len(D)); T = np.zeros((len(D), 3))
    for q, w0 in zip(yollar, gen):
        c = nrm(q.mean(0))
        yar = np.linalg.norm(q - c, axis=1).max() + w0 * 1.3
        idx = np.where(D @ c > 1 - yar * yar / 2)[0]
        if not len(idx):
            continue
        P = D[idx]
        a, b = q[:-1], q[1:]
        ab = b - a
        L2 = np.maximum((ab * ab).sum(1), 1e-12)
        t = np.clip(((P[:, None, :] - a[None]) * ab[None]).sum(2) / L2[None], 0, 1)
        X = a[None] + t[..., None] * ab[None]
        d = np.linalg.norm(P[:, None, :] - X, axis=2)
        s = (np.arange(len(a))[None] + t) / len(a)
        w = w0 * (0.8 + 0.25 * np.sin(pi * np.clip(s * 1.4, 0, 1))) * (1 - 0.9 * smoothstep(0.55, 1.0, s))
        h = (0.55 + 0.45 * smoothstep(0.0, 0.25, s)) * (1 - 0.85 * smoothstep(0.6, 1.0, s))
        v = h * np.clip(1 - (d / np.maximum(w, 1e-4)) ** 2, 0, 1) ** 0.6
        j = v.argmax(1)
        vv = v[np.arange(len(idx)), j]
        iyi = vv > L[idx]
        L[idx[iyi]] = vv[iyi]
        T[idx[iyi]] = ab[j[iyi]]
    return L, T


def bukle_alani(D, merkezler, rc, rng):
    """Kıvırcık: her bukle yuvarlak bir tümsek, içinde sarmal oluk; teğet bukle çevresinde döner."""
    L = np.zeros(len(D)); T = np.zeros((len(D), 3))
    for c, r in zip(merkezler, rc):
        idx = np.where(D @ c > 1 - (r * 1.05) ** 2 / 2)[0]
        if not len(idx):
            continue
        P = D[idx]
        v = P - c
        d = np.linalg.norm(v, axis=1)
        e1 = nrm(np.cross(c, [0.3, 1.0, 0.2])); e2 = np.cross(c, e1)
        aci = np.arctan2(v @ e2, v @ e1)
        faz = rng.uniform(0, 2 * pi)
        sarmal = 0.82 + 0.18 * np.cos(aci + d / r * 2 * pi * 1.3 + faz)
        val = np.clip(1 - (d / r) ** 2, 0, 1) ** 0.5 * sarmal
        iyi = val > L[idx]
        L[idx[iyi]] = val[iyi]
        T[idx[iyi]] = np.cross(c, v)[iyi]
    return L, T


def isaretli_kalinlik(hacim_sdf):
    """Yön ızgarasında saç kalınlığı; saç çizgisinin dışında NEGATİF ve sürekli (kafa yüzeyindeki hacim SDF'si).
    Böylece kabuk kafa yüzeyini ızgara basamağıyla değil, yumuşak bir eğri boyunca keser (merdiven yok)."""
    rk = r_kafa()
    D = _SD_TAM
    rh = isin(D, hacim_sdf)
    dis = -hacim_sdf(D * rk[:, None])
    kal = np.where(np.isfinite(rh) & (rh > rk), rh - rk, np.minimum(dis, 0.0))
    kal = np.clip(np.nan_to_num(kal, nan=-0.03), -0.08, None)
    return izgara_yumusat(kal, 2, 0.5)


def kenar_s(hacim_sdf):
    """Kafa yüzeyinde saç hacminin işaretli uzaklığı (içeride +, saç çizgisinde 0, dışarıda −): sürekli ve düzgün."""
    rk = np.nan_to_num(np.asarray(r_kafa(), float), nan=1.0)
    return np.clip(-hacim_sdf(_SD_TAM * rk[:, None]), -0.06, 0.3)


def sac_kabugu(hacim_sdf, akis=None, tohum_aralik=0.085, boy=0.55, gen=0.11, taban=0.6, kabarti=0.45,
               bukle=None, sacak=False, ayrik=None, tohum=1, yumusat=2, tutam=None, oluk=None, sirt_maske=None):
    """Saç kapağı: hacim_sdf'nin kalınlığı (taban) + tutam/bukle kabartısı.
    tutam: dict → kapağın üstüne Memoji tarzı büyük, uçları sivri tutam kümeleri (tutam_katmani) eklenir."""
    rng = np.random.default_rng(tohum)
    D = _SD_TAM
    kal_s = isaretli_kalinlik(hacim_sdf)
    if oluk is not None:
        # Heykel gibi tutamlar: akış çizgilerine dik açısal koordinatta yuvarlak sırtlar ve dar oluklar.
        # Saç çizgisinde tutam ortaları alına biraz taşar → doğal, kavisli, tutam uçlu kenar (gürültü yok).
        eksen, K = oluk[0], oluk[1]
        ax = nrm(np.array(eksen, float))
        e1 = nrm(np.cross(ax, [0, 0, 1.0]) if abs(ax[2]) < 0.9 else np.cross(ax, [1.0, 0, 0]))
        e2 = np.cross(ax, e1)
        psi = np.arctan2(D @ e2, D @ e1) + (oluk[2] if len(oluk) > 2 else 0.25) * (D @ ax)
        psi = psi + 0.16 * np.sin(3 * psi + 1.3) / max(K / 20.0, 1.0) + 0.05 * np.sin(7 * psi + 0.4)   # düzensiz tutam genişliği
        sirt = 0.3 + 0.7 * (0.5 + 0.5 * np.cos(K * psi)) ** 0.4
        uzak = smoothstep(0.12, 0.45, np.arccos(np.clip(D @ ax, -1, 1)))
        if sirt_maske is not None:              # sırtların söndüğü bölge (ör. uzun saçta kapağın gövdeye karıştığı etek)
            mk = sirt_maske(D)
            sirt = 0.75 + (sirt - 0.75) * mk
        kal_s = kal_s + 0.045 * (sirt - 0.45) * uzak * np.exp(-(np.maximum(kal_s, 0) / 0.05) ** 2) * (kal_s > -0.06)
    kal = np.maximum(kal_s, 0.0)
    if oluk is not None:
        t = kal * (taban + kabarti * (sirt * uzak + 0.75 * (1 - uzak)))
        T = akis(D)
    elif bukle is not None:
        rc, yuk = bukle
        n = int(4 * pi / (rc * 0.85) ** 2)
        mer = fib_kure(n, tohum) + rng.normal(scale=rc * 0.18, size=(n, 3))
        mer = nrm(mer)
        rm = isin(mer, hacim_sdf)
        mer = mer[np.isfinite(rm) & (rm > isin(mer, kafa_sdf) + 0.01)]
        L, T = bukle_alani(D, mer, rc * rng.uniform(0.8, 1.2, len(mer)), rng)
        t = kal * taban + yuk * L * smoothstep(0.0, 0.06, kal)
        T = np.where(np.linalg.norm(T, axis=1, keepdims=True) > 0, T, akis_tepeden((0, 1, -0.3))(D))
    else:
        n = int(4 * pi / tohum_aralik ** 2)
        tohumlar = nrm(fib_kure(n, tohum) + rng.normal(scale=tohum_aralik * 0.25, size=(n, 3)))
        rt = isin(tohumlar, hacim_sdf)
        tohumlar = tohumlar[np.isfinite(rt) & (rt > isin(tohumlar, kafa_sdf) + 0.01)]
        boylar = boy * rng.uniform(0.75, 1.25, len(tohumlar))
        yollar = tutam_izle(tohumlar, akis, boylar, sapma=0.12, rng=rng)
        L, T = tutam_alani(D, yollar, gen * rng.uniform(0.8, 1.2, len(yollar)), rng)
        t = kal * (taban + kabarti * L)
        bos = np.linalg.norm(T, axis=1) == 0
        T[bos] = akis(D[bos])
    if ayrik is not None:                       # ayrık çizgisi: derin ince oluk
        x0, gen_ = ayrik
        ay = np.exp(-((D[:, 0] - x0) / gen_) ** 2) * smoothstep(-0.55, 0.1, D[:, 2]) * smoothstep(0.3, 0.6, D[:, 1])
        t = t * (1 - 0.8 * ay)
    # saç çizgisinin dışında işaretli kalınlık (sürekli) → kafa yüzeyiyle kesişim yumuşak eğri
    # kenarda deriyle z-çakışması olmasın: içeride ince bir dudak payı, dışarıda hızlı iniş (ikisi de sürekli)
    # Kenar kuralı (bütün kabuklarda ortak): saç çizgisinin iki yanında kalınlık, kafa YÜZEYİNDEKİ hacim SDF'sinin
    # doğrusal fonksiyonudur (içeride +s, dışarıda −s; eğim aynı). Eski kural içeride ~0.6·s, dışarıda 4·s idi:
    # eğim farkı yüzünden deriyle kesişim çizgisi ızgara fazına göre oynuyor, kenar tırtıklı (zigzag) çıkıyordu.
    # Doğrusal geçişte kesişim tam s = 0 eğrisinde kalır → pürüzsüz saç çizgisi; içeride kısa mesafede tam kalınlığa geçer.
    s_k = kenar_s(hacim_sdf)
    t = izgara_yumusat(t, yumusat, 0.5)
    # kalın kabuklarda (afro, kıvırcık) tam kalınlığa geçiş kalınlıkla orantılı uzar: kenar dik uçurum değil, yuvarlak pah
    t = np.where(s_k > 0, s_k + (t + 0.004 - s_k) * smoothstep(0.004, np.clip(0.6 * t, 0.045, 0.2), s_k), s_k)
    T = np.stack([izgara_yumusat(T[:, i], 3, 0.4) for i in range(3)], 1)
    V, F, kul = kabuk_ag(np.maximum(t, -0.05), sinir=-0.012)
    Dk = D[kul]
    Tk = teget(Dk, T[kul])
    # AO benzeri: oluk dipleri ve saç çizgisi koyu (saç diplerinde deri görünür hissi)
    oran = np.clip(t[kul] / np.maximum(kal[kul], 1e-3), 0, 1.5)
    ao = 0.5 + 0.5 * smoothstep(0.3, 1.0, oran)
    ao *= 0.8 + 0.2 * smoothstep(0.0, 0.05, t[kul])
    if oluk is not None:
        ao *= 0.62 + 0.38 * sirt[kul] ** 0.6       # oluk dipleri koyu
    if tutam is not None:
        ao *= 0.72                              # tutamların altındaki kapak koyu: aralar oyuk gibi okunur
    if ayrik is not None:
        ao *= 1 - 0.45 * np.exp(-((Dk[:, 0] - ayrik[0]) / (ayrik[1] * 0.8)) ** 2) * (Dk[:, 1] > 0.3) * (Dk[:, 2] > -0.55)
    kap = (V, F, teget_renk(Tk, ao))
    if tutam is None:
        return kap
    return birlestir(kap, tutam_katmani(hacim_sdf, akis, tohum=tohum + 100, **tutam))


def tutam_katmani(hacim_sdf, akis, aralik=0.13, boy=0.5, gen=0.075, kalin=0.7, adim=12, m=7, tohum=1,
                  sapma=0.06, yukseklik=0.62, uc_disari=0.0, bolge=None):
    """Memoji saçı: tek tek tel değil, büyük yuvarlatılmış tutam kümeleri. Her tutam kafa üstünde akış boyunca
    uzanan, kesiti mercek biçimli, ucu sivri bir şerit; tutamlar arası oyuklar kendiliğinden oluşur.
    Tutam saç hacminin içinde kalır; hacmin dışına (saç çizgisi) taşınca sivri uçla biter."""
    rng = np.random.default_rng(tohum)
    n = int(4 * pi / aralik ** 2)
    tohumlar = nrm(fib_kure(n, tohum) + rng.normal(scale=aralik * 0.3, size=(n, 3)))
    rt = isin(tohumlar, hacim_sdf)
    rk0 = isin(tohumlar, kafa_sdf)
    sec = np.isfinite(rt) & (rt > rk0 + 0.06)
    if bolge is not None:
        sec &= bolge(tohumlar)
    tohumlar = tohumlar[sec]
    boylar = boy * rng.uniform(0.7, 1.3, len(tohumlar))
    yollar = tutam_izle(tohumlar, akis, boylar, adim=adim, sapma=sapma, rng=rng)       # (n, adim+1, 3)
    nn, k1 = yollar.shape[:2]
    duz = yollar.reshape(-1, 3)
    rk = isin(duz, kafa_sdf).reshape(nn, k1)
    rh = isin(duz, hacim_sdf).reshape(nn, k1)
    Vs, Fs, Rs = [], [], []
    for i in range(nn):
        ic = np.isfinite(rh[i]) & (rh[i] > rk[i] + 0.006) & np.isfinite(rk[i])
        if not ic[0]:
            continue
        kl_ = np.nan_to_num(rh[i] - rk[i], nan=0.0)
        ic = ic & (kl_ > 0.45 * kl_[0])                  # saç inceldiği yerde (saç çizgisi) dur
        son = k1 if ic.all() else int(np.argmin(ic))
        if son < max(5, int(0.55 * k1)):
            continue
        q = yollar[i, :son]
        r_k = np.nan_to_num(rk[i, :son], nan=float(np.nanmean(rk[i])))
        kl = np.nan_to_num(rh[i, :son] - r_k, nan=0.0).clip(0.0, None)
        t = np.linspace(0, 1, son)
        # tutam merkezi kalınlığın biraz altında; uç kafaya doğru iner (hairline'da deriye değer)
        rr = r_k + kl * yukseklik + uc_disari * smoothstep(0.6, 1.0, t) + 0.004
        B = q * rr[:, None]
        g = gen * rng.uniform(0.85, 1.2) * (0.75 + 0.25 * smoothstep(0.0, 0.2, t)) * (1 - 0.88 * smoothstep(0.5, 1.0, t) ** 1.5)
        kk = (np.maximum(kl, 0.012) * kalin * 0.5 + 0.006) * (1 - 0.8 * smoothstep(0.55, 1.0, t))
        V, F, Tv, ao = tutam_borusu(B, g, kk, q, m=m)
        ao = ao * (0.85 + 0.15 * rng.random())
        o = sum(len(v) for v in Vs)
        Vs.append(V); Fs += [tuple(j + o for j in f) for f in F]; Rs.append(teget_renk(Tv, ao))
    if not Vs:
        return np.zeros((0, 3)), [], np.zeros((0, 4))
    return np.concatenate(Vs), Fs, np.concatenate(Rs)


# ── Uzun tutamlar (kesiti yassı borular) ──
def kafa_rho(phi, y, zc=-0.1):
    """Kafanın (kafa_sdf) y yüksekliğinde phi açısındaki dış yarıçapı (eksen: x=0, z=zc)."""
    rho = np.linspace(1.7, 0.0, 171)
    X = np.sin(phi)[:, None] * rho[None]
    Z = zc + np.cos(phi)[:, None] * rho[None]
    Y = np.broadcast_to(y[:, None], X.shape)
    d = kafa_sdf(np.stack([X.ravel(), Y.ravel(), Z.ravel()], 1)).reshape(X.shape)
    icte = d < 0
    ilk = np.where(icte.any(1), icte.argmax(1), len(rho) - 1)
    return rho[ilk]


def tutam_borusu(B, gen, kal, disa, m=10):
    """B (n,3) eğrisi boyunca yassı elips kesitli tutam; gen/kal (n,) yarı genişlik/kalınlık, disa (n,3) dışa yön."""
    n = len(B)
    T = nrm(np.gradient(B, axis=0))
    N1 = nrm(disa - (disa * T).sum(1, keepdims=True) * T)
    N2 = np.cross(T, N1)
    a = np.linspace(0, 2 * pi, m, endpoint=False)
    ca, sa = np.cos(a), np.sin(a)
    # mercek kesit: dış yüz şişkin, iç yüz düz
    kk = np.where(ca > 0, 1.0, 0.45)
    V = (B[:, None, :] + (kal[:, None] * kk[None] * ca[None])[..., None] * N1[:, None, :] +
         (gen[:, None] * sa[None])[..., None] * N2[:, None, :]).reshape(-1, 3)
    F = izgara_yuz(n, m)
    o = len(V)
    V = np.concatenate([V, [B[0] - T[0] * 0.005, B[-1] + T[-1] * 0.005]])
    F += [((j + 1) % m, j, o) for j in range(m)]
    F += [((n - 1) * m + j, (n - 1) * m + (j + 1) % m, o + 1) for j in range(m)]
    Tv = np.concatenate([np.repeat(T, m, 0), [T[0], T[-1]]])
    s = np.linspace(0, 1, n)
    ao = np.concatenate([np.repeat(0.7 + 0.3 * smoothstep(0.0, 0.25, s), m) * np.tile(0.85 + 0.15 * ca, n), [0.7, 1.0]])
    return V, F, Tv, ao


def uzun_tutamlar(phis, y0, y1, gen0, kal0, tohum=3, dalga=0.0, ice_kivir=0.0, ofset=0.04, kat_ofset=0.0, y0_on=None, sivri=0.55):
    """phis açılarında saç çizgisinden aşağı inen tutamlar. y1: uç yüksekliği."""
    rng = np.random.default_rng(tohum)
    Vs, Fs, Ts, As = [], [], [], []
    n = 22
    for phi in phis:
        phi = phi + rng.normal(scale=0.03)
        ys = y0 if y0_on is None else y0_on(phi)
        uc = y1 + rng.normal(scale=0.06)
        y = ys + (uc - ys) * (np.linspace(0, 1, n) ** 1.1)
        ph = np.full(n, phi)
        rho = kafa_rho(ph, y)
        # aşağıda saç düz iner: yarıçap ancak yavaşça içe girer
        r = rho.copy()
        for i in range(1, n):
            r[i] = max(rho[i], r[i - 1] - 0.012)
        t = np.linspace(0, 1, n)
        r = r + ofset + kat_ofset + 0.03 * t - ice_kivir * smoothstep(0.75, 1.0, t)
        dz = dalga * np.sin(y * 9.0 + rng.uniform(0, 2 * pi)) * smoothstep(0.0, 0.3, t)
        phi_d = phi + dz / np.maximum(r, 0.3)
        B = np.stack([r * np.sin(phi_d), y, -0.1 + r * np.cos(phi_d)], 1)
        B[:, 0] += dalga * 0.6 * np.cos(y * 7 + phi) * np.cos(phi) * smoothstep(0, 0.3, t)
        g = gen0 * rng.uniform(0.85, 1.2) * (0.75 + 0.35 * smoothstep(0.0, 0.25, t)) * (1 - sivri * smoothstep(0.55, 1.0, t) ** 1.6)
        k = kal0 * rng.uniform(0.85, 1.15) * (1 - 0.8 * smoothstep(0.6, 1.0, t))
        disa = np.stack([np.sin(phi_d), np.zeros(n), np.cos(phi_d)], 1)
        V, F, Tv, ao = tutam_borusu(B, g, k, disa, m=8)
        o = sum(len(v) for v in Vs)
        Vs.append(V); Fs += [tuple(i + o for i in f) for f in F]; Ts.append(Tv); As.append(ao)
    return np.concatenate(Vs), Fs, np.concatenate(Ts), np.concatenate(As)


def birlestir(*parcalar):
    Vs, Fs, Rs = [], [], []
    for V, F, R in parcalar:
        o = sum(len(v) for v in Vs)
        Vs.append(V); Fs += [tuple(i + o for i in f) for f in F]; Rs.append(R)
    return np.concatenate(Vs), Fs, np.concatenate(Rs)


def boru_parca(V, F, T, ao):
    return V, F, teget_renk(T, ao)


def at_kuyrugu():
    """Tokadan sarkan 9 tutam + toka."""
    k = np.array([[0, 0.40, -0.86], [0, 0.30, -1.20], [0, -0.20, -1.28], [0, -0.85, -1.06]])
    n = 40
    t = np.linspace(0, 1, n)
    B = ((1 - t) ** 3)[:, None] * k[0] + (3 * (1 - t) ** 2 * t)[:, None] * k[1] + (3 * (1 - t) * t ** 2)[:, None] * k[2] + (t ** 3)[:, None] * k[3]
    T = nrm(np.gradient(B, axis=0))
    N1 = nrm(np.cross(T, [1, 0, 0])); N2 = np.cross(T, N1)
    rr = 0.09 + 0.07 * np.sin(np.clip(t / 0.3, 0, 1) * pi / 2) - 0.12 * smoothstep(0.4, 1.0, t)
    rng = np.random.default_rng(11)
    parcalar = []
    for i in range(9):
        a = 2 * pi * i / 9 + 0.3
        rad = (0.55 if i % 2 else 0.85) * np.maximum(rr, 0.02)
        burgu = a + 0.9 * t
        C = B + (rad * np.cos(burgu))[:, None] * N1 + (rad * np.sin(burgu))[:, None] * N2
        C[:, 1] -= rng.uniform(0, 0.08) * smoothstep(0.6, 1, t)
        g = (0.075 + 0.02 * rng.random()) * (1 - 0.85 * smoothstep(0.6, 1.0, t)) * (0.7 + 0.3 * smoothstep(0, 0.2, t))
        kk = 0.05 * (1 - 0.7 * smoothstep(0.6, 1.0, t))
        disa = (np.cos(burgu))[:, None] * N1 + (np.sin(burgu))[:, None] * N2
        V, F, Tv, ao = tutam_borusu(C, g, kk, disa)
        parcalar.append(boru_parca(V, F, Tv, ao))
    # toka
    c = B[2]; Tn = T[2]
    V2 = []
    for i, ang in enumerate(np.linspace(0, 2 * pi, 16, endpoint=False)):
        cc = c + (0.15 * np.cos(ang)) * N1[2] + (0.15 * np.sin(ang)) * N2[2]
        rad = nrm(cc - c)
        V2.append([cc + 0.032 * (math.cos(b) * rad + math.sin(b) * Tn) for b in np.linspace(0, 2 * pi, 8, endpoint=False)])
    V2 = np.array(V2).reshape(-1, 3)
    F2 = [(i * 8 + j, i * 8 + (j + 1) % 8, ((i + 1) % 16) * 8 + (j + 1) % 8, ((i + 1) % 16) * 8 + j) for i in range(16) for j in range(8)]
    r2 = teget_renk(np.tile(Tn, (len(V2), 1)), np.full(len(V2), 0.3))
    parcalar.append((V2, F2, r2))
    return birlestir(*parcalar)


def topuz():
    """Tepede sarmal sarılmış topuz: kalın bir tutamın spirali."""
    c = np.array([0, 1.0, -0.38])
    eks = nrm(np.array([0, 1.0, -0.35]))
    e1 = nrm(np.cross(eks, [1, 0, 0])); e2 = np.cross(eks, e1)
    u = np.linspace(0, 1, 120)
    tur = 2.6
    a = 2 * pi * tur * u
    r = 0.2 * (1 - 0.72 * u)
    h = -0.1 + 0.2 * u ** 0.8
    B = c + (r * np.cos(a))[:, None] * e1 + (r * np.sin(a))[:, None] * e2 + h[:, None] * eks
    g = 0.085 * (1 - 0.4 * u)
    k = 0.075 * (1 - 0.4 * u)
    disa = nrm((B - c) - ((B - c) @ eks)[:, None] * eks + eks * 0.6)
    V, F, Tv, ao = tutam_borusu(B, g, k, disa, m=12)
    return V, F, teget_renk(Tv, ao)


def sac_stilleri():
    """(kod, ad, üretici, kulak_gizle)"""
    S = []
    kisa_h = lambda P: smax(H(P) - (0.035 + 0.11 * smoothstep(0.05, 0.95, P[:, 1]) +
                                    0.075 * g2(P, (0.08, 0.8, 0.5), (0.45, 0.28, 0.5))),
                            sac_cizgisi(P, 0.64, 0.12, -0.5) * 0.8, 0.035)
    S.append(("kisa", "Kısa", lambda: sac_kabugu(kisa_h, akis_tepeden((0.05, 0.62, -0.78)), 0.11, 0.55, 0.13, 0.62, 0.5, tohum=1, oluk=((0.05, 0.62, -0.78), 19), yumusat=1), False))

    def tiras():
        h = lambda P: smax(H(P) - 0.014, sac_cizgisi(P, 0.6, 0.08, -0.45) * 0.8, 0.008)
        rk = r_kafa()
        rh = isin(_SD_TAM, h)
        t = np.nan_to_num(np.where(np.isfinite(rh), rh - rk, -0.03), nan=-0.03)
        t = np.where(t > 0.003, t, -0.006)
        V, F, kul = kabuk_ag(t)
        D = _SD_TAM[kul]
        rng = np.random.default_rng(5)
        ao = 0.8 + 0.2 * rng.random(len(V))               # kısa dipler: hafif benekli
        ao *= 0.75 + 0.25 * smoothstep(0.003, 0.012, t[kul])
        return V, F, teget_renk(teget(D, akis_tepeden((0, 0.6, -0.8))(D)), ao)
    S.append(("tiras", "Tıraş", tiras, False))

    yan_h = lambda P: smax(H(P) - (0.06 + 0.10 * smoothstep(0.25, -0.6, P[:, 0]) * smoothstep(0.0, 0.8, P[:, 1])
                                   + 0.035 * smoothstep(0.3, 0.9, P[:, 1])),
                           sac_cizgisi(P, 0.62, 0.06, -0.5) * 0.8, 0.035)
    S.append(("yan_ayrik", "Yan Ayrık", lambda: sac_kabugu(yan_h, akis_ayrik(0.27, 0.35, 0.15), 0.1, 0.75, 0.12, 0.62, 0.5,
                                                          ayrik=(0.27, 0.035), tohum=2, oluk=((1, 0, 0), 22), yumusat=1), False))
    kiv_h = lambda P: smax(H(P) - 0.13, sac_cizgisi(P, 0.6, 0.0, -0.55) * 0.8, 0.05)
    S.append(("kivircik", "Kıvırcık", lambda: sac_kabugu(kiv_h, bukle=(0.14, 0.09), taban=0.62, tohum=4, yumusat=1), False))

    def dalgali():
        kap = lambda P: smax(H(P) - 0.08, sac_cizgisi(P, 0.58, 0.05, -0.5) * 0.8, 0.04)
        A = sac_kabugu(kap, akis_ayrik(0.0, 0.8, 0.1), 0.1, 0.8, 0.12, 0.65, 0.45, tohum=5, oluk=((1, 0, 0), 22), yumusat=1)
        phis = np.concatenate([np.linspace(1.12, 5.16, 26), [1.0, -1.0]])
        B = boru_parca(*uzun_tutamlar(phis, 0.42, -1.0, 0.19, 0.06, tohum=6, dalga=0.035, ofset=0.07))
        phis2 = np.linspace(1.35, 4.93, 18)
        C = boru_parca(*uzun_tutamlar(phis2, 0.5, -0.92, 0.19, 0.06, tohum=7, dalga=0.04, ofset=0.025))
        return birlestir(A, B, C)
    S.append(("dalgali", "Dalgalı", dalgali, True))

    def uzun():
        kap = lambda P: smax(H(P) - 0.07, sac_cizgisi(P, 0.6, 0.05, -0.5) * 0.8, 0.04)
        A = sac_kabugu(kap, akis_ayrik(0.0, 1.0, 0.05), 0.1, 0.9, 0.12, 0.65, 0.45, tohum=8, oluk=((1, 0, 0), 22), yumusat=1)
        phis = np.concatenate([np.linspace(1.1, 5.18, 30), [0.98, -0.98, 1.04, -1.04]])
        B = boru_parca(*uzun_tutamlar(phis, 0.42, -1.45, 0.19, 0.055, tohum=9, ofset=0.07))
        phis2 = np.linspace(1.3, 4.98, 22)
        C = boru_parca(*uzun_tutamlar(phis2, 0.5, -1.35, 0.19, 0.055, tohum=10, ofset=0.025))
        return birlestir(A, B, C)
    S.append(("uzun", "Uzun Düz", uzun, True))

    def kakul():
        kap = lambda P: smax(H(P) - 0.09, sac_cizgisi(P, 0.30, 0.05, -0.5) * 0.8, 0.03)
        A = sac_kabugu(kap, akis_tepeden((0, 0.72, -0.69)), 0.1, 0.75, 0.11, 0.62, 0.5, tohum=11, oluk=((0, 0.72, -0.69), 20), yumusat=1)
        phis = np.concatenate([np.linspace(1.0, 5.28, 28)])
        B = boru_parca(*uzun_tutamlar(phis, 0.45, -0.7, 0.18, 0.06, tohum=12, ofset=0.07, ice_kivir=0.06))
        return birlestir(A, B)
    S.append(("kakul", "Kâküllü Kısa", kakul, True))

    def atk():
        kap = lambda P: smax(H(P) - 0.055, sac_cizgisi(P, 0.6, 0.06, -0.48) * 0.8, 0.03)
        A = sac_kabugu(kap, akis_tepeye((0, 0.42, -0.9)), 0.1, 0.9, 0.11, 0.65, 0.4, tohum=13, oluk=((0, 0.42, -0.9), 26), yumusat=1)
        return birlestir(A, at_kuyrugu())
    S.append(("atkuyrugu", "At Kuyruğu", atk, False))

    def tpz():
        kap = lambda P: smax(H(P) - 0.055, sac_cizgisi(P, 0.6, 0.06, -0.48) * 0.8, 0.03)
        A = sac_kabugu(kap, akis_tepeye((0, 0.94, -0.34)), 0.1, 0.9, 0.11, 0.65, 0.4, tohum=14, oluk=((0, 0.94, -0.34), 26), yumusat=1)
        return birlestir(A, topuz())
    S.append(("topuz", "Topuz", tpz, False))
    afro_h = lambda P: smax(smin(H(P) - 0.26, sd_elips(P, (0, 0.33, -0.1), (1.22, 1.10, 1.18)), 0.2),
                            sac_cizgisi(P, 0.56, -0.12, -0.62) * 0.8, 0.08)
    S.append(("afro", "Afro", lambda: sac_kabugu(afro_h, bukle=(0.17, 0.12), taban=0.75, tohum=15, yumusat=1), True))
    return S


def saclar_olustur():
    liste = []
    for kod, ad, uretici, kulak in sac_stilleri():
        V, F, ren = uretici()
        nesne("sac_" + kod, V, F, ren, duzelt=kod in ("atkuyrugu", "topuz", "dalgali", "uzun", "kakul"))
        parlak = {"afro": 0.07, "kivircik": 0.12, "tiras": 0.12}.get(kod, 0.6)
        liste.append(dict(kod=kod, ad=ad, nesne="sac_" + kod, kulakGizle=kulak, parlak=parlak))
    return liste


# ════════════════════════ Gövde ve kıyafet ════════════════════════
KIYAFETLER = [("tisort", "Tişört"), ("ceket", "Ceket ve Gömlek"), ("balikci", "Balıkçı Yaka"), ("kapusonlu", "Kapüşonlu")]


def govde_kesit(y):
    """y yüksekliğinde gövdenin yarı genişliği, yarı derinliği ve merkez z'si (omuzlar yuvarlak)."""
    t = np.clip((-1.2 - y) / 0.42, 0, 1)
    w = 0.42 + 0.78 * np.sqrt(1 - (1 - t) ** 2.4)
    d = 0.34 + 0.16 * np.sqrt(t)
    return w, d, -0.14 + 0.02 * t


def govde_agi(y_ust=-1.18, y_alt=-2.25, nr=34, na=72, us=3.2):
    ys = y_ust + (y_alt - y_ust) * np.linspace(0, 1, nr) ** 1.25
    a = np.linspace(-pi, pi, na, endpoint=False)
    V = []
    for y in ys:
        w, d, zc = govde_kesit(y)
        c, s_ = np.cos(a), np.sin(a)
        x = w * np.sign(s_) * np.abs(s_) ** (2 / us)
        z = zc + d * np.sign(c) * np.abs(c) ** (2 / us)
        V.append(np.stack([x, np.full(na, y), z], 1))
    V = np.concatenate(V)
    F = izgara_yuz(nr, na)
    return V, F, ys


def yonlendir_f(V, F, merkez_f):
    """Her yüzü, merkez_f(ağırlık merkezi) noktasından dışa bakacak şekilde çevir."""
    out = []
    for f in F:
        p = V[list(f)]
        n = np.cross(p[1] - p[0], p[2] - p[0])
        if len(f) == 4:
            n = n + np.cross(p[2] - p[0], p[3] - p[0])
        c = p.mean(0)
        if np.dot(n, c - merkez_f(c)) < 0:
            f = tuple(reversed(f))
        out.append(tuple(f))
    return out


def halka_merkez(r, yy, zc, zo=0.92):
    def f(c):
        a = math.atan2(c[0], (c[2] - zc) / zo)
        return np.array([r * math.sin(a), yy, zc + r * zo * math.cos(a)])
    return f


def yaka_boru(merkez_y, r, kal, zc=-0.12, na=72, m=10, ry=None):
    a = np.linspace(-pi, pi, na, endpoint=False)
    egri = np.stack([r * np.sin(a), np.full(na, merkez_y), zc + r * 0.92 * np.cos(a)], 1)
    V, F = boru(egri, kal, m, True, ref=(0, 1.0, 0))
    if ry is not None:
        V[:, 1] = merkez_y + (V[:, 1] - merkez_y) * ry
    return V, yonlendir_f(V, F, halka_merkez(r, merkez_y, zc))


def govdeler_olustur():
    liste = []
    for kod, ad in KIYAFETLER:
        V, F, ys = govde_agi()
        F = yonlendir_f(V, F, lambda c: np.array([0, c[1], -0.14]))
        n = len(V)
        y = V[:, 1]
        # kumaş kırışıkları: omuzdan koltuk altına hafif yumuşak dalgalar
        aci = np.arctan2(V[:, 0], V[:, 2] + 0.14)
        V[:, 0] += 0.012 * np.sin(aci * 5 + y * 6) * smoothstep(-1.2, -1.7, y) * np.sign(V[:, 0])
        sh = 0.72 + 0.28 * smoothstep(-1.22, -1.5, y)         # yaka çevresi gölgeli (başın gölgesi)
        gom = np.zeros(len(V))                                 # R: gömlek maskesi (ceket)
        parcalar = [(V, F, sh)]
        maskeler = [gom]
        if kod == "ceket":
            # V yaka: içte gömlek, kenarında kalkık yaka (klapa), üstte gömlek yakası
            on = smoothstep(-0.05, 0.12, V[:, 2] + 0.14)
            vy = np.clip((y + 1.95) / 0.75, 0, 1)                  # 0 altta, 1 yakada
            kenar = 0.015 + 0.30 * vy ** 1.3
            ax = np.abs(V[:, 0])
            gom[:] = smoothstep(kenar + 0.012, kenar - 0.012, ax) * on
            klapa = np.exp(-((ax - kenar - 0.06) / 0.05) ** 2) * on * smoothstep(-1.95, -1.6, y)
            radyal = nrm(np.stack([V[:, 0], np.zeros(len(V)), V[:, 2] + 0.14], 1))
            V[:] = V + radyal * (0.028 * klapa)[:, None]
            sh *= 1 - 0.25 * np.exp(-((ax - kenar - 0.005) / 0.012) ** 2) * on      # klapa altı gölge
            Vy, Fy = yaka_boru(-1.17, 0.40, 0.03, ry=1.6)
            parcalar.append((Vy, Fy, np.full(len(Vy), 0.9))); maskeler.append(np.ones(len(Vy)))
            # düğmeler
            for by in (-1.62, -1.85):
                Vb, Fb = kure_kapak(lambda t_: 1.0, 0, pi, 6, 10)
                Vb = Vb * np.array([0.022, 0.022, 0.01]) + np.array([0.0, by, 0.0])
                zz = -0.14 + govde_kesit(by)[1] + 0.01
                Vb[:, 2] += zz
                Fb = yonlendir(Vb, Fb, np.array([0, by, zz]))
                parcalar.append((Vb, Fb, np.full(len(Vb), 0.55))); maskeler.append(np.zeros(len(Vb)))
        elif kod == "tisort":
            Vy, Fy = yaka_boru(-1.19, 0.415, 0.03, ry=1.25)
            parcalar.append((Vy, Fy, np.full(len(Vy), 0.82))); maskeler.append(np.zeros(len(Vy)))
        elif kod == "balikci":
            # boyunu saran katlanmış yaka: üst üste iki kalın halka + aralarında örgü
            for yy, rr, kk in ((-1.19, 0.45, 0.06), (-1.08, 0.425, 0.055), (-0.98, 0.41, 0.05)):
                Vy, Fy = yaka_boru(yy, rr, kk)
                Vy[:, 0] += 0.004 * np.sin(np.arctan2(Vy[:, 0], Vy[:, 2] + 0.12) * 40)
                parcalar.append((Vy, Fy, np.full(len(Vy), 0.9 if yy > -1.0 else 0.8))); maskeler.append(np.zeros(len(Vy)))
        else:
            Vy, Fy = yaka_boru(-1.2, 0.44, 0.045, ry=1.2)
            parcalar.append((Vy, Fy, np.full(len(Vy), 0.85))); maskeler.append(np.zeros(len(Vy)))
            # başlık (kapüşon) ensede toplanmış kalın kumaş
            Vk, Fk = kure_kapak(lambda t: 1.0, 0, pi, 16, 32)
            Vk = Vk[:, [0, 2, 1]] * np.array([1, 1, -1])
            Vk = Vk * np.array([0.62, 0.30, 0.30]) + np.array([0, -1.22, -0.55])
            Vk[:, 2] -= 0.12 * smoothstep(-1.22, -0.94, Vk[:, 1])
            Fk = yonlendir(Vk, Fk, np.array([0, -1.22, -0.55]))
            parcalar.append((Vk, Fk, 0.7 + 0.3 * smoothstep(-1.2, -0.8, Vk[:, 1]))); maskeler.append(np.zeros(len(Vk)))
            # ip uçları
            for sx in (-1, 1):
                ip = np.stack([np.full(14, sx * 0.13), np.linspace(-1.24, -1.65, 14), np.full(14, 0.24) + np.linspace(0, 0.02, 14)], 1)
                Vi, Fi = boru(ip, 0.014, 8, False, ref=(1.0, 0, 0))
                Fi = yonlendir_f(Vi, Fi, lambda c, sx=sx: np.array([sx * 0.13, c[1], 0.24]))
                parcalar.append((Vi, Fi, np.full(len(Vi), 0.95))); maskeler.append(np.zeros(len(Vi)))
        Vs, Fs, Ss = [], [], []
        for Vp, Fp, sp in parcalar:
            o = sum(len(v) for v in Vs)
            Vs.append(Vp); Fs += [tuple(int(i) + o for i in f) for f in Fp]; Ss.append(sp)
        V = np.concatenate(Vs); sh = np.concatenate(Ss)
        ren = np.ones((len(V), 4)); ren[:, 0] = np.concatenate(maskeler)
        ren[:, 1] = smoothstep(-2.25, -1.95, V[:, 1])            # G: aşağıda yumuşakça kaybolur
        ren[:, 2] = sh
        nesne("govde_" + kod, V, Fs, ren)
        liste.append(dict(kod=kod, ad=ad, nesne="govde_" + kod))
    return liste


# ════════════════════════ Sakal ════════════════════════
SAKALLAR = [("kirli", "Kirli Sakal"), ("biyik", "Bıyık"), ("keci", "Keçi Sakalı"), ("kisa", "Kısa Sakal"), ("tam", "Tam Sakal")]


def sakal_kalinlik(kod, P, s_par, kal):
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    dudak_disi = smoothstep(kal + 0.012, kal + 0.04, s_par)
    burun_disi = 1 - g2(P, (0, -0.17, BURUN_UC[2]), (0.14, 0.13, 0.25))
    onde = smoothstep(-0.35, 0.0, z)
    biyik = g2(P, (0, M[1] + 0.085, M[2]), (0.24, 0.05, 0.4)) * smoothstep(M[1] + 0.02, M[1] + 0.05, y)
    # sakal çizgisi: favoriden (kulak önü) ağız köşesine doğru inen eğri
    ax_ = np.clip(np.abs(x) / 0.86, 0, 1)
    yanak_cizgi = (-0.2 - 0.45 * (1 - ax_) ** 1.0) - y           # >0: çizginin altı
    alt_bolge = smoothstep(0.0, 0.07, yanak_cizgi) * onde
    favori = g2(P, (0.80, -0.05, 0.08), (0.1, 0.2, 0.15)) + g2(P, (-0.80, -0.05, 0.08), (0.1, 0.2, 0.15))
    if kod == "kirli":
        t = 0.007 * np.clip(alt_bolge + favori + biyik * 1.5, 0, 1)
    elif kod == "biyik":
        t = 0.038 * np.clip(biyik * 1.6, 0, 1) ** 0.8
    elif kod == "keci":
        cene = g2(P, (0, M[1] - 0.2, M[2] - 0.05), (0.11, 0.15, 0.35)) * smoothstep(-1.05, -0.9, y)
        kenar = sum(g2(P, (s * (W_AGIZ + 0.02), M[1] - 0.04, M[2]), (0.045, 0.09, 0.3)) for s in (1, -1))
        t = 0.028 * np.clip(cene * 1.4 + biyik * 1.2 + kenar * 0.8, 0, 1) ** 0.8
    elif kod == "kisa":
        t = 0.028 * np.clip(alt_bolge + favori + biyik * 1.3, 0, 1)
    else:
        cene = g2(P, (0, -0.9, 0.36), (0.33, 0.22, 0.5))
        t = (0.06 + 0.03 * cene) * np.clip(alt_bolge + favori + biyik * 1.3, 0, 1) + 0.03 * cene * alt_bolge
    t = t * dudak_disi * burun_disi
    return t


def sakallar_olustur(kV, kF, klw, kdlk, b):
    n_dis = b["n_dis"]
    P = kV[:n_dis]
    N = egim(kafa_sdf, P)
    liste = []
    for kod, ad in SAKALLAR:
        t = sakal_kalinlik(kod, P, b["s"][:n_dis], b["kal"][:n_dis])
        if kod in ("tam", "kisa"):
            t = t + 0.008 * gurultu(P, 30) * smoothstep(0.012, 0.035, t)
        F = [f for f in kF if max(f) < n_dis and t[list(f)].max() > 0.002]
        kul = sorted(set(i for f in F for i in f))
        yeni = -np.ones(n_dis, int); yeni[kul] = np.arange(len(kul))
        V = P[kul] + N[kul] * (t[kul] - 0.003)[:, None]
        F = yonlendir(V, [tuple(yeni[i] for i in f) for f in F], np.zeros(3))
        asagi = teget(N[kul], np.tile([0, -1.0, 0.25], (len(V), 1)))
        ren = teget_renk(asagi, 0.7 + 0.3 * smoothstep(0, 0.03, t[kul]))
        ob = nesne("sakal_" + kod, V, F, ren)
        anahtarlar(ob, KAFA_ANAHTAR, alanlar(V, klw[kul], kdlk[kul]))
        liste.append(dict(kod=kod, ad=ad, nesne="sakal_" + kod))
    return liste


# ════════════════════════ Gözlükler ════════════════════════
def boru(egri, r, m=10, kapali=True, ref=(0, 0, 1.0)):
    n = len(egri)
    T = nrm(np.roll(egri, -1, 0) - np.roll(egri, 1, 0)) if kapali else nrm(np.gradient(egri, axis=0))
    ref = np.array(ref, float)
    N1 = nrm(np.cross(T, ref) + 1e-9); N2 = np.cross(T, N1)
    a = np.linspace(0, 2 * pi, m, endpoint=False)
    V = np.concatenate([egri[i] + (r * np.cos(a))[:, None] * N1[i] + (r * np.sin(a))[:, None] * N2[i] for i in range(n)])
    F = []
    for i in range(n if kapali else n - 1):
        i2 = (i + 1) % n
        for j in range(m):
            j2 = (j + 1) % m
            F.append((i * m + j, i * m + j2, i2 * m + j2, i2 * m + j))
    if not kapali:
        for uc, c in ((0, egri[0]), (n - 1, egri[-1])):
            o = len(V); V = np.concatenate([V, [c]])
            F += [(uc * m + j, uc * m + (j + 1) % m, o) for j in range(m)]
    return V, F


def mercek_egrisi(stil, n=72):
    t = np.linspace(0, 2 * pi, n, endpoint=False)
    c, s = np.cos(t), np.sin(t)
    if stil == "yuvarlak":
        u, v = 0.205 * c, 0.205 * s
    elif stil in ("koseli", "kalin"):
        e = 2 / 5
        u = 0.25 * np.sign(c) * np.abs(c) ** e
        v = 0.185 * np.sign(s) * np.abs(s) ** e
    elif stil == "gunes":
        u = 0.25 * c
        v = np.where(s > 0, 0.15 * s, 0.235 * s) + 0.02 - 0.03 * c * (s < 0)
    else:  # kedi
        e = 2 / 3.2
        u = 0.25 * np.sign(c) * np.abs(c) ** e
        v = 0.17 * np.sign(s) * np.abs(s) ** e + 0.075 * np.clip(c, 0, 1) ** 2 * np.clip(s + 0.3, 0, 1)
    return u, v


GOZLUKLER = [("yuvarlak", "Yuvarlak", 0.011, 0.10), ("koseli", "Köşeli", 0.012, 0.10), ("kalin", "Kalın Çerçeve", 0.026, 0.10),
             ("gunes", "Pilot Güneş", 0.009, 0.85), ("kedi", "Kedi Gözü", 0.016, 0.12)]


def gozlukler_olustur():
    zL = GOZ_Z + RL + 0.07
    liste = []
    for kod, ad, kal, koyu in GOZLUKLER:
        Vs, Fs, Ls, LF = [], [], [], []
        ic_noktalar = {}
        for s in (1, -1):
            u, v = mercek_egrisi(kod)
            u = u * s
            yaw = s * math.radians(9)
            c = np.array([s * GOZ_X, GOZ_Y + 0.005, zL])
            x = c[0] + u * math.cos(yaw)
            z = c[2] - u * math.sin(yaw) * 1.0 - 0.015 * (u / 0.22) ** 2
            y = c[1] + v
            egri = np.stack([x, y, z], 1)
            V, F = boru(egri, kal, 10, True)
            o = sum(len(a) for a in Vs); Vs.append(V); Fs += [tuple(i + o for i in f) for f in F]
            # mercek
            mc = egri.mean(0) + np.array([0, 0, -0.004])
            LV = np.concatenate([[mc], egri + (mc - egri) * 0.02 + np.array([0, 0, -0.004])])
            o2 = sum(len(a) for a in Ls); Ls.append(LV)
            nn = len(egri)
            LF += [(o2, o2 + 1 + j, o2 + 1 + (j + 1) % nn) for j in range(nn)]
            ic = np.argmin(egri[:, 0] * s)
            dis = np.argmax(egri[:, 0] * s)
            ic_noktalar[s] = egri[ic]
            # sap
            d0 = egri[dis] + np.array([0, 0.03, 0])
            sap = np.array([d0, d0 + np.array([s * 0.06, 0.0, -0.08]), [s * 0.93, GOZ_Y + 0.03, -0.05], [s * 0.94, GOZ_Y - 0.02, -0.35]])
            tt = np.linspace(0, 1, 24)
            S = np.array([np.interp(tt, np.linspace(0, 1, 4), sap[:, i]) for i in range(3)]).T
            V, F = boru(S, kal * 0.75, 8, False)
            o = sum(len(a) for a in Vs); Vs.append(V); Fs += [tuple(i + o for i in f) for f in F]
        # köprü
        a, b2 = ic_noktalar[1], ic_noktalar[-1]
        tt = np.linspace(0, 1, 20)
        orta = (a + b2) / 2 + np.array([0, 0.05, 0.015])
        K = ((1 - tt) ** 2)[:, None] * a + (2 * (1 - tt) * tt)[:, None] * orta + (tt ** 2)[:, None] * b2
        V, F = boru(K, kal * 0.8, 8, False)
        o = sum(len(a) for a in Vs); Vs.append(V); Fs += [tuple(i + o for i in f) for f in F]
        V = np.concatenate(Vs)
        nesne("gozluk_" + kod, V, Fs, None, duzelt=True)
        LV = np.concatenate(Ls)
        nesne("gozluk_" + kod + "_cam", LV, yonlendir(LV, LF, np.array([0, 0, 0.0])), None)
        liste.append(dict(kod=kod, ad=ad, nesne="gozluk_" + kod, cam="gozluk_" + kod + "_cam", koyuluk=koyu))
    return liste


# ════════════════════════ Başlıklar ════════════════════════
def tornala(profil, n=72, egik=None):
    """(r, y) profili Y ekseni etrafında döndür. egik(açı, r, y) → dy."""
    a = np.linspace(-pi, pi, n, endpoint=False)
    V = []
    for (r, y) in profil:
        dy = egik(a, r, y) if egik else 0
        V.append(np.stack([r * np.sin(a), y + dy * np.ones(n), r * np.cos(a)], 1))
    V = np.concatenate(V)
    F = izgara_yuz(len(profil), n)
    return V, F


def basliklar_olustur():
    liste = []
    # Bere
    def bere(P):
        d = smax(H(P) - 0.17 - 0.12 * smoothstep(0.2, 1.0, P[:, 1]), sac_cizgisi(P, 0.43, 0.10, -0.12) * 0.8, 0.03)
        kat = smoothstep(0.2, 0.0, -sac_cizgisi(P, 0.43, 0.10, -0.12))
        d = d - 0.03 * kat
        d = smin(d, sd_kure(P, (0, 1.46, -0.12), 0.16) - 0.012 * gurultu(P, 40), 0.03)
        return d
    seritli = lambda P: -0.006 * (0.5 + 0.5 * np.cos(np.arctan2(P[:, 0], P[:, 2]) * 46)) * smoothstep(0.22, 0.05, -sac_cizgisi(P, 0.43, 0.10, -0.12))
    V, F, ren = yukseklik_kabugu("baslik_bere", bere, seritli)
    nesne("baslik_bere", V, F, ren)
    liste.append(dict(kod="bere", ad="Bere", nesne="baslik_bere", sacGizle=["afro", "topuz", "kivircik"]))
    # Kep
    def kep(P):
        return smax(H(P) - 0.13 - 0.13 * smoothstep(0.2, 1.0, P[:, 1]), sac_cizgisi(P, 0.5, 0.18, 0.0) * 0.8, 0.02)
    def kep_dikis(P):
        return meridyen_oluk(6, 0.006, (0, 1, 0))(P)
    V, F, ren = yukseklik_kabugu("baslik_kep", kep, kep_dikis)
    # siperlik
    ns, nt = 12, 52
    amax = 1.05
    ang = np.linspace(-amax, amax, nt)
    sv = np.linspace(0, 1, ns) ** 0.85
    y0 = 0.5
    ic_r = np.array([isin(np.array([[math.sin(a) * 0.9, 0.0, math.cos(a) * 0.9]]) * 1.0 + 0.0, lambda P: H(P + np.array([0, y0, 0])) - 0.13)[0] for a in ang])
    boy = 0.56 * np.clip(1 - (ang / amax) ** 2, 0, 1) ** 0.45          # yuvarlak dış çizgi
    top, alt_ = [], []
    for si in sv:
        rr = ic_r * 0.985 + si * boy
        yy = y0 + 0.005 - 0.075 * si ** 1.4 - 0.06 * (ang / amax) ** 2 * si
        p = np.stack([rr * np.sin(ang), yy, rr * np.cos(ang)], 1)
        kal = 0.028 - 0.014 * si
        top.append(p); alt_.append(p - np.array([0, kal, 0]))
    T = np.concatenate(top); A_ = np.concatenate(alt_)
    o = len(V)
    VV = np.concatenate([T, A_])
    FF = izgara_yuz(ns, nt, kapali=False) + [tuple(i + ns * nt for i in reversed(f)) for f in izgara_yuz(ns, nt, kapali=False)]
    # kenarlar
    kenar = [(i, 0) for i in range(ns)] + [(ns - 1, j) for j in range(nt)] + [(i, nt - 1) for i in reversed(range(ns))]
    for (i1, j1), (i2, j2) in zip(kenar[:-1], kenar[1:]):
        a1, a2 = i1 * nt + j1, i2 * nt + j2
        FF.append((a1, a2, a2 + ns * nt, a1 + ns * nt))
    V = np.concatenate([V, VV]); F = list(F) + [tuple(i + o for i in f) for f in FF]
    r2 = np.ones((len(VV), 4)); r2[:, 0] = 0; r2[:, 1] = 0; r2[:, 2] = 0.9
    ren = np.concatenate([ren, r2])
    # düğme
    o = len(V)
    Vb, Fb = kure_kapak(lambda t: 1.0, 0, pi, 6, 12)
    Vb = Vb[:, [0, 2, 1]] * np.array([0.04, 0.02, 0.04]) + np.array([0, isin(np.array([[0, 1.0, 0]]), kep)[0], 0])
    V = np.concatenate([V, Vb]); F = F + [tuple(i + o for i in f) for f in Fb]
    ren = np.concatenate([ren, np.ones((len(Vb), 4))])
    nesne("baslik_kep", V, F, ren, duzelt=True)
    liste.append(dict(kod="kep", ad="Kep", nesne="baslik_kep", sacGizle=["afro", "topuz", "kivircik"]))
    # Fötr şapka (tornalama)
    prof = [(0.0, 1.22), (0.25, 1.235), (0.52, 1.24), (0.80, 1.20), (0.92, 1.10), (0.96, 0.85), (0.985, 0.52), (1.0, 0.45),
            (1.2, 0.43), (1.36, 0.44), (1.43, 0.425), (1.43, 0.405), (1.35, 0.415), (1.2, 0.405), (0.98, 0.42), (0.9, 0.44), (0.88, 0.7), (0.80, 1.0), (0.0, 1.05)]
    def kenar_kalk(a, r, y):
        return 0.11 * np.sin(a) ** 2 * smoothstep(1.05, 1.43, r) - 0.05 * np.cos(a) ** 2 * smoothstep(1.05, 1.43, r) * (np.cos(a) > 0)
    V, F = tornala(prof, 80, kenar_kalk)
    # üstte çukur
    V[:, 1] -= 0.06 * np.exp(-((V[:, 0]) / 0.18) ** 2) * smoothstep(0.85, 1.2, V[:, 1]) * (np.abs(V[:, 2]) < 0.6)
    V[:, 1] = np.where(V[:, 1] > 0.44, 0.44 + (V[:, 1] - 0.44) * 1.3, V[:, 1])
    V[:, [0, 2]] *= 1.04
    V = V + np.array([0, -0.02, -0.06])
    sh = np.ones(len(V))
    yv = V[:, 1]; rv = np.sqrt(V[:, 0] ** 2 + (V[:, 2] + 0.06) ** 2)
    sh[(yv > 0.43) & (yv < 0.6) & (rv > 0.9) & (rv < 1.02)] = 0.32      # kurdele
    ren = np.ones((len(V), 4)); ren[:, 0] = 0; ren[:, 1] = 0; ren[:, 2] = sh
    nesne("baslik_sapka", V, F, ren, duzelt=True)
    liste.append(dict(kod="sapka", ad="Fötr Şapka", nesne="baslik_sapka", sacGizle=["afro", "topuz", "kivircik"]))
    # Başörtüsü
    def ortu(P):
        rr = 0.6 + 0.42 * smoothstep(-0.55, -1.6, P[:, 1])
        q = np.sqrt((P[:, 0] / rr) ** 2 + ((P[:, 2] + 0.06) / (rr * 0.92)) ** 2) - 1
        dr = smax(q * rr * 0.9, smax(P[:, 1] + 0.25, -(P[:, 1] + 1.62), 0.05), 0.06)
        return smin(H(P) - 0.075 - 0.02 * smoothstep(0.3, 1.0, P[:, 1]), dr, 0.18)
    def yuz_acik(D):
        yaw = np.arctan2(D[:, 0], D[:, 2])
        pit = np.arcsin(np.clip(D[:, 1], -1, 1)) + 0.2
        ey = np.where(pit > 0, 0.70, 1.02)
        return ((yaw / 0.64) ** 2 + (pit / ey) ** 2 < 1) & (D[:, 2] > 0)
    def kivrim(P):
        return 0.012 * np.sin(np.arctan2(P[:, 0], P[:, 2]) * 7 + P[:, 1] * 3) * smoothstep(-0.4, -1.4, P[:, 1])
    V, F, ren = yukseklik_kabugu("baslik_basortusu", ortu, kivrim, yuz_maske=yuz_acik, yumusat=4)
    nesne("baslik_basortusu", V, F, ren)
    liste.append(dict(kod="basortusu", ad="Başörtüsü", nesne="baslik_basortusu", sacGizle=["*"], kulakGizle=True, boyunGizle=True))
    return liste


# ════════════════════════ Ortam kapanması (AO) pişirme ════════════════════════
def ao_pisir(hedef, gorunur, alan_kanal=2, mesafe=0.35, ornek=48):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.device = 'CPU'
    sc.cycles.samples = ornek
    sc.render.bake.target = 'VERTEX_COLORS'
    if sc.world is None:
        sc.world = bpy.data.worlds.new("dunya")
    sc.world.light_settings.distance = mesafe
    for ob in TUM.values():
        ob.hide_render = ob.name not in gorunur and ob.name != hedef
    ob = TUM[hedef]
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    me = ob.data
    ana = me.color_attributes["Renk"]
    ao = me.color_attributes.new("AO", 'FLOAT_COLOR', 'POINT')
    me.color_attributes.active_color = ao
    if not me.materials:
        m = bpy.data.materials.get("ao_malz") or bpy.data.materials.new("ao_malz")
        me.materials.append(m)
    try:
        bpy.ops.object.bake(type='AO')
        a = np.zeros(len(me.vertices) * 4, np.float32)
        ao.data.foreach_get("color", a)
        a = a.reshape(-1, 4)[:, 0]
        r = np.zeros(len(me.vertices) * 4, np.float32)
        ana.data.foreach_get("color", r)
        r = r.reshape(-1, 4)
        if alan_kanal == "gri":
            r[:, :3] *= (0.35 + 0.65 * a)[:, None]
        else:
            r[:, alan_kanal] *= (0.25 + 0.75 * a)
        ana.data.foreach_set("color", r.ravel())
    except Exception as e:
        print("AO pişirilemedi:", hedef, e)
    me.color_attributes.remove(me.color_attributes["AO"])
    me.color_attributes.active_color = me.color_attributes["Renk"]
    me.materials.clear()


# ════════════════════════ Paket (.npz, angora/memoji3b.py okur) ════════════════════════
def b2q(B):
    return np.stack([B[:, 0], B[:, 2], -B[:, 1]], 1)


def normaller(V, T):
    a, b, c = V[T[:, 0]], V[T[:, 1]], V[T[:, 2]]
    fn = np.cross(b - a, c - a)
    n = np.zeros_like(V)
    for k in range(3):
        np.add.at(n, T[:, k], fn)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)


def dikis_kaynak(V, N):
    """UV dikişinde bölünmüş (aynı konumdaki) köşelerin normallerini ortala: dikişte ışık kırılmasın."""
    k = np.round(V * 20000).astype(np.int64)
    _, ters, say = np.unique(k, axis=0, return_inverse=True, return_counts=True)
    ters = ters.ravel()
    if (say > 1).sum() == 0:
        return N
    top = np.zeros((len(say), 3)); np.add.at(top, ters, N)
    top = top[ters]
    return top / np.maximum(np.linalg.norm(top, axis=1, keepdims=True), 1e-12)


def paket_yaz(yol):
    z = {}
    for ad, ob in TUM.items():
        me = ob.data
        nv = len(me.vertices)
        co = np.zeros(nv * 3, np.float32); me.vertices.foreach_get("co", co)
        V = b2q(co.reshape(-1, 3))
        me.calc_loop_triangles()
        T = np.zeros(len(me.loop_triangles) * 3, np.int64); me.loop_triangles.foreach_get("vertices", T)
        T = T.reshape(-1, 3)
        # Blender yüz yönü q2b dönüşümünde korunur (dönme, yansıma değil)
        N = normaller(V, T)
        N = dikis_kaynak(V, N)
        c = np.zeros(nv * 4, np.float32); me.color_attributes["Renk"].data.foreach_get("color", c)
        z[ad + "/v"] = V.astype(np.float32)
        z[ad + "/n"] = N.astype(np.float32)
        z[ad + "/c"] = np.clip(c.reshape(-1, 4) * 255 + 0.5, 0, 255).astype(np.uint8)
        z[ad + "/i"] = T.astype(np.uint32).ravel()
        ek = EK.get(ad, {})
        if "u" in ek:
            z[ad + "/u"] = np.asarray(ek["u"], np.float32)
        if "b" in ek:
            z[ad + "/b"] = np.asarray(ek["b"], np.float16)
        if me.shape_keys:
            adlar = []
            for j, kb in enumerate(me.shape_keys.key_blocks[1:]):
                kc = np.zeros(nv * 3, np.float32); kb.data.foreach_get("co", kc)
                Vk = b2q(kc.reshape(-1, 3))
                dp = Vk - V
                dn = dikis_kaynak(Vk, normaller(Vk, T)) - N
                sec = np.where((np.abs(dp).max(1) > 1e-5) | (np.abs(dn).max(1) > 1e-3))[0]
                z["%s/d%di" % (ad, j)] = sec.astype(np.uint32)
                z["%s/d%dp" % (ad, j)] = dp[sec].astype(np.float16)
                z["%s/d%dn" % (ad, j)] = dn[sec].astype(np.float16)
                adlar.append(kb.name)
            z[ad + "/k"] = np.array(adlar)
    np.savez_compressed(yol, **z)


# ════════════════════════ Ana akış ════════════════════════
def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    kV, kF, klw, kdlk, b = kafa_olustur()
    boyun_olustur()
    gozler_olustur()
    kapaklar_olustur()
    agiz_ici_olustur()
    kulaklar_olustur()
    kaslar_olustur()
    saclar = saclar_olustur()
    sakallar = sakallar_olustur(kV, kF, klw, kdlk, b)
    gozlukler = gozlukler_olustur()
    basliklar = basliklar_olustur()
    govdeler = govdeler_olustur()

    if "--aosuz" not in sys.argv:
        yuz = ["bas", "boyun", "kulak_normal_L", "kulak_normal_R", "kapak_ust_L", "kapak_ust_R", "kapak_alt_L", "kapak_alt_R",
               "goz_ak_L", "goz_ak_R", "agiz_ici", "dis_ust", "dis_alt", "dil"]
        for h in ("bas", "boyun", "kapak_ust_L", "kapak_ust_R", "kapak_alt_L", "kapak_alt_R"):
            ao_pisir(h, yuz, 2, 0.3 if h == "bas" else 0.2)
        for kod, *_ in KULAKLAR:
            for s in "LR":
                ao_pisir("kulak_%s_%s" % (kod, s), ["bas"], 2, 0.15)
        for s in saclar:
            ao_pisir(s["nesne"], ["bas", "kulak_normal_L", "kulak_normal_R"], 2, 0.25)
        for s in basliklar:
            ao_pisir(s["nesne"], ["bas", "kulak_normal_L", "kulak_normal_R"], 2, 0.25)
        for s in sakallar:
            ao_pisir(s["nesne"], ["bas"], 2, 0.1)

    paket_yaz(os.path.join(CIKTI, "memoji3b.npz"))
    for ob in TUM.values():
        ob.hide_render = False
        ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(CIKTI, "memoji3b.glb"), export_format='GLB', use_selection=True,
                              export_morph=True, export_morph_normal=True, export_vertex_color='ACTIVE',
                              export_materials='NONE', export_yup=True, export_apply=False)
    # ── QML verisi ──
    veri = dict(
        gozler={("L" if s > 0 else "R"): [round(float(c), 5) for c in E] for s, E in GOZLER.items()},
        RE=RE, RL=RL,
        agiz=[round(float(c), 5) for c in M],
        anahtarKafa=KAFA_ANAHTAR, anahtarKas=KAS_ANAHTAR, anahtarCene=CENE_ANAHTAR,
        saclar=saclar, kaslar=[dict(kod=k, ad=a) for k, a, _ in KASLAR], sakallar=sakallar,
        gozlukler=gozlukler, basliklar=basliklar, kiyafetler=govdeler, kulaklar=[dict(kod=k, ad=a) for k, a, *_ in KULAKLAR],
    )
    with open(os.path.join(CIKTI, "veri.js"), "w", encoding="utf-8") as f:
        f.write("// uret.py tarafından üretildi; elle değiştirmeyin.\n.pragma library\nvar V = ")
        json.dump(veri, f, ensure_ascii=False, indent=1)
        f.write(";\n")
    sayilar = {ad: (len(ob.data.vertices), sum(len(p.vertices) - 2 for p in ob.data.polygons),
                    len(ob.data.shape_keys.key_blocks) - 1 if ob.data.shape_keys else 0) for ad, ob in TUM.items()}
    with open(os.path.join(CIKTI, "sayilar.json"), "w") as f:
        json.dump(sayilar, f, indent=0)
    print("TAMAM", len(TUM), "nesne")


if __name__ == "__main__":
    main()
