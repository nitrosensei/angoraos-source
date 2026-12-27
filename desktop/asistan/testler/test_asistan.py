"""Kuzgun Asistan birim testleri. Çalıştırma (depo kökünden):  python3 -m unittest discover -s desktop/asistan/testler -v

Gerçek sistemde hiçbir komut çalışmaz: araçlar SahteOrtam ile, model sahte süreçle, ağ yerel bir sahte OpenAI
sunucusuyla denenir. Kuzgun çekirdeği (kuzgun.llm) bulunursa uçtan uca deneme onun akışlı istemcisiyle yapılır
(KUZGUN_KAYNAK ortam değişkeni ya da D:/ai/kuzgun)."""
import asyncio
import datetime as dt
import hashlib
import http.server
import json
import math
import os
import shutil
import struct
import sys
import tempfile
import threading
import time
import unittest

KOK = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, KOK)
sys.path.insert(0, os.path.normpath(os.path.join(KOK, "..")))          # desktop/ → angora paketi
# KUZGUN_KAYNAK=yok: Kuzgun çekirdeği olmadan (yerleşik urllib istemcisiyle) sına
for _k in ((os.environ.get("KUZGUN_KAYNAK"),) if os.environ.get("KUZGUN_KAYNAK") else ("D:/ai/kuzgun", "/opt/kuzgun")):
    if _k and os.path.isdir(os.path.join(_k, "kuzgun")):
        sys.path.insert(0, _k)
        break

from angora_asistan import niyet, araclar, model, kaynak, ses, cekirdek  # noqa: E402
from angora_asistan.araclar import Yurutucu, Ortam  # noqa: E402

SIMDI = dt.datetime(2026, 12, 13, 14, 0)


class SahteOrtam(Ortam):
    def __init__(self, ev=None, ayar=None):
        self.komutlar, self.baslatilan = [], []
        self._ev = ev or tempfile.mkdtemp()
        self._ayar = ayar if ayar is not None else {"koyu": True}
        self.yanitlar = {}

    def komut(self, argv, zaman=10, girdi=None):
        self.komutlar.append(list(argv))
        for onek, y in self.yanitlar.items():
            if " ".join(argv).startswith(onek):
                return y
        return 0, ""

    def baslat(self, argv):
        self.baslatilan.append(list(argv))
        return True

    def var(self, program):
        return program in ("gio", "systemd-run")

    def uygulamalar(self):
        return [{"id": "firefox-esr", "ad": "Firefox", "simge": "firefox-esr", "yol": "/usr/share/applications/firefox-esr.desktop", "anahtar": "web;tarayıcı;"},
                {"id": "angora-hesap", "ad": "Hesap Makinesi", "simge": "angora-hesap", "yol": "/x/angora-hesap.desktop", "anahtar": ""},
                {"id": "angora-dosyalar", "ad": "Dosyalar", "simge": "angora-dosyalar", "yol": "/x/angora-dosyalar.desktop", "anahtar": ""}]

    def ayar_oku(self):
        return dict(self._ayar)

    def ayar_yaz(self, a):
        self._ayar = dict(a)

    def ev(self):
        return self._ev

    def simdi(self):
        return SIMDI


