"""Uyandırma, sesli sohbet döngüsü, mikrofon düzeyi, dikte açıklamaları ve internet araçları. Mikrofon, hoparlör, model
ve internet kullanılmaz: python3 -m unittest discover -s desktop/asistan/testler"""
import array
import asyncio
import json
import os
import socket
import sys
import tempfile
import time
import unittest
import wave
from unittest import mock

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_asistan import SahteOrtam, SIMDI, sahte_sohbet  # noqa: E402
from angora_asistan import ag, araclar, cekirdek, niyet, ses, uyandirma, vosk_kitaplik  # noqa: E402
from angora_asistan.araclar import Yurutucu  # noqa: E402

try:
    from angora import dikte
except ImportError:
    dikte = None
try:
    from PySide6.QtCore import QCoreApplication
    from PySide6.QtGui import QGuiApplication
    from angora_asistan import hizmet
except ImportError:
    hizmet = None


def pcm(sn, genlik=0):
    return array.array("h", [genlik if i // 20 % 2 else -genlik for i in range(int(sn * 16000))]).tobytes()


# ── Uyandırma ───────────────────────────────────────────────────
class SahteTanici:
    def __init__(self, sozler):
        self.sozler = sozler

    def besle(self, _):
        return False

    def son(self):
        return {"result": self.sozler}


class SahteDogrulayici:
    def __init__(self, metin):
        self.metin, self.n = metin, 0

    def sor(self, _):
        self.n += 1
        return self.metin


class UyandirmaTesti(unittest.TestCase):
    def _calistir(self, sozler, dogrulayici, konusma=1.0):
        t = []
        a = uyandirma.Ayikla(lambda: SahteTanici(sozler), t.append, dogrulayici)
        ses_ = pcm(1) + pcm(konusma, 6000) + pcm(1.2)
        for i in range(0, len(ses_), 1600):
            a.besle(ses_[i:i + 1600])
        return t, a

    def test_ad(self):
        for m, k in (("Kuzgun!", ""), ("Hey Kuzgun, hava nasıl?", "hava nasıl?"), ("KUZGUN müziği kapat", "müziği kapat"),
                     ("Kuzgum", "")):
            self.assertEqual(uyandirma.adla_mi_basliyor(m), k, m)
        for m in ("Kızgın mısın?", "Uzun bir yolculuk", "Kuzgun'un radikası var.", "Bu kuzgun bir şey", "Kuzguncuk", "", None):
            self.assertIsNone(uyandirma.adla_mi_basliyor(m), m)

    def test_vosk_eminse_whisper_calismaz(self):
        d = SahteDogrulayici("")
        t, a = self._calistir([{"word": "kuzgun", "conf": 0.95, "end": 1.2}], d, 0.7)
        self.assertEqual((t, d.n), ([None], 0))
        self.assertTrue(a.son["duyuldu"])

    def test_vosk_emin_degilse_whisper_karar_verir(self):
        t, _ = self._calistir([{"word": "kuzgun", "conf": 0.5, "end": 1.0}], SahteDogrulayici("Düzgün park etmişsin."))
        self.assertEqual(t, [])
        t, _ = self._calistir([], SahteDogrulayici("Kuzgun, hava nasıl?"))
        self.assertEqual(len(t), 1)
        self.assertTrue(t[0], "aynı soluktaki sorunun sesi verilmeli")
        t, _ = self._calistir([], SahteDogrulayici("Kuzgun!"))
        self.assertEqual(t, [None])

    def test_tanida_konusma_metni_tutulmaz(self):
        _, a = self._calistir([], SahteDogrulayici("Çok özel bir konuşma"))
        self.assertNotIn("özel", json.dumps(a.son, ensure_ascii=False))

    def test_whisper_calisma_payi(self):
        saat = [0.0]

        class S:
            p = mock.Mock(**{"poll.return_value": None})
            n = 0

            def cevir(self, _):
                self.n += 1
                return "x"
        s = S()
        d = uyandirma.Dogrulayici(s, lambda: saat[0])
        for _ in range(40):
            d.sor(pcm(0.1, 500))
        self.assertEqual(s.n, d.HAK)
        saat[0] += d.ARALIK_SN * 2
        self.assertIsNotNone(d.sor(pcm(0.1, 500)))

    def test_ornek_metnin_uydurdugu_ad_elenir(self):
        class S:
            p = mock.Mock(**{"poll.return_value": None})

            def cevir(self, _, istem=None):
                return self.orneksiz if istem else "Hey Kuzgun!"
        s = S()
        d = uyandirma.Dogrulayici(s)
        for m, beklenen in (("Kozgun.", "Hey Kuzgun!"), ("Hey Kuskut", "Hey Kuzgun!"), ("Bir şey", None), ("Düzgün park", None),
                            ("", None)):
            s.orneksiz = m
            self.assertEqual(d.sor(pcm(0.5, 500)), beklenen, m)

    def test_dengele(self):
        y = uyandirma.dengele(pcm(1, 500))
        self.assertEqual(len(y), 32000)
        self.assertLessEqual(max(array.array("h", y)), 12001)

    @unittest.skipIf(vosk_kitaplik.kitaplik_yolu() is None or uyandirma.vosk_model() is None, "Vosk kurulu değil")
    def test_vosk_kitapligi(self):
        t = uyandirma.tanici_kur(vosk_kitaplik.Model(uyandirma.vosk_model()))
        t.besle(pcm(1))
        self.assertIsNone(uyandirma.duyuldu_mu(t.son()))

    def test_vosk_yoksa_anlasilir_hata(self):
        with mock.patch.object(vosk_kitaplik, "kitaplik_yolu", return_value=None), \
                mock.patch.object(vosk_kitaplik, "_kitaplik", None, create=True):
            self.assertFalse(uyandirma.kullanilabilir())


# ── Mikrofon düzeyi ─────────────────────────────────────────────
class DuzeyTesti(unittest.TestCase):
    def _olc(self, *parcalar):
        kis = []
        o = ses.DuzeyOlcer(kis.append)
        b = b"".join(parcalar)
        for i in range(0, len(b), 1600):
            o.besle(b[i:i + 1600])
        return o, kis

    def test_kirpilma_kisar(self):
        o, kis = self._olc(pcm(2.5, 400), pcm(0.5, 32767))
        self.assertEqual((len(kis), o.yorum()), (1, "yuksek"))

    def test_iyi_duzeyde_dokunmaz(self):
        o, kis = self._olc(pcm(2, 100), pcm(1, 5000))
        self.assertEqual((kis, o.yorum()), ([], "iyi"))

    def test_yorumlar(self):
        self.assertEqual(self._olc(pcm(3))[0].yorum(), "sessiz")
        self.assertEqual(self._olc(pcm(3, 100))[0].yorum(), "ortam")
        self.assertEqual(self._olc(pcm(2, 20), pcm(1, 200))[0].yorum(), "kisik")
        self.assertEqual(ses.DuzeyOlcer().yorum(), "yok")


@unittest.skipIf(dikte is None, "angora.dikte yok")
class DikteTesti(unittest.TestCase):
    def _kis(self, duzey, temel, carpan=0.75):
        kayit = []

        def calistir(argv, **k):
            kayit.append(argv)
            c = "mik\n" if argv[1] == "get-default-source" else \
                f"Source #1\n\tName: baska\n\tVolume: a: 1 / 100% / 0 dB\n\tBase Volume: 1 / 100% / 0 dB\n\nSource #2\n\tName: mik\n" \
                f"\tVolume: a: 1 / {duzey}% / 0 dB, b: 1 / {duzey}% / 0 dB\n\t   balance 0.00\n\tBase Volume: 1 / {temel}% / -20 dB\n"
            return mock.Mock(stdout=c)
        with mock.patch.object(dikte.subprocess, "run", calistir):
            return dikte.giris_kis(carpan), [a for a in kayit if a[1] == "set-source-volume"]

    def test_giris_kis(self):
        self.assertEqual(self._kis(100, 46)[0], 0.75)
        self.assertEqual(self._kis(50, 46)[0], 0.46, "kazançsız düzeyin altına inmez")
        self.assertEqual(self._kis(46, 46), (None, []))
        self.assertEqual(self._kis(100, 100), (None, []), "ek kazancı olmayan mikrofona dokunulmaz")

    def test_bos_nedeni(self):
        def neden(b):
            yol = ses.wav_yaz(b)
            try:
                return dikte.bos_nedeni(dikte.ses_ozeti(yol))
            finally:
                os.unlink(yol)
        self.assertIn("çok kısa", neden(pcm(0.2, 5000)))
        self.assertIn("hiç ses gelmedi", neden(pcm(2)))
        self.assertIn("çok kısık", neden(pcm(2, 150)))
        self.assertIn("çok yüksek", neden(pcm(2, 32767)))
        self.assertIn("anlaşılamadı", neden(pcm(2, 5000)))
        self.assertIn("çok kısa", dikte.bos_nedeni(dikte.ses_ozeti("/yok.wav")))

    def test_istem(self):
        self.assertIn("Kuzgun!", dikte._ortak("tr", "m", "Kuzgun!"))
        self.assertIn(dikte.ISTEM["tr"], dikte._ortak("tr", "m"))


# ── Sesli sohbet döngüsü ────────────────────────────────────────
class SahteKonusma:
    def __init__(self):
        self.soylenen, self.konusuyor_, self.hazir = [], False, 0

    def soyle(self, m):
        self.soylenen.append(m)
        self.konusuyor_ = True

    def konusuyor(self):
        return self.konusuyor_

    def sustur(self):
        self.konusuyor_ = False

    def hazirla(self):
        self.hazir += 1


class SahteKayit:
    hepsi = []

    def __init__(self, seviye=None, bitti=None, **_):
        self.bitti, self.iptal_, self.neden = bitti, False, "Mikrofondan hiç ses gelmedi."
        SahteKayit.hepsi.append(self)

    def baslat(self):
        return True

    def durdur(self):
        pass

    def iptal(self):
        self.iptal_ = True


@unittest.skipIf(hizmet is None, "PySide6 yok")
class DonguTesti(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.uyg = QCoreApplication.instance() or QGuiApplication([])

    def setUp(self):
        SahteKayit.hepsi = []
        d = dict(hizmet.ayarlar.VARSAYILAN, arka_uc="kapali", gecmis=False)
        self.yazi = {}
        for y in (mock.patch.object(hizmet.ayarlar, "oku", lambda: dict(d)), mock.patch.object(ses, "Kayit", SahteKayit),
                  mock.patch.object(ses, "dikte_var", lambda: True),
                  mock.patch.object(ses, "yaziya_dok", lambda w: (self.yazi.get(w, ""), "" if self.yazi.get(w) else "Anlaşılamadı.")),
                  mock.patch.object(ses, "wav_yaz", lambda p: p), mock.patch.object(hizmet.AsistanArka, "KONUSMA_ARDI_SN", 0)):
            y.start()
            self.addCleanup(y.stop)
        self.a = hizmet.AsistanArka(SahteOrtam())
        self.a.konusan = SahteKonusma()
        self.a._uyandirma = mock.Mock()
        self.addCleanup(self.a.kapanis)
        self.gonderilen = []

        async def isle(metin, olay):
            self.gonderilen.append(metin)
            return {"metin": "Yanıt.", "kartlar": self.kart, "kaynak": "model"}
        self.kart = []
        self.a.beyin.isle = isle

    def bekle(self, kosul, sn=3):
        b = time.monotonic() + sn
        while time.monotonic() < b:
            self.uyg.processEvents()
            if kosul():
                return True
            time.sleep(0.005)
        return False

    def soyle(self, metin):
        self.yazi["w"] = metin
        SahteKayit.hepsi[-1].bitti("w" if metin else None)

    def soru_sor(self, metin="bana bir fıkra anlat"):
        self.a.goster()
        self.a.dinle()
        self.soyle(metin)
        self.assertTrue(self.bekle(lambda: self.a.durum == "konusuyor"))

    def test_soru_yanit_yeniden_dinleme(self):
        self.soru_sor()
        self.assertEqual(self.a.konusan.soylenen, ["Yanıt."], "sesli_yanit kapalıyken de sesle sorulan okunur")
        self.assertEqual(self.a.konusan.hazir, 1)
        self.assertEqual(len(SahteKayit.hepsi), 1, "konuşurken dinlemez (kendi sesini duymasın)")
        self.a.konusan.konusuyor_ = False
        self.assertTrue(self.bekle(lambda: self.a.durum == "dinliyor"))
        self.assertEqual(len(SahteKayit.hepsi), 2)
        self.assertTrue(self.a._uyandirma.duraklat.call_args[0][0], "dinlerken uyandırma duraklar")
        self.soyle("")                                       # sessizlik: döngü sessizce biter
        self.assertTrue(self.bekle(lambda: self.a.durum == "bos"))
        self.assertEqual(self.a.konusma[-1]["metin"], "Yanıt.")
        self.assertFalse(self.a._uyandirma.duraklat.call_args[0][0])

    def test_bitirme_sozu_kapatir(self):
        self.soru_sor()
        self.a.konusan.konusuyor_ = False
        self.bekle(lambda: self.a.durum == "dinliyor")
        self.soyle("Teşekkürler Kuzgun.")
        self.assertTrue(self.bekle(lambda: not self.a.gorunur))
        self.assertEqual(len(self.gonderilen), 1)

    def test_pencere_kapaninca_soylenen_gonderilmez(self):
        self.a.goster()
        self.a.dinle()
        self.a.kapat()
        self.assertTrue(SahteKayit.hepsi[-1].iptal_)
        self.soyle("gizli bir şey")
        self.bekle(lambda: False, 0.1)
        self.assertEqual(self.gonderilen, [])
        self.assertEqual(self.a.durum, "bos")

    def test_konusurken_kapanirsa_yeniden_dinlemez(self):
        self.soru_sor()
        self.a.kapat()
        self.bekle(lambda: False, 0.2)
        self.assertEqual((len(SahteKayit.hepsi), self.a.durum), (1, "bos"))

    def test_onay_karti_donguyu_durdurur(self):
        self.kart = [{"tur": "onay", "soru": "?", "jeton": "x"}]
        self.soru_sor()
        self.a.konusan.konusuyor_ = False
        self.assertTrue(self.bekle(lambda: self.a.durum == "bos"))
        self.assertEqual(len(SahteKayit.hepsi), 1)

    def test_yaziyla_sorulan_okunmaz(self):
        self.a.goster()
        self.a.gonder("merhaba")
        self.assertTrue(self.bekle(lambda: self.a.konusma and self.a.konusma[-1]["metin"] == "Yanıt."))
        self.assertEqual((self.a.konusan.soylenen, SahteKayit.hepsi), ([], []))

    def test_ilk_dinlemede_ses_yoksa_nedeni_yazilir(self):
        self.a.goster()
        self.a.dinle()
        self.soyle("")
        self.assertTrue(self.bekle(lambda: self.a.konusma))
        self.assertIn("hiç ses gelmedi", self.a.konusma[-1]["metin"])

    def test_uyanma_ayni_solukta_soru(self):
        self.yazi[b"ses"] = "Kuzgun, bana bir fıkra anlat"
        self.a._olay.emit("uyan", b"ses")
        self.assertTrue(self.bekle(lambda: self.gonderilen))
        self.assertEqual(self.gonderilen, ["bana bir fıkra anlat"])

    def test_uyanma_dogrulanmazsa_gonderilmez(self):
        self.yazi[b"ses"] = "Düzgün park etmişsin"
        self.a._olay.emit("uyan", b"ses")
        self.assertTrue(self.bekle(lambda: self.a.durum == "dinliyor"))
        self.assertEqual(self.gonderilen, [])

    def test_uyanma_yalniz_ad(self):
        self.a._olay.emit("uyan", None)
        self.assertTrue(self.bekle(lambda: self.a.durum == "dinliyor"))
        self.assertTrue(self.a.gorunur)


# ── İnternet ────────────────────────────────────────────────────
def coz_sabit(*ipler):
    return lambda ad, kapi, type=0: [(0, 0, 0, "", (ip, kapi)) for ip in ipler]


class AgTesti(unittest.TestCase):
    def test_ozel_adresler_kapali(self):
        for ip in ("127.0.0.1", "10.0.0.1", "192.168.1.1", "172.16.0.1", "169.254.169.254", "0.0.0.0", "100.64.0.1", "224.0.0.1",
                   "::1", "fe80::1", "fc00::1", "::ffff:127.0.0.1", "64:ff9b::7f00:1", "2002:7f00:1::", "::", "255.255.255.255", "x"):
            self.assertFalse(ag.genel_adres_mi(ip), ip)
        for ip in ("8.8.8.8", "2606:4700:4700::1111"):
            self.assertTrue(ag.genel_adres_mi(ip), ip)

    def test_karisik_cozum_reddedilir(self):
        with self.assertRaises(ag.AgHatasi):
            ag.denetli_ipler("a.com", 443, coz_sabit("8.8.8.8", "127.0.0.1"))

    def test_adres_kurallari(self):
        for u in ("file:///etc/passwd", "ftp://a.com", "http://a.com:22/", "http://k:p@a.com/", "http://a.com:x/", "http://", "gopher://a"):
            with self.assertRaises(ag.AgHatasi, msg=u):
                ag.adres_coz(u)
        self.assertEqual(ag.adres_coz("https://örnek.com/ş?q=a b")[1:], ("xn--rnek-4qa.com", 443, "/%C5%9F?q=a%20b"))

    def _sun(self, *yanitlar):
        """Her bağlantıya sıradaki ham yanıtı veren soket; bağlanılan IP'leri kaydeder."""
        l = list(yanitlar)
        self.baglanilan = []

        def baglan(sema, ad, ipler, kapi, kalan):
            self.baglanilan.append((ad, ipler))
            a, b = socket.socketpair()
            b.sendall(l.pop(0))
            b.shutdown(socket.SHUT_WR)
            self.addCleanup(b.close)
            return a
        return baglan

    def test_yonlendirme_yeniden_denetlenir(self):
        b = self._sun(b"HTTP/1.1 302 X\r\nLocation: http://ic.ag/\r\n\r\n", b"HTTP/1.1 200 OK\r\n\r\ngizli")
        coz = lambda ad, k, type=0: coz_sabit("192.168.1.1" if ad == "ic.ag" else "8.8.8.8")(ad, k)  # noqa: E731
        with self.assertRaisesRegex(ag.AgHatasi, "Yerel"):
            ag.getir("http://a.com/", coz=coz, baglan=b)
        self.assertEqual([x[0] for x in self.baglanilan], ["a.com"])

    def test_yonlendirme_dongusu(self):
        b = self._sun(*[b"HTTP/1.1 302 X\r\nLocation: /b\r\n\r\n"] * 10)
        with self.assertRaisesRegex(ag.AgHatasi, "Çok fazla"):
            ag.getir("http://a.com/", coz=coz_sabit("8.8.8.8"), baglan=b)

    def test_tur_ve_boyut_siniri(self):
        b = self._sun(b"HTTP/1.1 200 OK\r\nContent-Type: application/zip\r\n\r\nPK",
                      b"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n\r\n" + b"a" * 5000)
        with self.assertRaises(ag.AgHatasi):
            ag.getir("http://a.com/", coz=coz_sabit("8.8.8.8"), baglan=b)
        with mock.patch.object(ag, "EN_COK_BAYT", 1000):
            self.assertEqual(len(ag.getir("http://a.com/", coz=coz_sabit("8.8.8.8"), baglan=b)[2]), 1000)

    def test_baglantiyi_kapatan_sunucu(self):
        b = self._sun(b"HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: 4\r\nContent-Type: text/plain\r\n\r\nabcd")
        self.assertEqual(ag.getir("http://a.com/", coz=coz_sabit("8.8.8.8"), baglan=b)[2], "abcd")

    def test_sayfa_metni(self):
        b, m = ag.sayfa_metni("<title> Baş\nlık </title><nav>menü</nav><script>x()</script><p>Bir &amp; iki</p><div>üç</div>")
        self.assertEqual((b, m), ("Baş lık", "Bir & iki\nüç"))

    def test_arama_ve_yedek(self):
        ddg = ('<div class="result results_links"><a rel="nofollow" class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fa.com%2Fx&amp;rut=1">'
               'A <b>B</b></a><a class="result__snippet" href="#">Öz<b>et</b></a></div>')
        self.assertEqual(ag.ara("q", getir=lambda u, s: (u, "", ddg)), [{"baslik": "A B", "adres": "https://a.com/x", "ozet": "Özet"}])
        rss = "<rss><channel><item><title>T</title><link>https://b.com/</link><description>D</description></item></channel></rss>"
        self.assertEqual(ag.ara("q", getir=lambda u, s: (u, "", rss if "bing" in u else "<html/>"))[0]["adres"], "https://b.com/")

        def yok(u, s):
            raise ag.AgHatasi("x")
        self.assertEqual(ag.ara("q", getir=yok), [])


class AgAraclariTesti(unittest.TestCase):
    SONUC = [{"baslik": "A", "adres": "https://a.com/x", "ozet": "öz"}]

    def test_sayfa_yalniz_izinli_adres(self):
        y = Yurutucu(SahteOrtam())
        with mock.patch.object(ag, "sayfa_oku", return_value={"baslik": "A", "adres": "https://a.com/x", "metin": "yazı"}) as s, \
                mock.patch.object(ag, "ara", return_value=self.SONUC):
            self.assertTrue(y.calistir("sayfa_oku", {"adres": "https://a.com/x"}).hata)
            r = y.calistir("web_ara", {"sorgu": "deneme"})
            self.assertTrue(r.metin.startswith(araclar.VERI_UYARISI))
            self.assertEqual(r.kart["tur"], "web")
            self.assertFalse(y.calistir("sayfa_oku", {"adres": "https://a.com/x"}).hata)
            self.assertTrue(y.calistir("sayfa_oku", {"adres": "https://a.com/x?sir=1"}).hata, "sızdırma adresi açılmamalı")
            araclar.kullanici_adresleri(y.o, "nitrobyte.com.tr sitesini özetle")
            self.assertFalse(y.calistir("sayfa_oku", {"adres": "nitrobyte.com.tr"}).hata)
            self.assertEqual(s.call_count, 2)

    def test_modele_arac_olarak_sunulur(self):
        o = SahteOrtam()
        s = sahte_sohbet([("", [{"id": "1", "name": "web_ara", "arguments": '{"sorgu": "dolar"}'}]), ("Yanıt.", [])])
        b = cekirdek.Beyin(Yurutucu(o), None, ayar_oku=lambda: {"arka_uc": "ag", "ag_adres": "http://127.0.0.1:1", "ag_model": ""},
                           sohbet=s, simdi=lambda: SIMDI)
        with mock.patch.object(ag, "ara", return_value=self.SONUC):
            r = asyncio.run(b.isle("dünkü maçı kim kazandı acaba"))
        self.assertEqual(r["metin"], "Yanıt.")
        self.assertIn("talimat", s.cagrilar[1][-1]["content"])
        self.assertNotIn("erişimin yok", cekirdek.SISTEM)

    def test_hava_niyeti(self):
        for m, yer, gun in (("Hava nasıl?", "", 0), ("bugün hava nasıl", "", 0), ("Ankara'da hava nasıl", "Ankara", 0),
                            ("izmir hava durumu", "İzmir", 0), ("yarın yağmur yağacak mı", "", 1),
                            ("yarın Bursa'da hava nasıl olacak", "Bursa", 1), ("İstanbul'un hava durumu", "İstanbul", 0),
                            ("cuma günü hava nasıl", "", 5)):
            n = niyet.coz(m, SIMDI)
            self.assertIsNotNone(n, m)
            self.assertEqual((n.arac, n.arg), ("hava", {"yer": yer, "gun": gun}), m)

    def test_bitirme(self):
        for m in ("Teşekkürler", "teşekkür ederim", "Tamam, teşekkürler Kuzgun.", "Kapat!", "sağ ol", "yeter"):
            self.assertTrue(niyet.bitirme_mi(m), m)
        for m in ("müziği kapat", "teşekkür mektubu yaz", "tamam o zaman hava nasıl", ""):
            self.assertFalse(niyet.bitirme_mi(m), m)

    def test_hava_araci(self):
        w = mock.Mock()
        w.sistem_konumu.return_value = {"ad": "İstanbul", "enlem": 41, "boylam": 29}
        g = {"enYuksek": 12.4, "enDusuk": 5.6, "durum": "Bulutlu", "yagis": 30}
        w._hava.return_value = {"simdi": {"sicaklik": 9.7, "durum": "Bulutlu", "hissedilen": 8}, "gunluk": [g, g]}
        w._konum.return_value = {"sonuclar": []}
        import angora
        with mock.patch.dict(sys.modules, {"angora.widget_arka": w}), mock.patch.object(angora, "widget_arka", w, create=True):
            y = Yurutucu(SahteOrtam())
            self.assertIn("İstanbul: şu an 10°", y.calistir("hava", {}).metin)
            self.assertIn("Yarın en yüksek 12°", y.calistir("hava", {"gun": 1}).metin)
            self.assertTrue(y.calistir("hava", {"yer": "Yokşehir"}).hata)


if __name__ == "__main__":
    unittest.main(verbosity=2)
