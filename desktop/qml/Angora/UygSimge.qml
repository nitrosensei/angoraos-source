import QtQuick
// Uygulama/dosya simgesi: tema adı ("firefox-esr"), "ad1|ad2" yedekli ya da dosya yolu.
// Simgeler sistem simge temasından (Papirus) uygulamanın kendi .desktop kaydına göre otomatik gelir.
Image {
    property string ad: "application-x-executable"
    property int boyut: 48
    property bool plaka: false     // Dock/Launchpad: Angora plakasına oturt
    width: boyut; height: boyut
    source: ad ? "image://simge/" + ad + (plaka && ad.charAt(0) !== "/" ? "?plaka" : "") : ""
    property int kaynakBoyut: boyut * 2
    sourceSize.width: kaynakBoyut; sourceSize.height: kaynakBoyut
    fillMode: Image.PreserveAspectFit
    asynchronous: true
    smooth: true
    // Mobil GPU (OpenGL ES 2, PowerVR): kare olmayan-2 kuvveti dokularda mipmap desteklenmez, simge hiç çizilmez
    mipmap: !(typeof Sistem !== "undefined" && Sistem.durum.mobil === true)
}
