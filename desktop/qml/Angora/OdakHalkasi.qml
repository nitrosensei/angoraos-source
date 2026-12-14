import QtQuick
// Klavye odağı halkası: Tab ile gelinen denetimin çevresinde vurgu renginde çerçeve (macOS gibi). Fareyle tıklayınca
// görünmez. Erişilebilirlik → Odak vurgusu açıksa daha kalın ve her odakta görünür. Kullanım: denetimin içine
// OdakHalkasi {} (hedef: ebeveyn).
Rectangle {
    id: h
    property Item hedef: parent
    property real yaricap: hedef && hedef.radius !== undefined ? hedef.radius + 3 : 6
    anchors.fill: hedef
    anchors.margins: Tema.odakVurgu ? -4 : -3
    radius: yaricap
    color: "transparent"
    border.width: Tema.odakVurgu ? 3.5 : 2.5
    border.color: Tema.odakVurgu ? Tema.vurgu : Tema.saydam(Tema.vurgu, 0.75)
    z: 100
    visible: !!hedef && hedef.activeFocus
             && (hedef.focusReason === Qt.TabFocusReason || hedef.focusReason === Qt.BacktabFocusReason
                 || hedef.focusReason === Qt.ShortcutFocusReason
                 || (Tema.odakVurgu && hedef.focusReason !== Qt.MouseFocusReason))
}
