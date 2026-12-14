"""AngoraOS Memoji 3B üreteci — Blender Studio "Rain" kafası temelli (Mark 3).

Rain Rig © Blender Foundation | cloud.blender.org — CC-BY 4.0 (bkz. LISANS-RAIN.txt).
Rain'in kafası, gözleri, kaşları, kirpikleri, dişleri/dili, saçı, kıyafeti ve dokuları rain_al.py ile
rain/rain_varlik.npz + rain/doku/ içine çıkarılır (yüz rig'i pozları şekil anahtarına pişirilmiş).
Bu betik onları Memoji çalışma zamanı biçimine bağlar ve geri kalanı (saç stilleri, sakallar, gözlük,
başlık, gövde) Rain kafasına oturtarak üretir. uret.py yardımcı kitaplık olarak kullanılır.

Kullanım (Blender 4.3+, başsız):
    blender -b --python rain_uret.py -- <çıktı_dizini> [--aosuz] [--rain <rain_varlik.npz>]
Çıktı: memoji3b.npz (angora/memoji3b.py), veri.js (QML), sayilar.json, doku/*.png
"""
import json
import math
import os
import shutil
import sys

D = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, D)
import uret as U  # noqa: E402

import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Vector  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402
from mathutils.kdtree import KDTree  # noqa: E402

smoothstep, nrm, pi = U.smoothstep, U.nrm, math.pi
ARG = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
CIKTI = U.CIKTI
RAIN_NPZ = ARG[ARG.index("--rain") + 1] if "--rain" in ARG else os.path.join(D, "rain", "rain_varlik.npz")
RAIN_DOKU = os.path.join(os.path.dirname(RAIN_NPZ), "doku")
R = np.load(RAIN_NPZ)


def g3(P, c, r):
    return np.exp(-(((P - np.asarray(c, float)) / np.asarray(r, float)) ** 2).sum(1))


def yukle(ad):
    V = R[ad + "/v"].astype(float)
    K = {}
    for j, k in enumerate(R[ad + "/k"]):
        d = np.zeros_like(V)
        d[R["%s/k%di" % (ad, j)].astype(np.int64)] = R["%s/k%dd" % (ad, j)]
        K[str(k)] = d
    UV = R[ad + "/uv"].astype(float)
    return dict(V=V, UV=UV, T=R[ad + "/t"].astype(np.int64), C=R[ad + "/c"].astype(float), M=R[ad + "/m"].astype(int), K=K)


def alt_ag(p, sec):
    """p parçasının sec (bool, köşe) alt kümesi: üçgenleri yeniden numarala."""
    yeni = -np.ones(len(p["V"]), np.int64)
    idx = np.where(sec)[0]
    yeni[idx] = np.arange(len(idx))
    T = p["T"][sec[p["T"]].all(1)]
    q = dict(V=p["V"][idx], UV=p["UV"][idx], T=yeni[T], C=p["C"][idx], M=p["M"][idx], K={k: d[idx] for k, d in p["K"].items()})
    return q


# ════════════════════════ İşaretler ════════════════════════
I0 = {k.split("/", 1)[1]: R[k].astype(float) for k in R.files if k.startswith("isaret/")}
KAFA0 = yukle("kafa")


def _on_nokta(V, xmax, y0, y1, enbuyuk="z"):
    m = (np.abs(V[:, 0]) < xmax) & (V[:, 1] > y0) & (V[:, 1] < y1)
    i = np.argmax(V[m, 2])
    return V[m][i]


BURUN0 = _on_nokta(KAFA0["V"], 0.04, -0.45, -0.05)            # burun ucu
CENE0 = _on_nokta(KAFA0["V"], 0.04, -1.0, -0.72)              # çene ucu (önde)
_kv = KAFA0["V"]
_km = (np.abs(_kv[:, 0]) > 0.86) & (np.abs(_kv[:, 1]) < 0.45)
KULAK0 = np.array([np.abs(_kv[_km, 0]).mean(), _kv[_km, 1].mean(), _kv[_km, 2].mean()])
RE0 = float(np.percentile(np.linalg.norm(yukle("goz")["V"][yukle("goz")["V"][:, 0] > 0] - I0["goz_L"], axis=1), 90))


# ════════════════════════ Oran çarpıtmaları (yaş) ════════════════════════
KULAK_GIZLE = 0.97      # 0.82 iken küçülmüş kulak uzun saçın içinden kulak biçiminde çıkıyordu
GOZ_YAS = 0.05          # a birimi başına göz küçülmesi
YAS_TABAN = 1.0         # varsayılan: genç yetişkin (Rain = 0, çocuk)


def boyun_ince(P):
    P = P.copy()
    P[:, 0] *= 1 - 0.14 * smoothstep(-0.85, -1.2, P[:, 1])
    return P


def yas_carp(P, a):
    """Rain (çocuk, a=0) → genç yetişkin (a=1) → yetişkin (a=2): alt yüz uzar, çene öne, göz küçülür, burun büyür."""
    P = P.copy()
    y, z = P[:, 1], P[:, 2]
    on = smoothstep(-0.45, 0.25, z)
    alt = smoothstep(-0.02, -0.75, y) * on * (1 - smoothstep(-1.0, -1.3, y))
    P[:, 1] -= 0.055 * a * alt
    P[:, 2] += 0.015 * a * smoothstep(-0.5, -0.9, y) * on * (1 - smoothstep(-1.0, -1.25, y))
    P[:, 0] *= 1 - 0.03 * a * smoothstep(-0.15, -0.7, y) * on
    for E in (I0["goz_L"], I0["goz_R"]):
        d = np.linalg.norm(P - E, axis=1)
        w = 1 - smoothstep(RE0 * 1.05, RE0 * 1.9, d)
        P = E + (P - E) * (1 - GOZ_YAS * a * w)[:, None]
    dn = np.linalg.norm(P - BURUN0, axis=1)
    w = 1 - smoothstep(0.08, 0.3, dn)
    P = BURUN0 + (P - BURUN0) * (1 + 0.06 * a * w)[:, None]
    return P


def taban(P):
    return yas_carp(boyun_ince(P), YAS_TABAN)


def yas_anahtar(P0):
    """P0: Rain ham konumu. → {yasCocuk, yasYetiskin} farkları (taban konuma göre)."""
    b = boyun_ince(P0)
    t = yas_carp(b, YAS_TABAN)
    yasli = yas_carp(b, 3.0) - t
    # yaşlı: yanak/çene düşüklüğü, göz altı torbası, dış kaş düşüşü (hafif; Rain hatları korunur)
    ax = np.stack([np.abs(t[:, 0]), t[:, 1], t[:, 2]], 1)
    on = smoothstep(-0.3, 0.3, t[:, 2])
    dus = g3(ax, (0.5, -0.78, 0.3), (0.2, 0.18, 0.4)) * on
    yasli[:, 1] -= 0.045 * dus
    yasli[:, 0] += 0.02 * np.sign(t[:, 0]) * dus
    torba = g3(ax, (0.33, -0.2, 0.55), (0.12, 0.05, 0.2)) * on
    yasli[:, 2] += 0.014 * torba
    kas = g3(ax, (0.5, 0.25, 0.5), (0.14, 0.1, 0.4)) * on
    yasli[:, 1] -= 0.018 * kas
    return {"yasCocuk": yas_carp(b, 0.0) - t, "yasYetiskin": yas_carp(b, 2.2) - t, "yasYasli": yasli}


# Taban konumda işaretler
def _t1(p):
    return taban(np.asarray(p, float)[None])[0]


GOZ_L, GOZ_R = _t1(I0["goz_L"]), _t1(I0["goz_R"])
RE = RE0 * (1 - GOZ_YAS * YAS_TABAN)
BURUN = _t1(BURUN0)
CENE = _t1(CENE0)
KOSE_L, KOSE_R = _t1(I0["kose_L"]), _t1(I0["kose_R"])
AGIZ = (KOSE_L + KOSE_R) / 2 + np.array([0, 0, 0.06])
KULAK = _t1(KULAK0)
GOZ_OLCEK = {"yasCocuk": 1 / (1 - GOZ_YAS * YAS_TABAN) - 1, "yasYetiskin": (1 - GOZ_YAS * 2.2) / (1 - GOZ_YAS * YAS_TABAN) - 1,
             "gozBuyuk": 0.1, "gozKucuk": -0.1}


# ════════════════════════ Kişiselleştirme alanları (analitik; her parçaya aynı uygulanır) ════════════════════════
def alan_on(P):
    return smoothstep(-0.55, 0.2, P[:, 2])


def sekil_alanlari(P):
    """Taban konumdaki P için {anahtar: fark}. Kafa, kaş, kirpik, diş, saç, sakal aynı alanı kullanır."""
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    sx = np.sign(x) + (x == 0)
    on = alan_on(P)
    O = {}
    z0 = np.zeros_like(P)

    def d(dx=0, dy=0, dz=0):
        r = z0.copy(); r[:, 0] = dx; r[:, 1] = dy; r[:, 2] = dz
        return r
    alt_yuz = smoothstep(0.35, -0.25, y) * (1 - smoothstep(-1.0, -1.3, y)) * smoothstep(-0.7, 0.1, z)
    O["yuzGenis"] = d(dx=0.085 * x * alt_yuz)
    O["yuzDar"] = d(dx=-0.075 * x * alt_yuz)
    cene_b = smoothstep(-0.45, -0.95, y) * on * (1 - smoothstep(-1.02, -1.3, y))
    cu = g3(P, CENE, (0.3, 0.18, 0.4))
    O["ceneSivri"] = d(dx=-0.2 * x * cene_b, dy=-0.04 * cu, dz=0.02 * cu)
    kose = g3(np.abs(P) * np.array([1, 1, 1]) * np.array([1, 1, 1]), (0.62, -0.62, 0.0), (0.3, 0.25, 0.45)) if False else \
        g3(np.stack([np.abs(x), y, z], 1), (0.6, -0.65, 0.05), (0.3, 0.26, 0.45))
    O["ceneGenis"] = d(dx=0.1 * sx * kose + 0.12 * x * cu)
    yanak = g3(np.stack([np.abs(x), y, z], 1), (0.5, -0.42, 0.75), (0.22, 0.18, 0.35))
    O["yanakDolgun"] = d(dx=0.045 * sx * yanak, dy=-0.008 * yanak, dz=0.035 * yanak)
    # burun
    dn = np.linalg.norm(P - BURUN, axis=1)
    wb = 1 - smoothstep(0.1, 0.32, dn)
    uc = g3(P, BURUN + np.array([0, -0.03, 0]), (0.13, 0.1, 0.14))
    O["burunKucuk"] = (P - BURUN) * (-0.16 * wb)[:, None]
    O["burunBuyuk"] = (P - BURUN) * (0.16 * wb)[:, None]
    O["burunGenis"] = d(dx=0.28 * x * wb * smoothstep(0.1, -0.15, y - BURUN[1]))
    O["burunKalkik"] = d(dy=0.035 * uc, dz=-0.01 * uc)
    O["burunUzun"] = d(dy=-0.025 * uc, dz=0.045 * uc)
    # dudak / ağız
    wd = g3(P, AGIZ, (0.24, 0.1, 0.2)) * on
    yon = np.tanh((y - AGIZ[1]) / 0.02)
    O["dudakDolgun"] = d(dy=0.014 * yon * wd, dz=0.028 * wd)
    O["dudakInce"] = d(dy=-0.011 * yon * wd, dz=-0.018 * wd)
    wa = g3(P, AGIZ, (0.32, 0.16, 0.3)) * on
    O["agizGenis"] = d(dx=0.16 * (x - AGIZ[0]) * wa)
    O["agizKucuk"] = d(dx=-0.16 * (x - AGIZ[0]) * wa)
    # elmacık kemiği, kaş kemeri, yüz uzunluğu (stüdyo kaydırıcıları; eksi ağırlık ters yönü verir)
    ax3 = np.stack([np.abs(x), y, z], 1)
    el = g3(ax3, (0.5, -0.2, 0.6), (0.16, 0.12, 0.3)) * on
    O["elmacik"] = d(dx=0.035 * sx * el, dy=0.01 * el, dz=0.03 * el)
    kk = g3(ax3, (0.3, 0.3, 0.72), (0.24, 0.07, 0.25)) * on
    O["kasKemeri"] = d(dy=0.006 * kk, dz=0.032 * kk)
    uz = smoothstep(-0.05, -0.85, y) * (1 - smoothstep(-1.0, -1.3, y)) * smoothstep(-0.6, 0.1, z)
    O["yuzUzun"] = d(dy=-0.09 * uz, dz=0.01 * uz)
    # kulak (kafa ağının parçası): kök noktasına göre ölçek
    kok = np.stack([sx * (KULAK[0] - 0.1), np.full_like(y, KULAK[1]), np.full_like(z, KULAK[2])], 1)
    wk = smoothstep(KULAK[0] - 0.13, KULAK[0] - 0.05, np.abs(x)) * g3(np.stack([y, z], 1), (KULAK[1], KULAK[2]), (0.38, 0.38))
    O["kulakKucuk"] = (P - kok) * (-0.24 * wk)[:, None]
    O["kulakBuyuk"] = (P - kok) * (0.24 * wk)[:, None]
    ust = wk * smoothstep(KULAK[1] - 0.02, KULAK[1] + 0.22, y)
    O["kulakSivri"] = d(dx=0.04 * sx * ust ** 1.5, dy=0.14 * ust ** 1.5, dz=-0.09 * ust ** 1.5)
    # gizleme: kulağın kafaya bağlandığı kenar da (|x| küçük, wk zayıf) içeri çekilir; yoksa lob uzun saçtan çıkıyordu
    wg = smoothstep(KULAK[0] - 0.22, KULAK[0] - 0.12, np.abs(x)) * g3(np.stack([y, z], 1), (KULAK[1] - 0.05, KULAK[2]), (0.5, 0.45))
    kok_g = kok - np.stack([sx * 0.08, np.zeros_like(y), np.zeros_like(z)], 1)
    O["kulakGizli"] = (P - kok_g) * (-KULAK_GIZLE * smoothstep(0.02, 0.3, wg))[:, None]     # uzun saç/başlık altında kulak tümüyle köküne çekilir (ağırlığın zayıf olduğu kenarlar saçtan çıkıyordu)
    # göz boyu (göz küresi QML'de aynı oranda ölçeklenir)
    for ad, k in (("gozBuyuk", GOZ_OLCEK["gozBuyuk"]), ("gozKucuk", GOZ_OLCEK["gozKucuk"])):
        top = z0.copy()
        for E in (GOZ_L, GOZ_R):
            dd = np.linalg.norm(P - E, axis=1)
            w = 1 - smoothstep(RE * 1.05, RE * 1.9, dd)
            top += (P - E) * (k * w)[:, None]
        O[ad] = top
    return O


SEKIL_ADLARI = list(sekil_alanlari(np.zeros((1, 3))).keys())


def parca_hazirla(p, yas=True):
    """Rain ham konumundan taban konuma; rig anahtarlarına yaş + kişiselleştirme alanlarını ekle."""
    P0 = p["V"]
    V = taban(P0)
    K = dict(p["K"])
    if yas:
        K.update(yas_anahtar(P0))
    K.update(sekil_alanlari(V))
    p = dict(p); p["V"] = V; p["K"] = K
    return p


# ════════════════════════ Kafa SDF'si (saç, başlık, gözlük oturtması) ════════════════════════
class IzgaraSDF:
    def __init__(self, V, T, h=0.05, kutu=((-1.8, 1.8), (-2.0, 2.05), (-1.85, 1.85)), onbellek=None):
        import hashlib
        self.lo = np.array([k[0] for k in kutu]); self.h = h
        xs, ys, zs = [np.arange(k[0], k[1] + h * 0.5, h) for k in kutu]
        self.n = np.array([len(xs), len(ys), len(zs)])
        imza = hashlib.sha1(np.ascontiguousarray(V, np.float32).tobytes() + np.float32(h).tobytes()).hexdigest()
        if onbellek and os.path.exists(onbellek):
            z = np.load(onbellek)
            if str(z["imza"]) == imza:
                self.G = z["G"]
                return
        bvh = BVHTree.FromPolygons([tuple(v) for v in V], [tuple(int(i) for i in t) for t in T])
        G = np.empty((len(xs), len(ys), len(zs)), np.float32)
        for i, x in enumerate(xs):
            for j, y in enumerate(ys):
                for k, zz in enumerate(zs):
                    p = Vector((x, y, zz))
                    loc, nor, _, dist = bvh.find_nearest(p)
                    G[i, j, k] = dist if (p - loc).dot(nor) >= 0 else -dist
        self.G = G
        if onbellek:
            np.savez_compressed(onbellek, G=G, imza=imza)

    def __call__(self, P):
        P = np.asarray(P, float)
        f = (P - self.lo) / self.h
        fc = np.clip(f, 0, self.n - 1.0001)
        dis = np.linalg.norm((f - fc) * self.h, axis=1)
        i = np.floor(fc).astype(int); t = fc - i
        G = self.G
        r = 0
        for a in (0, 1):
            for b in (0, 1):
                for c in (0, 1):
                    w = (t[:, 0] if a else 1 - t[:, 0]) * (t[:, 1] if b else 1 - t[:, 1]) * (t[:, 2] if c else 1 - t[:, 2])
                    r = r + w * G[i[:, 0] + a, i[:, 1] + b, i[:, 2] + c]
        return r + dis


# ════════════════════════ Doku örnekleme ════════════════════════
def doku_np(ad):
    im = bpy.data.images.load(os.path.join(RAIN_DOKU, ad + ".png"), check_existing=True)
    w, h = im.size
    p = np.zeros(w * h * 4, np.float32); im.pixels.foreach_get(p)
    return p.reshape(h, w, 4)


def ornekle(img, uv):
    h, w = img.shape[:2]
    x = np.clip((uv[:, 0] % 1.0) * (w - 1), 0, w - 1).astype(int)
    y = np.clip((uv[:, 1] % 1.0) * (h - 1), 0, h - 1).astype(int)
    return img[y, x]


# ════════════════════════ Anahtar aktarımı (kafa → yakın parçalar) ════════════════════════
class Aktarici:
    """Kafa yüzeyine yakın parçalar (sakal, saç tutamları) kafa ifadelerini en yakın kafa köşelerinden alır."""
    def __init__(self, V, K):
        self.V = V; self.K = K
        self.kd = KDTree(len(V))
        for i, v in enumerate(V):
            self.kd.insert(Vector(v), i)
        self.kd.balance()

    def aktar(self, P, adlar, menzil=0.12, k=4):
        idx = np.zeros((len(P), k), np.int64); w = np.zeros((len(P), k))
        for i, p in enumerate(P):
            r = self.kd.find_n(Vector(p), k)
            for j, (_, ii, dd) in enumerate(r):
                idx[i, j] = ii; w[i, j] = 1.0 / (dd + 1e-3)
        dmin = np.array([self.kd.find(Vector(p))[2] for p in P])
        w /= w.sum(1, keepdims=True)
        sön = 1 - smoothstep(menzil * 0.5, menzil, dmin)
        out = {}
        for a in adlar:
            if a not in self.K:
                continue
            dk = (self.K[a][idx] * w[..., None]).sum(1) * sön[:, None]
            if np.abs(dk).max() > 1e-5:
                out[a] = dk
        return out


def anahtar_yaz(ob, K, sira):
    adlar = [a for a in sira if a in K and np.abs(K[a]).max() > 1e-6]
    U.anahtarlar(ob, adlar, K)


# ════════════════════════ Tutam teğeti (saç dokusu yönü) ════════════════════════
def uv_teget(V, T, UV, yon_uv=None):
    """Her UV adasının uzun ekseni (ya da verilen UV yönü) boyunca 3B teğet."""
    n = len(V)
    # adalar
    par = np.arange(n)

    def bul(a):
        while par[a] != a:
            par[a] = par[par[a]]; a = par[a]
        return a
    for t in T:
        a, b, c = bul(t[0]), bul(t[1]), bul(t[2])
        par[b] = a; par[c] = a
    ada = np.array([bul(i) for i in range(n)])
    yonler = {}
    if yon_uv is None:
        for a in np.unique(ada):
            q = UV[ada == a]
            if len(q) < 3:
                yonler[a] = np.array([0, 1.0]); continue
            q = q - q.mean(0)
            w, v = np.linalg.eigh(q.T @ q)
            yonler[a] = v[:, 1]
    Tg = np.zeros((n, 3))
    for t in T:
        p0, p1, p2 = V[t]
        u0, u1, u2 = UV[t]
        e1, e2 = p1 - p0, p2 - p0
        d1, d2 = u1 - u0, u2 - u0
        det = d1[0] * d2[1] - d1[1] * d2[0]
        if abs(det) < 1e-12:
            continue
        Tu = (e1 * d2[1] - e2 * d1[1]) / det
        Tv = (e2 * d1[0] - e1 * d2[0]) / det
        yu = yon_uv if yon_uv is not None else yonler[ada[t[0]]]
        g = Tu * yu[0] + Tv * yu[1]
        for i in t:
            Tg[i] += g * (1 if (Tg[i] @ g) >= 0 else -1)
    return Tg / np.maximum(np.linalg.norm(Tg, axis=1, keepdims=True), 1e-9)


# ════════════════════════ Parçalar ════════════════════════
# GPU bütçesi: aynı malzemeyi paylaşan parçalar tek ağda birleşir (tek çizim çağrısı).
#   bas    = Rain kafası (boyun, kulaklar) + kirpikler + kaşlar (kaş biçimleri ve "kaş yok" şekil anahtarı)
#            UV1.x < 2 ten dokusu; 2..3.5 kaş (gölgelendiricide yordamsal kıl); >= 3.5 kirpik/göz kalemi
#   agiz   = üst/alt diş + diş eti + dil (köşe rengi)
#   gozler = iki göz küresi (bakış eyeLook* şekil anahtarı: göz merkezinde döndürülmüş), parilti = iki yansıma
ARKIT = U.ARKIT_GOZ + U.ARKIT_KAS + U.ARKIT_CENE + U.ARKIT_AGIZ + U.ARKIT_DIGER
RAIN_EK = ["kapakUstAsagi", "kapakAltYukari", "kapakEgik", "kapakDusukEgik", "kasCatik", "dudakKoseDonL", "dudakKoseDonR", "yanakIcYukari"]
BAKIS = ["eyeLookUpLeft", "eyeLookDownLeft", "eyeLookInLeft", "eyeLookOutLeft",
         "eyeLookUpRight", "eyeLookDownRight", "eyeLookInRight", "eyeLookOutRight"]
KAS_ANAHTAR = ["kasInce", "kasKalin", "kasKavisli", "kasDuz", "kasGur", "kasYok"]
YAS = ["yasCocuk", "yasYetiskin", "yasYasli"]
KK_ANAHTAR = ["kk_" + a + y for a in ("cheekSquint", "mouthSmile", "eyeSquint", "orta") for y in ("Left", "Right")]
KAFA_SIRA = (ARKIT + RAIN_EK + U.SEKIL + [a for a in SEKIL_ADLARI if a not in U.SEKIL] + YAS + KAS_ANAHTAR
             + ["gozKalemi"] + KK_ANAHTAR)
GOZ_SIRA = BAKIS + ["gozBuyuk", "gozKucuk", "eyeBlinkLeft", "eyeBlinkRight", "eyeSquintLeft", "eyeSquintRight"] + YAS
SAC_SIRA = ["yuzGenis", "yuzDar"]
KAFA = {}


def birlestir_p(parcalar):
    """[(V, T, ren, UV, K)] → tek ağ (anahtarlar birleşimi, olmayan parçada sıfır)."""
    n = sum(len(p[0]) for p in parcalar)
    Vs, Ts, Rs, UVs, K = [], [], [], [], {}
    o = 0
    for V, T, ren, UV, Kp in parcalar:
        Vs.append(V); Ts.append(np.asarray(T, np.int64) + o); Rs.append(ren); UVs.append(UV)
        for a, dd in Kp.items():
            K.setdefault(a, np.zeros((n, 3)))[o:o + len(V)] = dd
        o += len(V)
    return np.concatenate(Vs), np.concatenate(Ts), np.concatenate(Rs), np.concatenate(UVs), K


def kirpik_parca():
    """Rain kirpik şeridi → ayrı 'kirpik' ağı; yalnız "Kirpikli" göz seçilince çizilir (+1 çizim çağrısı).
    Önceden kafa ağına gömülü duruyordu (derinin 3,5 cm altında): göz kapanınca kapağın altından siyah, kırık,
    tırtıklı parçalar ve dış köşede koyu bir üçgen olarak dışarı çıkıyordu. Varsayılan gözde kirpik geometrisi
    hiç yok; ince kirpik/kapak çizgisini ten gölgelendiricisi kapak kenarından boyar (kapalı gözde de)."""
    p = parca_hazirla(yukle("kirpik"))
    V0 = p["V"]
    K = dict(p["K"])
    bvh = BVHTree.FromPolygons([tuple(v) for v in KAFA["V"]], [tuple(int(i) for i in t) for t in KAFA["T"]])
    kok = np.zeros_like(V0); nor = np.zeros_like(V0)
    for i, q in enumerate(V0):
        loc, n_, _, _ = bvh.find_nearest(Vector(q))
        kok[i] = loc; nor[i] = n_
    V = kok + (V0 - kok) * 0.8 + nor * 0.001                # ölçülü uzunluk (Rain'inki göz kalemi kanadı gibi)
    for s in (1, -1):
        m = V0[:, 0] * s > 0
        c = V0[m].mean(0)
        V[m] = c + (V[m] - c) * np.array([1.03, 1.2, 1.1])
    for a in ("eyeBlinkLeft", "eyeBlinkRight"):
        if a in K:
            K[a] = kapak_kapali_duzelt(V, K[a], 0.004)
    ren = np.zeros((len(V), 4)); ren[:, 2] = 1.0; ren[:, 3] = 1.0
    UV = np.stack([np.full(len(V), 4.0), np.zeros(len(V))], 1)
    return V, p["T"], ren, UV, K


def kapak_bindir(V, T, d, pay=0.015):
    """Kapalı gözde üst kapak kenarı alt kapağın İÇİNE giriyordu: kesişim çizgisi ağ çözünürlüğünde tırtıklıydı
    (kirpik çizgisinin alt kenarı testere). Kapanmış üst kapak, hareketiyle orantılı olarak göz merkezinden dışa
    doğru 'pay' kadar kabartılır: üst kapak alt kapağın üstüne biner, görünen sınır kapağın kendi düzgün kenarıdır
    ve kapak göz çukurunda dolgun durur."""
    d = d.copy()
    hareket = np.linalg.norm(d, axis=1)
    for E in (GOZ_L, GOZ_R):
        m = (np.linalg.norm(V - E, axis=1) < RE * 1.9) & (hareket > 0.02)
        q = V[m] + d[m] - E
        r = np.linalg.norm(q, axis=1, keepdims=True)
        w = smoothstep(0.02, 0.1, hareket[m])
        d[m] += q / np.maximum(r, 1e-6) * (pay * w)[:, None]
    return d


