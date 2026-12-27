#!/usr/bin/env python3
"""AngoraOS sürüm listesi (surumler.json) yönetimi — yayinla.sh çağırır (derleme kapsayıcısı, /root/iso/surumler.json).

Liste, kurulu sistemlerin "yeni sürüm var mı / destek ne zaman bitiyor" sorusunun tek kaynağıdır. Depoyla birlikte
https://angora.org.tr/depo/surumler.json (+ .asc imza) olarak yayımlanır; istemci: desktop/angora/surum_politika.py.
Politika: docs/surum-politikasi.md.

  surumler.py --dosya F olustur KARARLI_TAKMA_AD             liste yoksa boş liste (kararli = bu sürümün takma adı)
  surumler.py --dosya F ekle AD MARK [--yayin T] [--debian D] [--not METİN] [--ara-adim] [--eol T]
                                     listede yoksa kaydı ekler, politika uygulanmaz (geçiş için)
  surumler.py --dosya F ac AD MARK [--debian D] [--not METİN] [--ara-adim] [--gun N] [--tarih T]
                                     yeni sürümü yayımla: önceki sürümlere son destek günü (yayın + N gün, varsayılan 90)
                                     ve yükseltme hedefi yazılır. İlan edilmiş bir tarih asla öne çekilmez.
  surumler.py --dosya F eol AD [TARİH] [--zorla]   son destek gününü ilan et / değiştir (varsayılan: bugün).
                                     Daha önce ilan edilmiş tarihi öne çekmek --zorla ister.
  surumler.py --dosya F not AD METİN
  surumler.py --dosya F mark AD | durum AD | kararli | desteklenen | kodlar | goster | duzenle
"""
import argparse
import datetime
import json
import os
import re
import sys

DESTEK_GUN = 90     # bir sonraki sürüm çıktıktan sonra önceki sürümün desteği (gün)


def anahtar(ad):
    return tuple(int(p) for p in re.findall(r"\d+", ad))


def bugun(t=None):
    return datetime.date.fromisoformat(t) if t else datetime.date.today()


def oku(yol):
    with open(yol, encoding="utf-8") as f:
        return json.load(f)


def yaz(yol, v):
    duzenle(v)
    v["olusturma"] = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    v["surumler"].sort(key=lambda s: anahtar(s["ad"]))
    with open(yol + ".yeni", "w", encoding="utf-8") as f:
        json.dump(v, f, ensure_ascii=False, indent=1)
        f.write("\n")
    os.replace(yol + ".yeni", yol)


def duzenle(v, t=None):
    """Tarihi geçen sürüm "eol" olur (istemci de tarihe bakar; bu, listeyi okuyan insanlar ve aynalar için)."""
    g = bugun(t)
    for s in v["surumler"]:
        if s.get("eol_tarihi") and bugun(s["eol_tarihi"]) <= g:
            s["durum"] = "eol"


def bul(v, ad):
    return next((s for s in v["surumler"] if s["ad"] == ad), None)


def kayit(ad, mark, a):
    return {"ad": ad, "mark": int(mark), "kod": "mark%d" % int(mark), "debian": a.debian or "trixie",
            "durum": "destekleniyor", "yayin_tarihi": a.yayin,
            "eol_tarihi": None, "yukseltme_hedefi": None, "notlar": a.not_ or "",
            "ara_adim": bool(a.ara_adim)}


