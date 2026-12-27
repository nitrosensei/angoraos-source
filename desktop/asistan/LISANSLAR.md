# Kuzgun Asistan — bileşenler ve lisansları

| Bileşen | Lisans | Nasıl gelir | Not |
|---|---|---|---|
| Kuzgun Asistan (`angora_asistan`, QML) | GPL-3.0 (AngoraOS) | ISO / `angora-masaustu` | |
| Kuzgun çekirdeği (`kuzgun` paketi, `kuzgun.llm`) | **henüz seçilmedi** | `python3-kuzgun` (önerilen bağımlılık) | Lisans seçilmeden ISO'ya girmez; asistan yerleşik istemciyle çalışır. |
| llama.cpp `llama-server` | MIT | `/usr/lib/angora/llama` (derle-llama.sh) | Yalnız yerel model seçeneği için. |
| Qwen3-4B Q4_K_M (resmi `Qwen/Qwen3-4B-GGUF`) | Apache-2.0 | Ayarlar'dan isteğe bağlı indirme, sha256 doğrulamalı | ISO'ya girmez. |
| whisper.cpp + large-v3-turbo (Dikte) | MIT | mevcut Angora Dikte | Asistan aynı motoru kullanır, ikinci STT yok. |
| eSpeak NG | GPL-3.0 | Debian | Doğal ses modeli kurulu değilken sesli yanıt. |
| Supertonic 3 (ses modeli ve sesler) | OpenRAIL-M (Supertone Inc.) | `angora-ses-modeli` paketi | Varsayılan sesli yanıt. Lisans kopyası ve Ek A kullanım kısıtları modelle birlikte dağıtılır (`/usr/share/doc/angora/LISANS-supertonic.txt`). |
| Supertonic çıkarım örneği (`py/helper.py`) | MIT (Supertone Inc.) | `desktop/bin/angora-ses` içinde uyarlandı | Bildirim aynı lisans dosyasında. |
| Piper (`piper1-gpl`) | GPL-3.0 | mevcut `angora-piper` | Yalnız lisansı uygun bir ses varsa kullanılır. |
| Piper `tr_TR-dfki-medium` | **CC BY-NC-SA 4.0** (veri seti dfki-ot-data) | mevcut ISO | **Asistan kullanmaz**: ticari olmayan kullanım şartı. Sesli Anlatım şu an bu sesi kullanıyor: ayrıca gözden geçirilmeli. |
| Vosk 0.3.45 `libvosk.so` + `vosk-model-small-tr-0.3` (uyandırma) | Apache-2.0 | `angora-dikte` paketi (`/usr/lib/angora/vosk`, `/usr/share/angora/asistan/vosk-tr`) | Resmî PyPI tekerleğinden yalnız kitaplık alınır, ctypes ile çağrılır; Python modülü yok. Özellik varsayılan kapalı. |

Yeni bir Piper sesi eklenince `/usr/share/angora/piper/<ses>.lisans` dosyasına SPDX kimliği yazılır (ör. `CC0-1.0`);
asistan yalnız CC0, CC-BY, CC-BY-SA, MIT, Apache-2.0, BSD-3-Clause lisanslı sesleri kullanır.
