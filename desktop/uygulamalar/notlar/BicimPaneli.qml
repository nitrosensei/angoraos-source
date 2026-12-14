import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// "Aa" biçim paneli (Apple Notlar'daki gibi): paragraf stilleri, yazı biçimi, listeler. Seçili olan vurgulanır.
C.Popup {
    id: bp
    property var duzenleyici
    property color vurgu: "#E5A800"
    readonly property var b: duzenleyici ? duzenleyici.bicim : ({})
    parent: C.Overlay.overlay
    width: 250
    padding: 10
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutsideParent
    function ac(oge) {
        var q = oge.mapToItem(null, oge.width / 2, oge.height + 6)
        x = Math.max(6, Math.min(q.x - width / 2, parent.width - width - 6)); y = q.y
        open()
    }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 90 } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 110 } }
    background: Rectangle {
        radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi
        layer.enabled: true
    }
    contentItem: Column {
        spacing: 2
        Repeater {
            model: [{ t: "baslik", ad: "Başlık", px: 20, w: Font.Bold, k: "Ctrl+Shift+T" },
                    { t: "altbaslik", ad: "Ara Başlık", px: 16, w: Font.Bold, k: "Ctrl+Shift+H" },
                    { t: "ust", ad: "Alt Başlık", px: 14, w: Font.Bold, k: "Ctrl+Shift+J" },
                    { t: "govde", ad: "Gövde", px: 13, w: Font.Normal, k: "Ctrl+Shift+B" },
                    { t: "es", ad: "Eş Aralıklı", px: 13, w: Font.Normal, k: "Ctrl+Shift+M", es: true }]
            Rectangle {
                id: st
                required property var modelData
                width: 230; height: 32; radius: 7
                readonly property bool secili: bp.b.stil === modelData.t
                color: secili ? Tema.saydam(bp.vurgu, Tema.koyu ? 0.4 : 0.28) : sm.containsMouse ? Tema.uzerinde : "transparent"
                Text { x: 10; anchors.verticalCenter: parent.verticalCenter; text: st.modelData.ad; color: Tema.metin
                       font.family: st.modelData.es ? "JetBrains Mono" : Tema.yazi; font.pixelSize: st.modelData.px; font.weight: st.modelData.w }
                Text { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                       text: st.modelData.k; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
                MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; onClicked: bp.duzenleyici.stil(st.modelData.t) }
            }
        }
        Item { width: 1; height: 6 }
        Row {
            spacing: 6
            Repeater {
                model: [{ o: "kalin", k: 0xF0264, ip: "Kalın (Ctrl+B)" }, { o: "italik", k: 0xF0277, ip: "İtalik (Ctrl+I)" },
                        { o: "alti", k: 0xF0287, ip: "Altı çizili (Ctrl+U)" }, { o: "ustu", k: 0xF0281, ip: "Üstü çizili (Ctrl+Shift+X)" }]
                Rectangle {
                    id: bd
                    required property var modelData
                    width: 53; height: 34; radius: 8
                    readonly property bool secili: !!bp.b[modelData.o]
                    color: secili ? Tema.saydam(bp.vurgu, Tema.koyu ? 0.4 : 0.28) : bm.containsMouse ? Tema.uzerinde : (Tema.koyu ? "#3A3A3C" : "#F2F2F7")
                    Simge { anchors.centerIn: parent; kod: bd.modelData.k; boyut: 19 }
                    MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; onClicked: bp.duzenleyici.bicimUygula(bd.modelData.o) }
                    C.ToolTip.visible: bm.containsMouse; C.ToolTip.delay: 700; C.ToolTip.text: modelData.ip
                }
            }
        }
        Item { width: 1; height: 4 }
        Row {
            spacing: 6
            Repeater {
                model: [{ t: "madde", k: 0xF0279, ip: "Madde işaretli liste (Ctrl+Shift+8)" }, { t: "numara", k: 0xF027B, ip: "Numaralı liste (Ctrl+Shift+7)" },
                        { t: "onay", k: 0xF0134, ip: "Onay listesi (Ctrl+Shift+L)" }]
                Rectangle {
                    id: ld
                    required property var modelData
                    width: 72; height: 34; radius: 8
                    readonly property bool secili: bp.b.liste === modelData.t
                    color: secili ? Tema.saydam(bp.vurgu, Tema.koyu ? 0.4 : 0.28) : lm.containsMouse ? Tema.uzerinde : (Tema.koyu ? "#3A3A3C" : "#F2F2F7")
                    Simge { anchors.centerIn: parent; kod: ld.modelData.k; boyut: 19 }
                    MouseArea { id: lm; anchors.fill: parent; hoverEnabled: true; onClicked: bp.duzenleyici.listeYap(ld.modelData.t) }
                    C.ToolTip.visible: lm.containsMouse; C.ToolTip.delay: 700; C.ToolTip.text: modelData.ip
                }
            }
        }
        Text { width: 230; topPadding: 8; wrapMode: Text.WordWrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
               text: "Liste maddesini içeri almak için Tab, dışarı almak için Shift+Tab." }
    }
}
