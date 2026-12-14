import QtQuick
import Angora

// Çok renkli hava durumu simgesi (paketlenmiş SVG): ad = gunes, ay, parcali-gunes, parcali-ay, bulut, sis,
// cisenti, yagmur, saganak, kar, karla-karisik, firtina, dolu, gun-dogumu, gun-batimi
Image {
    property string ad: "gunes"
    property int boyut: 24
    width: boyut; height: boyut
    source: typeof Sistem !== "undefined" && Sistem.widget && ad ? Sistem.widget.simgeDizini + ad + ".svg" : ""
    sourceSize.width: boyut * 2; sourceSize.height: boyut * 2
    fillMode: Image.PreserveAspectFit
    smooth: true; mipmap: true
}