# ── Niyet ───────────────────────────────────────────────────────
class NiyetTesti(unittest.TestCase):
    def esle(self, metin, arac, **arg):
        n = niyet.coz(metin, SIMDI)
        self.assertIsNotNone(n, metin)
        self.assertEqual(n.arac, arac, metin)
        for k, v in arg.items():
            self.assertEqual(n.arg.get(k), v, f"{metin}: {k}")
        return n

    def test_ayarlar(self):
        self.esle("Wi-Fi'yı kapat", "ayar_degistir", ayar="wifi", deger="kapat")
        self.esle("wifi aç", "ayar_degistir", ayar="wifi", deger="ac")
        self.esle("Bluetooth'u açar mısın?", "ayar_degistir", ayar="bluetooth", deger="ac")
        self.esle("karanlık modu aç", "ayar_degistir", ayar="karanlik_kip", deger="ac")
        self.esle("karanlık kipe geç", "ayar_degistir", ayar="karanlik_kip", deger="ac")
        self.esle("aydınlık temaya geç", "ayar_degistir", ayar="karanlik_kip", deger="kapat")
        self.esle("Rahatsız etmeyi aç", "ayar_degistir", ayar="rahatsiz_etme", deger="ac")
        self.esle("sesi yüzde 40 yap", "ayar_degistir", ayar="ses", deger=40)
        self.esle("sesi kırk yap", "ayar_degistir", ayar="ses", deger=40)
        self.esle("sesi biraz kıs", "ayar_degistir", ayar="ses", deger="azalt")
        self.esle("sessize al", "ayar_degistir", ayar="ses", deger="kapat")
        self.esle("parlaklığı arttır", "ayar_degistir", ayar="parlaklik", deger="arttir")
        self.esle("Parlaklığı %70 yap", "ayar_degistir", ayar="parlaklik", deger=70)

    def test_zamanlayici_hatirlatici(self):
        self.esle("5 dakikalık zamanlayıcı kur", "zamanlayici_kur", sure_sn=300)
        self.esle("bir buçuk saatlik zamanlayıcı", "zamanlayici_kur", sure_sn=5400)
        self.esle("yarım saat sonra haber ver", "zamanlayici_kur", sure_sn=1800)
        self.esle("çay için 3 dakika zamanlayıcı", "zamanlayici_kur", sure_sn=180, etiket="çay")
        self.esle("yarın saat 9'da toplantıyı hatırlat", "hatirlatici_kur", zaman="2026-12-14T09:00")
        n = self.esle("20 dakika sonra fırını kapatmayı hatırlat", "hatirlatici_kur", zaman="2026-12-13T14:20")
        self.assertIn("fırın", n.arg["metin"])
        self.esle("akşam 8'de ilacımı hatırlat", "hatirlatici_kur", zaman="2026-12-13T20:00")

    def test_uygulama_dosya_bilgi(self):
        self.esle("Firefox'u aç", "uygulama_ac", ad="firefox")
        self.esle("hesap makinesini aç", "uygulama_ac", ad="hesap makinesi")
        self.esle("fatura dosyasını bul", "dosya_ara", sorgu="fatura")
        self.esle("pil ne durumda", "sistem_bilgisi", konu="pil")
        self.esle("diskte ne kadar yer kaldı", "sistem_bilgisi", konu="disk")
        self.esle("güncelleme var mı", "sistem_bilgisi", konu="guncelleme")
        self.esle("saat kaç", "tarih_saat")
        self.esle("ekran görüntüsü al", "ekran_goruntusu", kip="tam")
        self.esle("bölge seçerek ekran görüntüsü al", "ekran_goruntusu", kip="bolge")
        n = self.esle("panodaki metni özetle", "pano_oku", islem="ozetle")
        self.assertTrue(n.model_gerekir)
        self.esle("panoyu ingilizceye çevir", "pano_oku", islem="cevir", dil="ingilizce")

    def test_onay_gerektirenler(self):
        self.esle("bilgisayarı kapat", "guc", islem="kapat")
        self.esle("yeniden başlat", "guc", islem="yeniden_baslat")
        self.esle("vlc'yi kur", "paket_kur", paket="vlc")
        self.esle("rapor.pdf dosyasını sil", "dosya_sil", yol="rapor.pdf")

    def test_anlasilmayan(self):
        for m in ("bana bir fıkra anlat", "Ankara'nın nüfusu kaç", "", "merhaba"):
            self.assertIsNone(niyet.coz(m, SIMDI), m)


