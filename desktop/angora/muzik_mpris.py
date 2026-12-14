"""MPRIS2 (org.mpris.MediaPlayer2.angora_muzik): kabuk, medya tuşları, playerctl, Bluetooth kulaklık/araba Müzik'i denetleyebilsin.

dbus-python ayrı bir GLib döngüsünde (arka iş parçacığı) çalışır; MPRIS türleri (x, o, a{sv}) doğru gitsin diye
QtDBus yerine bu yol seçildi. Gelen çağrılar `istek(ad, deger)` geri çağrısıyla Qt iş parçacığına aktarılır
(MuzikArka bunu sinyal üzerinden kuyruklu bağlantıyla alır). python3-dbus / python3-gi yoksa sessizce devre dışı kalır."""
import threading

AD = "org.mpris.MediaPlayer2.angora_muzik"
YOL = "/org/mpris/MediaPlayer2"
KOK = "org.mpris.MediaPlayer2"
OYNATICI = "org.mpris.MediaPlayer2.Player"
OZELLIK = "org.freedesktop.DBus.Properties"

INTROSPECT = """<!DOCTYPE node PUBLIC "-//freedesktop//DTD D-BUS Object Introspection 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd">
<node>
  <interface name="org.freedesktop.DBus.Introspectable"><method name="Introspect"><arg direction="out" type="s"/></method></interface>
  <interface name="org.freedesktop.DBus.Properties">
    <method name="Get"><arg direction="in" type="s"/><arg direction="in" type="s"/><arg direction="out" type="v"/></method>
    <method name="GetAll"><arg direction="in" type="s"/><arg direction="out" type="a{sv}"/></method>
    <method name="Set"><arg direction="in" type="s"/><arg direction="in" type="s"/><arg direction="in" type="v"/></method>
    <signal name="PropertiesChanged"><arg type="s"/><arg type="a{sv}"/><arg type="as"/></signal>
  </interface>
  <interface name="org.mpris.MediaPlayer2">
    <method name="Raise"/><method name="Quit"/>
    <property name="CanQuit" type="b" access="read"/><property name="CanRaise" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/><property name="Identity" type="s" access="read"/>
    <property name="DesktopEntry" type="s" access="read"/>
    <property name="SupportedUriSchemes" type="as" access="read"/><property name="SupportedMimeTypes" type="as" access="read"/>
  </interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <method name="Next"/><method name="Previous"/><method name="Pause"/><method name="PlayPause"/><method name="Stop"/><method name="Play"/>
    <method name="Seek"><arg direction="in" type="x"/></method>
    <method name="SetPosition"><arg direction="in" type="o"/><arg direction="in" type="x"/></method>
    <method name="OpenUri"><arg direction="in" type="s"/></method>
    <signal name="Seeked"><arg type="x"/></signal>
    <property name="PlaybackStatus" type="s" access="read"/><property name="LoopStatus" type="s" access="readwrite"/>
    <property name="Rate" type="d" access="readwrite"/><property name="Shuffle" type="b" access="readwrite"/>
    <property name="Metadata" type="a{sv}" access="read"/><property name="Volume" type="d" access="readwrite"/>
    <property name="Position" type="x" access="read"/><property name="MinimumRate" type="d" access="read"/>
    <property name="MaximumRate" type="d" access="read"/><property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/><property name="CanPlay" type="b" access="read"/>
    <property name="CanPause" type="b" access="read"/><property name="CanSeek" type="b" access="read"/>
    <property name="CanControl" type="b" access="read"/>
  </interface>
</node>"""

MIME = ["audio/mpeg", "audio/mp4", "audio/x-m4a", "audio/aac", "audio/flac", "audio/x-flac", "audio/ogg", "audio/x-vorbis+ogg",
        "audio/opus", "audio/x-opus+ogg", "audio/wav", "audio/x-wav", "audio/x-aiff", "audio/x-ms-wma", "audio/x-ape", "audio/x-wavpack"]


