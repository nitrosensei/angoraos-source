import QtQuick
// Yarı saydam panel zemini (menüler, Denetim Merkezi, bildirimler). Kabukta KWin bulanıklığı varsa
// (Tema.bulanik) arkası buzlu cam gibi görünsün diye daha saydam.
Rectangle {
    property bool koyuZorla: false
    radius: 12
    // Erişilebilirlik → Saydamlığı azalt / Yüksek karşıtlık: tamamen opak
    readonly property bool _cam: Tema.bulanik && !Tema.saydamlikAzalt
    color: Tema.saydamlikAzalt ? (Tema.koyu || koyuZorla ? "#FF2A2A2D" : "#FFF6F6F8")
         : Tema.koyu || koyuZorla ? (_cam ? "#B82A2A2D" : "#EB2A2A2D") : (_cam ? "#C2F6F6F8" : "#F0F6F6F8")
    border.color: Tema.yuksekKarsitlik ? Tema.cizgi : Tema.koyu || koyuZorla ? "#38FFFFFF" : "#22000000"
}
