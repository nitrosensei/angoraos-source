"""Ekran kaydı alt süreci: xdg-desktop-portal ScreenCast → PipeWire → GStreamer → MP4.

Kullanım: python3 -m angora.ekran_kayit '{"x":…, "y":…, "en":…, "boy":…, "mik":false, "sistem":true, "cikti":"…mp4"}'
  x/y/en/boy: kaydedilecek alan, mantıksal genel koordinat (Wayland, KWin).
stdin komutları (satır satır): basla | duraklat | devam | dur | iptal | mik 0/1 | sistem 0/1
stdout (JSON satırları): {"durum": izin|hazir|basladi|duraklatildi|devam|bitiyor|bitti|hata|sessiz, …}

Neden portal: KWin'in zkde_screencast protokolü .desktop dosyasında X-KDE-Wayland-Interfaces isteyen
"kısıtlı" bir protokol ve Python'dan Wayland istemcisi gerektirir. Portal (xdg-desktop-portal-kde) aynı
KWin akışını PipeWire düğümü olarak verir; persist_mode=2 + restore_token ile izin yalnız ilk kez sorulur.
Bütün ekranlar bir kez seçilir (multiple=true); alanın bulunduğu ekranın akışı kullanılır, videocrop keser."""
import json
import os
import sys

import dbus
from dbus.mainloop.glib import DBusGMainLoop
import gi
gi.require_version("Gst", "1.0")
from gi.repository import GLib, Gst  # noqa: E402

PORTAL = ("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop")
SC = "org.freedesktop.portal.ScreenCast"
JETON = os.path.expanduser("~/.config/angora/ekran-kayit.json")
FPS = int(os.environ.get("ANGORA_KAYIT_FPS", "30"))


