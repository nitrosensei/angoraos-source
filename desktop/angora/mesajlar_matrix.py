"""Mesajlar: Matrix bağlantısı (uçtan uca şifreli). matrix-nio AsyncClient kendi iş parçacığında, kendi asyncio döngüsünde.

Hesap Sistem Ayarları → İnternet Hesapları'nda eklenir (pim_hesap): erişim belirteci Secret Service'te, cihaz kimliği
pim-hesaplar.json'da. Olm/Megolm anahtarları ~/.local/share/angora/mesajlar/<kullanıcı>/ altındaki SQLite deposunda;
deponun şifreleme anahtarı (pickle key) yine Secret Service'te durur.

Arayüz iş parçacığıyla tek yol: olay(tur, veri) geri çağrısı (Qt sinyali; kuyruklu bağlantı). Arayüzden gelen
istekler komut(eşyordam) ile döngüye gönderilir. Cihaz doğrulama (emoji karşılaştırma) henüz yok: iletiler
doğrulanmamış cihazlara da şifreli gönderilir (ignore_unverified_devices) — arayüz bunu açıkça söyler."""
import asyncio
import hashlib
import mimetypes
import os
import secrets
import threading
import time
import uuid

from . import gizli, pim_hesap

VERI = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "mesajlar")
ONBELLEK = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "angora", "mesajlar")
EN_BUYUK_ONIZLEME = 25 * 1024 * 1024      # bundan büyük medya kendiliğinden indirilmez
SIFRELEME = {"type": "m.room.encryption", "state_key": "", "content": {"algorithm": "m.megolm.v1.aes-sha2"}}


def _guvenli(m):
    return "".join(c if c.isalnum() or c in "-_." else "_" for c in m)


