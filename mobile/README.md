> **Not (2026-11-15):** Bu AOSP planı terk edildi. Güncel mimari ve karar kaydı: [docs/mobil.md](../docs/mobil.md)
> (Debian trixie + Droidian/Halium + Angora Kabuk). Bu dosya tarihçe için duruyor.

# AngoraOS Mobile

AOSP (Android Open Source Project) tabanlı, ama "Linux gibi davranan" ve telefon/tablet donanımını zorlamayan hafif bir mobil işletim sistemi.

## Tasarım hedefi

Standart Android dağıtımları arka planda çok sayıda Google servisi ve telemetri süreci çalıştırır; bu da özellikle düşük/orta segment donanımda performans kaybına yol açar. AngoraOS Mobile'ın hedefi:

- Gereksiz arka plan servislerini ayıklamak
- Kaynak kullanımını (RAM/CPU) ölçülebilir şekilde azaltmak
- Kullanıcıya "Linux masaüstü kadar öngörülebilir" bir davranış sunmak

## Dizin yapısı

```
mobile/
├── device/     Referans cihaz ağaçları (device tree) — henüz boş
├── branding/    build.prop ve marka varlıkları şablonları
└── build/       repo manifest / AOSP build yapılandırması — henüz boş
```

## İlk adım (henüz yapılmadı)

1. Referans bir AOSP sürümü ve hedef cihaz (emülatör veya gerçek referans cihaz) belirle.
2. `repo` aracıyla AOSP kaynağını çek.
3. `branding/` altındaki `build.prop` overlay'ini uygula.
4. Gereksiz sistem uygulamalarını/servislerini `device/` yapılandırmasından çıkar.
5. Emülatörde boot testi yap, kaynak kullanımını ölç.