def kapak_yumusat(V, T, d, tur=20):
    """Rain eyeBlink hedefinde kapak derisi dış köşede katlanıp üst üste biniyordu (kapalı gözde kırışık, çapraz çizgi).
    Kapanmış konum, yalnız kapağın hareket eden köşelerinde, ağ komşuluğunda yumuşatılır (kenar köşeleri kenar boyunca)."""
    import collections
    d = d.copy()
    say = collections.Counter(tuple(sorted(e)) for f in T for e in ((f[0], f[1]), (f[1], f[2]), (f[2], f[0])))
    kom = collections.defaultdict(set); kkom = collections.defaultdict(set)
    for (a, b), c in say.items():
        kom[a].add(b); kom[b].add(a)
        if c == 1:
            kkom[a].add(b); kkom[b].add(a)
    for E in (GOZ_L, GOZ_R):
        m = (np.abs(d).max(1) > 2e-3) & (np.linalg.norm(V - E, axis=1) < RE * 1.7)
        idx = np.where(m)[0]
        if len(idx) == 0:
            continue
        P = V + d
        for _ in range(tur):
            Q = P.copy()
            for i in idx:
                nb = list(kkom[i]) if i in kkom else list(kom[i])
                if nb:
                    Q[i] = 0.5 * P[i] + 0.5 * P[nb].mean(0)
            P = Q
        # yumuşatma kapağı içe çeker: yarıçapı koru (göz küresinin üstünde kalsın), hareket büyüklüğüyle harmanla
        w = smoothstep(2e-3, 0.03, np.linalg.norm(d[idx], axis=1))
        d[idx] = d[idx] + (P[idx] - V[idx] - d[idx]) * w[:, None]
    return d


def kapak_kapali_duzelt(V, d, pay=0.0):
    """Rain eyeBlink: kapak kenarı göz küresinin İÇİNE iner (r ≈ 0.88·RE) → kapalı göz düz bir delik gibi, kirpik
    çizgisi kapağın altında kalır. Kapanmış konum göz merkezinden en az RH yarıçapında, ortası hafif kabarık
    (Memoji kapağı: göz küresinin üstünde yumuşak, dolgun bir kapak)."""
    d = d.copy()
    for E in (GOZ_L, GOZ_R):
        P1 = V + d
        q = P1 - E
        r = np.linalg.norm(q, axis=1)
        yan = np.linalg.norm(q[:, :2], axis=1) / RE                   # göz ekseninden (z) yanal uzaklık
        hedef = RE * 1.07 + pay + 0.012 * np.clip(1 - yan ** 2, 0, 1)
        m = (np.abs(d).max(1) > 1e-4) & (q[:, 2] > 0) & (r < hedef) & (np.linalg.norm(V - E, axis=1) < RE * 1.8)
        P1[m] = E + q[m] / r[m, None] * hedef[m, None]
        d[m] = P1[m] - V[m]
    return d


def kas_alani(V):
    """Kaş artık ayrı ağ değil (Rain kaş kartları üst üste binip içinde açık çizgiler, uçlarında yüzgeç bırakıyordu):
    ten gölgelendiricisi kaşı deriye boyar. Her kafa köşesine kaşa göre dik koordinat a = (y − merkez(u)) / yarıkalınlık(u)
    yazılır (renk A kanalı; doğrusal alan, kaba ağda da doğru aradeğerlenir; ifadelerde deriyle birlikte hareket eder).
    u = (|x| − xi) / (xo − xi) gölgelendiricide konumdan hesaplanır. → (a, xi, xo)."""
    kv = taban(yukle("kas")["V"])
    ax = np.abs(kv[:, 0])
    xi, xo = float(ax.min()), float(ax.max())
    nb = 20
    u = (ax - xi) / (xo - xi)
    b = np.minimum((u * nb).astype(int), nb - 1)
    c = np.array([kv[b == i, 1].mean() if (b == i).any() else np.nan for i in range(nb)])
    h = np.array([(kv[b == i, 1].max() - kv[b == i, 1].min()) / 2 if (b == i).any() else np.nan for i in range(nb)])
    ub = (np.arange(nb) + 0.5) / nb
    ok = np.isfinite(c)
    # yumuşak merkez ve kalınlık eğrisi (kart sınırlarının basamağı alana geçmesin)
    cc = np.convolve(np.pad(c[ok], 2, mode="edge"), np.ones(5) / 5, "valid")
    hh = np.convolve(np.pad(h[ok], 2, mode="edge"), np.ones(5) / 5, "valid")
    uv_ = np.clip((np.abs(V[:, 0]) - xi) / (xo - xi), 0, 1)
    a = (V[:, 1] - np.interp(uv_, ub[ok], cc)) / float(np.mean(hh))
    print("kaş alanı xi xo", round(xi, 4), round(xo, 4), "ort. yarıkalınlık", round(float(np.nanmean(h)), 4))
    return np.clip(a, -2, 2), xi, xo


def _sinir_koseleri(T):
    import collections
    say = collections.Counter(tuple(sorted(e)) for f in T for e in ((f[0], f[1]), (f[1], f[2]), (f[2], f[0])))
    return np.array(sorted(set(i for e, c in say.items() if c == 1 for i in e)))


def _cizgi_yum(Q, n=2):
    for _ in range(n):
        Q = np.concatenate([Q[:1], (Q[:-2] + 2 * Q[1:-1] + Q[2:]) / 4, Q[-1:]])
    return Q


def _ust_kenar(V, sinir, E):
    """Göz açıklığının ağ sınırından üst kapak kenarı: (sıralı köşe dizisi, köşeleri birleştiren çizgi x0, y0, x1, y1)."""
    s = sinir[np.linalg.norm(V[sinir] - E, axis=1) < RE * 1.25]
    s = s[V[s, 2] > E[2]]
    if len(s) < 6:
        return None, None
    i0, i1 = s[np.argmin(V[s, 0])], s[np.argmax(V[s, 0])]
    x0, y0, x1, y1 = V[i0, 0], V[i0, 1], V[i1, 0], V[i1, 1]
    cizgi_y = y0 + (V[s, 0] - x0) / (x1 - x0) * (y1 - y0)
    ust = s[V[s, 1] > cizgi_y - 0.004]
    return ust[np.argsort(V[ust, 0])], (x0, y0, x1, y1)


def kapak_cizgisi(V, T, K):
    """Açık gözde üst kapak kenarına (ağ sınırı) uzaklık alanı (0..1; 1 = kenar): ten gölgelendiricisi bundan ince
    koyu kirpik çizgisini ve isteğe bağlı göz kalemini boyar. Göz köşelerinde söner (köşelerde sınır dikey döndüğü
    için kalın koyu çubuk oluyordu). Kapalı gözün çizgisi ayrı: kirpik_seridi."""
    sinir = _sinir_koseleri(T)
    alan = np.zeros(len(V))
    for E in (GOZ_L, GOZ_R):
        ust, (x0, y0, x1, y1) = _ust_kenar(V, sinir, E)
        if ust is None:
            continue
        Q = _cizgi_yum(V[ust], 1)
        A_, B_ = Q[:-1], Q[1:]
        yak = np.where(np.linalg.norm(V - E, axis=1) < RE * 1.9)[0]
        P = V[yak][:, None, :]
        AB = (B_ - A_)[None]
        t_ = np.clip(((P - A_[None]) * AB).sum(2) / np.maximum((AB * AB).sum(2), 1e-12), 0, 1)
        dd = np.linalg.norm(P - (A_[None] + AB * t_[..., None]), axis=2).min(1)
        u = (V[yak, 0] - x0) / (x1 - x0)
        sivri = smoothstep(0.02, 0.22, u) * smoothstep(0.98, 0.78, u)
        alan[yak] = np.maximum(alan[yak], 1 - dd / KAPAK_MENZIL - 0.55 * (1 - sivri))
    # kapağın hareket eden derisi: en az 0.3 (çizgi eşiğinin altında) → gölgelendirici orada doku ayrıntısını söndürür
    # (Rain dokusunun pembe kapak içi şeridi kapalı gözde kapağın üstünde açık bir çizgi olarak görünüyordu)
    har = np.maximum(np.linalg.norm(K["eyeBlinkLeft"], axis=1), np.linalg.norm(K["eyeBlinkRight"], axis=1))
    alan = np.maximum(alan, 0.3 * smoothstep(0.015, 0.05, har))
    return np.clip(alan, 0, 1)


def kirpik_seridi(V, T, K, n=30):
    """Kirpik çizgisi: üst kapak kenarı boyunca, kapağın biraz ÖNÜNDE duran ince koyu şerit (kafa ağının parçası,
    aynı çizim çağrısı). Deriye boyanan çizgi tutmuyordu: ağ sınırı kapağın iç kıvrımında kalıyor (kapalı gözde
    yalnız köşelerde iki çubuk görünüyordu) ve göz kırpma/kahkahada yükselen yanak kapak kenarını örtüyordu.
    Şerit iki düzgün eğri arasında gider: AÇIK gözde kapağın görünen alt kenarı (ince çizgi), KAPALI gözde kapanmış
    kenar (biraz kalın, uçları sivrilen, hafif kavisli tek çizgi); eyeBlink ikisi arasında doğrusal taşır.
    Öbür anahtarlarda en yakın üst kapak köşelerini izler; kapalı gözde yükselen yanağı "kk_*" anahtarlarıyla izler.
    'gozKalemi' çizgiyi kalınlaştırır. → (V, T, ren, UV, K)"""
    sinir = _sinir_koseleri(T)
    Vs, Ts, Ks = [], [], {}
    o = 0

    def gorunen_alt_kenar(P, adaylar, bvh, ua=0.0, ub=1.0):
        gor = np.array([i for i in adaylar if bvh.ray_cast(Vector(P[i]) + Vector((0, 0, 0.004)), Vector((0, 0, 1)), 1.0)[0] is None])
        xa, xb = P[gor, 0].min(), P[gor, 0].max()
        nb = 16
        b = np.minimum(((P[gor, 0] - xa) / (xb - xa) * nb).astype(int), nb - 1)
        Q = np.array([P[gor[b == j][np.argmin(P[gor[b == j], 1])]] for j in range(nb) if (b == j).any()])
        Q = _cizgi_yum(Q, 4)
        yay = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Q, axis=0), axis=1))]); yay /= yay[-1]
        u = np.linspace(ua, ub, n)
        return np.stack([np.interp(u, yay, Q[:, k]) for k in range(3)], 1)

    def cerceve(C, E):
        tg = np.gradient(C, axis=0); tg /= np.linalg.norm(tg, axis=1, keepdims=True)
        disa = C - E; disa /= np.linalg.norm(disa, axis=1, keepdims=True)
        yuk = np.cross(tg, disa); yuk /= np.linalg.norm(yuk, axis=1, keepdims=True)
        return disa, yuk * np.sign(yuk[:, 1:2] + 1e-9)

    def aktar(P, koseler, C, kay=(0, 0, 0)):
        kd = KDTree(len(koseler))
        for j, i in enumerate(koseler):
            kd.insert(Vector(P[i]), j)
        kd.balance()
        idx = np.zeros((n, 4), np.int64); w = np.zeros((n, 4))
        for j in range(n):
            for m_, (_, ii, dd) in enumerate(kd.find_n(Vector(C[j] + np.array(kay)), 4)):
                idx[j, m_] = koseler[ii]; w[j, m_] = 1.0 / (dd + 2e-3)
        return idx, w / w.sum(1, keepdims=True)

    def yum1(a, tur=6):
        for _ in range(tur):
            a = np.concatenate([a[:1], (a[:-2] + 2 * a[1:-1] + a[2:]) / 4, a[-1:]])
        return a
    u = np.linspace(0.0, 1.0, n)
    for E, ad in ((GOZ_L, "eyeBlinkLeft"), (GOZ_R, "eyeBlinkRight")):
        ust, cz = _ust_kenar(V, sinir, E)
        d = K[ad]
        P1 = V + d
        har = np.linalg.norm(d, axis=1)
        yak = np.where(np.linalg.norm(V - E, axis=1) < RE * 1.9)[0]
        ustk = yak[har[yak] > 0.03]
        if ust is not None:     # yalnız üst kapak: dinlenmede göz köşelerini birleştiren çizginin üstü
            x0, y0, x1, y1 = cz
            ustk = ustk[V[ustk, 1] > y0 + (V[ustk, 0] - x0) / (x1 - x0) * (y1 - y0) + 0.01]
        yk = np.zeros(len(V), bool); yk[yak] = True
        Tn = T[yk[T].any(1)]
        tris = [tuple(int(i) for i in t) for t in Tn]
        Ck = gorunen_alt_kenar(P1, ustk, BVHTree.FromPolygons([tuple(v) for v in P1], tris))      # kapalı kenar
        Ca = gorunen_alt_kenar(V, ustk, BVHTree.FromPolygons([tuple(v) for v in V], tris), 0.07, 0.95)   # açık kenar (köşelere girmez)
        h = 0.0105 * np.sin(pi * np.clip(u, 0, 1)) ** 0.55 + 0.0006          # yarı kalınlık: uçlarda sivrilir
        dk_, yk_ = cerceve(Ck, E)
        ortak = Ck + dk_ * 0.013 - yk_ * 0.003
        Pk = np.concatenate([ortak - yk_ * h[:, None], ortak + yk_ * h[:, None]])
        da_, ya_ = cerceve(Ca, E)
        ha = 0.5 * h
        ortaa = Ca + da_ * 0.009 - ya_ * 0.004
        Pr = np.concatenate([ortaa - ya_ * ha[:, None], ortaa + ya_ * ha[:, None]])
        # anahtarlar: açık gözde en yakın üst kapak köşeleri (dinlenme pozunda)
        idx, w = aktar(V, ustk, Ca)
        Kr = {}
        for a, dk in K.items():
            dj = (dk[idx] * w[..., None]).sum(1)
            if np.abs(dj).max() > 1e-5:
                Kr[a] = np.concatenate([dj, dj])
        Kr[ad] = Pk - Pr
        # kapalı gözde yanak/alt kapak yükselince (gülümseme, yanak kısma) şerit de onunla yükselir: çizgi yanağın
        # arkasında kaybolmasın. Yalnız göz kapalıyken geçerli → ayrı "kk_*" anahtarları (QML: kırpma × ifade ağırlığı)
        altk = np.setdiff1d(yak, ustk)
        altk = altk[np.linalg.norm(P1[altk] - Ck.mean(0), axis=1) < RE * 1.3]
        idx2, w2 = aktar(P1, altk, Ck, (0, -0.012, 0))
        yan_ad = ad[len("eyeBlink"):]
        for a in ("cheekSquint", "mouthSmile", "eyeSquint"):
            dk = K.get(a + yan_ad)
            if dk is None:
                continue
            dj = (dk[idx2] * w2[..., None]).sum(1) - Kr.get(a + yan_ad, np.zeros((2 * n, 3)))[:n]
            dj = yum1(dj)
            dj = dj * np.array([0.3, 1.0, 1.0]) + dk_ * 0.5 * np.linalg.norm(dj, axis=1, keepdims=True)
            Kr["kk_" + a + yan_ad] = np.concatenate([dj, dj])
        # yarı kapalı gözde (uykulu) şerit iki eğri arasında doğrusal gider, kapak kenarı ise yay çizer: şerit kapağın
        # içine girip kesik kesik görünüyordu. "kk_orta*" (QML: 4·k·(1−k)) yolun ortasında şeridi dışa ve aşağı alır.
        om = (da_ + dk_) * 0.5
        dj = om * 0.016 - (ya_ + yk_) * 0.5 * 0.006
        Kr["kk_orta" + yan_ad] = np.concatenate([dj, dj])
        kalem = np.zeros_like(Pr)
        kalem[n:] = ya_ * (0.012 * np.sin(pi * u) ** 0.5)[:, None] + da_ * 0.012
        kalem[:n] = da_ * 0.005 - ya_ * 0.002
        Kr["gozKalemi"] = kalem
        Vs.append(Pr)
        for j in range(n - 1):
            Ts += [(o + j, o + j + 1, o + n + j + 1), (o + j, o + n + j + 1, o + n + j)]
        for a, dk in Kr.items():
            Ks.setdefault(a, []).append((o, dk))
        o += 2 * n
    Vr = np.concatenate(Vs)
    Kt = {}
    for a, l in Ks.items():
        Kt[a] = np.zeros_like(Vr)
        for o_, dk in l:
            Kt[a][o_:o_ + len(dk)] = dk
    Tr = np.array(U.yonlendir(Vr, Ts, np.array([0, 0, -1.0])), np.int64)
    ren = np.zeros((len(Vr), 4)); ren[:, 2] = 1.0; ren[:, 3] = 1.0
    UV = np.stack([np.full(len(Vr), 4.0), np.zeros(len(Vr))], 1)
    return Vr, Tr, ren, UV, Kt


KAPAK_MENZIL = 0.04


def kas_parca():
    p = parca_hazirla(yukle("kas"))
    V0, T = p["V"], p["T"]
    ax = np.abs(V0[:, 0])
    xi, xo = ax.min(), ax.max()
    u = (ax - xi) / (xo - xi)
    nb = 20
    b = np.minimum((u * nb).astype(int), nb - 1)
    c = np.array([V0[b == i, 1].mean() if (b == i).any() else np.nan for i in range(nb)])
    h = np.array([(V0[b == i, 1].max() - V0[b == i, 1].min()) / 2 if (b == i).any() else np.nan for i in range(nb)])
    ub = (np.arange(nb) + 0.5) / nb
    ok = np.isfinite(c)
    cu = np.interp(u, ub[ok], c[ok]); hu = np.interp(u, ub[ok], h[ok])
    v = np.clip((V0[:, 1] - cu) / np.maximum(hu, 1e-4), -1, 1)

    def bicim(kod):
        V = V0.copy()
        if kod == "ince":
            k, yc = 0.55 * (1 - 0.35 * u ** 2), cu - 0.2 * hu
        elif kod == "normal":
            k, yc = 0.85 * np.ones_like(u), cu - 0.05 * hu
        elif kod == "kalin":
            k, yc = 1.3 * np.ones_like(u), cu + 0.12 * hu
        elif kod == "kavisli":
            k, yc = 0.8 * np.ones_like(u), cu + 0.07 * np.sin(pi * np.clip(u * 1.15, 0, 1)) - 0.02
        elif kod == "duz":
            c0, c1 = np.interp(0.05, ub[ok], c[ok]), np.interp(0.95, ub[ok], c[ok])
            k, yc = 0.9 * np.ones_like(u), c0 + (c1 - c0) * u * 0.6 + 0.012
        else:
            k, yc = 1.55 * (1 - 0.2 * u), cu + 0.2 * hu
        V[:, 1] = yc + (V0[:, 1] - cu) * k
        if kod == "gur":
            V[:, 2] += 0.008 * (1 - np.abs(v))
        return V
    bvh = BVHTree.FromPolygons([tuple(v) for v in KAFA["V"]], [tuple(int(i) for i in t) for t in KAFA["T"]])

    def yassi(P):
        # deriye en yakın nokta + kalınlığın %45'i (en az 4 mm): kaş deriye yapışık, iç ucunda yüzgeç kalmaz
        out = P.copy()
        for i, q in enumerate(P):
            loc, nor, _, dist = bvh.find_nearest(Vector(q))
            if loc is None:
                continue
            loc = np.array(loc); nor = np.array(nor)
            h = 0.003 + max(float(np.dot(q - loc, nor)), 0.0) * 0.15
            out[i] = loc + nor * h
        return out
    taban_v = yassi(bicim("normal"))
    K = dict(p["K"])
    for kod, ad in (("ince", "kasInce"), ("kalin", "kasKalin"), ("kavisli", "kasKavisli"), ("duz", "kasDuz"), ("gur", "kasGur")):
        K[ad] = yassi(bicim(kod)) - taban_v
    yok = taban_v.copy(); yok[:, 1] = cu; yok[:, 2] -= 0.05
    K["kasYok"] = yok - taban_v
    ren = np.zeros((len(V0), 4)); ren[:, 2] = 0.8 + 0.2 * (1 - np.abs(v)); ren[:, 3] = 1.0
    UV = np.stack([2.75 + 0.5 * v, u], 1)          # x: kaş kesiti (2.25..3.25), y: içten dışa
    return taban_v, T, ren, UV, K


KAS_X = [0.0, 1.0]
KAS_UV = [0.0] * 9          # kaşın doku koordinatındaki tanımı (kas_uv_uydur) → veri.kasUV


def kas_uv_uydur(V, UV, a, xi, xo):
    """Kaş koordinatlarını (u: içten dışa, a: kaşa dik) kafa DOKU koordinatının düzgün fonksiyonu olarak uydurur.
    Köşe başına yazılan a kaba ağda aradeğerlenince kaş kenarı üçgen sınırlarında kırılıyordu (zigzag, köşeli kaş).
    Doku koordinatı parça başına sürekli olduğundan gölgelendirici kaşı ondan pürüzsüz bir eğri olarak çizer;
    doku deriye yapışık olduğu için kaş yine ifadelerle birlikte hareket eder.
      s = |U − 0.5|;  a = (V − (c0 + c1 s + c2 s² + c3 s³)) / h;  u = q0 + q1 s + q2 s² + q3 V"""
    s = np.abs(UV[:, 0] - 0.5); v = UV[:, 1]
    ux = (np.abs(V[:, 0]) - xi) / (xo - xi)
    m = (np.abs(a) < 1.8) & (ux > -0.2) & (ux < 1.2) & (V[:, 2] > 0.3) & (UV[:, 0] > 0.0) & (UV[:, 0] < 1.0)
    A = np.stack([np.ones(m.sum()), s[m], s[m] ** 2, s[m] ** 3, a[m]], 1)
    c, *_ = np.linalg.lstsq(A, v[m], rcond=None)
    B = np.stack([np.ones(m.sum()), s[m], s[m] ** 2, v[m]], 1)
    q, *_ = np.linalg.lstsq(B, ux[m], rcond=None)
    ha = (v[m] - A[:, :4] @ c[:4]) / c[4] - a[m]
    print("kaş UV uydurma: köşe", int(m.sum()), "a hata (ort/en çok)", round(float(np.abs(ha).mean()), 3), round(float(np.abs(ha).max()), 3),
          "u hata", round(float(np.abs(B @ q - ux[m]).mean()), 3), round(float(np.abs(B @ q - ux[m]).max()), 3))
    return [round(float(x), 6) for x in list(c) + list(q)]


