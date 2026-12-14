"""Mesajlar: telefonun SMS/iMessage iletileri (NitroDrop telefon bağlantısı). Apple'ın Metin Mesajı Yönlendirme'si gibi:
Bluetooth ile bağlı telefon (iPhone ya da Android, Ayarlar → NitroDrop → Telefon) üzerinden iletiler okunur ve
gönderilir; arayüzde yeşil baloncuk.

angora-drop hizmeti (oturum veriyolu: org.angoraos.NitroDrop, /org/angoraos/NitroDrop) ile dbus-python konuşulur:
  org.angoraos.NitroDrop.Telefon1   Durum() → a{sv} {durum, ad, adres, ozellikler, …}
                                    Mesajlar() → aa{sv} {kimlik, adres, ad, metin, zaman (ms), ben, okundu, durum}
                                    MesajGonder(s adres, s metin) → b
      sinyaller: TelefonDurumu(), MesajGeldi(a{sv})  (yeni gelen ya da durumu değişen ileti: gonderiliyor → gonderildi | hata)
Telefon, iletileri Bluetooth'un MAP profiliyle verir: telefonun bu bilgisayar bağlıyken aldığı iletiler gelir (iPhone eski
yazışma geçmişini paylaşmaz). Ek (fotoğraf/dosya) gönderilemez; yalnız metin.

Sinyaller GLib ana döngüsüyle gelir; Qt bu sistemde GLib olay dağıtıcısını kullandığı için ayrıca iş parçacığı gerekmez."""
import hashlib
import re

SERVIS = "org.angoraos.NitroDrop"
YOL = "/org/angoraos/NitroDrop"
TELEFON = "org.angoraos.NitroDrop.Telefon1"


def _veriyolu():
    try:
        import dbus
        from dbus.mainloop.glib import DBusGMainLoop
    except ImportError:
        return None
    try:
        DBusGMainLoop(set_as_default=True)
        return dbus.SessionBus()
    except Exception:
        return None


def sohbet_anahtari(adres):
    """Aynı kişinin iletileri tek sohbette: numaranın son 10 hanesi (e-posta/iMessage adresi küçük harf)."""
    a = (adres or "").strip()
    if "@" in a or re.search(r"[A-Za-zÇĞİÖŞÜçğıöşü]", a):
        return a.lower()
    r = re.sub(r"\D", "", a)
    return r[-10:] if len(r) > 10 else r


def konu_no(adres):
    """Sohbet anahtarından kararlı bir sayı (arayüz sohbetleri s|cihaz|konu diye tanır)."""
    return int(hashlib.sha1(sohbet_anahtari(adres).encode()).hexdigest()[:12], 16)


def ileti_coz(m, cihaz):
    """Hizmetin a{sv} iletisi → arayüz iletisi."""
    try:
        adres, durum = str(m.get("adres", "")), str(m.get("durum", ""))
        ben = bool(m.get("ben", False))
        i = {"kimlik": f"sms:{cihaz}:{m['kimlik']}", "ben": ben, "gonderenKimlik": adres, "gonderen": str(m.get("ad", "")),
             "zaman": int(m.get("zaman", 0)), "kanal": "sms",
             "durum": {"gonderiliyor": "gonderiliyor", "hata": "hata", "gonderildi": "gonderildi"}.get(durum, ""),
             "tur": "metin", "metin": str(m.get("metin", "")), "dosya": "", "dosyaAd": "", "boyut": 0, "en": 0, "boy": 0,
             "sure": 0, "tx": "", "tepkiler": [], "ses": False, "konu": konu_no(adres), "adresler": [adres] if adres else [],
             "okundu": bool(m.get("okundu", ben)), "ekKimlik": "", "ekParca": 0}
    except (KeyError, TypeError, ValueError):
        return None
    return i


