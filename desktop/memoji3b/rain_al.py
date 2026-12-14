"""Blender Studio "Rain" karakterinden Memoji varlıklarını çıkarır (yalnız derleme makinesinde, ISO'ya girmez).

Rain Rig © Blender Foundation | cloud.blender.org — CC-BY 4.0 (bkz. LISANS-RAIN.txt)
Kaynak: https://studio.blender.org/characters/rain/v2/ (rain_rig.blend + maps/)

Kullanım (Blender 4.3+ / 5.x, başsız; betik çalıştırma kapalı kalabilir, sürücüler basit ifade):
    blender -b <rain_rig.blend> --python rain_al.py -- <çıktı_dizini> [--sayfa]
Çıktı:
    rain_varlik.npz   parçalar Memoji koordinatlarında (X sağ = karakterin solu, Y yukarı, Z öne):
                      <ad>/v konum, <ad>/uv, <ad>/t üçgen, <ad>/c köşe rengi, <ad>/m malzeme no,
                      <ad>/k anahtar adları, <ad>/k<j>i köşe sırası, <ad>/k<j>d fark (rig pozundan pişirilmiş)
                      ve işaretler (göz merkezi/yarıçapı, ağız, burun ucu, çene ...)
    doku/*.png        küçültülmüş dokular (ten, pürüz, göz, saç, saç yönü, kıyafet)
    sayfa.png         (--sayfa) her ifade anahtarının küçük resimli kontrol sayfası
"""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

ARG = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
CIKTI = ARG[0] if ARG else os.path.join(os.path.dirname(bpy.data.filepath), "rain_cikti")
SAYFA = "--sayfa" in ARG
os.makedirs(os.path.join(CIKTI, "doku"), exist_ok=True)

RIG = bpy.data.objects["RIG-rain"]
PB = RIG.pose.bones

# ── Rain (Blender, metre, -Y öne) → Memoji (Y yukarı, Z öne, kafa yarıçapı ~1) ──
OLCEK = 7.2
GOZ_B = Vector((0.047, -0.089, 1.474))          # BB-Eye.L başı (göz dönme merkezi)
Y0 = 1.474
Z0 = -0.041


def b2m(P):
    P = np.asarray(P, float)
    return np.stack([P[:, 0] * OLCEK, (P[:, 2] - Y0) * OLCEK + 0.01, -(P[:, 1] - Z0) * OLCEK + 0.08], 1)


PARCALAR = {
    "kafa": "GEO-rain_head", "kas": "GEO-rain_eyebrows", "kirpik": "GEO-rain_eyelashes",
    "goz": "GEO-rain_eyes", "kornea": "GEO-rain_eye_cornea",
    "dis_ust": "GEO-rain_gums_upper", "dis_alt": "GEO-rain_gums_lower", "dil": "GEO-rain_tongue",
    "sac_ana": "GEO-rain_hair_main", "sac_kuyruk": "GEO-rain_hair_ponytail", "sac_tutam": "GEO-rain_hair_strand",
    "sac_bant": "GEO-rain_hairband", "atlet": "GEO-rain_top", "fular": "GEO-rain_scarf", "govde": "GEO-rain_body",
}
ANAHTARLI = ["kafa", "kas", "kirpik", "dis_ust", "dis_alt", "dil", "sac_ana", "sac_tutam", "kornea", "goz"]

# Alt bölümlemeyi ve maskeyi kapat: çalışma zamanı taban ağı kullanır
for ad, on in PARCALAR.items():
    ob = bpy.data.objects[on]
    for m in ob.modifiers:
        if m.type in ("SUBSURF", "MASK"):
            m.show_viewport = False
            m.show_render = False
bpy.context.view_layer.update()


# ════════════════════════ Poz yardımcıları ════════════════════════
def sifirla():
    for pb in PB:
        pb.location = (0, 0, 0)
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.rotation_euler = (0, 0, 0)
        pb.scale = (1, 1, 1)
    kollar()