# ── Araçlar ve onay kapısı ──────────────────────────────────────
class AracTesti(unittest.TestCase):
    def test_ayar_komutlari(self):
        o = SahteOrtam()
        y = Yurutucu(o)
        r = y.calistir("ayar_degistir", {"ayar": "ses", "deger": 40})
        self.assertIn(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "40%"], o.komutlar)
        self.assertEqual(r.kart["tur"], "kaydirici")
        y.calistir("ayar_degistir", {"ayar": "wifi", "deger": "kapat"})
        self.assertIn(["nmcli", "radio", "wifi", "off"], o.komutlar)
        r = y.calistir("ayar_degistir", {"ayar": "karanlik_kip", "deger": "kapat"})
        self.assertIs(o._ayar["koyu"], False)
        self.assertEqual(r.kart, {"tur": "anahtar", "baslik": "Karanlık Kip", "acik": False, "simge": "ay", "ayar": "karanlik_kip"})
        o.yanitlar["wpctl get-volume"] = (0, "Volume: 0.50")
        y.calistir("ayar_degistir", {"ayar": "ses", "deger": "arttir"})
        self.assertIn(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "65%"], o.komutlar)

    def test_uygulama_ac(self):
        o = SahteOrtam()
        r = Yurutucu(o).calistir("uygulama_ac", {"ad": "firefox"})
        self.assertEqual(o.baslatilan, [["gio", "launch", "/usr/share/applications/firefox-esr.desktop"]])
        self.assertEqual(r.kart["tur"], "uygulama")
        r = Yurutucu(o).calistir("uygulama_ac", {"ad": "yokboyle"})
        self.assertTrue(r.hata)

    def test_zamanlayici(self):
        o = SahteOrtam()
        r = Yurutucu(o).calistir("zamanlayici_kur", {"sure_sn": 300, "etiket": "çay"})
        argv = o.komutlar[-1]
        self.assertEqual(argv[:2], ["systemd-run", "--user"])
        self.assertIn("--on-active=300s", argv)
        self.assertEqual(r.kart["tur"], "zamanlayici")
        self.assertTrue(Yurutucu(o).calistir("zamanlayici_kur", {"sure_sn": 0}).hata)

    def test_onaysiz_calismaz(self):
        o = SahteOrtam()
        y = Yurutucu(o)
        r = y.calistir("guc", {"islem": "kapat"})
        self.assertEqual(r.kart["tur"], "onay")
        self.assertEqual(o.baslatilan, [], "onay verilmeden kapatma başlatıldı")
        self.assertEqual(o.komutlar, [])
        # yanlış jeton, reddetme, iki kez kullanma, süresi geçmiş jeton
        self.assertTrue(y.onayla("uydurma").hata)
        self.assertEqual(o.baslatilan, [])
        r2 = y.calistir("paket_kur", {"paket": "vlc"})
        y.reddet(r2.kart["jeton"])
        self.assertTrue(y.onayla(r2.kart["jeton"]).hata)
        self.assertEqual(o.komutlar, [])
        y.onayla(r.kart["jeton"])
        self.assertEqual(o.baslatilan, [["systemctl", "poweroff"]])
        self.assertTrue(y.onayla(r.kart["jeton"]).hata, "jeton ikinci kez kullanıldı")
        r3 = y.calistir("guc", {"islem": "yeniden_baslat"})
        y._bekleyen[r3.kart["jeton"]] = y._bekleyen[r3.kart["jeton"]][:2] + (time.monotonic() - 999,)
        self.assertTrue(y.onayla(r3.kart["jeton"]).hata)
        self.assertEqual(o.baslatilan, [["systemctl", "poweroff"]])
        # uyku geri alınabilir: onay istemez
        y.calistir("guc", {"islem": "uyku"})
        self.assertEqual(o.baslatilan[-1], ["systemctl", "suspend"])

    def test_paket_adi_dogrulanir(self):
        o = SahteOrtam()
        y = Yurutucu(o)
        r = y.calistir("paket_kur", {"paket": "vlc; rm -rf ~"})
        y.onayla(r.kart["jeton"])
        self.assertEqual(o.komutlar, [], "geçersiz paket adıyla komut çalıştı")
        r = y.calistir("paket_kur", {"paket": "vlc"})
        y.onayla(r.kart["jeton"])
        self.assertEqual(o.komutlar[-1], ["pkexec", "/usr/bin/apt-get", "install", "-y", "--", "vlc"])

    def test_dosya_sil(self):
        ev = tempfile.mkdtemp()
        hedef = os.path.join(ev, "Belgeler")
        os.makedirs(hedef)
        open(os.path.join(hedef, "rapor.pdf"), "w").close()
        o = SahteOrtam(ev=ev)
        y = Yurutucu(o)
        r = y.calistir("dosya_sil", {"yol": "rapor.pdf"})
        self.assertEqual(r.kart["tur"], "onay")
        self.assertIn("rapor.pdf", r.kart["soru"])
        self.assertEqual(o.komutlar, [])
        y.onayla(r.kart["jeton"])
        self.assertEqual(o.komutlar[-1], ["gio", "trash", "--", os.path.join(hedef, "rapor.pdf")])
        # ev dışı yol: onaylansa da silinmez
        dis = tempfile.NamedTemporaryFile(delete=False)
        dis.close()
        r = y.calistir("dosya_sil", {"yol": dis.name})
        n = len(o.komutlar)
        self.assertTrue(y.onayla(r.kart["jeton"]).hata)
        self.assertEqual(len(o.komutlar), n)
        os.unlink(dis.name)
        shutil.rmtree(ev)


