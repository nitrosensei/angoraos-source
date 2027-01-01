import QtQuick
import Angora
// Olay günlüğü; tek: yalnız seçili torrent (süzmeyi arka uç yapar)
Tablo {
    property bool tek: false
    model: visible ? T.gunluk : null; ad: "Günlük"; satirY: Tema.yz(23); bosYazi: "Henüz olay yok"
    kolonlar: tek ? [{ k: "m", ad: "Olay", g: 0 }, { k: "saat", ad: "Saat", g: 80 }] : [{ k: "saat", ad: "Saat", g: 76 }, { k: "ad", ad: "Torrent", g: 230, orta: true }, { k: "m", ad: "Olay", g: 0 }]
    renk: function (v, k) { return k !== "m" ? Tema.metin2 : v.hata ? Tema.kirmizi : Tema.metin }
}