def _yerel(bn, d):
    """Dünya (Rain) yönündeki vektörü kemiğin dinlenme uzayına çevir."""
    A = RIG.matrix_world.to_3x3().normalized()
    B = PB[bn].bone.matrix_local.to_3x3().normalized()
    return (B.inverted() @ A.inverted() @ Vector(d))


def tasi(bn, d):
    """Kemiği dünya yönünde d (metre) kadar kaydır (mevcut konuma ekler)."""
    PB[bn].location = PB[bn].location + _yerel(bn, d)


def kanal(bn, eksen, deger):
    """Yerel konum kanalı (ACT kemiklerinin eylem kısıtları bu kanalları okur)."""
    i = "XYZ".index(eksen)
    l = list(PB[bn].location); l[i] += deger; PB[bn].location = l


def dondur(bn, eksen_dunya, derece):
    pb = PB[bn]
    ax = _yerel(bn, eksen_dunya).normalized()
    q = Quaternion(ax, math.radians(derece))
    if pb.rotation_mode == 'QUATERNION':
        pb.rotation_quaternion = q @ pb.rotation_quaternion
    else:
        e = (q.to_matrix() @ pb.rotation_euler.to_matrix()).to_euler(pb.rotation_mode)
        pb.rotation_euler = e


def yerel_don(bn, eksen, derece):
    """ACT kemiklerinde yerel Euler kanalı (eylem kısıtı ROTATION_X okur)."""
    pb = PB[bn]
    i = "XYZ".index(eksen)
    if pb.rotation_mode == 'QUATERNION':
        e = [0, 0, 0]; e[i] = math.radians(derece)
        from mathutils import Euler
        pb.rotation_quaternion = Euler(e).to_quaternion() @ pb.rotation_quaternion
    else:
        r = list(pb.rotation_euler); r[i] += math.radians(derece); pb.rotation_euler = r


def kollar():
    """Kollar T-pozdan aşağı (kıyafet ve omuz için doğal duruş; yüz ifadelerini etkilemez)."""
    if "Properties_IKFK" not in PB:
        return
    for k in ("ik_arm_left", "ik_arm_right"):
        PB["Properties_IKFK"][k] = 0.0
    dondur("FK-Upperarm.L", (0, 1, 0), 68)
    dondur("FK-Upperarm.R", (0, 1, 0), -68)


S = {"Left": (".L", 1.0), "Right": (".R", -1.0)}