def ao_ayikla(ao, T, esik=0.1):
    """Köşe AO'sunda tek köşelik çukurları (pişirme aykırı değeri) komşu ortancasına çeker. Gerçek gölgeler
    (kıvrım, göz çukuru) komşularıyla birlikte koyudur ve dokunulmaz. Yanakta tek köşe 0.52 pişmişti → koyu leke."""
    n = len(ao)
    kom = [[] for _ in range(n)]
    for t in T:
        for k in range(3):
            kom[t[k]].append(t[(k + 1) % 3]); kom[t[k]].append(t[(k + 2) % 3])
    out = ao.copy(); say_ = 0
    for i, k in enumerate(kom):
        if not k:
            continue
        kk = np.sort(ao[k])
        alt = kk[max(0, len(kk) // 4)]             # alt çeyrek: komşuların çoğu belirgin biçimde daha açıksa aykırı
        if alt - ao[i] > esik:
            out[i] = np.median(kk); say_ += 1
    return out, say_
KASLAR = [("ince", "İnce", "kasInce"), ("normal", "Normal", None), ("kalin", "Kalın", "kasKalin"),
          ("kavisli", "Kavisli", "kasKavisli"), ("duz", "Düz", "kasDuz"), ("gur", "Gür", "kasGur")]


def kafa_olustur():
    p = parca_hazirla(KAFA0)
    V, T, UV = p["V"], p["T"], p["UV"] - np.array([2.0, 0.0])
    n = len(V)
    ten = doku_np("ten")
    t = ornekle(ten, UV)
    kir = t[:, 0] / np.maximum(t[:, 1], 1e-3)
    ren = np.ones((n, 4))
    ren[:, 0] = np.clip((kir - 1.08) / 0.18, 0, 1) * g3(V, AGIZ, (0.3, 0.16, 0.3))           # R: dudak
    ren[:, 1] = np.clip(g3(np.stack([np.abs(V[:, 0]), V[:, 1], V[:, 2]], 1), (0.5, -0.38, 0.7), (0.2, 0.15, 0.5))
                        + 0.4 * g3(V, BURUN, (0.08, 0.07, 0.2)), 0, 1)                         # G: allık
    # A: kaş koordinatı (kas_alani); çil artık gölgelendiricide (köşe başına rastgele nokta kir gibi duruyordu)
    kas_a, KAS_X[0], KAS_X[1] = kas_alani(V)
    KAS_UV[:] = kas_uv_uydur(V, UV, kas_a, KAS_X[0], KAS_X[1])
    ren[:, 3] = 1 - (0.5 + kas_a / 4.0)
    for a in ("eyeBlinkLeft", "eyeBlinkRight"):
        p["K"][a] = kapak_yumusat(V, T, kapak_bindir(V, T, kapak_kapali_duzelt(V, kapak_yumusat(V, T, p["K"][a]))), 5)
    # ağız içi (Rain ağız torbası): koyu dudak rengi, derin kısım daha koyu → kapkara değil, sıcak koyu kırmızı
    N = U.dikis_kaynak(V, U.normaller(V, T))
    ic = (np.abs(V[:, 0]) < 0.32) & (V[:, 1] > AGIZ[1] - 0.24) & (V[:, 1] < AGIZ[1] + 0.13) & (V[:, 2] < AGIZ[2] - 0.13) \
        & (V[:, 2] > -0.3) & (N[:, 2] < 0.5)         & (np.einsum("ij,ij->i", N, V - (np.array(AGIZ) - np.array([0, 0, 0.25]))) < 0)   # ağız torbası içe bakar; çene altı derisi dışa
    ren[ic, 0] = 1.0; ren[ic, 1] = 0.0; ren[ic, 3] = 1.0
    ren[ic, 2] = 0.32 + 0.25 * smoothstep(AGIZ[2] - 0.45, AGIZ[2] - 0.13, V[ic, 2])
    KAFA.update(p)
    Vm, Tm, Rm, UVm, Km = birlestir_p([(V, T, ren, UV, p["K"]), kirpik_seridi(V, T, p["K"])])
    ob = U.nesne("bas", Vm, [tuple(f) for f in Tm], Rm)
    Vk, Tk, Rk, UVk, Kk = kirpik_parca()
    obk = U.nesne("kirpik", Vk, [tuple(f) for f in Tk], Rk)
    U.EK["kirpik"] = {"u": UVk, "b": np.zeros(len(Vk))}
    anahtar_yaz(obk, Kk, KAFA_SIRA)
    # boyun düzeltme ağırlığı: çene altı başla birlikte döner, burulma yakaya yakın boyunda olur
    b = smoothstep(-0.98, -1.4, Vm[:, 1]) * (1 - smoothstep(0.1, 0.45, Vm[:, 2]))
    # UV0.y < 0: üst kapak kenarı alanı (kirpik çizgisi); boyun (> 0) ile çakışmaz
    kc = np.zeros(len(Vm)); kc[:n] = kapak_cizgisi(V, T, p["K"])
    b = np.where(kc > 0, -kc, b)
    U.EK["bas"] = {"u": UVm, "b": b}
    anahtar_yaz(ob, Km, KAFA_SIRA)
    return p


def _dondur(P, E, eksen, aci):
    c, s_ = math.cos(aci), math.sin(aci)
    Q = P - E
    if eksen == "x":
        R = np.array([[1, 0, 0], [0, c, -s_], [0, s_, c]])
    else:
        R = np.array([[c, 0, s_], [0, 1, 0], [-s_, 0, c]])
    return Q @ R.T + E


def gozler_olustur():
    g = parca_hazirla(yukle("goz"), yas=True)
    # Rain gözünde bebeğin önünde tek yüzlü küçük bir dörtgen kart var (4 köşe). Aynalı gözde kameraya döndüğü için
    # izleyiciye göre sağ gözde bebek yerine "koyu halkalı beyaz disk" görünüyordu; küçük ayrık parçalar atılır.
    bl = bilesenler(g["T"], len(g["V"]))
    _, ters, say = np.unique(bl, return_inverse=True, return_counts=True)
    kucuk = say[ters.ravel()] <= 8
    if kucuk.any():
        print("göz: atılan küçük parça köşesi", int(kucuk.sum()))
        g = alt_ag(g, ~kucuk)
    U.RE = RE; U.RL = RE * 1.075
    V = g["V"]
    K = {a: g["K"][a] for a in ("gozBuyuk", "gozKucuk") + tuple(YAS) if a in g["K"]}
    # Rain gözünde bebek bir deliktir (içi karanlık göz yuvası); tek ağda delikten arka plan görünmesin:
    # her sınır halkasını merkez noktalı yelpazeyle kapat, köşe rengi R=0 → gölgelendirici bebeği siyah boyar
    import collections
    T = [tuple(int(i) for i in f) for f in g["T"]]
    say = collections.Counter(tuple(sorted(e)) for f in T for e in ((f[0], f[1]), (f[1], f[2]), (f[2], f[0])))
    yon = {}
    for f in T:
        for i, j in ((f[0], f[1]), (f[1], f[2]), (f[2], f[0])):
            if say[tuple(sorted((i, j)))] == 1:
                yon[i] = j
    sinir = np.array(sorted(set(yon) | set(yon.values())))
    halkalar = []
    for s_ in (1, -1):
        h = sinir[V[sinir, 0] * s_ > 0]
        if len(h) < 8: continue
        c = V[h].mean(0); E_ = GOZ_L if s_ > 0 else GOZ_R
        ax = nrm(c - np.asarray(E_)); t1 = nrm(np.cross([0, 1, 0], ax)); t2 = np.cross(ax, t1)
        q = V[h] - c
        h = h[np.argsort(np.arctan2(q @ t2, q @ t1))]
        halkalar.append(list(h))
    # Bebek deliğinin arkasına göz içinde kara bir küre (yönden bağımsız; delikten göz yuvası/arka plan görünmez)
    UV = g["UV"]; ekV, ekUV, ekK = [], [], {a: [] for a in K}
    for s_ in (1, -1):
        taraf = V[:, 0] * s_ > 0
        Em = V[taraf].mean(0)
        r_ = 0.8 * np.percentile(np.linalg.norm(V[taraf] - Em, axis=1), 10)
        nu, nv = 14, 9
        o = len(V) + len(ekV)
        for i in range(nv + 1):
            th = pi * i / nv
            for j in range(nu):
                ph = 2 * pi * j / nu
                ekV.append(Em + r_ * np.array([math.sin(th) * math.cos(ph), math.cos(th), math.sin(th) * math.sin(ph)]))
                ekUV.append((0.02, 0.98))
        yeni = []
        for i in range(nv):
            for j in range(nu):
                a0 = o + i * nu + j; a1 = o + i * nu + (j + 1) % nu
                b0 = a0 + nu; b1 = a1 + nu
                yeni += [(a0, b0, b1), (a0, b1, a1)]
        Vt = np.concatenate([V, np.array(ekV)])
        T += [tuple(f) for f in U.yonlendir(Vt, yeni, Em)]
    for a in K:
        ekK[a] = [np.zeros(3)] * len(ekV)
    bebek_n = len(ekV)
    if bebek_n:
        V = np.concatenate([V, ekV]); g["UV"] = np.concatenate([UV, ekUV])
        for a in K: K[a] = np.concatenate([K[a], ekK[a]])
    g["T"] = np.array(T)
    yuk, ic_, dis_ = math.radians(18), math.radians(22), math.radians(24)
    for s, E, ad in ((1, GOZ_L, "Left"), (-1, GOZ_R, "Right")):
        m = V[:, 0] * s > 0
        for anahtar, eksen, aci in (("eyeLookUp", "x", -yuk), ("eyeLookDown", "x", yuk * 0.8),
                                    ("eyeLookOut", "y", s * dis_), ("eyeLookIn", "y", -s * ic_)):
            dd = np.zeros_like(V)
            dd[m] = _dondur(V[m], E, eksen, aci) - V[m]
            K[anahtar + ad] = dd
    for s, ad in ((1, "Left"), (-1, "Right")):
        m = V[:, 0] * s > 0
        Em = V[m].mean(0)
        dd = np.zeros_like(V); dd[m] = (Em - V[m]) * 0.07
        K["eyeBlink" + ad] = dd
        K["eyeSquint" + ad] = dd * 0.4
    ren = np.ones((len(V), 4))
    # G: ön yarıküre maskesi (iris yalnız önde; arka yarıkürenin doku adası iris rengi almasın → açık gözde yeşil halka yok)
    # sınır, Rain göz dokusunun iris maskesinden ölçülür: maske ancak iris açısının içinde geçerli (şaşkın/iri gözde
    # akın üstüne taşan yeşil halka olmaz)
    gtx = ornekle(doku_np("goz"), g["UV"])
    for s in (1, -1):
        m = V[:, 0] * s > 0
        Em = V[m].mean(0); il = nrm(V[m][np.argmax(V[m, 2])] - Em)
        d = (V[m] - Em) @ il / np.maximum(np.linalg.norm(V[m] - Em, axis=1), 1e-6)
        ir = (gtx[m, 0] > 0.5) & (d > 0.3)
        cb = float(np.percentile(d[ir], 25)) if ir.sum() > 10 else 0.65   # R maskesi irisin ötesine taşar (≈72°); görünen limbus ≈50°
        print("göz iris eşiği", s, [round(float(np.percentile(d[ir], q)), 3) for q in (0, 3, 10, 25, 50)], "dokuR>0.5 köşe", int(ir.sum()))
        # köşe maskesi yalnız "ön yarıküre" ayrımıdır (geniş tutulur); iris kenarını gölgelendirici doku koordinatından
        # parça başına çizer. Önceden iris sınırı bu köşe maskesiydi: kaba ağda aradeğerlenince göz akında gri lekeler
        # ve tırtıklı iris kenarı bırakıyordu.
        ren[m, 1] = smoothstep(cb - 0.4, cb - 0.25, d)
    if bebek_n:
        ren[len(V) - bebek_n:, 0] = 0.0
    ob = U.nesne("gozler", V, [tuple(f) for f in g["T"]], ren)
    U.EK["gozler"] = {"u": g["UV"]}
    anahtar_yaz(ob, K, GOZ_SIRA)
    # yansıma: göz önünde, sol üstte büyük + sağ altta küçük nokta (göze sabit; kırpınca anahtarla söner)
    Vs, Fs, KL = [], [], {}
    for s, E, ad in ((1, GOZ_L, "Left"), (-1, GOZ_R, "Right")):
        m = V[:, 0] * s > 0
        # gözün gerçek merkezi ve bakış ekseni (Rain gözleri hafif dışa döner): yansıma bebekten uzakta, iris kenarında
        Em = V[m].mean(0)
        on = V[m][np.argmax(V[m, 2])]
        ileri = nrm(on - Em)
        sag_ = nrm(np.cross([0, 1, 0], ileri)); ust_ = np.cross(ileri, sag_)
        r = np.linalg.norm(on - Em) * 1.01
        for (yaw, pit, a, b) in ((-0.36, 0.36, 0.022, 0.02), (0.3, -0.3, 0.008, 0.0075)):
            dn = nrm(ileri + sag_ * math.sin(yaw) + ust_ * math.sin(pit))
            c = Em + dn * r
            t1 = nrm(np.cross([0, 1, 0], dn)); t2 = np.cross(dn, t1)
            ang = np.linspace(0, 2 * pi, 18, endpoint=False)
            halka = c + (a * np.cos(ang))[:, None] * t1 + (b * np.sin(ang))[:, None] * t2
            o = sum(len(v) for v in Vs)
            Vs.append(np.concatenate([[c], halka]))
            Fs += [(o, o + 1 + j, o + 1 + (j + 1) % 18) for j in range(18)]
    Vp = np.concatenate(Vs)
    Fp = U.yonlendir(Vp, Fs, np.array([0, 0, 0.0]))
    for s, ad in ((1, "Left"), (-1, "Right")):
        m = Vp[:, 0] * s > 0
        dd = np.zeros_like(Vp)
        Em = V[V[:, 0] * s > 0].mean(0)
        for j in range(0, len(Vp), 19):
            if m[j]:
                dd[j:j + 19] = Em - Vp[j:j + 19]      # göz küresinin içine çekilir (yarı duyarlıklı farkla ince beyaz çizgi kalıyordu)
        KL["eyeBlink" + ad] = dd
    gk = sekil_alanlari(Vp)
    KL.update({a: gk[a] for a in ("gozBuyuk", "gozKucuk")})
    ob = U.nesne("parilti", Vp, Fp, None)
    anahtar_yaz(ob, KL, ["eyeBlinkLeft", "eyeBlinkRight", "gozBuyuk", "gozKucuk"])
    # aşık çıkartması: iki kalp tek ağ
    Vk, Fk, Rk = [], [], []
    for E in (GOZ_L, GOZ_R):
        v_, f_, r_ = U.kalp_goz(E)
        o = sum(len(a) for a in Vk)
        Vk.append(v_); Fk += [tuple(i + o for i in f) for f in f_]; Rk.append(r_)
    U.nesne("kalp", np.concatenate(Vk), Fk, np.concatenate(Rk))


def seyrelt(V, T, oran):
    """Blender Decimate (çöktürme) → (V', T', en yakın özgün köşe sırası)."""
    me = bpy.data.meshes.new("_seyrelt")
    me.from_pydata(U.q2b(V).tolist(), [], [tuple(int(i) for i in t) for t in T])
    ob = bpy.data.objects.new("_seyrelt", me)
    bpy.context.scene.collection.objects.link(ob)
    md = ob.modifiers.new("d", 'DECIMATE'); md.ratio = oran; md.use_collapse_triangulate = True
    dg = bpy.context.evaluated_depsgraph_get()
    ev = ob.evaluated_get(dg); m2 = ev.to_mesh()
    co = np.zeros(len(m2.vertices) * 3, np.float32); m2.vertices.foreach_get("co", co)
    m2.calc_loop_triangles()
    T2 = np.zeros(len(m2.loop_triangles) * 3, np.int64); m2.loop_triangles.foreach_get("vertices", T2)
    V2 = U.b2q(co.reshape(-1, 3).astype(float))
    ev.to_mesh_clear()
    bpy.data.objects.remove(ob); bpy.data.meshes.remove(me)
    kd = KDTree(len(V))
    for i, v in enumerate(V):
        kd.insert(Vector(v), i)
    kd.balance()
    j = np.array([kd.find(Vector(v))[1] for v in V2], np.int64)
    return V2, T2.reshape(-1, 3), j


def afin_anahtar(Pk, Kk, V, atla=()):
    """Rain parçasının anahtarlarını (Pk köşelerinde Kk) V köşelerine afin uyumla taşır. Diş/çene anahtarları katı
    dönüşümdür (afin kalıntı < 1 mm); en yakın köşe aktarımı bant köşelerinde tırtık bırakıyordu."""
    A = np.concatenate([Pk, np.ones((len(Pk), 1))], 1)
    Av = np.concatenate([V, np.ones((len(V), 1))], 1)
    out = {}
    for a, d in Kk.items():
        if a in atla or np.abs(d).max() < 1e-5:
            continue
        X, *_ = np.linalg.lstsq(A, d, rcond=None)
        out[a] = Av @ X
    return out


DIS_ALFA = 0.0      # köşe rengi A = 0 → gölgelendiricide "diş" (parlak, yumuşak ışıklı); 1 = diş eti/dil


def dis_bandi(p, ust):
    """Memoji dişi: Rain dişlerinin kavsini izleyen tek parça, pürüzsüz beyaz bant + aynı ağdan çıkan düz diş eti.
    Rain'in kendi diş eti ağı (her dişin çevresinde girintili kenar) ve ayrık süt dişleri kullanılmaz: kahkahada
    tırtıklı, parçalı görünüyordu. Bant ağız köşelerinin arkasına kadar uzanır (uçları hiç görünmez), gülümsemede
    köşelere doğru genişler (dişler ağzı doldurur), kesici kenar düz ve yuvarlaktır.
    Anahtarlar: rig pozları afin uyumla (katı çene hareketi), kişiselleştirme alanları doğrudan. → (V, T, ren, K)"""
    dis = p["M"] == 1
    Vd = p["V"][dis]
    zc = float(Vd[:, 2].min()) - 0.04
    th = np.arctan2(Vd[:, 0], Vd[:, 2] - zc)
    rr = np.hypot(Vd[:, 0], Vd[:, 2] - zc)
    nb = 34
    tmax = float(min(-th.min(), th.max()))
    kenar = np.linspace(-tmax, tmax, nb + 1)
    tc = (kenar[:-1] + kenar[1:]) / 2
    ro, yb = np.full(nb, np.nan), np.full(nb, np.nan)
    for i in range(nb):
        m = (th >= kenar[i]) & (th < kenar[i + 1])
        if m.sum() < 3:
            continue
        ro[i] = np.percentile(rr[m], 92)
        yb[i] = np.percentile(Vd[m, 1], 4 if ust else 96)          # kesici kenar
    ok = np.isfinite(ro)
    ro = np.interp(tc, tc[ok], ro[ok])
    ro = (ro + ro[::-1]) / 2                                         # simetrik
    for _ in range(3):
        ro = np.convolve(np.pad(ro, 2, mode="edge"), np.ones(5) / 5, "valid")
    yk = float(np.median(yb[ok][np.abs(tc[ok]) < 0.6]))              # ön dişlerin kesici kenarı
    # üst dişler biraz uzun (kahkahada dudağın altında dolgun beyaz sıra), alt dişler kısa (alt dudağın arkasında kalır)
    yk += -0.022 if ust else -0.075
    dy = -1.0 if ust else 1.0                                        # diş etinden kesici kenara yön
    # diş boyu (diş eti çizgisi → kenar): üstte uzun — kahkahada dudak köşeleri çok yükselir, diş eti hiç görünmesin
    boy = 0.19 if ust else 0.07
    et_h, et_r = (0.05, 0.012) if ust else (0.035, 0.003)            # dudağın arkasında gizli diş eti
    kal = 0.042
    ns = 72
    ts = np.linspace(-tmax * 0.985, tmax * 0.985, ns)
    Ro = np.interp(ts, tc, ro)
    on = np.cos(np.clip(ts / tmax, -1, 1) * pi / 2)
    Yk = yk + dy * 0.01 * on ** 2                                    # ön dişler çok hafif uzun
    Yg = Yk - dy * boy                                               # diş eti çizgisi (düz)
    # kesit (diş etinden başlayıp dönerek): et üst · et alt | diş üst · ön yüz · yarım daire kenar · arka yüz · arka et
    #   (r farkı, y: Yg'den kenara doğru uzaklık, renk: 0 et / 1 diş)
    hk = kal / 2
    kesit = [(hk + et_r, -et_h, 0), (hk + et_r * 0.6, -et_h * 0.4, 0), (hk + 0.004, -0.006, 0), (hk + 0.001, 0.004, 1),
             (hk, boy * 0.3, 1), (hk, boy * 0.6, 1)]
    for al in np.linspace(0, pi, 9):
        kesit.append((hk * math.cos(al), boy - hk + hk * math.sin(al), 1))
    kesit += [(-hk, boy * 0.5, 1), (-hk, 0.0, 1), (-hk - 0.008, -et_h * 0.5, 0), (-hk - 0.015, -et_h, 0)]
    nk = len(kesit)
    V = np.zeros((ns, nk, 3)); tur = np.zeros((ns, nk)); yuks = np.zeros((ns, nk))
    for i in range(ns):
        d = np.array([math.sin(ts[i]), 0, math.cos(ts[i])])
        rc = Ro[i] - hk
        for j, (dr, yy, c) in enumerate(kesit):
            # alt dişler köke doğru içe yatar (dik silindir, dudak altı çukurunda deriyi delip çenede koyu leke oluyordu)
            yat = 0.0 if ust else -0.75 * (boy - yy)
            V[i, j] = np.array([0, Yg[i] + dy * yy, zc]) + d * (rc + dr + yat)
            tur[i, j] = c; yuks[i, j] = yy
    # bant ağız boşluğunun (dudakların iç yüzü) içinde kalır: her sütunda diş yüksekliklerinden dışa ışın atılır,
    # ilk çarpılan yüzeyden (dudak içi) 'pay' kadar içeride olmayan sütun bütün olarak içe çekilir. Alt dişler aşağı
    # alınınca dudak altı çukurunda deriyi delip çenede koyu bir leke olarak görünüyordu.
    bvh = BVHTree.FromPolygons([tuple(v) for v in KAFA["V"]], [tuple(int(i) for i in t_) for t_ in KAFA["T"]])
    cek = np.zeros(ns)

    def uygun(q, d):
        """q noktası derinin gerisinde mi: dışa ışın ağız boşluğu duvarına (ön yüz) en az 12 mm, ya da derinin iç
        yüzüne (arka yüz: etin içinde) en az 30 mm uzakta çarpmalı; hiç çarpmıyorsa nokta derinin dışındadır."""
        loc, nor, _, dist = bvh.ray_cast(q, d, 1.5)
        if loc is None:
            return False
        return dist >= (0.012 if nor.dot(d) < 0 else 0.03)
    for i in range(ns):
        d = Vector((math.sin(ts[i]), 0, math.cos(ts[i])))
        for j in range(nk):
            if tur[i, j] < 0.5:
                continue
            q = Vector(V[i, j])
            for adim in range(40):
                if uygun(q - d * (0.005 * adim), d):
                    break
            cek[i] = max(cek[i], 0.005 * adim)
    cek = np.maximum(np.convolve(np.pad(cek, 3, mode="edge"), np.ones(7) / 7, "valid"), cek)
    cek = np.convolve(np.pad(cek, 2, mode="edge"), np.ones(5) / 5, "valid")
    for i in range(ns):
        V[i] -= np.array([math.sin(ts[i]), 0, math.cos(ts[i])]) * cek[i]
    print("diş bandı", "üst" if ust else "alt", "içe çekme en çok", round(float(cek.max()), 4))
    V = V.reshape(-1, 3); tur = tur.ravel(); yuks = yuks.ravel()
    T = []
    for i in range(ns - 1):
        for j in range(nk - 1):
            a0, a1 = i * nk + j, i * nk + j + 1
            b0, b1 = a0 + nk, a1 + nk
            T += [(a0, b0, b1), (a0, b1, a1)]
    for i in (0, ns - 1):       # uç kapakları (boğazın yanında, karanlıkta)
        o = len(V); V = np.concatenate([V, [V[i * nk:(i + 1) * nk].mean(0)]])
        tur = np.append(tur, 1); yuks = np.append(yuks, 0.05)
        for j in range(nk - 1):
            T.append((o, i * nk + j, i * nk + j + 1))
    T = U.yonlendir(V, T, V.mean(0) + np.array([0, 0, -0.3]))
    n = len(V)
    yon = np.arctan2(V[:, 0], V[:, 2] - zc)
    ren = np.ones((n, 4))
    beyaz = np.array([1.0, 0.985, 0.955]); et = np.array([0.86, 0.45, 0.48])
    ren[:, :3] = np.where(tur[:, None] > 0.5, beyaz, et)
    # gölgelendirme (pişmiş): ağzın arkasına doğru kararır; dudağın dişe düşürdüğü yumuşak gölge diş eti tarafında
    arka = 1 - 0.6 * smoothstep(0.62, 1.0, np.abs(yon) / tmax)
    dudak_g = 0.84 + 0.16 * smoothstep(0.12, 0.045, boy - yuks)
    ren[:, :3] *= (arka * np.where(tur > 0.5, dudak_g, 1.0))[:, None]
    ren[:, 3] = np.where(tur > 0.5, DIS_ALFA, 1.0)
    # anahtarlar
    K = afin_anahtar(p["V"][dis], {a: d[dis] for a, d in p["K"].items()}, V, atla=SEKIL_ADLARI)
    K.update(sekil_alanlari(V))
    # gülümseme/gerilme: bant o yanda köşeye doğru genişler (ağız torbası da genişler; dişler ağzı doldurur)
    for s, yan_ad in ((1, "Left"), (-1, "Right")):
        w = smoothstep(0.2, 0.95, s * yon)
        dd = np.zeros((n, 3)); dd[:, 0] = s * 0.085 * w; dd[:, 2] = 0.012 * w
        for a, g in (("mouthSmile" + yan_ad, 1.0), ("mouthStretch" + yan_ad, 0.6)):
            K[a] = K.get(a, 0) + dd * g * (1.0 if ust else 0.75)
    return V, np.asarray(T, np.int64), ren, K


def alt_bol(V, T, duzey=1):
    """Blender Subdivision Surface (Catmull-Clark) → (V', T'). Kaba Rain dili (306 köşe) yakın çekimde köşeli duruyordu."""
    me = bpy.data.meshes.new("_altbol")
    me.from_pydata(U.q2b(V).tolist(), [], [tuple(int(i) for i in t) for t in T])
    ob = bpy.data.objects.new("_altbol", me)
    bpy.context.scene.collection.objects.link(ob)
    md = ob.modifiers.new("s", 'SUBSURF'); md.levels = duzey; md.render_levels = duzey
    dg = bpy.context.evaluated_depsgraph_get()
    ev = ob.evaluated_get(dg); m2 = ev.to_mesh()
    co = np.zeros(len(m2.vertices) * 3, np.float32); m2.vertices.foreach_get("co", co)
    m2.calc_loop_triangles()
    T2 = np.zeros(len(m2.loop_triangles) * 3, np.int64); m2.loop_triangles.foreach_get("vertices", T2)
    V2 = U.b2q(co.reshape(-1, 3).astype(float))
    ev.to_mesh_clear()
    bpy.data.objects.remove(ob); bpy.data.meshes.remove(me)
    return V2, T2.reshape(-1, 3)


DIL_POZ = {"jawOpen": 0.42, "mouthLowerDownLeft": 0.3, "mouthLowerDownRight": 0.3, "mouthSmileLeft": 0.35, "mouthSmileRight": 0.35}


def _dudak_ustu_bvh():
    H = KAFA["V"].copy()
    for a, w in DIL_POZ.items():
        H = H + KAFA["K"][a] * w
    return BVHTree.FromPolygons([tuple(v) for v in H], [tuple(int(i) for i in t) for t in KAFA["T"]])


def _zemin(bvh, x, z, y_ust):
    """(x, z) sütununda, y_ust'ün altındaki en yüksek yukarı bakan kafa yüzeyi (alt dudak üstü / ağız tabanı); yoksa None."""
    y = -1.4; en = None
    for _ in range(12):
        loc, nor, _, dist = bvh.ray_cast(Vector((x, y, z)), Vector((0, 1, 0)), y_ust - y)
        if loc is None:
            break
        if nor[1] > 0.15:
            en = loc[1]
        y = loc[1] + 1e-4
    return en


def dil_kaldir(bvh, P, pay=0.012):
    """Alt dudağın içinde/altında kalan dil köşeleri için gereken yükseltme; (x, z) komşuluğunda en büyüğü alınıp
    yumuşatılır (dil sütun halinde kalkar, ezilmez)."""
    y_ust = AGIZ[1] + 0.02
    kaldir = np.zeros(len(P))
    for i, q in enumerate(P):
        if q[2] < AGIZ[2] - 0.2:
            continue
        h = _zemin(bvh, q[0], q[2], y_ust)
        if h is not None and h + pay > q[1]:
            kaldir[i] = h + pay - q[1]
    if kaldir.max() <= 0:
        return kaldir
    xz = P[:, [0, 2]]
    D = np.linalg.norm(xz[:, None] - xz[None], axis=2)
    L = (kaldir[None] * (D < 0.03)).max(1)
    Wg = np.exp(-(D / 0.04) ** 2)
    Ly = (Wg * L[None]).sum(1) / Wg.sum(1)
    return np.maximum(Ly, L)


def dil_parca():
    """Dil: Rain dili (yumuşatılmış) + tasarlanmış 'tongueOut' pozu. Rain pozunda dil ucu alt dudağın İÇİNDEN geçiyordu
    (tırtıklı, kırık kesişim). Yeni poz: dil alt dudağın üstünden dışarı çıkar, öne ve aşağı kıvrılır, ucu yuvarlak
    (Memoji 😛). Poz, çene hafif açıkken (DIL_POZ) dudak yüzeyine göre kurulur; dil çeneyle birlikte döner."""
    p = parca_hazirla(yukle("dil"))
    V, T = alt_bol(p["V"], p["T"], 1)
    K = afin_anahtar(p["V"], {a: d for a, d in p["K"].items() if a != "tongueOut"}, V, atla=SEKIL_ADLARI)
    K.update(sekil_alanlari(V))
    bvh = _dudak_ustu_bvh()
    P = V + sum(K[a] * w for a, w in DIL_POZ.items() if a in K)          # çene pozunda dil (dışarı çıkmadan)
    # dudak tepesi (x = 0): ağız içinden öne doğru en yüksek zemin
    y_ust = AGIZ[1] + 0.02
    zs = np.linspace(AGIZ[2] - 0.2, AGIZ[2] + 0.2, 81)
    hs = np.array([(_zemin(bvh, 0.0, z, y_ust) if _zemin(bvh, 0.0, z, y_ust) is not None else np.nan) for z in zs])
    on = np.isfinite(hs) & (zs > AGIZ[2] - 0.1)
    ic = np.argmax(np.where(on, hs, -9))
    zt, ht = float(zs[ic]), float(hs[ic])                                 # dudak tepesi
    zon = float(zs[np.isfinite(hs)].max())                                # dudağın en ön noktası
    # dinlenme dilinin ön bölümü: s = 0 (z0) … 1 (uç)
    zuc = float(P[:, 2].max()); z0 = zuc - 0.3
    s = np.clip((P[:, 2] - z0) / (zuc - z0), 0, 1)
    nb = 14
    sb = (np.arange(nb) + 0.5) / nb
    ym, tr, wr = np.zeros(nb), np.zeros(nb), np.zeros(nb)
    for i in range(nb):
        m = (np.abs(s - sb[i]) < 0.6 / nb) & (P[:, 2] > z0)
        orta = m & (np.abs(P[:, 0]) < 0.05)
        ym[i] = (P[orta, 1].max() + P[orta, 1].min()) / 2; tr[i] = max((P[orta, 1].max() - P[orta, 1].min()) / 2, 0.004)
        wr[i] = max(np.abs(P[m, 0]).max(), 0.01)
    f = lambda a: np.interp(s, sb, a)
    Ym, Tr, Wr = f(ym), f(tr), f(wr)
    # hedef orta eğri (z, y): dinlenme → dudak tepesinin üstü → öne → aşağı kıvrılan uç
    kal = 0.024
    ctrl = np.array([[z0, ym[0]], [z0 + 0.1, ym[0] + 0.01], [zt - 0.06, ht + kal + 0.016], [zt + 0.01, ht + kal + 0.014],
                     [zon + 0.042, ht + kal - 0.02], [zon + 0.068, ht - 0.05], [zon + 0.072, ht - 0.1]])
    # Catmull-Rom → yoğun örnek → yay uzunluğu parametresi
    Cp = np.concatenate([ctrl[:1], ctrl, ctrl[-1:]])
    egri = []
    for i in range(len(ctrl) - 1):
        p0, p1, p2, p3 = Cp[i], Cp[i + 1], Cp[i + 2], Cp[i + 3]
        for t in np.linspace(0, 1, 20, endpoint=False):
            egri.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    egri.append(ctrl[-1]); egri = np.array(egri)
    yay = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(egri, axis=0), axis=1))]); yay /= yay[-1]
    Cz, Cy = np.interp(s, yay, egri[:, 0]), np.interp(s, yay, egri[:, 1])
    tg = np.gradient(egri, axis=0); tg /= np.linalg.norm(tg, axis=1, keepdims=True)
    Tz, Ty = np.interp(s, yay, tg[:, 0]), np.interp(s, yay, tg[:, 1])
    tn = np.hypot(Tz, Ty); Tz, Ty = Tz / tn, Ty / tn
    Nz, Ny = -Ty, Tz                                                      # eğriye dik, yukarı
    # kesit: genişlik ve kalınlık hedefi (uç yuvarlak ve incelir)
    uc = smoothstep(0.72, 1.0, s)
    Wt = 0.126 * np.sqrt(np.clip(1 - 0.72 * uc ** 2, 0, 1)) * (1 - 0.08 * smoothstep(0.2, 0.6, s) * (1 - uc))
    Tt = kal * (1 - 0.35 * uc)
    v = (P[:, 1] - Ym) / Tr                                               # dinlenme kesitinde dikey konum (-1..1)
    x2 = P[:, 0] * Wt / Wr
    kub = 1 - 0.25 * np.clip(np.abs(x2) / np.maximum(Wt, 1e-4), 0, 1) ** 2 * (v < 0)      # altı hafif bombeli
    oluk = -0.006 * np.exp(-(x2 / 0.02) ** 2) * (v > 0) * (1 - uc)       # üstte orta oluk
    dk = v * Tt * kub + oluk
    hedef = np.stack([x2, Cy + Ny * dk, Cz + Nz * dk], 1)
    w = smoothstep(0.0, 0.18, s)
    d = (hedef - P) * w[:, None]
    d[:, 1] += dil_kaldir(bvh, P + d)
    K["tongueOut"] = d
    print("dil: köşe", len(V), "dudak tepesi z y", round(zt, 3), round(ht, 3), "dudak önü z", round(zon, 3))
    n = len(V)
    ren = np.ones((n, 4))
    ren[:, :3] = np.array([0.88, 0.38, 0.44])
    ren[:, :3] *= (0.5 + 0.5 * smoothstep(AGIZ[2] - 0.5, AGIZ[2] - 0.12, V[:, 2]))[:, None]
    return V, T, ren, np.zeros((n, 2)), K