def hedef_belirle(v, t):
    """Her sürümün yükseltme hedefi: desteği süren en yeni sürüm; arada taban (Debian) değiştiren bir "ara adım"
    sürümü varsa önce o (atlanamaz)."""
    destek = sorted((s for s in v["surumler"] if s.get("durum") != "eol"
                     and not (s.get("eol_tarihi") and bugun(s["eol_tarihi"]) <= t)), key=lambda s: anahtar(s["ad"]))
    if not destek:
        return
    en_yeni = destek[-1]
    for s in v["surumler"]:
        if anahtar(s["ad"]) >= anahtar(en_yeni["ad"]):
            s["yukseltme_hedefi"] = None
            continue
        ara = [d for d in destek if d.get("ara_adim") and anahtar(s["ad"]) < anahtar(d["ad"])]
        s["yukseltme_hedefi"] = (ara[0] if ara else en_yeni)["ad"]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--dosya", required=True)
    p.add_argument("komut")
    p.add_argument("arg", nargs="*")
    p.add_argument("--debian")
    p.add_argument("--not", dest="not_")
    p.add_argument("--ara-adim", action="store_true")
    p.add_argument("--gun", type=int, default=DESTEK_GUN)
    p.add_argument("--tarih")
    p.add_argument("--yayin")
    p.add_argument("--eol")
    p.add_argument("--zorla", action="store_true")
    a = p.parse_args()
    k, x = a.komut, a.arg

    if k == "olustur":
        if not os.path.exists(a.dosya):
            yaz(a.dosya, {"bicim": 1, "aciklama": "AngoraOS sürümleri ve destek süreleri. Politika: "
                          "https://angora.org.tr/surumler", "politika": {"destek_gun_sonraki_surumden_sonra": DESTEK_GUN,
                          "eol_uyari_gun": 30}, "kararli_takma_ad": x[0] if x else None, "surumler": []})
        return 0
    v = oku(a.dosya)
    if k == "ekle":
        if not bul(v, x[0]):
            s = kayit(x[0], x[1], a)
            if a.eol:
                s["eol_tarihi"] = a.eol
            v["surumler"].append(s)
            yaz(a.dosya, v)
        return 0
    if k == "ac":
        t = bugun(a.tarih)
        ad, mark = x[0], int(x[1])
        s = bul(v, ad)
        if not s:
            s = kayit(ad, mark, a)
            s["yayin_tarihi"] = t.isoformat()
            v["surumler"].append(s)
        else:
            if s["mark"] != mark:
                sys.exit("surumler: %s zaten Mark%d olarak kayıtlı" % (ad, s["mark"]))
            if a.not_ is not None:
                s["notlar"] = a.not_
            if a.debian:
                s["debian"] = a.debian
            s["ara_adim"] = s.get("ara_adim") or bool(a.ara_adim)
            s["durum"], s["eol_tarihi"] = "destekleniyor", s.get("eol_tarihi")
        # Daha eski ve desteği süren sürümler: son destek günü = bu yayın + N gün (daha erken ilan edilmişse o kalır)
        son = (t + datetime.timedelta(days=a.gun)).isoformat()
        for o in v["surumler"]:
            if anahtar(o["ad"]) < anahtar(ad) and o.get("durum") != "eol":
                if not o.get("eol_tarihi") or o["eol_tarihi"] > son:
                    o["eol_tarihi"] = son
        duzenle(v, t.isoformat())
        hedef_belirle(v, t)
        yaz(a.dosya, v)
        return 0
    if k == "eol":
        s = bul(v, x[0]) or sys.exit("surumler: %s listede yok" % x[0])
        t = (x[1] if len(x) > 1 else bugun().isoformat())
        bugun(t)
        if s.get("eol_tarihi") and t < s["eol_tarihi"] and not a.zorla:
            sys.exit("surumler: %s için %s ilan edilmiş; öne çekmek için --zorla (politika: ilan edilen tarih "
                     "kullanıcıya verilmiş sözdür)" % (x[0], s["eol_tarihi"]))
        s["eol_tarihi"] = t
        if t > bugun().isoformat():
            s["durum"] = "destekleniyor"
        duzenle(v)
        hedef_belirle(v, bugun())
        yaz(a.dosya, v)
        return 0
    if k == "not":
        s = bul(v, x[0]) or sys.exit("surumler: %s listede yok" % x[0])
        s["notlar"] = " ".join(x[1:])
        yaz(a.dosya, v)
        return 0
    if k == "duzenle":      # tarihi geçenleri "eol" yap, hedefleri yenile; değişiklik yoksa dosyaya dokunma
        once = json.dumps(v, sort_keys=True)
        duzenle(v)
        hedef_belirle(v, bugun())
        if json.dumps(v, sort_keys=True) != once:
            yaz(a.dosya, v)
        return 0
    if k == "mark":
        s = bul(v, x[0])
        print(s["mark"] if s else "")
        return 0
    if k == "durum":
        duzenle(v)
        s = bul(v, x[0])
        print(s["durum"] if s else "yok")
        return 0
    if k == "debian":
        s = bul(v, x[0])
        print((s or {}).get("debian") or "trixie")
        return 0
    if k == "kararli":
        print(v.get("kararli_takma_ad") or "")
        return 0
    if k == "desteklenen":
        duzenle(v)
        for s in v["surumler"]:
            if s["durum"] != "eol":
                print(s["ad"], s["mark"])
        return 0
    if k == "kodlar":
        for s in v["surumler"]:
            print(s["ad"], s["mark"])
        return 0
    if k == "goster":
        duzenle(v)
        print("kararli = %s" % (v.get("kararli_takma_ad") or "-"))
        for s in v["surumler"]:
            print("  %-6s Mark%-3s %-6s %-14s yayın %-10s son destek %-10s → %s%s" % (
                s["ad"], s["mark"], s.get("debian", ""), s["durum"], s.get("yayin_tarihi") or "-",
                s.get("eol_tarihi") or "-", s.get("yukseltme_hedefi") or "-", " (ara adım)" if s.get("ara_adim") else ""))
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
