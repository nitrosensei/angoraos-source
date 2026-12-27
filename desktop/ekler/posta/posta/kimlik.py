"""Hesabın sırrı: parola ya da Microsoft OAuth belirteci. Secret Service'te durur (angora.gizli, tür "posta")."""
import base64
import hashlib
import json
import os
import secrets
import time
import urllib.parse

from .sunucu import PostaHata

KAPSAM = "offline_access openid email https://outlook.office.com/IMAP.AccessAsUser.All https://outlook.office.com/SMTP.Send"
UC = "https://login.microsoftonline.com/common/oauth2/v2.0/"


def microsoft_istemci():
    """Microsoft'a kayıtlı uygulama kimliği. Yoksa Microsoft girişi gösterilmez (o hizmet parolayla IMAP kabul etmez)."""
    for y in ("/etc/angora/posta-oauth.json", os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "oauth.json")):
        try:
            with open(y, encoding="utf-8") as f:
                k = json.load(f).get("microsoft", "")
            if k:
                return k
        except (OSError, ValueError, AttributeError):
            continue
    return ""


def _belirtec_iste(veri):
    import requests
    r = requests.post(UC + "token", timeout=20, data=veri)
    if r.status_code >= 500:
        raise OSError("geçici")
    if r.status_code != 200:
        raise PostaHata("Microsoft oturumunun süresi dolmuş. Hesabı yeniden ekleyin.", giris=True)
    j = r.json()
    return {"belirtec": j["access_token"], "yenileme": j.get("refresh_token", ""), "bitis": time.time() + int(j.get("expires_in", 3600))}


def microsoft_giris(geri, ac, eposta):
    """geri: pim_hesap._GeriDonus, ac: tarayıcıda açan işlev → sır. Parola uygulamaya hiç ulaşmaz (PKCE)."""
    dogru, durum = secrets.token_urlsafe(64), secrets.token_urlsafe(16)
    donus = geri.adres.replace("127.0.0.1", "localhost")
    ac(UC + "authorize?" + urllib.parse.urlencode({
        "client_id": microsoft_istemci(), "response_type": "code", "redirect_uri": donus, "scope": KAPSAM, "state": durum, "login_hint": eposta,
        "code_challenge": base64.urlsafe_b64encode(hashlib.sha256(dogru.encode()).digest()).decode().rstrip("="), "code_challenge_method": "S256"}))
    c = geri.bekle()
    if not c or c.get("state") != durum or "code" not in c:
        raise PostaHata("Microsoft girişi tamamlanmadı.")
    return _belirtec_iste({"client_id": microsoft_istemci(), "grant_type": "authorization_code", "code": c["code"], "redirect_uri": donus,
                           "code_verifier": dogru, "scope": KAPSAM})


def oku(h, sor=True):
    """Bağlanmaya hazır sır; Microsoft belirteci gerekiyorsa yenilenir."""
    from angora import gizli
    try:
        s = gizli.oku("posta", h["kimlik"], json_mu=True, sor=sor)
    except gizli.GizliHata as e:
        raise PostaHata(str(e)) from e
    if not s:
        raise PostaHata("Bu hesabın parolası bulunamadı. Hesap ayarlarından yeniden girin.", giris=True)
    if s.get("yenileme") and s.get("bitis", 0) < time.time() + 120:
        y = _belirtec_iste({"client_id": microsoft_istemci(), "grant_type": "refresh_token", "refresh_token": s["yenileme"], "scope": KAPSAM})
        s = dict(y, yenileme=y["yenileme"] or s["yenileme"])
        yaz(h, s)
    return s


def yaz(h, s):
    from angora import gizli
    try:
        gizli.sakla("posta", h["kimlik"], s, "AngoraOS Posta: " + h["eposta"])
    except gizli.GizliHata as e:
        raise PostaHata(str(e)) from e


def sil(kimlik):
    from angora import gizli
    try:
        gizli.sil("posta", kimlik)
    except Exception:  # noqa: BLE001 — anahtarlık kapalıysa hesap yine kaldırılabilmeli
        pass