def agiz_olustur():
    parcalar = [dil_parca()]
    for ad in ("dis_ust", "dis_alt"):
        Vb, Tb, rb, Kb = dis_bandi(parca_hazirla(yukle(ad)), ad == "dis_ust")
        parcalar.append((Vb, Tb, rb, np.zeros((len(Vb), 2)), Kb))
    V, T, ren, UV, K = birlestir_p(parcalar)
    ob = U.nesne("agiz", V, [tuple(f) for f in T], ren)
    anahtar_yaz(ob, K, KAFA_SIRA)


# ════════════════════════ Saç ════════════════════════
# Rain saçı (ana saç + tutam + at kuyruğu + bant) birçok modelin tabanıdır: tutamlı, hacimli, elle boyanmış dokulu.
# Altında ince, saç renkli bir kafa derisi kabuğu (kısa kazıtma kabuğu) boşlukları kapatır.
# Tutam boruları (uzun, dalgalı, örgü, topuz) Rain doku adalarına; kabuklar döşenebilir tel dokusuna (UV1.x >= 2) eşlenir.
ADALAR = [(55, 640, 190, 990), (275, 610, 400, 980), (465, 700, 600, 985), (915, 690, 1005, 990), (455, 370, 610, 650), (755, 700, 875, 930)]
_UVH = {}
_orj_boru = U.tutam_borusu
_TEL_BORU = [False]          # True: borular tel dokusuna (kabuk üstü tutam katmanı), False: Rain adalarına


def _anahtar(V):
    return [tuple(r) for r in np.round(V * 1e5).astype(np.int64)]


def boru_uv(B, gen, kal, disa, m=10):
    V, F, Tv, ao = _orj_boru(B, gen, kal, disa, m)
    n = len(B)
    a = np.linspace(0, 2 * pi, m, endpoint=False)
    ac = np.tile(0.5 + 0.5 * np.sin(a), n)
    t = np.repeat(np.linspace(0, 1, n), m)
    ac = np.concatenate([ac, [0.5, 0.5]]); t = np.concatenate([t, [0.0, 1.0]])
    if _TEL_BORU[0]:
        boy = float(np.linalg.norm(np.diff(B, axis=0), axis=1).sum())
        g0 = float(np.max(gen)) if np.ndim(gen) else float(gen)
        u = 2.0 + ac * g0 * 1.6 + (abs(B[0, 0] * 13.1 + B[0, 2] * 7.3) % 1.0)
        v = t * boy * 0.8
    else:
        x0, y0, x1, y1 = ADALAR[int(abs(B[0, 0] * 7919 + B[0, 1] * 104729 + B[0, 2] * 1299709)) % len(ADALAR)]
        u = (x0 + (0.18 + 0.64 * ac) * (x1 - x0)) / 1024.0
        v = 1.0 - (y0 + (0.06 + 0.88 * t) * (y1 - y0)) / 1024.0
    for kk, uu, vv in zip(_anahtar(V), u, v):
        _UVH[kk] = (uu, vv)
    return V, F, Tv, ao


U.tutam_borusu = boru_uv
_orj_nesne = U.nesne


def _nesne(ad, V, F, renk=None, konum=(0, 0, 0), duzelt=False, ters=False):
    """uret.nesne sarmalayıcı: Rain kafasıyla kep siperliği bmesh normal düzeltmesinde takılıyor (sonsuz döngü);
    kep yüzleri zaten tutarlı yönlü üretildiği için düzeltme atlanır."""
    if ad.startswith("baslik_kep"):
        duzelt = False
    return _orj_nesne(ad, V, F, renk, konum, duzelt, ters)


U.nesne = _nesne
_orj_cizgi = U.sac_cizgisi


def _sac_cizgisi(P, on_=0.56, yan=0.04, arka=-0.55):
    """Rain kafasında alın daha alçak: saç çizgisini indir (alın kocaman görünmesin)."""
    return _orj_cizgi(P, on_ + 0.01 + CIZGI_PAY, yan - 0.01 + CIZGI_PAY, arka)


CIZGI_PAY = 0.03     # kabuk kenarı, gölgelendiricinin boyadığı saç çizgisinden bu kadar yukarıda (testere boyada gizlenir)


U.sac_cizgisi = _sac_cizgisi
SAC_EKSEN = {"kisa": (0.05, 0.62, -0.78), "tiras": (0, 0.6, -0.8), "yan_ayrik": (1, 0, 0), "dalgali": (1, 0, 0), "uzun": (1, 0, 0),
             "kakul": (0, 0.72, -0.69), "topuz": (0, 0.94, -0.34), "kivircik": (0, 1, 0), "afro": (0, 1, 0), "orgu": (0, 0.6, -0.8),
             "atkuyrugu": (0, 0.6, -0.8), "bob": (1, 0, 0), "yarim_toplu": (1, 0, 0), "percemli": (1, 0, 0),
             "omuz": (1, 0, 0), "dalgali_uzun": (1, 0, 0), "bel": (1, 0, 0), "yan_uzun": (1, 0, 0), "uzun_kivircik": (0, 1, 0),
             "erkek_topuz": (0, 0.6, -0.8), "iki_orgu": (1, 0, 0)}


def cozunurluk(na, nr):
    """Kabuk ızgarası çözünürlüğü (LOD): uret.py küre yön ızgarasını yeniden kurar."""
    U.SAC_NA, U.SAC_NR = na, nr
    U._SD, U._ST, U._SP = U.kure_yonleri(na, nr)
    U._SD_TAM = np.concatenate([U._SD, [[0, 1, 0], [0, -1, 0]]])
    U._RKAFA = None


def sac_uv(kod, V):
    """Boru köşeleri: kayıtlı UV. Kabuk köşeleri: akış ekseni çevresinde (çapraz = açı, boyuna = eksenden açı)."""
    ax = nrm(np.array(SAC_EKSEN.get(kod, (0, 1, 0)), float))
    e1 = nrm(np.cross(ax, [0, 0, 1.0]) if abs(ax[2]) < 0.9 else np.cross(ax, [1.0, 0, 0]))
    e2 = np.cross(ax, e1)
    D = nrm(V)
    psi = np.arctan2(D @ e2, D @ e1)
    th = np.arccos(np.clip(D @ ax, -1, 1))
    UV = np.stack([2.0 + psi / (2 * pi) * 5.0, th / pi * 2.5], 1)
    for i, kk in enumerate(_anahtar(V)):
        if kk in _UVH:
            UV[i] = _UVH[kk]
    return UV


def bilesenler(T, n):
    par = np.arange(n)

    def bul(a):
        while par[a] != a:
            par[a] = par[par[a]]; a = par[a]
        return a
    for t in T:
        a = bul(t[0])
        for b in t[1:]:
            b = bul(b)
            if a != b:
                par[b] = a
    return np.array([bul(i) for i in range(n)])


def sdf_itme(P, pay=0.03, adim=12):
    """Kafanın içine giren noktaları dışarı it (sayısal eğim boyunca)."""
    P = P.copy()
    for _ in range(adim):
        d = U.kafa_sdf(P)
        ic = d < pay
        if not ic.any():
            break
        g = U.egim(U.kafa_sdf, P[ic], 2e-3)
        P[ic] += nrm(g) * (pay - d[ic])[:, None] * 0.8
    return P


def rain_sac_parca(kuyruk=True, sikistir=1.0, yuz_tutami=True, ayna=False):
    """Rain saç parçaları → [(V, T, ren, UV)] (taban konumda).
    sikistir < 1: saç kafaya yaklaştırılır (kısa kesim); yuz_tutami False: yüzü çevreleyen ön tutamlar atılır."""
    adlar = ["sac_ana", "sac_tutam"] + (["sac_kuyruk", "sac_bant"] if kuyruk else [])
    out = []
    bant_c = taban(yukle("sac_bant")["V"]).mean(0)
    for ad in adlar:
        p = yukle(ad)
        q = parca_hazirla(dict(p, K={}), yas=False)
        V, T, UV = q["V"].copy(), q["T"], q["UV"]
        if ad in ("sac_kuyruk", "sac_tutam") and kuyruk:
            # at kuyruğu Rain'de arkaya doğru dimdik (T-poz); bantın çevresinde aşağı bük
            if ad == "sac_kuyruk":
                # hacim (bükmeden önce, T-pozda kuyruk -z yönünde uzanır): Rain kuyruğu yandan yassı bir şeritti ve
                # omuzun altına iniyordu. Her z diliminin merkezi çevresinde kalınlık (y → bükünce derinlik) artar,
                # genişlik (x) biraz daralır; boy bantın arkasında %20 kısalır
                dz_ = bant_c[2] - V[:, 2]
                kut = np.clip(dz_ / max(dz_.max(), 1e-6) * 59.999, 0, 59.999).astype(int)
                mx = np.array([V[kut == i, 0].mean() if (kut == i).any() else np.nan for i in range(60)])
                my = np.array([V[kut == i, 1].mean() if (kut == i).any() else np.nan for i in range(60)])
                ii = np.arange(60); ok_ = ~np.isnan(mx)
                mx = np.interp(ii, ii[ok_], mx[ok_]); my = np.interp(ii, ii[ok_], my[ok_])
                for _ in range(3):
                    mx = np.convolve(np.pad(mx, 2, mode="edge"), np.ones(5) / 5, "valid"); my = np.convolve(np.pad(my, 2, mode="edge"), np.ones(5) / 5, "valid")
                kk_ = smoothstep(0.02, 0.2, dz_)
                V[:, 0] = mx[kut] + (V[:, 0] - mx[kut]) * (1 - 0.12 * kk_)
                V[:, 1] = my[kut] + (V[:, 1] - my[kut]) * (1 + 0.7 * kk_)
                V[:, 2] = np.where(dz_ > 0, bant_c[2] - dz_ * 0.8, V[:, 2])
                uz = np.clip((bant_c[2] - V[:, 2]) / 0.9, 0, 1)
                aci = -math.radians(78) * smoothstep(0.0, 0.55, uz)
                Q = V - bant_c
                c, s_ = np.cos(aci), np.sin(aci)
                y2 = Q[:, 1] * c - Q[:, 2] * s_
                z2 = Q[:, 1] * s_ + Q[:, 2] * c
                V = np.stack([Q[:, 0], y2, z2], 1) + bant_c
                V[:, 2] -= 0.12 * smoothstep(0.1, 0.6, uz)
                V = sdf_itme(V, 0.05)
        if not yuz_tutami and ad in ("sac_ana", "sac_tutam"):
            bl = bilesenler(T, len(V))
            at = np.zeros(len(V), bool)
            for b in np.unique(bl):
                m = bl == b
                if V[m, 1].min() < 0.05 and V[m, 2].mean() > 0.0:
                    at |= m
            if ad == "sac_tutam":
                at[:] = True
            if at.all():
                continue
            q2 = alt_ag(dict(V=V, UV=UV, T=T, C=np.zeros((len(V), 4)), M=np.zeros(len(V), int), K={}), ~at)
            V, T, UV = q2["V"], q2["T"], q2["UV"]
        if sikistir < 1.0:
            d = U.kafa_sdf(V)
            g = nrm(U.egim(U.kafa_sdf, V, 2e-3))
            V = V - g * (d * (1 - sikistir) - 0.004)[:, None] * (d > 0)[:, None]
        if ayna:
            V = V * np.array([-1, 1, 1])
            T = T[:, ::-1]
        Tg = uv_teget(V, T, UV)
        ao = np.full(len(V), 0.4 if ad == "sac_bant" else 1.0)
        out.append((V, T, U.teget_renk(Tg, ao), UV))
    return out





# uzun saç kapağının saç çizgisi (ön, yan, arka) — U.sac_cizgisi değişkenleri. Yanlarda kulağın ÜSTÜNDE biter:
# kulağın üstünden geçen kapak, kulak kıvrımlarında tırtıklı saçak gibi duruyordu; kulağı gövde örter.
UZUN_CIZGI = (0.6, 0.3, -0.5)
PERCEM_CIZGI = (0.36, 0.3, -0.5)     # perçemli uzun: kapağın ön kenarı kaşların hemen üstüne iner


def uzun_kapak_kal(y):
    """Uzun saç kapağının kafa üstündeki kalınlığı (tepeye doğru kabarır)."""
    return 0.085 + 0.035 * smoothstep(0.2, 0.9, y)


def govde_cizgisi(aphi, yc):
    """Uzun saçta gövdenin kapağın üstüne çıktığı yükseklik: önde/yanda saç çizgisi (yc), arkada tepe arkası."""
    return yc + (0.45 - yc) * smoothstep(1.25, 2.2, aphi)


_GOVDE_R = {}


def _govde_r(ph, y):
    """Saç ekseninden (x = 0, z = -0.1) φ yönünde gövdenin (en kalın kıyafet: gövde + yaka + kapüşon) yarıçapı.
    Uzun saç omuz/sırt/göğüs üstünden bunun dışında döner; kıyafetin içinden geçmez."""
    if "T" not in _GOVDE_R:
        ys = np.linspace(-2.45, -0.85, 161)
        th = np.linspace(-pi, pi, 361)
        R = np.zeros((len(ys), len(th)))
        af = np.linspace(-pi, pi, 1441)
        for i, yy in enumerate(ys):
            r = np.zeros(len(th))
            if yy < -1.18:
                P = _govde_yuzey(af, np.full(len(af), yy), ek=0.045)          # klapa/cep/düğme payı
                a_ = np.arctan2(P[:, 0], P[:, 2] + 0.1); rr = np.hypot(P[:, 0], P[:, 2] + 0.1)
                o = np.argsort(a_)
                r = np.maximum(r, np.interp(th, a_[o], rr[o], period=2 * pi))
            if -1.27 < yy < -0.93:                                            # yakalar (balıkçı, dik yaka, kapüşon yakası)
                r = np.maximum(r, 0.53)
            # kapüşon: ensede elipsoit (merkez (0, -1.22, -0.55), yarı eksen 0.62 / 0.30 / 0.30) + pay
            dy = (yy + 1.22) / 0.34
            if abs(dy) < 1:
                k = np.sqrt(1 - dy * dy)
                ex, ez = 0.66 * k, 0.34 * k
                d = np.stack([np.sin(th), np.cos(th)], 1)
                # ışın (eksenden) ile elipsoit kesitinin en uzak kesişimi
                cz = -0.55 - 0.12 * smoothstep(-1.22, -0.94, yy) + 0.1
                A = (d[:, 0] / ex) ** 2 + (d[:, 1] / ez) ** 2
                B = -2 * d[:, 1] * cz / ez ** 2
                C = (cz / ez) ** 2 - 1
                disk = B * B - 4 * A * C
                t2 = np.where(disk > 0, (-B + np.sqrt(np.maximum(disk, 0))) / (2 * A), 0)
                r = np.maximum(r, t2)
            R[i] = r
        _GOVDE_R["T"] = (ys, th, R)
    ys, th, R = _GOVDE_R["T"]
    ph = np.broadcast_to(np.asarray(ph, float), np.shape(y))
    a_ = (ph + pi) % (2 * pi) - pi
    fi = np.clip((np.asarray(y) - ys[0]) / (ys[1] - ys[0]), 0, len(ys) - 1.0001)
    fj = (a_ + pi) / (2 * pi) * (len(th) - 1)
    i0 = np.floor(fi).astype(int); v = fi - i0
    j0 = np.clip(np.floor(fj).astype(int), 0, len(th) - 2); w = fj - j0
    return (R[i0, j0] * (1 - w) + R[i0, j0 + 1] * w) * (1 - v) + (R[i0 + 1, j0] * (1 - w) + R[i0 + 1, j0 + 1] * w) * v


def sac_govdesi(dalga=0.0, phi0=0.92, y0=0.66, K=9, kalin=0.19, na=104, nt=34, uc_kayma=0.0, arka_boy=0.16, carp=False, kayik=0.0):
    """Uzun saçın gövdesi: kafanın yanlarından ve arkasından omuza inen KALIN, heykel gibi tek hacim (dış + iç yüz).
    Önceki ince perde (7 cm) düz dikey panel gibi duruyordu: yüzün yanında basamak, altta sert kesik kenar.
    Burada: gövde saç kapağının İÇİNDEN başlar, kapağın alt kenarında (saç çizgisi) kapakla aynı kalınlıktadır ve
    aşağı doğru yumuşakça kabarır (kapak kenarı gövdenin içinde kalır: basamak/çıkıntı yok). İç yüz kafayı/boynu
    izler, dış yüz K iri tutamla kabarır; ön kenarlar çeyrek daire kesitle yuvarlanır, uçlar yarım daire kesitle
    içe kıvrılarak kapanır (yuvarlak, dolgun uç), her tutam biraz farklı boyda biter. Yanlarda omuzun hemen üstünde,
    arkada biraz aşağıda sonlanır. φ = 0 yüz önü; gövde φ0..2π-φ0 aralığında."""
    rng = np.random.default_rng(21)
    phis = np.linspace(phi0, 2 * pi - phi0, na)
    t = np.linspace(0, 1, nt)
    faz = rng.uniform(0, 2 * pi, 4)
    s_on = np.minimum(phis - phi0, (2 * pi - phi0) - phis)                    # ön kenara açısal uzaklık
    kenar = np.sqrt(np.clip(1 - (1 - np.clip(s_on / 0.34, 0, 1)) ** 2, 0, 1))  # çeyrek daire: kenarda 0 → içeride 1
    fr = (phis * K / (2 * pi) + 0.12 * np.sin(phis * 2 + faz[0])) % 1.0
    lob = np.sqrt(np.clip(1 - (2 * fr - 1) ** 2, 0, 1))                       # 1: tutam sırtı, 0: oluk
    arka = smoothstep(1.2, 2.2, s_on)
    # uçlar: her tutam kendi boyunda, yuvarlak bir kümeyle biter (düz kesik etek yok)
    tut_no = np.floor(phis * K / (2 * pi) + 0.12 * np.sin(phis * 2 + faz[0])).astype(int)
    tut_boy = rng.uniform(-0.07, 0.07, 64)[tut_no % 64]
    # uc_kayma > 0: kısa gövde (bob: çene hizasında biter); arka_boy: arkada ne kadar daha aşağı iner
    uc = -1.12 + uc_kayma - arka_boy * arka - 0.11 * lob + tut_boy * (0.4 + 0.6 * lob) * (1 - 0.5 * arka)
    if carp:
        # omuzun tam üstündeki (yan) tutamlar omuzda biter; önde göğse, arkada sırta uzun iner (saç omuzda ayrılır)
        aph_ = np.minimum(phis, 2 * pi - phis)
        yan_ = np.exp(-((aph_ - 1.62) / 0.36) ** 2)
        uc = np.where(uc < -1.3, uc + (np.maximum(uc, -1.36 - 0.05 * lob) - uc) * yan_, uc)
        nt = int(max(nt, 34 * (y0 - uc.min()) / 1.8))
        t = np.linspace(0, 1, nt)
    # kapağın saç çizgisi (bu açıda kapağın alt kenarı): _sac_cizgisi kaydırmasıyla aynı
    on_, yan_, ar_ = UZUN_CIZGI[0] + 0.01 + CIZGI_PAY, UZUN_CIZGI[1] - 0.01 + CIZGI_PAY, UZUN_CIZGI[2]
    yc = ((on_ + ar_) / 2 + yan_) / 2 + (on_ - ar_) / 2 * np.cos(phis) + ((on_ + ar_) / 2 - yan_) / 2 * np.cos(2 * phis)
    # arkada gövde kapağın üstüne çok daha yukarıda (tepe arkası) çıkar: ense saç çizgisine kadar kapak görünürse arkadan
    # yatay sırtlı bir "kase" gibi duruyordu; artık arka yüzey tepeden omuza inen dikey tutamlardır
    yc = govde_cizgisi(np.minimum(phis, 2 * pi - phis), yc)
    tb = max(0.76, 1 - 0.34 / max(y0 - float(uc.min()), 0.1))                 # uç yuvarlaması (uzun saçta yalnız son ~30 cm)
    O = np.zeros((na, nt, 3)); I = np.zeros((na, nt, 3)); AO = np.zeros((na, nt))
    # kafa yarıçapı KULAKSIZ kafadan (kulakGizli anahtarı uygulanmış ağ): gövde kulak çıkıntısını izleyince kulak
    # hizasında "kulaklık" gibi bir çıkıntı oluyordu. Uzun saçta kulak zaten gizlenir.
    rho_kulaksiz = lambda ph, ys: kulaksiz_rho(np.full(len(ys), ph), ys)
    for i, ph in enumerate(phis):
        # arkada gövde tepeye (1.0) kadar çıkar ve kapağın DIŞINDA kalır: kapağı ensede kesip geçtiği yerde tırtıklı
        # yatay bir kenar çizgisi kalıyordu; artık arkada kesişim yalnız tepede, kapağın kalın yerinde
        bk_ = smoothstep(1.7, 2.5, min(ph, 2 * pi - ph))
        y0i = y0 + (1.0 - y0) * bk_
        y = y0i + (uc[i] - y0i) * t
        rho = np.minimum(rho_kulaksiz(ph, y), U.kafa_rho(np.full(nt, ph), y) + 0.01)
        # ön kenar yüzü çerçeveler: göz/elmacık hizasında geri çekilir, çeneye doğru öne gelir (düz dikey kenar değil)
        ac = 0.15 * np.exp(-((y - 0.02) / 0.32) ** 2)
        kn = np.sqrt(np.clip(1 - (1 - np.clip((s_on[i] - ac) / 0.34, 0, 1)) ** 2, 0, 1))
        ri = rho.copy()
        for j in range(1, nt):                                                # kafadan aşağı: boyna en çok 0.4 eğimle yaklaşır
            ri[j] = max(rho[j], ri[j - 1] - 0.4 * abs(y[j] - y[j - 1]))
        if carp:
            # gövde (kıyafet, yaka, kapüşon) dışında kal; aradaki çukurlar gergin düz çizgiyle köprülenir (saç omuzdan
            # sırta/göğse dökülür, boyna/koltuk altına yapışmaz)
            ri = np.maximum(ri, _govde_r(ph, y) + 0.035)
            ri = np.maximum(ri, _ust_zarf(y, ri))
        asagi = yc[i] - y                                                     # saç çizgisinin altına uzaklık
        kap = uzun_kapak_kal(y)
        g = smoothstep(0.0, 0.6, asagi)
        pay_ = 0.018        # kapağın eteği sırtsız (U.sac_kabugu sirt_maske): gövde kapaktan dikişsiz kabarır
        # saç çizgisinin ÜSTÜNDE gövde kapağın eteğiyle (sırtsız: kal·0.9875 + 0.004) aynı yüzeyi izler ve çok sığ bir
        # açıyla kapağın üstüne çıkar; altında teğet sürekliliğiyle kabarır → arkadan "kase kenarı"/basamak görünmez
        kapy = kap * 0.9875 + 0.004
        T = np.where(asagi > 0, (kapy + pay_ * 0.5) + (kalin - kapy - pay_ * 0.5) * smoothstep(0.0, 0.55, asagi),
                     kapy + pay_ * 0.5 + 0.035 * bk_ - 0.07 * (smoothstep(-0.06, -0.32, asagi) * (1 - bk_) + smoothstep(y0i - 0.12, y0i, y) * bk_))
        T = T * (1 - 0.3 * (1 - lob[i]) * g) * (0.86 + 0.14 * arka[i])
        if kayik:
            T = T * (1 + kayik * math.sin(ph) * g)                            # tek tarafa düşen hacim (yandan ayrık)
        # kulak hizasında gövde hafifçe kabarır: köküne çekilmiş kulaktan kalan kenar saçın altında kalır
        aph = min(ph, 2 * pi - ph)
        T = T + 0.115 * math.exp(-((aph - 1.62) / 0.42) ** 2) * np.exp(-((y - (KULAK[1] - 0.13)) / 0.36) ** 2)
        if dalga:
            # dalga: tutamlar S biçiminde yana salınır (aşağıda php) ve kalınlık aynı fazda kabarıp iner → siluet de dalgalı
            T = T * (1 + 2.6 * dalga * np.sin(y * 11.5 + faz[2] + tut_no[i] * 1.7) * g)
        c = np.clip((t - tb) / (1 - tb), 0, 1)
        prof = np.sqrt(np.clip(1 - c ** 2, 0, 1))                             # uçta yarım daire kesit
        kivrim = 0.07 * c ** 2                                                # uç içe kıvrılır
        ro = ri + T * kn * (0.5 + 0.5 * prof) - kivrim - 0.012 * (1 - kn)     # kenarın ötesi derinin altında kalır
        rn = ri + T * kn * (0.5 - 0.5 * prof) - kivrim - 0.012 * (1 - kn)
        php = ph + dalga * np.cos(y * 11.5 + faz[2] + ph * 1.2) * g / np.maximum(ro, 0.3)
        O[i] = np.stack([ro * np.sin(php), y, -0.1 + ro * np.cos(php)], 1)
        I[i] = np.stack([rn * np.sin(php), y, -0.1 + rn * np.cos(php)], 1)
        AO[i] = (1 - 0.5 * (1 - lob[i] ** 0.6) * g) * (0.8 + 0.2 * smoothstep(0.0, 0.3, asagi)) * (0.75 + 0.25 * kenar[i])
    V = np.concatenate([O.reshape(-1, 3), I.reshape(-1, 3)])
    n0 = na * nt
    idx = lambda i, j, ic=0: ic * n0 + i * nt + j
    F = []
    for i in range(na - 1):
        for j in range(nt - 1):
            F += [(idx(i, j), idx(i, j + 1), idx(i + 1, j + 1)), (idx(i, j), idx(i + 1, j + 1), idx(i + 1, j))]
            F += [(idx(i, j, 1), idx(i + 1, j + 1, 1), idx(i, j + 1, 1)), (idx(i, j, 1), idx(i + 1, j, 1), idx(i + 1, j + 1, 1))]
        F += [(idx(i, 0), idx(i + 1, 0), idx(i + 1, 0, 1)), (idx(i, 0), idx(i + 1, 0, 1), idx(i, 0, 1))]      # üst kenar (kapağın içinde)
    a, b, c_ = V[F[0][0]], V[F[0][1]], V[F[0][2]]
    if np.dot(np.cross(b - a, c_ - a), (a + b + c_) / 3 - np.array([0, a[1], -0.1])) < 0:
        F = [f[::-1] for f in F]
    Tg = np.gradient(O, axis=1).reshape(-1, 3)
    Tg = np.concatenate([Tg, Tg])
    ao = np.concatenate([AO.reshape(-1), np.full(n0, 0.38)])
    ren = U.teget_renk(Tg, ao)
    u = 2.0 + (phis / (2 * pi) * 9.0)[:, None] * np.ones((1, nt))
    v = (t * 2.2)[None] * np.ones((na, 1))
    UVp = np.stack([u.reshape(-1), v.reshape(-1)], 1)
    for kk, uv in zip(_anahtar(V), np.concatenate([UVp, UVp])):
        _UVH[kk] = tuple(uv)
    return V, F, ren