# ── Beyin: model araç çağırınca da onay kapısı geçerli ──────────
def sahte_sohbet(senaryo):
    """senaryo: her çağrıda dönecek (icerik, cagrilar) listesi."""
    sira = list(senaryo)
    cagrilar = []

    async def sohbet(ayar, msgs, tools, metin_cb):
        cagrilar.append(list(msgs))
        icerik, cg = sira.pop(0)
        if icerik:
            metin_cb(icerik)
        return cekirdek._BasitYanit(icerik, cg)
    sohbet.cagrilar = cagrilar
    return sohbet


class BeyinTesti(unittest.TestCase):
    def beyin(self, o, sohbet, arka_uc="ag"):
        return cekirdek.Beyin(Yurutucu(o), None, ayar_oku=lambda: {"arka_uc": arka_uc, "ag_adres": "http://127.0.0.1:1",
                                                                   "ag_model": ""}, sohbet=sohbet, simdi=lambda: SIMDI)

    def test_yerel_eslem_modeli_uyandirmaz(self):
        o = SahteOrtam()
        s = sahte_sohbet([])
        r = asyncio.run(self.beyin(o, s).isle("wifi'yi kapat"))
        self.assertEqual(r["kaynak"], "yerel_eslem")
        self.assertEqual(s.cagrilar, [])

    def test_kapali_veri_gondermez(self):
        o = SahteOrtam()
        s = sahte_sohbet([])
        r = asyncio.run(self.beyin(o, s, "").isle("bana bir şiir yaz"))
        self.assertEqual(r["kaynak"], "kapali")
        self.assertEqual(s.cagrilar, [])

    def test_model_kapatma_ister_onaysiz_calismaz(self):
        o = SahteOrtam()
        s = sahte_sohbet([("", [{"id": "1", "name": "guc", "arguments": '{"islem": "kapat"}'}]), ("Tamam.", [])])
        r = asyncio.run(self.beyin(o, s).isle("artık yatıyorum, her şeyi kapatıp gidelim"))
        self.assertEqual(o.baslatilan, [])
        self.assertEqual(r["kartlar"][0]["tur"], "onay")
        self.assertEqual(len(s.cagrilar), 1, "onay beklerken model döngüsü sürmemeli")

    def test_model_arac_dongusu(self):
        o = SahteOrtam()
        s = sahte_sohbet([("", [{"id": "1", "name": "zamanlayici_kur", "arguments": '{"sure_sn": 600}'}]),
                          ("10 dakika sonra haber veririm.", [])])
        r = asyncio.run(self.beyin(o, s).isle("makarnayı ocağa koydum, on dakikaya beni uyar olur mu"))
        self.assertEqual(r["metin"], "10 dakika sonra haber veririm.")
        self.assertTrue(any("--on-active=600s" in a for a in o.komutlar))
        self.assertIn("[Şu an: 2026-12-13 14:00", s.cagrilar[0][-1]["content"])