class Mpris:
    """durum: {oynuyor, duraklatildi, karisik, tekrar(0/1/2), ses, konum(µs), sonrakiVar, oncekiVar, calan:{...}}"""

    def __init__(self, istek):
        self._istek = istek
        self._durum = {"oynuyor": False, "duraklatildi": False, "karisik": False, "tekrar": 0, "ses": 1.0, "konum": 0,
                       "sonrakiVar": False, "oncekiVar": False, "calan": {}}
        self._nesne = None
        self._glib = None
        self.etkin = False
        try:
            import dbus  # noqa: F401
            import dbus.service  # noqa: F401
            from dbus.mainloop.glib import DBusGMainLoop  # noqa: F401
            from gi.repository import GLib  # noqa: F401
        except ImportError:
            return
        hazir = threading.Event()
        threading.Thread(target=self._dongu, args=(hazir,), daemon=True).start()
        hazir.wait(3)

    def _dongu(self, hazir):
        import dbus
        import dbus.service
        from dbus.mainloop.glib import DBusGMainLoop
        from gi.repository import GLib
        try:
            DBusGMainLoop(set_as_default=True)
            bag = dbus.SessionBus()
            ad = dbus.service.BusName(AD, bag, do_not_queue=True)
            self._nesne = _nesne_sinifi()(bag, self, ad)
            self._glib = GLib
            self.etkin = True
        except Exception as e:
            print("muzik: MPRIS kurulamadı:", e)
            hazir.set()
            return
        hazir.set()
        GLib.MainLoop().run()

    # Qt iş parçacığından çağrılır
    def guncelle(self, **degisen):
        if not self.etkin:
            self._durum.update(degisen)
            return
        eski = dict(self._durum)
        self._durum.update(degisen)
        self._glib.idle_add(self._yay, eski)

    def seeked(self, konum_us):
        self._durum["konum"] = int(konum_us)
        if self.etkin:
            self._glib.idle_add(lambda: (self._nesne.Seeked(int(konum_us)), False)[1])

    def _yay(self, eski):
        try:
            yeni = self._oynatici_ozellikleri()
            onceki = self._oynatici_ozellikleri(eski)
            fark = {k: v for k, v in yeni.items() if k != "Position" and onceki.get(k) != v}
            if fark:
                import dbus
                self._nesne.PropertiesChanged(OYNATICI, dbus.Dictionary(fark, signature="sv"), dbus.Array([], signature="s"))
        except Exception as e:
            print("muzik: MPRIS yayını", e)
        return False

    def _metadata(self, d):
        import dbus
        c = d.get("calan") or {}
        if not c.get("id"):
            return dbus.Dictionary({"mpris:trackid": dbus.ObjectPath("/org/mpris/MediaPlayer2/TrackList/NoTrack")}, signature="sv")
        m = {"mpris:trackid": dbus.ObjectPath(f"/org/angoraos/Muzik/Parca/{int(c['id'])}"),
             "mpris:length": dbus.Int64(int((c.get("sure") or 0) * 1e6)),
             "xesam:title": dbus.String(c.get("baslik") or ""),
             "xesam:album": dbus.String(c.get("album") or ""),
             "xesam:artist": dbus.Array([c.get("sanatci") or ""], signature="s"),
             "xesam:albumArtist": dbus.Array([c.get("albumSanatci") or c.get("sanatci") or ""], signature="s"),
             "xesam:url": dbus.String(c.get("url") or "")}
        if c.get("parca"):
            m["xesam:trackNumber"] = dbus.Int32(int(c["parca"]))
        if c.get("tur"):
            m["xesam:genre"] = dbus.Array([c["tur"]], signature="s")
        if c.get("kapakB"):
            m["mpris:artUrl"] = dbus.String(c["kapakB"])
        if c.get("calma") is not None:
            m["xesam:useCount"] = dbus.Int32(int(c.get("calma") or 0))
        return dbus.Dictionary(m, signature="sv")

    def _oynatici_ozellikleri(self, d=None):
        import dbus
        d = d or self._durum
        var = bool((d.get("calan") or {}).get("id"))
        return {
            "PlaybackStatus": dbus.String("Playing" if d["oynuyor"] else ("Paused" if var else "Stopped")),
            "LoopStatus": dbus.String(["None", "Playlist", "Track"][d["tekrar"]]),
            "Rate": dbus.Double(1.0), "MinimumRate": dbus.Double(1.0), "MaximumRate": dbus.Double(1.0),
            "Shuffle": dbus.Boolean(d["karisik"]),
            "Metadata": self._metadata(d),
            "Volume": dbus.Double(d["ses"]),
            "Position": dbus.Int64(int(d["konum"])),
            "CanGoNext": dbus.Boolean(d["sonrakiVar"]), "CanGoPrevious": dbus.Boolean(var),
            "CanPlay": dbus.Boolean(var), "CanPause": dbus.Boolean(var), "CanSeek": dbus.Boolean(var),
            "CanControl": dbus.Boolean(True),
        }

    def _kok_ozellikleri(self):
        import dbus
        return {"CanQuit": dbus.Boolean(True), "CanRaise": dbus.Boolean(True), "HasTrackList": dbus.Boolean(False),
                "Identity": dbus.String("Müzik"), "DesktopEntry": dbus.String("angora-muzik"),
                "SupportedUriSchemes": dbus.Array(["file"], signature="s"),
                "SupportedMimeTypes": dbus.Array(MIME, signature="s")}


