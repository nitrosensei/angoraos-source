import QtQuick
import Angora

// Ay görünümü: 6 haftalık ızgara. Her günde sığdığı kadar etkinlik, kalanı "+N daha".
// Çok günlü / tüm gün etkinlikler renkli şerit, saatli olanlar nokta + saat. Çift tık: o gün yeni etkinlik.
Item {
    id: a
    readonly property real hucreG: width / 7
    readonly property real hucreY: (height - ust.height) / 6
    readonly property int sigan: Math.max(1, Math.floor((hucreY - 28) / 19))

    // ── Sürükle-bırak: etkinliği başka güne taşı (saati korunur; tüm gün etkinlikler de) ──
    property var tEtk: null
    property int tKaynak: 0
    property int tHedef: 0
    property real tX: 0
    property real tY: 0
    property bool tBekle: false
    function hucre(x, y) {
        var c = Math.max(0, Math.min(6, Math.floor(x / hucreG))), r = Math.max(0, Math.min(5, Math.floor((y - ust.height) / hucreY)))
        return r * 7 + c
    }
    function tasiBirak() {
        if (!tEtk || tBekle) return
        var k = tHedef - tKaynak
        if (k === 0) { tEtk = null; return }
        tBekle = true
        uyg.zamanDegistir(tEtk, uyg.gunEkle(new Date(tEtk.bas), k).getTime(), uyg.gunEkle(new Date(tEtk.bit), k).getTime(), tEtk.tumGun)
    }
    function tasiIptal() { tEtk = null; tBekle = false }
    Connections { target: uyg; function onTasimaBitti() { a.tasiIptal() } }
    Shortcut { sequence: "Esc"; enabled: a.tEtk !== null && !a.tBekle; onActivated: a.tasiIptal() }

    Row {
        id: ust
        width: parent.width; height: 26
        Repeater {
            model: uyg.gunlerKisa
            Text { required property var modelData; required property int index
                   width: a.hucreG; height: parent.height; horizontalAlignment: Text.AlignRight; rightPadding: 10; verticalAlignment: Text.AlignVCenter
                   text: modelData; color: index >= 5 ? Tema.metin3 : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
        }
    }
    Rectangle { anchors.top: ust.bottom; width: parent.width; height: 1; color: Tema.cizgi }

    Grid {
        anchors.top: ust.bottom
        columns: 7
        Repeater {
            model: 42
            Item {
                id: h
                required property int index
                readonly property date gun: uyg.gunEkle(uyg.aralikBas, index)
                readonly property bool buAy: gun.getMonth() === uyg.odak.getMonth()
                readonly property bool bugun: uyg.bugunMu(gun)
                readonly property bool haftaSonu: index % 7 >= 5
                readonly property var liste: { uyg.etkinlikler; return uyg.gunEtkinlikleri(gun) }
                width: a.hucreG; height: a.hucreY
                Rectangle { anchors.fill: parent; color: h.haftaSonu ? (Tema.koyu ? "#0AFFFFFF" : "#06000000") : "transparent" }
                // Bırakılacak gün
                Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 6; visible: a.tEtk !== null && a.tHedef === h.index
                            color: Tema.saydam(Tema.vurgu, 0.12); border.color: Tema.vurgu; border.width: 2 }
                Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Tema.cizgi; opacity: 0.7 }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Tema.cizgi; opacity: 0.7 }
                MouseArea {
                    anchors.fill: parent
                    onClicked: { uyg.odak = h.gun; uyg.secili = "" }
                    onDoubleClicked: { var b = new Date(h.gun.getFullYear(), h.gun.getMonth(), h.gun.getDate(), 9, 0)
                                       uyg.yeniEtkinlik(b.getTime(), b.getTime() + 3600000, false) }
                }
                // Gün numarası (ayın ilk günü "1 Ara" biçiminde)
                Rectangle {
                    anchors.right: parent.right; anchors.rightMargin: 6; y: 4
                    width: Math.max(24, gn.implicitWidth + 12); height: 22; radius: 11
                    color: h.bugun ? Tema.kirmizi : "transparent"
                    Text { id: gn; anchors.centerIn: parent
                           text: h.gun.getDate() === 1 ? "1 " + uyg.aylarKisa[h.gun.getMonth()] : h.gun.getDate()
                           color: h.bugun ? "white" : h.buAy ? Tema.metin : Tema.metin3
                           font.family: Tema.yazi; font.pixelSize: 12; font.weight: h.bugun ? Font.Bold : Font.Medium }
                }
                Column {
                    x: 4; y: 28; width: parent.width - 8; spacing: 1
                    Repeater {
                        model: h.liste.length > a.sigan ? h.liste.slice(0, a.sigan - 1) : h.liste
                        Rectangle {
                            id: ec
                            required property var modelData
                            readonly property bool serit: modelData.tumGun || (modelData.bit - modelData.bas) >= 86400000
                            readonly property bool sec: uyg.secili === modelData.kimlik
                            width: parent.width; height: 18; radius: 4
                            color: sec ? modelData.renk : serit ? uyg.renkZemin(modelData.renk) : "transparent"
                            opacity: a.tEtk && a.tEtk.kimlik === modelData.kimlik ? 0.35 : modelData.iptal ? 0.5 : 1
                            Rectangle { visible: !ec.serit; x: 4; width: 7; height: 7; radius: 3.5; anchors.verticalCenter: parent.verticalCenter
                                        color: ec.sec ? "white" : ec.modelData.renk }
                            Text { x: ec.serit ? 6 : 15; width: parent.width - x - (sa.visible ? sa.width + 6 : 4); anchors.verticalCenter: parent.verticalCenter
                                   text: ec.modelData.baslik; elide: Text.ElideRight; font.strikeout: ec.modelData.iptal
                                   color: ec.sec ? "white" : ec.serit ? uyg.renkYazi(ec.modelData.renk) : Tema.metin
                                   font.family: Tema.yazi; font.pixelSize: 11; font.weight: ec.serit ? Font.DemiBold : Font.Normal }
                            Text { id: sa; visible: !ec.serit && a.hucreG > 110; anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter
                                   text: uyg.saatYazi(ec.modelData.bas); color: ec.sec ? "white" : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10 }
                            MouseArea {
                                anchors.fill: parent; preventStealing: true
                                property real px: 0
                                property real py: 0
                                property bool surukluyor: false
                                cursorShape: surukluyor ? Qt.ClosedHandCursor : Qt.ArrowCursor
                                onPressed: (m) => { uyg.secili = ec.modelData.kimlik; var p = mapToItem(a, m.x, m.y); px = p.x; py = p.y; surukluyor = false }
                                onPositionChanged: (m) => {
                                    if (!pressed || ec.modelData.saltOkunur) return
                                    var p = mapToItem(a, m.x, m.y)
                                    if (!surukluyor) {
                                        if (Math.abs(p.x - px) < 5 && Math.abs(p.y - py) < 5) return
                                        surukluyor = true
                                        a.tEtk = ec.modelData; a.tBekle = false; a.tKaynak = h.index; a.tHedef = h.index
                                    }
                                    if (!a.tEtk || a.tBekle) return
                                    a.tX = p.x; a.tY = p.y; a.tHedef = a.hucre(p.x, p.y)
                                }
                                onReleased: { if (surukluyor) { surukluyor = false; a.tasiBirak() } }
                                onCanceled: { if (surukluyor && !a.tBekle) a.tasiIptal(); surukluyor = false }
                                onDoubleClicked: uyg.duzenle(ec.modelData)
                            }
                        }
                    }
                    Text {
                        visible: h.liste.length > a.sigan
                        text: (h.liste.length - a.sigan + 1) + " daha…"; leftPadding: 6
                        color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: uyg.gunuAc(h.gun) }
                    }
                }
            }
        }
    }
    // Sürüklenen etkinliğin hayaleti (imlecin yanında) ve yeni tarihi
    Rectangle {
        visible: a.tEtk !== null
        readonly property date hedef: uyg.gunEkle(uyg.aralikBas, a.tHedef)
        x: Math.min(a.width - width - 2, a.tX + 10); y: Math.min(a.height - height - 2, a.tY + 8)
        width: Math.min(240, Math.max(a.hucreG - 8, hy.implicitWidth + 16)); height: 22; radius: 5
        color: a.tEtk ? a.tEtk.renk : "transparent"; opacity: 0.94
        Text { id: hy; x: 8; width: parent.width - 14; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; color: "white"
               text: a.tEtk ? a.tEtk.baslik + "  ·  " + parent.hedef.getDate() + " " + uyg.aylarKisa[parent.hedef.getMonth()]
                              + (a.tEtk.tumGun ? "" : ", " + uyg.saatYazi(a.tEtk.bas)) : ""
               font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
    }
}