_KABUK = set()


def ince_kabuk_t(h, kal):
    """İnce (kafa derisi / kazıtma) kabuğunun kalınlığı. Kenar kuralı U.sac_kabugu ile aynı: saç çizgisinin iki yanında
    kalınlık işaretli uzaklığın doğrusal fonksiyonu → deriyle kesişim tam saç çizgisi eğrisinde, zigzagsız.
    Kulak çevresinde (yumuşak bir daire boyunca) kabuk deriye gömülür: kulak saç rengine boyanmaz."""
    s = U.kenar_s(h)
    rk = np.nan_to_num(np.asarray(U.r_kafa(), float), nan=1.0)
    P0 = U._SD_TAM * rk[:, None]
    dk = np.minimum(np.linalg.norm(P0 - KULAK, axis=1), np.linalg.norm(P0 - KULAK * np.array([-1, 1, 1]), axis=1))
    s = U.smin(s, (dk - 0.30) * 0.8, 0.02)
    t = np.where(s > 0, kal * (1 - np.exp(-np.maximum(s, 0) / kal)), s)
    return np.maximum(t, -0.05), s


def tiras_kabugu():
    """Kısa kazıtma: deri üstünde ince, temiz kabuk; kenarı pürüzsüz saç çizgisinde, gölgelendirici deride yumuşak
    geçişle sürdürür (sert bant ya da testere yok)."""
    h = lambda P: U.smax(U.H(P) - 0.016, U.sac_cizgisi(P, 0.6, 0.08, -0.45) * 0.8, 0.008)
    t, s = ince_kabuk_t(h, 0.016)
    V, F, kul = U.kabuk_ag(t, sinir=-0.012)
    D = U._SD_TAM[kul]
    ao = 0.82 + 0.18 * smoothstep(0.0, 0.05, s[kul])
    return V, F, U.teget_renk(U.teget(D, U.akis_tepeden((0, 0.6, -0.8))(D)), ao)


def deri_kabugu():
    """Saç altı: ince, saç renkli kafa derisi kabuğu (Rain saçının aralıklarında kafa derisi görünmesin)."""
    h = lambda P: U.smax(U.H(P) - 0.012, U.sac_cizgisi(P, 0.62, 0.08, -0.6) * 0.8, 0.008)
    t, _ = ince_kabuk_t(h, 0.013)
    V, F, kul = U.kabuk_ag(t, sinir=-0.012)
    D = U._SD_TAM[kul]
    # kabuk = saç dibi: gölgelendirici (UV0.y = 1) onu deriye boyanan saç çizgisiyle AYNI düz kök rengine boyar →
    # kabuk kenarı (ızgara testeresi) ile boyalı deri arasında renk sıçraması, alında açık bant kalmaz
    ao = np.full(len(V), 0.9)
    ren = U.teget_renk(U.teget(D, U.akis_tepeden((0, 0.6, -0.8))(D)), ao)
    _KABUK.update(_anahtar(V))
    return V, F, ren


_KSZ = []


def kulaksiz_rho(phs, ys):
    """Kulaksız kafanın (kulakGizli anahtarı uygulanmış) φ açısı ve y yüksekliğindeki yarıçapı (eksen x=0, z=−0.1).
    Uzun saçın gövdesi ve ön tutamları kulak çıkıntısını izlemesin (kulak biçimli yumru olmasın)."""
    if not _KSZ:
        # kulak üçgenleri tümüyle atılır (anahtar kulağı yalnız küçültür: küçülmüş kulak da gövdede kulak biçimli kabartı
        # yapıyordu); deliğe düşen ışınların yarıçapı aynı açıdaki üst/alt komşulardan aradeğerlenir
        kul = np.abs(KAFA["K"]["kulakGizli"]).max(1) > 1e-3
        Tk = KAFA["T"][~kul[KAFA["T"]].any(1)]
        _KSZ.append(BVHTree.FromPolygons([tuple(v) for v in KAFA["V"]], [tuple(int(i_) for i_ in t_) for t_ in Tk]))
        _KSZ.append((float(KAFA["V"][kul, 1].min()) - 0.04, float(KAFA["V"][kul, 1].max()) + 0.04))

    def isin_(ph, yy):
        d = Vector((math.sin(ph), 0, math.cos(ph)))
        loc, nor, _, dist = _KSZ[0].ray_cast(Vector((0, yy, -0.1)) + d * 1.9, -d, 1.9)
        return 1.9 - dist if loc is not None else 0.0
    ya, yu = _KSZ[1]
    out = np.zeros(len(ys))
    for j, (ph, yy) in enumerate(zip(phs, ys)):
        r = isin_(ph, yy)
        if ya < yy < yu and abs(math.sin(ph)) > 0.6:
            ra, ru = isin_(ph, ya), isin_(ph, yu)
            w = (yy - ya) / (yu - ya)
            ri = ra + (ru - ra) * w + 0.03 * math.sin(pi * w)        # kafatası dışbükey: doğrusal aradeğerin biraz dışı
            r = ri if (r < 0.35 or r > ri) else r
        out[j] = r
    return out


def kulak_oyugu(h, r=0.33):
    """Saç hacminden kulak çevresini oyar (kıvırcık gibi kalın kabuklar kulağın üstünde yumru yapmasın)."""
    def f(P):
        dk = np.minimum(np.linalg.norm(P - KULAK, axis=1), np.linalg.norm(P - KULAK * np.array([-1, 1, 1]), axis=1))
        return U.smax(h(P), (r - dk) * 0.8, 0.05)
    return f


def yuz_tutamlari(dalga=0.0, tohum=31, alt=None, ic=True):
    """Uzun saçın yüzü çerçeveleyen iri ön tutamları (perçem): tepedeki ayrıktan başlar, alnın köşesini ve şakağı
    yumuşak bir kavisle örtüp yanaktan aşağı süzülür, gövdenin ön kenarına karışır. Düz/köşeli saç çizgisi ve gövdenin
    dikey ön kenarı bu tutamların altında kalır: alın kemer biçiminde açılır (Memoji uzun saçı)."""
    rng = np.random.default_rng(tohum)
    n = 34
    t = np.linspace(0, 1, n)
    parcalar = []
    # (başlangıç φ, süpürme, y0, y1, taban ofseti, genişlik, kalınlık, süpürmenin bittiği t)
    tanim = [(0.05, 0.95, 0.985, -1.00, 0.030, 0.200, 0.064, 1.25),
             (0.24, 1.10, 0.995, -1.10, 0.010, 0.215, 0.060, 1.10)]
    _TEL_BORU[0] = True
    for yan in (1, -1):
        for k, (p0, sw, ya, yb, of, gen, kal, ts) in enumerate(tanim):
            faz = rng.uniform(0, 2 * pi)
            if alt is not None:                         # kısa saç (bob): tutamlar çene hizasında biter
                yb = alt + 0.04 * k
            if not ic and k == 0:                       # perçemli: alnı perçem örter, ayrık yanındaki iç tutam yok
                continue
            yb2 = yb + rng.uniform(-0.04, 0.04)
            y = ya + (yb2 - ya) * t ** 1.12
            # süpürme yüksekliğe bağlı: saç çizgisinde ayrığın hemen yanında, kaş hizasında şakakta, yanakta yüzün kenarında
            ph = p0 + sw * np.sin(np.clip((0.93 - y) / 1.15, 0, 1) * pi / 2) ** ts - 0.05 * smoothstep(0.62, 1.0, t)
            g = smoothstep(0.25, 0.6, t)
            if dalga:
                ph = ph + 0.8 * dalga * np.sin(y * 11.5 + faz) * g
            rho = np.minimum(kulaksiz_rho(ph * yan, y), U.kafa_rho(ph * yan, y) + 0.01)
            if alt is not None and alt < -1.2:                                    # göğse inen uzun tutam: kıyafetin dışında
                rho = np.maximum(rho, _govde_r(ph * yan, y) + 0.03)
            r = rho.copy()
            for i in range(1, n):                       # çene altında saç dümdüz iner: boyna yapışmaz
                r[i] = max(rho[i], r[i - 1] - 0.022)
            kap = uzun_kapak_kal(y) * smoothstep(0.25, 0.6, y)      # tepede kapağın ÜSTÜNDE başlar
            r = r + kap + of + 0.035 * np.sin(pi * np.clip(t * 1.1, 0, 1)) + (0.5 * dalga * np.cos(y * 11.5 + faz) * g if dalga else 0)
            r = r - 0.05 * smoothstep(0.86, 1.0, t)                 # uç hafifçe içe kıvrılır
            php = ph * yan
            Bp = np.stack([r * np.sin(php), y, -0.1 + r * np.cos(php)], 1)
            gg = gen * (0.5 + 0.5 * smoothstep(0.0, 0.3, t)) * (1 - 0.8 * smoothstep(0.62, 1.0, t) ** 1.5)
            kk = kal * (0.55 + 0.45 * smoothstep(0.0, 0.25, t)) * (1 - 0.7 * smoothstep(0.7, 1.0, t))
            disa = np.stack([np.sin(php), 0.25 * np.ones(n), np.cos(php)], 1)
            V, F, Tv, ao = U.tutam_borusu(Bp, gg, kk, disa, m=12)
            # pişmiş rampa: kökte hafif koyu, uçta açık; tutamın alt kenarı (yüze bakan) koyu
            ramp = np.concatenate([np.repeat(0.78 + 0.22 * smoothstep(0.0, 0.5, t), 12), [0.78, 1.0]])
            parcalar.append(U.boru_parca(V, F, Tv, ao * ramp * (0.94 + 0.06 * (k == 0))))
    _TEL_BORU[0] = False
    return U.birlestir(*parcalar)


def orgu_yolu(yol, olcek=1.0):
    """Verilen yol boyunca üç tutamlı örgü (+ uçta püskül)."""
    n = len(yol)
    t = np.linspace(0, 1, n)
    T_ = U.nrm(np.gradient(yol, axis=0))
    e1 = U.nrm(np.cross(T_, np.tile([0, 0, 1.0], (n, 1)) + np.array([0.0, 0, 0])) + 1e-9)
    e2 = np.cross(T_, e1)
    parcalar = []
    for k in range(3):
        f = 2 * pi * k / 3
        a = t * 2 * pi * 7.5 + f
        r = 0.055 * olcek * (1 - 0.35 * t)
        B = yol + (r * np.sin(a) * 1.5)[:, None] * e1 + (r * np.cos(a))[:, None] * e2
        g = 0.07 * olcek * (1 - 0.4 * t) * (0.7 + 0.3 * smoothstep(0, 0.1, t))
        kk = 0.045 * olcek * (1 - 0.4 * t)
        disa = np.sin(a)[:, None] * e1 + np.cos(a)[:, None] * e2
        V, F, Tv, ao = U.tutam_borusu(B, g, kk, disa, m=8)
        parcalar.append(U.boru_parca(V, F, Tv, ao))
    B = yol[-1] + T_[-1] * np.linspace(0, 0.2, 10)[:, None]
    V, F, Tv, ao = U.tutam_borusu(B, 0.06 * olcek * (1 - 0.8 * np.linspace(0, 1, 10)), np.full(10, 0.04 * olcek), np.tile(e2[-1], (10, 1)), m=8)
    parcalar.append(U.boru_parca(V, F, Tv, ao))
    return U.birlestir(*parcalar)


def orgu(bas_nokta, n=48):
    """Üç tutamlı örgü: banttan aşağı inen yol çevresinde faz kaydırmalı üç tutam."""
    yol = np.stack([np.zeros(n), np.linspace(0, -1.35, n), np.zeros(n)], 1) + bas_nokta
    t = np.linspace(0, 1, n)
    yol[:, 2] -= 0.18 * np.sin(t * pi * 0.5)
    yol = sdf_itme(yol, 0.1)
    parcalar = []
    for k in range(3):
        f = 2 * pi * k / 3
        a = t * 2 * pi * 5.5 + f
        r = 0.055 * (1 - 0.35 * t)
        B = yol + np.stack([r * np.sin(a) * 1.5, np.zeros(n), r * np.cos(a)], 1)
        g = 0.07 * (1 - 0.4 * t) * (0.7 + 0.3 * smoothstep(0, 0.1, t))
        kk = 0.045 * (1 - 0.4 * t)
        disa = np.stack([np.sin(a), np.zeros(n), np.cos(a)], 1)
        V, F, Tv, ao = U.tutam_borusu(B, g, kk, disa, m=8)
        parcalar.append(U.boru_parca(V, F, Tv, ao))
    # uçta küçük püskül
    B = yol[-1] + np.stack([np.zeros(10), np.linspace(0, -0.22, 10), np.zeros(10)], 1)
    V, F, Tv, ao = U.tutam_borusu(B, 0.06 * (1 - 0.8 * np.linspace(0, 1, 10)), np.full(10, 0.04), np.tile([0, 0, -1.0], (10, 1)), m=8)
    parcalar.append(U.boru_parca(V, F, Tv, ao))
    return U.birlestir(*parcalar)


def sac_modelleri():
    """(kod, ad, kulakGizle, üretici) — üretici → (V, F, ren) (UV: _UVH + Rain UV'si EK_UV'de)."""
    eski = {kod: (ad, ur, kulak) for kod, ad, ur, kulak in U.sac_stilleri()}
    bant_c = taban(yukle("sac_bant")["V"]).mean(0)

    def rain_ile(ekler=(), **kw):
        def f():
            parcalar = [deri_kabugu()]
            rp = rain_sac_parca(**kw)
            for V, T, ren, UV in rp:
                parcalar.append((V, [tuple(x) for x in T], ren))
                for kk, uv in zip(_anahtar(V), UV):
                    _UVH[kk] = tuple(uv)
            for e in ekler:
                parcalar.append(e())
            return U.birlestir(*parcalar)
        return f

    def uzun_heykel(dalga, tohum, cizgi=UZUN_CIZGI, akis=None, govde=None, tutam=None, ekler=(), ayrik=(0.0, 0.03)):
        # Memoji uzun saçı: ortadan ayrık, iki yana akan iri tutamlı hacimli kapak + omuza inen kalın gövde (tek heykel).
        # Rain'in arkaya toplanmış üst saçı uzun saçın gövdesiyle birleşmiyordu (kulak hizasında çıkıntı/basamak).
        def f():
            kap = kulak_oyugu(lambda P: U.smax(U.H(P) - uzun_kapak_kal(P[:, 1]), U.sac_cizgisi(P, *cizgi) * 0.5, 0.04), 0.4)
            rk_ = np.nan_to_num(np.asarray(U.r_kafa(), float), nan=1.0)
            # kapağın eteğinde (saç çizgisine yakın) sırtlar söner: kapak gövdeye dikişsiz karışır (kase kenarı görünmez)
            def etek(D_):
                P_ = D_ * rk_[:, None]
                yc_ = P_[:, 1] + U.sac_cizgisi(P_, *UZUN_CIZGI)
                aph_ = np.abs(np.arctan2(P_[:, 0], P_[:, 2] + 0.1))
                m_ = smoothstep(0.05, 0.35, P_[:, 1] - govde_cizgisi(aph_, yc_))
                # arkada gövdenin kapağa girdiği bölgede (tepe arkası → ense) kapak pürüzsüz: sırtlar gövde yüzeyini
                # delip arkada tırtıklı yatay bir kenar çizgisi bırakıyordu; sırtlar yalnız tepede kalır
                arka_ = smoothstep(1.6, 2.2, aph_)
                return m_ * (1 - arka_) + m_ * smoothstep(1.0, 1.12, P_[:, 1]) * arka_
            A = U.sac_kabugu(kap, akis or U.akis_ayrik(0.0, 1.0, 0.05), 0.1, 0.9, 0.12, 0.65, 0.45, tohum=tohum, oluk=((1, 0, 0), 16), yumusat=2,
                             ayrik=ayrik, sirt_maske=etek)
            return U.birlestir(A, sac_govdesi(dalga, **(govde or {})), yuz_tutamlari(dalga, tohum + 30, **(tutam or {})), *[e() for e in ekler])
        return f




    def kivircik_kabugu():
        h = kulak_oyugu(lambda P: U.smax(U.H(P) - 0.13, U.sac_cizgisi(P, 0.6, 0.0, -0.55) * 0.8, 0.05))
        return U.sac_kabugu(h, bukle=(0.15, 0.085), taban=0.66, tohum=4, yumusat=1)

    def yarim_topuz():
        # yarım toplu: tepe arkasında, uzun saç kapağının üstünde küçük topuz (alt saç omuza açık iner)
        V, F, ren = U.topuz()
        c0 = np.array([0, 1.0, -0.38])
        # konum: tepe arkasında uzun saç kapağının dış yüzü (bant_c kısa Rain saçına göreydi, uzun kapakta havada kalıyordu)
        yb = 0.78
        rb = float(np.asarray(U.kafa_rho(np.array([pi]), np.array([yb])), float).reshape(-1)[0]) + uzun_kapak_kal(yb) + 0.09
        V = (V - c0) * 1.25 + np.array([0.0, yb, -0.1 - rb])
        return V, F, ren

    def akis_percem(p):
        # perçem: alında tutamlar aşağı ve hafifçe öne akar; tepede ve arkada ortadan ayrık akış sürer
        a = U.akis_ayrik(0.0, 1.0, 0.05)(p)
        b = U.teget(p, np.tile([0.12, -1.0, 0.3], (len(p), 1)))
        w = smoothstep(0.3, 0.75, p[:, 2]) * smoothstep(0.92, 0.55, p[:, 1])
        return U.nrm(a * (1 - w)[:, None] + b * w[:, None])

    def uzun_kivircik():
        # uzun kıvırcık: bukleli kalın kapak + omuz altına inen, iri dalgalı (bukle bukle) hacimli gövde
        A = kivircik_kabugu()        # kısa kıvırcıkla aynı bukleli kapak (yeni kabuk örgü bere gibi halkalı duruyordu)
        G = sac_govdesi(0.15, kalin=0.27, K=14, uc_kayma=-0.3, arka_boy=0.08, carp=True, nt=50)
        return U.birlestir(A, G)

    def erkek_topuz_ek():
        # erkek topuzu: geriye taranmış saç, ensenin üstünde (bant hizasında) küçük, toplu topuz
        V, F, ren = U.topuz()
        c0 = np.array([0, 1.0, -0.38])
        V = (V - c0) * 0.82 + bant_c + np.array([0, 0.02, -0.07])
        return V, F, ren

    def iki_orgu():
        # iki yandan örgü: ortadan ayrık uzun saç kapağı; kulak arkasından başlayan iki örgü omuzun önünden göğse iner
        kap = kulak_oyugu(lambda P: U.smax(U.H(P) - uzun_kapak_kal(P[:, 1]), U.sac_cizgisi(P, *UZUN_CIZGI) * 0.5, 0.04), 0.4)
        A = U.sac_kabugu(kap, U.akis_ayrik(0.0, 1.0, 0.05), 0.1, 0.9, 0.12, 0.65, 0.45, tohum=41, oluk=((1, 0, 0), 16), yumusat=2,
                         ayrik=(0.0, 0.03))
        parcalar = [A]
        for s in (1, -1):
            n = 60
            tt = np.linspace(0, 1, n)
            y = 0.02 - 1.62 * tt
            ph = s * (2.0 - 1.05 * smoothstep(0.0, 0.55, tt))                  # kulak arkasından omuzun önüne döner
            r = np.maximum(U.kafa_rho(ph, y) + 0.1, _govde_r(ph, y) + 0.085)
            r = np.maximum(r, _ust_zarf(y, r))
            yol = np.stack([r * np.sin(ph), y, -0.1 + r * np.cos(ph)], 1)
            parcalar.append(orgu_yolu(yol, 0.85))
        return U.birlestir(*parcalar)

    def topuz_ek():
        V, F, ren = U.topuz()
        c0 = np.array([0, 1.0, -0.38])
        V = V - c0 + bant_c + np.array([0, 0.06, -0.12])
        return V, F, ren

    M = [
        ("kisa", "Kısa", False, rain_ile(kuyruk=False, sikistir=0.45, yuz_tutami=False)),
        ("tiras", "Kısa Kazıtma", False, tiras_kabugu),
        ("yan_ayrik", "Yan Ayrık", False, rain_ile(kuyruk=False, sikistir=0.7, yuz_tutami=False, ayna=True)),
        ("kivircik", "Kıvırcık", False, kivircik_kabugu),
        ("dalgali", "Dalgalı", True, uzun_heykel(0.085, 5)),
        ("uzun", "Uzun Düz", True, uzun_heykel(0.0, 8)),
        ("kakul", "Kâküllü Kısa", False, rain_ile(kuyruk=False, sikistir=0.55, yuz_tutami=True)),
        ("atkuyrugu", "At Kuyruğu", False, rain_ile(kuyruk=True)),
        ("orgu", "Örgü", False, rain_ile([lambda: orgu(bant_c + np.array([0, -0.05, -0.05]))], kuyruk=False)),
        ("topuz", "Topuz", False, rain_ile([topuz_ek], kuyruk=False)),
        ("afro", "Afro", True, eski["afro"][1]),
        ("bob", "Kısa Bob", True, uzun_heykel(0.0, 13, govde=dict(uc_kayma=0.37, arka_boy=0.02, kalin=0.2), tutam=dict(alt=-0.74))),
        ("yarim_toplu", "Yarım Toplu", True, uzun_heykel(0.04, 17, ekler=[yarim_topuz])),
        ("percemli", "Perçemli Uzun", True, uzun_heykel(0.0, 19, cizgi=PERCEM_CIZGI, akis=akis_percem, tutam=dict(ic=False), ayrik=None)),
        ("omuz", "Omuz Hizası", True, uzun_heykel(0.03, 23, govde=dict(uc_kayma=0.1, arka_boy=0.05, carp=True), tutam=dict(alt=-1.0))),
        ("dalgali_uzun", "Omuz Altı Dalgalı", True, uzun_heykel(0.08, 27, govde=dict(uc_kayma=-0.42, arka_boy=0.18, carp=True, nt=50), tutam=dict(alt=-1.45))),
        ("bel", "Bel Hizası Uzun", True, uzun_heykel(0.0, 31, govde=dict(uc_kayma=-0.92, arka_boy=0.1, carp=True, nt=70), tutam=dict(alt=-1.62))),
        ("yan_uzun", "Yandan Ayrık Uzun", True, uzun_heykel(0.025, 37, akis=U.akis_ayrik(0.24, 1.0, 0.05), ayrik=(0.24, 0.03), govde=dict(uc_kayma=-0.3, arka_boy=0.12, carp=True, kayik=0.22, nt=46), tutam=dict(ic=False, alt=-1.35))),
        ("uzun_kivircik", "Uzun Kıvırcık", True, uzun_kivircik),
        ("erkek_topuz", "Erkek Topuzu", False, rain_ile([erkek_topuz_ek], kuyruk=False, sikistir=0.8, yuz_tutami=False)),
        ("iki_orgu", "İki Yandan Örgü", False, iki_orgu),
    ]
    return M


