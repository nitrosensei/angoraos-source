"""BitTorrent motoru: libtorrent oturumu, kalıcılık, kuyruk ve sınırlar. Qt'ye bağlı değildir.

Kullanım: m = Motor(ayar); saniyede bir iki kez m.adim() çağrılır; kapanırken m.kapat().
Anahtar: torrentin özeti (v1 varsa v1, yoksa kısaltılmış v2), 40 onaltılık hane.
Torrentten gelen her metin (ad, yorum, izleyici iletisi, istemci adı) güvenilmezdir: arayüz düz metin olarak gösterir."""
import collections
import datetime
import os
import random
import re
import time

import libtorrent as lt

from . import SURUM, ayar as ayar_, suzgec

F = lt.torrent_flags
ONCELIK = {0: "İndirme", 1: "Düşük", 4: "Normal", 7: "Yüksek"}
EN_BUYUK_TORRENT = 64 * 1024 * 1024
OZET = re.compile(r"^(?:[0-9a-fA-F]{40}|[A-Za-z2-7]{32})$")
KAYIT_ARASI = 300


class Hata(Exception):
    """Kullanıcıya gösterilecek ileti."""


def anahtar(ih):
    return str(ih.v1 if ih.has_v1() else ih.get_best())


def sn(d):
    return int(d.total_seconds()) if d is not None else 0


def hata_metni(e):
    """{'value', 'category'} biçimindeki izleyici hatası."""
    if not e or not e.get("value"):
        return ""
    if e.get("category") in ("system", "generic"):
        return {111: "Bağlantı reddedildi", 110: "Zaman aşımı", 113: "Sunucuya ulaşılamıyor", 101: "Ağa ulaşılamıyor"}.get(e["value"], os.strerror(e["value"]))
    if "netdb" in str(e.get("category")):
        return "Sunucu adresi bulunamadı"
    if e.get("category") == "http":
        return "Sunucu hatası (HTTP %d)" % e["value"]
    return "Yanıt alınamadı"


def torrent_oku(yol):
    """.torrent dosyası → add_torrent_params."""
    try:
        if os.path.getsize(yol) > EN_BUYUK_TORRENT:
            raise Hata("Torrent dosyası çok büyük.")
        with open(yol, "rb") as f:
            return lt.load_torrent_buffer(f.read())
    except OSError as e:
        raise Hata("Dosya okunamadı: " + (e.strerror or "")) from e
    except RuntimeError as e:
        raise Hata("Bu geçerli bir torrent dosyası değil.") from e


def magnet_oku(adres):
    adres = adres.strip()
    if OZET.match(adres):
        adres = "magnet:?xt=urn:btih:" + adres
    if not adres.lower().startswith("magnet:"):
        raise Hata("Bu bir magnet bağlantısı değil.")
    try:
        return lt.parse_magnet_uri(adres)
    except RuntimeError as e:
        raise Hata("Magnet bağlantısı geçersiz.") from e


def dosya_listesi(ti):
    fs = ti.files()
    return [{"i": i, "yol": fs.file_path(i), "boyut": fs.file_size(i)} for i in range(fs.num_files())
            if not int(fs.file_flags(i)) & int(lt.file_flags_t.flag_pad_file)]


