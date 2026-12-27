"""Web uygulaması penceresinin arka ucu (QML'de 'WebUyg'). Uygulama: angora-webuyg <kimlik>.
Profil her uygulamaya ayrı ve kalıcıdır (~/.local/share/angora/webuyg/<kimlik>/profil): çerezler ve oturumlar başka
web uygulamalarıyla ya da tarayıcıyla paylaşılmaz. Ortak işler (bildirim, rozet, indirme) web_temel.py'de."""
import os

from PySide6.QtCore import Slot, Property

from . import webuyg
from .web_temel import WebArkaTemel


class WebUygArka(WebArkaTemel):
    def __init__(self, kimlik, parent=None):
        k = kimlik if webuyg.kimlik_gecerli(kimlik) else ""
        yap = webuyg.yapilandirma_oku(k) if k else {}
        veri = os.path.join(webuyg.veri_dizini(), k or "_gecersiz", "profil")
        super().__init__(webuyg.ONEK + (k or "gecersiz"), yap.get("ad") or "Web Uygulaması", veri,
                         yap.get("simge") or "applications-internet",
                         "/org/angoraos/WebUyg/" + webuyg.dbus_parcasi(k), webuyg.ONEK + (k or "x"), parent)
        self._uyg_kimlik, self._yap = k, yap

    gecerli = Property(bool, lambda s: bool(s._yap.get("adres")), constant=True)
    ad = Property(str, lambda s: s._yap.get("ad") or "Web Uygulaması", constant=True)
    adres = Property(str, lambda s: s._yap.get("adres") or "", constant=True)
    simge = Property(str, lambda s: s._yap.get("simge") or "applications-internet", constant=True)
    kimlik = Property(str, lambda s: s._uyg_kimlik, constant=True)

    @Slot(str, result=bool)
    def izinli(self, adres):
        """Gezinme uygulamanın içinde mi kalsın (aynı site, izinli alanlar, oturum açma sağlayıcıları)."""
        return webuyg.izinli_mi(adres, self._yap.get("adres", ""), self._yap.get("alanlar") or [])

    # ── İzin kararları (bildirim, mikrofon, kamera, konum): uygulama.json'da kalıcı ──
    @Slot(str, result=str)
    def izinKarari(self, tur):
        return str((self._yap.get("izinler") or {}).get(tur, ""))

    @Slot(str, str)
    def izinKaydet(self, tur, karar):
        izinler = dict(self._yap.get("izinler") or {})
        if karar:
            izinler[tur] = karar
        else:
            izinler.pop(tur, None)
        self._yap["izinler"] = izinler
        if self._uyg_kimlik:
            try:
                webuyg.yapilandirma_yaz(self._uyg_kimlik, self._yap)
            except OSError as e:
                print("angora-webuyg: izin kaydedilemedi:", e)

    @Slot()
    def izinleriSifirla(self):
        self._yap["izinler"] = {}
        if self._uyg_kimlik:
            webuyg.yapilandirma_yaz(self._uyg_kimlik, self._yap)

    def _bildirim_izni(self, _bildirim):
        return self.izinKarari("bildirim") == "izin"

    @Slot(result=str)
    def tarayicidaAcAdres(self):
        return self._yap.get("adres", "")
