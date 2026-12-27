"""Okuma alanı: iletiler kendi şemasından (angora-posta:) gelir. JavaScript kapalı, çerez ve disk önbelleği yok; ağ süzgeci
uzak resimleri yalnız kullanıcı izin verdiği iletide geçirir. İletinin diskteki dosyalara erişimi yoktur."""
import threading

from PySide6.QtCore import QBuffer, QByteArray, QIODevice, QObject
from PySide6.QtWebEngineCore import QWebEngineUrlRequestInfo, QWebEngineUrlRequestInterceptor, QWebEngineUrlScheme, QWebEngineUrlSchemeHandler
from PySide6.QtWebEngineQuick import QQuickWebEngineProfile

SEMA = b"angora-posta"


def hazirla():
    """QGuiApplication'dan önce çağrılmalı (calistir.py → ek.json "hazirla")."""
    s = QWebEngineUrlScheme(SEMA)
    s.setSyntax(QWebEngineUrlScheme.Syntax.Host)
    s.setFlags(QWebEngineUrlScheme.Flag.SecureScheme)
    QWebEngineUrlScheme.registerScheme(s)


class _Suzgec(QWebEngineUrlRequestInterceptor):
    def __init__(self, ust):
        super().__init__(ust)
        self.izinli = False

    def interceptRequest(self, b):
        sema = b.requestUrl().scheme()
        resim = b.resourceType() in (QWebEngineUrlRequestInfo.ResourceType.ResourceTypeImage, QWebEngineUrlRequestInfo.ResourceType.ResourceTypeFavicon)
        if sema in ("angora-posta", "data") or (self.izinli and resim and sema in ("http", "https")):
            return
        b.block(True)


class _Sunan(QWebEngineUrlSchemeHandler):
    def __init__(self, ust):
        super().__init__(ust)
        self.belgeler, self.kilit = {}, threading.Lock()

    def koy(self, anahtar, html):
        with self.kilit:
            self.belgeler[anahtar] = html.encode("utf-8", "replace")
            while len(self.belgeler) > 6:
                self.belgeler.pop(next(iter(self.belgeler)))

    def requestStarted(self, istek):
        veri = self.belgeler.get(istek.requestUrl().host())
        if veri is None:
            istek.fail(istek.Error.UrlNotFound)
            return
        t = QBuffer(istek)
        t.setData(QByteArray(veri))
        t.open(QIODevice.OpenModeFlag.ReadOnly)
        istek.reply(b"text/html; charset=utf-8", t)


class Okuma(QObject):
    def __init__(self, ust):
        super().__init__(ust)
        self.profil = QQuickWebEngineProfile(self)
        self.profil.setOffTheRecord(True)
        self.suzgec, self.sunan = _Suzgec(self), _Sunan(self)
        self.profil.setUrlRequestInterceptor(self.suzgec)
        self.profil.installUrlSchemeHandler(QByteArray(SEMA), self.sunan)
        self._no = 0

    def goster(self, html, uzak):
        self._no += 1
        ad = "i%d" % self._no
        self.suzgec.izinli = uzak
        self.sunan.koy(ad, html)
        return "angora-posta://%s/" % ad