# ── Uçtan uca: sahte OpenAI sunucusu + Kuzgun çekirdeği (akışlı) ──
class _SahteOpenAI(http.server.BaseHTTPRequestHandler):
    istekler = []

    def log_message(self, *a):
        pass

    def do_POST(self):
        govde = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        _SahteOpenAI.istekler.append(govde)
        araç_sonucu_var = any(m.get("role") == "tool" for m in govde["messages"])
        self.send_response(200)
        akis = govde.get("stream")
        self.send_header("Content-Type", "text/event-stream" if akis else "application/json")
        self.end_headers()
        if not araç_sonucu_var:
            delta = {"tool_calls": [{"index": 0, "id": "c1", "function": {"name": "ayar_degistir",
                                                                          "arguments": '{"ayar": "karanlik_kip", "deger": "ac"}'}}]}
            parcalar = [{"choices": [{"delta": delta}]}, {"choices": [{"delta": {}, "finish_reason": "tool_calls"}]}]
            mesaj = {"content": None, "tool_calls": [{"id": "c1", "function": delta["tool_calls"][0]["function"]}]}
        else:
            parcalar = [{"choices": [{"delta": {"content": "Karanlık "}}]}, {"choices": [{"delta": {"content": "kip açıldı."}}]},
                        {"choices": [{"delta": {}, "finish_reason": "stop"}]}]
            mesaj = {"content": "Karanlık kip açıldı."}
        if akis:
            for p in parcalar:
                self.wfile.write(f"data: {json.dumps(p)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
        else:
            self.wfile.write(json.dumps({"choices": [{"message": mesaj, "finish_reason": "stop"}]}).encode())


class UctanUcaTesti(unittest.TestCase):
    def test_sahte_sunucu(self):
        sunucu = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _SahteOpenAI)
        threading.Thread(target=sunucu.serve_forever, daemon=True).start()
        o = SahteOrtam()
        b = cekirdek.Beyin(Yurutucu(o), None, simdi=lambda: SIMDI,
                           ayar_oku=lambda: {"arka_uc": "ag", "ag_adres": f"http://127.0.0.1:{sunucu.server_port}/v1", "ag_model": ""})
        parcalar = []
        r = asyncio.run(b.isle("gözüm yoruldu, ekranı koyulaştırır mısın", lambda t, v: parcalar.append((t, v))))
        asyncio.run(b.kapat())
        sunucu.shutdown()
        sunucu.server_close()
        self.assertEqual(r["metin"], "Karanlık kip açıldı.")
        self.assertIs(o._ayar["koyu"], True)
        self.assertTrue(any(t == "kart" for t, _ in parcalar))
        if cekirdek.KUZGUN:
            self.assertTrue(_SahteOpenAI.istekler[0]["stream"], "Kuzgun çekirdeği akışlı istemeliydi")
            self.assertTrue(any(t == "parca" for t, _ in parcalar))
        print(f"\n  [uçtan uca] Kuzgun çekirdeği: {'evet (kuzgun.llm, akışlı)' if cekirdek.KUZGUN else 'hayır (urllib yedeği)'}")


# ── Model: boşta kalınca bellekten atılır ───────────────────────
class SahteSurec:
    def __init__(self):
        self.kod = None
        self.pid = os.getpid()

    def poll(self):
        return self.kod

    def terminate(self):
        self.kod = 0

    def wait(self, t=None):
        return self.kod

    def kill(self):
        self.kod = -9


class ModelTesti(unittest.TestCase):
    def yeni(self, bosta=300, denetim=10):
        surecler = []

        def baslatici(argv):
            surecler.append(SahteSurec())
            surecler[-1].argv = argv
            return surecler[-1]
        m = model.YerelModel(bosta_sn=bosta, baslatici=baslatici, saglik=lambda a: True, yol="/m.gguf",
                             sunucu="/llama-server", denetim_sn=denetim)
        return m, surecler

    def test_ilk_istekte_yuklenir(self):
        m, s = self.yeni()
        self.assertFalse(m.yuklu())
        adres = m.baslat()
        self.assertTrue(adres.startswith("http://127.0.0.1:"))
        self.assertTrue(m.yuklu())
        argv = s[0].argv
        self.assertIn("--host", argv)
        self.assertEqual(argv[argv.index("--host") + 1], "127.0.0.1")
        self.assertIn("--reasoning-budget", argv)
        self.assertEqual(m.baslat(), adres)
        self.assertEqual(len(s), 1, "yüklü model yeniden başlatıldı")
        m.durdur()

    def test_bosta_bosaltilir(self):
        m, s = self.yeni(bosta=300)
        m.baslat()
        t0 = m._son
        self.assertFalse(m.bosalt_gerekirse(t0 + 299))
        with m:                                       # istek sürerken süre dolsa da atılmaz
            self.assertFalse(m.bosalt_gerekirse(t0 + 10_000))
        self.assertTrue(m.bosalt_gerekirse(m._son + 300))
        self.assertFalse(m.yuklu())
        self.assertEqual(s[0].kod, 0, "llama-server sonlandırılmadı")

    def test_izci_kendiliginden_bosaltir(self):
        m, s = self.yeni(bosta=0.3, denetim=0.05)
        m.baslat()
        time.sleep(0.8)
        self.assertFalse(m.yuklu())
        m.baslat()
        self.assertEqual(len(s), 2, "boşaltılan model ikinci istekte yeniden yüklenmedi")
        m.durdur()