# ════════════════════════ İfade pozları (ARKit adları; Left = karakterin solu = .L) ════════════════════════
def poz_tablosu():
    T = {}
    for yan, (e, sx) in S.items():
        def f(e=e, sx=sx):
            kanal("ACT-Eyelid_Upper" + e, "Y", -0.04); kanal("ACT-Eyelid_Lower" + e, "Y", 0.006)
        T["eyeBlink" + yan] = f

        def f(e=e, sx=sx):
            kanal("ACT-Eyelid_Lower" + e, "Y", 0.022); kanal("ACT-Eyering_Lower" + e, "Y", 0.009)
            kanal("ACT-Eyelid_Upper" + e, "Y", -0.006); kanal("ACT-Cheek_Outer" + e, "Y", 0.008)
        T["eyeSquint" + yan] = f

        def f(e=e, sx=sx):
            kanal("ACT-Eyelid_Upper" + e, "Y", 0.011); kanal("ACT-Eyering_Upper" + e, "Y", 0.005)
            kanal("ACT-Eyelid_Lower" + e, "Y", -0.004)
        T["eyeWide" + yan] = f

        def f(e=e, sx=sx):
            kanal("MSTR-Eyebrow" + e, "Y", -0.016); tasi("MSTR-Eyebrow" + e, (-sx * 0.006, 0, 0))
        T["browDown" + yan] = f

        def f(e=e, sx=sx):
            tasi("GRP-Eyebrow_1" + e, (0, 0, 0.016)); tasi("GRP-Eyebrow_2" + e, (0, 0, 0.014))
            tasi("GRP-Eyebrow_3" + e, (0, 0, 0.005))
        T["browOuterUp" + yan] = f

        def f(e=e, sx=sx):
            kanal("ACT-Lips_Corner" + e, "Y", 0.026); kanal("ACT-Lips_Corner" + e, "Z", 0.016)
            kanal("ACT-Cheek_Outer" + e, "Y", 0.012)
        T["mouthSmile" + yan] = f

        def f(e=e, sx=sx):
            kanal("ACT-Lips_Corner" + e, "Y", -0.032)
        T["mouthFrown" + yan] = f

        def f(e=e, sx=sx):
            kanal("ACT-Lips_Corner" + e, "X", 0.02 * sx); kanal("ACT-Lips_Corner" + e, "Z", 0.008)
        T["mouthDimple" + yan] = f

        def f(e=e, sx=sx):
            kanal("ACT-Lips_Corner" + e, "Z", 0.028); kanal("ACT-Lips_Corner" + e, "Y", -0.012)
        T["mouthStretch" + yan] = f

        def f(e=e, sx=sx):
            kanal("ACT-Lips_Corner" + e, "X", 0.008 * sx)
            tasi("GRP-Lip_Top_1" + e, (0, 0, -0.0025)); tasi("GRP-Lip_Bot_1" + e, (0, 0, 0.0025))
        T["mouthPress" + yan] = f

        def f(e=e, sx=sx):
            tasi("GRP-Lip_Bot_1" + e, (0, 0, -0.01)); tasi("GRP-Lip_Bot.M", (0, 0, -0.004))
        T["mouthLowerDown" + yan] = f

        def f(e=e, sx=sx):
            tasi("GRP-Lip_Top_1" + e, (0, 0, 0.008)); tasi("GRP-Lip_Top.M", (0, 0, 0.003))
        T["mouthUpperUp" + yan] = f

        def f(e=e, sx=sx):
            kanal("ACT-Cheek_Outer" + e, "Y", 0.032); kanal("ACT-Eyering_Lower" + e, "Y", 0.005)
        T["cheekSquint" + yan] = f

        def f(e=e, sx=sx):
            kanal("ACT-Sneer" + e, "Y", 0.02); kanal("ACT-Cheek_Inner" + e, "Y", 0.01)
        T["noseSneer" + yan] = f

    def f():
        for e in (".L", ".R"):
            tasi("GRP-Eyebrow_4" + e, (0, 0, 0.013)); tasi("GRP-Eyebrow_3" + e, (0, 0, 0.008))
    T["browInnerUp"] = f
    T["jawOpen"] = lambda: dondur("MSTR-Jaw", (1, 0, 0), 20)
    T["jawForward"] = lambda: tasi("MSTR-Jaw", (0, -0.012, 0))
    T["jawLeft"] = lambda: (tasi("MSTR-Jaw", (0.012, 0, 0)), dondur("MSTR-Jaw", (0, 0, 1), 4))
    T["jawRight"] = lambda: (tasi("MSTR-Jaw", (-0.012, 0, 0)), dondur("MSTR-Jaw", (0, 0, 1), -4))
    T["mouthClose"] = lambda: (tasi("MSTR-UpperLip", (0, 0, -0.012)), tasi("MSTR-LowerLip", (0, 0, 0.016)))

    def f():
        for e in (".L", ".R"):
            kanal("ACT-Lips_Corner" + e, "Z", -0.028)
        tasi("MSTR-UpperLip", (0, 0, 0.004)); tasi("MSTR-LowerLip", (0, 0, -0.006))
        kanal("SK-Lip_Puff_Upper", "Y", 0.006); kanal("SK-Lip_Puff_Lower", "Y", 0.006)
    T["mouthFunnel"] = f

    def f():
        for e in (".L", ".R"):
            kanal("ACT-Lips_Corner" + e, "Z", -0.045)
        kanal("SK-Lip_Puff_Upper", "Y", 0.01); kanal("SK-Lip_Puff_Lower", "Y", 0.01)
        tasi("MSTR-Mouth", (0, -0.006, 0))
    T["mouthPucker"] = f
    T["mouthLeft"] = lambda: tasi("MSTR-Mouth", (0.014, 0, 0))
    T["mouthRight"] = lambda: tasi("MSTR-Mouth", (-0.014, 0, 0))
    T["mouthRollLower"] = lambda: yerel_don("ACT-Lip_Roll_Lower", "X", -55)
    T["mouthRollUpper"] = lambda: yerel_don("ACT-Lip_Roll_Upper", "X", -55)
    T["mouthShrugLower"] = lambda: tasi("MSTR-LowerLip", (0, -0.003, 0.007))
    T["mouthShrugUpper"] = lambda: tasi("MSTR-UpperLip", (0, -0.002, 0.005))
    T["cheekPuff"] = lambda: (kanal("SK-Cheek_Puff.L", "Y", 0.02), kanal("SK-Cheek_Puff.R", "Y", 0.02))

    def f():
        tasi("Tongue_Root", (0, -0.02, -0.004)); dondur("BB-Tongue3", (1, 0, 0), 25)
    T["tongueOut"] = f
    # ── Rain'e özgü ek pozlar (göz kapağı biçimi, çıkartmalar) ──
    T["kapakUstAsagi"] = lambda: [kanal("ACT-Eyelid_Upper" + e, "Y", -0.012) for e in (".L", ".R")]
    T["kapakAltYukari"] = lambda: [kanal("ACT-Eyelid_Lower" + e, "Y", 0.012) for e in (".L", ".R")]
    T["kapakEgik"] = lambda: [(yerel_don("ACT-Eyelid_Upper" + e, "X", 22), yerel_don("ACT-Eyelid_Lower" + e, "X", 22)) for e in (".L", ".R")]
    T["kapakDusukEgik"] = lambda: [(yerel_don("ACT-Eyelid_Upper" + e, "X", -22), yerel_don("ACT-Eyelid_Lower" + e, "X", -18)) for e in (".L", ".R")]
    T["kasCatik"] = lambda: [kanal("MSTR-Eyebrow" + e, "X", 0.015 * (1 if e == ".L" else -1)) for e in (".L", ".R")]
    T["dudakKoseDonL"] = lambda: yerel_don("ACT-Lips_Corner.L", "X", 40)
    T["dudakKoseDonR"] = lambda: yerel_don("ACT-Lips_Corner.R", "X", 40)
    T["yanakIcYukari"] = lambda: [kanal("ACT-Cheek_Inner" + e, "Y", 0.02) for e in (".L", ".R")]
    return T


