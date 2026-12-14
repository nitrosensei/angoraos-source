import QtQuick

// Süreli geçiş: Hareket sisteminin süresi ve iOS eğrisiyle NumberAnimation (Behavior'lar için).
//   Behavior on opacity { Gecis { } }      Behavior on x { Gecis { tur: "uzun" } }
NumberAnimation {
    property var tur: "orta"             // "kisa" | "orta" | "uzun" | ms
    property bool cikisEgrisi: false     // hızlı başlayıp uzun yavaşlayan (fırlatma sonrası) eğri
    duration: Hareket.sure(tur)
    easing.type: Easing.BezierSpline
    easing.bezierCurve: cikisEgrisi ? Hareket.cikis : Hareket.egri
}