def _nesne_sinifi():
    import dbus
    import dbus.service

    class MprisNesnesi(dbus.service.Object):
        def __init__(self, bag, sahip, ad):
            super().__init__(bag, YOL, bus_name=ad)
            self._s = sahip

        def _i(self, ad, deger=None):
            self._s._istek(ad, deger)

        @dbus.service.method("org.freedesktop.DBus.Introspectable", out_signature="s")
        def Introspect(self):
            return INTROSPECT

        @dbus.service.method(KOK)
        def Raise(self):
            self._i("one")

        @dbus.service.method(KOK)
        def Quit(self):
            self._i("cik")

        @dbus.service.method(OYNATICI)
        def Next(self):
            self._i("sonraki")

        @dbus.service.method(OYNATICI)
        def Previous(self):
            self._i("onceki")

        @dbus.service.method(OYNATICI)
        def Pause(self):
            self._i("duraklat")

        @dbus.service.method(OYNATICI)
        def PlayPause(self):
            self._i("oynatDuraklat")

        @dbus.service.method(OYNATICI)
        def Stop(self):
            self._i("durdur")

        @dbus.service.method(OYNATICI)
        def Play(self):
            self._i("oynat")

        @dbus.service.method(OYNATICI, in_signature="x")
        def Seek(self, fark):
            self._i("atla", int(fark) // 1000)

        @dbus.service.method(OYNATICI, in_signature="ox")
        def SetPosition(self, parca, konum):
            c = self._s._durum.get("calan") or {}
            if str(parca).endswith("/" + str(c.get("id"))):
                self._i("konum", int(konum) // 1000)

        @dbus.service.method(OYNATICI, in_signature="s")
        def OpenUri(self, uri):
            self._i("ac", str(uri))

        @dbus.service.signal(OYNATICI, signature="x")
        def Seeked(self, konum):
            pass

        @dbus.service.method(OZELLIK, in_signature="ss", out_signature="v")
        def Get(self, arayuz, ozellik):
            return self.GetAll(arayuz)[ozellik]

        @dbus.service.method(OZELLIK, in_signature="s", out_signature="a{sv}")
        def GetAll(self, arayuz):
            if arayuz == OYNATICI:
                return self._s._oynatici_ozellikleri()
            if arayuz == KOK:
                return self._s._kok_ozellikleri()
            raise dbus.exceptions.DBusException("Bilinmeyen arayüz: " + arayuz, name="org.freedesktop.DBus.Error.UnknownInterface")

        @dbus.service.method(OZELLIK, in_signature="ssv")
        def Set(self, arayuz, ozellik, deger):
            if arayuz != OYNATICI:
                return
            if ozellik == "Volume":
                self._i("ses", max(0.0, min(1.0, float(deger))))
            elif ozellik == "Shuffle":
                self._i("karisik", bool(deger))
            elif ozellik == "LoopStatus":
                self._i("tekrar", {"None": 0, "Playlist": 1, "Track": 2}.get(str(deger), 0))

        @dbus.service.signal(OZELLIK, signature="sa{sv}as")
        def PropertiesChanged(self, arayuz, degisen, gecersiz):
            pass

    return MprisNesnesi
