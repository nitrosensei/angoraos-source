"""Dock rozeti yayını: com.canonical.Unity.LauncherEntry.Update (Plasma, Ubuntu Dock ve Angora Dock'un ortak standardı).

    from angora import rozet
    rozet.yayinla("angora-hatirlatici", 3, kalici=True)

kalici=True: yayınlayan süreç kısa ömürlüyse (zamanlayıcıyla çalışıp çıkan hizmet) rozet süreç çıkınca silinmez.
Diğer docklar bu ek alanı ("x-angora-kalici") yok sayar. Qt'ye bağımlı değildir (dbus-python)."""


def yayinla(kimlik, sayi, kalici=False, bus=None, yol="/org/angoraos/Rozet"):
    """Sayı 0 ise rozet gizlenir. Başarısızlıkta sessizce False döner (rozet hiçbir işi engellememeli)."""
    try:
        import dbus
        import dbus.lowlevel
        bus = bus or dbus.SessionBus()
        sayi = max(0, int(sayi or 0))
        ozellik = {"count": dbus.Int64(sayi), "count-visible": dbus.Boolean(sayi > 0)}
        if kalici:
            ozellik["x-angora-kalici"] = dbus.Boolean(True)
        m = dbus.lowlevel.SignalMessage(yol, "com.canonical.Unity.LauncherEntry", "Update")
        m.append(dbus.String(f"application://{kimlik}.desktop"), dbus.Dictionary(ozellik, signature="sv"),
                 signature="sa{sv}")
        bus.send_message(m)
        bus.flush()
        return True
    except Exception:  # noqa: BLE001 — oturum veri yolu yoksa (konsol, test) rozet atlanır
        return False


def hatirlatici_sayisi():
    """Hatırlatıcılar rozeti (macOS gibi): bugüne kadar vakti gelmiş ya da geçmiş, tamamlanmamış anımsatıcılar."""
    from . import hatirlatici_arka
    return sum(1 for m in hatirlatici_arka.tum() if m.get("bugun"))
