# Müzik — AngoraOS mobil eşzamanlama

Bu belge, masaüstündeki **Müzik** uygulamasının (desktop/uygulamalar/muzik, arka uç desktop/angora/muzik_*.py) AngoraOS
çalışan mobil cihazlarla müzik kitaplığını nasıl eşzamanladığını anlatır. Taşıma katmanı **NitroDrop**'tur
(Nitro.Sync protokolü); keşif, eşleştirme, TLS sertifika pini ve istek imzası **angora-drop** servisinin işidir.
Müzik uygulaması ağ ayrıntılarına hiç dokunmaz, servisle D-Bus üzerinden konuşur.

Android/MTP telefonlar ve USB bellekler bu belgenin konusu değildir: onlara iTunes gibi tek yönlü dosya kopyası yapılır
(`muzik_aygit.Esitleyici`, aygıtta `Music/.angora-muzik.json` kaydı, yalnız Müzik'in koyduğu dosyalar silinir).

## 1. Keşif — angora-drop D-Bus arayüzü

Ad `org.angoraos.NitroDrop`, nesne `/org/angoraos/NitroDrop`, arayüz `org.angoraos.NitroDrop`. Müzik önce oturum
veriyoluna, yoksa sistem veriyoluna bakar; servis yoksa AngoraOS aygıtları hiç listelenmez (sahte eş gösterilmez).

Müzik'in kullandığı iki yöntem:

| Yöntem | İmza | Açıklama |
|---|---|---|
| `Peers()` | `→ aa{sv}` | Bilinen eşler. Anahtarlar: `id` (s), `name` (s), `model` (s), `paired` (b), `online` (b), `caps` (as), `storageTotal` (t), `storageFree` (t). |
| `Call(peer, method, path, body, contentType)` | `s s s ay s → i ay` | Eşe imzalı HTTPS isteği. `path`, `/nitrosync/v1` altına göredir. Dönüş: HTTP durum kodu ve gövde. |

Müzik yalnız `caps` içinde `muzik` olan eşleri gösterir. `paired=false` ise aygıt "Ayarlar → NitroDrop'tan eşleştirin"
iletisiyle görünür; eşleştirme (6 haneli SAS, ECDH P-256 + HKDF, TOFU pin) tamamen angora-drop'tadır.

Mobil taraf mDNS `_nitrosync._tcp` TXT kaydına `cap=…,muzik` ekler; angora-drop bunu `caps` olarak verir.

## 2. Güvenlik

Her istek Nitro.Sync imzasıyla gider (`X-Nitro-Device/Time/Nonce/Sig`, HMAC-SHA256, ±5 dk saat kayması, 10 dk nonce
belleği) ve sunucu sertifikası eşleşmedeki pine karşı denetlenir. Bunları angora-drop yapar; Müzik anahtar görmez.
Mobil sunucu `/muzik/*` uçlarını yalnız eşleşmiş ve imzası geçerli isteklere açar.

## 3. Manifest

`GET /muzik/manifest` → mobil kitaplığın özeti. Masaüstü de aynı biçimi üretir (`muzik_aygit.manifest_kur`):

```json
{
  "surum": 1, "cihaz": "<cihaz kimliği>", "ad": "Emre'nin dizüstü", "zaman": 1762700000,
  "sarkilar": [
    {"ozet": "<sha1>", "boyut": 8123456, "baslik": "…", "sanatci": "…", "album": "…", "album_sanatci": "…",
     "parca": 3, "disk": 1, "yil": 2020, "tur": "Pop", "sure": 214.5,
     "calma": 12, "son_calma": 1762600000, "begeni": 1, "kaynak": "<gönderen cihaz kimliği>"}
  ],
  "listeler": [
    {"kimlik": "<uuid>", "ad": "Yol Şarkıları", "degisme": 1762650000, "ozetler": ["<sha1>", "…"]}
  ],
  "silinenListeler": {"<uuid>": 1762651000}
}
```

`ozet` dosya içeriğinin kimliğidir: SHA-1(boyut ‖ ilk 64 KiB ‖ son 64 KiB). Aynı şarkı iki cihazda farklı yolda dursa da
aynı kimliği alır; etiket düzenlemesi kimliği değiştirmez (yalnız ses verisinin başı/sonu değişirse değişir).

## 4. Fark ve parça parça aktarım

1. Masaüstü seçili şarkılardan uzakta olmayanları bulur (`delta`): gönderilecekler.
2. Her dosya için `GET /muzik/parca/<ozet>` → `{"alinan": n}` (kaldığı yerden devam).
3. `PUT /muzik/parca/<ozet>?bas=<bayt>&toplam=<boyut>` gövdesi en çok 4 MiB `application/octet-stream`.
   Sunucu `bas` alınanla eşleşmezse 409 döner, istemci 2. adımdan sürdürür.
4. `POST /muzik/parca/<ozet>/bitir` gövdesi şarkının etiketleri (JSON). Sunucu SHA-1 özetini doğrular, dosyayı kendi
   kitaplığına (`Music/<Sanatçı>/<Albüm>/`) taşır ve `kaynak` olarak gönderen cihazı yazar.
5. `POST /muzik/uygula` → `{"kaldir": [ozet…], "sayac": {...}, "listeler": {...}}` (5. ve 6. bölüm).

`kaldir` yalnız `kaynak` alanı bu masaüstü olan şarkıları içerebilir; kullanıcının telefona başka yoldan koyduğu
müziğe dokunulmaz. "Kitaplıkta olmayanları sil" kapalıysa liste boş gider.

## 5. Çalma sayıları (iki yönlü)

iTunes'un iPod sayaçlarındaki gibi, ama iki yönlü. Her eş için son eşzamanlamadaki taban değerler saklanır
(`taban[ozet] = (yerel, uzak)`). Fark = şimdiki − taban; her taraf diğerinin farkını ekler (`sayac_birlestir`).
İlk eşzamanlamada yalnız taban kurulur, sayılar toplanmaz (çift sayım olmasın). `son_calma` iki tarafın en büyüğüdür.

## 6. Çalma listeleri

Listeler `kimlik` (uuid) ile eşlenir. Son değiştiren kazanır (`degisme`); silme, `silinenListeler` mezar taşıyla
yayılır ve mezar taşı listenin son değişikliğinden yeniyse kazanır (`liste_birlestir`). İçerik `ozet` listesidir;
karşı tarafta olmayan şarkılar listede atlanır, şarkı gelince kendiliğinden yerine oturur.

## 7. Açık işler

- angora-drop servisi (D-Bus arayüzü bu belgedeki imzalarla) — ayrı geliştiriliyor.
- Mobil tarafta `/muzik/*` uçları ve müzik kitaplığı.
- Eşzamanlama sonrası sayaç/liste birleştirmesinin masaüstü kitaplığına geri yazılması (`uygula` yanıtı ile).
