import QtQuick
import Angora

Kaydirma {
    id: k
    readonly property var a: Sistem.ayarlar
    property string duzen: Sistem.klavye()
    readonly property var duzenler: [{ ad: "Türkçe Q", deger: "tr" }, { ad: "Türkçe F", deger: "tr(f)" }, { ad: "İngilizce (ABD)", deger: "us" },
                                     { ad: "İngilizce (İngiltere)", deger: "gb" }, { ad: "Almanca", deger: "de" }, { ad: "Fransızca", deger: "fr" },
                                     { ad: "Rusça", deger: "ru" }, { ad: "Lehçe", deger: "pl" }, { ad: "Arapça", deger: "ara" }]
    function xkb(d) { return d === "tr(f)" ? "tr" : d }
    Connections { target: Sistem; function onIslemBitti(t, b, m) { if (t === "klavye") k.duzen = Sistem.klavye() } }
    Column {
        width: parent.width; spacing: 18
        EkranKlavyesi { visible: Sistem.durum.mobil === true }
        Grup {
            visible: Sistem.durum.mobil !== true          // masaüstü (KDE) düzeni; tablette düzenler Ekran Klavyesi bölümünde
            baslik: "Klavye düzeni"
            Satir { baslik: "Giriş kaynağı"; cizgi: false
                    Secici { width: 220; secenekler: k.duzenler; bosYazi: k.duzen ? k.duzen : "Bilinmiyor"; currentIndex: k.duzenler.map(function (d) { return d.deger }).indexOf(k.duzen)
                             onActivated: (i) => Sistem.klavyeAyarla(k.duzenler[i].deger) } }
        }
        Grup {
            baslik: "Dikte"
            visible: Sistem.durum.mikrofonVar === true && Sistem.durum.dikteVar === true   // mikrofon ya da dikte motoru (whisper + model) yoksa bölüm hiç görünmez
            altyazi: "Konuşmanız bu bilgisayarda yazıya dökülür; ses hiçbir yere gönderilmez. Meta+D ya da menü çubuğundaki mikrofonla başlatın, bitince yeniden basın."
            Satir { simge: Tema.i.mikrofon; simgeRenk: Tema.kirmizi; baslik: "Dikte"
                    Text { text: "Hazır"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
            Satir { baslik: "Dil"; cizgi: false
                    Secici { width: 180; secenekler: [{ ad: "Türkçe", deger: "tr" }, { ad: "English", deger: "en" }, { ad: "Deutsch", deger: "de" }, { ad: "Otomatik", deger: "auto" }]
                             currentIndex: Math.max(0, ["tr", "en", "de", "auto"].indexOf(a.dikte_dil || "tr")); onActivated: (i) => Sistem.ayarla("dikte_dil", ["tr", "en", "de", "auto"][i]) } }
        }
        Grup {
            visible: Sistem.durum.mobil !== true || Sistem.ayarlar.masaustu_kipi === true
            baslik: "Klavye kısayolları"
            Repeater {
                model: [["Meta", "Uygulamalar"], ["Meta+Space", "Spotlight"], ["Meta+K", "Kuzgun Asistan"], ["Meta+D", "Dikte"], ["Ctrl+Q", "Uygulamadan çık"], ["Meta+M", "Pencereyi küçült"],
                        ["Meta+↑", "Pencereyi büyüt"], ["Meta+← / →", "Pencereyi yarım ekrana yerleştir"], ["Alt+Tab", "Pencereler arasında geçiş"],
                        ["Meta+L", "Ekranı kilitle"], ["Print", "Ekran görüntüsü"], ["Meta+Shift+P", "Angora Kalem (ekrana çiz)"]].filter(function (s) { return s[1] !== "Dikte" || (Sistem.durum.mikrofonVar === true && Sistem.durum.dikteVar === true) })
                Satir { required property var modelData; required property int index; baslik: modelData[1]; cizgi: index < 9 + (Sistem.durum.mikrofonVar === true && Sistem.durum.dikteVar === true ? 1 : 0)
                        Rectangle { width: kt.implicitWidth + 14; height: 22; radius: 5; color: Tema.yuzey2; border.color: Tema.cizgi
                                    Text { id: kt; anchors.centerIn: parent; text: modelData[0]; color: Tema.metin; font.family: Tema.mono; font.pixelSize: 11 } } }
            }
        }
    }
}
