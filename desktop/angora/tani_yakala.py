"""Angora'nın Python/QML uygulamalarında yakalanmamış hatayı "Analiz ve İyileştirmeler" için sistem günlüğüne yazar.

Yalnız kullanıcı izin verdiyse (/etc/angora/tani.json "acik": true) kurulur; izin yoksa hiçbir şey yapılmaz.
Günlüğe giden: uygulama adı, hata türü ve kısa iletisi, çağrı yığınındaki dosya ADLARI (yol değil), satır ve işlev
adları. Değişken değerleri, ortam değişkenleri ve komut satırı yazılmaz. Okuyan ve gönderen: angora-tani hizmeti
(tani.py), gönderirken metni bir kez daha temizler."""
import json
import os
import socket
import struct
import sys
import threading
import traceback

AYAR = "/etc/angora/tani.json"
GUNLUK = "/run/systemd/journal/socket"
EN_COK = 3          # bir süreçten en çok bu kadar rapor (döngüye giren hata günlüğü doldurmasın)


def _acik():
    try:
        with open(AYAR, encoding="utf-8") as f:
            return json.load(f).get("acik") is True
    except (OSError, ValueError, AttributeError):
        return False


def _alan(ad, deger):
    v = deger.encode("utf-8", "replace")
    if b"\n" in v:
        return ad.encode() + b"\n" + struct.pack("<Q", len(v)) + v + b"\n"
    return ad.encode() + b"=" + v + b"\n"


def _gunluge_yaz(alanlar):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
    try:
        s.sendto(b"".join(_alan(k, v) for k, v in alanlar.items()), GUNLUK)
    finally:
        s.close()


def _rapor(uygulama, tur, deger, iz):
    cerceveler = [f"{os.path.basename(c.filename)}:{c.lineno} {c.name}" for c in traceback.extract_tb(iz)][-30:]
    ileti = str(deger).replace("\n", " ")[:200]
    # Günlük satırında hatanın yeri görünsün: yalnız son çerçevenin dosya adı ve satırı (ileti metni bilerek yazılmaz)
    yer = ", " + cerceveler[-1].split(" ", 1)[0] if cerceveler else ""
    _gunluge_yaz({
        "MESSAGE": f"angora-{uygulama}: yakalanmamış hata ({tur.__name__}{yer})",
        "PRIORITY": "3",
        "SYSLOG_IDENTIFIER": "angora-py",
        "ANGORA_UYG": uygulama,
        "ANGORA_ISTISNA": f"{tur.__name__}: {ileti}" if ileti else tur.__name__,
        "ANGORA_YIGIN": json.dumps(cerceveler, ensure_ascii=False),
    })


def kur(uygulama):
    """sys.excepthook ve threading.excepthook'u sarar (önceki davranış — hatayı ekrana yazmak — sürer)."""
    if not _acik():
        return
    sayac = [0]

    def yaz(tur, deger, iz):
        if sayac[0] >= EN_COK or tur in (KeyboardInterrupt, SystemExit):
            return
        sayac[0] += 1
        try:
            _rapor(uygulama, tur, deger, iz)
        except Exception:  # noqa: BLE001  (raporlama hiçbir zaman uygulamayı bozmamalı)
            pass

    eski = sys.excepthook

    def kanca(tur, deger, iz):
        yaz(tur, deger, iz)
        eski(tur, deger, iz)
    sys.excepthook = kanca

    eski_is = threading.excepthook

    def is_kancasi(a):
        yaz(a.exc_type, a.exc_value, a.exc_traceback)
        eski_is(a)
    threading.excepthook = is_kancasi
