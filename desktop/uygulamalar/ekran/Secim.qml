import QtQuick
import QtQuick.Window
import QtQuick.Shapes
import org.kde.layershell as LS
import Angora

// Bir ekranın seçim katmanı: dondurulmuş kare, karartma, seçilen bölge parlak; araç çubuğu ana ekranda.
Window {
    id: w
    property var ekran
    readonly property real ox: ekran ? ekran.virtualX : 0
    readonly property real oy: ekran ? ekran.virtualY : 0
    readonly property bool anaEkranda: ekran === ek.anaEkran
    readonly property bool fareBurada: ek.fare.x >= ox && ek.fare.x < ox + width && ek.fare.y >= oy && ek.fare.y < oy + height
    readonly property var p: ek.parlak
    readonly property string kaynak: "image://ekran/" + Ekran.sira

    screen: ekran
    x: ox; y: oy
    width: ekran ? ekran.width : 800
    height: ekran ? ekran.height : 600
    visible: ek.acik
    color: "black"
    flags: Qt.FramelessWindowHint
    title: "Ekran Alıntısı"
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityExclusive
    LS.Window.scope: "angora-ekran"

    onVisibleChanged: if (visible) { karartma.opacity = 0; karartma.opacity = 0.42; odak.forceActiveFocus() }

    // Dondurulmuş kare (tüm ekranlar tek resim; bu ekranın parçası görünür)
    Image {
        x: Ekran.kokX - w.ox; y: Ekran.kokY - w.oy
        width: Ekran.kokEn; height: Ekran.kokBoy
        source: w.kaynak
        smooth: true; cache: false
    }
    Rectangle {
        id: karartma
        anchors.fill: parent
        color: "#000000"
        opacity: 0.42
        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
    }

    // Parlak bölge (seçim / pencere / ekran)
    Item {
        id: parlakAlan
        visible: !!w.p && w.p.en > 0 && w.p.boy > 0
        x: w.p ? w.p.x - w.ox : 0; y: w.p ? w.p.y - w.oy : 0
        width: w.p ? w.p.en : 0; height: w.p ? w.p.boy : 0
        clip: true
        Image {
            x: Ekran.kokX - (w.p ? w.p.x : 0); y: Ekran.kokY - (w.p ? w.p.y : 0)
            width: Ekran.kokEn; height: Ekran.kokBoy
            source: w.kaynak
            smooth: true; cache: false
        }
    }
    // Çerçeve: dışta ince koyu, içte beyaz (her duvar kâğıdında görünür); pencere kipinde vurgu rengi
    Rectangle {
        visible: parlakAlan.visible
        x: parlakAlan.x - 1; y: parlakAlan.y - 1; width: parlakAlan.width + 2; height: parlakAlan.height + 2
        color: "transparent"
        border.width: 1; border.color: "#66000000"
        Rectangle {
            anchors.fill: parent; anchors.margins: 1
            color: "transparent"
            border.width: ek.sekil === "pencere" && !ek.videoSecildi ? 2 : 1
            border.color: ek.sekil === "pencere" && !ek.videoSecildi ? Tema.vurgu : "#F2FFFFFF"
        }
    }
    // Video alanı ayarlama tutamakları
    Repeater {
        model: ek.videoSecildi && parlakAlan.visible ? [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [1, 0.5], [0, 1], [0.5, 1], [1, 1]] : []
        Rectangle {
            required property var modelData
            width: 10; height: 10; radius: 5
            x: parlakAlan.x + parlakAlan.width * modelData[0] - 5
            y: parlakAlan.y + parlakAlan.height * modelData[1] - 5
            color: "white"
            border.width: 1; border.color: "#59000000"
        }
    }

    // Serbest biçim (kement)
    Shape {
        anchors.fill: parent
        visible: ek.kement.length >= 4
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "white"; strokeWidth: 2
            fillColor: "#24FFFFFF"
            joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
            PathPolyline {
                path: {
                    var l = [], k = ek.kement
                    for (var i = 0; i + 1 < k.length; i += 2) l.push(Qt.point(k[i] - w.ox, k[i + 1] - w.oy))
                    return l
                }
            }
        }
    }

    // Boyut etiketi (fiziksel piksel)
    Rectangle {
        id: etiket
        readonly property bool goster: parlakAlan.visible && (ek.sekil === "dikdortgen" || ek.videoSecildi) && parlakAlan.width > 0
        visible: goster
        width: etiketYazi.implicitWidth + 16; height: 22; radius: 6
        color: "#C8000000"
        x: Math.max(6, Math.min(parlakAlan.x, w.width - width - 6))
        y: parlakAlan.y + parlakAlan.height + 8 + height < w.height ? parlakAlan.y + parlakAlan.height + 8
           : Math.max(6, parlakAlan.y - height - 8)
        Text {
            id: etiketYazi
            anchors.centerIn: parent
            text: w.p ? ek.piksel(w.p.en) + " × " + ek.piksel(w.p.boy) : ""
            color: "white"; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.Medium
            font.features: { "tnum": 1 }
        }
    }
    // Pencere kipinde pencere adı
    Rectangle {
        visible: ek.sekil === "pencere" && !ek.videoSecildi && !!ek.farePencere && parlakAlan.visible && parlakAlan.width > 120
        width: Math.min(parlakAlan.width - 24, pAd.implicitWidth + 20); height: 26; radius: 8
        x: parlakAlan.x + (parlakAlan.width - width) / 2
        y: parlakAlan.y + Math.min(parlakAlan.height - height - 12, Math.max(12, parlakAlan.height / 2 - 13))
        color: "#D0000000"
        Text {
            id: pAd
            anchors.centerIn: parent; width: parent.width - 20
            horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
            text: ek.farePencere ? (ek.farePencere.ad || ek.farePencere.sinif) : ""
            color: "white"; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.Medium
        }
    }

    MouseArea {
        id: fa
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        readonly property string uzerinde: ek.videoSecildi ? ek.tutamakBul(w.ox + mouseX, w.oy + mouseY) : ""
        cursorShape: {
            var t = ek.surukleniyor ? ek.tutamak : uzerinde
            if (t === "tasi") return ek.surukleniyor ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            if (t === "k" || t === "g") return Qt.SizeVerCursor
            if (t === "b" || t === "d") return Qt.SizeHorCursor
            if (t === "kb" || t === "gd") return Qt.SizeFDiagCursor
            if (t === "kd" || t === "gb") return Qt.SizeBDiagCursor
            return ek.sekil === "pencere" || ek.sekil === "tam" ? Qt.PointingHandCursor : Qt.CrossCursor
        }
        onPressed: function (o) {
            if (o.button === Qt.RightButton) { ek.sagTik(); return }
            ek.basildi(w.ox + o.x, w.oy + o.y)
        }
        onPositionChanged: function (o) { ek.suruklendi(w.ox + o.x, w.oy + o.y) }
        onReleased: function (o) { if (o.button === Qt.LeftButton) ek.birakildi(w.ox + o.x, w.oy + o.y) }
    }

    // Büyüteç: piksel hassasiyetinde seçim (dikdörtgen / serbest kipte)
    Buyutec {
        visible: w.fareBurada && (ek.sekil === "dikdortgen" || ek.sekil === "serbest") && !ek.videoSecildi
                 && !(ek.surukleniyor && ek.tutamak !== "yeni" && ek.sekil === "dikdortgen")
        kaynak: w.kaynak
        gx: ek.fare.x; gy: ek.fare.y
        lx: ek.fare.x - w.ox; ly: ek.fare.y - w.oy
        alanEn: w.width; alanBoy: w.height
    }

    // Video: alan seçildi → Başlat
    BaslatCubugu {
        visible: ek.kip === "video" && ek.videoSecildi && !ek.surukleniyor && !!ek.secim
                 && w.ekran === ek.ekranBul(ek.secim.x + ek.secim.en / 2, ek.secim.y + ek.secim.boy / 2)
        alan: parlakAlan
        pencereEn: w.width; pencereBoy: w.height
    }

    AracCubugu {
        visible: w.anaEkranda
        anchors.horizontalCenter: parent.horizontalCenter
        y: 18
        opacity: ek.surukleniyor ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 120 } }
    }

    Item {
        id: odak
        focus: true
        Keys.onPressed: function (e) {
            if (e.key === Qt.Key_Escape) { ek.kapat(); e.accepted = true }
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { ek.enter(); e.accepted = true }
            else if (e.key === Qt.Key_F || e.key === Qt.Key_1) { ek.kipSec("foto"); e.accepted = true }
            else if (e.key === Qt.Key_V || e.key === Qt.Key_2) { ek.kipSec("video"); e.accepted = true }
        }
    }
}
