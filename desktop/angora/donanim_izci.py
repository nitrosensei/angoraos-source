"""Donanım takılıp çıkarılınca arayüzün hemen güncellenmesi için ortak izleyici (her süreçte tek örnek: izci()).

Yoklama beklemeden haber verir; işlemciye yük bindirmez (yalnız olay gelince çalışır):
  • /dev, /dev/input, /dev/snd, /dev/bus/usb/*  (inotify): USB aygıtı, fare, dokunmatik yüzey, ses kartı, kamera
  • NetworkManager (sistem D-Bus): kablosuz / kablolu kart eklendi-çıkarıldı, kablo takıldı, bağlantı değişti
  • BlueZ: Bluetooth bağdaştırıcısı eklendi-çıkarıldı (yakındaki cihaz keşifleri yok sayılır)
  • UPower: pil, şarj kablosu, kablosuz fare/kulaklık pili
Sinyaller kısa bir gecikmeyle birleştirilir: degisti (her değişim), usbDegisti (yalnız USB: parmak izi okuyucu)."""
import glob
import os

from PySide6.QtCore import QObject, Signal, Slot, QFileSystemWatcher, QTimer
from PySide6.QtDBus import QDBusConnection, QDBusMessage

_tek = None


def izci():
    global _tek
    if _tek is None:
        _tek = DonanimIzci()
    return _tek


class DonanimIzci(QObject):
    degisti = Signal()
    usbDegisti = Signal()

    def __init__(self):
        super().__init__()
        self._zaman = QTimer(self)
        self._zaman.setSingleShot(True)
        self._zaman.setInterval(400)
        self._zaman.timeout.connect(self.degisti)
        self._usb_zaman = QTimer(self)
        self._usb_zaman.setSingleShot(True)
        self._usb_zaman.setInterval(1500)       # okuyucunun sürücüsü yüklenip fprintd'ye görünene kadar
        self._usb_zaman.timeout.connect(self.usbDegisti)
        self._izci = QFileSystemWatcher(self)
        self._izci.directoryChanged.connect(self._dizin)
        self._dizinleri_ekle()
        sb = QDBusConnection.systemBus()
        if not sb.isConnected():
            return
        ag = ("org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager", "org.freedesktop.NetworkManager")
        for servis, yol, arayuz, ad in (
                ag + ("DeviceAdded",), ag + ("DeviceRemoved",), ag + ("StateChanged",),
                (ag[0], ag[1], "org.freedesktop.DBus.Properties", "PropertiesChanged"),
                ("org.bluez", "/", "org.freedesktop.DBus.ObjectManager", "InterfacesAdded"),
                ("org.bluez", "/", "org.freedesktop.DBus.ObjectManager", "InterfacesRemoved"),
                ("org.freedesktop.UPower", "/org/freedesktop/UPower", "org.freedesktop.UPower", "DeviceAdded"),
                ("org.freedesktop.UPower", "/org/freedesktop/UPower", "org.freedesktop.UPower", "DeviceRemoved"),
                ("org.freedesktop.UPower", "/org/freedesktop/UPower/devices/DisplayDevice",
                 "org.freedesktop.DBus.Properties", "PropertiesChanged")):
            sb.connect(servis, yol, arayuz, ad, self, "1dbusOlay(QDBusMessage)")    # "1" = SLOT() öneki

    def _dizinleri_ekle(self):
        var = set(self._izci.directories())
        yeni = [d for d in ["/dev", "/dev/input", "/dev/snd"] + glob.glob("/dev/bus/usb/*")
                if d not in var and os.path.isdir(d)]
        if yeni:
            self._izci.addPaths(yeni)

    def _dizin(self, yol):
        if yol == "/dev" or yol.startswith("/dev/bus/usb"):
            self._dizinleri_ekle()          # ilk ses kartı / yeni USB veri yolu sonradan gelebilir
        if yol.startswith("/dev/bus/usb"):
            self._usb_zaman.start()
        self._zaman.start()

    @Slot(QDBusMessage)
    def dbusOlay(self, m):
        if m.member() in ("InterfacesAdded", "InterfacesRemoved"):
            # Yalnız bağdaştırıcı (/org/bluez/hci0); taramada bulunan cihazlar (/org/bluez/hci0/dev_…) değil
            a = m.arguments()
            yol = a[0] if a else ""
            yol = yol.path() if hasattr(yol, "path") else str(yol)
            if "/dev_" in yol:
                return
        self._zaman.start()
