import QtQuick
import Angora

// Işıklar: MSI Mystic Light düzeni. Solda anakart çizimi (bölge seçimi) ve etkiler, sağda renk, hız, parlaklık.
// Arka uç 'Isik' (isik/arka.py). "Hepsi" seçiliyken bölgeler birlikte değişir, tek bölge seçilince yalnız o.
Pencere {
    id: p
    title: "Işıklar"
    altBaslik: d.var ? d.kart : ""
    width: 1020; height: 760
    minimumWidth: 560; minimumHeight: 460

    readonly property var d: Isik.durum
    readonly property var a: Isik.ayar
    property string bolge: "*"
    readonly property var g: gorunum(bolge)
    readonly property var etki: etkiBul(g.etki)
    readonly property bool gokkusagi: etki.gokkusagi && (g.gokkusagi || !etki.renk)
    readonly property bool genis: width >= 860
    readonly property var paletler: ["#FFFFFF", "#FF3B30", "#FF6A00", "#FFCC00", "#34C759", "#00C7BE", "#0A84FF", "#5E5CE6", "#BF5AF2", "#FF2D92"]
    readonly property var hazirlar: [
        { ad: "Buz", g: { etki: "nefes", hiz: 0, parlaklik: 10, gokkusagi: false, renk: "#5AC8FA" } },
        { ad: "Lav", g: { etki: "nefes", hiz: 1, parlaklik: 10, gokkusagi: false, renk: "#FF3B00" } },
        { ad: "Neon", g: { etki: "renkdalga", hiz: 1, parlaklik: 10, gokkusagi: false, renk: "#FF2D92" } },
        { ad: "Gökkuşağı", g: { etki: "dalga", hiz: 1, parlaklik: 10, gokkusagi: true, renk: "#FFFFFF" } },
        { ad: "Gece", g: { etki: "sabit", hiz: 1, parlaklik: 2, gokkusagi: false, renk: "#FF6A00" } },
        { ad: "Beyaz", g: { etki: "sabit", hiz: 1, parlaklik: 10, gokkusagi: false, renk: "#FFFFFF" } }]
    property real faz: 0
    NumberAnimation on faz { from: 0; to: 1; duration: 4000; loops: Animation.Infinite; running: p.active && p.d.var && Tema.sure(100) > 0 }

    function gorunum(b) { return a.esitle || b === "*" ? a.genel : a.bolgeler[b] || a.genel }
    function etkiBul(k) { return Isik.etkiler.find(function (e) { return e.deger === k }) || { ad: "", renk: true, gokkusagi: false } }
    function ver(d_) { Isik.gorunumVer(p.bolge, d_) }
    // Önizleme rengi: k etkisinin t anında (0..1), şeridin s yerindeki (0..1) hâli
    function ornek(k, renk, gok, t, s) {
        var c = gok ? Qt.hsva((t + s) % 1, 0.9, 1, 1) : Qt.color(renk), q = (t * 2) % 1, a_ = 1
        if (k === "nefes" || k === "nabiz") a_ = 0.15 + 0.85 * Math.pow(Math.sin(Math.PI * q), 2)
        else if (k === "yanson" || k === "enerji") a_ = q < 0.5 ? 1 : 0.1
        else if (k === "cift") a_ = q < 0.15 || (q > 0.3 && q < 0.45) ? 1 : 0.1
        else if (k === "simsek") a_ = [0.02, 0.09, 0.61].some(function (x) { return Math.abs(q - x) < 0.03 }) ? 1 : 0.12
        else if (k === "gecis" || k === "halka") c = Qt.hsva(k === "gecis" ? t : (t * 2 + s) % 1, 0.9, 1, 1)
        else if (k === "ates") { c = Qt.hsva(0.02 + 0.07 * Math.abs(Math.sin(9 * t + 7 * s)), 1, 1, 1); a_ = 0.5 + 0.5 * Math.abs(Math.sin(23 * t + 11 * s)) }
        else if (k === "yigin") a_ = s < q ? 1 : 0.12
        else if (k === "vizor") a_ = Math.max(0.1, 1 - 4 * Math.abs(s - Math.abs(2 * q - 1)))
        else if (["meteor", "ciftmeteor", "gezegen", "kayan", "saat", "renkdalga"].indexOf(k) >= 0) {
            var u = ((q - s) * (k === "ciftmeteor" || k === "kayan" ? 2 : 1) + 2) % 1
            a_ = Math.max(0.1, 1 - u * (k === "renkdalga" ? 1.1 : 2.2))
        }
        return Qt.alpha(c, a_)
    }
    function bolgeRengi(b, faz_) {
        if (!a.acik) return Qt.color("#2A2C32")
        var x = gorunum(b), e = etkiBul(x.etki), c = ornek(x.etki, x.renk, e.gokkusagi && (x.gokkusagi || !e.renk), p.faz, (faz_ - p.faz + 1) % 1)
        return Qt.alpha(c, c.a * (0.3 + 0.07 * x.parlaklik))
    }
    function onayIste() {
        iletisim.soru(d.bilinen ? "Bu kart henüz denenmedi" : "Bu kart tanınmıyor",
            d.bilinen ? "Işıklar bu kartın düzenini biliyor, ama uygulama gerçek bir " + d.kart + " üzerinde denenmedi. Ayarlar kartın kalıcı belleğine yazılmaz. Yine de küçük bir risk vardır."
                      : d.anakart + " bilinen kartlar arasında yok. Yanlış kartta deneme, ışık denetleyicisini bozabilir ve ışıklar bir daha yanmayabilir. Emin değilseniz vazgeçin.",
            "Riski Anladım, Dene", function () { Isik.onayla() }, { tehlike: !d.bilinen })
    }

    araclar: Row {
        spacing: 10; visible: p.d.var
        Text { text: p.a.acik ? "Açık" : "Kapalı"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); anchors.verticalCenter: parent.verticalCenter; Accessible.ignored: true }
        Anahtar { ad: "Bütün ışıklar"; acik: p.a.acik; onDegisti: (v) => Isik.degistir({ acik: v }); anchors.verticalCenter: parent.verticalCenter }
    }

    Column {
        visible: !p.d.var
        anchors.centerIn: parent; width: Math.min(parent.width - 80, 400); spacing: 10
        UygSimge { ad: "angora-isik"; boyut: 72; anchors.horizontalCenter: parent.horizontalCenter }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; color: Tema.metin
               font.family: Tema.yazi; font.pixelSize: Tema.yz(17); font.weight: Font.Bold
               text: p.d.msi ? "Işık denetleyicisi bulunamadı" : "Bu bilgisayarda MSI anakart yok" }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; color: Tema.metin2
               font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
               text: p.d.msi ? p.d.anakart + " kartında USB ile bağlı bir Mystic Light denetleyicisi görünmüyor. 2018 öncesi kartlar başka bir yöntem kullanır ve desteklenmez."
                             : "Işıklar yalnız Mystic Light destekli MSI anakartlarla çalışır." }
    }

    Kaydirma {
        id: kay
        visible: p.d.var
        anchors.fill: parent
        Column {
            width: parent.width; spacing: 16

            Rectangle {
                visible: p.d.hata !== "" || !p.d.izinli
                width: parent.width; height: uyari.height + 24; radius: 10
                color: Qt.alpha(p.d.hata !== "" ? Tema.kirmizi : Tema.vurgu, 0.14)
                Text { id: uyari; x: 14; anchors.verticalCenter: parent.verticalCenter
                       width: parent.width - 28 - (onayD.visible ? onayD.width + 12 : 0)
                       wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                       text: p.d.hata !== "" ? p.d.hata : p.d.bilinen ? "Bu kart tanınıyor ama henüz denenmedi. Siz onaylayana kadar karta bir şey yazılmaz."
                                                                       : "Bu kart tanınmıyor. Siz onaylayana kadar karta bir şey yazılmaz." }
                Dugme { id: onayD; visible: p.d.hata === "" && !p.d.izinli; yazi: "Dene…"; onTiklandi: p.onayIste()
                        anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter }
            }

            Rectangle {
                visible: p.d.ramVar && !p.d.ramIzinli
                width: parent.width; height: 48; radius: 10; color: Qt.alpha(Tema.vurgu, 0.14)
                Text { x: 14; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 40 - ramD.width; elide: Text.ElideRight
                       text: "Işıklı bellek (RAM) bulundu. İsterseniz onu da buradan yönetebilirsiniz."; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                Dugme { id: ramD; yazi: "RAM'i Ekle…"; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                        onTiklandi: iletisim.soru("Bellek ışıkları eklensin mi?", "Bu destek henüz az sayıda bellekte denendi. Yalnız ışık denetleyicisine yazılır, belleğin kimlik çipine dokunulmaz, ayar kalıcı kaydedilmez. Yine de küçük bir risk vardır; açık işlerinizi kaydedin.",
                                                  "Ekle", function () { Isik.ramOnayla() }) }
            }

            Flow {
                width: parent.width; spacing: 16
                Column {
                    id: sol
                    width: p.genis ? parent.width - 292 : parent.width; spacing: 16

                    // Bölgeler: anakart çizimi + adlar
                    Rectangle {
                        width: parent.width; height: 306; radius: 12; color: "#0C0D10"; border.color: Tema.cizgi
                        Cizim {
                            x: 6; y: 10; width: Math.min(350, parent.width - 190); height: parent.height - 20
                            bolgeler: Isik.bolgeler; secili: p.bolge; faz: p.faz; renkOf: p.bolgeRengi
                            onSecildi: (b) => p.bolge = b
                        }
                        Column {
                            anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(230, Math.max(168, parent.width - 376)); spacing: 3
                            Repeater {
                                model: [{ ad: "Hepsi", deger: "*" }].concat(Isik.bolgeler)
                                Rectangle {
                                    id: s
                                    required property var modelData
                                    required property int index
                                    readonly property bool secili: p.bolge === modelData.deger
                                    readonly property bool karisik: modelData.deger === "*" && !p.a.esitle
                                    width: parent.width; height: Math.min(38, 262 / (Isik.bolgeler.length + 1)); radius: 8
                                    color: secili ? Tema.vurgu : sf.containsMouse ? "#16FFFFFF" : "transparent"
                                    activeFocusOnTab: true
                                    Accessible.role: Accessible.Button; Accessible.name: modelData.ad
                                    Accessible.onPressAction: p.bolge = modelData.deger
                                    Keys.onSpacePressed: p.bolge = modelData.deger
                                    OdakHalkasi { }
                                    Rectangle { x: 10; width: 14; height: 14; radius: 7; anchors.verticalCenter: parent.verticalCenter; border.color: "#50FFFFFF"
                                                color: s.karisik ? "transparent" : p.bolgeRengi(s.modelData.deger, (p.faz + s.index * 0.13) % 1) }
                                    Text { x: 33; width: parent.width - 40; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                                           text: s.modelData.ad; color: "white"; font.family: Tema.yazi; font.pixelSize: Tema.yz(12.5); font.weight: s.secili ? Font.DemiBold : Font.Normal; Accessible.ignored: true }
                                    MouseArea { id: sf; anchors.fill: parent; hoverEnabled: true; onClicked: p.bolge = s.modelData.deger }
                                }
                            }
                        }
                    }

                    // Etkiler: her kutuda canlı örnek
                    Column {
                        width: parent.width; spacing: 8
                        Text { text: "Etki"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.DemiBold; leftPadding: 4 }
                        Grid {
                            id: izgara
                            width: parent.width; columnSpacing: 8; rowSpacing: 8
                            columns: Math.max(2, Math.floor((width + 8) / 130))
                            Repeater {
                                model: Isik.etkiler
                                Rectangle {
                                    id: e
                                    required property var modelData
                                    readonly property bool secili: p.g.etki === modelData.deger
                                    readonly property bool gok: modelData.gokkusagi && (p.g.gokkusagi || !modelData.renk)
                                    width: (izgara.width - 8 * (izgara.columns - 1)) / izgara.columns; height: 62; radius: 10
                                    color: secili ? Tema.secimSoluk : ef.containsMouse ? Tema.yuzey2 : Tema.yuzey
                                    border.width: secili ? 2 : 1; border.color: secili ? Tema.vurgu : Tema.cizgi
                                    activeFocusOnTab: true
                                    Accessible.role: Accessible.RadioButton; Accessible.name: modelData.ad; Accessible.checked: secili
                                    Accessible.onPressAction: p.ver({ etki: modelData.deger })
                                    Keys.onSpacePressed: p.ver({ etki: modelData.deger })
                                    OdakHalkasi { }
                                    Rectangle {
                                        x: 9; y: 10; width: parent.width - 18; height: 16; radius: 8; color: "#101114"
                                        Row { anchors.centerIn: parent; spacing: 3
                                            Repeater { model: 8; Rectangle { required property int index; width: Math.min(9, (e.width - 48) / 8); height: width; radius: width / 2
                                                                             color: p.ornek(e.modelData.deger, p.g.renk, e.gok, p.faz, index / 8) } } }
                                    }
                                    Text { x: 6; width: parent.width - 12; anchors.bottom: parent.bottom; anchors.bottomMargin: 10; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                           text: e.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); font.weight: e.secili ? Font.DemiBold : Font.Normal; Accessible.ignored: true }
                                    MouseArea { id: ef; anchors.fill: parent; hoverEnabled: true; onClicked: p.ver({ etki: e.modelData.deger }) }
                                }
                            }
                        }
                    }
                }

                Column {
                    width: p.genis ? 276 : parent.width; spacing: 16
                    Grup {
                        baslik: p.bolge === "*" ? "Bütün ışıklar" : (Isik.bolgeler.find(function (b) { return b.deger === p.bolge }) || { ad: "" }).ad
                        altyazi: p.bolge === "*" && !p.a.esitle ? "Bölgeler şu an ayrı ayarlı. Buradan yapılan değişiklik hepsini eşitler." : ""
                        Item {
                            visible: !p.gokkusagi; width: parent.width; height: visible ? renkS.height + 28 : 0
                            Column {
                                id: renkS
                                x: 14; y: 14; width: parent.width - 28; spacing: 14
                                RenkCemberi { anchors.horizontalCenter: parent.horizontalCenter; renk: p.g.renk
                                              onSecildi: (c) => p.ver({ renk: String(c).toUpperCase().slice(0, 7) }) }
                                Grid {
                                    anchors.horizontalCenter: parent.horizontalCenter; columns: 5; spacing: 10
                                    Repeater {
                                        model: p.paletler
                                        Rectangle {
                                            id: r
                                            required property string modelData
                                            readonly property bool secili: p.g.renk === modelData
                                            width: 32; height: 32; radius: 16; color: modelData
                                            border.width: secili ? 3 : 1; border.color: secili ? Tema.metin : Tema.kenar
                                            activeFocusOnTab: true
                                            Accessible.role: Accessible.Button; Accessible.name: "Renk " + modelData
                                            Accessible.onPressAction: p.ver({ renk: modelData })
                                            Keys.onSpacePressed: p.ver({ renk: modelData })
                                            OdakHalkasi { }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: p.ver({ renk: r.modelData }) }
                                        }
                                    }
                                }
                            }
                        }
                        Satir { visible: p.etki.gokkusagi && p.etki.renk; height: visible ? 42 : 0; baslik: "Gökkuşağı"
                                Anahtar { acik: p.g.gokkusagi; onDegisti: (v) => p.ver({ gokkusagi: v }) } }
                        Satir { visible: p.gokkusagi && !p.etki.renk; height: visible ? 52 : 0; baslik: "Renkler"; aciklama: "Bu etki bütün renkleri kendisi dolaşır" }
                        Item {
                            width: parent.width; height: ayarS.height + 26
                            Column {
                                id: ayarS
                                x: 12; y: 12; width: parent.width - 24; spacing: 12
                                Text { text: "Parlaklık  %" + p.g.parlaklik * 10; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
                                Kaydirici { id: parlak; ad: "Parlaklık"; width: parent.width; deger: p.g.parlaklik / 10; solSimge: Tema.i.parlak
                                            onBirakildi: (v) => p.ver({ parlaklik: Math.round(v * 10) }) }
                                Text { visible: hizS.visible; text: "Hız"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
                                Sekmeler { id: hizS; ad: "Hız"; visible: p.g.etki !== "sabit"; secenekler: ["Yavaş", "Orta", "Hızlı"]; secili: p.g.hiz; onSecildi: (i) => p.ver({ hiz: i }) }
                            }
                        }
                    }
                    Column {
                        width: parent.width; spacing: 8
                        Text { text: "Hazır görünümler"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.DemiBold; leftPadding: 4 }
                        Flow { width: parent.width; spacing: 8
                               Repeater { model: p.hazirlar; Dugme { required property var modelData; yazi: modelData.ad; onTiklandi: p.ver(modelData.g) } } }
                    }
                    Grup {
                        altyazi: "Kartın kalıcı belleğine yazılmaz: bazı kartlarda bu ışıkları bozabiliyor. Bilgisayar açılırken kısa süre eski ışıklar görünebilir."
                        Satir { baslik: "Oturum açılınca uygula"
                                Anahtar { acik: p.a.oturumda; onDegisti: (v) => Isik.degistir({ oturumda: v }) } }
                        Satir { baslik: p.d.denendi ? "Bu kartta denendi" : p.d.bilinen ? "Tanınıyor, denenmedi" : "Tanınmıyor"; cizgi: false
                                aciklama: p.d.surum !== "" ? "Denetleyici yazılımı " + p.d.surum : "" }
                    }
                }
            }
        }
    }
    // Kaydırıcı ve sekme kullanıcı dokununca bağını kaybeder: bölge ya da ayar değişince yeniden yazılır
    onGChanged: { if (!parlak.basili) parlak.deger = g.parlaklik / 10; hizS.secili = g.hiz }

    Iletisim { id: iletisim }
}
