import QtQuick
// Ayarlar karosu (macOS Sistem Ayarları dili): renkli yumuşak kare, üstten ışık alan hafif degrade,
// beyaz sembol (Simge: Angora sembolü varsa o, yoksa MDI glifi). Koyu karolar koyu zeminde kaybolmasın diye ince kenar.
Rectangle {
    id: k
    property int kod: 0
    property color renk: Tema.vurgu
    property int boyut: 26
    width: boyut; height: boyut
    radius: Math.round(boyut * 0.235)
    gradient: Gradient {
        GradientStop { position: 0; color: Qt.lighter(k.renk, k.renk.hsvValue < 0.2 ? 1.9 : 1.14) }
        GradientStop { position: 1; color: Qt.darker(k.renk, 1.07) }
    }
    border.width: 1
    border.color: Tema.koyu ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.07)
    Simge { anchors.centerIn: parent; kod: k.kod; boyut: Math.round(k.boyut * 0.66); color: "white" }
}
