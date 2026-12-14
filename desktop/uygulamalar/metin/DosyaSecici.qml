import QtQuick
import QtQuick.Controls.Basic as C
import QtCore
import Angora

// Aç / Kaydet iletişim kutusu (macOS sayfası gibi pencerenin üstünden iner). Kendi QML'imiz: koyu/açık temaya ve
// yüksek karşıtlığa birebir uyar (GTK/Qt dosya diyaloğu açılmaz).
//   acIcin(fn(yol))      kaydetIcin(onerilenAd, bicimler, secili, fn(yol, bicimNo))
//   bicimler: [{ ad: "Zengin Metin (RTF)", uz: "rtf" }, …]  (boşsa biçim seçici görünmez)
C.Popup {
    id: d
    property bool kaydet: false
    property string dizin: ""
    property var ogeler: []
    property int secili: -1
    property var bicimler: []
    property int bicimNo: 0
    property bool gizli: false
    property var _fn: null
    property var _yerler: []
    property var _gecmis: []
    modal: true; dim: true
    width: Math.min(780, parent.width - 40)
    height: Math.min(520, parent.height - 70)
    x: (parent.width - width) / 2; y: 46
    padding: 0
    closePolicy: C.Popup.CloseOnEscape
    focus: true

    Settings { id: kayit; category: "metin"; property string sonKlasor: "" }

    function _baslat(fn) {
        _fn = fn
        _yerler = Metin.yerler()
        var b = kayit.sonKlasor && Metin.klasorMu(kayit.sonKlasor) ? kayit.sonKlasor : (_yerler.length > 1 ? _yerler[1].yol : _yerler[0].yol)
        _gecmis = []
        git(b, false)
        open()
    }
    function acIcin(fn, baslangic) {
        kaydet = false; bicimler = []
        _baslat(fn)
        if (baslangic && Metin.klasorMu(baslangic)) git(baslangic, false)
        liste.forceActiveFocus()
    }
    function kaydetIcin(onerilen, bic, bn, fn, baslangic) {
        kaydet = true; bicimler = bic || []; bicimNo = bn || 0
        _baslat(fn)
        if (baslangic && Metin.klasorMu(baslangic)) git(baslangic, false)
        ad.text = onerilen
        ad.forceActiveFocus()
        var nokta = onerilen.lastIndexOf(".")
        ad.select(0, nokta > 0 ? nokta : onerilen.length)
    }
    function git(y, gecmise) {
        if (gecmise !== false && dizin) _gecmis.push(dizin)
        dizin = y
        yenile()
    }
    function yenile() { ogeler = Metin.liste(dizin, gizli, ""); secili = -1; liste.positionViewAtBeginning() }
    function geri() { if (_gecmis.length) git(_gecmis.pop(), false) }
    function yukari() { var u = Metin.klasor(dizin); if (u && u !== dizin) git(u) }
    function onayla() {
        if (kaydet) {
            var a = ad.text.trim()
            if (!a) return
            if (a.indexOf("/") >= 0) { iletisim.bilgi("Bu ad kullanılamaz", "Dosya adında “/” olamaz."); return }
            if (bicimler.length && a.indexOf(".") < 0) a += "." + bicimler[bicimNo].uz
            var y = Metin.birlestir(dizin, a)
            if (Metin.klasorMu(y)) { git(y); return }
            if (Metin.varMi(y)) {
                iletisim.soru("“" + a + "” zaten var. Değiştirilsin mi?", "Bu klasörde aynı adlı bir dosya var. Değiştirirseniz eski içeriğin yerine bu belge yazılır.",
                              "Değiştir", function () { d._bitir(y) }, { tehlike: true })
                return
            }
            _bitir(y)
        } else {
            if (secili < 0) return
            var o = ogeler[secili]
            if (o.klasor) git(o.yol); else _bitir(o.yol)
        }
    }
    function _bitir(y) {
        kayit.sonKlasor = dizin
        close()
        if (_fn) _fn(y, bicimNo)
    }
    function bicimSec(i) {
        bicimNo = i
        var a = ad.text, n = a.lastIndexOf(".")
        ad.text = (n > 0 ? a.substring(0, n) : a) + "." + bicimler[i].uz
    }

    C.Overlay.modal: Rectangle { color: Tema.koyu ? "#59000000" : "#33000000" }
    enter: Transition { NumberAnimation { property: "y"; from: Tema.azHareket ? 46 : 14; to: 46; duration: Tema.sure(170); easing.type: Easing.OutCubic }
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
    background: Rectangle { radius: 12; color: Tema.zemin; border.color: Tema.yuksekKarsitlik ? Tema.kenar : Tema.cizgi; clip: true }

    contentItem: Item {
        Accessible.role: Accessible.Dialog
        Accessible.name: d.kaydet ? "Kaydet" : "Aç"

        // ── Üst: kaydet adı / gezinme ───────────────────────────
        Column {
            id: ust
            width: parent.width
            Item {
                visible: d.kaydet
                width: parent.width; height: visible ? 58 : 0
                Row {
                    anchors.centerIn: parent; spacing: 10
                    Text { text: "Kaydet:"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); anchors.verticalCenter: parent.verticalCenter }
                    Alan { id: ad; width: 300; ad: "Dosya adı"; onAccepted: d.onayla(); Keys.onEscapePressed: d.close() }
                    Secici {
                        visible: d.bicimler.length > 1
                        width: 200; ad: "Biçim"
                        secenekler: d.bicimler.map(function (x) { return x.ad })
                        currentIndex: d.bicimNo
                        onActivated: (i) => d.bicimSec(i)
                    }
                }
            }
            Item {
                width: parent.width; height: 44
                Row {
                    x: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                    SimgeDugme { kod: Tema.i.geri; ipucu: "Geri"; etkin: d._gecmis.length > 0; onTiklandi: d.geri() }
                    SimgeDugme { kod: Tema.i.yukari; ipucu: "Üst klasör"; etkin: d.dizin !== "/"; onTiklandi: d.yukari() }
                }
                Text {
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width - 260)
                    text: Metin.klasorAdi(Metin.birlestir(d.dizin, "x")) || "/"
                    elide: Text.ElideLeft
                    color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.DemiBold
                }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                    SimgeDugme { kod: d.gizli ? Tema.i.gozat : Tema.i.gizle; secili: d.gizli; ipucu: d.gizli ? "Gizli dosyaları gizle" : "Gizli dosyaları göster"
                                 onTiklandi: { d.gizli = !d.gizli; d.yenile() } }
                    SimgeDugme { visible: d.kaydet; kod: 0xF0B9D; ipucu: "Yeni klasör"
                                 onTiklandi: { var y = Metin.yeniKlasor(d.dizin); if (y) d.git(y) } }
                }
                Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
            }
        }

        // ── Kenar: yerler ───────────────────────────────────────
        Rectangle {
            id: kenar
            anchors.top: ust.bottom; anchors.bottom: alt.top
            width: 176
            color: Tema.kenarCubugu
            Column {
                x: 8; y: 8; width: parent.width - 16; spacing: 1
                Text { text: "Konumlar"; leftPadding: 8; bottomPadding: 4; color: Tema.metin2; font.family: Tema.yazi
                       font.pixelSize: Tema.yz(11); font.weight: Font.DemiBold }
                Repeater {
                    model: d._yerler
                    Rectangle {
                        id: yr
                        required property var modelData
                        readonly property bool sec: d.dizin === modelData.yol
                        width: parent.width; height: 28; radius: 6
                        color: sec ? Tema.secimSoluk : ym.containsMouse ? Tema.uzerinde : "transparent"
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.ad
                        Accessible.onPressAction: d.git(modelData.yol)
                        Simge { x: 8; anchors.verticalCenter: parent.verticalCenter; kod: yr.modelData.simge; boyut: 16; color: Tema.vurgu }
                        Text { x: 32; width: parent.width - 38; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                               text: yr.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
                        MouseArea { id: ym; anchors.fill: parent; hoverEnabled: true; onClicked: d.git(yr.modelData.yol) }
                    }
                }
            }
            Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Tema.cizgi }
        }

        // ── Dosya listesi ───────────────────────────────────────
        Rectangle {
            anchors.top: ust.bottom; anchors.bottom: alt.top; anchors.left: kenar.right; anchors.right: parent.right
            color: Tema.yuzey
            Row {
                id: basliklar
                x: 12; height: 26; width: parent.width - 24
                Text { width: parent.width - 260; text: "Ad"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); anchors.verticalCenter: parent.verticalCenter; leftPadding: 30 }
                Text { width: 150; text: "Değiştirilme"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); anchors.verticalCenter: parent.verticalCenter }
                Text { width: 110; text: "Boyut"; horizontalAlignment: Text.AlignRight; rightPadding: 8; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); anchors.verticalCenter: parent.verticalCenter }
            }
            Rectangle { y: basliklar.height; width: parent.width; height: 1; color: Tema.cizgi }
            ListView {
                id: liste
                anchors.fill: parent; anchors.topMargin: basliklar.height + 1
                clip: true; boundsBehavior: Flickable.StopAtBounds
                model: d.ogeler
                currentIndex: d.secili
                activeFocusOnTab: true
                keyNavigationEnabled: false
                Accessible.role: Accessible.List
                Accessible.name: "Dosyalar"
                C.ScrollBar.vertical: C.ScrollBar {
                    id: lsb
                    contentItem: Rectangle { implicitWidth: 6; radius: 3; color: Tema.saydam(Tema.metin, lsb.pressed ? 0.5 : 0.3); opacity: lsb.active ? 1 : 0
                                             Behavior on opacity { NumberAnimation { duration: Tema.sure(200) } } }
                }
                Keys.onDownPressed: { d.secili = Math.min(d.ogeler.length - 1, d.secili + 1); positionViewAtIndex(d.secili, ListView.Contain) }
                Keys.onUpPressed: { d.secili = Math.max(0, d.secili - 1); positionViewAtIndex(d.secili, ListView.Contain) }
                Keys.onReturnPressed: d.onayla()
                Keys.onEnterPressed: d.onayla()
                Keys.onPressed: (e) => { if (e.key === Qt.Key_Backspace) { d.yukari(); e.accepted = true } }
                delegate: Rectangle {
                    id: s
                    required property var modelData
                    required property int index
                    readonly property bool sec: d.secili === index
                    readonly property bool soluk: d.kaydet && !modelData.klasor
                    width: liste.width; height: 28
                    color: sec ? (liste.activeFocus || !d.kaydet ? Tema.vurgu : Tema.secimSoluk) : (index % 2 ? Tema.saydam(Tema.metin, 0.025) : "transparent")
                    Accessible.role: Accessible.ListItem
                    Accessible.name: modelData.ad + (modelData.klasor ? ", klasör" : "")
                    Accessible.selected: sec
                    readonly property color yaziRenk: sec && (liste.activeFocus || !d.kaydet) ? "white" : (soluk ? Tema.metin3 : Tema.metin)
                    Row {
                        x: 12; width: parent.width - 24; height: parent.height
                        Item {
                            width: parent.width - 260; height: parent.height
                            Simge { x: 4; anchors.verticalCenter: parent.verticalCenter; boyut: 17
                                    kod: s.modelData.klasor ? Tema.i.klasor : 0xF09EE
                                    color: s.sec && (liste.activeFocus || !d.kaydet) ? "white" : s.modelData.klasor ? Tema.vurgu : Tema.metin2 }
                            Text { x: 30; width: parent.width - 34; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle
                                   text: s.modelData.ad; color: s.yaziRenk; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
                        }
                        Text { width: 150; anchors.verticalCenter: parent.verticalCenter; text: s.modelData.tarih
                               color: s.sec && (liste.activeFocus || !d.kaydet) ? "white" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                        Text { width: 110; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight; rightPadding: 8
                               text: s.modelData.klasor ? "—" : Tema.boyutYazi(s.modelData.boyut)
                               color: s.sec && (liste.activeFocus || !d.kaydet) ? "white" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: { d.secili = s.index; liste.forceActiveFocus()
                                     if (d.kaydet && !s.modelData.klasor) ad.text = s.modelData.ad }
                        onDoubleClicked: { d.secili = s.index
                                           if (s.modelData.klasor) d.git(s.modelData.yol)
                                           else if (d.kaydet) { ad.text = s.modelData.ad; d.onayla() } else d.onayla() }
                    }
                }
            }
            Text {
                visible: d.ogeler.length === 0
                anchors.centerIn: parent
                text: "Bu klasör boş"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
            }
        }

        // ── Alt: düğmeler ───────────────────────────────────────
        Item {
            id: alt
            anchors.bottom: parent.bottom
            width: parent.width; height: 56
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Row {
                anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                Dugme { yazi: "Vazgeç"; onTiklandi: d.close() }
                Dugme { yazi: d.kaydet ? "Kaydet" : "Aç"; birincil: true
                        etkin: d.kaydet ? ad.text.trim() !== "" : d.secili >= 0
                        onTiklandi: d.onayla() }
            }
        }
    }
    Iletisim { id: iletisim; parent: C.Overlay.overlay }
}