# ════════════════════════ Ağ okuma ════════════════════════
class Parca:
    def __init__(self, ad, on):
        self.ad, self.ob = ad, bpy.data.objects[on]
        dg = bpy.context.evaluated_depsgraph_get()
        me = self.ob.evaluated_get(dg).to_mesh()
        nv = len(me.vertices)
        me.calc_loop_triangles()
        lv = np.zeros(len(me.loops), np.int64); me.loops.foreach_get("vertex_index", lv)
        if me.uv_layers:
            uv = np.zeros(len(me.loops) * 2, np.float32); me.uv_layers[0].data.foreach_get("uv", uv)
            uv = uv.reshape(-1, 2)
        else:
            uv = np.zeros((len(me.loops), 2), np.float32)
        pm = np.zeros(len(me.polygons), np.int64); me.polygons.foreach_get("material_index", pm)
        ls = np.zeros(len(me.polygons), np.int64); me.polygons.foreach_get("loop_start", ls)
        lt = np.zeros(len(me.polygons), np.int64); me.polygons.foreach_get("loop_total", lt)
        lm = np.repeat(pm, lt)
        # köşe rengi (köşe başı ya da döngü başı)
        col = np.ones((len(me.loops), 4), np.float32)
        if me.color_attributes:
            ca = me.color_attributes.active_color or me.color_attributes[0]
            c = np.zeros(len(ca.data) * 4, np.float32); ca.data.foreach_get("color", c); c = c.reshape(-1, 4)
            col = c[lv] if ca.domain == 'POINT' else c
        # UV dikişinde köşeyi böl: (köşe, uv, malzeme) eşsiz
        anahtar = np.stack([lv, np.round(uv[:, 0] * 8192), np.round(uv[:, 1] * 8192), lm], 1).astype(np.int64)
        esiz, ilk, ters = np.unique(anahtar, axis=0, return_index=True, return_inverse=True)
        ters = ters.ravel()
        self.kaynak = lv[ilk]                     # bölünmüş köşe → asıl köşe
        self.uv = uv[ilk]
        self.m = lm[ilk]
        self.c = col[ilk]
        lt3 = np.zeros(len(me.loop_triangles) * 3, np.int64); me.loop_triangles.foreach_get("loops", lt3)
        self.t = ters[lt3].reshape(-1, 3)
        self.nv = nv
        self.ob.evaluated_get(dg).to_mesh_clear()
        self.taban = self.konum()
        self.fark = {}

    def konum(self):
        dg = bpy.context.evaluated_depsgraph_get()
        oe = self.ob.evaluated_get(dg)
        me = oe.to_mesh()
        assert len(me.vertices) == self.nv, (self.ad, len(me.vertices), self.nv)
        co = np.zeros(self.nv * 3, np.float32); me.vertices.foreach_get("co", co)
        oe.to_mesh_clear()
        M = np.array(self.ob.matrix_world)
        co = co.reshape(-1, 3) @ M[:3, :3].T + M[:3, 3]
        return b2m(co[self.kaynak])


