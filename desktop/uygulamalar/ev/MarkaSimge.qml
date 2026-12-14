import QtQuick
import Angora

// Tümleştirmenin (Philips Hue, Shelly…) resmî Home Assistant marka simgesi.
// İndirilene ya da hiç yoksa aygıtın kendi simgesi gösterilir; boş kutu kalmaz.
Item {
    id: m
    property string alan: ""
    property int yedekSimge: 0
    property color yedekRenk: Tema.metin2
    property bool koyu: Tema.koyu           // koyu zemin için marka varyantı
    property string _kaynak: ""
    function tazele() { _kaynak = alan ? Ev.marka(alan, koyu) : "" }
    onKoyuChanged: tazele()
    onAlanChanged: tazele()
    Component.onCompleted: tazele()
    Connections { target: Ev; function onMarkaHazir(a) { if (a === m.alan) m.tazele() } }

    Image {
        id: res
        anchors.fill: parent
        source: m._kaynak
        sourceSize.width: width * 2; sourceSize.height: height * 2
        fillMode: Image.PreserveAspectFit
        smooth: true; mipmap: true
        asynchronous: true
    }
    Simge {
        anchors.centerIn: parent
        visible: res.status !== Image.Ready
        kod: m.yedekSimge || Ev.ik.ev
        boyut: Math.min(m.width, m.height) * 0.72
        color: m.yedekRenk
    }
}
