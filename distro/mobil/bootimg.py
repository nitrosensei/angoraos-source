#!/usr/bin/env python3
"""Android boot.img (başlık sürümü 0, 1, 2) açma / yeniden paketleme / komut satırı düzenleme.

AngoraOS Mobile için yazıldı: tabletteki ÇALIŞAN boot.img alınır, içindeki çekirdek (kernel) ve başlık alanları
(adresler, sayfa boyu, işletim sistemi sürümü…) olduğu gibi korunur; yalnız ramdisk (initramfs) ve komut satırı
değiştirilir. Lenovo'nun önyükleyicisi (LK) başlıktaki "second_addr" gibi alanlara takıldığı için sıfırdan
mkbootimg ile üretmek yerine bu yol seçildi (bkz. docs/mobil.md).

Kullanım:
  bootimg.py goster  boot.img                      başlığı ve bölüm boylarını yazar
  bootimg.py ac      boot.img DIZIN                bölümleri DIZIN'e çıkarır (+ baslik.json)
  bootimg.py paketle DIZIN cikti.img [--ramdisk R] [--kernel K] [--cmdline "..."] [--sinir BAYT]
  bootimg.py cmdline boot.img cikti.img [--sil ANAHTAR]... [--ekle "a=b c"]...   yalnız komut satırını değiştirir
  bootimg.py dogrula boot.img                      aç → paketle → bayt bayt aynı mı (aracın kendi denetimi)

Yalnız Python standart kitaplığı kullanır (Windows'ta da çalışır).
"""
import argparse
import hashlib
import json
import os
import struct
import sys

SIHIR = b"ANDROID!"
# v0 başlığı: sihir + 10 adet u32 + ad[16] + cmdline[512] + id[32] + ek_cmdline[1024]
V0 = struct.Struct("<8s10I16s512s32s1024s")
V1_EK = struct.Struct("<IQI")      # recovery_dtbo_size, recovery_dtbo_offset, header_size
V2_EK = struct.Struct("<IQ")       # dtb_size, dtb_addr
AVB_SIHIR = b"AVBf"


def hata(metin):
    print("bootimg: " + metin, file=sys.stderr)
    sys.exit(1)


def yuvarla(n, sayfa):
    return (n + sayfa - 1) // sayfa * sayfa


def c_metin(b):
    return b.split(b"\0", 1)[0].decode("latin-1")


def oku(yol):
    with open(yol, "rb") as f:
        veri = f.read()
    if veri[:8] != SIHIR:
        hata(f"{yol}: 'ANDROID!' başlığı yok (boot.img değil ya da MTK/Samsung özel biçimi)")
    a = V0.unpack_from(veri, 0)
    b = {
        "kernel_size": a[1], "kernel_addr": a[2], "ramdisk_size": a[3], "ramdisk_addr": a[4],
        "second_size": a[5], "second_addr": a[6], "tags_addr": a[7], "page_size": a[8],
        "header_version": a[9], "os_version": a[10],
        "name": c_metin(a[11]), "cmdline": c_metin(a[12]), "id": a[13].hex(), "extra_cmdline": c_metin(a[14]),
    }
    if b["header_version"] > 2:
        hata(f"başlık sürümü {b['header_version']} desteklenmiyor (yalnız 0, 1, 2)")
    if b["page_size"] not in (2048, 4096, 8192, 16384):
        hata(f"beklenmedik sayfa boyu {b['page_size']}")
    poz = V0.size
    if b["header_version"] >= 1:
        b["recovery_dtbo_size"], b["recovery_dtbo_offset"], b["header_size"] = V1_EK.unpack_from(veri, poz)
        poz += V1_EK.size
    if b["header_version"] >= 2:
        b["dtb_size"], b["dtb_addr"] = V2_EK.unpack_from(veri, poz)
    # Ham başlık alanı (bilinmeyen/üretici baytları dahil) korunur: yeniden paketlerken aynen yazılır
    b["_ham_baslik"] = veri[:b["page_size"]].hex()
    sayfa = b["page_size"]
    bolumler = {}
    p = sayfa
    sira = [("kernel", b["kernel_size"]), ("ramdisk", b["ramdisk_size"]), ("second", b["second_size"])]
    if b["header_version"] >= 1:
        sira.append(("recovery_dtbo", b["recovery_dtbo_size"]))
    if b["header_version"] >= 2:
        sira.append(("dtb", b["dtb_size"]))
    for ad, boy in sira:
        bolumler[ad] = veri[p:p + boy]
        if len(bolumler[ad]) != boy:
            hata(f"{ad} bölümü kesik (dosya kısa)")
        p += yuvarla(boy, sayfa)
    b["_kullanilan"] = p
    b["_dosya_boyu"] = len(veri)
    b["_avb_dipnot"] = veri[-64:-60] == AVB_SIHIR
    return b, bolumler, veri


