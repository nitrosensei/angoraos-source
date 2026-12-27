import QtQuick
import Angora

// Gizlilik ve Güvenlik → Konum Servisleri (macOS gibi). Varsayılan kapalı; kapalıyken GeoClue hiç çalışamaz,
// hiçbir uygulama (Flatpak portalı dahil) konum alamaz. Açıkken uygulama başına İzin ver / Reddet / Her seferinde sor.
// Donanımı olmayan kaynak satırı görünmez (GPS'siz bilgisayarda GPS, Wi‑Fi'sız bilgisayarda Wi‑Fi satırı yok).
// Arka uç: Konum (konum_arka.py); izin penceresi ve menü çubuğundaki ok kabukta.
Kaydirma {
    id: s
    readonly property var d: KonumArka.durum
    readonly property var secenekler: [{ ad: "İzin ver", deger: "izin" }, { ad: "Her seferinde sor", deger: "sor" }, { ad: "Reddet", deger: "red" }]
    function son(z) {
        if (!z) return ""
        var t = new Date(z), fark = (Date.now() - t.getTime()) / 60000
        if (isNaN(fark)) return ""
        if (fark < 1) return "az önce"
        if (fark < 60) return Math.round(fark) + " dakika önce"
        if (fark < 1440) return Math.round(fark / 60) + " saat önce"
        return t.toLocaleDateString(Qt.locale("tr_TR"), "d MMMM yyyy")
    }
    Connections { target: KonumArka
        function onDegisti() {
            ana.acik = KonumArka.durum.acik === true
            wifiA.acik = KonumArka.durum.wifi === true
            gpsA.acik = KonumArka.durum.gps === true
            ipA.acik = KonumArka.durum.ip === true
        }
        function onSonuc(ok, ileti) { if (!ok) iletisim.bilgi("Ayar değiştirilemedi", ileti) } }
    Timer { interval: 30000; running: true; repeat: true; onTriggered: KonumArka.yenile() }

    Column {
        width: parent.width; spacing: 18

        Grup {
            altyazi: !s.d.geoclueVar ? "Konum altyapısı (GeoClue) bu sistemde kurulu değil." : ""
            Satir { simge: 0xF0390; simgeRenk: "#0A84FF"; baslik: "Konum Servisleri"; cizgi: false
                    aciklama: s.d.acik ? "Açık: yalnız izin verdiğiniz uygulamalar konumunuzu alabilir" : "Kapalı: hiçbir uygulama konumunuzu alamaz"
                    Anahtar { id: ana; acik: s.d.acik === true; etkin: !s.d.mesgul && s.d.geoclueVar === true; onDegisti: (x) => KonumArka.anaAnahtar(x) } }
        }

        Grup {
            visible: s.d.acik === true
            baslik: "Konumunuz nasıl bulunur"
            altyazi: "Wi‑Fi ile konum bulunurken yakındaki ağların kimlikleri, konum karşılığını öğrenmek için BeaconDB'ye "
                     + "(açık ve kâr amacı gütmeyen konum veritabanı) gönderilir. Konumunuz AngoraOS'a ya da NitroByte'a gönderilmez."
            Satir { visible: s.d.wifiVar === true; simge: Tema.i.wifi; simgeRenk: "#0A84FF"; baslik: "Wi‑Fi ağları"
                    aciklama: "Yakındaki Wi‑Fi ağlarına göre, birkaç on metre doğrulukla"
                    Anahtar { id: wifiA; acik: s.d.wifi === true; etkin: !s.d.mesgul; onDegisti: (x) => KonumArka.kaynakAyarla("wifi", x) } }
            Satir { visible: s.d.gpsVar === true; simge: 0xF01A4; simgeRenk: "#30D158"; baslik: "GPS ve mobil ağ"
                    aciklama: "Bilgisayarınızdaki mobil ağ modeminin GPS alıcısıyla"
                    Anahtar { id: gpsA; acik: s.d.gps === true; etkin: !s.d.mesgul; onDegisti: (x) => KonumArka.kaynakAyarla("gps", x) } }
            Satir { simge: Tema.i.ag; simgeRenk: "#8E8E93"; baslik: "Yaklaşık konum"; cizgi: false
                    aciklama: "İnternet bağlantınızın adresine göre, şehir düzeyinde"
                    Anahtar { id: ipA; acik: s.d.ip === true; etkin: !s.d.mesgul; onDegisti: (x) => KonumArka.kaynakAyarla("ip", x) } }
        }

        Grup {
            visible: s.d.acik === true
            baslik: "Uygulamalar"
            altyazi: "Bir uygulama konumunuzu ilk istediğinde size sorulur. Kararınızı buradan istediğiniz an değiştirebilirsiniz."
            Satir { visible: KonumArka.uygulamalar.length === 0; simge: Tema.i.uygulama; simgeRenk: "#8E8E93"; cizgi: false
                    baslik: "Henüz konumunuzu isteyen uygulama yok" }
            Repeater {
                model: KonumArka.uygulamalar
                delegate: Satir {
                    required property var modelData
                    required property int index
                    uygSimge: modelData.simge || "application-x-executable"
                    baslik: modelData.ad
                    aciklama: modelData.son ? (modelData.verildi ? "Son kullanım: " : "Son istek: ") + s.son(modelData.son) : "Henüz kullanmadı"
                    cizgi: index < KonumArka.uygulamalar.length - 1
                    Simge { visible: !!modelData.son && modelData.verildi && (Date.now() - new Date(modelData.son).getTime()) < 86400000
                            kod: 0xF0390; boyut: 14; color: "#BF5AF2"; anchors.verticalCenter: parent.verticalCenter }
                    Secici {
                        width: 170; secenekler: s.secenekler
                        currentIndex: modelData.izin === "izin" ? 0 : modelData.izin === "red" ? 2 : 1
                        onActivated: (i) => KonumArka.izinAyarla(modelData.kimlik, s.secenekler[i].deger)
                    }
                }
            }
        }
        Text {
            visible: s.d.acik === true; width: parent.width; wrapMode: Text.WordWrap; leftPadding: 4
            color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
            text: "Mor ok: son 24 saatte konumunuzu kullandı. Bir uygulama konumunuzu kullanırken menü çubuğunda ok simgesi görünür."
        }
    }
}
