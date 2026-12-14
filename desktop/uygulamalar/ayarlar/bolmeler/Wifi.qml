import QtQuick
import Angora

Kaydirma {
    id: k
    property var aglar: []
    property bool taraniyor: false
    Component.onCompleted: tara()
    function tara() { if (Sistem.durum.wifiVar) { taraniyor = true; Sistem.wifiTara() } }
    Connections { target: Sistem
        function onWifiListesi(l) { k.aglar = l; k.taraniyor = false }
        function onIslemBitti(t, b, m) { if (t === "wifi" && !b) iletisim.bilgi("Bağlanılamadı", m); if (t === "wifi") k.tara() } }
    Timer { interval: 15000; running: true; repeat: true; onTriggered: k.tara() }

    Column {
        width: parent.width; spacing: 18
        Grup {
            Satir { simge: Tema.i.wifi; baslik: "Wi‑Fi"; cizgi: false
                    aciklama: !Sistem.durum.wifiVar ? "Kablosuz ağ bağdaştırıcısı bulunamadı" : Sistem.durum.wifiAg ? "Bağlı: " + Sistem.durum.wifiAg : ""
                    Anahtar { etkin: Sistem.durum.wifiVar; acik: Sistem.durum.wifiAcik; onDegisti: (a) => { Sistem.wifiAyarla(a); if (a) k.tara() } } }
        }
        Grup {
            visible: Sistem.durum.wifiVar && Sistem.durum.wifiAcik
            baslik: "Bilinen ve yakındaki ağlar" + (k.taraniyor ? "  · aranıyor…" : "")
            Repeater {
                model: k.aglar
                Satir {
                    required property var modelData
                    required property int index
                    baslik: modelData.ad
                    aciklama: modelData.bagli ? "Bağlı" : ""
                    cizgi: index < k.aglar.length - 1
                    tiklanir: !modelData.bagli
                    onTiklandi: {
                        var ad = modelData.ad
                        if (modelData.kilitli) iletisim.soru("“" + ad + "” için parolayı girin", "Bu Wi‑Fi ağı WPA parolası gerektiriyor.", "Katıl",
                                                              function (s) { Sistem.wifiBaglan(ad, s) }, { alan: true, parola: true })
                        else Sistem.wifiBaglan(ad, "")
                    }
                    Simge { visible: modelData.kilitli; kod: Tema.i.kilit; boyut: 14; color: Tema.metin2 }
                    Simge { kod: modelData.guc > 66 ? Tema.i.wifi : modelData.guc > 33 ? Tema.i.wifi2 : Tema.i.wifi1; boyut: 18; color: Tema.metin }
                    Dugme { visible: modelData.bagli; yazi: "Unut"; onTiklandi: Sistem.wifiUnut(modelData.ad) }
                }
            }
            Satir { visible: k.aglar.length === 0; baslik: k.taraniyor ? "Ağlar aranıyor…" : "Ağ bulunamadı"; cizgi: false }
        }
        Row {
            spacing: 8
            visible: Sistem.durum.wifiVar && Sistem.durum.wifiAcik      // bağdaştırıcı yoksa ya da Wi‑Fi kapalıyken düğmeler işlevsiz
            Dugme { yazi: "Yeniden Tara"; simge: Tema.i.yenidenBaslat; onTiklandi: k.tara() }
            Dugme { yazi: "Gizli Ağa Katıl…"; onTiklandi: iletisim.soru("Gizli ağın adı", "", "Devam", function (ad) {
                iletisim.soru("“" + ad + "” parolası", "Parolasız ağlar için boş bırakın.", "Katıl", function (s) { Sistem.wifiBaglan(ad, s) }, { alan: true, parola: true }) }, { alan: true }) }
        }
    }
}