# Saç çizgisi (alın/şakak sınırı), kabuğun deriye girdiği eğri: y = A + B·cos(φ) + C·cos(2φ), φ = atan2(x, z).
# Ten gölgelendiricisi bu eğrinin biraz altına kadar deriyi yumuşak geçişle saç rengine boyar; kabuğun ızgara
# kenarı (testere) boyalı bölgede kalır, görünen saç çizgisi pürüzsüz olur. Değerler uret.py stillerinin
# sac_cizgisi çağrılarından (Rain kafası için _sac_cizgisi kaydırmasıyla) gelir.
CIZGI = {"tiras": (0.6, 0.08, -0.45), "kivircik": (0.6, 0.0, -0.55), "afro": (0.56, -0.12, -0.62),
         "uzun": UZUN_CIZGI, "dalgali": UZUN_CIZGI, "bob": UZUN_CIZGI, "yarim_toplu": UZUN_CIZGI, "percemli": UZUN_CIZGI,
         "omuz": UZUN_CIZGI, "dalgali_uzun": UZUN_CIZGI, "bel": UZUN_CIZGI, "yan_uzun": UZUN_CIZGI, "uzun_kivircik": UZUN_CIZGI, "iki_orgu": UZUN_CIZGI}


def cizgi_katsayi(kod):
    on_, yan, arka = CIZGI.get(kod, (0.62, 0.08, -0.6))
    on_, yan = on_ + 0.01, yan - 0.01
    B = (on_ - arka) / 2
    A = ((on_ + arka) / 2 + yan) / 2
    C = ((on_ + arka) / 2 - yan) / 2
    return [round(A, 5), round(B, 5), round(C, 5)]


def saclar_olustur(yalniz=None):
    liste = []
    for kod, ad, kulak, uretici in sac_modelleri():
        if yalniz and kod not in yalniz:
            continue
        for ek, (na, nr) in (("", (210, 126)), ("_d", (110, 66))):   # tam: stüdyo; _d: küçük çizimler
            cozunurluk(na, nr)
            _UVH.clear(); _KABUK.clear()
            _TEL_BORU[0] = False
            V, F, ren = uretici()
            ad_n = "sac_" + kod + ek
            ob = U.nesne(ad_n, V, F, ren, duzelt=kod in ("topuz", "dalgali", "uzun", "kakul", "orgu", "bob", "yarim_toplu", "percemli", "omuz", "dalgali_uzun", "bel", "yan_uzun", "uzun_kivircik", "erkek_topuz", "iki_orgu"))
            kb = np.array([kk in _KABUK for kk in _anahtar(V)], float)
            U.EK[ad_n] = {"u": sac_uv(kod, V), "b": kb}
            sk = sekil_alanlari(V)
            sk["bereBas"] = sac_basma("bere", V); sk["kepBas"] = sac_basma("kep", V)   # başlık altında saç kafaya yatar
            anahtar_yaz(ob, {a: sk[a] for a in SAC_SIRA + ["bereBas", "kepBas"]}, SAC_SIRA + ["bereBas", "kepBas"])
        _TEL_BORU[0] = False
        cozunurluk(210, 126)
        parlak = {"afro": 0.07, "kivircik": 0.12, "tiras": 0.12, "uzun_kivircik": 0.12}.get(kod, 0.55)
        liste.append(dict(kod=kod, ad=ad, nesne="sac_" + kod, kulakGizle=kulak, parlak=parlak, doku=True, cizgi=cizgi_katsayi(kod),
                          gecis={"tiras": 0.13, "kivircik": 0.08, "afro": 0.08}.get(kod, 0.06)))
    return liste


# ════════════════════════ Sakal ════════════════════════
SAKALLAR = [("kirli", "Kirli Sakal"), ("biyik", "Bıyık"), ("keci", "Keçi Sakalı"), ("kisa", "Kısa Sakal"), ("tam", "Tam Sakal")]
SAKAL_ANAHTAR_ON = ("mouth", "jaw", "cheek", "yuz", "cene", "yanak", "dudak", "agiz", "yas", "elmacik")


def biyik_sekli(P):
    """Memoji bıyığı: ortada filtrum çentiği olan, ağız köşelerine doğru aşağı kıvrılıp incelen iki yumuşak kanat
    (önceki tek Gauss lekesi 'hamur topağı' gibi duruyordu)."""
    x, y = P[:, 0], P[:, 1]
    ax = np.abs(x) / 0.25
    yc = AGIZ[1] + 0.09 - 0.045 * ax ** 2                    # merkez çizgisi: köşelere doğru iner
    h = 0.048 * np.clip(1 - ax ** 2, 0, 1) ** 0.85 + 0.004   # yarı kalınlık: uçlara doğru sivrilir
    # kesit kubbe (yarım elips): düz tepeli bant "yapıştırılmış hilal" gibi duruyordu, hacmi ve gölgesi yoktu
    govde = np.sqrt(np.clip(1 - (np.abs(y - yc) / h) ** 2, 0, 1))
    centik = 0.55 + 0.45 * smoothstep(0.0, 0.035, np.abs(x))
    return govde * (0.5 + 0.5 * np.clip(1 - ax ** 2, 0, 1)) * (1 - smoothstep(0.92, 1.05, ax)) * centik * smoothstep(-0.1, 0.25, P[:, 2] - AGIZ[2] + 0.35)


def sakal_kalinlik(kod, P):
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    on = smoothstep(-0.3, 0.15, z)
    wd = g3(P, AGIZ + np.array([0, -0.012, 0]), (0.285, 0.098, 0.3))     # dudaklar ve köşeleri açık kalsın (ağız çevresi temiz)
    dudak_disi = 1 - smoothstep(0.22, 0.62, wd)
    burun_disi = 1 - g3(P, BURUN + np.array([0, 0.02, 0]), (0.14, 0.13, 0.25))
    biyik = biyik_sekli(P)
    ax = np.clip(np.abs(x) / 0.85, 0, 1)
    # yanak çizgisi: favoriden ağız köşesine hafif sarkan eğri (düz çapraz çizgi köşeli duruyordu)
    cizgi = (-0.25 - 0.40 * (1 - ax) ** 0.75) - y
    alt = smoothstep(0.0, 0.07 if kod != "kirli" else 0.3, cizgi + (0.06 if kod == "kirli" else 0.0)) * on * (1 - smoothstep(-1.08, -1.25, y))
    # favori: şakakta, kulağın ÖNÜNDE yüz yanında dik şerit (önceki merkez kulak hizasındaydı → kulak üstüne biniyordu)
    favori = g3(np.stack([np.abs(x), y, z], 1), (0.73, -0.2, 0.15), (0.07, 0.3, 0.08))
    if kod == "kirli":
        t = 0.004 * np.clip(alt + favori + biyik, 0, 1)
    elif kod == "biyik":
        t = 0.05 * biyik
    elif kod == "keci":
        cu = g3(P, CENE + np.array([0, 0.06, -0.05]), (0.12, 0.16, 0.35))
        kenar = sum(g3(P, np.array([s * 0.21, AGIZ[1] - 0.06, AGIZ[2]]), (0.045, 0.09, 0.3)) for s in (1, -1))
        t = 0.022 * np.clip(cu * 1.4 + biyik + kenar * 0.8, 0, 1) ** 0.8
    elif kod == "kisa":
        t = 0.018 * np.clip(alt + favori + biyik, 0, 1)
    else:
        cu = g3(P, CENE, (0.35, 0.22, 0.5))
        t = (0.04 + 0.03 * cu) * np.clip(alt + favori + biyik, 0, 1) + 0.025 * cu * alt
    # sakal çene hattında biter: favori kulağın önünde, alt sınır çene altında (boyun ve ense boş kalır).
    # Önceki maske z > -0.3'e kadar uzanıyordu: kısa/tam sakal kulak arkası ve enseye kadar siyah kütle oluyordu.
    # arka sınır: kulak hizasında kulağın ön kenarının önünde (z > ~0.07), çene altına inerken hafifçe geriye açılır
    zsinir = 0.07 + (-0.06 - 0.07) * smoothstep(-0.62, -0.9, y)
    kulak_onu = smoothstep(zsinir - 0.02, zsinir + 0.06, z)
    kulak_disi = 1 - smoothstep(0.77, 0.82, np.abs(x)) * smoothstep(-0.62, -0.48, y)     # kulak ve memesi (yüzden dışa taşan kısım) hep açık
    boyun = smoothstep(-1.12, -0.98, y) + (1 - smoothstep(-1.12, -0.98, y)) * smoothstep(0.2, 0.42, z) * smoothstep(-1.2, -1.1, y)
    kulak_yok = 1 - smoothstep(0.76, 0.84, np.abs(x)) * smoothstep(KULAK[2] + 0.22, KULAK[2] + 0.1, z) * smoothstep(-0.55, -0.42, y)   # kulağın kendisi boyanmaz
    return t * dudak_disi * burun_disi * np.clip(kulak_disi, 0, 1) * kulak_onu * np.clip(boyun, 0, 1) * kulak_yok


def sakallar_olustur():
    p = KAFA
    V, T = p["V"], p["T"]
    N = U.dikis_kaynak(V, U.normaller(V, T))
    liste = []
    for kod, ad in SAKALLAR:
        t = sakal_kalinlik(kod, V)
        # kalınlık alanı ağ komşuluğunda yumuşatılır: kaba ağda eşik kenarı basamaklı/köşeli çıkıyordu
        for _ in range(9 if kod == "kirli" else 2):       # kirli sakal: geniş, yumuşak geçiş (kaba ağda köşeli kenar görünmez)
            top = np.zeros(len(V)); say_ = np.zeros(len(V))
            for a_, b_ in ((0, 1), (1, 2), (2, 0)):
                np.add.at(top, T[:, a_], t[T[:, b_]]); np.add.at(say_, T[:, a_], 1.0)
                np.add.at(top, T[:, b_], t[T[:, a_]]); np.add.at(say_, T[:, b_], 1.0)
            t = 0.5 * t + 0.5 * top / np.maximum(say_, 1)
        sec = t > 0.0012
        Fm = sec[T].any(1)
        kul = np.unique(T[Fm])
        yeni = -np.ones(len(V), np.int64); yeni[kul] = np.arange(len(kul))
        P = V[kul] + N[kul] * (t[kul] - 0.0015)[:, None]
        F = [tuple(yeni[f]) for f in T[Fm]]
        asagi = U.teget(N[kul], np.tile([0, -1.0, 0.3], (len(P), 1)))
        # hacim gölgesi (pişmiş): kabuğun aşağı bakan yüzleri koyu → bıyık/sakal kabarık okunur (beyaz sakalda da)
        Ns = U.normaller(P, np.array(F, np.int64))
        ren = U.teget_renk(asagi, (0.6 + 0.4 * smoothstep(0, 0.025, t[kul])) * (0.66 + 0.34 * smoothstep(-0.45, 0.35, Ns[:, 1])))
        ob = U.nesne("sakal_" + kod, P, F, ren)
        # UV0.y (b): kenar alfası — sakal kalınlığı sıfıra inerken deriye yumuşakça karışır (keskin kabuk kenarı yok)
        tk = t[kul]
        # kenar alfası yalnız en uçta (deriden < 8 mm): kalınlıkla orantılı alfa, çene kenarında deriden kalkmış yarı
        # saydam kabuk bırakıyordu (arkasından zemin görünen açık gri hale)
        alfa = smoothstep(0.0012, 0.022 if kod == "tam" else 0.012, tk)      # tam sakal: çene altında geniş geçiş (kaba ağda bloklu kenar görünmez)
        if kod == "kirli":
            a_ = np.clip(tk / 0.004, 0, 1)
            alfa = a_ * a_ * (3 - 2 * a_) * smoothstep(0.0012, 0.002, tk)      # deriye çok geniş bir geçişle erir
        U.EK["sakal_" + kod] = {"u": np.stack([2.0 + P[:, 0] * 1.2, P[:, 1] * 1.4], 1), "b": alfa}     # tel dokusu: aşağı inen teller
        anahtar_yaz(ob, {k: d[kul] for k, d in p["K"].items() if k.startswith(SAKAL_ANAHTAR_ON)}, KAFA_SIRA)
        liste.append(dict(kod=kod, ad=ad, nesne="sakal_" + kod))
    return liste


# ════════════════════════ Küpe ════════════════════════
def kupeler_olustur():
    V = KAFA["V"]
    liste = []
    loblar = []
    for s in (1, -1):
        m = (V[:, 0] * s > KULAK[0] - 0.12) & (np.abs(V[:, 2] - KULAK[2]) < 0.3) & (V[:, 1] < KULAK[1])
        q = V[m]
        loblar.append(q[np.argmin(q[:, 1])] + np.array([s * 0.01, -0.01, 0]))
    for kod, ad in (("halka", "Halka"), ("top", "İnci")):
        Vs, Fs = [], []
        for L in loblar:
            if kod == "halka":
                a = np.linspace(0, 2 * pi, 40)
                egri = L + np.stack([np.zeros(40), -0.11 + 0.11 * np.cos(a), 0.11 * np.sin(a)], 1)
                v_, f_ = U.boru(egri, 0.011, 8, True)
            else:
                v_, f_ = U.kure_kapak(lambda t: 1.0, 0, pi, 10, 16)
                v_ = v_ * 0.035 + L + np.array([0, -0.045, 0])
                f_ = U.yonlendir(v_, f_, L + np.array([0, -0.045, 0]))
            o = sum(len(x) for x in Vs)
            Vs.append(v_); Fs += [tuple(i + o for i in f) for f in f_]
        U.nesne("kupe_" + kod, np.concatenate(Vs), Fs, None, duzelt=True)
        liste.append(dict(kod=kod, ad=ad, nesne="kupe_" + kod))
    return liste


# ════════════════════════ Başörtüsü (Rain kafası + Rain gövdesine oturan kumaş kabuk) ════════════════════════
# Eski başörtüsü (uret.py) küresel yükseklik alanıydı: merkezden çıkan ışınlar kulak kıvrımlarına çarpıp sivri,
# yırtık tepeler; boyun/omuz yönünde kafayı ıskalayan ışınlar komşularıyla dev gerilmiş üçgenler (kanat) veriyordu.
# Bu sürüm sütun (φ) × satır ağıdır: üstte kafa merkezinden yarım küre ışınları, altta boyun ekseninden yatay
# ışınlar (sürekli birleşir). Her ışın Rain kafası (kulaksız) + Rain gövdesi + kıyafet gövdesinin EN DIŞ yüzeyini
# bulur; kulaklar ayrıca yumuşak bir kabarıklıkla örtülür; çeneden aşağısı her sütunda içbükey zarf (kumaş boyna
# yapışmaz, çeneden göğse/omuza gergin iner). Etek son satırdır (temiz, dalgalı kesim); yüz açıklığı oval çizgiye
# oturtulur; kumaş iki katlıdır ve kenarlar yuvarlatılmış kıvrımla kapanır.
def _ust_zarf(y, r):
    """r(y) noktalarının (y azalan sıralı) içbükey üst zarfı: aradaki çukurlar düz gergin çizgiyle köprülenir."""
    yy, rr = y[::-1], r[::-1]           # y artan
    h = []
    for i in range(len(yy)):
        while len(h) >= 2:
            a, b = h[-2], h[-1]
            # b, a–i doğrusunun altındaysa (çukur) at
            if (rr[b] - rr[a]) * (yy[i] - yy[a]) <= (rr[i] - rr[a]) * (yy[b] - yy[a]):
                h.pop()
            else:
                break
        h.append(i)
    z = np.interp(yy, yy[h], rr[h])
    return z[::-1]


def basortusu_olustur():
    na, nc, nl = 168, 46, 70
    yC, zC = -0.12, -0.08
    phi = np.linspace(-pi, pi, na, endpoint=False)
    # hedef yüzeyler: kafa (kulaksız), kulaklar ayrı; Rain gövdesi + kıyafet gövdesi (omuz/göğüs)
    # başörtüsüyle kulak köküne çekilir (kulakGizli, QML kulakGorunur): kumaş tam kulağı değil, çekilmiş kökü örter
    V, T = KAFA["V"] + KAFA["K"]["kulakGizli"], KAFA["T"]
    ax = np.abs(V[:, 0])
    kulak_k = (ax > KULAK[0] - 0.16) & (((V[:, 1] - KULAK[1]) / 0.42) ** 2 + ((V[:, 2] - KULAK[2]) / 0.34) ** 2 < 1)
    kt = kulak_k[T].any(1)
    bvh_kafa = BVHTree.FromPolygons([tuple(v) for v in V], [tuple(int(i) for i in t) for t in T[~kt]])
    bvh_kulak = BVHTree.FromPolygons([tuple(v) for v in V], [tuple(int(i) for i in t) for t in T[kt]])
    g = yukle("govde")
    gV = boyun_ince(g["V"])
    gm = gV[:, 1] > -2.1
    gT = g["T"][gm[g["T"]].all(1)]
    # kıyafet ağları (yaka, kapüşon, düğme dahil): hiçbiri kumaştan taşmasın
    Vg, Fg = [gV], [tuple(int(i) for i in t) for t in gT]
    o = len(gV)
    for ad_, ob_ in U.TUM.items():
        if not ad_.startswith("govde_") or ad_.startswith("govde_rain"):
            continue
        me = ob_.data
        co = np.zeros(len(me.vertices) * 3); me.vertices.foreach_get("co", co)
        Vg.append(U.b2q(co.reshape(-1, 3)))
        Fg += [tuple(int(i) + o for i in p_.vertices) for p_ in me.polygons]
        o += len(me.vertices)
    bvh_govde = BVHTree.FromPolygons([tuple(v) for v in np.concatenate(Vg)], Fg)

    def en_dis(bvh, O, D, enfazla=3.0):
        """O'dan D yönünde en dış kesişim uzaklığı (yoksa nan)."""
        out = np.full(len(O), np.nan)
        for i in range(len(O)):
            o_, d_ = Vector(O[i]), Vector(D[i])
            t = 0.0
            for _ in range(10):
                loc, nor, idx, dist = bvh.ray_cast(o_ + d_ * (t + 1e-4), d_, enfazla - t)
                if loc is None:
                    break
                t += dist + 1e-4
                out[i] = t
        return out

    # etek çizgisi: önde göğüste, yanlarda omuzda, arkada sırtta; kumaş kıvrımlarıyla aynı fazda dalgalı
    def etek_y(f):
        return -1.5675 - 0.085 * np.cos(f) - 0.0675 * np.cos(2 * f) + 0.018 * np.sin(9 * f + 1.3)
    # satırlar: 0..nc-1 kubbe (θ: tepeden yatay), nc..nc+nl-1 alt (y: yC → etek)
    th = np.linspace(0, pi / 2, nc + 1)[1:]
    nr = nc + nl
    O = np.zeros((nr, na, 3)); D = np.zeros((nr, na, 3)); Y = np.zeros((nr, na))
    for k in range(nc):
        O[k] = (0, yC, zC)
        D[k] = np.stack([np.sin(th[k]) * np.sin(phi), np.full(na, np.cos(th[k])), np.sin(th[k]) * np.cos(phi)], 1)
    ey = etek_y(phi)
    for k in range(nl):
        s = (k + 1) / nl
        yk = yC + (ey - yC) * s ** 1.08
        O[nc + k] = np.stack([np.zeros(na), yk, np.full(na, zC)], 1)
        D[nc + k] = np.stack([np.sin(phi), np.zeros(na), np.cos(phi)], 1)
    Of, Df = O.reshape(-1, 3), D.reshape(-1, 3)
    rk = en_dis(bvh_kafa, Of, Df)
    rq = en_dis(bvh_kulak, Of, Df)
    rg = en_dis(bvh_govde, Of, Df)
    r = np.fmax(rk, rg).reshape(nr, na)
    # kafa deliğinden (kulak kökü) geçen ışınlar: komşulardan doldur
    for _ in range(40):
        bos = np.isnan(r)
        if not bos.any():
            break
        p = np.stack([np.roll(r, 1, 1), np.roll(r, -1, 1), np.vstack([r[:1], r[:-1]]), np.vstack([r[1:], r[-1:]])])
        r[bos] = np.nanmean(p, 0)[bos]
    r = np.nan_to_num(r, nan=float(np.nanmean(r)))

    def yum(a, n, w=0.5, ust=None):
        for _ in range(n):
            b = w * a + (1 - w) / 4 * (np.roll(a, 1, 1) + np.roll(a, -1, 1) + np.vstack([a[:1], a[:-1]]) + np.vstack([a[1:], a[-1:]]))
            a = b if ust is None else np.where(ust, b, a)
        return a
    # kulak: yumuşak kabarıklık (en dış kulak + pay; geniş yumuşatma, sonra yine kulağın dışında kalır)
    rq = np.nan_to_num(rq.reshape(nr, na) + 0.02, nan=0.0)
    for _ in range(3):
        r = np.maximum(r, yum(np.maximum(r, rq), 14))
    # çeneden aşağı: sütun başına içbükey üst zarf (y = satır yüksekliği)
    k0 = nc + int(round(nl * 0.14))
    for j in range(na):
        yk = O[k0:, j, 1]
        r[k0:, j] = _ust_zarf(yk, r[k0:, j])
    # zarfın başladığı satırda (ense, çene hattı) eğim kırığı çizgi gibi görünmesin: yalnız o bantta dikey yumuşatma
    bant = np.zeros((nr, na), bool); bant[k0 - 8:k0 + 10] = True
    for _ in range(14):
        r = np.where(bant, 0.5 * r + 0.25 * (np.vstack([r[:1], r[:-1]]) + np.vstack([r[1:], r[-1:]])), r)
    P0 = O + D * r[..., None]
    # yüz açıklığı (yumurta oval, önde): e < 1 açık. Çene altında daralan, alında kaş üstünde biten çizgi.
    def oval(P):
        x, y, z = P[..., 0], P[..., 1], P[..., 2]
        yc = -0.24
        ay = np.where(y > yc, 0.85, 0.735)
        e = np.sqrt((x / (0.645 - 0.06 * smoothstep(-0.2, -1.0, y))) ** 2 + ((y - yc) / ay) ** 2)
        return e + 3.0 * smoothstep(0.2, -0.05, z)
    e0 = oval(P0)
    # kalınlık payı: yüz kenarında ince (yüze oturur), başta orta, aşağıda bol; yüz çevresinde yumuşak kıvrım (rulo)
    yv = P0[..., 1]
    pay = 0.05 + 0.02 * smoothstep(-0.6, -1.4, yv)
    pay = pay - 0.022 * (1 - smoothstep(1.0, 1.45, e0)) + 0.02 * np.exp(-((e0 - 1.13) / 0.09) ** 2)
    r = r + pay
    # kumaş kıvrımları: çeneden aşağı yumuşak dikey dalgalar (etekte en belirgin)
    yw = O[..., 1]
    kat = smoothstep(-0.85, -1.6, yv)
    r = r + kat * (0.016 * np.sin(9 * phi + 1.3)[None] + 0.008 * np.sin(14 * phi[None] + 0.4 + 2.5 * yw)) * (1 - 0.6 * (1 - smoothstep(1.0, 1.6, e0)))
    r = yum(r, 4, 0.55)
    P = O + D * r[..., None]
    e = oval(P)
    Vf = P.reshape(-1, 3)
    ef = e.reshape(-1)
    # tepe kutbu
    tepe = np.array([[0, yC + float(np.mean(r[0])), zC]])
    Vf = np.concatenate([Vf, tepe]); ef = np.concatenate([ef, [10.0]])
    vid = lambda k, j: k * na + (j % na)
    T_ = []
    for k in range(nr - 1):
        for j in range(na):
            a, b, c, d = vid(k, j), vid(k, j + 1), vid(k + 1, j + 1), vid(k + 1, j)
            T_ += [(a, d, c), (a, c, b)]
    ip = len(Vf) - 1
    T_ += [(ip, vid(0, j), vid(0, j + 1)) for j in range(na)]
    T_ = np.array(T_, np.int64)
    # yön: normal ışın yönüne baksın
    Dfl = np.concatenate([D.reshape(-1, 3), [[0, 1.0, 0]]])
    fn = np.cross(Vf[T_[:, 1]] - Vf[T_[:, 0]], Vf[T_[:, 2]] - Vf[T_[:, 0]])
    ters = (fn * Dfl[T_[:, 0]]).sum(1) < 0
    T_[ters] = T_[ters][:, ::-1]
    # yüz açıklığını tam e = 1 eğrisinde kırp: sınırı kesen üçgenler kenar üzerindeki ortak kesişim köşeleriyle
    # bölünür (merdiven/testere kenar yok). Eğriye çok yakın köşeler önce eğriden biraz uzaklaştırılır (ince şerit üçgen olmasın).
    f = ef - 1.0
    f = np.where(np.abs(f) < 0.012, np.where(f >= 0, 0.012, -0.012), f)
    Vl = list(Vf)
    kesis = {}

    def kes(a_, b_):
        anah = (min(a_, b_), max(a_, b_))
        if anah not in kesis:
            t = f[a_] / (f[a_] - f[b_])
            kesis[anah] = len(Vl)
            Vl.append(Vf[a_] + (Vf[b_] - Vf[a_]) * t)
        return kesis[anah]
    T1 = []
    for t in T_:
        ic = f[t] > 0
        if ic.all():
            T1.append(tuple(t)); continue
        if not ic.any():
            continue
        cok = []
        for m_ in range(3):
            a_, b_ = t[m_], t[(m_ + 1) % 3]
            if f[a_] > 0:
                cok.append(a_)
            if (f[a_] > 0) != (f[b_] > 0):
                cok.append(kes(a_, b_))
        for m_ in range(1, len(cok) - 1):
            T1.append((cok[0], cok[m_], cok[m_ + 1]))
    Vs = np.array(Vl)
    T_ = np.array(T1, np.int64)
    kul = np.unique(T_)
    yeni = -np.ones(len(Vs), np.int64); yeni[kul] = np.arange(len(kul))
    V1 = Vs[kul]; T1 = yeni[T_]
    # sınır döngüleri: kenarı yalnız bir üçgende olanlar
    from collections import Counter
    sayac = Counter()
    yonlu = {}
    for t in T1:
        for a_, b_ in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
            sayac[(min(a_, b_), max(a_, b_))] += 1
            yonlu[(min(a_, b_), max(a_, b_))] = (a_, b_)
    sinir = [yonlu[e_] for e_, c_ in sayac.items() if c_ == 1]
    # sınır çizgisini kendi boyunca yumuşat (ızgara basamağı kalmasın)
    sk = {}
    for a_, b_ in sinir:
        sk.setdefault(a_, []).append(b_); sk.setdefault(b_, []).append(a_)
    sv = np.array(sorted(sk))
    for _ in range(2):
        ort = np.array([V1[sk[v]].mean(0) for v in sv])
        V1[sv] = 0.5 * V1[sv] + 0.5 * ort
    N1 = U.normaller(V1, T1)
    # iki kat kumaş + yuvarlak kenar
    kal = 0.022
    n1 = len(V1)
    dis_y = {}
    for a_, b_ in sinir:
        d_ = np.cross(V1[b_] - V1[a_], N1[a_] + N1[b_])
        for v in (a_, b_):
            dis_y[v] = dis_y.get(v, 0) + d_
    orta_i = {v: n1 * 2 + i for i, v in enumerate(sv)}
    Vorta = np.array([V1[v] + nrm(dis_y[v][None])[0] * kal * 0.45 - N1[v] * kal * 0.5 for v in sv])
    Vic = V1 - N1 * kal
    V2 = np.concatenate([V1, Vic, Vorta])
    T2 = [tuple(t) for t in T1] + [(t[0] + n1, t[2] + n1, t[1] + n1) for t in T1]
    for a_, b_ in sinir:
        ma, mb = orta_i[a_], orta_i[b_]
        T2 += [(b_, a_, ma), (b_, ma, mb), (mb, ma, a_ + n1), (mb, a_ + n1, b_ + n1)]
    # köşe rengi: B = AO taban (iç kat koyu), boyun ağırlığı: aşağıdaki kumaş gövdeyi izler (QML ortuDuzelt)
    ren = np.ones((len(V2), 4)); ren[:, 0] = 0; ren[:, 1] = 0
    ren[n1:2 * n1, 2] = 0.55
    ren[2 * n1:, 2] = 0.8
    b = smoothstep(-0.92, -1.25, V2[:, 1]) * smoothstep(0.85, 1.4, oval(V2))     # burulma boyunda biter; omuzda kumaş tam gövdeyle
    ob = U.nesne("baslik_basortusu", V2, T2, ren)
    U.EK["baslik_basortusu"] = {"b": b}
    # yüz biçimi, yaş ve çene anahtarları kafadan (yüz kenarı ve çene altı yüzle birlikte değişir)
    akt = Aktarici(KAFA["V"], KAFA["K"])
    adlar = [a for a in KAFA_SIRA if (a in SEKIL_ADLARI and not a.startswith("kulak")) or a.startswith(("yas", "jaw", "mouth"))]
    K = akt.aktar(V2, adlar, menzil=0.16, k=6)
    anahtar_yaz(ob, K, KAFA_SIRA)
    print("başörtüsü:", len(V2), "köşe,", len(T2), "üçgen")
    return dict(kod="basortusu", ad="Başörtüsü", nesne="baslik_basortusu", sacGizle=["*"], kulakGizle=True, boyunGizle=True, ifade=True)