def kimlik(b, bolumler):
    """mkbootimg ile aynı SHA1 kimliği: her bölüm + boyu (u32)."""
    h = hashlib.sha1()
    ads = ["kernel", "ramdisk", "second"]
    if b["header_version"] >= 1:
        ads.append("recovery_dtbo")
    if b["header_version"] >= 2:
        ads.append("dtb")
    for ad in ads:
        v = bolumler.get(ad, b"")
        h.update(v)
        h.update(struct.pack("<I", len(v)))
    return h.digest() + b"\0" * 12


def yaz(b, bolumler, cikti, sinir=None):
    sayfa = b["page_size"]
    baslik = bytearray(bytes.fromhex(b["_ham_baslik"]))
    eski_id = bytes.fromhex(b["id"])
    cmd = b["cmdline"].encode("latin-1")
    ek = b.get("extra_cmdline", "").encode("latin-1")
    if len(cmd) > 511:
        # Sığmayan kısım ek komut satırına taşınır (LK ikisini birleştirir)
        bol = cmd.rfind(b" ", 0, 511)
        if bol < 0:
            hata("komut satırı bölünemiyor")
        ek = (cmd[bol + 1:] + (b" " + ek if ek else b"")).strip()
        cmd = cmd[:bol]
    if len(ek) > 1023:
        hata("komut satırı çok uzun (512 + 1024 bayt sınırı)")
    yeni = dict(b)
    for ad in ("kernel", "ramdisk", "second", "recovery_dtbo", "dtb"):
        if ad in bolumler:
            yeni[ad + "_size"] = len(bolumler[ad])
    # Bölümler değişmediyse üreticinin kimliği aynen korunur; değiştiyse mkbootimg gibi yeniden hesaplanır
    id_ = eski_id if not b.get("_degisti") else kimlik(yeni, bolumler)
    V0.pack_into(baslik, 0, SIHIR, yeni["kernel_size"], b["kernel_addr"], yeni["ramdisk_size"], b["ramdisk_addr"],
                 yeni["second_size"], b["second_addr"], b["tags_addr"], sayfa, b["header_version"], b["os_version"],
                 b["name"].encode("latin-1"), cmd, id_, ek)
    poz = V0.size
    if b["header_version"] >= 1:
        dtbo_off = 0
        if yeni.get("recovery_dtbo_size"):
            dtbo_off = sayfa + yuvarla(yeni["kernel_size"], sayfa) + yuvarla(yeni["ramdisk_size"], sayfa) + \
                yuvarla(yeni["second_size"], sayfa)
        V1_EK.pack_into(baslik, poz, yeni.get("recovery_dtbo_size", 0), dtbo_off, b["header_size"])
        poz += V1_EK.size
    if b["header_version"] >= 2:
        V2_EK.pack_into(baslik, poz, yeni.get("dtb_size", 0), b["dtb_addr"])
    cikis = bytearray(baslik)
    ads = ["kernel", "ramdisk", "second"]
    if b["header_version"] >= 1:
        ads.append("recovery_dtbo")
    if b["header_version"] >= 2:
        ads.append("dtb")
    for ad in ads:
        v = bolumler.get(ad, b"")
        cikis += v + b"\0" * (yuvarla(len(v), sayfa) - len(v))
    if sinir and len(cikis) > sinir:
        hata(f"çıktı {len(cikis)} bayt, bölüm sınırı {sinir} bayt: sığmıyor")
    with open(cikti, "wb") as f:
        f.write(cikis)
    return len(cikis)


def goster(yol):
    b, bol, veri = oku(yol)
    print(f"dosya            : {yol} ({len(veri)} bayt)")
    print(f"başlık sürümü    : {b['header_version']}   sayfa: {b['page_size']}")
    for ad in ("kernel", "ramdisk", "second", "recovery_dtbo", "dtb"):
        if ad in bol:
            print(f"{ad:16} : {len(bol[ad]):>10} bayt  sha256 {hashlib.sha256(bol[ad]).hexdigest()[:16]}…")
    print(f"adresler         : kernel 0x{b['kernel_addr']:08x} ramdisk 0x{b['ramdisk_addr']:08x} "
          f"second 0x{b['second_addr']:08x} tags 0x{b['tags_addr']:08x}")
    print(f"os_version       : 0x{b['os_version']:08x}   ad: {b['name']!r}")
    print(f"cmdline          : {b['cmdline']}")
    if b["extra_cmdline"]:
        print(f"ek cmdline       : {b['extra_cmdline']}")
    print(f"kimlik doğru mu  : {kimlik(b, bol).hex() == b['id']}")
    print(f"AVB dipnotu      : {'var (kilidi açık önyükleyici yok sayar)' if b['_avb_dipnot'] else 'yok'}")
    k = bol["kernel"]
    tur = "gzip" if k[:2] == b"\x1f\x8b" else ("lz4" if k[:4] == b"\x02\x21\x4c\x18" else ("Image (ham)" if k[56:60] == b"ARMd" else "bilinmiyor"))
    r = bol["ramdisk"]
    rtur = "gzip" if r[:2] == b"\x1f\x8b" else ("lz4" if r[:4] in (b"\x02\x21\x4c\x18", b"\x04\x22\x4d\x18") else ("cpio" if r[:6] == b"070701" else "bilinmiyor"))
    print(f"kernel biçimi    : {tur}   ramdisk biçimi: {rtur}")