class Motor:
    def __init__(self, ayar=None, ek=None):
        """ek: doğrudan libtorrent ayarları (sınamalar yerel adrese bağlanmak için kullanır)."""
        self.ayar = ayar_.duzelt(ayar if ayar is not None else ayar_.oku())
        self._ek = ek or {}
        self.dizin = ayar_.veri_dizini()
        self.kayit = {k: v for k, v in ayar_.json_oku(os.path.join(self.dizin, "kayit.json")).items() if isinstance(v, dict)}
        if not self.ayar["port"]:         # ilk açılış: modemde yönlendirilebilsin diye port bir kez seçilir, sonra sabit kalır
            self.ayar["port"] = random.randint(20000, 60000)
            ayar_.yaz(self.ayar)
        self.h, self.durumlar = {}, {}
        self.gunluk = collections.deque(maxlen=1000)
        self.olaylar = []                 # (tür, anahtar, metin): bitti, hata, ustveri; arayüz alıp boşaltır
        self.gecmis = collections.deque(maxlen=3600)          # (indirme, yükleme) bayt/sn, saniyede bir
        self.hiz = {}                     # anahtar → son 600 örnek
        self.sayac = {}                   # libtorrent oturum sayaçları
        self.disIp, self.portDurum, self.dinleme = "", "", ""
        self.onizleme = {}                # magnet dosya listesi beklenirken: anahtar → handle
        self._onizleme_params = {}
        self._silinince = {}              # anahtar → silme bitince eklenecek params
        self._kaydedilen = time.monotonic()
        self._bekleyen_kayit = 0
        self._son_sn = 0
        self._izlenen = {}
        self._biten = {}
        self._kayit_kirli = False
        self._yavas = None
        C = lt.alert.category_t
        s = self._oturum_ayari()
        s["alert_mask"] = int(C.error_notification | C.status_notification | C.storage_notification | C.tracker_notification | C.port_mapping_notification
                              | C.ip_block_notification | C.performance_warning)
        s["alert_queue_size"] = 20000
        s["stop_tracker_timeout"] = 2                            # çıkışta yanıt vermeyen izleyici beklenmez
        self.s = lt.session(s)
        try:
            with open(os.path.join(self.dizin, "oturum.dat"), "rb") as f:
                self.s.load_state(lt.bdecode(f.read()), lt.save_state_flags_t.save_dht_state)
        except (OSError, RuntimeError, TypeError, ValueError):
            pass
        if self.ayar["ipSuzgec"]:
            try:
                self.suzgec_yukle(self.ayar["ipSuzgec"])
            except (OSError, ValueError) as e:
                self.yaz("", "IP süzgeci yüklenemedi: %s" % e, True)
        self._yukle()

    # ── Ayarlar ──
    def _oturum_ayari(self):
        a = self.ayar
        port = a["port"]
        arabirim = a["arabirim"]
        # Belirli bir arabirim (ör. VPN) seçildiyse hem dinleme hem çıkış yalnız oradan: arabirim yoksa trafik de yok
        dinle = "%s:%d" % (arabirim, port) if arabirim else "0.0.0.0:%d,[::]:%d" % (port, port)
        yavas = a["yavasKip"] or ayar_.takvimde(a, datetime.datetime.now())
        self._yavas = yavas
        ind, yuk = (a["yavasIndirme"], a["yavasYukleme"]) if yavas else (a["indirmeSinir"], a["yuklemeSinir"])
        proxy = a["proxyTur"] if a["proxySunucu"] else 0
        kimlikli = bool(a["proxyKullanici"])
        P = lt.proxy_type_t
        tur = {0: P.none, 1: P.socks5_pw if kimlikli else P.socks5, 2: P.http_pw if kimlikli else P.http, 3: P.socks4}[proxy]
        enc = {0: lt.enc_policy.enabled, 1: lt.enc_policy.forced, 2: lt.enc_policy.disabled}[a["sifreleme"]]
        s = {
            "user_agent": "AngoraTorrent/%s libtorrent/%s" % (SURUM, lt.__version__), "peer_fingerprint": lt.generate_fingerprint("AO", 1, 0, 0, 0),
            "listen_interfaces": dinle, "outgoing_interfaces": arabirim,
            "enable_dht": a["dht"] and not a["anonim"], "enable_lsd": a["lsd"] and not a["anonim"],
            "enable_upnp": a["portEsle"] and not proxy, "enable_natpmp": a["portEsle"] and not proxy,
            "download_rate_limit": ind * 1000, "upload_rate_limit": yuk * 1000,
            "connections_limit": a["enCokBaglanti"], "unchoke_slots_limit": a["yuklemeYuvasi"] or 8,
            "choking_algorithm": int(lt.choking_algorithm_t.fixed_slots_choker if a["yuklemeYuvasi"] else lt.choking_algorithm_t.rate_based_choker),
            "enable_incoming_utp": a["utp"], "enable_outgoing_utp": a["utp"],
            "in_enc_policy": int(enc), "out_enc_policy": int(enc), "allowed_enc_level": int(lt.enc_level.both),
            "anonymous_mode": a["anonim"],
            "active_downloads": a["etkinIndirme"], "active_seeds": a["etkinPaylasim"], "active_limit": a["etkinToplam"],
            "dont_count_slow_torrents": True, "announce_to_all_trackers": False, "announce_to_all_tiers": False,
            # Oran/süre sınırını biz uygularız (_paylasim_siniri); libtorrent'inki yalnız kuyruk sırasını etkiler
            "proxy_type": int(tur), "proxy_hostname": a["proxySunucu"] if proxy else "", "proxy_port": a["proxyPort"],
            "proxy_username": a["proxyKullanici"] if proxy else "", "proxy_password": a["proxyParola"] if proxy else "",
            "proxy_hostnames": True, "proxy_peer_connections": True, "proxy_tracker_connections": True,
            "dht_bootstrap_nodes": "router.bittorrent.com:6881,dht.transmissionbt.com:6881,router.utorrent.com:6881,dht.libtorrent.org:25401",
        }
        s.update(self._ek)
        return s

    def ayarla(self, yeni):
        eski, self.ayar = self.ayar, ayar_.duzelt(dict(self.ayar, **yeni))
        ayar_.yaz(self.ayar)
        a = self.ayar
        if a["ipSuzgec"] != eski["ipSuzgec"]:
            try:
                self.suzgec_yukle(a["ipSuzgec"]) if a["ipSuzgec"] else self.s.set_ip_filter(lt.ip_filter())
            except (OSError, ValueError) as e:
                self.ayar["ipSuzgec"] = eski["ipSuzgec"]
                ayar_.yaz(self.ayar)
                raise Hata("IP süzgeci okunamadı: %s" % e) from e
        self.s.apply_settings(self._oturum_ayari())
        if a["torrentBaglanti"] != eski["torrentBaglanti"]:
            for h in self.h.values():
                h.set_max_connections(a["torrentBaglanti"])
        if a["pex"] != eski["pex"] or a["anonim"] != eski["anonim"]:
            for h in self.h.values():
                self._esbulma(h)

    def _esbulma(self, h):
        kapali = not self.ayar["pex"] or self.ayar["anonim"]
        h.set_flags(F.disable_pex) if kapali else h.unset_flags(F.disable_pex)

    def suzgec_yukle(self, yol):
        kurallar = suzgec.oku(yol)
        if not kurallar:
            raise ValueError("dosyada geçerli adres aralığı yok")
        f = lt.ip_filter()
        for a, b in kurallar:
            f.add_rule(a, b, 1)
        self.s.set_ip_filter(f)
        self.yaz("", "IP süzgeci: %d kural yüklendi" % len(kurallar))
        return len(kurallar)

    # ── Kalıcılık ──
    def _dosya(self, k):
        return os.path.join(self.dizin, "torrentler", k + ".resume")

    def _yukle(self):
        d = os.path.join(self.dizin, "torrentler")
        sirali = []
        for ad in os.listdir(d):
            if not ad.endswith(".resume"):
                continue
            try:
                with open(os.path.join(d, ad), "rb") as f:
                    p = lt.read_resume_data(f.read())
            except (OSError, RuntimeError) as e:
                self.yaz("", "Kayıt okunamadı (%s): %s" % (ad, e), True)
                continue
            sirali.append((self.kayit.get(ad[:-7], {}).get("sira", 1 << 30), ad, p))
        for _, ad, p in sorted(sirali, key=lambda x: x[:2]):
            p.flags |= F.duplicate_is_error
            try:
                h = self.s.add_torrent(p)
            except RuntimeError as e:
                self.yaz("", "%s yüklenemedi: %s" % (p.name or ad, e), True)
                continue
            k = anahtar(h.info_hashes())
            self.h[k] = h
            self.kayit.setdefault(k, {"eklenme": p.added_time or int(time.time())})
            self._esbulma(h)

    def kayit_yaz(self):
        self._kayit_kirli = False
        for k, st in self.durumlar.items():
            if k in self.kayit and st.queue_position >= 0:
                self.kayit[k]["sira"] = st.queue_position
        ayar_.json_yaz(os.path.join(self.dizin, "kayit.json"), {k: v for k, v in self.kayit.items() if k in self.h})

    def _devam_iste(self, h, hep=False):
        R = lt.save_resume_flags_t
        if h.is_valid():
            h.save_resume_data(R.save_info_dict if hep else R.save_info_dict | R.only_if_modified)
            self._bekleyen_kayit += 1

    def kaydet(self, hep=False):
        self._kaydedilen = time.monotonic()
        for h in self.h.values():
            self._devam_iste(h, hep)
        self.kayit_yaz()
        try:
            ayar_.yaz_atomik(os.path.join(self.dizin, "oturum.dat"), lt.bencode(self.s.save_state(lt.save_state_flags_t.save_dht_state)))
        except (OSError, RuntimeError) as e:
            self.yaz("", "Oturum kaydedilemedi: %s" % e, True)

    def kapat(self, sure=10):
        """Oturumu durdurur, her torrentin kaldığı yeri yazar. Ağ hemen kesilir."""
        self.s.pause()
        for h in self.onizleme.values():
            self.s.remove_torrent(h, lt.session.delete_files)
        self.onizleme = {}
        self.kaydet(True)
        son = time.monotonic() + sure
        while self._bekleyen_kayit > 0 and time.monotonic() < son:
            self.s.wait_for_alert(200)
            self._uyarilar()

    # ── Ekleme ──
    def onizle(self, adres):
        """Magnetin dosya listesini indirmeden getirir; hazır olunca ("ustveri", anahtar, "") olayı düşer."""
        p = magnet_oku(adres)
        k = anahtar(p.info_hashes)
        if k in self.h or k in self.onizleme or k in self._silinince:
            return k
        p.save_path = self.dizin
        p.flags = (p.flags | F.default_dont_download | F.duplicate_is_error) & ~(F.paused | F.auto_managed)
        self.onizleme[k] = self.s.add_torrent(p)
        return k

    def onizleme_params(self, k):
        """Üst verisi gelen magnet: dosya listesi de olan params ya da None."""
        h = self.onizleme.get(k)
        ti = h.torrent_file() if h and h.is_valid() else None
        if not ti:
            return None
        p = lt.load_torrent_buffer(lt.bencode({b"info": lt.bdecode(ti.info_section())}))
        p.trackers = [t["url"] for t in h.trackers()]
        p.peers = [q.ip for q in h.get_peer_info()][:50]
        return p

    def onizleme_birak(self, k):
        h = self.onizleme.pop(k, None)
        if h and h.is_valid():
            self._silinince.setdefault(k, None)
            self.s.remove_torrent(h, lt.session.delete_files)

    def ekle(self, p, klasor=None, oncelikler=None, baslat=True, sirali=None, etiket="", basa=False, tohum=False):
        """params → anahtar. Zaten varsa izleyicileri birleştirir ve Hata verir."""
        k = anahtar(p.info_hashes) if p.ti is None else anahtar(p.ti.info_hashes())
        if k in self.h:
            h, var = self.h[k], {t["url"] for t in self.h[k].trackers()}
            yeni = [] if p.ti is None and not p.trackers else [u for u in p.trackers if u not in var]
            st = h.torrent_file()
            if yeni and not (st and st.priv()):
                for u in yeni:
                    h.add_tracker({"url": u})
                raise Hata("Bu torrent zaten listede. %d yeni izleyici eklendi." % len(yeni))
            raise Hata("Bu torrent zaten listede.")
        klasor = os.path.abspath(os.path.expanduser(klasor or self.ayar["klasor"]))
        try:
            os.makedirs(klasor, exist_ok=True)
        except OSError as e:
            raise Hata("Klasör açılamadı: %s" % (e.strerror or klasor)) from e
        if not os.access(klasor, os.W_OK):
            raise Hata("Bu klasöre yazma izniniz yok: " + klasor)
        p.save_path = klasor
        if oncelikler is not None:
            p.file_priorities = oncelikler
        p.flags |= F.duplicate_is_error | F.update_subscribe | F.apply_ip_filter
        p.flags = (p.flags & ~F.paused) | F.auto_managed if baslat else (p.flags | F.paused) & ~F.auto_managed
        if self.ayar["varsayilanSirali"] if sirali is None else sirali:
            p.flags |= F.sequential_download
        if tohum:
            p.flags |= F.seed_mode
        p.max_connections = self.ayar["torrentBaglanti"]
        p.storage_mode = lt.storage_mode_t.storage_mode_allocate if self.ayar["onAyir"] else lt.storage_mode_t.storage_mode_sparse
        self.kayit[k] = {"eklenme": int(time.time()), "etiket": etiket.strip()[:40]}
        if tohum:
            self.kayit[k]["bitti"] = int(time.time())
        if k in self.onizleme:
            self.onizleme_birak(k)
        if k in self._silinince:              # aynı özetin silinmesi sürüyor: libtorrent "zaten var" der, bitince eklenir
            self._silinince[k] = (p, basa)
        else:
            self._ekle(k, p, basa)
        return k

    def _ekle(self, k, p, basa):
        try:
            h = self.s.add_torrent(p)
        except RuntimeError as e:
            self.kayit.pop(k, None)
            raise Hata("Eklenemedi: %s" % e) from e
        self.h[k] = h
        self._esbulma(h)
        if basa:
            h.queue_position_top()
        self.durumlar[k] = h.status()
        self._devam_iste(h, True)
        self.kayit_yaz()
        self.yaz(k, "Eklendi")

    def sil(self, k, dosyalar=False):
        h = self.h.pop(k, None)
        if not h:
            return
        ad = self.ad(k)
        for s in (self.durumlar, self.hiz, self.kayit):
            s.pop(k, None)
        try:
            os.unlink(self._dosya(k))
        except OSError:
            pass
        self._silinince[k] = None
        self.s.remove_torrent(h, lt.session.delete_files if dosyalar else 0)
        self.kayit_yaz()
        self.yaz("", "%s kaldırıldı%s" % (ad, ", dosyaları silindi" if dosyalar else ""))

    # ── Denetim ──
    def durdur(self, k):
        h = self.h[k]
        h.unset_flags(F.auto_managed)
        h.pause()
        self._devam_iste(h)

    def baslat(self, k, zorla=False):
        h = self.h[k]
        h.clear_error()
        h.unset_flags(F.upload_mode)
        h.unset_flags(F.auto_managed) if zorla else h.set_flags(F.auto_managed)
        self.kayit.get(k, {}).pop("sinirDurdu", None)
        st = self.durumlar.get(k)
        if st and st.is_finished:              # sınıra takılıp duran paylaşım elle başlatılırsa yeniden durdurulmaz
            self.kayit[k]["sinirYok"] = True
        h.resume()

    def sira(self, k, yon):
        h = self.h[k]
        {"ust": h.queue_position_top, "yukari": h.queue_position_up, "asagi": h.queue_position_down, "alt": h.queue_position_bottom}[yon]()

    def sirali(self, k, acik):
        """Sırayla indirme (izlerken indirme): parçalar baştan sona; her dosyanın ilk ve son parçası öne alınır."""
        h = self.h[k]
        h.set_flags(F.sequential_download) if acik else h.unset_flags(F.sequential_download)
        ti = h.torrent_file()
        if ti:
            oncelik = h.get_file_priorities()
            for d in dosya_listesi(ti):
                if d["boyut"] and (oncelik[d["i"]] if d["i"] < len(oncelik) else 4):
                    for uzaklik in (0, d["boyut"] - 1):
                        h.piece_priority(ti.map_file(d["i"], uzaklik, 1).piece, 7 if acik else 4)
        self._devam_iste(h)

    def tasi(self, k, klasor):
        if not os.path.isdir(klasor) or not os.access(klasor, os.W_OK):
            raise Hata("Bu klasöre yazılamıyor.")
        self.h[k].move_storage(klasor, lt.move_flags_t.fail_if_exist)     # varsayılan kip hedefteki dosyanın üstüne yazar

    def sinirla(self, k, indirme, yukleme):
        self.h[k].set_download_limit(max(0, int(indirme)) * 1000 or -1)
        self.h[k].set_upload_limit(max(0, int(yukleme)) * 1000 or -1)
        self._devam_iste(self.h[k])

    def alan(self, k, ad, deger):
        """Kendi kaydımız: etiket, oran (None: genel sınır)."""
        self.kayit[k][ad] = deger
        self.kayit[k].pop("sinirYok", None)
        self._kayit_kirli = True

    def oncelik(self, k, dosyalar, oncelik):
        h = self.h[k]
        l = h.get_file_priorities()
        ti = h.torrent_file()
        if not ti or oncelik not in ONCELIK:
            return
        l += [4] * (ti.num_files() - len(l))
        for i in dosyalar:
            if 0 <= i < len(l):
                l[i] = oncelik
        h.prioritize_files(l)
        self.kayit[k].pop("bitti", None)
        self._devam_iste(h)

    def izleyici_ekle(self, k, metin):
        h = self.h[k]
        var = {t["url"] for t in h.trackers()}
        n = 0
        for u in metin.split():
            if re.match(r"^(https?|udp|wss?)://[^/\s]+", u) and u not in var:
                h.add_tracker({"url": u, "tier": 0})
                var.add(u)
                n += 1
        if n:
            self._devam_iste(h)
        return n

    def izleyici_sil(self, k, url):
        h = self.h[k]
        h.replace_trackers([{"url": t["url"], "tier": t["tier"]} for t in h.trackers() if t["url"] != url])
        self._devam_iste(h)

    def es_ekle(self, k, metin):
        m = re.match(r"^\[?([0-9a-fA-F:.]+?)\]?:(\d{1,5})$", metin.strip())
        if not m or not 0 < int(m.group(2)) < 65536:
            raise Hata("Adresi 1.2.3.4:6881 biçiminde yazın.")
        try:
            self.h[k].connect_peer((m.group(1), int(m.group(2))))
        except RuntimeError as e:
            raise Hata("Adres geçersiz.") from e

    def es_engelle(self, ip):
        f = self.s.get_ip_filter()
        f.add_rule(ip, ip, 1)
        self.s.set_ip_filter(f)
        self.yaz("", "%s bu oturumda engellendi" % ip)

    def magnet(self, k):
        return lt.make_magnet_uri(self.h[k])

    def torrent_yaz(self, k, yol):
        h = self.h[k]
        ti = h.torrent_file()
        if not ti:
            raise Hata("Torrent bilgisi henüz eşlerden alınmadı.")
        t = lt.create_torrent(ti)
        for i in h.trackers():
            t.add_tracker(i["url"], i["tier"])
        with open(yol, "wb") as f:
            f.write(lt.bencode(t.generate()))

    # ── Saat ──
    def adim(self):
        """Uyarıları işler; saniyede bir durumları, sayaçları ve sınırları tazeler. Saniye atladıysa True."""
        self._uyarilar()
        simdi = time.monotonic()
        if int(simdi) == self._son_sn:
            return False
        self._son_sn = int(simdi)
        self.s.post_torrent_updates(0xFFFFFFFF & ~int(lt.status_flags_t.query_pieces) & ~int(lt.status_flags_t.query_verified_pieces))
        self.s.post_session_stats()
        self._bitenleri_isle(simdi)
        ind = yuk = 0
        for k, st in list(self.durumlar.items()):
            ind += st.download_payload_rate
            yuk += st.upload_payload_rate
            self.hiz.setdefault(k, collections.deque(maxlen=600)).append((st.download_payload_rate, st.upload_payload_rate))
            self._paylasim_siniri(k, st)
        self.gecmis.append((ind, yuk))
        if (self.ayar["yavasKip"] or ayar_.takvimde(self.ayar, datetime.datetime.now())) != self._yavas:
            self.s.apply_settings(self._oturum_ayari())
            self.yaz("", "Yavaş kip " + ("açıldı" if self._yavas else "kapandı"))
        if self._son_sn % 5 == 0:
            self._izlenen_tara()
        if self._kayit_kirli:
            self.kayit_yaz()
        if simdi - self._kaydedilen > KAYIT_ARASI:
            self.kaydet()
        return True

    def oran(self, st):
        """Paylaşım oranı. Dosyalar başka yerden geldiyse (hiç indirilmediyse) toplam boyuta göre."""
        taban = st.all_time_download or st.total_done
        return st.all_time_upload / taban if taban else 0.0

    def _paylasim_siniri(self, k, st):
        r = self.kayit.get(k)
        if r is None or not st.is_finished or not int(st.flags) & int(F.auto_managed) or r.get("sinirYok"):
            return
        oran = r["oran"] if r.get("oran") is not None else self.ayar["oranSinir"]
        sure = self.ayar["sureSinir"]
        if (oran and self.oran(st) >= oran) or (sure and sn(st.seeding_duration) >= sure * 60):
            r["sinirDurdu"] = True
            self._kayit_kirli = True
            self.durdur(k)
            self.yaz(k, "Paylaşım sınırına ulaşıldı, durduruldu")

    def _izlenen_tara(self):
        d = self.ayar["izlenenKlasor"]
        if not d:
            return
        try:
            adlar = [a for a in os.listdir(d) if a.lower().endswith(".torrent")]
        except OSError:
            return
        for a in adlar:
            yol = os.path.join(d, a)
            try:
                boy = os.path.getsize(yol)
                if self._izlenen.get(yol) != boy:       # kopyalanması sürebilir: boyut iki taramada aynı kalınca okunur
                    self._izlenen[yol] = boy
                    continue
                try:
                    self.ekle(torrent_oku(yol))
                except Hata as e:
                    self.yaz("", "İzlenen klasör, %s: %s" % (a, e), True)
                os.replace(yol, yol + ".eklendi")
                self._izlenen.pop(yol, None)
            except OSError:
                pass

    # ── Uyarılar ──
    def yaz(self, k, metin, hata=False):
        # Aynı izleyici her ağ adresi için ayrı uyarı verir: bir dakika içindeki yinelemeler günlüğü doldurmasın
        if hata and any(g["k"] == k and g["m"] == metin and time.time() - g["t"] < 60 for g in list(self.gunluk)[-40:]):
            return
        self.gunluk.append({"t": time.time(), "k": k, "ad": self.ad(k) if k else "", "m": metin, "hata": hata})

    def ad(self, k):
        st = self.durumlar.get(k)
        return (st.name if st else "") or self.kayit.get(k, {}).get("ad") or k

    def _bul(self, h):
        """Uyarının torrenti. Özet üst veriyle değiştiyse (yalnız v2 magnet, karma torrent) kayıt yeni anahtara taşınır."""
        if not h.is_valid():
            return None
        k = anahtar(h.info_hashes())
        if k in self.h or k in self.onizleme:
            return k
        for d in (self.h, self.onizleme):
            for eski, x in list(d.items()):
                if x == h:
                    for s in (d, self.durumlar, self.kayit, self.hiz) if d is self.h else (d,):
                        if eski in s:
                            s[k] = s.pop(eski)
                    try:
                        os.unlink(self._dosya(eski))
                    except OSError:
                        pass
                    return k
        return None

    def _uyarilar(self):
        for a in self.s.pop_alerts():
            try:
                islev = getattr(self, "_u_" + type(a).__name__, None)
                if islev:
                    islev(a)
            except Hata as e:
                self.yaz("", str(e), True)
            except RuntimeError:          # uyarı beklerken torrent silinmiş
                pass

    def _u_state_update_alert(self, a):
        for st in a.status:
            k = self._bul(st.handle)
            if k in self.h:
                self.durumlar[k] = st

    def _u_session_stats_alert(self, a):
        self.sayac = a.values

    def _u_torrent_removed_alert(self, a):
        k = anahtar(a.info_hashes)
        bekleyen = self._silinince.pop(k, None)
        if bekleyen:
            try:
                self._ekle(k, *bekleyen)
            except Hata as e:
                self.olaylar.append(("hata", "", str(e)))

    def _u_metadata_received_alert(self, a):
        k = self._bul(a.handle)
        if k in self.onizleme:
            self.olaylar.append(("ustveri", k, ""))
        elif k:
            self.yaz(k, "Torrent bilgisi eşlerden alındı")
            self._devam_iste(a.handle, True)

    def _u_torrent_finished_alert(self, a):
        k = self._bul(a.handle)
        r = self.kayit.get(k)
        if k in self.h and r is not None and not r.get("bitti"):
            self._biten[k] = time.monotonic()        # indirilen bayt sayacı saniyede bir işler: küçük torrentte şimdi 0 görünür

    def _bitenleri_isle(self, simdi):
        for k in [k for k, t in self._biten.items() if simdi - t >= 1.5]:
            del self._biten[k]
            if k not in self.h:
                continue
            h, r = self.h[k], self.kayit[k]
            st = self.durumlar[k] = h.status()
            if not st.is_finished:
                continue
            r["bitti"] = int(time.time())
            self._kayit_kirli = True
            if st.all_time_download:
                self.yaz(k, "İndirme tamamlandı")
                self.olaylar.append(("bitti", k, st.name))
                hedef = self.ayar["bitenKlasor"]
                if hedef and os.path.abspath(hedef) != os.path.abspath(st.save_path):
                    try:
                        os.makedirs(hedef, exist_ok=True)
                        self.tasi(k, hedef)
                    except (OSError, Hata) as e:
                        self.yaz(k, "Bitenler klasörüne taşınamadı: %s" % e, True)
            self._devam_iste(h, True)

    def _u_save_resume_data_alert(self, a):
        self._bekleyen_kayit -= 1
        k = self._bul(a.handle)
        if k in self.h:
            try:
                ayar_.yaz_atomik(self._dosya(k), lt.write_resume_data_buf(a.params))
            except OSError as e:
                self.yaz(k, "Kaydedilemedi: %s" % (e.strerror or e), True)

    def _u_save_resume_data_failed_alert(self, a):
        self._bekleyen_kayit -= 1

    def _sorun(self, a, metin):
        k = self._bul(a.handle)
        if k in self.h:
            self.yaz(k, metin, True)
            self.olaylar.append(("hata", k, metin))

    def _u_torrent_error_alert(self, a):
        self._sorun(a, "Hata: " + a.message().split(" ERROR: ")[-1])

    def _u_file_error_alert(self, a):
        k = self._bul(a.handle)
        if k in self.h:
            self.yaz(k, a.message(), True)

    def _u_storage_moved_alert(self, a):
        k = self._bul(a.handle)
        if k in self.h:
            self.yaz(k, "Dosyalar taşındı")
            self._devam_iste(a.handle, True)

    def _u_storage_moved_failed_alert(self, a):
        self._sorun(a, "Dosyalar taşınamadı. Hedefte aynı adlı dosya olabilir ya da disk dolu.")

    def _u_fastresume_rejected_alert(self, a):
        k = self._bul(a.handle)
        if k in self.h:
            self.yaz(k, "Dosyalar kayıtla uyuşmuyor, yeniden denetleniyor", True)

    def _u_torrent_checked_alert(self, a):
        k = self._bul(a.handle)
        if k in self.h:
            self.yaz(k, "Dosya denetimi bitti")

    def _u_hash_failed_alert(self, a):
        k = self._bul(a.handle)
        if k in self.h:
            self.yaz(k, "Bozuk parça atıldı (%d)" % a.piece_index, True)

    def _u_tracker_error_alert(self, a):
        k = self._bul(a.handle)
        if k in self.h:
            self.yaz(k, "İzleyici yanıt vermedi: %s (%s)" % (a.url, a.failure_reason() or hata_metni({"value": a.error.value(), "category": a.error.category().name()}) or "yanıt alınamadı"), True)

    def _u_tracker_warning_alert(self, a):
        k = self._bul(a.handle)
        if k in self.h:
            self.yaz(k, a.message())

    def _u_external_ip_alert(self, a):
        self.disIp = str(a.external_address)

    def _u_listen_succeeded_alert(self, a):
        self.dinleme = str(a.port)
        self.yaz("", "Dinleniyor: %s, port %d" % (a.address, a.port))

    def _u_listen_failed_alert(self, a):
        self.yaz("", "Port dinlenemedi: " + a.message(), True)

    def _u_portmap_alert(self, a):
        self.portDurum = "Açıldı (dış port %d)" % a.external_port
        self.yaz("", "Modemde port açıldı: %d" % a.external_port)

    def _u_portmap_error_alert(self, a):
        if not self.portDurum:
            self.portDurum = "Modem otomatik port açmıyor"

    # ── Görünüm verisi ──
    def durum(self, k):
        """(kod, metin): liste süzgeci kodu kullanır."""
        st, r = self.durumlar[k], self.kayit.get(k, {})
        b = int(st.flags)
        durgun, oto = b & int(F.paused), b & int(F.auto_managed)
        if st.errc.value():
            return "hata", st.errc.message()
        if st.moving_storage:
            return "denetim", "Taşınıyor"
        s = st.state
        S = lt.torrent_status.states
        if s in (S.checking_files, S.checking_resume_data):
            return "denetim", "Denetleniyor"
        if durgun:
            if oto:
                return "sirada", "Sırada"
            if st.is_finished:
                return "durdu", "Sınıra ulaştı" if r.get("sinirDurdu") else "Tamamlandı"
            return "durdu", "Duraklatıldı"
        if s == S.downloading_metadata:
            return "iniyor", "Bilgi alınıyor"
        if st.is_finished:
            return "paylasim", "Paylaşılıyor"
        if st.download_payload_rate:
            return "iniyor", "İndiriliyor"
        return "iniyor", "Eş aranıyor" if not st.num_peers else "Bekliyor"

    def kalan(self, st):
        """Kalan süre (sn); bilinmiyorsa -1."""
        eksik = st.total_wanted - st.total_wanted_done
        return eksik // st.download_payload_rate if eksik > 0 and st.download_payload_rate > 100 else -1

    def esler(self, k):
        P, l = lt.peer_info, []
        for p in self.h[k].get_peer_info():
            b, kaynak = int(p.flags), int(p.source)
            if b & int(P.connecting) or b & int(P.handshake):
                continue
            var = lambda f: bool(b & int(f))  # noqa: E731
            l.append({
                "id": "%s:%d" % p.ip, "ip": p.ip[0], "istemci": p.client.decode("utf-8", "replace") if isinstance(p.client, bytes) else str(p.client),
                "yuzde": p.progress, "ind": p.payload_down_speed, "yuk": p.payload_up_speed, "topInd": p.total_download, "topYuk": p.total_upload,
                "tohum": var(P.seed), "sifre": var(P.rc4_encrypted) or var(P.plaintext_encrypted), "gelen": not var(P.local_connection),
                "utp": var(P.utp_socket) if hasattr(P, "utp_socket") else bool(b & (1 << 17)),
                "iniyor": not var(P.remote_choked) and var(P.interesting), "veriyor": not var(P.choked) and var(P.remote_interested),
                "web": int(p.connection_type) != int(P.standard_bittorrent),
                "kaynak": "/".join(ad for f, ad in ((P.tracker, "İzleyici"), (P.dht, "DHT"), (P.pex, "PEX"), (P.lsd, "Yerel ağ"), (P.resume_data, "Kayıt")) if kaynak & int(f)) or "Gelen"})
        return l

    def izleyiciler(self, k):
        h, st = self.h[k], self.durumlar.get(k)
        b = int(st.flags) if st else 0
        ti = h.torrent_file()
        ozel = bool(ti and ti.priv())
        kaynak = collections.Counter()
        for p in h.get_peer_info():
            for f, ad in ((lt.peer_info.dht, "dht"), (lt.peer_info.pex, "pex"), (lt.peer_info.lsd, "lsd")):
                kaynak[ad] += bool(int(p.source) & int(f))
        a = self.ayar
        l = []
        for ad, url, acik in (("dht", "DHT", a["dht"] and not a["anonim"]), ("pex", "Eş değişimi (PEX)", a["pex"] and not b & int(F.disable_pex)),
                              ("lsd", "Yerel ağ", a["lsd"] and not a["anonim"])):
            l.append({"id": "*" + ad, "url": url, "kademe": -1, "durum": "Özel torrentte kapalı" if ozel else "Açık" if acik else "Kapalı",
                      "hata": False, "es": kaynak[ad], "tohum": -1, "inen": -1, "sonraki": 0, "sabit": True})
        simdi = time.time()
        for t in h.trackers():
            uc = [i for e in t["endpoints"] for i in e["info_hashes"]]
            iyi = [i for i in uc if not i["last_error"]["value"] and (i["start_sent"] or i["scrape_complete"] >= 0)]
            ileti = next((i["message"] for i in uc if i["message"]), "")
            hata = next((hata_metni(i["last_error"]) for i in uc if i["last_error"]["value"]), "")
            en = lambda ad: max([i[ad] for i in uc] or [-1])  # noqa: E731
            durum = "Soruluyor" if any(i["updating"] for i in uc) else "Çalışıyor" if t["verified"] or iyi else hata or "Henüz sorulmadı"
            sonraki = min([i["next_announce"] for i in uc if i["next_announce"] > simdi] or [0])
            l.append({"id": t["url"], "url": t["url"], "kademe": t["tier"], "durum": durum + (": " + ileti if ileti else ""), "hata": bool(hata) and not iyi,
                      "es": en("scrape_incomplete"), "tohum": en("scrape_complete"), "inen": en("scrape_downloaded"), "sonraki": int(max(0, sonraki - simdi)) if sonraki else 0, "sabit": False})
        return l

    def parcalar(self, k, kutu=1200):
        """Parça haritası: kutu başına (doluluk 0..100, inmekte mi, kaç eşte var). Çok parçalı torrentte kutular birleştirilir."""
        h = self.h[k]
        st = h.status(lt.status_flags_t.query_pieces)
        n = len(st.pieces)
        if not n:
            return {"sayi": 0, "var": 0, "kutular": [], "inen": [], "bulunur": [], "pay": 0}
        iniyor = {q["piece_index"] for q in h.get_download_queue()}
        bulunur = h.piece_availability() or [0] * n
        adet = min(n, kutu)
        dolu, aktif, kac = [], [], []
        for i in range(adet):
            a, b = i * n // adet, (i + 1) * n // adet
            dolu.append(100 * sum(st.pieces[a:b]) // (b - a))
            aktif.append(any(x in iniyor for x in range(a, b)))
            kac.append(min(bulunur[a:b] or [0]))
        return {"sayi": n, "var": st.num_pieces, "kutular": dolu, "inen": aktif, "bulunur": kac, "pay": -(-n // adet)}


def olustur(kaynak, hedef, izleyiciler="", aciklama="", ozel=False, parca=0, web="", bildir=None):
    """Dosya/klasörden .torrent. bildir(oran) → False dönerse iptal. Uzun sürer: ayrı iş parçacığında çağrılır."""
    kaynak = os.path.abspath(kaynak)
    fs = lt.file_storage()
    lt.add_files(fs, kaynak)
    if not fs.num_files() or not fs.total_size():
        raise Hata("Seçilen yerde paylaşılacak dosya yok.")
    t = lt.create_torrent(fs, int(parca))
    for kademe, u in enumerate(x for x in izleyiciler.split() if re.match(r"^(https?|udp|wss?)://[^/\s]+", x)):
        t.add_tracker(u, kademe)
    for u in web.split():
        if re.match(r"^https?://", u):
            t.add_url_seed(u)
    t.set_creator("Angora Torrent " + SURUM)
    if aciklama:
        t.set_comment(aciklama)
    t.set_priv(bool(ozel))
    n = t.num_pieces()

    def ilerle(i):
        if bildir and bildir((i + 1) / n) is False:
            raise InterruptedError
    lt.set_piece_hashes(t, os.path.dirname(kaynak), ilerle)
    veri = lt.bencode(t.generate())
    with open(hedef, "wb") as f:
        f.write(veri)
    return n