def basortusu_ao_duzelt():
    """AO tam boy kulakla pişer; çalışma zamanında kulak köküne çekilir (kulakGizli). Kumaşın içinden geçen kulağın
    bıraktığı koyu leke kaldırılır (dış katta kulak bölgesi)."""
    me = U.TUM["baslik_basortusu"].data
    n = len(me.vertices)
    co = np.zeros(n * 3); me.vertices.foreach_get("co", co)
    V = U.b2q(co.reshape(-1, 3))
    c = np.zeros(n * 4, np.float32); me.color_attributes["Renk"].data.foreach_get("color", c)
    c = c.reshape(-1, 4)
    w = smoothstep(KULAK[0] - 0.3, KULAK[0] - 0.12, np.abs(V[:, 0])) * g3(V[:, 1:], KULAK[1:], (0.42, 0.38))
    c[:, 2] = c[:, 2] + (np.maximum(c[:, 2], 0.9) - c[:, 2]) * np.clip(w * 1.3, 0, 1)
    me.color_attributes["Renk"].data.foreach_set("color", c.ravel())


# ════════════════════════ Kıyafet: Rain atleti ve fuları ════════════════════════
# ════════════════════════ Bere ve Kep (Rain kafasına) ════════════════════════
# uret.py sürümü radyal yükseklik alanıydı (ışın başına kalınlık; sınırda komşu ışınlardan biri kabukta, öteki dışta):
# kenar ızgara basamağıyla sivri/tırtıklı saçak oluyordu, kalın SDF de "mantar" silueti veriyordu. Burada başlık,
# kafa merkezinden (φ, yükseklik açısı e) ızgarasında kurulur ve KENAR bir ızgara satırıdır (kenar çizgisi φ'nin
# pürüzsüz fonksiyonu): saçak yok. Kenar kafaya doğru yuvarlak bir dudakla kıvrılıp kapanır. Altındaki saç
# "bereBas"/"kepBas" şekil anahtarıyla kafaya yatırılır (başlık ince kalır, saç içinden taşmaz).
SAPKA_C = np.array([0.0, 0.1, -0.1])
_SAPKA_G = {}


def _kafa_r_izgara(na=180, ne=110):
    if "G" in _SAPKA_G:
        return _SAPKA_G["G"]
    V, T = KAFA["V"] + KAFA["K"]["kulakGizli"], KAFA["T"]
    bvh = BVHTree.FromPolygons([tuple(v) for v in V], [tuple(int(i) for i in t) for t in T])
    phi = np.linspace(-pi, pi, na, endpoint=False)
    e = np.linspace(-0.7, pi / 2, ne)
    R = np.full((ne, na), np.nan)
    C = Vector(tuple(SAPKA_C))
    for i, ee in enumerate(e):
        ce, se = math.cos(ee), math.sin(ee)
        for j, ff in enumerate(phi):
            d = Vector((ce * math.sin(ff), se, ce * math.cos(ff)))
            loc, nor, idx, dist = bvh.ray_cast(C + d * 3.0, -d, 3.0)      # dıştan içe: en dış yüzey
            if loc is not None:
                R[i, j] = 3.0 - dist
    for _ in range(60):
        bos = np.isnan(R)
        if not bos.any():
            break
        p = np.stack([np.roll(R, 1, 1), np.roll(R, -1, 1), np.vstack([R[:1], R[:-1]]), np.vstack([R[1:], R[-1:]])])
        R[bos] = np.nanmean(p, 0)[bos]
    R[-1] = R[-1].mean()                                                   # kutup tek nokta
    _SAPKA_G["G"] = (phi, e, R)
    return _SAPKA_G["G"]


def _r_ara(ph, ee):
    phi, e, R = _kafa_r_izgara()
    na = len(phi)
    fj = (np.asarray(ph, float) + pi) / (2 * pi) * na
    j0 = np.floor(fj).astype(int); w = fj - j0; j0 %= na; j1 = (j0 + 1) % na
    fi = np.clip((np.asarray(ee, float) - e[0]) / (e[1] - e[0]), 0, len(e) - 1.0001)
    i0 = np.floor(fi).astype(int); v = fi - i0
    return (R[i0, j0] * (1 - w) + R[i0, j1] * w) * (1 - v) + (R[i0 + 1, j0] * (1 - w) + R[i0 + 1, j1] * w) * v


def _yon(e, ph):
    return np.stack([np.cos(e) * np.sin(ph), np.sin(e), np.cos(e) * np.cos(ph)], -1)


def _kenar_cizgisi(on_, yan, arka):
    B = (on_ - arka) / 2
    A = ((on_ + arka) / 2 + yan) / 2
    Cc = ((on_ + arka) / 2 - yan) / 2
    return lambda ph: A + B * np.cos(ph) + Cc * np.cos(2 * ph)


SAPKA_KENAR = {"bere": _kenar_cizgisi(0.40, 0.19, -0.1), "kep": _kenar_cizgisi(0.47, 0.25, 0.0)}
_KT = {}


def _kenar_tablo(kod):
    """Kenar çizgisinin her φ'deki yükseklik açısı (kafa yüzeyinde y = kenar yüksekliği)."""
    if kod not in _KT:
        phi, e, R = _kafa_r_izgara()
        ph = np.linspace(-pi, pi, 361)
        yk = SAPKA_KENAR[kod](ph)
        out = np.zeros(len(ph))
        for k, f in enumerate(ph):
            yy = SAPKA_C[1] + _r_ara(np.full(len(e), f), e) * np.sin(e)
            out[k] = np.interp(yk[k], yy, e)
        _KT[kod] = (ph, out)
    return _KT[kod]


def sac_basma(kod, V):
    """Başlık altındaki saç: kenar çizgisinin üstünde kafaya yatırılır (kafa + ~1.5 cm). Kenarın hemen altında saç
    serbest kalır (başlığın altından taşan doğal saç)."""
    d = V - SAPKA_C
    r = np.linalg.norm(d, axis=1)
    u = d / np.maximum(r, 1e-6)[:, None]
    ph = np.arctan2(u[:, 0], u[:, 2]); ee = np.arcsin(np.clip(u[:, 1], -1, 1))
    rh = _r_ara(ph, ee)
    er = np.interp(ph, *_kenar_tablo(kod))
    # önde ve yanlarda kenarın altında da (şakak tutamları, perçem, siperlik altı) saç kafaya yatar; arkada yalnız
    # kenarın üstü yatar: at kuyruğu başlığın arka kenarının altından hacmini koruyarak çıkar
    on_yan = smoothstep(-0.6, -0.1, np.cos(ph))                       # arkada (kepin arka açıklığı, at kuyruğu) yalnız kenarın üstü
    w = np.maximum(smoothstep(er - 0.11, er + 0.02, ee), smoothstep(er - 0.95, er - 0.3, ee) * on_yan)
    hedef = rh + 0.01 + 0.06 * np.maximum(r - rh, 0)
    yeni = np.where(r > hedef, hedef, r)
    return u * ((yeni - r) * w)[:, None]


def _dis_yon(V, F, merkez=SAPKA_C):
    """Izgara yüzleri tutarlı sarılı; ortadaki bir yüzün normali merkezden dışa bakmıyorsa hepsini çevir."""
    f = F[len(F) // 2]
    p = V[list(f)]
    n = np.cross(p[1] - p[0], p[2] - p[0])
    if np.dot(n, p.mean(0) - merkez) < 0:
        F = [tuple(reversed(x)) for x in F]
    return [tuple(int(i) for i in x) for x in F]


def _kubbe(kod, kal_fonk, na=160, nr=44, nd=7):
    """Kenarı ızgara satırı olan başlık kubbesi + kafaya kıvrılan yuvarlak dudak. kal_fonk(de, s, ph) → kalınlık
    (de: kenardan yükseklik açısı, s: 0 kenar → 1 tepe)."""
    ph = np.linspace(-pi, pi, na, endpoint=False)
    er = np.interp(ph, *_kenar_tablo(kod))
    satir = []
    k0 = kal_fonk(np.zeros(na), np.zeros(na), ph)
    # dudak: kafanın içinden dışa, çeyrek daire (kenar kafaya doğru yuvarlanarak kapanır)
    for a in np.linspace(pi / 2, 0, nd + 1)[:-1]:
        el = er - 0.6 * k0 * np.sin(a) / 0.85
        r = _r_ara(ph, el) + (k0 + 0.012) * np.cos(a) - 0.012
        satir.append(SAPKA_C + _yon(el, ph) * r[:, None])
    for k in range(nr):
        s = k / nr
        ee = er + (pi / 2 - er) * s
        r = _r_ara(ph, ee) + kal_fonk(ee - er, np.full(na, s), ph)
        satir.append(SAPKA_C + _yon(ee, ph) * r[:, None])
    V = np.concatenate(satir)
    F = U.izgara_yuz(len(satir), na)
    tepe = SAPKA_C + np.array([0, 1.0, 0]) * (_r_ara(np.zeros(1), np.full(1, pi / 2))[0]
                                             + kal_fonk(np.full(1, 1.0), np.ones(1), np.zeros(1))[0])
    o = len(V)
    V = np.concatenate([V, [tepe]])
    son = (len(satir) - 1) * na
    F += [(son + j, son + (j + 1) % na, o) for j in range(na)]
    return V, _dis_yon(V, F)


def _kubbe_de(kod, V):
    d = V - SAPKA_C
    u = d / np.linalg.norm(d, axis=1)[:, None]
    ee = np.arcsin(np.clip(u[:, 1], -1, 1)); ph = np.arctan2(u[:, 0], u[:, 2])
    return ee - np.interp(ph, *_kenar_tablo(kod)), ph


def bere_olustur():
    def kal(de, s, ph):
        manset = 1 - smoothstep(0.15, 0.2, de)                        # katlanmış kalın manşet
        kat = np.exp(-((de - 0.185) / 0.02) ** 2)                     # manşetin üst kenarındaki kıvrım çizgisi
        orme = 0.0035 * (0.5 + 0.5 * np.cos(ph * 64)) * (1 - manset)  # gövdede ince örgü fitili
        fitil = 0.007 * (0.5 + 0.5 * np.cos(ph * 44)) * manset        # manşette belirgin fitil
        tepe = 0.035 * smoothstep(0.1, 1.0, s) ** 1.5                 # tepeye doğru yumuşak kabarma
        return 0.048 + 0.022 * manset - 0.008 * kat + orme + fitil + tepe
    V, F = _kubbe("bere", kal)
    de, ph = _kubbe_de("bere", V)
    manset = 1 - smoothstep(0.15, 0.2, de)
    ren = np.ones((len(V), 4)); ren[:, 0] = 0; ren[:, 1] = 0
    ren[:, 2] = (0.88 + 0.12 * (1 - manset)) * (1 - 0.14 * np.exp(-((de - 0.19) / 0.02) ** 2)) \
        * (1 - 0.16 * manset * (0.5 - 0.5 * np.cos(ph * 44)))
    U.nesne("baslik_bere", V, F, ren)
    return dict(kod="bere", ad="Bere", nesne="baslik_bere", sacGizle=["afro", "kivircik"], sacBas="bereBas")


def kep_olustur():
    dikis = np.array([-150, -90, -30, 30, 90, 150]) * pi / 180

    def kal(de, s, ph):
        dd = np.min(np.abs((ph[:, None] - dikis[None] + pi) % (2 * pi) - pi), 1)
        oluk = 0.006 * np.exp(-(dd / 0.03) ** 2) * smoothstep(0.05, 0.2, de) * (1 - smoothstep(0.75, 0.95, s))
        return 0.045 + 0.012 * smoothstep(0.0, 0.8, s) - oluk
    V, F = _kubbe("kep", kal, nd=5)
    ren = np.ones((len(V), 4)); ren[:, 0] = 0; ren[:, 1] = 0; ren[:, 2] = 0.95
    parcalar = [(V, F, ren)]
    # siperlik: ön kenardan öne/aşağı kavisli, yuvarlak uçlu; iç kenarı kubbenin altına girer (boşluk yok)
    amax, nt, nsv = 0.85, 56, 14
    ang = np.linspace(-amax, amax, nt)
    er = np.interp(ang, *_kenar_tablo("kep"))
    # siperlik kubbenin kenarında, dış yüzünün hemen içinden çıkar (kubbe dudağı üstünü örter); ilk satır kafanın
    # içine kıvrılır: siperlikle alın/saç arasında boşluk ya da açık şerit kalmaz
    taban = SAPKA_C + _yon(er, ang) * (_r_ara(ang, er) + 0.03)[:, None]
    taban_ic = SAPKA_C + _yon(er - 0.012, ang) * (_r_ara(ang, er - 0.012) - 0.03)[:, None]
    yatay = np.stack([np.sin(ang), np.zeros(nt), np.cos(ang)], 1)
    boy = 0.34 * np.clip(1 - (ang / amax) ** 2, 0, 1) ** 0.42           # yuvarlak (elips) ön kenar, kısa
    ust, alt_ = [], []
    for si in np.linspace(0, 1, nsv) ** 0.9:
        p = taban + yatay * (si * boy)[:, None] + np.array([0, 1.0, 0]) * (-0.045 * si ** 1.3 - 0.08 * (ang / amax) ** 2 * si)[:, None]
        kk = 0.026 - 0.002 * si
        ust.append(p); alt_.append(p - np.array([0, kk, 0]))
    ust.insert(0, taban_ic); alt_.insert(0, taban_ic - np.array([0, 0.026, 0])); nsv += 1
    VV = np.concatenate([np.concatenate(ust), np.concatenate(alt_)])
    n2 = nsv * nt
    FF = list(U.izgara_yuz(nsv, nt, kapali=False))
    FF += [tuple(i + n2 for i in reversed(f)) for f in U.izgara_yuz(nsv, nt, kapali=False)]
    kenar = [(i, 0) for i in range(nsv)] + [(nsv - 1, j) for j in range(nt)] + [(i, nt - 1) for i in reversed(range(nsv))]
    for (i1, j1), (i2, j2) in zip(kenar[:-1], kenar[1:]):
        a1, a2 = i1 * nt + j1, i2 * nt + j2
        FF.append((a1, a2, a2 + n2, a1 + n2))
    f = FF[nt + nt // 2]; p = VV[list(f)]
    if np.cross(p[1] - p[0], p[2] - p[0])[1] < 0:            # üst yüz yukarı bakmalı
        FF = [tuple(reversed(x)) for x in FF]
    r2 = np.ones((len(VV), 4)); r2[:, 0] = 0; r2[:, 1] = 0
    r2[:, 2] = np.concatenate([np.full(n2, 0.95), np.full(n2, 0.5)])     # siperlik altı gölgede
    parcalar.append((VV, [tuple(int(i) for i in x) for x in FF], r2))
    # tepe düğmesi
    Vb, Fb = U.kure_kapak(lambda t: 1.0, 0, pi / 2, 6, 16)
    Vb = Vb[:, [0, 2, 1]] * np.array([0.045, 0.02, 0.045])
    tepe_y = SAPKA_C[1] + _r_ara(np.zeros(1), np.full(1, pi / 2))[0] + kal(np.full(1, 1.0), np.ones(1), np.zeros(1))[0] - 0.004
    Vb = Vb + np.array([0, tepe_y, SAPKA_C[2]])
    Fb = _dis_yon(Vb, Fb, np.array([0, tepe_y - 0.05, SAPKA_C[2]]))
    rb = np.ones((len(Vb), 4)); rb[:, 0] = 0; rb[:, 1] = 0; rb[:, 2] = 0.9
    parcalar.append((Vb, Fb, rb))
    Vs, Fs, Rs = [], [], []
    for Vp, Fp, rp in parcalar:
        o = sum(len(v) for v in Vs)
        Vs.append(Vp); Fs += [tuple(i + o for i in f) for f in Fp]; Rs.append(rp)
    U.nesne("baslik_kep", np.concatenate(Vs), Fs, np.concatenate(Rs))
    return dict(kod="kep", ad="Kep", nesne="baslik_kep", sacGizle=["afro", "kivircik"], sacBas="kepBas")


# ════════════════════════ Kıyafetler (yeniden) ════════════════════════
# uret.py gövdeleri kaba ızgaralıydı (72 × 34): ikinci renk maskesi (ceketteki gömlek) üçgen kenarlarında testere
# gibi kırılıyordu, klapa/yaka hacmi okunmuyordu. Burada aynı gövde biçimi sık ızgarada (200 × 72) kurulur; renk
# geçişleri geometrik bir kat/kabartıyla aynı çizgiye oturur (renk sınırı bir kumaş kenarı gibi okunur). Yeni
# modeller: V Yaka Kazak, Gömlek, Örgü Kazak, Fermuarlı Üst.
KIYAFET_LISTE = [("tisort", "Tişört"), ("vyaka", "V Yaka Kazak"), ("gomlek", "Gömlek"), ("ceket", "Ceket ve Gömlek"),
                 ("balikci", "Balıkçı Yaka"), ("kazak", "Örgü Kazak"), ("kapusonlu", "Kapüşonlu"), ("fermuarli", "Fermuarlı Üst")]
KIYAFET_IKINCI = {"vyaka": "#F3F1EC", "gomlek": "#F3F1EC", "ceket": "#F3F1EC", "fermuarli": "#D9DCE1", "kazak": "#F3F1EC",
                  "tisort": "#F3F1EC", "balikci": "#F3F1EC", "kapusonlu": "#F3F1EC"}


def _govde_yuzey(a, y, us=3.2, ek=0.0):
    """Gövde yüzeyi (uret.govde_kesit süperelips): a açı parametresi (0 = ön), y yükseklik; ek: dışa kalınlık."""
    w, d, zc = U.govde_kesit(np.asarray(y, float))
    c, s_ = np.cos(a), np.sin(a)
    x = (w + ek) * np.sign(s_) * np.abs(s_) ** (2 / us)
    z = zc + (d + ek) * np.sign(c) * np.abs(c) ** (2 / us)
    return np.stack([x, np.broadcast_to(y, np.shape(x)), z], -1)


def _govde_agi(y_ust=-1.18, y_alt=-2.25, nr=90, na=260, us=3.2):
    """uret.govde_agi ile aynı yüzey; açı örnekleri yay uzunluğunda eşit aralıklı. Süperelipste düzgün açı adımı ön
    ortada sütunları seyrek bırakıyordu (ilk sütun merkezden ~10 cm): V yaka/gömlek kenarı basamak basamak çıkıyordu."""
    ys = y_ust + (y_alt - y_ust) * np.linspace(0, 1, nr) ** 1.25
    af = np.linspace(-pi, pi, 8001)
    P = _govde_yuzey(af, np.full(len(af), -1.7), us)
    L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P[:, [0, 2]], axis=0), axis=1))])
    a = np.interp(np.linspace(0, L[-1], na, endpoint=False), L, af)
    V = np.concatenate([_govde_yuzey(a, np.full(na, y), us) for y in ys])
    return V, U.izgara_yuz(nr, na), ys


def _radyal(V):
    return U.nrm(np.stack([V[:, 0], np.zeros(len(V)), V[:, 2] + 0.14], 1))


def _yama(koseler, nu=10, nv=8, kal=0.012, kal_uc=0.006, ters=False):
    """Gövdeye yatık yassı parça (yaka ucu, cep kapağı...): (a, y) uzayında dörtgen köşeler → yüzeyin kal kadar
    dışında iki katlı (üst + alt) ince plaka, kenarları kapalı."""
    k = np.array(koseler, float)
    u = np.linspace(0, 1, nu)[None, :, None]; v = np.linspace(0, 1, nv)[:, None, None]
    q = (1 - u) * (1 - v) * k[0] + u * (1 - v) * k[1] + u * v * k[2] + (1 - u) * v * k[3]      # (nv, nu, 2)
    a, y = q[..., 0].ravel(), q[..., 1].ravel()
    t = (kal + (kal_uc - kal) * np.broadcast_to(v, (nv, nu, 1)).ravel())
    ust = _govde_yuzey(a, y, ek=t)
    alt_ = _govde_yuzey(a, y, ek=0.002)
    V = np.concatenate([ust, alt_])
    n = nu * nv
    F = list(U.izgara_yuz(nv, nu, kapali=False))
    F += [tuple(i + n for i in reversed(f)) for f in U.izgara_yuz(nv, nu, kapali=False)]
    kenar = [(0, j) for j in range(nu)] + [(i, nu - 1) for i in range(nv)] + [(nv - 1, j) for j in reversed(range(nu))] + [(i, 0) for i in reversed(range(nv))]
    for (i1, j1), (i2, j2) in zip(kenar[:-1], kenar[1:]):
        if (i1, j1) == (i2, j2):
            continue
        a1, a2 = i1 * nu + j1, i2 * nu + j2
        F.append((a1, a2, a2 + n, a1 + n))
    F = U.yonlendir_f(V, F, lambda c: np.array([0, c[1], -0.14]))
    return V, F


def _dugme(a, y, r=0.022, ek=0.012):
    Vb, Fb = U.kure_kapak(lambda t_: 1.0, 0, pi / 2, 5, 14)
    p = _govde_yuzey(np.array([a]), np.array([y]), ek=0.0)[0]
    n = _radyal(p[None])[0]
    e1 = U.nrm(np.cross([0, 1.0, 0], n)); e2 = np.cross(n, e1)
    Vb = p + n * (ek - 0.004) + Vb[:, 0:1] * r * e1 + Vb[:, 1:2] * r * e2 + Vb[:, 2:3] * (r * 0.4) * n
    Fb = U.yonlendir(Vb, Fb, p + n * (ek - 0.02))
    return Vb, Fb