def ac(yol, dizin):
    b, bol, veri = oku(yol)
    os.makedirs(dizin, exist_ok=True)
    for ad, v in bol.items():
        with open(os.path.join(dizin, ad), "wb") as f:
            f.write(v)
    b["_eski_id_gecerli"] = kimlik(b, bol).hex() == b["id"]
    with open(os.path.join(dizin, "baslik.json"), "w", encoding="utf-8") as f:
        json.dump(b, f, indent=1, ensure_ascii=False)
    print(f"açıldı: {dizin} ({', '.join(f'{k}={len(v)}' for k, v in bol.items())})")


def paketle(dizin, cikti, ramdisk=None, kernel=None, cmdline=None, sinir=None):
    with open(os.path.join(dizin, "baslik.json"), encoding="utf-8") as f:
        b = json.load(f)
    bol = {}
    for ad in ("kernel", "ramdisk", "second", "recovery_dtbo", "dtb"):
        p = os.path.join(dizin, ad)
        if os.path.exists(p):
            with open(p, "rb") as f:
                bol[ad] = f.read()
    degisti = False
    for ad, yol in (("ramdisk", ramdisk), ("kernel", kernel)):
        if yol:
            with open(yol, "rb") as f:
                yeni = f.read()
            degisti |= yeni != bol.get(ad)
            bol[ad] = yeni
    if cmdline is not None:
        b["cmdline"], b["extra_cmdline"] = cmdline, ""
    b["_degisti"] = degisti
    boy = yaz(b, bol, cikti, sinir)
    print(f"paketlendi: {cikti} ({boy} bayt)")


def cmdline_duzenle(yol, cikti, sil, ekle):
    b, bol, _ = oku(yol)
    parcalar = (b["cmdline"] + " " + b["extra_cmdline"]).split()
    sil_anahtar = set(sil or [])
    kalan = [p for p in parcalar if p.split("=", 1)[0] not in sil_anahtar]
    for e in ekle or []:
        for p in e.split():
            anahtar = p.split("=", 1)[0]
            kalan = [k for k in kalan if k.split("=", 1)[0] != anahtar]
            kalan.append(p)
    b["cmdline"], b["extra_cmdline"] = " ".join(kalan), ""
    b["_eski_id_gecerli"] = kimlik(b, bol).hex() == b["id"]
    b["_degisti"] = False
    yaz(b, bol, cikti)
    print("yeni cmdline: " + " ".join(kalan))


def dogrula(yol):
    import tempfile
    b, bol, veri = oku(yol)
    with tempfile.TemporaryDirectory() as d:
        ac(yol, d)
        cikti = os.path.join(d, "yeniden.img")
        paketle(d, cikti)
        with open(cikti, "rb") as f:
            yeni = f.read()
    ayni = yeni == veri[:len(yeni)]
    print(f"yeniden paketleme bayt bayt aynı: {ayni} (kullanılan {len(yeni)} / dosya {len(veri)} bayt)")
    sys.exit(0 if ayni else 1)


def main():
    p = argparse.ArgumentParser(description="Android boot.img aracı (AngoraOS Mobile)")
    a = p.add_subparsers(dest="komut", required=True)
    a.add_parser("goster").add_argument("img")
    x = a.add_parser("ac"); x.add_argument("img"); x.add_argument("dizin")
    x = a.add_parser("paketle"); x.add_argument("dizin"); x.add_argument("cikti")
    x.add_argument("--ramdisk"); x.add_argument("--kernel"); x.add_argument("--cmdline")
    x.add_argument("--sinir", type=lambda s: int(s, 0))
    x = a.add_parser("cmdline"); x.add_argument("img"); x.add_argument("cikti")
    x.add_argument("--sil", action="append"); x.add_argument("--ekle", action="append")
    a.add_parser("dogrula").add_argument("img")
    g = p.parse_args()
    if g.komut == "goster":
        goster(g.img)
    elif g.komut == "ac":
        ac(g.img, g.dizin)
    elif g.komut == "paketle":
        paketle(g.dizin, g.cikti, g.ramdisk, g.kernel, g.cmdline, g.sinir)
    elif g.komut == "cmdline":
        cmdline_duzenle(g.img, g.cikti, g.sil, g.ekle)
    elif g.komut == "dogrula":
        dogrula(g.img)


if __name__ == "__main__":
    main()
