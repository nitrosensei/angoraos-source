"""Müzik uygulamasının akış servisi istemci kimlikleri (Nitrobyte tarafından kaydedilir).

Spotify kimliği boşsa giriş düğmesi gizlenir; kullanıcıya teknik bir şey gösterilmez.
YouTube Music için kimlik gerekmez (uygulama içi web girişi).
Geliştirme için ortam değişkeniyle de verilebilir: ANGORA_SPOTIFY_ISTEMCI.

- Spotify: developer.spotify.com → uygulama oluştur → "Redirect URI": http://127.0.0.1:8890/callback
  İstemci gizli anahtarı GEREKMEZ (Authorization Code + PKCE). Kapsamlar: user-library-read,
  playlist-read-private, playlist-read-collaborative, user-follow-read, user-read-private.
"""
import os

SPOTIFY_ISTEMCI = os.environ.get("ANGORA_SPOTIFY_ISTEMCI", "3fa9986d7a1d46a9b163d7047ff9b3f6")  # Nitrobyte "AngoraOS Müzik" (PKCE, gizli anahtar yok)

SPOTIFY_YONLENDIRME = "http://127.0.0.1:8890/callback"
