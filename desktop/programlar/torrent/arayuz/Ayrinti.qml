import QtQuick
import QtQuick.Controls.Basic as C
import Angora
import "bicim.js" as B
// Seçili torrentin ayrıntıları
Item {
    id: y
    required property var menu
    required property var iletisim
    readonly property var d: T.detay
    readonly property bool dolu: d.anahtar !== undefined
    property alias sekme: sek.secili
    onSekmeChanged: T.sekme(sekme)
    Sekmeler { id: sek; x: 12; y: 8; visible: y.dolu; secenekler: y.width > 620 ? ["Genel", "Dosyalar", "Eşler", "İzleyiciler", "Grafik", "Günlük"] : ["Genel", "Dosya", "Eş", "İzley.", "Hız", "Günlük"]; onSecildi: function (i) { T.sekme(i) } }
    Yz { visible: !y.dolu; anchors.centerIn: parent; color: Tema.metin2; boy: 13; text: "Ayrıntılar için listeden bir torrent seçin" }
    Item {
        id: ic
        anchors.fill: parent; anchors.topMargin: 46; visible: y.dolu
        // ── Genel ──
        Kaydirma {
            anchors.fill: parent; visible: sek.secili === 0; bosluk: 14
            Column {
                width: parent.width; spacing: 14
                Column {
                    width: parent.width; spacing: 6
                    ParcaHaritasi { width: parent.width; veri: T.parca; visible: adet > 0 }
                    Flow {
                        width: parent.width; spacing: 14; visible: T.parca.sayi > 0
                        component Ac: Row { property color renk; property string yazi; property bool cerceve: false; spacing: 5
                            Rectangle { width: 10; height: 10; radius: 2; anchors.verticalCenter: parent.verticalCenter; color: parent.cerceve ? "transparent" : parent.renk; border.color: parent.renk; border.width: parent.cerceve ? 1 : 0 }
                            Yz { boy: 10.5; color: Tema.metin2; text: parent.yazi } }
                        Yz { boy: 10.5; color: Tema.metin2; text: y.d.parcaVar + " / " + y.d.parcaSayi + " parça" + (T.parca.pay > 1 ? ", her kare " + T.parca.pay + " parça" : "") }
                        Ac { renk: B.IND; yazi: "Var" } Ac { renk: Tema.turuncu; yazi: "İniyor" } Ac { renk: Tema.kirmizi; cerceve: true; yazi: "Bağlı eşlerde yok" }
                    }
                }
                Flow {
                    id: kutular
                    width: parent.width; spacing: 10
                    readonly property int adet: Math.max(1, Math.min(3, Math.floor(width / 270)))
                    component Bilgi: Rectangle {
                        id: kt
                        property string baslik
                        property var satirlar: []
                        width: Math.floor((kutular.width - (kutular.adet - 1) * 10) / kutular.adet); height: kc.height + 20; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
                        Column {
                            id: kc
                            x: 12; y: 10; width: parent.width - 24; spacing: 4
                            Yz { text: kt.baslik; font.weight: Font.DemiBold; bottomPadding: 2 }
                            Repeater { model: kt.satirlar.length
                                Item { required property int index; readonly property var s: kt.satirlar[index] || ["", ""]; width: kc.width; height: Tema.yz(17)
                                       Yz { id: ba; height: parent.height; color: Tema.metin2; boy: 11.5; text: parent.s[0] }
                                       Yz { anchors.left: ba.right; anchors.leftMargin: 10; anchors.right: parent.right; height: parent.height; horizontalAlignment: Text.AlignRight; boy: 11.5; elide: Text.ElideMiddle; text: parent.s[1]; font.features: ({ "tnum": 1 }) } } }
                        }
                    }
                    Bilgi { baslik: "Aktarım"; satirlar: y.dolu ? [["Durum", y.d.durumYazi], ["İlerleme", B.yuzde(y.d.oran) + " (" + B.boyut(y.d.inen) + " / " + B.boyut(y.d.boyut) + ")"], ["İndirme hızı", B.hiz0(y.d.ind)], ["Yükleme hızı", B.hiz0(y.d.yuk)],
                            ["Kalan süre", B.sure(y.d.kalan) || "—"], ["İndirilen", B.boyut(y.d.hamInd)], ["Verilen", B.boyut(y.d.hamYuk)], ["Paylaşım oranı", B.ondalik(y.d.paylasim, 2)], ["Boşa giden", B.boyut(y.d.bosa + y.d.bozuk)]] : [] }
                    Bilgi { baslik: "Eşler ve sınırlar"; satirlar: y.dolu ? [["Bağlı tohum", y.d.tohum + (y.d.tohumTop >= 0 ? " (toplam " + y.d.tohumTop + ")" : "")], ["Bağlı eş", y.d.es + (y.d.esTop >= 0 ? " (toplam " + y.d.esTop + ")" : "")],
                            ["Dağıtık kopya", y.d.kopya > 0 ? B.ondalik(y.d.kopya, 2) : "—"], ["İndirme sınırı", y.d.indSinir ? y.d.indSinir + " KB/sn" : "Yok"], ["Yükleme sınırı", y.d.yukSinir ? y.d.yukSinir + " KB/sn" : "Yok"],
                            ["Oran sınırı", y.d.oranSinir < 0 ? "Genel ayar" : y.d.oranSinir ? B.ondalik(y.d.oranSinir, 2) : "Yok"], ["Sıra", y.d.sira >= 0 ? String(y.d.sira + 1) : "—"], ["Etkin süre", B.sure(y.d.etkinSure)], ["Paylaşım süresi", B.sure(y.d.paylasimSure)]] : [] }
                    Bilgi { baslik: "Torrent"; satirlar: y.dolu ? [["Klasör", y.d.klasor], ["Özet", y.d.anahtar], ["Parçalar", y.d.parcaSayi ? y.d.parcaSayi + " × " + Math.round(y.d.parcaBoy / 1024) + " KiB" : "—"], ["Özel", y.d.ozel ? "Evet" : "Hayır"],
                            ["Oluşturan", y.d.yapan || "—"], ["Oluşturulma", B.tarih(y.d.tarih) || "—"], ["Eklenme", B.tarih(y.d.eklenme)], ["Bitiş", B.tarih(y.d.bitis) || "—"], ["Etiket", y.d.etiket || "—"]] : [] }
                }
                Yz { visible: !!y.d.yorum; width: parent.width; wrapMode: Text.Wrap; color: Tema.metin2; maximumLineCount: 12; text: "Açıklama: " + (y.d.yorum || "") }
            }
        }
        // ── Dosyalar ──
        DosyaAgaci {
            anchors.fill: parent; visible: sek.secili === 1; model: visible ? T.dosyalar : null
            onAcKapat: function (x) { T.klasorAc(x) }
            onAc: function (v) { T.dosyaAc(y.d.anahtar, v.yol) }
            onMenu: function (v, mx, my) {
                var id = v.id, yol = v.yol, k = y.d.anahtar
                var o = function (ad, n) { return { yazi: ad, tik: v.oncelik === n, eylem: function () { T.oncelik(id, n) } } }
                y.menu.goster(mx, my, [{ yazi: v.klasor ? "Klasörü Aç" : "Aç", eylem: function () { T.dosyaAc(k, yol) } }, { yazi: "Klasöründe Göster", eylem: function () { T.dosyaGoster(k, yol) } }, { ayrac: true },
                                     o("Yüksek Öncelik", 7), o("Normal", 4), o("Düşük", 1), o("İndirme", 0)])
            }
        }
        Yz { visible: sek.secili === 1 && !y.d.ustveri; anchors.centerIn: parent; color: Tema.metin2; text: "Dosya listesi eşlerden alınıyor" }
        // ── Eşler ──
        Tablo {
            anchors.fill: parent; visible: sek.secili === 2; model: T.esler; ad: "Eşler"; satirY: Tema.yz(24); bosYazi: y.d.durum === "durdu" ? "Torrent durdurulmuş" : "Bağlı eş yok"
            kolonlar: [{ k: "istemci", ad: "İstemci", g: 0 }, { k: "ind", ad: "İndirme", g: 90, sag: true }, { k: "yuk", ad: "Yükleme", g: 90, sag: true }, { k: "yuzde", ad: "Onda", g: 62, sag: true }, { k: "id", ad: "Adres", g: 170, orta: true },
                       { k: "hal", ad: "Durum", g: 110 }, { k: "topInd", ad: "Alınan", g: 78, sag: true }, { k: "topYuk", ad: "Verilen", g: 78, sag: true }, { k: "baglanti", ad: "Bağlantı", g: 130 }, { k: "kaynak", ad: "Kaynak", g: 120 }]
            hucre: function (v, k) {
                if (k === "ind" || k === "yuk") return B.hiz(v[k])
                if (k === "yuzde") return B.yuzde(v.yuzde)
                if (k === "topInd" || k === "topYuk") return v[k] ? B.boyut(v[k]) : ""
                if (k === "hal") return v.iniyor && v.veriyor ? "Alıyor, veriyor" : v.iniyor ? "Veri alınıyor" : v.veriyor ? "Veri veriliyor" : v.tohum ? "Tohum" : "Bekliyor"
                if (k === "baglanti") return (v.web ? "Web" : v.utp ? "uTP" : "TCP") + (v.sifre ? ", şifreli" : "") + (v.gelen ? ", gelen" : "")
                return v[k]
            }
            renk: function (v, k) { return k === "ind" ? B.IND : k === "yuk" ? B.yuk(Tema) : k === "istemci" ? Tema.metin : Tema.metin2 }
            onTikla: function (v, i, tus, dg, mx, my) {
                if (tus !== Qt.RightButton) return
                var ip = v.ip, id = v.id
                y.menu.goster(mx, my, [{ yazi: "Adresi Kopyala", eylem: function () { T.kopyala(id) } }, { yazi: "Eş Ekle…", eylem: y.esEkle }, { ayrac: true }, { yazi: "Bu Oturumda Engelle", eylem: function () { T.esEngelle(ip) } }])
            }
        }
        // ── İzleyiciler ──
        Item {
            anchors.fill: parent; visible: sek.secili === 3
            Row { id: izd; x: 12; spacing: 8; Dugme { yazi: "İzleyici Ekle…"; onTiklandi: izleyiciEkle.open() } Dugme { yazi: "Şimdi Sor"; onTiklandi: T.islem([y.d.anahtar], "sor") } Dugme { yazi: "Eş Ekle…"; onTiklandi: y.esEkle() } }
            Tablo {
                anchors.fill: parent; anchors.topMargin: izd.height + 8; model: T.izleyiciler; ad: "İzleyiciler"; satirY: Tema.yz(24)
                kolonlar: [{ k: "url", ad: "İzleyici", g: 0, orta: true }, { k: "durum", ad: "Durum", g: 220 }, { k: "tohum", ad: "Tohum", g: 64, sag: true }, { k: "es", ad: "Eş", g: 64, sag: true }, { k: "sonraki", ad: "Sonraki", g: 90, sag: true }, { k: "inen", ad: "İndirilmiş", g: 80, sag: true }, { k: "kademe", ad: "Kademe", g: 64, sag: true }]
                hucre: function (v, k) { return k === "sonraki" ? (v.sonraki ? B.sure(v.sonraki) : "") : k === "kademe" ? (v.kademe < 0 ? "" : String(v.kademe + 1)) : typeof v[k] === "number" ? (v[k] < 0 ? "" : String(v[k])) : v[k] }
                renk: function (v, k) { return k === "durum" && v.hata ? Tema.kirmizi : k === "url" ? Tema.metin : Tema.metin2 }
                onTikla: function (v, i, tus, dg, mx, my) {
                    if (tus !== Qt.RightButton || v.sabit) return
                    var u = v.url
                    y.menu.goster(mx, my, [{ yazi: "Adresi Kopyala", eylem: function () { T.kopyala(u) } }, { yazi: "İzleyiciyi Kaldır", eylem: function () { T.izleyiciSil(u) } }])
                }
            }
        }
        // ── Grafik ──
        Item {
            anchors.fill: parent; anchors.margins: 12; anchors.topMargin: 0; visible: sek.secili === 4
            Sekmeler { id: gs; secenekler: ["1 dk", "5 dk", "10 dk"]; secili: 1; ad: "Süre" }
            Row { anchors.right: parent.right; height: gs.height; spacing: 16
                  Yz { height: parent.height; color: B.IND; text: "İndirme " + B.hiz0(y.d.ind || 0) } Yz { height: parent.height; color: B.yuk(Tema); text: "Yükleme " + B.hiz0(y.d.yuk || 0) } }
            Grafik { anchors.fill: parent; anchors.topMargin: gs.height + 8; anahtar: y.d.anahtar || ""; saniye: [60, 300, 600][gs.secili] }
        }
        Gunluk { anchors.fill: parent; visible: sek.secili === 5; tek: true }
    }
    function esEkle() { iletisim.soru("Eş ekle", "Adresi ve portu yazın, örneğin 203.0.113.7:6881", "Bağlan", function (m) { T.esEkle(m) }, { alan: true }) }
    Panel {
        id: izleyiciEkle
        baslik: "İzleyici Ekle"; en: 480; boy: 280
        onOpened: { izm.text = ""; izm.forceActiveFocus() }
        Rectangle {
            anchors.fill: parent; anchors.margins: 20; anchors.topMargin: 48; anchors.bottomMargin: 62; radius: 7; color: Tema.koyu ? "#1C1C1E" : "#FFFFFF"; border.color: izm.activeFocus ? Tema.vurgu : Tema.kenar
            C.ScrollView { anchors.fill: parent; anchors.margins: 2
                C.TextArea { id: izm; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); textFormat: TextEdit.PlainText; background: null; wrapMode: TextEdit.WrapAnywhere; placeholderText: "Her satıra bir adres"; placeholderTextColor: Tema.metin3; Accessible.name: "İzleyici adresleri" } }
        }
        Row { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 16; spacing: 8
              Dugme { yazi: "Vazgeç"; onTiklandi: izleyiciEkle.close() }
              Dugme { yazi: "Ekle"; birincil: true; onTiklandi: { var n = T.izleyiciEkle(izm.text); izleyiciEkle.close(); if (!n) y.iletisim.bilgi("Eklenmedi", "Geçerli ve yeni bir izleyici adresi yok.") } } }
    }
}
