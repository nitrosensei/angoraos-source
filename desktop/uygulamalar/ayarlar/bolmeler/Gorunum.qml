import QtQuick
import Angora

Kaydirma {
    readonly property var a: Sistem.ayarlar
    readonly property var renkler: ["#0A84FF", "#BF5AF2", "#FF375F", "#FF453A", "#FF9F0A", "#FFD60A", "#30D158", "#8E8E93"]
    Column {
        width: parent.width; spacing: 18
        Grup {
            Item {
                width: parent.width; height: 150
                Row {
                    anchors.centerIn: parent; spacing: 28
                    Repeater {
                        model: [["Açık", false, "#F5F5F7", "#FFFFFF"], ["Koyu", true, "#1E1E20", "#2B2B2E"], ["Otomatik", null, "#F5F5F7", "#1E1E20"]]
                        Column {
                            required property var modelData
                            spacing: 8
                            readonly property bool sec: modelData[1] === null ? a.koyu_otomatik === true : (a.koyu_otomatik !== true && Tema.koyu === modelData[1])
                            Rectangle {
                                width: 110; height: 74; radius: 10; clip: true
                                border.width: parent.sec ? 3 : 1; border.color: parent.sec ? Tema.vurgu : Tema.cizgi
                                gradient: Gradient { orientation: Gradient.Horizontal
                                    GradientStop { position: 0.5; color: modelData[2] } GradientStop { position: 0.501; color: modelData[3] } }
                                Rectangle { x: 10; y: 10; width: 60; height: 8; radius: 4; color: Tema.vurgu }
                                Rectangle { x: 10; y: 24; width: 80; height: 36; radius: 6; color: modelData[1] === true ? "#3A3A3D" : "#E5E5EA" }
                                MouseArea { anchors.fill: parent; onClicked: {
                                    if (modelData[1] === null) Sistem.ayarla("koyu_otomatik", true)
                                    else { Sistem.ayarla("koyu_otomatik", false); Sistem.ayarla("koyu", modelData[1]) } } }
                            }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[0]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12
                                   font.weight: parent.sec ? Font.DemiBold : Font.Normal }
                        }
                    }
                }
            }
        }
        Grup {
            Satir { baslik: "Vurgu rengi"
                    Repeater { model: renkler
                        Rectangle { required property var modelData
                            width: 20; height: 20; radius: 10; color: modelData; anchors.verticalCenter: parent.verticalCenter
                            border.width: Tema.vurgu == modelData ? 2 : 0; border.color: Tema.metin
                            Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: "white"; visible: Tema.vurgu == modelData }
                            MouseArea { anchors.fill: parent; onClicked: Sistem.ayarla("vurgu", modelData) } } } }
            Satir { baslik: "Simge görünümü"; aciklama: "Otomatik: simgeler açık ve koyu görünümü izler"; cizgi: false
                    Secici { width: 160; secenekler: ["Otomatik", "Açık", "Koyu"]; currentIndex: a.simge_gorunumu || 0; onActivated: (i) => Sistem.ayarla("simge_gorunumu", i) } }
        }
        Grup {
            baslik: "Pencereler"
            Satir { baslik: "Pencere başlığına çift tıklayınca"
                    Secici { width: 160; secenekler: ["Büyüt", "Küçült", "Hiçbir şey"]; currentIndex: a.cift_tik || 0; onActivated: (i) => Sistem.ayarla("cift_tik", i) } }
            Satir { baslik: "Pencereleri ekran kenarına sürükleyince döşe"; aciklama: "Windows'taki gibi yarım / çeyrek ekran yerleşimi"; cizgi: false
                    Anahtar { acik: a.dose !== false; onDegisti: (x) => Sistem.ayarla("dose", x) } }
        }
    }
}
