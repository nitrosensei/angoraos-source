import QtQuick
import QtQuick.Controls.Basic as C
import Angora
// Pencere içi büyük iletişim kutusu (ekleme, oluşturma, ayarlar)
C.Popup {
    id: d
    property string baslik: ""
    property int en: 640
    property int boy: 560
    parent: C.Overlay.overlay
    modal: true; dim: true; focus: true; padding: 0
    width: Math.min(en, parent ? parent.width - 32 : en); height: Math.min(boy, parent ? parent.height - 48 : boy)
    x: parent ? Math.round((parent.width - width) / 2) : 0; y: parent ? Math.round((parent.height - height) / 2) : 0
    closePolicy: C.Popup.CloseOnEscape
    C.Overlay.modal: Rectangle { color: "#55000000"; radius: 11 }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Tema.sure(130) } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Tema.sure(90) } }
    background: Rectangle { radius: 12; color: Tema.zemin; border.color: Tema.cizgi }
    Yz { x: 20; y: 16; width: parent.width - 40; boy: 15; font.weight: Font.Bold; text: d.baslik; Accessible.role: Accessible.Heading; Accessible.name: text }
}