class IndirmeTesti(unittest.TestCase):
    def setUp(self):
        self.veri = os.urandom(300_000)
        veri = self.veri

        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_GET(self):
                bas = 0
                if self.headers.get("Range"):
                    bas = int(self.headers["Range"].split("=")[1].rstrip("-"))
                    self.send_response(206)
                else:
                    self.send_response(200)
                self.send_header("Content-Length", str(len(veri) - bas))
                self.end_headers()
                self.wfile.write(veri[bas:])
        self.s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=self.s.serve_forever, daemon=True).start()
        self.dizin = tempfile.mkdtemp()
        self.m = {"dosya": "m.gguf", "boyut": len(veri), "sha256": hashlib.sha256(veri).hexdigest(),
                  "adres": f"http://127.0.0.1:{self.s.server_port}/m.gguf"}

    def tearDown(self):
        self.s.shutdown()
        self.s.server_close()
        shutil.rmtree(self.dizin)

    def test_dogrulanir(self):
        hedef = os.path.join(self.dizin, "m.gguf")
        self.assertEqual(model.indir(model=self.m, hedef=hedef, parca=65536), hedef)
        with open(hedef, "rb") as f:
            self.assertEqual(f.read(), self.veri)

    def test_bozuk_reddedilir(self):
        hedef = os.path.join(self.dizin, "m.gguf")
        with self.assertRaises(model.IndirmeHatasi):
            model.indir(model=dict(self.m, sha256="0" * 64), hedef=hedef)
        self.assertFalse(os.path.exists(hedef))
        self.assertFalse(os.path.exists(hedef + ".part"))

    def test_kaldigi_yerden(self):
        hedef = os.path.join(self.dizin, "m.gguf")
        with open(hedef + ".part", "wb") as f:
            f.write(self.veri[:100_000])
        model.indir(model=self.m, hedef=hedef)
        with open(hedef, "rb") as f:
            self.assertEqual(hashlib.sha256(f.read()).hexdigest(), self.m["sha256"])


# ── Kaynak sınırları (systemd dilimi) ───────────────────────────
class DilimTesti(unittest.TestCase):
    GIB = 1024 ** 3

    def test_degerler(self):
        a = kaynak.dilim_ayarlari(8, 16 * self.GIB)
        self.assertEqual(a["CPUQuota"], "400%")
        self.assertEqual(int(a["MemoryHigh"]), 5 * self.GIB)
        self.assertEqual(int(a["MemoryMax"]), 7 * self.GIB)
        self.assertEqual(a["CPUWeight"], "20")
        a = kaynak.dilim_ayarlari(2, 4 * self.GIB)
        self.assertEqual(a["CPUQuota"], "100%")
        self.assertLess(int(a["MemoryHigh"]), int(a["MemoryMax"]))
        self.assertLessEqual(int(a["MemoryMax"]), 4 * self.GIB)

    def test_systemctl_cagrisi(self):
        argv = []
        self.assertTrue(kaynak.dilimi_ayarla(lambda a: argv.extend(a) or 0))
        self.assertEqual(argv[:5], ["systemctl", "--user", "set-property", "--runtime", "angora-asistan.slice"])
        self.assertTrue(any(x.startswith("CPUQuota=") for x in argv))
        self.assertTrue(any(x.startswith("MemoryHigh=") for x in argv))

    def test_birim_dosyalari(self):
        with open(os.path.join(KOK, "systemd", "angora-asistan.service"), encoding="utf-8") as f:
            birim = f.read()
        with open(os.path.join(KOK, "systemd", "angora-asistan.slice"), encoding="utf-8") as f:
            dilim = f.read()
        for s in ("Slice=angora-asistan.slice", "Nice=10", "IOSchedulingClass=idle", "BusName=org.angoraos.Asistan"):
            self.assertIn(s, birim)
        for s in ("CPUQuota=", "MemoryHigh=", "MemoryMax=", "CPUWeight="):
            self.assertIn(s, dilim)


