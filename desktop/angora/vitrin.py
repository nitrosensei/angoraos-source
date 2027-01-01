"""Mağaza → Keşfet'in tepesindeki vitrin: elle seçilmiş uygulamalar, kendi renkleri ve ekran görüntüleriyle.
Her gün listeden ADET kadarı gösterilir; sıra o günün tarihinden çıkar, herkeste aynıdır (izleme, sunucu yok)."""
import datetime

ADET = 6
# kimlik, ad, üst başlık, tanıtım, zeminin iki rengi, kullanılacak ekran görüntüsünün sırası
SECILMIS = [
    ("org.mozilla.firefox", "Firefox", "WEB", "İnternette izlenmeden gezin.", "#3B1C8C", "#D9480F", 0),
    ("com.spotify.Client", "Spotify", "MÜZİK", "Milyonlarca şarkı ve podcast bir arada.", "#0B3D20", "#14833B", 2),
    ("angora-posta", "Posta", "YENİ", "Bütün e-postalarınız tek pencerede. AngoraOS için yapıldı.", "#1C3F7A", "#2B6CCB", 0),
    ("angora-torrent", "Torrent", "YENİ", "Parça parça izleyin, istediğiniz dosyayı indirin. AngoraOS için yapıldı.", "#12403B", "#1F7A70", 0),
    ("Koday", "Koday", "YENİ", "Sorun, yaptırın, konuşun. Türkçe düşünen yapay zekâ.", "#141416", "#4A4A50", 0),
    ("com.valvesoftware.Steam", "Steam", "OYUN", "Windows oyunları da Proton ile burada çalışır.", "#0E1B2E", "#1B5E93", 2),
    ("org.blender.Blender", "Blender", "3B TASARIM", "Modelleyin, canlandırın, film yapın. Ücretsiz.", "#17324F", "#D9650B", 2),
    ("com.obsproject.Studio", "OBS Studio", "YAYIN", "Ekranınızı kaydedin, canlı yayın açın.", "#1B1D3A", "#284CB8", 0),
    ("org.kde.kdenlive", "Kdenlive", "VİDEO", "Videolarınızı kesin, birleştirin, renklendirin.", "#1D3850", "#3A7CA5", 0),
    ("org.gimp.GIMP", "GIMP", "FOTOĞRAF", "Fotoğraf düzenlemenin özgür yolu.", "#293A56", "#8A6A3B", 0),
    ("org.libreoffice.LibreOffice", "LibreOffice", "OFİS", "Word, Excel ve PowerPoint dosyalarınızı açın.", "#0C4A2B", "#1A8F4C", 3),
    ("com.discordapp.Discord", "Discord", "SOHBET", "Arkadaşlarınızla yazışın, konuşun, oynayın.", "#2A2476", "#5865F2", 0),
    ("com.heroicgameslauncher.hgl", "Heroic", "OYUN", "Epic, GOG ve Amazon oyunlarınız tek yerde.", "#1C202C", "#5C4A73", 2),
    ("org.telegram.desktop", "Telegram", "SOHBET", "Mesajlarınız her aygıtınızda.", "#17435F", "#2AABEE", 0),
    ("chatgpt", "ChatGPT", "YAPAY ZEKÂ", "Resmî masaüstü uygulaması artık Mağaza’da.", "#1F2A2A", "#0E7A63", 0),
]


def gunun(gun=None):
    """O günün seçkisi. Liste her gün ADET kadar kayar; hepsi sırayla vitrine çıkar."""
    gun = gun or datetime.date.today()
    bas = gun.toordinal() * ADET % len(SECILMIS)
    return [SECILMIS[(bas + i) % len(SECILMIS)] for i in range(ADET)]


def kart(s, simge="", gorseller=()):
    kimlik, ad, ust, ozet, a, b, sira = s
    g = list(gorseller)
    return {"id": kimlik, "ad": ad, "ust": ust, "ozet": ozet, "renk1": a, "renk2": b, "simge": simge or "",
            "gorsel": (g[sira] if sira < len(g) else g[0]) if g else "", "indirme": 0}
