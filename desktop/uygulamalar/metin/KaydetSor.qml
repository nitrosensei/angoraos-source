import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// "Değişiklikler kaydedilsin mi?" (macOS düzeni: solda Kaydetme, sağda Vazgeç ve Kaydet). Üstten iner.
// sor(ad, yolVar, kaydetFn, kaydetmeFn, vazgecFn)
C.Popup {
    id: d
    property string ad
    property bool yolVar: false
    property var _kaydet: null
    property var _kaydetme: null
    property var _vazgec: null
    property bool _secildi: false
    modal: true; dim: true
    width: 420; padding: 22
    x: (parent.width - width) / 2; y: 52
    closePolicy: C.Popup.CloseOnEscape
    function sor(a, yv, kaydetFn, kaydetmeFn, vazgecFn) {
        yolVar = yv
        ad = a; _kaydet = kaydetFn; _kaydetme = kaydetmeFn; _vazgec = vazgecFn; _secildi = false
        open()
        kaydetD.forceActiveFocus(Qt.TabFocusReason)
        if (typeof Sistem !== "undefined" && Sistem) Sistem.sesCal("uyari")
    }
    function sec(fn) { _secildi = true; close(); if (fn) fn() }
    onClosed: if (!_secildi && _vazgec) { _secildi = true; _vazgec() }
    C.Overlay.modal: Rectangle { color: Tema.koyu ? "#59000000" : "#33000000" }
    enter: Transition { NumberAnimation { property: "y"; from: Tema.azHareket ? 52 : 20; to: 52; duration: Tema.sure(160); easing.type: Easing.OutCubic }
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
    background: Rectangle { radius: 12; color: Tema.koyu ? Tema.yuzey : Tema.yuzey; border.color: Tema.yuksekKarsitlik ? Tema.kenar : Tema.cizgi }
    contentItem: Column {
        spacing: 12
        Accessible.role: Accessible.Dialog
        Accessible.name: baslik.text
        Accessible.description: aciklama.text
        Row {
            spacing: 14; width: parent.width
            UygSimge { ad: "angora-metin"; boyut: 48 }
            Column {
                width: parent.width - 62; spacing: 6
                Text { id: baslik; width: parent.width; wrapMode: Text.WordWrap
                       text: "“" + d.ad + "” belgesindeki değişiklikler kaydedilsin mi?"
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(14); font.weight: Font.Bold }
                Text { id: aciklama; width: parent.width; wrapMode: Text.WordWrap
                       text: "Kaydetmezseniz değişiklikleriniz kaybolur."
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
            }
        }
        Item {
            width: parent.width; height: kaydetD.height
            Dugme { yazi: "Kaydetme"; onTiklandi: d.sec(d._kaydetme); KeyNavigation.right: vazgecD }
            Row {
                anchors.right: parent.right; spacing: 8
                Dugme { id: vazgecD; yazi: "Vazgeç"; onTiklandi: d.sec(d._vazgec) }
                Dugme { id: kaydetD; yazi: d.yolVar ? "Kaydet" : "Kaydet…"; birincil: true; onTiklandi: d.sec(d._kaydet) }
            }
        }
    }
}
