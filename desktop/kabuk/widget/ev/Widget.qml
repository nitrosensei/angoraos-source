import QtQuick
import Angora
import AngoraWidget

// Ev (Apple Ev widget'ı gibi): Home Assistant'taki favori aksesuarlar; dokununca aç/kapa, sahneyi çalıştır.
// Bağlantıyı Ev uygulamasıyla aynı arka uç (EvArka) yürütür; kabukta tek bağlantı paylaşılır.
WidgetKutu {
    id: w
    readonly property var ev: typeof Ev !== "undefined" ? Ev : Sistem.widget.ev
    readonly property string durum: ev && ev.durum !== undefined ? ev.durum : "yok"
    readonly property var yapi: ev && ev.yapi ? ev.yapi : ({})
    readonly property var etkinEv: ev && ev.etkinEv ? ev.etkinEv : ({})
    readonly property var ozet: ev && ev.ozet ? ev.ozet : ({})
    property int karoSurum: 0
    Connections { target: w.ev; ignoreUnknownSignals: true; function onKarolarDegisti(l) { w.karoSurum++ } }
    readonly property int sigar: kucuk ? 4 : orta ? 4 : 8
    readonly property var karolar: {
        var _ = karoSurum
        if (!ev || !ev.karo) return []
        var l = (yapi.favoriler || []).concat(yapi.favoriSahneler || [])
        return l.slice(0, sigar).map(function (k) { return ev.karo(k) }).filter(function (k) { return k && k.kimlik })
    }
    readonly property bool bagli: durum === "bagli" || (durum === "bekliyor" && karolar.length > 0)
    function uygAc() {
        if (w.onizleme) return
        if (Sistem.uygulama("angora-ev").ad) w.ac("angora-ev")
        else { Sistem.calistir(["angora-ev"]); if (w.yuva && w.yuva.kapat) w.yuva.kapat() }
    }
    function dokun(k) { if (!w.onizleme && !k.yanitYok) w.ev.dokun(k.kimlik) }

    // ── Bağlı değil ──
    Column {
        visible: !w.bagli
        anchors.centerIn: parent; width: parent.width
        spacing: w.kucuk ? 8 : 10
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 44; height: 44; radius: 11
                    gradient: Gradient { GradientStop { position: 0; color: "#FFB340" } GradientStop { position: 1; color: "#FF9500" } }
                    WSimge { anchors.centerIn: parent; kod: w.durum === "yok" ? 0xF07D0 : 0xF02DC; boyut: 26; color: "white" } }
        WYazi { width: parent.width; horizontalAlignment: Text.AlignHCenter; tur: 2; boyut: 12; wrapMode: Text.Wrap; maximumLineCount: 2
                text: w.durum === "yok" ? "Ev bağlı değil" : w.durum === "baglaniyor" ? "Bağlanılıyor…"
                    : w.durum === "bagli" ? "Favori aksesuar yok" : (w.ev.durumYazi || "Bağlantı yok") }
        Rectangle {
            visible: w.durum !== "baglaniyor"
            anchors.horizontalCenter: parent.horizontalCenter
            width: bY.implicitWidth + 24; height: 26; radius: 13; color: w.dolgu2
            WYazi { id: bY; anchors.centerIn: parent; boyut: 12; kalinlik: Font.DemiBold; color: "#FF9F0A"
                    text: w.durum === "yok" ? (w.kucuk ? "Bağla" : "Home Assistant'ı Bağla") : w.durum === "yetki" ? "Yeniden Bağlan" : "Ev'i Aç" }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.uygAc() }
        }
    }

    // ── Başlık ──
    WBaslik { id: bas; visible: w.bagli && !w.kucuk; simge: 0xF02DC; yazi: w.etkinEv.ad || "Ev"; renk: "#FF9F0A"
              sag: w.durum === "bekliyor" ? "Bağlantı yok" : (w.ozet.metin || "") }
    // Büyük: özet çipleri
    Row {
        id: cipler
        visible: w.bagli && w.buyuk && (w.ozet.cipler || []).length > 0
        y: bas.height + 10; spacing: 6
        Repeater {
            model: w.buyuk ? (w.ozet.cipler || []).slice(0, 4) : []
            delegate: Rectangle {
                required property var modelData
                width: cr.width + 18; height: 28; radius: 14; color: w.dolgu2
                Row { id: cr; anchors.centerIn: parent; spacing: 4
                    WSimge { kod: modelData.simge || 0; boyut: 14; color: modelData.etkin ? (modelData.renk || "#FF9F0A") : w.metin2; anchors.verticalCenter: parent.verticalCenter }
                    WYazi { text: modelData.deger || modelData.ad; boyut: 12; kalinlik: Font.Medium; anchors.verticalCenter: parent.verticalCenter } }
            }
        }
    }

    // ── Karolar ──
    Grid {
        id: izgara
        visible: w.bagli
        readonly property real ust: w.kucuk ? 0 : (cipler.visible ? cipler.y + cipler.height + 10 : bas.height + 10)
        y: ust
        columns: 2
        spacing: w.kucuk ? 8 : 10
        readonly property int satir: Math.max(2, Math.ceil(w.karolar.length / 2))
        readonly property real kw: (parent.width - spacing) / 2
        readonly property real kh: (parent.height - ust - (satir - 1) * spacing) / satir
        Repeater {
            model: w.karolar
            delegate: Rectangle {
                id: karo
                required property var modelData
                width: izgara.kw; height: izgara.kh
                radius: w.kucuk ? 14 : 12
                readonly property bool acik: modelData.acik === true && !modelData.yanitYok
                color: acik ? (w.koyu ? "#F2F2F7" : "#FFFFFF") : w.dolgu2
                opacity: modelData.yanitYok ? 0.5 : 1
                scale: km.pressed ? 0.95 : 1
                Behavior on scale { NumberAnimation { duration: 100 } }
                Behavior on color { ColorAnimation { duration: 180 } }
                Rectangle {
                    x: w.kucuk ? (parent.width - width) / 2 : 9
                    anchors.verticalCenter: parent.verticalCenter
                    width: w.kucuk ? 34 : 32; height: width; radius: width / 2
                    color: karo.acik ? Qt.rgba(Qt.color(modelData.renk || "#FF9F0A").r, Qt.color(modelData.renk || "#FF9F0A").g, Qt.color(modelData.renk || "#FF9F0A").b, 0.22)
                                     : (w.koyu ? "#26FFFFFF" : "#14000000")
                    WSimge { anchors.centerIn: parent; kod: modelData.simge || 0xF02DC; boyut: w.kucuk ? 20 : 19
                             color: karo.acik ? (modelData.renk || "#FF9F0A") : w.metin2 }
                }
                Column {
                    visible: !w.kucuk
                    x: 48; anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - 6
                    WYazi { width: parent.width; text: modelData.ad; boyut: 12; kalinlik: Font.DemiBold; color: karo.acik ? "#1D1D1F" : w.metin }
                    WYazi { width: parent.width; text: modelData.yanitYok ? "Yanıt yok" : (modelData.durumYazi || modelData.odaAd || ""); boyut: 11
                            color: karo.acik ? "#993C3C43" : w.metin2 }
                }
                MouseArea { id: km; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.dokun(modelData) }
            }
        }
    }
}
