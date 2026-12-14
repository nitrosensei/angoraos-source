import QtQuick
import Angora

Kaydirma {
    id: k
    property var ethler: []
    property int acik: -1                 // ayrıntısı açık kablolu aygıt
    property bool elle: false
    // Telefondan internet (USB): iPhone / Android paylaşım arabirimleri (angora/telefon_arka.py)
    readonly property var tel: Dosya.telefon
    readonly property var paylasimlar: tel ? tel.internet : []
    function telefonArabirimi(ad) { return k.paylasimlar.some(function (x) { return x.aygit === ad }) }
    function telefonSimgesi(x) {
        var l = k.tel ? k.tel.aygitlar : []
        for (var i = 0; i < l.length; i++) if (l[i].internet && l[i].internet.aygit === x.aygit) return l[i].simge
        return k.tel ? k.tel.simge({ tur: x.tur }) : ""
    }
    Component.onCompleted: Ayar.ethernetOku()
    Timer { interval: 5000; running: k.acik < 0; repeat: true; onTriggered: Ayar.ethernetOku() }
    Connections { target: Ayar
        function onEthernetHazir(l) { k.ethler = l }
        function onSonuc(t, b, m) { if (t === "ethernet") iletisim.bilgi(b ? "Ağ ayarları uygulandı" : "Ağ ayarları uygulanamadı", b ? "" : m) } }

    function ac(i) {
        if (k.acik === i) { k.acik = -1; return }
        k.acik = i
        var d = k.ethler[i]
        k.elle = d.yontem === "manual"
        adres.text = d.adres; onek.text = d.onek || "24"; gecit.text = d.gecit; dns.text = d.elleDns
    }

    component Bilgi: Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; textFormat: Text.PlainText }

    Column {
        width: parent.width; spacing: 18
        Grup {
            Satir { visible: Sistem.durum.wifiVar === true; simge: Tema.i.wifi; baslik: "Wi‑Fi"; ok: true; aciklama: Sistem.durum.wifiAg ? "Bağlı" : (Sistem.durum.wifiVar ? "Bağlı değil" : "Yok")
                    cizgi: k.ethler.some(function (e) { return !k.telefonArabirimi(e.aygit) }); onTiklandi: p.git("wifi") }
            Repeater {
                model: k.ethler
                Satir { required property var modelData; required property int index
                        visible: !k.telefonArabirimi(modelData.aygit)     // telefonlar aşağıda kendi adıyla görünür
                        simge: Tema.i.ethernet
                        baslik: k.ethler.length > 1 ? "Ethernet (" + modelData.aygit + ")" : "Ethernet"
                        aciklama: modelData.bagli ? "Bağlı" + (modelData.adres ? " · " + modelData.adres : "") : "Bağlı değil"
                        cizgi: index < k.ethler.length - 1 && !k.telefonArabirimi((k.ethler[index + 1] || {}).aygit); ok: true; onTiklandi: k.ac(index)
                        Rectangle { width: 8; height: 8; radius: 4; color: modelData.bagli ? Tema.yesil : Tema.metin3; anchors.verticalCenter: parent.verticalCenter } }
            }
        }

        // ── Telefondan internet: kabloyla bağlı iPhone / Android ──
        Grup {
            visible: k.paylasimlar.length > 0
            baslik: "Telefondan İnternet"
            Repeater {
                model: k.paylasimlar
                Satir { required property var modelData; required property int index
                        uygSimge: k.telefonSimgesi(modelData)
                        baslik: modelData.ad
                        cizgi: index < k.paylasimlar.length - 1
                        aciklama: modelData.bagli ? "Bağlı · telefonun mobil verisi kullanılıyor"
                                : modelData.tasiyici ? "Bağlanıyor…"
                                : modelData.tur === "iphone" ? "iPhone'da Ayarlar → Kişisel Erişim Noktası'nı açın"
                                : "Telefonda Ayarlar'dan “USB tethering”i açın"
                        Rectangle { width: 8; height: 8; radius: 4; color: modelData.bagli ? Tema.yesil : Tema.metin3; anchors.verticalCenter: parent.verticalCenter } }
            }
        }

        // ── Seçili kablolu aygıtın ayrıntıları ──
        Column {
            width: parent.width; spacing: 18
            visible: k.acik >= 0 && k.acik < k.ethler.length
            Grup {
                baslik: "Ethernet ayrıntıları"
                Satir { baslik: "Durum"; Bilgi { text: (k.ethler[k.acik] || {}).bagli ? "Bağlı" : "Bağlı değil" }
                        Dugme { yazi: (k.ethler[k.acik] || {}).bagli ? "Bağlantıyı Kes" : "Bağlan"
                                onTiklandi: Ayar.ethernetBagla(k.ethler[k.acik].aygit, !k.ethler[k.acik].bagli) } }
                Satir { baslik: "IP adresi"; Bilgi { text: (k.ethler[k.acik] || {}).adres || "—" } }
                Satir { baslik: "Alt ağ maskesi"; Bilgi { text: (k.ethler[k.acik] || {}).adres ? "/" + k.ethler[k.acik].onek : "—" } }
                Satir { baslik: "Yönlendirici"; Bilgi { text: (k.ethler[k.acik] || {}).gecit || "—" } }
                Satir { baslik: "DNS sunucuları"; Bilgi { text: (k.ethler[k.acik] || {}).dns || "—" } }
                Satir { baslik: "IPv6"; visible: !!(k.ethler[k.acik] || {}).ipv6; Bilgi { text: (k.ethler[k.acik] || {}).ipv6 || "" } }
                Satir { baslik: "Bağlantı hızı"; visible: !!(k.ethler[k.acik] || {}).hiz; Bilgi { text: (k.ethler[k.acik] || {}).hiz || "" } }
                Satir { baslik: "Donanım (MAC) adresi"; cizgi: false; Bilgi { text: (k.ethler[k.acik] || {}).mac || "—" } }
            }
            Grup {
                baslik: "IPv4 yapılandırması"
                Satir { baslik: "IPv4'ü yapılandır"
                        Secici { width: 200; secenekler: ["DHCP ile (otomatik)", "Elle"]; currentIndex: k.elle ? 1 : 0; onActivated: (i) => k.elle = i === 1 } }
                Satir { baslik: "IP adresi"; visible: k.elle; Alan { id: adres; width: 200; placeholderText: "192.168.1.50" } }
                Satir { baslik: "Alt ağ (önek)"; visible: k.elle; Alan { id: onek; width: 80; placeholderText: "24" } }
                Satir { baslik: "Yönlendirici"; visible: k.elle; Alan { id: gecit; width: 200; placeholderText: "192.168.1.1" } }
                Satir { baslik: "DNS sunucuları"; aciklama: "Virgülle ayırın; boş bırakılırsa ağdan alınır"
                        Alan { id: dns; width: 200; placeholderText: "1.1.1.1, 8.8.8.8" } }
                Satir { cizgi: false
                        Dugme { yazi: "Vazgeç"; onTiklandi: k.acik = -1 }
                        Dugme { yazi: "Uygula"; birincil: true
                                onTiklandi: Ayar.ethernetAyarla({ baglanti: k.ethler[k.acik].baglanti, aygit: k.ethler[k.acik].aygit,
                                                                  yontem: k.elle ? "manual" : "auto", adres: adres.text.trim(),
                                                                  onek: onek.text.trim(), gecit: gecit.text.trim(), dns: dns.text }) } }
            }
        }

        Grup {
            baslik: "Ayrıntılar"
            Satir { baslik: "Bilgisayar adı"; cizgi: Sistem.durum.wifiVar || Sistem.durum.btVar; Bilgi { text: Sistem.durum.makine } }
            Satir { visible: Sistem.durum.wifiVar || Sistem.durum.btVar; baslik: "Uçak Modu"; aciklama: "Tüm kablosuz bağlantıları kapatır"; cizgi: false
                    Anahtar { acik: !Sistem.durum.wifiAcik && !Sistem.durum.btAcik && (Sistem.durum.wifiVar || Sistem.durum.btVar)
                              onDegisti: (a) => { Sistem.wifiAyarla(!a); Sistem.btAyarla(!a) } } }
        }
    }
}