def isaretler():
    """Yüz işaret noktaları (Memoji koordinatı)."""
    def kb(bn):
        return b2m([np.array(RIG.matrix_world @ PB[bn].bone.head_local)])[0]
    return {
        "goz_L": kb("BB-Eye.L"), "goz_R": kb("BB-Eye.R"),
        "agiz": kb("MSTR-Mouth"), "kose_L": kb("ACT-Lips_Corner.L"), "kose_R": kb("ACT-Lips_Corner.R"),
        "burun": kb("BB-Nose_3.M"), "cene": kb("BB-JawLine.M"), "cene_ucu": kb("BB-Chin.M"),
        "kas_L": kb("MSTR-Eyebrow.L"), "kas_R": kb("MSTR-Eyebrow.R"), "cene_eklem": kb("MSTR-Jaw"),
        "yanak_L": kb("ACT-Cheek_Outer.L"), "yanak_R": kb("ACT-Cheek_Outer.R"),
    }


# ════════════════════════ Dokular ════════════════════════
def doku_oku(yol):
    im = bpy.data.images.load(yol, check_existing=True)
    w, h = im.size
    p = np.zeros(w * h * 4, np.float32); im.pixels.foreach_get(p)
    return p.reshape(h, w, 4)


def kucult(a, n):
    h, w = a.shape[:2]
    f = h // n
    if f <= 1:
        return a
    return a[:f * n, :f * n].reshape(n, f, n, f, -1).mean((1, 3))


def doku_yaz(ad, a):
    h, w = a.shape[:2]
    if a.shape[2] == 3:
        a = np.concatenate([a, np.ones((h, w, 1), np.float32)], 2)
    im = bpy.data.images.new(ad, w, h, alpha=True)
    im.pixels.foreach_set(np.clip(a, 0, 1).astype(np.float32).ravel())
    im.filepath_raw = os.path.join(CIKTI, "doku", ad + ".png")
    im.file_format = 'PNG'
    im.save()