class NitroSms:
    """Arayüze olay(tur, veri) ile bildirir: cihazlar, sohbetler, iletiler, yuklendi. (Eski KDE Connect arka ucuyla aynı yüz.)"""

    def __init__(self, olay):
        self.olay = olay
        self.bus = _veriyolu()
        self.cihazlar = {}          # adres → {kimlik, ad}
        self.sohbetler = {}         # (cihaz, konu) → son ileti
        self.iletiler = {}          # (cihaz, konu) → {kimlik: ileti}
        self._adres = {}            # (cihaz, konu) → telefonun bildiği adres (yanıt buraya gider)
        self._yerel = {}            # hizmetin geçici "local-N" kimliği → arayüzdeki kimlik (gönderiliyor → gönderildi)
        if self.bus is not None:
            try:
                self.bus.add_signal_receiver(self._sahip_degisti, "NameOwnerChanged", "org.freedesktop.DBus", arg0=SERVIS)
                self.bus.add_signal_receiver(lambda: self.yenile(), "TelefonDurumu", TELEFON, path=YOL)
                self.bus.add_signal_receiver(self._mesaj_geldi, "MesajGeldi", TELEFON, path=YOL)
            except Exception:
                pass

    @property
    def var(self):
        return self.bus is not None

    def _nesne(self):
        return self.bus.get_object(SERVIS, YOL, introspect=False)

    def calisiyor(self):
        try:
            return bool(self.bus) and self.bus.name_has_owner(SERVIS)
        except Exception:
            return False

    def _sahip_degisti(self, _ad, _eski, yeni):
        if yeni:
            self.yenile()
        else:
            self.cihazlar = {}
            self.olay("cihazlar", {"cihazlar": []})

    def yenile(self):
        """Mesajları paylaşan bağlı telefon (varsa) ve iletileri. Hizmeti D-Bus ile başlatmaz."""
        if not self.calisiyor():
            if self.cihazlar:
                self.cihazlar = {}
                self.olay("cihazlar", {"cihazlar": []})
            return

        def durum_geldi(d):
            d = {str(k): v for k, v in d.items()}
            adres = str(d.get("adres", ""))
            ozellik = [str(o) for o in d.get("ozellikler", [])]
            yeni = {adres: {"kimlik": adres, "ad": str(d.get("ad", "")) or "Telefon"}} \
                if adres and str(d.get("durum")) == "bagli" and "mesaj" in ozellik else {}
            if yeni != self.cihazlar:
                self.cihazlar = yeni
                self.olay("cihazlar", {"cihazlar": list(yeni.values())})
            if yeni:
                self._nesne().Mesajlar(dbus_interface=TELEFON, reply_handler=self._mesajlar_geldi, error_handler=lambda _e: None)
        try:
            self._nesne().Durum(dbus_interface=TELEFON, reply_handler=durum_geldi, error_handler=lambda _e: None)
        except Exception:
            pass

    def _cihaz(self):
        return next(iter(self.cihazlar), "")

    def _mesajlar_geldi(self, liste):
        c = self._cihaz()
        if not c:
            return
        for m in liste:
            self._ekle(c, {str(k): v for k, v in m.items()}, sessiz=True)
        self.olay("sohbetler", {"cihaz": c})

    def _mesaj_geldi(self, m):
        c = self._cihaz()
        if c:
            self._ekle(c, {str(k): v for k, v in m.items()}, sessiz=False)

    def _ekle(self, c, m, sessiz):
        hk = str(m.get("kimlik", ""))
        i = ileti_coz(m, c)
        if not i:
            return
        anahtar = (c, i["konu"])
        kutu = self.iletiler.setdefault(anahtar, {})
        yeni = True
        # Gönderdiğimiz ileti: önce "local-N" (gönderiliyor), sonra telefonun verdiği kimlikle (gönderildi) gelir
        if i["ben"]:
            for eski_k, eski in list(kutu.items()):
                if eski["ben"] and eski["durum"] == "gonderiliyor" and eski["metin"] == i["metin"] and eski_k != i["kimlik"]:
                    kutu.pop(eski_k)
                    i["kimlik"] = eski_k        # arayüzdeki satır yerinde güncellensin
                    yeni = False
                    break
        if i["kimlik"] in kutu:
            yeni = False
        kutu[i["kimlik"]] = i
        if i["adresler"]:
            self._adres[anahtar] = i["adresler"][0]
        son = self.sohbetler.get(anahtar)
        if not son or i["zaman"] >= son["zaman"] or son["kimlik"] == i["kimlik"]:
            self.sohbetler[anahtar] = i
        if not sessiz:
            self.olay("ileti", {"cihaz": c, "konu": i["konu"], "ileti": i, "yeni": yeni and not hk.startswith("local-")})

    def sohbet_iste(self, k, konu, adet=60):
        """Telefon geçmiş sohbet istemeyi desteklemez; elimizdekiler zaten yüklü."""
        self.olay("yuklendi", {"cihaz": k, "konu": int(konu), "adet": len(self.iletiler.get((k, int(konu)), {}))})

    def _gonder(self, adres, metin):
        if not self.calisiyor():
            raise RuntimeError("NitroDrop çalışmıyor.")
        self._nesne().MesajGonder(adres, metin, dbus_interface=TELEFON,
                                  reply_handler=lambda ok: None if ok else self.yenile(), error_handler=lambda _e: self.yenile(),
                                  timeout=60)

    def yanitla(self, k, konu, metin, yollar=()):
        if yollar:
            raise ValueError("Telefon üzerinden yalnız metin gönderilebilir.")
        adres = self._adres.get((k, int(konu)))
        if not adres:
            raise RuntimeError("Bu sohbetin numarası bilinmiyor.")
        self._gonder(adres, metin)

    def yeni_gonder(self, k, numaralar, metin, yollar=()):
        if yollar:
            raise ValueError("Telefon üzerinden yalnız metin gönderilebilir.")
        for n in numaralar:
            self._gonder(n, metin)

    def ek_iste(self, k, parca, benzersiz):
        """Ek indirme yok (telefon MAP ile ek vermez)."""
        return
