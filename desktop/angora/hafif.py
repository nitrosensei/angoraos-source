"""Hafif kip: düşük donanımlı bilgisayarlarda (≤ 4 GB RAM) AngoraOS'u akıcı tutan tek anahtar.

Qt'ye bağımlı değildir (birim sınamaları Windows'ta da çalışır). İki parçası var:

Kullanıcı parçası (yetki gerekmez; ~/.config/angora/ayarlar.json "hafif_kip": true)
  • Kabuk ve uygulamalar (Tema.hafif): buzlu cam istenmez (KWin bulanıklık bölgesi yok, panel opak), hareketler
    kısalır (Tema.azHareket), masaüstü widget'larında gölge ve duvar kâğıdı bulanığı katmanı yok, Launchpad /
    Denetim Merkezi penceresi kapanınca grafik belleğini bırakır, Memoji boşta canlandırılmaz.
  • KWin (~/.config/kwinrc, kdeglobals): bulanıklık, karşıtlık, kayma, ölçek ve küçültme efektleri kapalı,
    animasyon süresi 0. Kapatınca kullanıcının kendi seçimleri (Hareketi azalt, küçültme efekti) geri gelir.
  • Baloo dosya dizinleyici (AngoraOS'ta kurulu gelmez; sonradan bir KDE uygulamasıyla gelirse) durdurulur;
    kip kapanınca yalnız onu biz durdurduysak yeniden açılır.

Sistem parçası (yönetici izni: angora-yonetici hafif-kip 0|1 → python3 -I -m angora.hafif sistem 0|1)
  • zram: RAM kadar (en çok 8 GB) sıkıştırılmış takas (/etc/systemd/zram-generator.conf.d/90-angora-hafif.conf);
    yeni boyut bir sonraki açılışta geçerli olur (çalışan takas, bellek doluyken boşaltılmaz).
  • Flatpak arka plan güncellemesi günde bir yerine haftada bir (sistem ve kullanıcı zamanlayıcısı).
  • cups-browsed (ağdaki yazıcıları kendiliğinden kuyruğa ekleyen sürekli hizmet) kapalı; yazdırma ve ağ
    yazıcısı bulma (IPP Everywhere, mDNS) yine çalışır.
  • İşaret dosyası /etc/angora/hafif-kip: Ayarlar sistem parçasının açık olduğunu buradan okur.

earlyoom (bellek bitince masaüstü donmasın) hafif kipten bağımsız olarak her bilgisayarda açıktır
(distro/sistem/kur-sistem.sh); vm.swappiness = 180 de zram için zaten her bilgisayarda ayarlı."""
import os
import shutil
import subprocess
import sys

# "4 GB" bilgisayarın çekirdeğe görünen belleği 4096 MiB'tan azdır (tümleşik ekran kartı ve aygıt yazılımı payı):
# 4,5 GiB'a kadar olanlar 4 GB sayılır.
ESIK_MB = 4608

ISARET = "/etc/angora/hafif-kip"
ZRAM_DOSYASI = "/etc/systemd/zram-generator.conf.d/90-angora-hafif.conf"
ZRAM_ICERIK = ("# AngoraOS Hafif kip: RAM kadar (en çok 8 GB) sıkıştırılmış takas. Ayarlar → Pil/Güç → Hafif kip\n"
               "[zram0]\nzram-size = min(ram, 8192)\ncompression-algorithm = zstd\n")
# Zamanlayıcı ekleri: önce boş atama listeyi temizler, sonra yeni aralık (systemd.timer: OnUnitActiveSec birikir)
ZAMANLAYICI_ICERIK = ("# AngoraOS Hafif kip: Flatpak güncellemesi haftada bir\n"
                      "[Timer]\nOnUnitActiveSec=\nOnUnitActiveSec=7d\n")
ZAMANLAYICI_DOSYALARI = ["/etc/systemd/system/angora-flatpak-guncelle.timer.d/90-angora-hafif.conf",
                         "/etc/systemd/user/angora-flatpak-guncelle.timer.d/90-angora-hafif.conf"]
# Hafif kipte durdurulan isteğe bağlı sürekli hizmetler (kip kapanınca yeniden etkinleştirilir)
KAPATILAN_HIZMETLER = ["cups-browsed.service"]

# KWin efektleri: hafif kipte kapalı, normalde açık (kwinrc [Plugins]; varsayılanlar desktop/kur.sh /etc/xdg/kwinrc)
AGIR_EFEKTLER = ["blurEnabled", "contrastEnabled", "slideEnabled", "kwin4_effect_scaleEnabled"]


# ── Bellek ───────────────────────────────────────────────────────
def ram_mb(meminfo=None):
    """MemTotal (MiB). meminfo verilmezse /proc/meminfo okunur; okunamazsa 0."""
    if meminfo is None:
        try:
            with open("/proc/meminfo", encoding="ascii", errors="replace") as f:
                meminfo = f.read()
        except OSError:
            return 0
    for satir in meminfo.splitlines():
        if satir.startswith("MemTotal:"):
            try:
                return int(satir.split()[1]) // 1024
            except (IndexError, ValueError):
                return 0
    return 0


def onerilir(mb=None):
    """Bu bilgisayarda hafif kip önerilir mi (≤ 4 GB RAM). Bellek okunamazsa önerilmez."""
    mb = ram_mb() if mb is None else mb
    return 0 < mb <= ESIK_MB


# ── Kullanıcı parçası (KWin) ─────────────────────────────────────
def acik_mi(ayarlar):
    return ayarlar.get("hafif_kip") is True


