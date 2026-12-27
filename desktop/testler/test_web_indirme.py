"""WhatsApp ve web uygulamalarında indirme: dosya gerçekten İndirilenler'e iner (yerel sunucu, internet gerekmez)."""
import os
import re
import subprocess
import sys
import tempfile
import unittest

KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

BETIK = r'''
import http.server, os, sys, threading
sys.path.insert(0, sys.argv[1])
from PySide6.QtWebEngineQuick import QtWebEngineQuick
from PySide6.QtCore import Property, QObject, QTimer
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine
from angora import web_temel
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        s.send_response(200); s.send_header("Content-Type", "application/octet-stream")
        s.send_header("Content-Disposition", 'attachment; filename="belge.pdf"'); s.end_headers(); s.wfile.write(b"x" * 5000)
    def log_message(s, *a): pass
srv = http.server.HTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
QtWebEngineQuick.initialize(); app = QGuiApplication(sys.argv[:1])
hedef = sys.argv[2]
class Arka(web_temel.WebArkaTemel):
    indirmeKlasoru = Property(str, lambda s: hedef, constant=True)
    def _bildir(self, baslik, *a, **k): print("BILDIRIM", baslik, flush=True); QTimer.singleShot(200, app.quit)
a = Arka("deneme", "Deneme", sys.argv[3], "x", "/org/angoraos/Deneme", "deneme")
m = QQmlApplicationEngine(); m.rootContext().setContextProperty("Arka", a)
m.loadData(("""import QtQuick; import QtQuick.Window; import QtWebEngine
Window { visible: true; WebEngineView { anchors.fill: parent; profile: Arka.profil; url: "http://127.0.0.1:%d/" }
%s }""" % (srv.server_port, sys.argv[4])).encode())
QTimer.singleShot(25000, app.quit); app.exec(); os._exit(0)
'''


def baglanti(uyg):
    """Uygulamanın kendi QML satırı: denenen, gerçekten gönderilen koddur."""
    with open(os.path.join(KOK, "uygulamalar", uyg, "Ana.qml"), encoding="utf-8") as f:
        s = f.read()
    m = re.search(r"Connections \{ target: (\w+)\.profil; function onDownloadRequested.*", s)
    return m and m.group(0).replace(m.group(1) + ".", "Arka.")


class IndirmeTesti(unittest.TestCase):
    def test_iki_uygulama_da_bagli(self):
        for u in ("whatsapp", "webuyg"):
            self.assertTrue(baglanti(u), u)

    def test_dosya_iner(self):
        try:
            import PySide6.QtWebEngineQuick  # noqa: F401
        except ImportError:
            self.skipTest("Qt WebEngine kurulu değil")
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as t:
            hedef = os.path.join(t, "indirilenler")
            r = subprocess.run([sys.executable, "-c", BETIK, KOK, hedef, os.path.join(t, "veri"), baglanti("whatsapp")],
                               capture_output=True, text=True, timeout=60,
                               env={**os.environ, "QT_QPA_PLATFORM": "offscreen",
                                    "QTWEBENGINE_CHROMIUM_FLAGS": "--no-sandbox --disable-gpu"})
            self.assertEqual(os.listdir(hedef) if os.path.isdir(hedef) else [], ["belge.pdf"], r.stdout + r.stderr[-1500:])
            self.assertIn("BILDIRIM İndirme tamamlandı", r.stdout)


if __name__ == "__main__":
    unittest.main()
