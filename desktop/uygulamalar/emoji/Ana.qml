import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora
import Angora.Memoji3B

// Emoji ve Simgeler (macOS ⌃⌘Boşluk): arama, kategoriler, son kullanılanlar, ten rengi.
// Seçilen emoji panoya konur, pencere kapanır ve odaktaki uygulamaya yapıştırılır.
Window {
    id: w
    visible: true
    width: 392; height: 452
    color: "transparent"
    title: "Emoji ve Simgeler"
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityExclusive
    LS.Window.exclusionZone: -1
    LS.Window.scope: "angora-emoji"
    // Çapa yoksa katman penceresi bütün ekrana yayılıyordu; çapasız = kendi boyunda, ortada
    LS.Window.anchors: LS.Window.AnchorNone

    readonly property var tum: Emoji.liste()
    property var sonlar: Emoji.sonlar()
    property string grup: sonlar.length ? "Son" : "Yüzler"
    property string ara: ""
    property int ton: Number(Sistem.ayarlar.emoji_ton || 0)     // 0: sarı, 1-5: açıktan koyuya
    property string uzerinde: ""
    // Kimliği olmayan (Mark 1) kayıtlara kimlik ver: çıkartma önbelleği kimliğe göre tutulur
    readonly property var memojiler: {
        var l = Emoji.memojiler(), degisti = false
        for (var i = 0; i < l.length; i++)
            if (!l[i].kimlik) { l[i].kimlik = "m" + Date.now().toString(36) + i; degisti = true }
        if (degisti) Emoji.memojiKaydet(l)
        return l
    }
    readonly property var ifadeler: cizici.ifadeListesi.map(function (x) { return x[0] })
    readonly property var ifadeAdlari: { var s = {}; cizici.ifadeListesi.forEach(function (x) { s[x[0]] = x[1] }); return s }
    readonly property var gruplar: [["Son", "🕘"], ["Memoji", "🧑"], ["Yüzler", "😀"], ["İnsanlar", "👋"], ["Hayvanlar ve Doğa", "🐻"], ["Yiyecek ve İçecek", "🍔"],
                                    ["Etkinlikler", "⚽"], ["Seyahat ve Yerler", "🚗"], ["Nesneler", "💡"], ["Semboller", "❤️"], ["Bayraklar", "🏁"]]
    readonly property var gorunen: {
        var k = ara.trim().toLocaleLowerCase("tr"), l = []
        if (k !== "") {
            var p = k.split(/\s+/)
            for (var i = 0; i < tum.length && l.length < 240; i++) {
                var m = (tum[i].a + " " + tum[i].k).toLocaleLowerCase("tr"), tamam = true
                for (var j = 0; j < p.length; j++) if (m.indexOf(p[j]) < 0) { tamam = false; break }
                if (tamam) l.push(tum[i])
            }
            return l
        }
        if (grup === "Son") return sonlar.map(function (e) { return { e: e, a: "", t: null } })
        return tum.filter(function (x) { return x.g === grup })
    }
    function goster(x) { return (x.t && ton > 0 && x.t.length >= ton) ? x.t[ton - 1] : x.e }
    function sec(e) { Emoji.sec(e) }

    Rectangle {
        anchors.fill: parent
        radius: 14
        color: Tema.koyu ? "#F2232325" : "#F7F7F7F9"
        border.color: Tema.koyu ? "#50000000" : "#26000000"

        Alan {
            id: aramaAlani
            x: 12; y: 12; width: parent.width - 24
            simge: Tema.i.ara
            placeholderText: "Ara"
            focus: true
            onTextChanged: w.ara = text
            Keys.onEscapePressed: Qt.quit()
            Keys.onReturnPressed: if (w.gorunen.length) w.sec(w.goster(w.gorunen[0]))
            Keys.onDownPressed: izgara.forceActiveFocus()
            Component.onCompleted: forceActiveFocus()
        }

        // Kategori sekmeleri
        Row {
            id: sekmeler
            x: 8; y: aramaAlani.y + aramaAlani.height + 8
            visible: w.ara === ""
            Repeater {
                model: w.gruplar
                Rectangle {
                    required property var modelData
                    width: (w.width - 16) / w.gruplar.length; height: 30; radius: 7
                    color: w.grup === modelData[0] ? (Tema.koyu ? "#2EFFFFFF" : "#1A000000") : "transparent"
                    Text { anchors.centerIn: parent; text: modelData[1]; font.family: "Noto Color Emoji"; font.pixelSize: 16
                           opacity: w.grup === modelData[0] ? 1 : 0.55 }
                    MouseArea { anchors.fill: parent; onClicked: { w.grup = modelData[0]; izgara.positionViewAtBeginning() } }
                }
            }
        }
        Text {
            x: 16; y: sekmeler.y + (w.ara === "" ? 36 : 0)
            text: w.ara !== "" ? (w.gorunen.length ? "Sonuçlar" : "Sonuç yok") : (w.grup === "Son" ? "Sık Kullanılanlar" : w.grup)
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold
        }

        GridView {
            id: izgara
            x: 8; y: sekmeler.y + (w.ara === "" ? 54 : 18)
            width: parent.width - 16; height: parent.height - y - 44
            visible: w.ara !== "" || w.grup !== "Memoji"
            cellWidth: width / 8; cellHeight: cellWidth
            clip: true
            model: w.gorunen
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationWraps: false
            Keys.onReturnPressed: if (currentIndex >= 0) w.sec(w.goster(w.gorunen[currentIndex]))
            Keys.onEscapePressed: Qt.quit()
            highlight: Rectangle { radius: 8; color: Tema.secimSoluk }
            highlightMoveDuration: 0
            delegate: Item {
                required property var modelData
                required property int index
                width: izgara.cellWidth; height: izgara.cellHeight
                Rectangle { anchors.fill: parent; anchors.margins: 2; radius: 8; color: em.containsMouse ? (Tema.koyu ? "#26FFFFFF" : "#14000000") : "transparent" }
                Text { anchors.centerIn: parent; text: w.goster(modelData); font.family: "Noto Color Emoji"; font.pixelSize: 26 }
                MouseArea { id: em; anchors.fill: parent; hoverEnabled: true
                            onContainsMouseChanged: if (containsMouse) w.uzerinde = modelData.a || ""
                            onClicked: w.sec(w.goster(modelData)) }
            }
        }

        // Memoji: her kayıtlı Memoji için 14 ifadelik 3B çıkartma (Memoji Stüdyosu kaydederken PNG olarak önbelleğe
        // yazar; eksikse burada üretilir). Tıklayınca resim olarak yapıştırılır.
        Flickable {
            id: memojiAlan
            x: 8; y: sekmeler.y + 54
            width: parent.width - 16; height: parent.height - y - 44
            visible: w.ara === "" && w.grup === "Memoji"
            contentHeight: mk.height; clip: true; boundsBehavior: Flickable.StopAtBounds
            onVisibleChanged: if (visible) cizici.eksikleriUret()
            Column {
                id: mk; width: parent.width; spacing: 8
                Repeater {
                    model: w.memojiler
                    Grid {
                        id: mg
                        required property var modelData
                        required property int index
                        columns: 4; width: parent.width
                        Repeater {
                            model: w.ifadeler
                            Item {
                                id: hucre
                                required property var modelData
                                // tablette 3B çıkartma çizilmez: kendi çıkartması (masaüstünde üretilmiş) yoksa en yakın hazır yüzünki
                                readonly property string kendi: Emoji.cikartmaYolu(mg.modelData.kimlik || "memoji", modelData)
                                readonly property string yol: !w.hazirResim || !cekim.bosMu(kendi) ? kendi
                                    : "/usr/share/angora/memoji3b/hazir/" + w.enYakinHazir(mg.modelData) + "/" + modelData + ".png"
                                width: memojiAlan.width / 4; height: width
                                Rectangle { anchors.fill: parent; anchors.margins: 2; radius: 10; color: ma.containsMouse ? (Tema.koyu ? "#26FFFFFF" : "#14000000") : "transparent" }
                                Image {
                                    anchors.fill: parent; anchors.margins: 6
                                    source: cizici.hazir[hucre.yol] || (Emoji.dosyaVar(hucre.yol) ? Emoji.adres(hucre.yol) : "")
                                    cache: false; asynchronous: true; smooth: true; mipmap: true
                                }
                                MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true
                                    onContainsMouseChanged: if (containsMouse) w.uzerinde = w.ifadeAdlari[hucre.modelData] + " Memoji"
                                    onClicked: if (Emoji.dosyaVar(hucre.yol)) Emoji.cikartmaSec(hucre.yol) }
                            }
                        }
                    }
                }
                // Yeni / düzenle
                Rectangle {
                    width: parent.width; height: w.memojiler.length ? 40 : 150; radius: 10
                    color: yn.containsMouse ? (Tema.koyu ? "#26FFFFFF" : "#14000000") : "transparent"
                    border.color: Tema.cizgi
                    Column { anchors.centerIn: parent; spacing: 6
                        Text { anchors.horizontalCenter: parent.horizontalCenter; visible: !w.memojiler.length; text: "Henüz Memoji'niz yok"
                               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13
                               text: w.memojiler.length ? "Memoji'yi düzenle ya da yenisini oluştur…" : "Memoji Stüdyosu'nda oluşturun" } }
                    MouseArea { id: yn; anchors.fill: parent; hoverEnabled: true
                                onClicked: { Sistem.calistir(w.memojiler.length ? ["angora-memoji", "--duzenle", "0"] : ["angora-memoji"]); Qt.quit() } }
                }
            }
        }

        // Alt çubuk: üzerine gelinen emojinin adı + ten rengi
        Rectangle { x: 0; y: parent.height - 40; width: parent.width; height: 1; color: Tema.cizgi }
        Text {
            x: 14; y: parent.height - 28; width: parent.width - tonlar.width - 34; elide: Text.ElideRight
            text: w.uzerinde; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
        }
        Row {
            id: tonlar
            anchors.right: parent.right; anchors.rightMargin: 12; y: parent.height - 31; spacing: 4
            Repeater {
                model: ["✋", "✋🏻", "✋🏼", "✋🏽", "✋🏾", "✋🏿"]
                Rectangle {
                    required property string modelData
                    required property int index
                    width: 22; height: 22; radius: 6; color: w.ton === index ? Tema.secimSoluk : "transparent"
                    Text { anchors.centerIn: parent; text: modelData; font.family: "Noto Color Emoji"; font.pixelSize: 13 }
                    MouseArea { anchors.fill: parent; onClicked: { w.ton = index; Sistem.ayarla("emoji_ton", index) } }
                }
            }
        }
    }

    // Görünmez 3B çizici: önbellekte olmayan çıkartmaları sırayla üretip PNG olarak kaydeder (masaüstü).
    // Tablette (PowerVR, OpenGL ES) Qt Quick 3D çekimi boş/eski veriyor: hiç 3B çekim yapılmaz, önceden çizilmiş hazır
    // yüz resimleri kullanılır (desktop/memoji3b/hazir_uret.py; kural Memoji Stüdyosu'yla aynı).
    readonly property bool hazirResim: typeof Sistem !== "undefined" && Sistem !== null && Sistem.durum.mobil === true
    MemojiCekim { id: cekim }
    function enYakinHazir(m) {
        var l = cizici.hazirYuzler
        if (m && m.hazir) for (var i = 0; i < l.length; i++) if (l[i].kod === m.hazir) return m.hazir
        var en = "varsayilan", enPuan = 0
        for (var j = 0; j < l.length; j++) {
            var a = l[j].a, puan = 0
            for (var k in a) if (k !== "ince" && JSON.stringify(m[k]) === JSON.stringify(a[k])) puan += (k === "sac" || k === "ten" || k === "sakal") ? 2 : 1
            if (puan > enPuan) { enPuan = puan; en = l[j].kod }
        }
        return en
    }
    Memoji3B {
        id: cizici
        x: -4000; width: 512; height: 512       // 256 px çıkartma: 2x çizilip küçültülür
        visible: !w.hazirResim
        canli: false; kaliteli: true
        property var hazir: ({})
        property var kuyruk: []
        property var is_: null
        function eksikleriUret() {
            if (kuyruk.length || is_ || w.hazirResim) return
            var l = []
            for (var i = 0; i < w.memojiler.length; i++)
                for (var j = 0; j < w.ifadeler.length; j++) {
                    var yol = Emoji.cikartmaYolu(w.memojiler[i].kimlik || "memoji", w.ifadeler[j])
                    if (!Emoji.dosyaVar(yol)) l.push({ ayar: w.memojiler[i], ifade: w.ifadeler[j], yol: yol })
                }
            kuyruk = l
            siradaki()
        }
        function siradaki() {
            if (!kuyruk.length) { is_ = null; return }
            is_ = kuyruk.shift()
            ayar = is_.ayar
            ifadeUygula(is_.ifade)
            cekZaman.restart()
        }
        Timer {
            id: cekZaman; interval: 40
            onTriggered: cizici.grabToImage(function (r) {
                var i = cizici.is_
                r.saveToFile(i.yol)
                var h = Object.assign({}, cizici.hazir); h[i.yol] = Emoji.adres(i.yol) + "?1"; cizici.hazir = h
                cizici.siradaki()
            }, Qt.size(256, 256))
        }
    }
    Component.onCompleted: if (w.grup === "Memoji") cizici.eksikleriUret()
}
