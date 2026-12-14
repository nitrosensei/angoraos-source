import QtQuick
import Angora

// Bluetooth (iOS/macOS gibi): sayfa açıkken yakındaki cihazlar canlı aranır ve bu cihaz başkalarınca görünür +
// eşleştirilebilir olur; sayfa kapanınca ikisi de kapanır. Eşleştirme kodu gerekirse kabuk ortada kart gösterir
// (kabuk/BtEsleme.qml). Kaynak: Sistem.bt (angora/bt_arka.py).
Kaydirma {
    id: k
    readonly property var bt: Sistem.bt
    readonly property var cihazlar: bt.cihazlar
    readonly property var eslesikler: cihazlar.filter(function (c) { return c.eslesik })
    readonly property var yakindakiler: cihazlar.filter(function (c) { return !c.eslesik })
    // Telefonun Bluetooth internet paylaşımı (NAP): adres → {nap, aktif}
    readonly property var tel: Dosya.telefon
    property var paylasim: ({})
    property string paylasimBekleyen: ""
    property var paylasimSorulan: ({})

    // Sayfa önündeyken arama + görünürlük. Kısa süre arkaya geçince (eşleştirme kartına dokunmak gibi) kesilmez.
    readonly property bool onde: Qt.application.state === Qt.ApplicationActive
    property bool etkin: false
    function uygula() {
        var e = Sistem.durum.btAcik === true && (onde || bekleme.running)
        if (e === etkin) return
        etkin = e
        bt.taramaAyarla(e); bt.gorunurAyarla(e)
    }
    onOndeChanged: { if (!onde) bekleme.restart(); else bekleme.stop(); uygula() }
    Timer { id: bekleme; interval: 30000; onTriggered: k.uygula() }
    Connections { target: Sistem; function onDurumDegisti() { k.uygula() } }
    Component.onCompleted: { bt.yenile(); uygula() }
    Component.onDestruction: { bt.taramaAyarla(false); bt.gorunurAyarla(false) }

    function durumYazisi(c) {
        if (c.durum === "esleniyor") return "Eşleştiriliyor…"
        if (c.durum === "baglaniyor") return "Bağlanıyor…"
        if (c.durum === "kesiliyor") return "Bağlantı kesiliyor…"
        var s = c.bagli ? "Bağlı" : "Bağlı değil"
        if (c.pil >= 0) s += " · Pil %" + c.pil
        return s
    }
    onEslesiklerChanged: {
        if (!tel) return
        var yeni = eslesikler.map(function (c) { return c.adres }).filter(function (a) { return !k.paylasimSorulan[a] })
        if (!yeni.length) return
        var s = Object.assign({}, paylasimSorulan); yeni.forEach(function (a) { s[a] = true }); paylasimSorulan = s
        tel.btPaylasimOku(yeni)
    }

    Connections { target: k.bt
        function onIslemBitti(adres, ok, ileti) {
            if (!ok && ileti) {
                var c = k.cihazlar.filter(function (x) { return x.adres === adres })[0]
                iletisim.bilgi((c ? "“" + c.ad + "”" : "Cihaz") + " ile bağlantı kurulamadı", ileti)
            }
        } }
    Connections { target: k.tel
        function onBtPaylasimHazir(m) { var y = Object.assign({}, k.paylasim); for (var a in m) y[a] = m[a]; k.paylasim = y }
        function onIslemBitti(t, b, m) { if (t !== "bt") return; k.paylasimBekleyen = ""
            if (!b) iletisim.bilgi("Telefonun internetine bağlanılamadı", m) } }

    Column {
        width: parent.width; spacing: 18
        Grup {
            Satir { simge: Tema.i.bt; baslik: "Bluetooth"; cizgi: false
                    aciklama: !Sistem.durum.btVar ? "Bluetooth donanımı bulunamadı"
                              : !Sistem.durum.btAcik ? ""
                              : k.bt.gorunur ? "Bu sayfa açıkken “" + (k.bt.adaptorAdi || Sistem.durum.makine) + "” olarak görünüyor"
                              : ""
                    Anahtar { etkin: Sistem.durum.btVar; acik: Sistem.durum.btAcik; onDegisti: (a) => Sistem.btAyarla(a) } }
        }
        Grup {
            visible: Sistem.durum.btAcik === true
            baslik: "Cihazlarım"
            Repeater {
                model: k.eslesikler
                Satir { required property var modelData
                    simge: modelData.simge; simgeRenk: modelData.bagli ? Tema.vurgu : "#8E8E93"
                    baslik: modelData.ad; aciklama: k.durumYazisi(modelData)
                    Dugme { readonly property var pb: k.paylasim[modelData.adres] || ({})
                            visible: !!pb.nap
                            yazi: k.paylasimBekleyen === modelData.adres ? "Bağlanıyor…" : pb.aktif ? "İnternet paylaşımını kapat" : "İnternet paylaşımını kullan"
                            etkin: k.paylasimBekleyen === ""
                            onTiklandi: { k.paylasimBekleyen = modelData.adres; k.tel.btPaylasimKullan(modelData.adres, modelData.ad, !pb.aktif) } }
                    Dugme { yazi: modelData.bagli ? "Bağlantıyı Kes" : "Bağlan"; etkin: modelData.durum === ""
                            onTiklandi: modelData.bagli ? k.bt.baglantiyiKes(modelData.adres) : k.bt.esle(modelData.adres) }
                    Dugme { yazi: "Unut"; etkin: modelData.durum === ""
                            onTiklandi: iletisim.soru("“" + modelData.ad + "” unutulsun mu?",
                                                      "Bu cihazı yeniden kullanmak için baştan eşleştirmeniz gerekir.", "Unut",
                                                      function () { k.bt.unut(modelData.adres) }, { tehlike: true }) } }
            }
            Satir { visible: k.eslesikler.length === 0; baslik: "Eşleştirilmiş cihaz yok"; cizgi: false }
        }
        Grup {
            visible: Sistem.durum.btAcik === true
            baslik: "Yakındaki Cihazlar" + (k.bt.taraniyor ? "  · aranıyor…" : "")
            Repeater {
                model: k.yakindakiler
                Satir { required property var modelData
                    simge: modelData.simge; simgeRenk: "#8E8E93"
                    baslik: modelData.ad; aciklama: modelData.durum ? k.durumYazisi(modelData) : modelData.turAd
                    tiklanir: modelData.durum === ""
                    onTiklandi: k.bt.esle(modelData.adres)
                    Dugme { yazi: modelData.durum ? "Eşleştiriliyor…" : "Eşleştir"; birincil: true; etkin: modelData.durum === ""
                            onTiklandi: k.bt.esle(modelData.adres) } }
            }
            Satir { visible: k.yakindakiler.length === 0; cizgi: false
                    baslik: k.bt.taraniyor ? "Aranıyor…" : "Cihaz bulunamadı"
                    aciklama: "Eşleştirmek istediğiniz cihazı eşleştirme moduna alın; burada görünecektir." }
        }
    }
}
