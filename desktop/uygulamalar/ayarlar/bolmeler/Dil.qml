import QtQuick
import Angora

Kaydirma {
    id: k
    readonly property var diller: [{ ad: "Türkçe", deger: "tr_TR.UTF-8" }, { ad: "English (US)", deger: "en_US.UTF-8" }, { ad: "English (UK)", deger: "en_GB.UTF-8" },
                                   { ad: "Deutsch", deger: "de_DE.UTF-8" }, { ad: "Français", deger: "fr_FR.UTF-8" }, { ad: "Español", deger: "es_ES.UTF-8" },
                                   { ad: "Italiano", deger: "it_IT.UTF-8" }, { ad: "Nederlands", deger: "nl_NL.UTF-8" }, { ad: "Polski", deger: "pl_PL.UTF-8" },
                                   { ad: "Русский", deger: "ru_RU.UTF-8" }, { ad: "Azərbaycan", deger: "az_AZ.UTF-8" }, { ad: "العربية", deger: "ar_SA.UTF-8" }]
    // Bölge bilgileri sabit değil: sistem dilinin yerel ayarından okunur
    readonly property string dil: Ayar.dil()
    readonly property var yerel: dil ? Qt.locale(dil.split(".")[0]) : null
    readonly property var gunler: ["Pazar", "Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi"]
    Connections { target: Ayar; function onSonuc(t, b, m) { if (t === "dil") iletisim.bilgi(b ? "Dil değiştirildi" : "Dil değiştirilemedi", b ? "Değişiklik bir sonraki oturumda geçerli olur." : m) } }
    Column {
        width: parent.width; spacing: 18
        Grup {
            baslik: "Tercih edilen dil"
            Satir { baslik: "Sistem dili"; cizgi: false
                    Secici { width: 200; secenekler: k.diller; bosYazi: k.dil ? k.dil : "Bilinmiyor"; currentIndex: k.diller.map(function (d) { return d.deger }).indexOf(k.dil)
                             onActivated: (i) => Ayar.dilAyarla(k.diller[i].deger) } }
        }
        Grup {
            baslik: "Bölge"
            Satir { baslik: "Bölge"; Text { text: k.yerel ? k.yerel.nativeTerritoryName || "—" : "—"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
            Satir { baslik: "Haftanın ilk günü"; Text { text: k.yerel ? k.gunler[k.yerel.firstDayOfWeek % 7] : "—"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
            Satir { baslik: "Tarih biçimi"; Text { text: k.yerel ? new Date().toLocaleDateString(k.yerel, Locale.ShortFormat) : "—"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
            Satir { baslik: "Sayı biçimi"; Text { text: k.yerel ? Number(1234567.89).toLocaleString(k.yerel, "f", 2) : "—"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
            Satir { baslik: "Para birimi"; cizgi: false; Text { text: k.yerel ? k.yerel.currencySymbol(Locale.CurrencyDisplayName) + " (" + k.yerel.currencySymbol(Locale.CurrencySymbol) + ")" : "—"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
        }
    }
}
