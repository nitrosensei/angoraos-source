import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora
import ".."

// Spotlight (iOS): ana ekranda ızgarayı aşağı çekince açılır, çekerken parmağı izler. Uygulamalar, Ayarlar bölümleri,
// ev dizinindeki dosyalar ve hesap makinesi. Boşken son kullanılan uygulamalar (gerçek kullanım sırası).
Window {
    id: w
    color: "transparent"
    title: "Angora Arama"
    visible: kabuk.aramaIlerleme > 0 && kabuk.evde && !kabuk.kilitli
    LS.Window.layer: LS.Window.LayerTop
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: 0
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityOnDemand   // yalnız arama açıkken görünür
    LS.Window.scope: "angora-arama"

    readonly property real p: kabuk.aramaIlerleme
    readonly property real en: Math.min(width - 32, kabuk.genis ? 620 : width - 32)
    onVisibleChanged: if (!visible) alan.text = ""
    Connections {
        target: kabuk
        function onAramaChanged() { if (kabuk.arama) { alan.forceActiveFocus(); Qt.inputMethod.show() } else Qt.inputMethod.hide() }
    }

    // ── Sonuçlar ──
    readonly property string sorgu: alan.text.trim()
    readonly property var sonuclar: {
        var q = sorgu
        if (!q) return []
        var l = [], k = q.toLocaleLowerCase("tr")
        // Hesap makinesi
        if (/^[\d\s+\-*/().,%^]+$/.test(q) && /\d/.test(q) && /[+\-*/^%]/.test(q)) {
            try {
                var s = Function('"use strict"; return (' + q.replace(/,/g, ".").replace(/\^/g, "**") + ')')()
                if (isFinite(s)) l.push({ tur: "hesap", ad: String(Math.round(s * 1e10) / 1e10).replace(".", ","), alt: q + " =" })
            } catch (e) { }
        }
        var u = Sistem.uygulamalar, uyg = []
        for (var i = 0; i < u.length; i++) {
            var ad = u[i].ad.toLocaleLowerCase("tr")
            var puan = ad.indexOf(k) === 0 ? 0 : ad.indexOf(" " + k) >= 0 ? 1 : ad.indexOf(k) >= 0 ? 2
                     : (u[i].anahtar || "").toLocaleLowerCase("tr").indexOf(k) >= 0 ? 3 : -1
            if (puan >= 0) uyg.push({ tur: "uyg", ad: u[i].ad, alt: "Uygulama", simge: u[i].simge, id: u[i].id, puan: puan })
        }
        uyg.sort(function (a, b) { return a.puan - b.puan || a.ad.localeCompare(b.ad, "tr") })
        l = l.concat(uyg.slice(0, 8))
        var dd = Sistem.durum
        var ayarlar = [["Wi‑Fi", "wifi"], ["Bluetooth", "bluetooth"], ["Ses", "ses"], ["Ekran ve Parlaklık", "ekran"], ["Duvar Kâğıdı", "duvar"],
                       ["Görünüm", "gorunum"], ["Klavye", "klavye"], ["Tarih ve Saat", "saat"], ["Pil", "pil"], ["Bildirimler", "bildirim"],
                       ["Gizlilik ve Güvenlik", "gizlilik"], ["Yazılım Güncelleme", "guncelleme"], ["Hakkında", "hakkinda"],
                       ["Depolama", "depolama"], ["Erişilebilirlik", "erisim"]]
            .filter(function (a) { return !(a[1] === "wifi" && !dd.wifiVar) && !(a[1] === "bluetooth" && !dd.btVar)
                                          && !(a[1] === "pil" && !(dd.pil >= 0)) })
        for (var j = 0; j < ayarlar.length; j++)
            if (ayarlar[j][0].toLocaleLowerCase("tr").indexOf(k) >= 0)
                l.push({ tur: "ayar", ad: ayarlar[j][0], alt: "Ayarlar", simge: "angora-ayarlar", id: ayarlar[j][1] })
        var dosyalar = q.length >= 2 ? Sistem.dosyaAra(q) : []
        for (var m = 0; m < dosyalar.length; m++)
            l.push({ tur: "dosya", ad: dosyalar[m].ad, alt: dosyalar[m].konum, simge: dosyalar[m].simge, id: dosyalar[m].yol })
        return l
    }
    readonly property var sonKullanilan: {
        var l = [], son = kabuk.a.son_uygulamalar || []
        for (var i = 0; i < son.length && l.length < (kabuk.genis ? 8 : 4); i++) {
            var u = Sistem.uygulama(son[i])
            if (u && u.id) l.push(u)
        }
        return l
    }
    function calistir(s) {
        if (!s) return
        if (s.tur === "uyg") kabuk.uygulamaAc(s.id)
        else if (s.tur === "ayar") Sistem.ayarlariAc(s.id)
        else if (s.tur === "dosya") Sistem.ac(s.id)
        else if (s.tur === "hesap") Sistem.panoyaYaz(s.ad)
        kabuk.aramaKapat()
    }

    // Arka plana dokunma kapatır (sonuçlar boşken her yer)
    MouseArea { anchors.fill: parent; onClicked: kabuk.aramaKapat() }

    Item {
        id: kutu
        width: w.en
        anchors.horizontalCenter: parent.horizontalCenter
        y: 14 - 70 * (1 - w.p)
        opacity: Math.min(1, w.p * 1.6)
        height: parent.height - y

        // Arama alanı
        Item {
            id: alanKutu
            width: parent.width; height: 46
            Rectangle { anchors.fill: parent; radius: 14; color: Tema.koyu ? "#B31C1C1E" : "#D9F2F2F7"
                        border.width: 0.5; border.color: Tema.koyu ? "#33FFFFFF" : "#1A000000" }
            Simge { x: 14; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.ara; boyut: 20; color: Tema.metin2 }
            TextInput {
                id: alan
                x: 44; width: parent.width - 44 - (temizle.visible ? 40 : 14); anchors.verticalCenter: parent.verticalCenter
                color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17
                selectionColor: Tema.vurgu; clip: true
                inputMethodHints: Qt.ImhNoPredictiveText
                onAccepted: if (w.sonuclar.length) w.calistir(w.sonuclar[0])
                Keys.onEscapePressed: kabuk.aramaKapat()
                Text { visible: !alan.text; text: "Ara"; color: Tema.metin2; font: alan.font; anchors.verticalCenter: parent.verticalCenter }
            }
            Rectangle {
                id: temizle
                visible: alan.text !== ""
                width: 20; height: 20; radius: 10; color: Tema.metin2
                anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                Simge { anchors.centerIn: parent; kod: Tema.i.kapat; boyut: 14; color: Tema.koyu ? "#1C1C1E" : "white" }
                MouseArea { anchors.fill: parent; anchors.margins: -10; onClicked: alan.text = "" }
            }
            MouseArea { anchors.fill: parent; z: -1; onClicked: { if (!kabuk.arama) kabuk.aramaAc(); alan.forceActiveFocus(); Qt.inputMethod.show() } }
        }

        // Boşken: son kullanılan uygulamalar
        Item {
            visible: w.sorgu === "" && w.sonKullanilan.length > 0
            y: alanKutu.height + 18
            width: parent.width; height: 140
            Rectangle { anchors.fill: parent; radius: 18; color: Tema.koyu ? "#8C1C1C1E" : "#B3F2F2F7" }
            Text { x: 16; y: 12; text: "Son Kullanılanlar"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
            Row {
                x: 12; y: 38; spacing: (parent.width - 24 - w.sonKullanilan.length * 64) / Math.max(1, (kabuk.genis ? 8 : 4) - 1)
                Repeater {
                    model: w.sonKullanilan
                    delegate: Item {
                        required property var modelData
                        width: 64; height: 90
                        UygSimge { width: 54; height: 54; boyut: 54; plaka: true; ad: modelData.simge || ""; anchors.horizontalCenter: parent.horizontalCenter
                                   scale: sm.pressed ? 0.9 : 1; Behavior on scale { NumberAnimation { duration: 110 } } }
                        Text { y: 60; width: parent.width + 10; x: -5; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                               text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 11 }
                        MouseArea { id: sm; anchors.fill: parent; onClicked: w.calistir({ tur: "uyg", id: modelData.id }) }
                    }
                }
            }
        }

        // Sonuç listesi
        Rectangle {
            visible: w.sorgu !== ""
            y: alanKutu.height + 14
            width: parent.width
            height: Math.max(56, Math.min(liste.contentHeight + 12, kutu.height - y - 20))
            radius: 18; color: Tema.koyu ? "#E61C1C1E" : "#F2F2F2F7"
            MouseArea { anchors.fill: parent }
            Text {
                visible: w.sonuclar.length === 0
                anchors.centerIn: parent; text: "Sonuç yok"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 15
            }
            ListView {
                id: liste
                anchors.fill: parent; anchors.margins: 6
                clip: true
                model: w.sonuclar
                implicitHeight: contentHeight
                delegate: Item {
                    required property var modelData
                    required property int index
                    width: liste.width; height: 54
                    Rectangle { anchors.fill: parent; radius: 12; color: index === 0 ? Tema.saydam(Tema.vurgu, 0.18) : (rf.pressed ? (Tema.koyu ? "#22FFFFFF" : "#12000000") : "transparent") }
                    UygSimge { visible: modelData.tur !== "hesap"; x: 10; width: 38; height: 38; boyut: 38; plaka: modelData.tur !== "dosya"
                               anchors.verticalCenter: parent.verticalCenter; ad: modelData.simge || "" }
                    Rectangle { visible: modelData.tur === "hesap"; x: 10; width: 38; height: 38; radius: 9; color: "#FF9F0A"; anchors.verticalCenter: parent.verticalCenter
                                Simge { anchors.centerIn: parent; kod: Tema.i.hesap; boyut: 22; color: "white" } }
                    Column {
                        x: 60; width: parent.width - 70; anchors.verticalCenter: parent.verticalCenter
                        Text { width: parent.width; elide: Text.ElideRight; text: modelData.ad; color: Tema.metin
                               font.family: Tema.yazi; font.pixelSize: modelData.tur === "hesap" ? 20 : 15; font.weight: Font.Medium }
                        Text { width: parent.width; elide: Text.ElideMiddle; text: modelData.tur === "hesap" ? modelData.alt + "  ·  dokununca kopyalanır" : modelData.alt
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                    }
                    MouseArea { id: rf; anchors.fill: parent; onClicked: w.calistir(modelData) }
                }
            }
        }
    }
}
