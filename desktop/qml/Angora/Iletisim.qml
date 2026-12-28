import QtQuick
import QtQuick.Controls.Basic as C

// Pencere içi iletişim kutusu (macOS "sheet" gibi üstten iner).
// soru(baslik, metin, onayYazisi, onayFn, {alan: true, varsayilan: "", adSec: false, parola: false, tehlike: false,
//      ekYazi: "Kaldır", ekFn: işlev})   ekYazi: solda ikinci bir (tehlikeli) seçenek
C.Popup {
    id: d
    property string baslik
    property string metin
    property string onayYazisi: "Tamam"
    property string iptalYazisi: "Vazgeç"
    property bool alanVar: false
    property bool parola: false
    property bool tehlike: false
    property bool tekDugme: false
    property var onayFn: null
    property string ekYazi: ""
    property var ekFn: null
    property alias alanMetni: alan.text
    modal: true
    dim: true
    width: 380
    padding: 22
    x: (parent.width - width) / 2
    y: 60
    closePolicy: C.Popup.CloseOnEscape
    focus: true
    function soru(b, m_, onay, fn, sec) {
        sec = sec || {}
        baslik = b; metin = m_; onayYazisi = onay || "Tamam"; onayFn = fn
        alanVar = !!sec.alan; parola = !!sec.parola; tehlike = !!sec.tehlike; tekDugme = !!sec.tek
        ekYazi = sec.ekYazi || ""; ekFn = sec.ekFn || null
        alan.text = sec.varsayilan || ""
        open()
        if (alanVar) {
            alan.forceActiveFocus()
            // sec.adSec: dosya adlandırmada yalnız ad seçilir, uzantı yerinde kalır; klasör ve ".gizli" dosyada hepsi
            var n = sec.adSec ? alan.text.lastIndexOf(".") : -1
            if (n > 0) alan.select(0, n); else alan.selectAll()
        }
        // Klavye / Sesli Anlatım: odak düğmede (Enter basar, Esc vazgeçer); silme gibi tehlikeli işlemde "Vazgeç"te
        else (d.tehlike && !d.tekDugme ? iptalDugme : onayDugme).forceActiveFocus(Qt.TabFocusReason)
    }
    // Tek düğmeli uyarı (çoğunlukla "… yapılamadı"): macOS gibi uyarı sesi de çalar (Ayarlar → Ses'teki seçim)
    function bilgi(b, m_) { soru(b, m_, "Tamam", null, { tek: true }); if (typeof Sistem !== "undefined" && Sistem) Sistem.sesCal("uyari") }
    function ekSec() { var f = ekFn; close(); if (f) f() }
    function onayla() { close(); if (onayFn) onayFn(alan.text) }
    C.Overlay.modal: Rectangle { color: "#40000000" }
    enter: Transition { NumberAnimation { property: "y"; from: 20; to: 60; duration: 160; easing.type: Easing.OutCubic }
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
    background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
    contentItem: Column {
        Accessible.role: Accessible.Dialog
        Accessible.name: d.baslik
        Accessible.description: d.metin
        spacing: 12
        Text { text: d.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.Bold; width: parent.width; wrapMode: Text.WordWrap }
        Text { visible: d.metin !== ""; text: d.metin; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); width: parent.width; wrapMode: Text.WordWrap }
        Alan { id: alan; visible: d.alanVar; width: parent.width; echoMode: d.parola ? TextInput.Password : TextInput.Normal
               onAccepted: d.onayla() }
        Row {
            anchors.right: parent.right; spacing: 8
            Dugme { visible: d.ekYazi !== ""; yazi: d.ekYazi; tehlike: true; onTiklandi: d.ekSec() }
            Dugme { id: iptalDugme; visible: !d.tekDugme; yazi: d.iptalYazisi; onTiklandi: d.close() }
            Dugme { id: onayDugme; yazi: d.onayYazisi; birincil: !d.tehlike; tehlike: d.tehlike; onTiklandi: d.onayla() }
        }
    }
}