def dokular():
    kok = os.path.join(os.path.dirname(bpy.data.filepath), "maps")
    # Ten: boya rengi → ten rengiyle çarpılacak ayrıntı (ortalama tene oranı, 0.5 = 1×). Dudak/allık/çil/kirpik çizgisi içinde.
    ten = doku_oku(os.path.join(kok, "TEX-rain_head_diffuse.png"))
    ten = kucult(ten, 1024)
    rgb = ten[..., :3]
    dolu = rgb.max(2) > 0.03
    ort = np.median(rgb[dolu], axis=0)
    oran = rgb / ort[None, None]
    # boşluklarda (UV adası dışı) 1× (kenar taşması için yakın değeri yay)
    oran[~dolu] = 1.0
    doku_yaz("ten", np.clip(oran * 0.5, 0, 1))
    puruz = kucult(doku_oku(os.path.join(kok, "TEX-rain_head_roughness.png")), 512)
    doku_yaz("ten_puruz", np.repeat(puruz[..., :1], 3, 2))
    # Göz: R = iris maskesi, G = iris ayrıntısı (parlaklık), B = bebek maskesi
    g = kucult(doku_oku(os.path.join(kok, "layers", "TEX-rain_eyes.png")), 1024)
    rgb = g[..., :3]
    mx, mn = rgb.max(2), rgb.min(2)
    doy = (mx - mn) / np.maximum(mx, 1e-4)
    lum = rgb @ np.array([0.3, 0.5, 0.2])
    iris = np.clip((doy - 0.15) / 0.25, 0, 1) * (lum < 0.85)
    bebek = np.clip((0.12 - lum) / 0.08, 0, 1)
    # bebek iris içinde: iris maskesini bebek bölgesinde de tut (yumuşak geçiş)
    ys, xs = np.nonzero(bebek > 0.5)
    yo = (ys < bebek.shape[0] * 0.2)                       # sağ üstteki göz benek lekesi değil
    ys, xs = ys[~yo], xs[~yo]
    cy, cx = ys.mean(), xs.mean()
    yy, xx = np.mgrid[:bebek.shape[0], :bebek.shape[1]]
    r = np.hypot(yy - cy, xx - cx)
    ri = np.percentile(r[(iris > 0.5)], 97) if (iris > 0.5).any() else 230
    iris_m = np.clip((ri + 4 - r) / 8, 0, 1)
    bebek_m = bebek * (r < ri * 0.8)
    detay = np.clip(lum / max(np.percentile(lum[iris > 0.5], 70), 1e-3), 0, 2) * 0.5
    doku_yaz("goz", np.stack([iris_m, detay * iris_m + (1 - iris_m) * 0.5, bebek_m], 2))
    # Saç: boya ayrıntısı (ortalama saça oranı) ve yön (tutam teğeti UV'de)
    s = kucult(doku_oku(os.path.join(kok, "TEX-rain_hair_diffuse.png")), 1024)
    rgb = s[..., :3]
    lum = rgb @ np.array([0.3, 0.5, 0.2])
    dolu = lum > 0.004
    ort = np.median(lum[dolu])
    det = np.clip(lum / ort * 0.5, 0, 1)
    det[~dolu] = 0.5
    doku_yaz("sac", np.repeat(det[..., None], 3, 2))
    yon = kucult(doku_oku(os.path.join(kok, "layers", "TEX-rain_hair_direction.png")), 512)
    doku_yaz("sac_yon", yon[..., :3])
    # Kıyafet: atlet kabartma ve fular boşluk dokusu (ayrıntı olarak)
    ab = kucult(doku_oku(os.path.join(kok, "TEX-rain_top_bump.png")), 512)[..., :1]
    fc = kucult(doku_oku(os.path.join(kok, "layers", "TEX-rain_scarf_cavity.png")), 512)[..., :1]
    doku_yaz("kumas", np.concatenate([ab, fc, np.full_like(ab, 0.5)], 2))
    print("dokular tamam", ort)


