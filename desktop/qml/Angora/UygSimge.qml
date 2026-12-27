import QtQuick
// Uygulama/dosya simgesi: tema adı ("firefox-esr"), "ad1|ad2" yedekli ya da dosya yolu.
// Simgeler sistem simge temasından (Papirus) uygulamanın kendi .desktop kaydına göre otomatik gelir.
Image {
    property string ad: "application-x-executable"
    property real boyut: 48       // kesirli olabilir: Dock büyütmesi tam piksele yuvarlanınca simgeler titriyordu
    property bool plaka: false     // Dock/Launchpad: Angora plakasına oturt
    width: boyut; height: boyut
    source: Tema.simgeAdresi(ad, plaka)
    property int kaynakBoyut: Math.round(boyut * 2)
    sourceSize.width: kaynakBoyut; sourceSize.height: kaynakBoyut
    fillMode: Image.PreserveAspectFit
    asynchronous: true
    // Açık ↔ koyu geçişinde yeni sürüm hazır olana dek eskisi dursun (Qt 6.8+; eski sürümde bir an boş kalır)
    Component.onCompleted: if ((plaka || ad.indexOf("angora-") === 0) && "retainWhileLoading" in this) this["retainWhileLoading"] = true
    smooth: true
    // Mobil GPU (OpenGL ES 2, PowerVR): kare olmayan-2 kuvveti dokularda mipmap desteklenmez, simge hiç çizilmez
    mipmap: !(typeof Sistem !== "undefined" && Sistem.durum.mobil === true)
}