def animasyon_carpani(ayarlar):
    """kdeglobals [KDE] AnimationDurationFactor: hafif kip ya da Hareketi azalt açıksa 0."""
    return "0" if acik_mi(ayarlar) or ayarlar.get("hareket_azalt") is True else "1"


def kwin_eklentileri(ayarlar):
    """kwinrc [Plugins] değerleri. Hafif kip kapalıyken kullanıcının küçültme efekti seçimi (kucultme_efekti:
    0 cin lambası, 1 sıkıştır) geri gelir; servis.py _kucultme_efekti ile aynı anahtarlar."""
    hafif = acik_mi(ayarlar)
    d = {ad: "false" if hafif else "true" for ad in AGIR_EFEKTLER}
    try:
        cin = int(ayarlar.get("kucultme_efekti") or 0) == 0
    except (TypeError, ValueError):
        cin = True
    d["magiclampEnabled"] = "false" if hafif else ("true" if cin else "false")
    d["squashEnabled"] = d["kwin4_effect_squashEnabled"] = "false" if hafif else ("false" if cin else "true")
    return d


def baloo_komutu():
    return shutil.which("balooctl6") or shutil.which("balooctl")


def baloo_islemi(acik, ayarlar):
    """(komut, ayara yazılacak işaret) ya da (None, işaret). Baloo yalnız biz durdurduysak yeniden açılır."""
    b = baloo_komutu()
    if not b:
        return None, ayarlar.get("hafif_baloo") is True
    if acik:
        return [b, "disable"], True
    if ayarlar.get("hafif_baloo") is True:
        return [b, "enable"], False
    return None, False


# ── Sistem parçası (kök) ─────────────────────────────────────────
def _yol(kok, yol):
    return os.path.join(kok, yol.lstrip("/"))


def sistem_plani(acik):
    """{"yaz": {yol: içerik}, "sil": [yol], "kapat": [hizmet], "ac": [hizmet]} — yollar köke göreli değil, mutlak."""
    if acik:
        yaz = {ZRAM_DOSYASI: ZRAM_ICERIK, ISARET: "1\n"}
        yaz.update({y: ZAMANLAYICI_ICERIK for y in ZAMANLAYICI_DOSYALARI})
        return {"yaz": yaz, "sil": [], "kapat": list(KAPATILAN_HIZMETLER), "ac": []}
    return {"yaz": {}, "sil": [ZRAM_DOSYASI, ISARET] + list(ZAMANLAYICI_DOSYALARI),
            "kapat": [], "ac": list(KAPATILAN_HIZMETLER)}


def sistem_dosyalari_uygula(acik, kok="/"):
    """Dosyaları yazar/siler (kök dizini sınamalarda geçici dizindir). Değişen yolları döndürür."""
    plan = sistem_plani(acik)
    degisen = []
    for yol, icerik in plan["yaz"].items():
        tam = _yol(kok, yol)
        os.makedirs(os.path.dirname(tam), exist_ok=True)
        try:
            with open(tam, encoding="utf-8") as f:
                if f.read() == icerik:
                    continue
        except OSError:
            pass
        gecici = tam + ".angora"
        with open(gecici, "w", encoding="utf-8") as f:
            f.write(icerik)
        os.chmod(gecici, 0o644)
        os.replace(gecici, tam)
        degisen.append(yol)
    for yol in plan["sil"]:
        tam = _yol(kok, yol)
        if os.path.exists(tam):
            os.remove(tam)
            degisen.append(yol)
            if os.path.dirname(tam).endswith(".d"):
                try:             # boş kalan ek dizini (.d) de gider
                    os.rmdir(os.path.dirname(tam))
                except OSError:
                    pass
    return degisen


def sistem_acik_mi(kok="/"):
    return os.path.exists(_yol(kok, ISARET))


def _hizmet_var(ad):
    for d in ("/usr/lib/systemd/system", "/lib/systemd/system", "/etc/systemd/system"):
        if os.path.exists(os.path.join(d, ad)):
            return True
    return False


def sistem_uygula(acik):
    """Kök olarak: dosyalar + hizmetler. Hata durumunda istisna yükselir (angora-yonetici çıkış kodu ≠ 0)."""
    plan = sistem_plani(acik)
    sistem_dosyalari_uygula(acik)
    komutlar = [["systemctl", "daemon-reload"]]
    komutlar += [["systemctl", "disable", "--now", h] for h in plan["kapat"] if _hizmet_var(h)]
    komutlar += [["systemctl", "enable", "--now", h] for h in plan["ac"] if _hizmet_var(h)]
    for k in komutlar:
        subprocess.run(k, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60, check=False)
    # Kullanıcı zamanlayıcısının yeni aralığı oturumdaki systemd --user yeniden okuyunca geçerli olur
    # (bir sonraki girişte); sistem zamanlayıcısı hemen yeniden kurulur
    subprocess.run(["systemctl", "try-restart", "angora-flatpak-guncelle.timer"], stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL, timeout=60, check=False)


def main(argv):
    if len(argv) == 3 and argv[1] == "sistem" and argv[2] in ("0", "1"):
        if os.geteuid() != 0:
            print("kök yetkisi gerekiyor", file=sys.stderr)
            return 1
        sistem_uygula(argv[2] == "1")
        return 0
    if len(argv) == 2 and argv[1] == "oner":
        mb = ram_mb()
        print(f"{mb} MiB: hafif kip {'önerilir' if onerilir(mb) else 'gerekmez'}")
        return 0
    print("kullanım: python3 -I -m angora.hafif sistem 0|1 | oner", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
