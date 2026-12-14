import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Şarkı tablosu: sıralanabilir başlık, zebra satırlar, çoklu seçim (Ctrl/Shift), çift tıkla çal,
// sağ tık menüsü, çalma listesine sürükle-bırak. model: Muzik.sarkiModeli (ListeModeli).
Item {
    id: t
    property var ana
    property var model
    property bool siralanir: true
    property int listeKimligi: -1               // çalma listesi görünümü: kaldır/sırala
    property bool basliksiz: false
    property bool kapakli: true
    property Component ustBilesen: null           // tablonla birlikte kayan üst bölüm (çalma listesi kapağı vb.)
    property var sutunlar: [
        { alan: "baslik", ad: "Ad", agirlik: 3 },
        { alan: "sanatci", ad: "Sanatçı", agirlik: 2 },
        { alan: "album", ad: "Albüm", agirlik: 2 },
        { alan: "tur", ad: "Tür", agirlik: 1 },
        { alan: "sure", ad: "Süre", en: 62, sag: true },
        { alan: "calma", ad: "Çalma", en: 58, sag: true }]
    property var secim: ({})
    property int sonTik: -1
    readonly property int sol: 34
    readonly property real sabit: { var s = sol + 16; for (var i = 0; i < sutunlar.length; i++) s += sutunlar[i].en || 0; return s }
    readonly property real agirlik: { var s = 0; for (var i = 0; i < sutunlar.length; i++) s += sutunlar[i].agirlik || 0; return s }
    function en(c) { return c.en ? c.en : Math.max(60, (lv.width - sabit) * c.agirlik / agirlik) }
    function seciliKimlikler() {
        var l = []
        for (var i = 0; i < t.model.sayi; i++) if (t.secim[i]) l.push(t.model.al(i).id)
        return l
    }
    function seciliSiralar() { var l = []; for (var k in t.secim) if (t.secim[k]) l.push(Number(k)); return l.sort(function (a, b) { return a - b }) }
    function tikla(i, m) {
        var s = Object.assign({}, t.secim)
        if (m & Qt.ShiftModifier && t.sonTik >= 0) {
            s = {}
            for (var j = Math.min(i, t.sonTik); j <= Math.max(i, t.sonTik); j++) s[j] = true
        } else if (m & Qt.ControlModifier) {
            s[i] = !s[i]
            t.sonTik = i
        } else {
            s = {}; s[i] = true
            t.sonTik = i
        }
        t.secim = s
    }
    function cal(i) { Muzik.cal(t.model.kimlikler(), i) }
    function menuAc(i, x, y) {
        if (!t.secim[i]) { var s = {}; s[i] = true; t.secim = s; t.sonTik = i }
        t.ana.sarkiMenusu(t.seciliKimlikler(), x, y, { liste: t.listeKimligi, siralar: t.seciliSiralar(), ilk: i, tablo: t })
    }
    Connections { target: t.model; function onModelReset() { t.secim = ({}); t.sonTik = -1 } }

    Keys.onPressed: (e) => {
        var n = t.model.sayi
        if (!n) return
        if (e.key === Qt.Key_Down || e.key === Qt.Key_Up) {
            var i = Math.max(0, Math.min(n - 1, t.sonTik + (e.key === Qt.Key_Down ? 1 : -1)))
            t.tikla(i, e.modifiers & Qt.ShiftModifier)
            lv.positionViewAtIndex(i, ListView.Contain)
            e.accepted = true
        } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            if (t.sonTik >= 0) t.cal(t.sonTik)
            e.accepted = true
        } else if (e.key === Qt.Key_A && (e.modifiers & Qt.ControlModifier)) {
            var s = {}; for (var j = 0; j < n; j++) s[j] = true; t.secim = s; e.accepted = true
        } else if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) {
            var ids = t.seciliKimlikler()
            if (!ids.length) return
            if (t.listeKimligi >= 0) Muzik.listedenCikar(t.listeKimligi, t.seciliSiralar())
            else t.ana.kitapliktanKaldirIste(ids)
            e.accepted = true
        }
    }

    // ── Başlık ──────────────────────────────────────────────────
    Component {
        id: basC
    Rectangle {
        id: bas
        width: t.width; height: 28
        color: Tema.zemin
        Row {
            x: t.sol + 8
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: t.sutunlar
                delegate: Item {
                    id: bh
                    required property var modelData
                    readonly property bool aktif: t.siralanir && Muzik.siralama.alan === modelData.alan
                    width: t.en(modelData); height: bas.height
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: bh.modelData.sag ? parent.right : undefined
                        anchors.rightMargin: 10
                        spacing: 3
                        Text { text: bh.modelData.ad; color: bh.aktif ? Tema.metin : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                               font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                        Simge { visible: bh.aktif; kod: Muzik.siralama.artan ? 0xF0143 : 0xF0140; boyut: 13; color: Tema.metin2
                                anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea { anchors.fill: parent; enabled: t.siralanir; cursorShape: t.siralanir ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: Muzik.sirala(bh.modelData.alan) }
                }
            }
        }
        Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi; opacity: 0.7 }
    }
    }
    Loader { id: basUst; active: !t.basliksiz && !t.ustBilesen; sourceComponent: basC; width: parent.width; height: active ? 28 : 0; z: 2 }
    Component {
        id: ustBaslik
        Column {
            width: lv.width
            // Başlık yüksekliği oluşturulduktan sonra belli olur; görünümü en üste (başlığın başına) al
            onHeightChanged: if (lv.contentY <= lv.originY + 400) Qt.callLater(function () { lv.contentY = lv.originY })
            Loader { sourceComponent: t.ustBilesen; width: parent.width }
            Loader { active: !t.basliksiz; sourceComponent: basC; width: parent.width }
        }
    }

    // ── Satırlar ────────────────────────────────────────────────
    ListView {
        id: lv
        anchors.top: basUst.bottom; anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        clip: true
        model: t.model
        reuseItems: true
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 600
        header: t.ustBilesen ? ustBaslik : null
        footer: Item { width: 1; height: 24 }
        C.ScrollBar.vertical: C.ScrollBar { policy: lv.contentHeight > lv.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
        delegate: Item {
            id: satir
            required property int index
            required property var veri
            readonly property bool sec: !!t.secim[index]
            readonly property bool calan: veri.id === Muzik.calanKimlik
            readonly property color yazi: sec ? "white" : (calan ? t.ana.tint : Tema.metin)
            readonly property color yazi2: sec ? "#E6FFFFFF" : Tema.metin2
            width: lv.width; height: t.kapakli ? 40 : 34
            Rectangle {
                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                radius: 6
                color: satir.sec ? Tema.secim : satirma.containsMouse ? Tema.uzerinde
                       : (satir.index % 2 ? (Tema.koyu ? "#08FFFFFF" : "#07000000") : "transparent")
            }
            // Sol kenar: çalan göstergesi / beğeni
            Item {
                x: 8; width: t.sol; height: parent.height
                Simge { anchors.centerIn: parent; visible: satir.calan; kod: Muzik.oynuyor ? 0xF0EA2 : 0xF057E; boyut: 15
                        color: satir.sec ? "white" : t.ana.tint
                        SequentialAnimation on opacity { running: satir.calan && Muzik.oynuyor; loops: Animation.Infinite
                            NumberAnimation { to: 0.45; duration: 600; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 1; duration: 600; easing.type: Easing.InOutSine } } }
                Simge { anchors.centerIn: parent; visible: !satir.calan && !!satir.veri.begeni; kod: 0xF02D1; boyut: 13
                        color: satir.sec ? "white" : t.ana.tint }
            }
            Row {
                x: t.sol + 8
                height: parent.height
                Repeater {
                    model: t.sutunlar
                    delegate: Item {
                        id: hucre
                        required property var modelData
                        required property int index
                        width: t.en(modelData); height: satir.height
                        Kapak {
                            id: hk
                            visible: hucre.modelData.alan === "baslik" && t.kapakli
                            width: 28; height: 28; yaricap: 4; anchors.verticalCenter: parent.verticalCenter
                            kaynak: visible ? (satir.veri.kapak || "") : ""
                        }
                        Text {
                            anchors.left: hk.visible ? hk.right : parent.left; anchors.leftMargin: hk.visible ? 10 : 0
                            anchors.right: parent.right; anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            horizontalAlignment: hucre.modelData.sag ? Text.AlignRight : Text.AlignLeft
                            elide: Text.ElideRight
                            text: t.ana.hucre(hucre.modelData.alan, satir.veri)
                            color: hucre.index === 0 ? satir.yazi : satir.yazi2
                            font.family: Tema.yazi; font.pixelSize: 13
                            font.weight: hucre.index === 0 && satir.calan ? Font.DemiBold : Font.Normal
                            font.features: hucre.modelData.sag ? { "tnum": 1 } : ({})
                        }
                    }
                }
            }
            MouseArea {
                id: satirma
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                property point bas_
                property bool surukluyor: false
                onPressed: (m) => {
                    t.forceActiveFocus()
                    bas_ = Qt.point(m.x, m.y); surukluyor = false
                    if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); t.menuAc(satir.index, q.x, q.y); return }
                    if (!satir.sec || (m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) t.tikla(satir.index, m.modifiers)
                }
                onReleased: (m) => {
                    if (surukluyor) { t.ana.suruklemeBirak(); surukluyor = false; return }
                    if (m.button === Qt.LeftButton && satir.sec && !(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) {
                        var s = {}; s[satir.index] = true; t.secim = s; t.sonTik = satir.index
                    }
                }
                onPositionChanged: (m) => {
                    if (!pressed || pressedButtons !== Qt.LeftButton) return
                    var q = mapToItem(null, m.x, m.y)
                    if (!surukluyor && Math.abs(m.x - bas_.x) + Math.abs(m.y - bas_.y) > 8) {
                        surukluyor = true
                        t.ana.suruklemeBasla(t.seciliKimlikler(), t.listeKimligi >= 0 ? satir.index : -1, q.x, q.y)
                    } else if (surukluyor) t.ana.suruklemeTasi(q.x, q.y)
                }
                onCanceled: if (surukluyor) { t.ana.suruklemeIptal(); surukluyor = false }
                onDoubleClicked: (m) => { if (m.button === Qt.LeftButton) t.cal(satir.index) }
            }
            // Çalma listesinde yeniden sıralama hedefi
            DropArea {
                anchors.fill: parent
                enabled: t.listeKimligi >= 0
                keys: ["sarki"]
                onDropped: (d) => { if (d.source && d.source.kaynakSira >= 0) Muzik.listeTasi(t.listeKimligi, d.source.kaynakSira, satir.index) }
                Rectangle { visible: parent.containsDrag; width: parent.width - 16; x: 8; height: 2; color: t.ana.tint; anchors.top: parent.top }
            }
        }
    }
    function goster(i) { lv.positionViewAtIndex(i, ListView.Center) }
}