# ════════════════════════ Ana akış ════════════════════════
def main():
    sifirla()
    if "Properties_Character_Rain" in PB:
        PB["Properties_Character_Rain"]["Dummy_Eyes"] = 0
    if "Properties_Face" in PB:
        PB["Properties_Face"]["teeth_follow_mouth"] = 1.0
    sifirla()
    bpy.context.view_layer.update()
    P = {ad: Parca(ad, on) for ad, on in PARCALAR.items()}
    pozlar = poz_tablosu()
    for ad, fn in pozlar.items():
        sifirla()
        fn()
        bpy.context.view_layer.update()
        for pa in ANAHTARLI:
            d = P[pa].konum() - P[pa].taban
            P[pa].fark[ad] = d
        if SAYFA:
            sayfa_kare(ad)
    sifirla(); bpy.context.view_layer.update()
    z = {}
    for ad, p in P.items():
        z[ad + "/v"] = p.taban.astype(np.float32)
        z[ad + "/uv"] = p.uv.astype(np.float32)
        z[ad + "/t"] = p.t.astype(np.uint32)
        z[ad + "/c"] = p.c.astype(np.float32)
        z[ad + "/m"] = p.m.astype(np.uint8)
        adlar = []
        for k, d in p.fark.items():
            sec = np.where(np.abs(d).max(1) > 2e-5)[0]
            if not len(sec):
                continue
            j = len(adlar); adlar.append(k)
            z["%s/k%di" % (ad, j)] = sec.astype(np.uint32)
            z["%s/k%dd" % (ad, j)] = d[sec].astype(np.float32)
        z[ad + "/k"] = np.array(adlar)
        print("PARCA", ad, len(p.taban), "kose", len(p.t), "ucgen", len(adlar), "anahtar")
    for k, v in isaretler().items():
        z["isaret/" + k] = v.astype(np.float32)
    z["olcek"] = np.array(OLCEK)
    np.savez_compressed(os.path.join(CIKTI, "rain_varlik.npz"), **z)
    dokular()
    if SAYFA:
        sayfa_yaz()
    print("TAMAM rain_varlik")


# ── kontrol sayfası (her ifadenin küçük önden görüntüsü) ──
_KARELER = []


def sayfa_kur():
    sc = bpy.context.scene
    gor = {PARCALAR[k] for k in ("kafa", "kas", "kirpik", "goz", "dis_ust", "dis_alt", "dil")}
    for o in sc.objects:
        o.hide_render = o.name not in gor
    cam = bpy.data.cameras.new("sayfa_k"); cam.type = 'ORTHO'; cam.ortho_scale = 0.24
    co = bpy.data.objects.new("sayfa_k", cam); sc.collection.objects.link(co)
    co.location = (0, -1.0, 1.43); co.rotation_euler = (math.radians(90), 0, 0)
    sc.camera = co
    sc.render.engine = 'BLENDER_WORKBENCH'
    sc.display.shading.light = 'STUDIO'
    sc.display.shading.color_type = 'TEXTURE'
    sc.render.resolution_x = sc.render.resolution_y = 200
    sc.render.film_transparent = False


def sayfa_kare(ad):
    if not _KARELER:
        sayfa_kur()
    yol = os.path.join(CIKTI, "_k_%02d.png" % len(_KARELER))
    bpy.context.scene.render.filepath = yol
    bpy.ops.render.render(write_still=True)
    _KARELER.append((ad, yol))


def sayfa_yaz():
    n = len(_KARELER)
    sut = 10
    sat = (n + sut - 1) // sut
    S_ = np.ones((sat * 200, sut * 200, 4), np.float32)
    for i, (ad, yol) in enumerate(_KARELER):
        a = doku_oku(yol)
        r, c = i // sut, i % sut
        S_[(sat - 1 - r) * 200:(sat - r) * 200, c * 200:(c + 1) * 200] = a[:200, :200]
        os.remove(yol)
    im = bpy.data.images.new("sayfa", S_.shape[1], S_.shape[0], alpha=True)
    im.pixels.foreach_set(S_.ravel())
    im.filepath_raw = os.path.join(CIKTI, "sayfa.png"); im.file_format = 'PNG'; im.save()
    with open(os.path.join(CIKTI, "sayfa.txt"), "w") as f:
        for i, (ad, _) in enumerate(_KARELER):
            f.write("%d %s\n" % (i, ad))


main()
