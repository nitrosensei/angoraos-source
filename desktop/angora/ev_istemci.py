"""Home Assistant WebSocket istemcisi (Ev uygulaması ve kabuktaki Ev karosu kullanır).

/api/websocket üzerinden: auth_required → auth → auth_ok, ardından istek/yanıt (id ile eşlenir) ve abonelikler.
Kalıcı abonelikler (subscribe_entities, bildirimler) her yeniden bağlantıda kendiliğinden yeniden kurulur.
Bağlantı koparsa artan aralıklarla (1 sn → 60 sn, rastgele kaydırmalı) yeniden denenir; ağ değişince ve
bilgisayar uykudan uyanınca (ping yanıtsız kalınca) hemen denenir. Tümü Qt olay döngüsünde, engellemeden çalışır."""
import json
import random
import time

from PySide6.QtCore import QObject, QTimer, QUrl, Signal
from PySide6.QtNetwork import QAbstractSocket, QNetworkRequest
from PySide6.QtWebSockets import QWebSocket

BEKLEMELER = (1, 2, 4, 8, 15, 30, 60)    # saniye; son değer tavan
PING_ARALIGI = 30000
PING_ZAMAN_ASIMI = 10000
ISTEK_ZAMAN_ASIMI = 20000
BAGLANTI_ZAMAN_ASIMI = 15000


def ws_adresi(taban):
    """http(s)://ev:8123[/yol] → ws(s)://ev:8123[/yol]/api/websocket"""
    u = QUrl(taban.strip().rstrip("/"))
    u.setScheme("wss" if u.scheme() == "https" else "ws")
    u.setPath(u.path().rstrip("/") + "/api/websocket")
    return u


class VarlikDurumlari:
    """subscribe_entities'in sıkıştırılmış olaylarını ({a, c, r}) tam durum sözlüğüne çevirir.
    Her varlık: {"s": durum, "a": öznitelikler, "lc": son değişim, "lu": son güncelleme}."""

    def __init__(self):
        self.d = {}

    def temizle(self):
        self.d = {}

    def uygula(self, olay):
        degisen = set()
        for eid, v in (olay.get("a") or {}).items():
            lc = v.get("lc", 0)
            self.d[eid] = {"s": v.get("s", "unknown"), "a": dict(v.get("a") or {}), "lc": lc, "lu": v.get("lu", lc)}
            degisen.add(eid)
        for eid, fark in (olay.get("c") or {}).items():
            e = self.d.get(eid)
            if e is None:
                continue
            arti, eksi = fark.get("+") or {}, fark.get("-") or {}
            if "s" in arti:
                e["s"] = arti["s"]
            if "a" in arti:
                e["a"].update(arti["a"])
            for k in eksi.get("a") or ():
                e["a"].pop(k, None)
            if "lc" in arti:
                e["lc"] = e["lu"] = arti["lc"]
            if "lu" in arti:
                e["lu"] = arti["lu"]
            degisen.add(eid)
        for eid in olay.get("r") or ():
            if self.d.pop(eid, None) is not None:
                degisen.add(eid)
        return degisen