def yaz(**m):
    sys.stdout.write(json.dumps(m, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def jeton_oku():
    try:
        with open(JETON, encoding="utf-8") as f:
            return json.load(f).get("restore_token", "")
    except (OSError, ValueError):
        return ""


def jeton_yaz(j):
    try:
        os.makedirs(os.path.dirname(JETON), exist_ok=True)
        with open(JETON, "w", encoding="utf-8") as f:
            json.dump({"restore_token": j}, f)
    except OSError:
        pass


def caps_boyutu(caps):
    """Caps'teki piksel boyutu. GStreamer 1.26 Python katmanında get_structure() bir StructureWrapper döndürür
    ve get_int yalnız "with" içinde çalışır; eski sürümlerde doğrudan çalışır."""
    s = caps.get_structure(0)
    if hasattr(s, "get_int"):
        return s.get_int("width")[1], s.get_int("height")[1]
    with s as y:
        return y.get_int("width")[1], y.get_int("height")[1]


# GStreamer / portal iletileri İngilizce ve teknik: kullanıcıya gerçek nedeni sade Türkçe söyle
def sade_hata(ileti, kaynak=""):
    m = (ileti or "").lower()
    if "not-negotiated" in m or "not negotiated" in m:
        return "Ekran görüntüsü kaydediciye uygun biçimde alınamadı."
    if "no space" in m or "disk full" in m:
        return "Diskte yer kalmadı."
    if kaynak.startswith("filesink") or "permission" in m or ("could not open" in m and "writing" in m):
        return "Kayıt dosyası yazılamadı (Videolar klasörüne yazılamıyor)."
    if kaynak.startswith("pipewiresrc") or "pipewire" in m or "internal data stream error" in m:
        return "Ekran görüntüsü akışı kesildi."
    if kaynak.startswith("kaynak_") or "pulse" in m:
        return "Ses kaynağı açılamadı."
    return "Kayıt sırasında beklenmeyen bir sorun oluştu."


def yap(fabrika, ad=None, **oz):
    e = Gst.ElementFactory.make(fabrika, ad)
    if e is None:
        raise RuntimeError(f"GStreamer öğesi yok: {fabrika}")
    for k, v in oz.items():
        k = k.replace("_", "-")
        if e.find_property(k) is not None:
            Gst.util_set_object_arg(e, k, str(v).lower() if isinstance(v, bool) else str(v))
    return e


class Kayit:
    def __init__(self, istek):
        self.i = istek
        self.bag = dbus.SessionBus()
        self.portal = self.bag.get_object(*PORTAL)
        self.sc = dbus.Interface(self.portal, SC)
        self.gonderen = self.bag.get_unique_name()[1:].replace(".", "_")
        self.sayac = 0
        self.oturum = None
        self.hat = None
        self.ses = {}
        self.bozuk = set()          # açılamayan ses kaynakları (mikrofon yok vb.)
        self.durum = "hazirlik"
        self.dongu = GLib.MainLoop()
        self.bekleyen_basla = False

    # ── Portal ────────────────────────────────────────────────
    def istek(self, yontem, *bas, secenek=None, geri=None):
        self.sayac += 1
        jeton = f"angora{os.getpid()}_{self.sayac}"
        yol = f"/org/freedesktop/portal/desktop/request/{self.gonderen}/{jeton}"
        sec = dbus.Dictionary(secenek or {}, signature="sv")
        sec["handle_token"] = jeton

        def yanit(kod, sonuc):
            alici.remove()
            if kod != 0:
                self.hata("Ekran paylaşımı izni verilmedi." if kod == 1 else "Ekran paylaşımı başlatılamadı.", iptal=kod == 1)
                return
            geri(sonuc)
        alici = self.bag.add_signal_receiver(yanit, "Response", "org.freedesktop.portal.Request", PORTAL[0], yol)
        getattr(self.sc, yontem)(*bas, sec)

    def surum_ozellik(self, ad, yedek):
        try:
            return int(self.portal.Get(SC, ad, dbus_interface=dbus.PROPERTIES_IFACE))
        except dbus.DBusException:
            return yedek

    def baslat(self):
        self.istek("CreateSession", secenek={"session_handle_token": f"angora{os.getpid()}"}, geri=self._oturum)

    def _oturum(self, s):
        self.oturum = str(s["session_handle"])
        imlec = self.surum_ozellik("AvailableCursorModes", 1)
        sec = {"types": dbus.UInt32(1), "multiple": dbus.Boolean(True),
               "cursor_mode": dbus.UInt32(2 if imlec & 2 else 1)}
        if self.surum_ozellik("version", 1) >= 4:
            sec["persist_mode"] = dbus.UInt32(2)
            j = jeton_oku()
            if j:
                sec["restore_token"] = j
        self.istek("SelectSources", dbus.ObjectPath(self.oturum), secenek=sec, geri=self._secildi)

    def _secildi(self, _):
        yaz(durum="izin")   # ilk kez: KDE ekran seçme penceresi burada açılır
        self.istek("Start", dbus.ObjectPath(self.oturum), "", geri=self._basladi)

    def _basladi(self, s):
        if s.get("restore_token"):
            jeton_yaz(str(s["restore_token"]))
        akislar = [(int(d), dict(o)) for d, o in s.get("streams", [])]
        if not akislar:
            return self.hata("Paylaşılacak ekran seçilmedi.")
        cx, cy = self.i["x"] + self.i["en"] / 2, self.i["y"] + self.i["boy"] / 2
        secilen = akislar[0]
        for a in akislar:
            px, py = (int(v) for v in a[1].get("position", (0, 0)))
            en, boy = (int(v) for v in a[1].get("size", (0, 0)))
            if px <= cx < px + en and py <= cy < py + boy:
                secilen = a
                break
        dugum, oz = secilen
        self.konum = tuple(int(v) for v in oz.get("position", (0, 0)))
        self.boyut = tuple(int(v) for v in oz.get("size", (0, 0)))
        fd = self.sc.OpenPipeWireRemote(dbus.ObjectPath(self.oturum), dbus.Dictionary({}, signature="sv")).take()
        try:
            self.hat_kur(fd, dugum, ses=True)
        except Exception as e:  # noqa: BLE001
            print("angora-ekran-kayit: hat kurulamadı:", e, file=sys.stderr)
            return self.hata("Kayıt başlatılamadı: " + (str(e) if "kurulu" in str(e) else "gerekli bir bileşen eksik."))
        for ad in ("mik", "sistem"):
            if ad not in self.ses:
                yaz(durum="sessiz", kaynak=ad)     # ses kodlayıcısı yok vb.
        yaz(durum="hazir", kodlayici=self.kodlayici)
        self.durum = "hazir"
        if self.bekleyen_basla:
            self.komut("basla")

    # ── GStreamer ─────────────────────────────────────────────
    def kodlayici_sec(self):
        tercih = os.environ.get("ANGORA_KAYIT_KODLAYICI", "")
        sira = ([tercih] if tercih else []) + ["x264enc", "vah264enc", "openh264enc", "vp8enc"]
        for ad in sira:
            if Gst.ElementFactory.find(ad):
                return ad
        raise RuntimeError("Video kodlayıcısı kurulu değil")

    def hat_kur(self, fd, dugum, ses):
        self.fd, self.dugum = fd, dugum
        h = Gst.Pipeline.new("angora-kayit")
        self.kodlayici = self.kodlayici_sec()
        webm = self.kodlayici == "vp8enc"
        if webm and self.i["cikti"].endswith(".mp4"):
            self.i["cikti"] = self.i["cikti"][:-4] + ".webm"
        kaynak = yap("pipewiresrc", fd=fd, path=dugum, do_timestamp=True, keepalive_time=1000, always_copy=True)
        cevir1 = yap("videoconvert")
        self.kirp = yap("videocrop", "kirp")
        oran = yap("videorate")
        oran_s = yap("capsfilter", caps=f"video/x-raw,framerate={FPS}/1")
        cevir2 = yap("videoconvert")
        bicim = yap("capsfilter", caps="video/x-raw,format=" + ("NV12" if self.kodlayici == "vah264enc" else "I420"))
        kuyruk = yap("queue", max_size_buffers=0, max_size_time=0, max_size_bytes=0)
        if self.kodlayici == "x264enc":
            kod = yap("x264enc", speed_preset="veryfast", key_int_max=FPS * 2, quantizer=21, tune="zerolatency")
            Gst.util_set_object_arg(kod, "pass", "qual")       # sabit kalite (CRF benzeri), quantizer=21
        elif self.kodlayici == "vah264enc":
            kod = yap("vah264enc", key_int_max=FPS * 2, rate_control="cqp", qpi=22, qpp=24)
        elif self.kodlayici == "openh264enc":
            kod = yap("openh264enc", bitrate=8000000, complexity="high")
        else:
            kod = yap("vp8enc", deadline=1, cpu_used=8, target_bitrate=6000000, keyframe_max_dist=FPS * 2)
        ayr = None if webm else yap("h264parse")
        self.mux = yap("webmmux" if webm else "mp4mux", "mux")
        cikis = yap("filesink", location=self.i["cikti"])
        ogeler = [kaynak, cevir1, self.kirp, oran, oran_s, cevir2, bicim, kuyruk, kod] + ([ayr] if ayr else [])
        for e in ogeler + [self.mux, cikis]:
            h.add(e)
        for a, b in zip(ogeler, ogeler[1:]):
            if not a.link(b):
                raise RuntimeError(f"bağlanamadı: {a.get_name()} → {b.get_name()}")
        ogeler[-1].link(self.mux)
        self.mux.link(cikis)
        # Kesme değerleri gerçek piksel boyutu belli olunca (HiDPI) ayarlanır
        self.kirp.get_static_pad("sink").add_probe(Gst.PadProbeType.EVENT_DOWNSTREAM, self._caps_yakala)

        self.ses = {}
        # İki ses kolu da kurulur; kapalı olan sessizdedir (volume mute), kayıt sırasında açılıp kapatılabilir.
        kaynaklar = [k for k in (("sistem", "@DEFAULT_MONITOR@"), ("mik", None)) if k[0] not in self.bozuk] if ses else []
        ses_kodlayici = next((k for k in (("opusenc",) if webm else ("avenc_aac", "fdkaacenc", "voaacenc", "opusenc"))
                              if Gst.ElementFactory.find(k)), None)
        if not ses_kodlayici:
            kaynaklar = []
        if kaynaklar:
            karistir = yap("audiomixer") if len(kaynaklar) > 1 else None
            if karistir:
                h.add(karistir)
            for ad, aygit in kaynaklar:
                oz = {"do_timestamp": True, "provide_clock": False}
                if aygit:
                    oz["device"] = aygit
                zincir = [yap("pulsesrc", "kaynak_" + ad, **oz), yap("audioconvert"), yap("audioresample"),
                          yap("capsfilter", caps="audio/x-raw,rate=48000,channels=2"),
                          yap("volume", "ses_" + ad, mute=not self.i.get(ad)), yap("queue")]
                for e in zincir:
                    h.add(e)
                for a, b in zip(zincir, zincir[1:]):
                    a.link(b)
                self.ses[ad] = zincir[4]
                son = zincir[-1]
                if karistir:
                    son.link(karistir)
                else:
                    tek = son
            ses_son = karistir or tek
            zincir = [yap("audioconvert"), yap(ses_kodlayici, bitrate=160000), yap("queue")]
            for e in zincir:
                h.add(e)
            ses_son.link(zincir[0])
            zincir[0].link(zincir[1])
            zincir[1].link(zincir[2])
            zincir[2].link(self.mux)
        self.hat = h
        veriyolu = h.get_bus()
        veriyolu.add_signal_watch()
        veriyolu.connect("message", self._ileti)
        h.set_state(Gst.State.READY)

    def _caps_yakala(self, pad, bilgi):
        # Yoklamada çıkan bir istisna CAPS olayını yutar ve hat "not-negotiated" ile durur (eski "Ekran kaydı
        # başarısız: Internal data stream error" hatası buydu); bu yüzden her şey korunur.
        try:
            olay = bilgi.get_event()
            if olay.type == Gst.EventType.CAPS:
                self._kirp_ayarla(*caps_boyutu(olay.parse_caps()))
        except Exception as e:  # noqa: BLE001
            print("angora-ekran-kayit: kesme ayarlanamadı:", e, file=sys.stderr)
        return Gst.PadProbeReturn.OK

    def _kirp_ayarla(self, gw, gh):
        if gw <= 0 or gh <= 0:
            return
        ow, oh = max(1, self.boyut[0] or gw), max(1, self.boyut[1] or gh)
        sx, sy = gw / ow, gh / oh
        sol = min(gw - 2, max(0, round((self.i["x"] - self.konum[0]) * sx)))
        ust = min(gh - 2, max(0, round((self.i["y"] - self.konum[1]) * sy)))
        en = max(2, min(gw - sol, round(self.i["en"] * sx)) // 2 * 2)       # H.264 için çift boyut
        boy = max(2, min(gh - ust, round(self.i["boy"] * sy)) // 2 * 2)
        self.kirp.set_property("left", sol)
        self.kirp.set_property("top", ust)
        self.kirp.set_property("right", max(0, gw - sol - en))
        self.kirp.set_property("bottom", max(0, gh - ust - boy))

    def _ileti(self, _veriyolu, m):
        if m.type == Gst.MessageType.EOS:
            self.kapat(basarili=True)
        elif m.type == Gst.MessageType.ERROR:
            hata, ayrinti = m.parse_error()
            kaynak = m.src.get_name() if m.src else ""
            print("angora-ekran-kayit:", kaynak, hata.message, ayrinti, file=sys.stderr)
            if kaynak.startswith("kaynak_") and self.durum in ("hazir", "basliyor") and self.ses:
                # Ses kaynağı açılamadı (ör. mikrofon yok) → o kaynak olmadan yeniden kur
                ad = kaynak[len("kaynak_"):]
                self.hat.set_state(Gst.State.NULL)
                self.bozuk.add(ad)
                yaz(durum="sessiz", kaynak=ad)
                try:
                    self.hat_kur(os.dup(self.fd), self.dugum, ses=True)       # yalnız bozuk kaynak düşer
                except Exception as e:  # noqa: BLE001
                    return self.hata("Kayıt sesi olmadan da başlatılamadı.")
                if self.durum in ("basliyor", "kayit"):
                    self.hat.set_state(Gst.State.PLAYING)
                return
            if self.durum in ("kayit", "duraklatildi"):
                yaz(durum="hata", ileti=sade_hata(hata.message, kaynak) + " Kaydedilen kısım saklandı.")
                self.durum = "bitiyor"
                self.hat.send_event(Gst.Event.new_eos())
                GLib.timeout_add_seconds(4, lambda: self.kapat(basarili=True) and False)
            else:
                self.hata(sade_hata(hata.message, kaynak))
        elif m.type == Gst.MessageType.STATE_CHANGED and m.src == self.hat:
            _eski, yeni, _ = m.parse_state_changed()
            if yeni == Gst.State.PLAYING and self.durum == "basliyor":
                self.durum = "kayit"
                yaz(durum="basladi")

    # ── Komutlar ──────────────────────────────────────────────
    def komut(self, k):
        k = k.strip()
        if k == "basla":
            if self.hat is None:
                self.bekleyen_basla = True
                return
            if self.durum == "hazir":
                self.durum = "basliyor"
                self.hat.set_state(Gst.State.PLAYING)
        elif k == "duraklat" and self.durum == "kayit":
            self.hat.set_state(Gst.State.PAUSED)    # canlı hat: devamda çalışma zamanı kaldığı yerden sürer
            self.durum = "duraklatildi"
            yaz(durum="duraklatildi")
        elif k == "devam" and self.durum == "duraklatildi":
            self.hat.set_state(Gst.State.PLAYING)
            self.durum = "kayit"
            yaz(durum="devam")
        elif k.startswith("mik ") or k.startswith("sistem "):
            ad, d = k.split(" ", 1)
            if ad in self.ses:
                self.ses[ad].set_property("mute", d != "1")
        elif k == "dur":
            if self.durum in ("kayit", "duraklatildi", "basliyor"):
                if self.durum == "duraklatildi":
                    self.hat.set_state(Gst.State.PLAYING)
                self.durum = "bitiyor"
                yaz(durum="bitiyor")
                self.hat.send_event(Gst.Event.new_eos())
                GLib.timeout_add_seconds(6, lambda: self.kapat(basarili=True) and False)   # EOS gelmezse
            else:
                self.iptal()
        elif k == "iptal":
            self.iptal()

    def _stdin(self, kanal, _kosul):
        satir = kanal.readline()
        if not satir:
            self.iptal()
            return False
        self.komut(satir)
        return True

    def iptal(self):
        if self.hat:
            self.hat.set_state(Gst.State.NULL)
        try:
            os.remove(self.i["cikti"])
        except OSError:
            pass
        self.oturum_kapat()
        self.dongu.quit()

    def hata(self, ileti, iptal=False):
        yaz(durum="hata", ileti=ileti, iptal=iptal)
        if self.hat:
            self.hat.set_state(Gst.State.NULL)
        try:
            if os.path.exists(self.i["cikti"]) and os.path.getsize(self.i["cikti"]) == 0:
                os.remove(self.i["cikti"])
        except OSError:
            pass
        self.oturum_kapat()
        self.dongu.quit()

    def kapat(self, basarili):
        if self.hat is None:
            return False
        self.hat.set_state(Gst.State.NULL)
        self.hat = None
        self.oturum_kapat()
        if basarili:
            yaz(durum="bitti", yol=self.i["cikti"])
        self.dongu.quit()
        return False

    def oturum_kapat(self):
        if self.oturum:
            try:
                dbus.Interface(self.bag.get_object(PORTAL[0], self.oturum), "org.freedesktop.portal.Session").Close()
            except dbus.DBusException:
                pass
            self.oturum = None


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    istek = json.loads(sys.argv[1])
    DBusGMainLoop(set_as_default=True)
    Gst.init(None)
    if not Gst.ElementFactory.find("pipewiresrc"):
        yaz(durum="hata", ileti="Ekran kaydı bileşeni (PipeWire eklentisi) kurulu değil.")
        return 1
    k = Kayit(istek)
    GLib.io_add_watch(GLib.IOChannel.unix_new(sys.stdin.fileno()), GLib.PRIORITY_DEFAULT,
                      GLib.IOCondition.IN | GLib.IOCondition.HUP, k._stdin)
    try:
        k.baslat()
    except dbus.DBusException as e:
        print("angora-ekran-kayit: portal:", e.get_dbus_message(), file=sys.stderr)
        yaz(durum="hata", ileti="Ekran paylaşımı hizmeti yanıt vermedi. Oturumu kapatıp yeniden açmayı deneyin.")
        return 1
    k.dongu.run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
