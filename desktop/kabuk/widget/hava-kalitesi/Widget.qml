import QtQuick
import Angora
import AngoraWidget

// Hava Kalitesi (Apple Hava'daki kalite kartı gibi): büyük indeks, durum, renkli ölçek üzerinde işaret;
// ortada kirleticiler.
WidgetKutu {
    id: w
    readonly property var konum: ayar.konum && ayar.konum.enlem !== undefined ? ayar.konum : null
    readonly property var sec: konum ? { enlem: konum.enlem, boylam: konum.boylam } : null
    readonly property var v: sec ? veri("havaKalitesi", sec) : ({})
    readonly property bool var_: v.aqi !== undefined && v.aqi !== null
    yenileme: 10 * 60000

    Bos { visible: !w.var_; simge: 0xF0D43; eylem: w.konum ? "" : "Konum Seç"; onTik: w.duzenle()
          yazi: !w.konum ? "Hava kalitesi için bir konum seçin" : w.hataVar("havaKalitesi", w.sec) ? "Hava kalitesi alınamadı" : "Yükleniyor…" }

    Item {
        id: sol
        visible: w.var_
        width: w.kucuk ? parent.width : 140; height: parent.height
        WBaslik { simge: 0xF0D43; yazi: "Hava Kalitesi"; renk: w.v.renk || "#30D158"; boyut: 12 }
        Column {
            y: 24
            width: parent.width
            spacing: -2
            WYazi { text: Math.round(w.v.aqi || 0); boyut: 40; kalinlik: Font.Normal }
            WYazi { width: parent.width; text: w.v.durum || ""; boyut: 14; kalinlik: Font.DemiBold }
        }
        // Ölçek: 0–100+ (Avrupa AQI bantları)
        Item {
            id: olcek
            anchors.bottom: konumY.top; anchors.bottomMargin: 8
            width: parent.width; height: 6
            Rectangle {
                anchors.fill: parent; radius: 3
                gradient: Gradient { orientation: Gradient.Horizontal
                    GradientStop { position: 0.00; color: "#30D158" }
                    GradientStop { position: 0.25; color: "#A4D65E" }
                    GradientStop { position: 0.45; color: "#FFD60A" }
                    GradientStop { position: 0.62; color: "#FF9F0A" }
                    GradientStop { position: 0.80; color: "#FF453A" }
                    GradientStop { position: 1.00; color: "#BF5AF2" } }
            }
            Rectangle {
                readonly property real p: Math.max(0, Math.min(1, (w.v.aqi || 0) / 120))
                x: p * (parent.width - width); anchors.verticalCenter: parent.verticalCenter
                width: 10; height: 10; radius: 5; color: "white"
                border.width: 2; border.color: w.koyu ? "#1C1C1E" : "#33000000"
            }
        }
        WYazi { id: konumY; anchors.bottom: parent.bottom; width: parent.width; text: w.konum ? w.konum.ad : ""; tur: 2; boyut: 12 }
    }

    // Kirleticiler (µg/m³)
    Column {
        visible: w.var_ && !w.kucuk
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: parent.width - sol.width - 24
        spacing: 7
        Repeater {
            model: [["PM2.5", w.v.pm25, 15], ["PM10", w.v.pm10, 45], ["O₃", w.v.o3, 100], ["NO₂", w.v.no2, 25]]
            delegate: Item {
                required property var modelData
                width: parent.width; height: 22
                WYazi { anchors.verticalCenter: parent.verticalCenter; text: modelData[0]; boyut: 12; kalinlik: Font.DemiBold; tur: 2 }
                WYazi { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: modelData[1] === undefined || modelData[1] === null ? "—" : w.sayi(modelData[1], 0) + " µg/m³"; boyut: 12 }
                Rectangle {
                    anchors.bottom: parent.bottom; width: parent.width; height: 2; radius: 1; color: w.dolgu2
                    Rectangle {
                        readonly property real o: (modelData[1] || 0) / modelData[2]     // DSÖ 2021 kılavuz değerine oranı
                        width: Math.max(2, Math.min(1, o) * parent.width); height: 2; radius: 1
                        color: o < 0.5 ? "#30D158" : o < 1 ? "#FFD60A" : o < 2 ? "#FF9F0A" : "#FF453A"
                    }
                }
            }
        }
    }
}