class HaIstemci(QObject):
    """Tek bir Home Assistant örneğine WebSocket bağlantısı.

    belirtec_saglayici(geri, yenile) → geri(erisim_belirteci | None) — erişim belirtecini (gerekirse yenileyip) verir.
    durum: kapali | baglaniyor | dogrulaniyor | bagli | bekliyor (yeniden denemeden önce) | yetkisiz"""
    durumDegisti = Signal(str)
    baglandi = Signal(str)                 # HA sürümü
    yetkiHatasi = Signal(str)
    hataOlustu = Signal(str)

    def __init__(self, parent=None):
        super().__init__(parent)
        self._ws = QWebSocket("", parent=self)
        self._ws.connected.connect(self._baglandi)
        self._ws.disconnected.connect(self._koptu)
        self._ws.textMessageReceived.connect(self._ileti)
        if hasattr(self._ws, "errorOccurred"):
            self._ws.errorOccurred.connect(self._soket_hatasi)
        self._adres = None
        self._saglayici = None
        self._durum = "kapali"
        self._sira = 0
        self._bekleyen = {}               # id → (geri, zamanlayıcı başlangıcı)
        self._aboneler = {}               # id → olay geri çağrısı
        self._kalici = []                 # [{ileti, olay, sonuc, id}]
        self._deneme = 0
        self._yenilendi = False           # auth_invalid sonrası bir kez belirteç yenilendi mi
        self._son_hata = ""
        self.surum = ""
        self._kasitli = False
        self._hemen = False               # kopunca beklemeden yeniden aç (belirteç yenilendi)

        self._yeniden = QTimer(self)
        self._yeniden.setSingleShot(True)
        self._yeniden.timeout.connect(self._ac)
        self._ping = QTimer(self)
        self._ping.setInterval(PING_ARALIGI)
        self._ping.timeout.connect(self._ping_at)
        self._pong_bekle = QTimer(self)
        self._pong_bekle.setSingleShot(True)
        self._pong_bekle.setInterval(PING_ZAMAN_ASIMI)
        self._pong_bekle.timeout.connect(self._olu_baglanti)
        self._acilis = QTimer(self)
        self._acilis.setSingleShot(True)
        self._acilis.setInterval(BAGLANTI_ZAMAN_ASIMI)
        self._acilis.timeout.connect(self._olu_baglanti)
        self._suresi = QTimer(self)
        self._suresi.setInterval(5000)
        self._suresi.timeout.connect(self._zaman_asimlari)
        self._ag_izle()

    # ── Dış arayüz ─────────────────────────────────────────────
    @property
    def durum(self):
        return self._durum

    @property
    def son_hata(self):
        return self._son_hata

    def sonraki_deneme(self):
        """Bekleme sürüyorsa kalan saniye."""
        return max(0, round(self._yeniden.remainingTime() / 1000)) if self._yeniden.isActive() else 0

    def baglan(self, taban_adres, belirtec_saglayici):
        self.kes()
        self._adres = ws_adresi(taban_adres)
        self._saglayici = belirtec_saglayici
        self._deneme = 0
        self._kasitli = False
        self._ac()

    def kes(self):
        self._kasitli = True
        for z in (self._yeniden, self._ping, self._pong_bekle, self._acilis, self._suresi):
            z.stop()
        if self._ws.state() != QAbstractSocket.UnconnectedState:
            self._ws.abort()
        self._bekleyenleri_dusur()
        self._durum_ayarla("kapali")

    def simdi_dene(self):
        """Bekleme sürüyorsa hemen dene (ağ geri geldi, kullanıcı 'Yeniden dene' dedi…)."""
        if self._adres is None or self._durum in ("bagli", "baglaniyor", "dogrulaniyor"):
            return
        self._yeniden.stop()
        self._deneme = 0
        self._ac()

    def istek(self, ileti, geri=None):
        """ileti: {"type": ...}; geri(basari, sonuc_ya_da_hata). Bağlı değilse hemen başarısız döner."""
        if self._durum != "bagli":
            if geri:
                geri(False, {"code": "baglanti_yok", "message": "Home Assistant'a bağlı değil"})
            return 0
        return self._gonder(ileti, geri)

    def servis(self, alan, servis, veri=None, hedef=None, geri=None):
        m = {"type": "call_service", "domain": alan, "service": servis, "service_data": veri or {}}
        if hedef:
            m["target"] = {"entity_id": hedef}
        return self.istek(m, geri)

    def kalici_abone(self, ileti, olay_geri, sonuc_geri=None):
        """Yeniden bağlantılarda kendiliğinden yinelenen abonelik (subscribe_entities, persistent_notification/subscribe…)."""
        k = {"ileti": ileti, "olay": olay_geri, "sonuc": sonuc_geri, "id": 0}
        self._kalici.append(k)
        if self._durum == "bagli":
            self._abone_kur(k)

    def abone_temizle(self):
        self._kalici = []
        self._aboneler = {}

    # ── İç işleyiş ─────────────────────────────────────────────
    def _durum_ayarla(self, d):
        if d != self._durum:
            self._durum = d
            self.durumDegisti.emit(d)

    def _ac(self):
        if self._adres is None:
            return
        if self._ws.state() != QAbstractSocket.UnconnectedState:
            self._kasitli = True
            self._ws.abort()
        self._kasitli = False
        self._durum_ayarla("baglaniyor")
        self._acilis.start()
        istek = QNetworkRequest(self._adres)
        istek.setRawHeader(b"User-Agent", b"AngoraOS-Ev/1.0")
        self._ws.open(istek)

    def _baglandi(self):
        self._durum_ayarla("dogrulaniyor")    # sunucu auth_required gönderecek

    def _soket_hatasi(self, _hata):
        self._son_hata = self._ws.errorString()

    def _koptu(self):
        for z in (self._ping, self._pong_bekle, self._acilis, self._suresi):
            z.stop()
        self._bekleyenleri_dusur()
        if self._kasitli or self._durum == "yetkisiz" or self._ws.state() != QAbstractSocket.UnconnectedState:
            return                     # kasıtlı kapatma ya da yeni bağlantı çoktan açılıyor
        if self._hemen:
            self._hemen = False
            self._yeniden.start(100)
            return
        bekle = BEKLEMELER[min(self._deneme, len(BEKLEMELER) - 1)]
        bekle = bekle * (0.8 + random.random() * 0.4)
        self._deneme += 1
        self._yeniden.start(int(bekle * 1000))
        self._durum_ayarla("bekliyor")

    def _olu_baglanti(self):
        """Ping yanıtsız ya da açılış takıldı: bağlantıyı bırak, yeniden dene."""
        self._son_hata = "Home Assistant yanıt vermiyor"
        self._ws.abort()
        if self._ws.state() == QAbstractSocket.UnconnectedState and self._durum not in ("bekliyor", "kapali"):
            self._koptu()

    def _bekleyenleri_dusur(self):
        bekleyen, self._bekleyen = self._bekleyen, {}
        self._aboneler = {}
        for geri, _ in bekleyen.values():
            if geri:
                try:
                    geri(False, {"code": "baglanti_koptu", "message": "Bağlantı koptu"})
                except Exception as e:  # geri çağrı hatası istemciyi düşürmemeli
                    print("ev: geri çağrı hatası:", repr(e))

    def _zaman_asimlari(self):
        simdi = time.monotonic()
        for i, (geri, t) in list(self._bekleyen.items()):
            if simdi - t > ISTEK_ZAMAN_ASIMI / 1000:
                self._bekleyen.pop(i, None)
                if geri:
                    geri(False, {"code": "zaman_asimi", "message": "Home Assistant yanıt vermedi"})

    def _gonder(self, ileti, geri=None):
        self._sira += 1
        m = dict(ileti, id=self._sira)
        self._bekleyen[self._sira] = (geri, time.monotonic())
        self._ws.sendTextMessage(json.dumps(m, separators=(",", ":")))
        return self._sira

    def _abone_kur(self, k):
        def sonuc(basari, s):
            if not basari:
                self._aboneler.pop(k["id"], None)
            if k["sonuc"]:
                k["sonuc"](basari, s)
        k["id"] = self._gonder(k["ileti"], sonuc)
        self._aboneler[k["id"]] = k["olay"]

    def _kimlik_gonder(self, belirtec):
        if self._ws.state() != QAbstractSocket.ConnectedState:
            return
        if not belirtec:
            self._yetkisiz("Oturum açmanız gerekiyor")
            return
        self._ws.sendTextMessage(json.dumps({"type": "auth", "access_token": belirtec}))

    def _yetkisiz(self, ileti):
        self._durum_ayarla("yetkisiz")
        self._kasitli = True
        self._ws.close()
        self.yetkiHatasi.emit(ileti)

    def _ileti(self, metin):
        try:
            veri = json.loads(metin)
        except ValueError:
            return
        for m in veri if isinstance(veri, list) else [veri]:
            if isinstance(m, dict):
                try:
                    self._isle(m)
                except Exception as e:  # tek bir bozuk ileti bağlantıyı düşürmemeli
                    print("ev: ileti işlenemedi:", repr(e), str(m)[:200])

    def _isle(self, m):
        tur = m.get("type")
        if tur == "auth_required":
            self._acilis.stop()
            self.surum = m.get("ha_version", "")
            self._saglayici(self._kimlik_gonder, self._yenilendi)
        elif tur == "auth_ok":
            self.surum = m.get("ha_version", self.surum)
            self._deneme = 0
            self._yenilendi = False
            self._sira = 0
            self._bekleyen = {}
            # Birden çok iletiyi tek pakette alalım (HA 2022.12+); eski sürümler yok sayar
            self._gonder({"type": "supported_features", "features": {"coalesce_messages": 1}})
            self._durum_ayarla("bagli")
            self._ping.start()
            self._suresi.start()
            for k in self._kalici:
                self._abone_kur(k)
            self.baglandi.emit(self.surum)
        elif tur == "auth_invalid":
            if not self._yenilendi:
                # Belirteç süresi dolmuş olabilir: bir kez yenileyip yeniden dene
                self._yenilendi = True
                self._hemen = True
                self._ws.close()
            else:
                self._yenilendi = False
                self._yetkisiz(m.get("message") or "Oturum geçersiz")
        elif tur == "result":
            b = self._bekleyen.pop(m.get("id"), None)
            if b and b[0]:
                if m.get("success"):
                    b[0](True, m.get("result"))
                else:
                    b[0](False, m.get("error") or {})
        elif tur == "event":
            g = self._aboneler.get(m.get("id"))
            if g:
                g(m.get("event") or {})
        elif tur == "pong":
            self._bekleyen.pop(m.get("id"), None)
            self._pong_bekle.stop()

    def _ping_at(self):
        if self._durum == "bagli":
            self._gonder({"type": "ping"})
            self._pong_bekle.start()

    # ── Ağ değişikliği ─────────────────────────────────────────
    def _ag_izle(self):
        try:
            from PySide6.QtNetwork import QNetworkInformation
            if not QNetworkInformation.instance():
                QNetworkInformation.loadDefaultBackend()
            ni = QNetworkInformation.instance()
            if ni:
                ni.reachabilityChanged.connect(self._ag_degisti)
        except (ImportError, AttributeError, RuntimeError):
            pass

    def _ag_degisti(self, erisim):
        from PySide6.QtNetwork import QNetworkInformation
        if erisim in (QNetworkInformation.Reachability.Disconnected, QNetworkInformation.Reachability.Unknown):
            return
        if self._durum == "bagli":
            self._ping_at()            # ağ değişti: bağlantı hâlâ canlı mı?
        elif self._durum == "bekliyor":
            self.simdi_dene()