def kiyafet_olustur(kod, ad):
    V, F, ys = _govde_agi(nr=90, na=260)
    F = U.yonlendir_f(V, F, lambda c: np.array([0, c[1], -0.14]))
    y = V[:, 1]
    aci = np.arctan2(V[:, 0], V[:, 2] + 0.14)
    ax = np.abs(V[:, 0])
    rad = _radyal(V)
    on = smoothstep(-0.05, 0.12, V[:, 2] + 0.14)
    ust = smoothstep(-1.2, -1.7, y)
    # kumaş: omuzdan koltuk altına yumuşak kırışıklar + omuz dikişi (omuz başında hafif oluk)
    V[:, 0] += 0.012 * np.sin(aci * 5 + y * 6) * ust * np.sign(V[:, 0])
    omuz = np.exp(-((ax - 0.93) / 0.025) ** 2) * smoothstep(-1.75, -1.5, y)
    dV = -0.006 * omuz
    sh = 0.72 + 0.28 * smoothstep(-1.22, -1.5, y)            # yaka çevresi gölgeli (başın gölgesi)
    sh *= 1 - 0.18 * omuz
    mask = np.zeros(len(V))                                   # R: ikinci renk
    parcalar = []

    def ekle(Vp, Fp, shp, mp):
        parcalar.append((Vp, Fp, np.broadcast_to(shp, (len(Vp),)).astype(float), np.broadcast_to(mp, (len(Vp),)).astype(float)))

    def rib(Vy, n=90, derin=0.0035):
        a_ = np.arctan2(Vy[:, 0], Vy[:, 2] + 0.12)
        Vy = Vy.copy()
        Vy += _radyal(Vy) * (derin * np.cos(a_ * n))[:, None]
        return Vy

    if kod == "tisort":
        Vy, Fy = U.yaka_boru(-1.19, 0.415, 0.03, ry=1.25, na=160, m=12)
        ekle(rib(Vy), Fy, 0.84, 0.0)
    elif kod == "vyaka":
        # V yaka: içte ikinci renk (alttaki tişört), V kenarında örgü bant; V'nin içi gövdeye hafif gömülü
        vy = np.clip((y + 1.8) / 0.62, 0, 1)                  # 0: V ucu, 1: yaka
        kenar = 0.015 + 0.31 * vy
        ic = smoothstep(kenar + 0.014, kenar - 0.014, ax) * on * smoothstep(-1.84, -1.78, y)
        bant = np.exp(-((ax - kenar - 0.03) / 0.026) ** 2) * on * smoothstep(-1.9, -1.78, y) * (1 - smoothstep(-1.18, -1.15, y))
        mask[:] = ic
        dV += -0.012 * ic + 0.012 * bant + 0.0025 * bant * np.cos(y * 160)
        sh *= (1 - 0.3 * ic * smoothstep(-1.2, -1.45, y)) * (1 - 0.2 * np.exp(-((ax - kenar - 0.002) / 0.01) ** 2) * on)
        Vy, Fy = U.yaka_boru(-1.19, 0.41, 0.02, ry=1.2, na=160, m=10)
        ekle(Vy, Fy, 0.85, 1.0)                                # alttaki tişörtün yakası
    elif kod in ("gomlek", "ceket"):
        if kod == "ceket":
            # ceket: V açıklıkta gömlek (ikinci renk); kenarında kabarık klapa; altında gölge
            vy = np.clip((y + 1.95) / 0.75, 0, 1)
            kenar = 0.015 + 0.30 * vy ** 1.3
            ic = smoothstep(kenar + 0.014, kenar - 0.014, ax) * on
            klapa = np.exp(-((ax - kenar - 0.065) / 0.05) ** 2) * on * smoothstep(-1.95, -1.6, y)
            centik = np.exp(-((y + 1.38) / 0.03) ** 2) * np.exp(-((ax - kenar - 0.08) / 0.05) ** 2) * on   # klapa çentiği
            mask[:] = ic
            dV += -0.01 * ic + 0.03 * klapa - 0.012 * centik
            sh *= 1 - 0.3 * np.exp(-((ax - kenar - 0.004) / 0.012) ** 2) * on
            # gömleğin düğme pervazı (V içinde)
            perv = np.exp(-(ax / 0.03) ** 4) * ic
            dV += 0.004 * perv
            for by in (-1.62, -1.85):                          # ceket düğmeleri (ceket renginde, koyu)
                Vb, Fb = _dugme(0.0, by, 0.024, 0.016)
                ekle(Vb, Fb, 0.5, 0.0)
            for by in (-1.42,):
                Vb, Fb = _dugme(0.0, by, 0.012, 0.006)
                ekle(Vb, Fb, 0.85, 1.0)
            ym = 1.0
        else:
            # gömlek: önde düğme pervazı (hafif kabarık şerit + dikiş gölgesi), sol göğüste cep
            perv = np.exp(-(ax / 0.045) ** 6) * on
            dV += 0.005 * perv
            sh *= 1 - 0.15 * np.exp(-((ax - 0.047) / 0.008) ** 2) * on
            cep = ((np.abs(V[:, 0] - 0.42) < 0.13) & (y < -1.62) & (y > -1.92)).astype(float) * on
            cep_k = np.exp(-((y + 1.62) / 0.01) ** 2) * (np.abs(V[:, 0] - 0.42) < 0.135) * on
            dV += 0.004 * cep - 0.003 * cep_k
            sh *= 1 - 0.12 * cep_k
            for by in (-1.5, -1.72, -1.94):
                Vb, Fb = _dugme(0.0, by, 0.022, 0.01)
                ekle(Vb, Fb, 0.95, 1.0)
            ym = 0.0
        # gömlek yakası: boyunu saran dik bant + göğse yatan iki sivri uç
        Vy, Fy = U.yaka_boru(-1.16, 0.42, 0.028, ry=1.9, na=160, m=12)
        ekle(Vy, Fy, 0.92, ym)
        for s in (1, -1):
            k = [(s * 0.02, -1.215), (s * 0.34, -1.205), (s * 0.27, -1.33), (s * 0.06, -1.42)]
            Vp, Fp = _yama(k, 12, 10, 0.02, 0.012)
            ekle(Vp, Fp, np.concatenate([np.full(len(Vp) // 2, 0.95), np.full(len(Vp) - len(Vp) // 2, 0.6)]), ym)
    elif kod == "balikci":
        for yy, rr, kk in ((-1.19, 0.45, 0.06), (-1.08, 0.425, 0.055), (-0.98, 0.41, 0.05)):
            Vy, Fy = U.yaka_boru(yy, rr, kk, na=160, m=14)
            ekle(rib(Vy, 64, 0.005), Fy, 0.9 if yy > -1.0 else 0.8, 0.0)
        dV += 0.003 * np.cos(aci * 70) * ust
    elif kod == "kazak":
        # örgü kazak: ince fitil zemin + önde üç örgü (saç örgüsü) şeridi; kalın fitilli bisiklet yaka
        dV += 0.0025 * np.cos(aci * 90)
        for a0 in (-0.45, 0.0, 0.45):
            # halat örgüsü: iki kalın ip birbirinin etrafında sarılır (biri öne, biri arkaya geçer)
            sar = 0.042 * np.sin(y * 17 + a0 * 3)
            onde = np.cos(y * 17 + a0 * 3)                     # >0: 1. ip önde
            b1 = np.exp(-((aci - a0 - sar) / 0.034) ** 2); b2 = np.exp(-((aci - a0 + sar) / 0.034) ** 2)
            ip = np.maximum(b1 * (0.75 + 0.25 * np.tanh(4 * onde)), b2 * (0.75 - 0.25 * np.tanh(4 * onde)))
            ser = smoothstep(-1.3, -1.45, y)
            dV += 0.016 * ip * ser
            sh *= 1 - 0.22 * ser * np.exp(-((np.abs(aci - a0) - 0.09) / 0.02) ** 2) - 0.15 * ser * (1 - ip) * np.exp(-((aci - a0) / 0.07) ** 2)
        Vy, Fy = U.yaka_boru(-1.19, 0.425, 0.045, ry=1.3, na=160, m=14)
        ekle(rib(Vy, 80, 0.006), Fy, 0.85, 0.0)
    elif kod == "kapusonlu":
        Vy, Fy = U.yaka_boru(-1.2, 0.44, 0.045, ry=1.2, na=160, m=12)
        ekle(Vy, Fy, 0.85, 0.0)
        Vk, Fk = U.kure_kapak(lambda t: 1.0, 0, pi, 20, 48)
        Vk = Vk[:, [0, 2, 1]] * np.array([1, 1, -1])
        Vk = Vk * np.array([0.62, 0.30, 0.30]) + np.array([0, -1.22, -0.55])
        Vk[:, 2] -= 0.12 * smoothstep(-1.22, -0.94, Vk[:, 1])
        Fk = U.yonlendir(Vk, Fk, np.array([0, -1.22, -0.55]))
        ekle(Vk, Fk, 0.7 + 0.3 * smoothstep(-1.2, -0.8, Vk[:, 1]), 0.0)
        for sx in (-1, 1):
            ip = np.stack([np.full(18, sx * 0.13), np.linspace(-1.24, -1.65, 18), np.full(18, 0.24) + np.linspace(0, 0.02, 18)], 1)
            Vi, Fi = U.boru(ip, 0.014, 10, False, ref=(1.0, 0, 0))
            Fi = U.yonlendir_f(Vi, Fi, lambda c, sx=sx: np.array([sx * 0.13, c[1], 0.24]))
            ekle(Vi, Fi, 0.95, 0.0)
            # ip ucu metal kapak (ikinci renk)
            Vu, Fu = U.boru(ip[-3:] + np.array([0, -0.02, 0]), 0.018, 10, False, ref=(1.0, 0, 0))
            Fu = U.yonlendir_f(Vu, Fu, lambda c, sx=sx: np.array([sx * 0.13, c[1], 0.24]))
            ekle(Vu, Fu, 0.95, 1.0)
        # kanguru cep çizgisi
        cep = np.exp(-((y + 2.0) / 0.012) ** 2) * (ax < 0.45) * on + np.exp(-((ax - 0.45 - (y + 2.0) * 0.4) / 0.012) ** 2) * (y < -1.95) * on
        dV -= 0.004 * np.clip(cep, 0, 1)
        sh *= 1 - 0.15 * np.clip(cep, 0, 1)
    elif kod == "fermuarli":
        # fermuarlı üst: dik yaka, önde metal fermuar (ikinci renk), kollarda iki şerit (ikinci renk)
        fer = np.exp(-(ax / 0.016) ** 4) * on
        dV += 0.004 * fer
        sh *= 1 - 0.25 * np.exp(-((ax - 0.022) / 0.008) ** 2) * on
        serit = (np.exp(-((ax - 1.06) / 0.018) ** 4) + np.exp(-((ax - 1.12) / 0.018) ** 4)) * smoothstep(-1.75, -1.85, y)
        mask[:] = np.clip(fer + serit, 0, 1)
        Vy, Fy = U.yaka_boru(-1.1, 0.43, 0.045, ry=2.6, na=160, m=12)
        a_ = np.arctan2(Vy[:, 0], Vy[:, 2] + 0.12)
        Vy[:, 2] -= 0.02 * np.exp(-(a_ / 0.08) ** 2)          # yaka önde fermuar hizasında hafif aralık
        ekle(Vy, Fy, 0.9, 0.0)
        # fermuar çekeceği
        Vc, Fc = U.kure_kapak(lambda t: 1.0, 0, pi, 6, 12)
        p0 = _govde_yuzey(np.array([0.0]), np.array([-1.26]), ek=0.03)[0]
        Vc = Vc[:, [0, 2, 1]] * np.array([0.02, 0.045, 0.008]) + p0 + np.array([0, -0.03, 0.0])
        Fc = U.yonlendir(Vc, Fc, p0 + np.array([0, -0.03, 0.0]))
        ekle(Vc, Fc, 1.0, 1.0)
    V = V + rad * dV[:, None]
    ekle(V, F, sh, mask)
    parcalar.insert(0, parcalar.pop())                         # gövde ilk parça
    Vs, Fs, Ss, Ms = [], [], [], []
    for Vp, Fp, sp, mp in parcalar:
        o = sum(len(v) for v in Vs)
        Vs.append(Vp); Fs += [tuple(int(i) + o for i in f) for f in Fp]; Ss.append(sp); Ms.append(mp)
    V = np.concatenate(Vs)
    ren = np.ones((len(V), 4)); ren[:, 0] = np.concatenate(Ms)
    ren[:, 1] = smoothstep(-2.25, -1.95, V[:, 1])
    ren[:, 2] = np.concatenate(Ss)
    U.nesne("govde_" + kod, V, Fs, ren)
    return dict(kod=kod, ad=ad, nesne="govde_" + kod, ikinci=KIYAFET_IKINCI.get(kod, "#F3F1EC"))


def kiyafetler_olustur():
    return [kiyafet_olustur(k, a) for k, a in KIYAFET_LISTE]


def rain_kiyafet():
    y_alt = -2.3
    parcalar = []
    for ad, maske in (("atlet", 0.0), ("fular", 1.0)):
        p = yukle(ad)
        V = boyun_ince(p["V"])
        sec = V[:, 1] > y_alt - 0.15
        q = alt_ag(dict(p, V=V), sec)
        parcalar.append((q, maske))
    Vs, Fs, Rs, UVs = [], [], [], []
    o = 0
    for q, maske in parcalar:
        n = len(q["V"])
        ren = np.ones((n, 4)); ren[:, 0] = maske
        ren[:, 1] = smoothstep(y_alt + 0.05, y_alt + 0.35, q["V"][:, 1])
        ren[:, 2] = 0.8 + 0.2 * smoothstep(-1.5, -1.2, -q["V"][:, 1] - 0.0)
        Vs.append(q["V"]); Fs += [tuple(int(i) + o for i in f) for f in q["T"]]; Rs.append(ren); UVs.append(q["UV"])
        o += n
    U.nesne("govde_rain", np.concatenate(Vs), Fs, np.concatenate(Rs))
    U.EK["govde_rain"] = {"u": np.concatenate(UVs)}
    # omuz/kol derisi
    p = yukle("govde")
    V = boyun_ince(p["V"])
    sec = (V[:, 1] > y_alt - 0.15) & (V[:, 1] < -1.05)
    q = alt_ag(dict(p, V=V), sec)
    ren = np.ones((len(q["V"]), 4)); ren[:, 0] = 0
    ren[:, 1] = smoothstep(y_alt + 0.05, y_alt + 0.35, q["V"][:, 1])
    ren[:, 2] = 0.9
    U.nesne("govde_rain_ten", q["V"], [tuple(f) for f in q["T"]], ren)
    return dict(kod="rain", ad="Atlet ve Fular", nesne="govde_rain", ten="govde_rain_ten", ikinci="#3F8FB0")


# ════════════════════════ Dokular ════════════════════════
def dokular_yaz(hedef):
    """Çalışma zamanı dokuları: ten.png (RGB renk ayrıntısı + A pürüzlülük, tek örnekleyici), goz.png, sac.png, kumas.png."""
    os.makedirs(hedef, exist_ok=True)
    ten = doku_np("ten")
    pur = bpy.data.images.load(os.path.join(RAIN_DOKU, "ten_puruz.png"), check_existing=True)
    h, w = ten.shape[:2]
    if tuple(pur.size) != (w, h):
        pur.scale(w, h)
    p = np.zeros(w * h * 4, np.float32); pur.pixels.foreach_get(p)
    ten[..., 3] = p.reshape(h, w, 4)[..., 0]
    im = bpy.data.images.new("ten_paket", w, h, alpha=True)
    im.pixels.foreach_set(ten.ravel())
    im.filepath_raw = os.path.join(hedef, "ten.png"); im.file_format = 'PNG'
    im.save()
    shutil.copyfile(os.path.join(RAIN_DOKU, "kumas.png"), os.path.join(hedef, "kumas.png"))
    # göz ekranda en çok ~200 px: 512² yeter (GPU'da 5.6 → 1.4 MB, mipmap dahil)
    g = bpy.data.images.load(os.path.join(RAIN_DOKU, "goz.png"), check_existing=False)
    if g.size[0] > 512:
        g.scale(512, 512)
    # B (bebek maskesi) kanalında iris kenarında kesikli bir yay var: gölgelendirici onu bebek gibi siyaha boyuyordu
    # (iris kenarında siyah kesikli izler). Yalnız merkezdeki bebek diski kalır.
    gw, gh = g.size
    gp = np.zeros(gw * gh * 4, np.float32); g.pixels.foreach_get(gp); gp = gp.reshape(gh, gw, 4)
    yy, xx = np.mgrid[0:gh, 0:gw]
    bm = gp[..., 2] > 0.5
    w_ = gp[..., 2] ** 4
    cx, cy = (xx * w_).sum() / w_.sum(), (yy * w_).sum() / w_.sum()
    rd = np.hypot(xx - cx, yy - cy)
    rp = float(np.percentile(rd[bm], 60)) if bm.any() else 30.0
    gp[..., 2] *= 1 - smoothstep(rp * 1.25, rp * 1.45, rd)
    # iris diski (doku koordinatında): R yüksek, G desen (< 0.9) — bebek merkezinden yarıçap
    im_ = (gp[..., 0] > 0.5) & (gp[..., 1] < 0.9) & (rd < rp * 4.5) & (rd > rp * 1.2)
    ri = float(np.percentile(rd[im_], 97)) if im_.any() else rp * 2.4
    GOZ_IRIS[:] = [cx / gw, cy / gh, ri / gw]
    print("göz dokusu: bebek merkezi", round(cx, 1), round(cy, 1), "yarıçap", round(rp, 1), "iris yarıçapı", round(ri, 1))
    g.pixels.foreach_set(gp.ravel())
    g.filepath_raw = os.path.join(hedef, "goz.png"); g.file_format = 'PNG'
    g.save()
    # sac.png: R,B = Rain saç ayrıntısı (tutam adaları), G = döşenebilir tel dokusu (kapak, kaş, sakal)
    sac = doku_np("sac")
    h, w = sac.shape[:2]
    sac[..., 1] = tel_dokusu(w, h)
    im = bpy.data.images.new("sac_paket", w, h, alpha=False)
    im.pixels.foreach_set(sac.ravel())
    im.filepath_raw = os.path.join(hedef, "sac.png"); im.file_format = 'PNG'
    im.save()


GOZ_IRIS = [0.45, 0.46, 0.115]      # iris merkezi (u, v) ve yarıçapı (u birimi) — dokular_yaz ölçer


def tel_dokusu(w, h, tohum=3):
    """Dikey (v boyunca) ince saç telleri; her iki yönde döşenebilir, ortalama 0.5."""
    rng = np.random.default_rng(tohum)
    fx = np.fft.rfftfreq(w)

    def periyodik(sigma):
        r = rng.standard_normal(w)
        y = np.fft.irfft(np.fft.rfft(r) * np.exp(-(fx * sigma * 2 * pi) ** 2 / 2), w)
        return y / (np.abs(y).max() + 1e-9)
    ince = periyodik(1.2)
    orta = periyodik(5.0)
    genis = periyodik(22.0)
    yy = np.arange(h) / h
    faz = periyodik(30.0) * pi
    boyuna = 0.5 + 0.5 * np.sin(2 * pi * (2 * yy[:, None]) + faz[None] * 3)
    boyuna2 = 0.5 + 0.5 * np.sin(2 * pi * (5 * yy[:, None]) + periyodik(8.0)[None] * 4)
    d = 0.5 + 0.16 * ince[None] + 0.1 * orta[None] + 0.07 * genis[None] + 0.05 * (boyuna - 0.5) + 0.05 * (boyuna2 - 0.5) * ince[None]
    return np.clip(d, 0.0, 1.0).astype(np.float32)


def kapak_ao_kaldir():
    """Kafa AO'su açık gözle pişer: kapak kenarındaki koyu halka göz kırpınca kapağın üstüne lekeli/yarı saydam
    görünür. Göz açıklığı çevresinde AO kaldırılır; göz–kapak temas gölgesini göz gölgelendiricisi çizer."""
    me = TUM_BAS = U.TUM["bas"].data
    n = len(me.vertices)
    co = np.zeros(n * 3, np.float32); me.vertices.foreach_get("co", co)
    V = U.b2q(co.reshape(-1, 3).astype(float))
    c = np.zeros(n * 4, np.float32); me.color_attributes["Renk"].data.foreach_get("color", c)
    c = c.reshape(-1, 4)
    w = np.zeros(n)
    for E in (GOZ_L, GOZ_R):
        d = np.linalg.norm(V - E, axis=1)
        w = np.maximum(w, (1 - smoothstep(RE * 1.15, RE * 1.6, d)) * smoothstep(E[2] - 0.05, E[2] + 0.1, V[:, 2]))
    kas_kirpik = U.EK["bas"]["u"][:, 0] > 1.5
    w[kas_kirpik] = 0
    c[:, 2] = c[:, 2] + (1 - c[:, 2]) * w * 0.85
    me.color_attributes["Renk"].data.foreach_set("color", c.ravel())


# ════════════════════════ Ana akış ════════════════════════
def sdf_kur():
    # kafa SDF'si: kafa + gözler (saç/başlık/gözlük uret.py yardımcılarıyla Rain kafasına oturur)
    gz = yukle("goz")
    gV = taban(gz["V"])
    Vb = np.concatenate([KAFA["V"], gV]); Tb = np.concatenate([KAFA["T"], gz["T"] + len(KAFA["V"])])
    sdf = IzgaraSDF(Vb, Tb, onbellek=os.path.join(os.path.dirname(RAIN_NPZ), "kafa_sdf_onbellek.npz"))
    U.kafa_sdf = sdf
    U._RKAFA = None
    U.GOZ_X, U.GOZ_Y = float(GOZ_L[0]), float(GOZ_L[1])
    U.GOZ_Z = float(max(KAFA["V"][np.abs(KAFA["V"][:, 0] - GOZ_L[0]) < 0.1][:, 2].max(), GOZ_L[2] + RE) - U.RL - 0.02)
    U.GOZLER = {+1: GOZ_L, -1: GOZ_R}


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    kafa_olustur()
    gozler_olustur()
    sdf_kur()
    kaslar = [dict(kod=k, ad=a, anahtar=n) for k, a, n in KASLAR]
    agiz_olustur()
    saclar = saclar_olustur()
    sakallar = sakallar_olustur()
    gozlukler = U.gozlukler_olustur()
    basliklar = U.basliklar_olustur()
    govdeler = kiyafetler_olustur()             # uret.py gövdeleri yerine (sık ızgara, yeni modeller)
    govdeler.append(rain_kiyafet())
    # başörtüsü kıyafet gövdelerinden sonra (omuz/göğüs onlara oturur); uret.py sürümünün yerine
    bpy.data.objects.remove(U.TUM.pop("baslik_basortusu"))
    for _k in ("bere", "kep"):                 # uret.py bere/kep (radyal yükseklik alanı, sivri saçak) yerine
        bpy.data.objects.remove(U.TUM.pop("baslik_" + _k))
    _yeni = {"bere": bere_olustur(), "kep": kep_olustur()}
    basliklar = [_yeni.get(b["kod"], b) for b in basliklar]
    basliklar = [b for b in basliklar if b["kod"] != "basortusu"] + [basortusu_olustur()]
    kupeler = kupeler_olustur()
    for g in govdeler:
        g.setdefault("ikinci", "#F3F1EC")

    if "--aosuz" not in sys.argv:
        # ağız ağı (diş/dil) kafa AO'suna katılmaz: dudağın hemen arkasındaki dişler dudak derisinde koyu leke pişiriyordu
        yuz = ["bas", "gozler"]
        U.ao_pisir("bas", yuz, 2, 0.3)
        _me = U.TUM["bas"].data
        _c = np.zeros(len(_me.vertices) * 4, np.float32); _me.color_attributes["Renk"].data.foreach_get("color", _c)
        _c = _c.reshape(-1, 4)
        _me.calc_loop_triangles()
        _T = np.zeros(len(_me.loop_triangles) * 3, np.int64); _me.loop_triangles.foreach_get("vertices", _T)
        _c[:, 2], _n = ao_ayikla(_c[:, 2].copy(), _T.reshape(-1, 3))
        print("kafa AO aykırı köşe düzeltildi:", _n)
        _me.color_attributes["Renk"].data.foreach_set("color", _c.ravel())
        for s in saclar:
            U.ao_pisir(s["nesne"], ["bas"], 2, 0.25)
            U.ao_pisir(s["nesne"] + "_d", ["bas"], 2, 0.25)
        for s in basliklar:
            U.ao_pisir(s["nesne"], ["bas"], 2, 0.25)
        for s in sakallar:
            U.ao_pisir(s["nesne"], ["bas"], 2, 0.1)

    basortusu_ao_duzelt()
    kapak_ao_kaldir()
    U.paket_yaz(os.path.join(CIKTI, "memoji3b.npz"))
    dokular_yaz(os.path.join(CIKTI, "doku"))
    veri = dict(
        gozler={"L": [round(float(c), 5) for c in GOZ_L], "R": [round(float(c), 5) for c in GOZ_R]},
        RE=round(RE, 5), RL=round(RE * 1.075, 5), gozIris=[round(float(c), 5) for c in GOZ_IRIS], kasX=[round(KAS_X[0], 5), round(KAS_X[1], 5)], kasUV=list(KAS_UV), kulak=[round(float(c), 5) for c in KULAK], agiz=[round(float(c), 5) for c in AGIZ],
        gozOlcek={k: round(v, 5) for k, v in GOZ_OLCEK.items()},
        anahtarKafa=KAFA_SIRA, anahtarKas=KAFA_SIRA, anahtarCene=U.CENE_ANAHTAR,
        saclar=saclar, kaslar=kaslar, sakallar=sakallar, gozlukler=gozlukler, basliklar=basliklar, kiyafetler=govdeler, kupeler=kupeler,
        kulaklar=[dict(kod="normal", ad="Normal"), dict(kod="kucuk", ad="Küçük"), dict(kod="buyuk", ad="Büyük"), dict(kod="sivri", ad="Sivri")],
        atif="Rain Rig © Blender Foundation | cloud.blender.org (CC-BY 4.0)",
    )
    with open(os.path.join(CIKTI, "veri.js"), "w", encoding="utf-8") as f:
        f.write("// rain_uret.py tarafından üretildi; elle değiştirmeyin.\n.pragma library\nvar V = ")
        json.dump(veri, f, ensure_ascii=False, indent=1)
        f.write(";\n")
    sayilar = {ad: (len(ob.data.vertices), sum(len(p.vertices) - 2 for p in ob.data.polygons),
                    len(ob.data.shape_keys.key_blocks) - 1 if ob.data.shape_keys else 0) for ad, ob in U.TUM.items()}
    with open(os.path.join(CIKTI, "sayilar.json"), "w") as f:
        json.dump(sayilar, f, indent=0)
    print("TAMAM", len(U.TUM), "nesne")


if __name__ == "__main__":
    main()
