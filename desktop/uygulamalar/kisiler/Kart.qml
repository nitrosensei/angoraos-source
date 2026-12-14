import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Kişi kartı (görüntüleme): büyük profil resmi, ad, şirket; hızlı eylemler; etiketli alanlar.
Item {
    id: k
    property var kisi: ({})
    signal duzenleIstendi
    signal disaAktarIstendi
    readonly property var aylar: ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]

    function tarih(d) {
        var m = /^(\d{4})?-(\d{2})-(\d{2})$/.exec(d || "")
        if (!m) return d || ""
        var s = parseInt(m[3], 10) + " " + aylar[parseInt(m[2], 10) - 1] + (m[1] ? " " + m[1] : "")
        if (m[1]) {
            var b = new Date(), yas = b.getFullYear() - parseInt(m[1], 10)
            if (b.getMonth() + 1 < parseInt(m[2], 10) || (b.getMonth() + 1 === parseInt(m[2], 10) && b.getDate() < parseInt(m[3], 10))) yas--
            if (yas >= 0 && yas < 130) s += "  (" + yas + " yaşında)"
        }
        return s
    }
    function adresYazi(a) {
        return [a.sokak, [a.posta, a.sehir].filter(function (x) { return x }).join(" "), a.bolge, a.ulke]
               .filter(function (x) { return x }).join("\n")
    }
    readonly property var alanlar: {
        var l = [], x = kisi
        if (!x || !x.kimlik) return l
        ;(x.telefonlar || []).forEach(function (t) { l.push({ etiket: t.tur || "telefon", deger: t.deger, tur: "tel" }) })
        ;(x.epostalar || []).forEach(function (e) { l.push({ etiket: e.tur || "e-posta", deger: e.deger, tur: "eposta" }) })
        ;(x.adresler || []).forEach(function (a) { l.push({ etiket: (a.tur ? a.tur + " " : "") + "adres", deger: adresYazi(a), tur: "adres" }) })
        ;(x.webler || []).forEach(function (w) { l.push({ etiket: "web", deger: w, tur: "web" }) })
        if (x.dogum) l.push({ etiket: "doğum günü", deger: tarih(x.dogum), tur: "" })
        if (x.takma) l.push({ etiket: "takma ad", deger: x.takma, tur: "" })
        if (x.not) l.push({ etiket: "not", deger: x.not, tur: "" })
        return l
    }
    readonly property string ilkTel: kisi && kisi.telefonlar && kisi.telefonlar.length ? kisi.telefonlar[0].deger : ""
    readonly property string ilkEposta: kisi && kisi.epostalar && kisi.epostalar.length ? kisi.epostalar[0].deger : ""

    Flickable {
        id: f
        anchors.fill: parent; anchors.bottomMargin: alt.height
        contentHeight: icerik.height + 40; clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { policy: f.contentHeight > f.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
        Column {
            id: icerik
            x: 36; y: 30; width: Math.min(f.width - 72, 560)
            spacing: 22
            Row {
                spacing: 18
                Avatar { boyut: 92; foto: k.kisi.foto || ""; harfler: k.kisi.basHarf || ""; sirket: !!k.kisi.sirketMi }
                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 3
                    width: icerik.width - 110
                    Text { width: parent.width; wrapMode: Text.WordWrap; text: k.kisi.ad || ""; color: Tema.metin
                           font.family: Tema.yazi; font.pixelSize: 24; font.weight: Font.Bold }
                    Text { visible: text !== ""; width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                           text: k.kisi.sirketMi ? "" : [k.kisi.unvan, [k.kisi.bolum, k.kisi.sirket].filter(function (x) { return x }).join(", ")].filter(function (x) { return x }).join(" · ") }
                    Text { color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; topPadding: 2
                           text: (k.kisi.defterGrup && k.kisi.defterGrup !== k.kisi.defterAd ? k.kisi.defterGrup + " · " : "") + (k.kisi.defterAd || "") + (k.kisi.salt ? " · yalnızca okunur" : "") }
                }
            }
            // Hızlı eylemler (iPhone kartındaki gibi)
            Row {
                spacing: 10
                visible: k.ilkTel !== "" || k.ilkEposta !== ""
                EylemDugmesi { simge: 0xF0369; yazi: "mesaj"; etkin: k.ilkTel !== ""; onTiklandi: Kisiler.mesajGonder(k.ilkTel) }
                EylemDugmesi { simge: 0xF01EE; yazi: "e-posta"; etkin: k.ilkEposta !== ""; onTiklandi: Kisiler.epostaGonder(k.ilkEposta) }
                EylemDugmesi { simge: Tema.i.kopyala; yazi: "kopyala"; etkin: k.ilkTel !== "" || k.ilkEposta !== ""
                               onTiklandi: Sistem.panoyaYaz(k.ilkTel || k.ilkEposta) }
            }
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Column {
                width: parent.width; spacing: 14
                Repeater {
                    model: k.alanlar
                    Row {
                        id: al
                        required property var modelData
                        spacing: 14
                        Text { width: 110; horizontalAlignment: Text.AlignRight; text: al.modelData.etiket; color: Tema.metin2
                               font.family: Tema.yazi; font.pixelSize: 12; topPadding: 1; elide: Text.ElideRight }
                        Text {
                            width: icerik.width - 124; wrapMode: Text.WordWrap
                            text: al.modelData.deger
                            color: al.modelData.tur && dfa.containsMouse ? Tema.vurgu : Tema.metin
                            font.family: Tema.yazi; font.pixelSize: 13
                            font.underline: al.modelData.tur !== "" && dfa.containsMouse
                            MouseArea {
                                id: dfa; anchors.fill: parent; hoverEnabled: true; enabled: al.modelData.tur !== ""
                                cursorShape: al.modelData.tur ? Qt.PointingHandCursor : Qt.ArrowCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: (e) => {
                                    var m = al.modelData
                                    if (e.button === Qt.RightButton) {
                                        var g = mapToItem(null, e.x, e.y)
                                        var l = [{ yazi: "Kopyala", simge: Tema.i.kopyala, eylem: function () { Sistem.panoyaYaz(m.deger) } }]
                                        if (m.tur === "tel") l.unshift({ yazi: "Mesaj Gönder", simge: 0xF0369, eylem: function () { Kisiler.mesajGonder(m.deger) } })
                                        menu.goster(g.x, g.y, l)
                                        return
                                    }
                                    if (m.tur === "tel") Kisiler.mesajGonder(m.deger)
                                    else if (m.tur === "eposta") Kisiler.epostaGonder(m.deger)
                                    else if (m.tur === "adres") Kisiler.haritadaAc(m.deger.replace(/\n/g, ", "))
                                    else if (m.tur === "web") Kisiler.webAc(m.deger)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Item {
        id: alt
        anchors.bottom: parent.bottom; width: parent.width; height: 48
        Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
        Row {
            x: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 8
            Dugme { yazi: "Düzenle"; etkin: !k.kisi.salt; onTiklandi: k.duzenleIstendi() }
            Dugme { yazi: "Dışa Aktar…"; simge: 0xF021D; onTiklandi: k.disaAktarIstendi() }
        }
    }
}