class MatrixHesap:
    def __init__(self, hesap, olay):
        self.hesap = hesap
        self.olay = olay                    # olay(tur, veri) — iş parçacığı güvenli (Qt sinyali)
        m = hesap.get("matrix") or {}
        self.sunucu = m.get("sunucu", "")
        self.ben = m.get("kullanici_kimligi", hesap.get("kullanici", ""))
        self.cihaz = m.get("cihaz", "")
        self.istemci = None
        self.dongu = None
        self.durum = "baglaniyor"           # baglaniyor | bagli | hata | cikis
        self.hata = ""
        self.zaman_cizelgesi = {}           # oda → [ileti]
        self.onceki = {}                    # oda → geçmiş için sayfa belirteci
        self.tepkiler = {}                  # oda → {hedef_olay: {anahtar: {gönderen: tepki_olayı}}}
        self.tepki_hedefi = {}              # tepki_olayı → (oda, hedef, anahtar, gönderen)
        self.ilk_yuklendi = set()
        self.bekleyen = {}                  # tx → (oda, geçici kimlik)
        self.duzeltmeler = {}               # oda → {hedef: (gönderen, yeni metin)} — hedefi henüz yüklenmemiş düzenlemeler
        self.silinenler = {}                # oda → {hedef} — hedefi henüz yüklenmemiş silmeler
        self._durdur = False
        self._is = None
        self.canli = False

    # ── Yaşam döngüsü ───────────────────────────────────────────
    def baslat(self):
        self._is = threading.Thread(target=self._calis, daemon=True, name="matrix-" + self.ben)
        self._is.start()

    def durdur(self):
        self._durdur = True
        if self.dongu and self.istemci:
            asyncio.run_coroutine_threadsafe(self._kapat(), self.dongu)

    async def _kapat(self):
        try:
            await self.istemci.close()
        finally:
            self.dongu.stop()

    def komut(self, es, geri=None):
        """Arayüz iş parçacığından: eşyordamı Matrix döngüsünde çalıştır; sonuç geri(sonuc) ile (Matrix iş parçacığında)."""
        if not self.dongu or not self.istemci:
            return False
        g = asyncio.run_coroutine_threadsafe(es, self.dongu)
        if geri:
            g.add_done_callback(lambda f: geri(None if f.exception() else f.result()))
        else:
            g.add_done_callback(lambda f: f.exception() and self._hata_bildir(f.exception()))
        return True

    def _hata_bildir(self, e):
        self.olay("hata", {"hesap": self.hesap["kimlik"], "ileti": _anlasilir(e)})

    def _durum(self, d, hata=""):
        self.durum, self.hata = d, hata
        self.olay("durum", {"hesap": self.hesap["kimlik"], "durum": d, "hata": hata, "ben": self.ben})

    def _calis(self):
        self.dongu = asyncio.new_event_loop()
        asyncio.set_event_loop(self.dongu)
        try:
            self.dongu.run_until_complete(self._ana())
        except Exception as e:      # ağ kopması sync_forever içinde yeniden denenir; buraya düşen kalıcı hatadır
            self._durum("hata", _anlasilir(e))
        finally:
            try:
                self.dongu.close()
            except Exception:
                pass

    async def _ana(self):
        import nio
        try:
            belirtec = (pim_hesap.sir(self.hesap) or {}).get("access_token", "")
            anahtar = gizli.oku("mesajlar-depo", self.ben)
            if not anahtar:
                anahtar = secrets.token_urlsafe(32)
                gizli.sakla("mesajlar-depo", self.ben, anahtar, f"AngoraOS Mesajlar: şifreleme deposu ({self.ben})")
        except gizli.GizliHata as e:
            self._durum("hata", str(e))
            return
        if not belirtec or not self.sunucu:
            self._durum("hata", "Hesap bilgileri eksik. Hesabı Sistem Ayarları'ndan yeniden ekleyin.")
            return
        depo = os.path.join(VERI, _guvenli(self.ben))
        os.makedirs(depo, mode=0o700, exist_ok=True)
        os.makedirs(os.path.join(ONBELLEK, "medya"), exist_ok=True)
        ayar = nio.AsyncClientConfig(store_sync_tokens=True, encryption_enabled=True, pickle_key=anahtar,
                                     max_timeout_retry_wait_time=30, request_timeout=60, max_timeouts=3)
        self.istemci = nio.AsyncClient(self.sunucu, self.ben, device_id=self.cihaz, store_path=depo, config=ayar)
        self.istemci.restore_login(self.ben, self.cihaz, belirtec)
        self.istemci.add_response_callback(self._sync, nio.SyncResponse)
        self.istemci.add_response_callback(self._sync_hatasi, nio.SyncError)
        self.istemci.add_to_device_callback(self._cihaz_olayi, (nio.KeyVerificationEvent,))
        while not self._durdur:
            try:
                ilk = await self.istemci.sync(timeout=0, full_state=True)
            except Exception:      # bağlantı yok, ad çözülemedi, zaman aşımı
                ilk = None
            if isinstance(ilk, nio.SyncResponse):
                break
            if getattr(ilk, "status_code", "") in ("M_UNKNOWN_TOKEN", "M_FORBIDDEN"):
                self._durum("cikis", "Oturum sona erdi. Hesabı Sistem Ayarları'ndan yeniden ekleyin.")
                return
            self._durum("hata", "Sunucuya ulaşılamıyor. Yeniden deneniyor…")
            await asyncio.sleep(15)
        if self._durdur:
            return
        self.canli = False
        await self.istemci.run_response_callbacks([ilk])     # ilk senkron: geçmiş, bildirim yok
        self.canli = True
        if self.istemci.should_upload_keys:
            await self.istemci.keys_upload()
        self._durum("bagli")
        self._odalari_bildir()
        while not self._durdur and self.durum != "cikis":
            try:
                await self.istemci.sync_forever(timeout=30000, full_state=False, loop_sleep_time=500)
            except Exception:      # ağ koptu: biraz bekleyip kaldığı yerden sürdür
                if self.durum != "cikis":
                    self._durum("hata", "Sunucuya ulaşılamıyor. Yeniden deneniyor…")
                await asyncio.sleep(15)

    async def _sync_hatasi(self, yanit):
        if getattr(yanit, "status_code", "") in ("M_UNKNOWN_TOKEN", "M_FORBIDDEN"):
            self._durum("cikis", "Oturum sona erdi. Hesabı Sistem Ayarları'ndan yeniden ekleyin.")
            self.istemci.stop_sync_forever()
        elif self.durum != "hata":
            self._durum("hata", "Sunucuya ulaşılamıyor. Yeniden deneniyor…")

    def _cihaz_olayi(self, _olay):
        # Başka bir cihaz doğrulama başlattı: arayüz dürüstçe "bu sürümde desteklenmiyor" der
        self.olay("dogrulama", {"hesap": self.hesap["kimlik"]})

    # ── Senkron yanıtı ──────────────────────────────────────────
    async def _sync(self, yanit):
        import nio
        if self.durum != "bagli" and self.canli:
            self._durum("bagli")
        degisen = set()
        for oda_kimligi, bilgi in yanit.rooms.join.items():
            if oda_kimligi not in self.onceki and bilgi.timeline.prev_batch:
                self.onceki[oda_kimligi] = bilgi.timeline.prev_batch
            yeni = []
            for e in bilgi.timeline.events:
                i = self._ileti(oda_kimligi, e)
                if i:
                    yeni.append(i)
            if yeni:
                self._ekle(oda_kimligi, yeni, sona=True, canli=self.canli)
            degisen.add(oda_kimligi)
            for e in bilgi.ephemeral:
                if isinstance(e, nio.TypingNoticeEvent):
                    oda = self.istemci.rooms.get(oda_kimligi)
                    adlar = [oda.user_name(u) or u for u in e.users if u != self.ben] if oda else []
                    self.olay("yaziyor", {"oda": oda_kimligi, "adlar": adlar})
                elif isinstance(e, nio.ReceiptEvent):
                    self.olay("okundu", {"oda": oda_kimligi, "okunan": self.okunma(oda_kimligi)})
        for oda_kimligi in yanit.rooms.leave:
            self.zaman_cizelgesi.pop(oda_kimligi, None)
            degisen.add(oda_kimligi)
        if yanit.rooms.invite or yanit.rooms.leave or degisen:
            self._odalari_bildir()
        if self.canli and yanit.rooms.invite:
            self.olay("davet", {"hesap": self.hesap["kimlik"], "davetler": self.davetler()})

    def _ileti(self, oda_kimligi, e, gecmis=False):
        """nio olayı → arayüz iletisi (dict) ya da None. Tepkiler ve geri çekmeler burada işlenir."""
        import nio
        if isinstance(e, nio.ReactionEvent):
            self._tepki_ekle(oda_kimligi, e.reacts_to, e.key, e.sender, e.event_id, gecmis)
            return None
        if isinstance(e, nio.RedactionEvent):
            if e.redacts in self.tepki_hedefi:
                o, hedef, k, g = self.tepki_hedefi.pop(e.redacts)
                self.tepkiler.get(o, {}).get(hedef, {}).get(k, {}).pop(g, None)
                self.olay("tepki", {"oda": o, "hedef": hedef, "tepkiler": self.tepki_ozeti(o, hedef)})
            elif not self._silindi_isaretle(oda_kimligi, e.redacts):
                self.silinenler.setdefault(oda_kimligi, set()).add(e.redacts)
            return None
        ben = e.sender == self.ben
        oda = self.istemci.rooms.get(oda_kimligi)
        icerik = e.source.get("content") or {}
        iliski = icerik.get("m.relates_to") or {}
        if iliski.get("rel_type") == "m.replace" and isinstance(e, (nio.RoomMessageText, nio.RoomMessageNotice,
                                                                     nio.RoomMessageEmote, nio.RedactedEvent)):
            # Düzenleme: yeni baloncuk değil, hedef iletinin metni değişir (yalnız kendi sahibinin düzenlemesi geçerli)
            if not isinstance(e, nio.RedactedEvent):
                yeni = (icerik.get("m.new_content") or {}).get("body")
                if isinstance(yeni, str) and not self._duzeltme_uygula(oda_kimligi, iliski.get("event_id", ""), e.sender, yeni):
                    self.duzeltmeler.setdefault(oda_kimligi, {})[iliski.get("event_id", "")] = (e.sender, yeni)
            return None
        tx = (e.source.get("unsigned") or {}).get("transaction_id", "")
        i = {"kimlik": e.event_id, "ben": ben, "gonderenKimlik": e.sender,
             "gonderen": (oda.user_name(e.sender) if oda else "") or e.sender, "zaman": e.server_timestamp,
             "kanal": "matrix", "durum": "gonderildi" if ben else "", "tur": "metin", "metin": "", "dosya": "",
             "dosyaAd": "", "boyut": 0, "en": 0, "boy": 0, "sure": 0, "tx": tx, "tepkiler": [], "ses": False,
             "yanit": {}, "duzenlendi": False}
        if isinstance(e, nio.RedactedEvent):
            if e.type not in ("m.room.message", "m.room.encrypted", "m.sticker"):
                return None
            i.update(tur="silindi", durum="")
            return i
        if e.event_id in self.silinenler.get(oda_kimligi, ()):
            self.silinenler[oda_kimligi].discard(e.event_id)
            i.update(tur="silindi", durum="")
            return i
        if isinstance(e, (nio.RoomMessageText, nio.RoomMessageNotice, nio.RoomMessageEmote)):
            i["metin"] = e.body if not isinstance(e, nio.RoomMessageEmote) else "* " + i["gonderen"] + " " + e.body
            hedef = (iliski.get("m.in_reply_to") or {}).get("event_id")
            if hedef:
                i["metin"] = yanit_govdesi(e.body)
                i["yanit"] = self._alinti(oda_kimligi, hedef, e.body)
            bekleyen = self.duzeltmeler.get(oda_kimligi, {}).pop(e.event_id, None)
            if bekleyen and bekleyen[0] == e.sender:
                i.update(metin=bekleyen[1], duzenlendi=True)
            return i
        if isinstance(e, (nio.RoomMessageMedia, nio.RoomEncryptedMedia)):
            c = e.source.get("content") or {}
            bilgi = c.get("info") or {}
            tur = {"m.image": "resim", "m.audio": "ses", "m.video": "video"}.get(c.get("msgtype"), "dosya")
            i.update(tur=tur, dosyaAd=c.get("body") or "dosya", boyut=int(bilgi.get("size") or 0),
                     en=int(bilgi.get("w") or 0), boy=int(bilgi.get("h") or 0), sure=int(bilgi.get("duration") or 0),
                     ses="org.matrix.msc3245.voice" in c or "org.matrix.msc1767.audio" in c)
            if tur == "resim" or tur == "ses" or (tur == "video" and i["boyut"] and i["boyut"] < EN_BUYUK_ONIZLEME):
                yol = self._medya_yolu(e)
                if os.path.exists(yol):
                    i["dosya"] = yol
                elif not i["boyut"] or i["boyut"] < EN_BUYUK_ONIZLEME:
                    asyncio.ensure_future(self._medya_indir(oda_kimligi, e, yol))
            return i
        if isinstance(e, nio.MegolmEvent):
            i.update(tur="sifreli", metin="Bu ileti çözülemedi. Anahtar diğer cihazınızdan geldiğinde görünecek.")
            asyncio.ensure_future(self._anahtar_iste(e))
            return i
        if isinstance(e, nio.RoomMemberEvent):
            ad = (e.content or {}).get("displayname") or e.state_key
            uyelik = (e.content or {}).get("membership")
            onceki = (e.prev_content or {}).get("membership") if e.prev_content else None
            metin = {"join": f"{ad} sohbete katıldı" if onceki != "join" else "",
                     "leave": f"{ad} sohbetten ayrıldı", "invite": f"{ad} davet edildi", "ban": f"{ad} engellendi"}.get(uyelik, "")
            if not metin:
                return None
            i.update(tur="bilgi", metin=metin, durum="")
            return i
        if isinstance(e, nio.RoomEncryptionEvent):
            i.update(tur="bilgi", metin="İletiler uçtan uca şifreleniyor", durum="")
            return i
        if isinstance(e, nio.RoomNameEvent):
            i.update(tur="bilgi", metin=f"{i['gonderen']} sohbetin adını “{e.name}” yaptı", durum="")
            return i
        return None

    def _ekle(self, oda_kimligi, iletiler, sona, canli=False):
        liste = self.zaman_cizelgesi.setdefault(oda_kimligi, [])
        var = {x["kimlik"] for x in liste}
        temiz = []
        for i in iletiler:
            if i["kimlik"] in var:
                continue
            if i.get("tx") and i["tx"] in self.bekleyen:   # kendi gönderdiğimizin sunucudan dönüşü
                _, gecici = self.bekleyen.pop(i["tx"])
                for x in liste:
                    if x["kimlik"] == gecici:
                        x.update(i)
                        self.olay("guncelle", {"oda": oda_kimligi, "gecici": gecici, "ileti": dict(x)})
                        break
                continue
            i["tepkiler"] = self.tepki_ozeti(oda_kimligi, i["kimlik"])
            temiz.append(i)
        if not temiz:
            return
        if sona:
            liste.extend(temiz)
        else:
            liste[:0] = temiz
        # Alıntıladığı ileti şimdi yüklendiyse alıntı kutusunu gerçek içerikle tamamla
        gelen = {i["kimlik"]: i for i in temiz}
        for x in liste:
            y = x.get("yanit") or {}
            if y.get("eksik") and y.get("kimlik") in gelen:
                x["yanit"] = alinti_ozeti(gelen[y["kimlik"]])
                if x not in temiz:
                    self.olay("guncelle", {"oda": oda_kimligi, "gecici": x["kimlik"], "ileti": dict(x)})
        self.olay("iletiler", {"oda": oda_kimligi, "iletiler": temiz, "sona": sona, "canli": canli})

    # ── Yanıt, düzenleme, silme (alma tarafı) ───────────────────
    def _alinti(self, oda_kimligi, hedef, govde):
        """Yanıtlanan iletinin özeti. Hedef henüz yüklenmemişse gövdedeki '> <@kişi> …' yedeğinden çıkarılır."""
        x = next((y for y in self.zaman_cizelgesi.get(oda_kimligi, []) if y["kimlik"] == hedef), None)
        if x:
            return alinti_ozeti(x)
        satirlar = [s[2:] if s.startswith("> ") else s[1:] for s in (govde or "").split("\n") if s.startswith(">")]
        kim, metin = "", "\n".join(satirlar).strip()
        if satirlar and satirlar[0].startswith("<") and ">" in satirlar[0]:
            kim = satirlar[0][1:satirlar[0].index(">")].lstrip("* ")
            metin = "\n".join([satirlar[0][satirlar[0].index(">") + 1:].strip()] + satirlar[1:]).strip()
        oda = self.istemci.rooms.get(oda_kimligi) if self.istemci else None
        ad = ((oda.user_name(kim) if oda and kim else "") or kim)
        return {"kimlik": hedef, "gonderen": ad, "gonderenKimlik": kim, "ben": kim == self.ben, "metin": metin[:300],
                "tur": "metin", "eksik": True}

    def _yanitlayanlari_guncelle(self, oda_kimligi, x):
        for y in self.zaman_cizelgesi.get(oda_kimligi, []):
            if (y.get("yanit") or {}).get("kimlik") == x["kimlik"]:
                y["yanit"] = alinti_ozeti(x)
                self.olay("guncelle", {"oda": oda_kimligi, "gecici": y["kimlik"], "ileti": dict(y)})

    def _duzeltme_uygula(self, oda_kimligi, hedef, gonderen, metin):
        x = next((y for y in self.zaman_cizelgesi.get(oda_kimligi, []) if y["kimlik"] == hedef), None)
        if not x:
            return False
        if x["gonderenKimlik"] == gonderen and x["tur"] == "metin":
            x.update(metin=metin, duzenlendi=True)
            self.olay("guncelle", {"oda": oda_kimligi, "gecici": hedef, "ileti": dict(x)})
            self._yanitlayanlari_guncelle(oda_kimligi, x)
        return True

    def _silindi_isaretle(self, oda_kimligi, hedef):
        x = next((y for y in self.zaman_cizelgesi.get(oda_kimligi, []) if y["kimlik"] == hedef), None)
        if not x:
            return False
        if x["tur"] != "bilgi":
            x.update(tur="silindi", metin="", dosya="", dosyaAd="", boyut=0, durum="", tepkiler=[], yanit={},
                     duzenlendi=False, ses=False)
            self.olay("guncelle", {"oda": oda_kimligi, "gecici": hedef, "ileti": dict(x)})
            self._yanitlayanlari_guncelle(oda_kimligi, x)
        return True

    def silme_yetkisi(self, oda_kimligi, ileti):
        """Kendi iletisi ya da odada başkalarının iletisini silme yetkisi (güç düzeyi) varsa True."""
        if ileti.get("gonderenKimlik") == self.ben:
            return True
        oda = self.istemci.rooms.get(oda_kimligi) if self.istemci else None
        try:
            return bool(oda and oda.power_levels.can_user_redact(self.ben))
        except Exception:
            return False

    # ── Tepkiler ve okunma ──────────────────────────────────────
    def _tepki_ekle(self, oda, hedef, anahtar, gonderen, olay_kimligi, gecmis=False):
        self.tepkiler.setdefault(oda, {}).setdefault(hedef, {}).setdefault(anahtar, {})[gonderen] = olay_kimligi
        self.tepki_hedefi[olay_kimligi] = (oda, hedef, anahtar, gonderen)
        self.olay("tepki", {"oda": oda, "hedef": hedef, "tepkiler": self.tepki_ozeti(oda, hedef)})

    def tepki_ozeti(self, oda, hedef):
        t = self.tepkiler.get(oda, {}).get(hedef, {})
        return [{"anahtar": k, "sayi": len(g), "benim": self.ben in g} for k, g in t.items() if g]

    def okunma(self, oda_kimligi):
        """Diğer üyelerin okuduğu en son iletim: {kimlik, zaman} (iMessage'daki 'Okundu 14:02')."""
        oda = self.istemci.rooms.get(oda_kimligi) if self.istemci else None
        if not oda:
            return {}
        liste = self.zaman_cizelgesi.get(oda_kimligi, [])
        sira = {x["kimlik"]: n for n, x in enumerate(liste)}
        en = None
        for kullanici, r in (oda.read_receipts or {}).items():
            if kullanici == self.ben:
                continue
            n = sira.get(r.event_id)
            if n is not None and (en is None or n > en[0]):
                en = (n, r.timestamp)
        if en is None:
            return {}
        return {"kimlik": liste[en[0]]["kimlik"], "zaman": en[1], "sira": en[0]}

    # ── Odalar ──────────────────────────────────────────────────
    def _odalari_bildir(self):
        self.olay("odalar", {"hesap": self.hesap["kimlik"], "odalar": self.odalar(),
                             "davetler": self.davetler()})

    def odalar(self):
        l = []
        for oda in list(self.istemci.rooms.values()):
            son = next((x for x in reversed(self.zaman_cizelgesi.get(oda.room_id, [])) if x["tur"] != "bilgi"), None)
            diger = [u for u in oda.users if u != self.ben]
            dm = oda.member_count <= 2 and not oda.is_named
            avatar_mxc = oda.room_avatar_url or (oda.avatar_url(diger[0]) if dm and diger else None)
            l.append({"oda": oda.room_id, "ad": oda.display_name or oda.room_id, "dm": dm, "sifreli": oda.encrypted,
                      "uyeSayisi": oda.member_count, "karsi": diger[0] if dm and diger else "",
                      "okunmamis": int(oda.unread_notifications or 0), "son": son, "avatar": self._avatar(avatar_mxc)})
        return l

    def davetler(self):
        return [{"oda": o.room_id, "ad": o.display_name or o.room_id,
                 "davetEden": next((o.user_name(u) or u for u in o.invited_users if u != self.ben), "")}
                for o in list(self.istemci.invited_rooms.values())]

    def _avatar(self, mxc):
        if not mxc or not mxc.startswith("mxc://"):
            return ""
        yol = os.path.join(ONBELLEK, "avatar", hashlib.sha1(mxc.encode()).hexdigest() + ".png")
        if os.path.exists(yol):
            return yol
        asyncio.ensure_future(self._avatar_indir(mxc, yol))
        return ""

    async def _avatar_indir(self, mxc, yol):
        import nio
        sunucu, kimlik = mxc[6:].split("/", 1)
        r = await self.istemci.thumbnail(sunucu, kimlik, 96, 96, nio.ResizingMethod.crop)
        if isinstance(r, nio.ThumbnailResponse):
            os.makedirs(os.path.dirname(yol), exist_ok=True)
            with open(yol, "wb") as f:
                f.write(r.body)
            self._odalari_bildir()

    # ── Medya ───────────────────────────────────────────────────
    def _medya_yolu(self, e):
        c = e.source.get("content") or {}
        mxc = (c.get("file") or {}).get("url") or c.get("url") or ""
        uz = os.path.splitext(c.get("body") or "")[1][:8] or mimetypes.guess_extension((c.get("info") or {}).get("mimetype") or "") or ""
        return os.path.join(ONBELLEK, "medya", hashlib.sha1(mxc.encode()).hexdigest() + uz)

    async def _medya_indir(self, oda_kimligi, e, yol, hedef=None):
        import nio
        from nio.crypto import decrypt_attachment
        c = e.source.get("content") or {}
        dosya = c.get("file")
        mxc = (dosya or {}).get("url") or c.get("url") or ""
        if not mxc.startswith("mxc://"):
            return
        sunucu, kimlik = mxc[6:].split("/", 1)
        r = await self.istemci.download(server_name=sunucu, media_id=kimlik)
        if not isinstance(r, nio.DownloadResponse):
            return
        veri = r.body
        if dosya:
            veri = decrypt_attachment(veri, dosya["key"]["k"], dosya["hashes"]["sha256"], dosya["iv"])
        hedef = hedef or yol
        os.makedirs(os.path.dirname(hedef), exist_ok=True)
        with open(hedef + ".yeni", "wb") as f:
            f.write(veri)
        os.replace(hedef + ".yeni", hedef)
        for x in self.zaman_cizelgesi.get(oda_kimligi, []):
            if x["kimlik"] == e.event_id:
                x["dosya"] = yol if hedef == yol else x["dosya"]
                self.olay("guncelle", {"oda": oda_kimligi, "gecici": e.event_id, "ileti": dict(x)})
        if hedef != yol:
            self.olay("indirildi", {"yol": hedef})

    async def kaydet(self, oda_kimligi, olay_kimligi, hedef):
        """Dosyayı (gerekirse çözerek) hedefe indirir."""
        import nio
        r = await self.istemci.room_get_event(oda_kimligi, olay_kimligi)
        if not isinstance(r, nio.RoomGetEventResponse):
            raise RuntimeError("Dosya bulunamadı.")
        e = r.event
        if isinstance(e, nio.MegolmEvent):
            e = self.istemci.decrypt_event(e)
        await self._medya_indir(oda_kimligi, e, self._medya_yolu(e), hedef)

    async def _anahtar_iste(self, e):
        try:
            await self.istemci.request_room_key(e)
        except Exception:       # zaten istenmiş olabilir
            pass

    # ── Geçmiş ──────────────────────────────────────────────────
    async def gecmis(self, oda_kimligi, adet=40):
        import nio
        bas = self.onceki.get(oda_kimligi)
        if bas is None and oda_kimligi in self.ilk_yuklendi:
            return
        r = await self.istemci.room_messages(oda_kimligi, start=bas or "", limit=adet)
        self.ilk_yuklendi.add(oda_kimligi)
        if not isinstance(r, nio.RoomMessagesResponse):
            return
        self.onceki[oda_kimligi] = r.end if r.chunk else None
        iletiler = []
        for e in r.chunk:          # en yeniden eskiye
            if isinstance(e, nio.MegolmEvent):
                try:
                    e = self.istemci.decrypt_event(e)
                except Exception:
                    pass
            i = self._ileti(oda_kimligi, e, gecmis=True)
            if i:
                iletiler.append(i)
        iletiler.reverse()
        self._ekle(oda_kimligi, iletiler, sona=False)
        self.olay("gecmisBitti", {"oda": oda_kimligi, "dahaVar": self.onceki.get(oda_kimligi) is not None,
                                  "okunan": self.okunma(oda_kimligi)})

    # ── Gönderme ────────────────────────────────────────────────
    def _gecici(self, oda_kimligi, **alan):
        tx = uuid.uuid4().hex
        gecici = "tx:" + tx
        i = {"kimlik": gecici, "ben": True, "gonderenKimlik": self.ben, "gonderen": "", "zaman": int(time.time() * 1000),
             "kanal": "matrix", "durum": "gonderiliyor", "tur": "metin", "metin": "", "dosya": "", "dosyaAd": "", "boyut": 0,
             "en": 0, "boy": 0, "sure": 0, "tx": tx, "tepkiler": [], "ses": False, "yanit": {}, "duzenlendi": False}
        i.update(alan)
        self.bekleyen[tx] = (oda_kimligi, gecici)
        self.zaman_cizelgesi.setdefault(oda_kimligi, []).append(i)
        self.olay("iletiler", {"oda": oda_kimligi, "iletiler": [dict(i)], "sona": True})
        return tx, gecici

    async def _gonder(self, oda_kimligi, icerik, tx, gecici, tur="m.room.message"):
        import nio
        r = await self.istemci.room_send(oda_kimligi, tur, icerik, tx_id=tx, ignore_unverified_devices=True)
        liste = self.zaman_cizelgesi.get(oda_kimligi, [])
        for x in liste:
            if x["kimlik"] == gecici:
                if isinstance(r, nio.RoomSendResponse):
                    self.olay("gitti", {"oda": oda_kimligi})
                    self.bekleyen.pop(tx, None)
                    if any(y["kimlik"] == r.event_id for y in liste):     # senkron önce geldi
                        liste.remove(x)
                        self.olay("silindi", {"oda": oda_kimligi, "kimlik": gecici})
                        return
                    x.update(kimlik=r.event_id, durum="gonderildi")
                else:
                    x["durum"] = "hata"
                self.olay("guncelle", {"oda": oda_kimligi, "gecici": gecici, "ileti": dict(x)})
                return

    async def metin_gonder(self, oda_kimligi, metin, yanit=""):
        """yanit: yanıtlanan iletinin kimliği (m.in_reply_to + eski istemciler için '> ' yedek gövde)."""
        icerik = {"msgtype": "m.text", "body": metin}
        alinti = {}
        hedef = next((y for y in self.zaman_cizelgesi.get(oda_kimligi, []) if y["kimlik"] == yanit), None) if yanit else None
        if hedef:
            alinti = alinti_ozeti(hedef)
            icerik = yanit_icerigi(oda_kimligi, hedef, metin)
        tx, gecici = self._gecici(oda_kimligi, metin=metin, yanit=alinti)
        await self._gonder(oda_kimligi, icerik, tx, gecici)

    async def duzenle(self, oda_kimligi, hedef, metin):
        """Kendi metin iletisini düzenler (m.replace). Arayüz hemen güncellenir; sunucu reddederse geri alınır."""
        import nio
        x = next((y for y in self.zaman_cizelgesi.get(oda_kimligi, []) if y["kimlik"] == hedef), None)
        if not x or x["gonderenKimlik"] != self.ben or x["tur"] != "metin" or hedef.startswith("tx:"):
            return
        if x["metin"] == metin:
            return
        eski, eski_d = x["metin"], x.get("duzenlendi", False)
        icerik = {"msgtype": "m.text", "body": "* " + metin, "m.new_content": {"msgtype": "m.text", "body": metin},
                  "m.relates_to": {"rel_type": "m.replace", "event_id": hedef}}
        self._duzeltme_uygula(oda_kimligi, hedef, self.ben, metin)
        r = await self.istemci.room_send(oda_kimligi, "m.room.message", icerik, ignore_unverified_devices=True)
        if not isinstance(r, nio.RoomSendResponse):
            x.update(metin=eski, duzenlendi=eski_d)
            self.olay("guncelle", {"oda": oda_kimligi, "gecici": hedef, "ileti": dict(x)})
            raise RuntimeError("İleti düzenlenemedi. " + (getattr(r, "message", "") or ""))

    async def sil(self, oda_kimligi, hedef):
        """İletiyi herkes için siler (redaction). Gönderilemeyen yerel ileti yalnız listeden kaldırılır."""
        import nio
        liste = self.zaman_cizelgesi.get(oda_kimligi, [])
        x = next((y for y in liste if y["kimlik"] == hedef), None)
        if not x:
            return
        if hedef.startswith("tx:"):
            if x["durum"] == "hata":
                liste.remove(x)
                self.olay("silindi", {"oda": oda_kimligi, "kimlik": hedef})
            return
        if not self.silme_yetkisi(oda_kimligi, x):
            raise RuntimeError("Bu iletiyi silme yetkiniz yok.")
        r = await self.istemci.room_redact(oda_kimligi, hedef)
        if not isinstance(r, nio.RoomRedactResponse):
            raise RuntimeError("İleti silinemedi. " + (getattr(r, "message", "") or ""))
        self._silindi_isaretle(oda_kimligi, hedef)

    async def yeniden_gonder(self, oda_kimligi, gecici):
        liste = self.zaman_cizelgesi.get(oda_kimligi, [])
        x = next((y for y in liste if y["kimlik"] == gecici), None)
        if not x or x["tur"] != "metin":
            return
        liste.remove(x)
        self.olay("silindi", {"oda": oda_kimligi, "kimlik": gecici})
        await self.metin_gonder(oda_kimligi, x["metin"])

    async def dosya_gonder(self, oda_kimligi, yol, ses=False, sure=0):
        import nio
        oda = self.istemci.rooms.get(oda_kimligi)
        ad = os.path.basename(yol)
        tur_mime = mimetypes.guess_type(yol)[0] or ("audio/ogg" if ses else "application/octet-stream")
        boyut = os.path.getsize(yol)
        msgtype = "m.image" if tur_mime.startswith("image/") else "m.audio" if tur_mime.startswith("audio/") else \
            "m.video" if tur_mime.startswith("video/") else "m.file"
        bilgi = {"mimetype": tur_mime, "size": boyut}
        en = boy = 0
        if msgtype == "m.image":
            from PySide6.QtGui import QImageReader
            o = QImageReader(yol).size()
            en, boy = max(0, o.width()), max(0, o.height())
            if en and boy:
                bilgi.update(w=en, h=boy)
        if sure:
            bilgi["duration"] = int(sure)
        tur = {"m.image": "resim", "m.audio": "ses", "m.video": "video"}.get(msgtype, "dosya")
        tx, gecici = self._gecici(oda_kimligi, tur=tur, dosya=yol if tur in ("resim", "ses", "video") else "",
                                  dosyaAd=ad, boyut=boyut, en=en, boy=boy, sure=int(sure), ses=ses)
        sifreli = bool(oda and oda.encrypted)
        with open(yol, "rb") as f:
            r, anahtarlar = await self.istemci.upload(f, content_type=tur_mime, filename=ad, encrypt=sifreli, filesize=boyut)
        if not isinstance(r, nio.UploadResponse):
            for x in self.zaman_cizelgesi.get(oda_kimligi, []):
                if x["kimlik"] == gecici:
                    x["durum"] = "hata"
                    self.olay("guncelle", {"oda": oda_kimligi, "gecici": gecici, "ileti": dict(x)})
            return
        icerik = {"msgtype": msgtype, "body": ad, "info": bilgi}
        if sifreli:
            icerik["file"] = dict(anahtarlar, url=r.content_uri)
        else:
            icerik["url"] = r.content_uri
        if ses:
            icerik["org.matrix.msc3245.voice"] = {}
            icerik["org.matrix.msc1767.audio"] = {"duration": int(sure)}
        # Önbelleğe koy ki kendi gönderdiğimiz resim/ses yeniden indirilmesin
        try:
            import shutil
            hedef = os.path.join(ONBELLEK, "medya", hashlib.sha1(r.content_uri.encode()).hexdigest()
                                 + (os.path.splitext(ad)[1][:8]))
            shutil.copyfile(yol, hedef)
        except OSError:
            pass
        await self._gonder(oda_kimligi, icerik, tx, gecici)

    async def tepki(self, oda_kimligi, hedef, anahtar):
        """Aynı tepki varsa geri alınır (iMessage Tapback gibi), yoksa eklenir."""
        mevcut = self.tepkiler.get(oda_kimligi, {}).get(hedef, {}).get(anahtar, {}).get(self.ben)
        if mevcut:
            await self.istemci.room_redact(oda_kimligi, mevcut)
            return
        await self.istemci.room_send(oda_kimligi, "m.reaction", {"m.relates_to": {
            "rel_type": "m.annotation", "event_id": hedef, "key": anahtar}}, ignore_unverified_devices=True)

    async def okundu(self, oda_kimligi):
        liste = self.zaman_cizelgesi.get(oda_kimligi, [])
        son = next((x["kimlik"] for x in reversed(liste) if not x["kimlik"].startswith("tx:")), None)
        if son:
            await self.istemci.room_read_markers(oda_kimligi, son, son)

    async def yaziyor(self, oda_kimligi, durum):
        await self.istemci.room_typing(oda_kimligi, typing_state=durum, timeout=6000)

    async def katil(self, oda_kimligi):
        await self.istemci.join(oda_kimligi)

    async def reddet(self, oda_kimligi):
        await self.istemci.room_leave(oda_kimligi)

    async def sohbetten_cik(self, oda_kimligi):
        await self.istemci.room_leave(oda_kimligi)
        await self.istemci.room_forget(oda_kimligi)

    async def dm_bul_ya_da_ac(self, kullanici):
        """Varsa o kişiyle olan doğrudan sohbet, yoksa yeni şifreli doğrudan sohbet. Oda kimliği döner."""
        import nio
        for oda in self.istemci.rooms.values():
            if oda.member_count <= 2 and kullanici in oda.users and not oda.is_named:
                return oda.room_id
        p = await self.istemci.get_profile(kullanici)
        if isinstance(p, nio.ProfileGetError) and getattr(p, "status_code", "") == "M_NOT_FOUND":
            raise RuntimeError(f"{kullanici} adında bir Matrix kullanıcısı bulunamadı.")
        r = await self.istemci.room_create(is_direct=True, invite=[kullanici], preset=nio.RoomPreset.trusted_private_chat,
                                           initial_state=[SIFRELEME])
        if not isinstance(r, nio.RoomCreateResponse):
            raise RuntimeError(getattr(r, "message", "") or "Sohbet açılamadı.")
        # m.direct hesap verisi: diğer Matrix uygulamaları da bunu doğrudan sohbet olarak görsün
        try:
            v = await self._hesap_verisi("m.direct")
            v.setdefault(kullanici, [])
            if r.room_id not in v[kullanici]:
                v[kullanici].append(r.room_id)
            await self._hesap_verisi_yaz("m.direct", v)
        except Exception:
            pass
        return r.room_id

    async def grup_ac(self, kullanicilar, ad=""):
        """Birden çok kişiyle yeni şifreli grup sohbeti. Oda kimliği döner."""
        import nio
        yok = []
        for k in kullanicilar:
            p = await self.istemci.get_profile(k)
            if isinstance(p, nio.ProfileGetError) and getattr(p, "status_code", "") == "M_NOT_FOUND":
                yok.append(k)
        if yok:
            raise RuntimeError(("Bu Matrix kullanıcısı bulunamadı: " if len(yok) == 1 else "Bu Matrix kullanıcıları bulunamadı: ")
                               + ", ".join(yok))
        r = await self.istemci.room_create(invite=list(kullanicilar), name=(ad or None),
                                           preset=nio.RoomPreset.private_chat, initial_state=[SIFRELEME])
        if not isinstance(r, nio.RoomCreateResponse):
            raise RuntimeError(getattr(r, "message", "") or "Grup oluşturulamadı.")
        return r.room_id

    async def _hesap_verisi(self, tur):
        import urllib.parse
        yol = f"/_matrix/client/v3/user/{urllib.parse.quote(self.ben)}/account_data/{tur}"
        r = await self.istemci.send("GET", yol, headers={"Authorization": "Bearer " + self.istemci.access_token})
        return (await r.json()) if r.status == 200 else {}

    async def _hesap_verisi_yaz(self, tur, veri):
        import json
        import urllib.parse
        yol = f"/_matrix/client/v3/user/{urllib.parse.quote(self.ben)}/account_data/{tur}"
        await self.istemci.send("PUT", yol, json.dumps(veri), headers={"Authorization": "Bearer " + self.istemci.access_token,
                                                                        "Content-Type": "application/json"})