# ── Ses ─────────────────────────────────────────────────────────
class SesTesti(unittest.TestCase):
    def test_lisans(self):
        d = tempfile.mkdtemp()
        for ad in ("tr_TR-dfki-medium", "tr_TR-ozgur-medium"):
            open(os.path.join(d, ad + ".onnx"), "w").close()
        self.assertIsNone(ses.uygun_piper_sesi(d), "CC BY-NC-SA ses kullanılmamalı")
        with open(os.path.join(d, "tr_TR-ozgur-medium.lisans"), "w") as f:
            f.write("CC0-1.0\n")
        self.assertEqual(ses.uygun_piper_sesi(d), "tr_TR-ozgur-medium")
        shutil.rmtree(d)

    def test_ses_kapisi(self):
        k = ses.SesKapisi()
        olaylar = [k.besle(0.002, 0.05) for _ in range(20)] + [k.besle(0.2, 0.05) for _ in range(20)] + \
                  [k.besle(0.002, 0.05) for _ in range(30)]
        self.assertEqual([o for o in olaylar if o], ["basladi", "bitti"])

    def test_rms(self):
        sessiz = struct.pack("<800h", *([0] * 800))
        sinus = struct.pack("<800h", *[int(16000 * math.sin(i / 5)) for i in range(800)])
        self.assertEqual(ses.rms(sessiz), 0.0)
        self.assertGreater(ses.rms(sinus), 0.3)


if __name__ == "__main__":
    unittest.main(verbosity=2)


class KuzgunHesabiTesti(unittest.TestCase):
    """Kuzgun hesabı arka ucu: adres ve anahtar Kuzgun CLI'nin dosyasından okunur, Angora ayarına yazılmaz."""

    def setUp(self):
        from angora_asistan import ayar
        self.ayar = ayar
        self.ev = tempfile.mkdtemp()
        self._eski = os.environ.get("KUZGUN_EV")
        os.environ["KUZGUN_EV"] = self.ev

    def tearDown(self):
        if self._eski is None:
            os.environ.pop("KUZGUN_EV", None)
        else:
            os.environ["KUZGUN_EV"] = self._eski
        shutil.rmtree(self.ev, ignore_errors=True)

    def _yaz(self, d):
        with open(os.path.join(self.ev, "ayarlar.json"), "w", encoding="utf-8") as f:
            json.dump(d, f)

    def test_giris_yoksa_yok(self):
        self.assertIsNone(self.ayar.kuzgun_hesabi())
        self._yaz({"api": "http://127.0.0.1:8080"})            # yerel sunucu, anahtar yok: hesap değil
        self.assertIsNone(self.ayar.kuzgun_hesabi())
        with open(os.path.join(self.ev, "ayarlar.json"), "w", encoding="utf-8") as f:
            f.write("{bozuk")
        self.assertIsNone(self.ayar.kuzgun_hesabi())

    def test_giris_okunur(self):
        self._yaz({"api": "https://kuzgun.nitrobyte.com.tr/", "api_anahtari": "kzg_deneme"})
        self.assertEqual(self.ayar.kuzgun_hesabi(), {"api": "https://kuzgun.nitrobyte.com.tr", "anahtar": "kzg_deneme"})
        self.assertEqual(self.ayar.etkin_arka_uc({"arka_uc": "kuzgun"}), "kuzgun")

    def test_beyin_hesapsiz_uyarir_hesapla_gonderir(self):
        o = SahteOrtam()
        s = sahte_sohbet([("Merhaba!", [])])
        b = cekirdek.Beyin(Yurutucu(o), None, ayar_oku=lambda: {"arka_uc": "kuzgun"}, sohbet=s, simdi=lambda: SIMDI)
        r = asyncio.run(b.isle("bana bir şiir yaz"))
        self.assertIn("giriş yapılmamış", r["metin"])
        self.assertEqual(s.cagrilar, [])
        self._yaz({"api": "https://kuzgun.nitrobyte.com.tr", "api_anahtari": "kzg_deneme"})
        r = asyncio.run(b.isle("bana bir şiir yaz"))
        self.assertEqual(r["metin"], "Merhaba!")
        self.assertEqual(len(s.cagrilar), 1)
