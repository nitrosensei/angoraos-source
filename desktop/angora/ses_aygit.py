"""Ses aygıtları (Ayarlar → Ses ve görüşme penceresi): gerçekten kullanılabilenler, okunaklı adlarla.

`wpctl status` listesi iki yerde yanıltıyordu: takılı olmayan jak/HDMI girişleri seçilebilir görünüyor (seçince ses
değişmiyor), Bluetooth kulaklığın mikrofonu ise "Filters" altında kaldığı için hiç görünmüyordu."""
import json
import os
import subprocess

GIZLI = ("angora_",)            # kendi süzgeçlerimiz (hoparlör iyileştirme, arama mikrofonu)
TUR_ADI = {"Speaker": "Dahili hoparlör", "Headphones": "Kulaklık (jak)", "Headset": "Kulaklık (jak)", "Mic": "Dahili mikrofon"}


def _pactl(tur):
    try:
        c = subprocess.run(["pactl", "-f", "json", "list", tur], capture_output=True, timeout=4,
                           env={**os.environ, "LC_ALL": "C.UTF-8"})
        return json.loads(c.stdout.decode("utf-8", "replace") or "[]")
    except (OSError, ValueError, subprocess.SubprocessError):
        return []


def _oku(komut):
    try:
        return subprocess.run(komut, capture_output=True, text=True, timeout=4).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def ayikla(liste, varsayilan):
    """pactl JSON → [{id (PipeWire düğümü), dugum, ad, varsayilan, bt}]"""
    s = []
    for a in liste:
        ad, p = a.get("name") or "", a.get("properties") or {}
        if not ad or ad.endswith(".monitor") or ad.startswith(GIZLI) or not str(p.get("object.id", "")).isdigit():
            continue
        kapi = next((k for k in a.get("ports") or [] if k.get("name") == a.get("active_port")), None) or {}
        if kapi.get("availability") == "not available":
            continue
        bt = ad.startswith("bluez_") or p.get("device.api") == "bluez5"
        tanim = a.get("description") or ad
        tur = kapi.get("type") or ""
        if not bt and p.get("device.bus") != "usb" and "usb" not in ad:
            if tur == "Mic" and "headset" in (kapi.get("name", "") + tanim).lower():
                tanim = "Kulaklık mikrofonu (jak)"
            else:
                tanim = TUR_ADI.get(tur, tanim)
        s.append({"id": str(p["object.id"]), "dugum": ad, "ad": tanim, "varsayilan": ad == varsayilan, "bt": bt})
    # Aynı ada düşen iki dahili aygıt ayırt edilsin
    for x in s:
        ayni = [y for y in s if y["ad"] == x["ad"]]
        if len(ayni) > 1:
            for i, y in enumerate(ayni[1:], 2):
                y["ad"] = f"{y['ad']} {i}"
    return s


def gorusme_aygitlari(d):
    """Bluetooth telefondaki görüşmede Bluetooth kulaklığın mikrofonu kullanılamaz: bağdaştırıcı iki ses hattını (telefon +
    kulaklık) birden taşıyamıyor, kulaklık kipine geçince iki yön de susuyordu. Kulaklık yalnız dinlemek için kalır."""
    return {**d, "girisler": [g for g in d["girisler"] if not g["bt"]]}


def aygitlar():
    return {"cikislar": ayikla(_pactl("sinks"), _oku(["pactl", "get-default-sink"])),
            "girisler": ayikla(_pactl("sources"), _oku(["pactl", "get-default-source"]))}
