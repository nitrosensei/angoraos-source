import QtQuick
import Angora

// Şarkı listesi sayfaları: Şarkılar (tüm kitaplık), çalma listesi, akıllı listeler, beğenilenler, tür.
// Görüntülenen şarkılar Muzik.sarkiModeli'dir; Ana sayfayı açarken Muzik.sarkilariGoster() çağırır.
Item {
    id: s
    property var ana
    property string tur: "hepsi"
    property int listeKimligi: -1
    property string deger: ""
    readonly property var liste: listeKimligi >= 0 ? (Muzik.listeler, Muzik.liste(listeKimligi)) : ({})
    readonly property var oz: Muzik.gorunumOzet
    readonly property string baslik: tur === "hepsi" ? "Şarkılar" : tur === "liste" ? (liste.ad || "") : tur === "encok" ? "En Çok Dinlenenler"
                                     : tur === "son" ? "Son Çalınanlar" : tur === "begenilen" ? "Beğenilen Şarkılar" : deger
    readonly property var kapaklar: oz.kapaklar || []
    readonly property int simge: tur === "encok" ? 0xF0128 : tur === "son" ? 0xF02DA : tur === "begenilen" ? 0xF02D1 : tur === "tur" ? 0xF0832 : 0xF0CB8
    readonly property string bilgi: {
        var n = Muzik.sarkiModeli.sayi
        if (tur === "hepsi") return n + " şarkı · " + (Muzik.ozet.sureYazi || "") + " · " + Tema.boyutYazi(Muzik.ozet.boyut || 0)
        return n + " şarkı" + (n ? ", " + (oz.sureYazi || "") : "")
    }
    readonly property string ust: tur === "liste" ? "ÇALMA LİSTESİ" : tur === "tur" ? "TÜR" : "AKILLI LİSTE"

    // Şarkılar: üstte başlık + sıralanabilir tablo
    Item {
        id: hepsiBaslik
        visible: s.tur === "hepsi"
        width: parent.width; height: visible ? 86 : 0
        Text { x: 28; anchors.bottom: parent.bottom; anchors.bottomMargin: 30; text: "Şarkılar"; color: Tema.metin
               font.family: Tema.yazi; font.pixelSize: 28; font.weight: Font.Bold }
        Text { x: 28; anchors.bottom: parent.bottom; anchors.bottomMargin: 12; text: s.bilgi; color: Tema.metin2
               font.family: Tema.yazi; font.pixelSize: 12 }
    }

    Component {
        id: kahraman
        Item {
            width: parent ? parent.width : 400; height: 300
            Row {
                x: 32; y: 30; spacing: 26
                Kapak { id: kk; width: 216; height: 216; yaricap: 8; golge: true; kaynaklar: s.kapaklar; simge: s.simge
                        renk1: s.tur !== "liste" ? Qt.lighter(s.ana.tint, 1.25) : (Tema.koyu ? "#4A4A4E" : "#E4E4E9")
                        renk2: s.tur !== "liste" ? Qt.darker(s.ana.tint, 1.35) : (Tema.koyu ? "#363639" : "#D2D2D8") }
                Column {
                    anchors.bottom: kk.bottom; anchors.bottomMargin: 4
                    width: s.width - 64 - 26 - 216
                    spacing: 4
                    Text { text: s.ust; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.6 }
                    Text { width: parent.width; text: s.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 28; font.weight: Font.Bold
                           elide: Text.ElideRight
                           MouseArea { anchors.fill: parent; enabled: s.tur === "liste"; onDoubleClicked: s.ana.listeAdlandirIste(s.listeKimligi, s.liste.ad) } }
                    Text { text: s.bilgi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                    Item { width: 1; height: 12 }
                    Row {
                        spacing: 10
                        AnaDugme { ana: s.ana; yazi: "Çal"; simge: 0xF040A; birincil: true; etkin: Muzik.sarkiModeli.sayi > 0
                                   onTiklandi: Muzik.cal(Muzik.sarkiModeli.kimlikler(), 0) }
                        AnaDugme { ana: s.ana; yazi: "Karıştır"; simge: 0xF049D; etkin: Muzik.sarkiModeli.sayi > 0
                                   onTiklandi: Muzik.calKarisik(Muzik.sarkiModeli.kimlikler()) }
                        AnaDugme { visible: s.tur === "liste"; ana: s.ana; simge: 0xF01D8; genis: false
                                   onTiklandi: { var q = mapToItem(null, 0, height + 4); s.ana.listeMenusu(s.listeKimligi, q.x, q.y) } }
                    }
                }
            }
        }
    }

    SarkiTablosu {
        id: tablo
        anchors.top: hepsiBaslik.bottom; anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        ana: s.ana
        model: Muzik.sarkiModeli
        siralanir: s.tur === "hepsi" || s.tur === "begenilen" || s.tur === "tur"
        listeKimligi: s.tur === "liste" ? s.listeKimligi : -1
        ustBilesen: s.tur === "hepsi" ? null : kahraman
        sutunlar: s.tur === "hepsi" || s.tur === "tur" || s.tur === "begenilen" ? s.ana.tumSutunlar
                 : s.tur === "encok" ? [{ alan: "baslik", ad: "Ad", agirlik: 3 }, { alan: "sanatci", ad: "Sanatçı", agirlik: 2 },
                                        { alan: "album", ad: "Albüm", agirlik: 2 }, { alan: "calma", ad: "Çalma", en: 64, sag: true },
                                        { alan: "sure", ad: "Süre", en: 62, sag: true }]
                 : s.tur === "son" ? [{ alan: "baslik", ad: "Ad", agirlik: 3 }, { alan: "sanatci", ad: "Sanatçı", agirlik: 2 },
                                      { alan: "album", ad: "Albüm", agirlik: 2 }, { alan: "sonCalma", ad: "Son Çalma", en: 110, sag: true },
                                      { alan: "sure", ad: "Süre", en: 62, sag: true }]
                 : [{ alan: "baslik", ad: "Ad", agirlik: 3 }, { alan: "sanatci", ad: "Sanatçı", agirlik: 2 },
                    { alan: "album", ad: "Albüm", agirlik: 2 }, { alan: "sure", ad: "Süre", en: 62, sag: true }]
        focus: true
    }

    // Boş çalma listesi / akıllı liste
    Column {
        visible: Muzik.sarkiModeli.sayi === 0 && s.tur !== "hepsi"
        anchors.horizontalCenter: parent.horizontalCenter
        y: 330; spacing: 6
        Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14
               text: s.tur === "liste" ? "Bu çalma listesi boş" : s.tur === "begenilen" ? "Henüz beğendiğiniz şarkı yok" : "Henüz dinleme geçmişi yok" }
        Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12
               text: s.tur === "liste" ? "Şarkıları kitaplıktan bu listeye sürükleyin ya da sağ tıklayıp “Çalma Listesine Ekle”yi seçin."
                     : s.tur === "begenilen" ? "Çalan şarkının yanındaki kalbe dokunarak beğenebilirsiniz."
                     : "Dinledikçe şarkılarınız burada kendiliğinden sıralanır." }
    }
}