def yanit_govdesi(govde):
    """Yanıt iletisinin gövdesinden baştaki '> ' alıntı yedeğini atar, yalnız asıl metni döndürür."""
    satirlar = (govde or "").split("\n")
    n = 0
    while n < len(satirlar) and satirlar[n].startswith(">"):
        n += 1
    if n == 0:
        return govde
    return "\n".join(satirlar[n:]).strip()


def alinti_ozeti(x):
    """Baloncuğun üstündeki alıntı kutusu için yanıtlanan iletinin kısa özeti."""
    tur = x.get("tur", "metin")
    metin = {"resim": "Fotoğraf", "video": "Video", "dosya": "Dosya: " + (x.get("dosyaAd") or ""),
             "ses": "Sesli mesaj" if x.get("ses") else "Ses", "sifreli": "Şifreli ileti",
             "silindi": "Bu ileti silindi"}.get(tur, x.get("metin") or "")
    return {"kimlik": x["kimlik"], "gonderen": x.get("gonderen") or x.get("gonderenKimlik", ""),
            "gonderenKimlik": x.get("gonderenKimlik", ""), "ben": bool(x.get("ben")), "metin": metin[:300], "tur": tur,
            "eksik": False}


def yanit_icerigi(oda_kimligi, hedef, metin):
    """m.in_reply_to ilişkili ileti içeriği; eski istemciler için düz ve HTML alıntı yedeği (Matrix yanıt biçimi)."""
    import html
    ozet = alinti_ozeti(hedef)
    kim = hedef.get("gonderenKimlik", "")
    satirlar = (ozet["metin"] or "").split("\n")
    yedek = "\n".join([f"> <{kim}> {satirlar[0]}"] + ["> " + s for s in satirlar[1:]])
    bag = f"https://matrix.to/#/{oda_kimligi}/{hedef['kimlik']}"
    html_govde = (f'<mx-reply><blockquote><a href="{html.escape(bag)}">Yanıt olarak</a> '
                  f'<a href="https://matrix.to/#/{html.escape(kim)}">{html.escape(kim)}</a><br>'
                  + html.escape(ozet["metin"]).replace("\n", "<br>") + "</blockquote></mx-reply>"
                  + html.escape(metin).replace("\n", "<br>"))
    return {"msgtype": "m.text", "body": yedek + "\n\n" + metin, "format": "org.matrix.custom.html",
            "formatted_body": html_govde, "m.relates_to": {"m.in_reply_to": {"event_id": hedef["kimlik"]}}}


def _anlasilir(e):
    m = str(e) or e.__class__.__name__
    if "Cannot connect" in m or "ClientConnector" in m or "Timeout" in m:
        return "Sunucuya ulaşılamıyor. İnternet bağlantınızı denetleyin."
    return m
