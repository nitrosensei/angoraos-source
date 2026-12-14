import QtQuick
import Angora

// Hesap Makinesi (iPadOS/iOS hesap makinesi gibi): dört işlem (× ÷ önce: 3 + 4 × 2 = 11), yüzde, işaret,
// ardışık "=" (son işlemi yineler).
// Ondalık ayırıcı virgül, binlik ayırıcı nokta (Türkçe). Ekranda sağa/sola kaydırmak son rakamı siler.
// Klavye: rakamlar, + - * / , . Enter (=), Esc (AC), Backspace.
Pencere {
    id: p
    title: "Hesap Makinesi"
    width: 420; height: 640
    minimumWidth: 300; minimumHeight: 440
    baslikGoster: false

    // ── Hesap durumu ─────────────────────────────────────────
    property string giris: "0"        // ekrandaki sayı, ham biçim ("-12.5")
    property real birikim: 0          // işlem tuşuna basılınca ekrandaki değer (üstteki küçük satır)
    property string islem: ""         // son basılan, bekleyen işlem: + − × ÷ (tuş vurgusu)
    // İşlem önceliği: + − bekleyen toplam (topDeger/topIslem), × ÷ bekleyen çarpım (carpDeger/carpIslem)
    property real topDeger: 0
    property string topIslem: ""
    property real carpDeger: 0
    property string carpIslem: ""
    property bool yeni: true          // sonraki rakam yeni sayı başlatır
    property string sonIslem: ""      // ardışık "=" için
    property real sonDeger: 0
    property bool hata: false
    readonly property bool temizle: !yeni && giris !== "0"     // "C" mi "AC" mi

    function sayiYazi(x) {
        if (!isFinite(x)) return "NaN"
        var r = parseFloat(x.toPrecision(9))
        var m = Math.abs(r)
        if (m !== 0 && (m >= 1e9 || m < 1e-6)) {
            var e = r.toExponential(5).split("e")
            return e[0].replace(/\.?0+$/, "") + "e" + e[1].replace("+", "")
        }
        return String(r)
    }
    function hesapla(a, b, op) {
        if (op === "+") return a + b
        if (op === "−") return a - b
        if (op === "×") return a * b
        if (op === "÷") return b === 0 ? NaN : a / b
        return b
    }
    function sonuc(r) {
        if (!isFinite(r)) { hata = true; giris = "0"; islem = ""; topIslem = ""; carpIslem = ""; return false }
        giris = sayiYazi(r); return true
    }
    function rakam(d) {
        if (hata) hepsiniTemizle()
        if (yeni) { giris = d === "." ? "0." : d; yeni = false; return }
        if (d === "." && giris.indexOf(".") >= 0) return
        if (giris.replace("-", "").replace(".", "").length >= 9) return
        giris = (giris === "0" && d !== ".") ? d : giris === "-0" && d !== "." ? "-" + d : giris + d
    }
    function carpma(op) { return op === "×" || op === "÷" }
    function isle(op) {
        if (hata) return
        var x = parseFloat(giris)
        if (yeni && islem !== "") {
            // Yalnız işlem değiştirildi ("3 + ×" → 3 ×)
            if (carpIslem !== "" && !carpma(op)) {
                x = carpDeger; carpIslem = ""
                if (topIslem !== "") { x = hesapla(topDeger, x, topIslem); if (!sonuc(x)) return }
                topDeger = x; topIslem = op
            } else if (carpIslem === "" && carpma(op)) {
                carpDeger = x; carpIslem = op; topIslem = ""; topDeger = 0
            } else if (carpma(op)) carpIslem = op
            else topIslem = op
            islem = op; birikim = x
            return
        }
        // Bekleyen çarpma/bölme önce
        if (carpIslem !== "") { x = hesapla(carpDeger, x, carpIslem); carpIslem = ""; if (!sonuc(x)) return }
        if (carpma(op)) { carpDeger = x; carpIslem = op }
        else {
            if (topIslem !== "") { x = hesapla(topDeger, x, topIslem); if (!sonuc(x)) return }
            topDeger = x; topIslem = op
        }
        islem = op; birikim = x; yeni = true
    }
    function esittir() {
        if (hata) return
        var x = parseFloat(giris)
        if (topIslem !== "" || carpIslem !== "") {
            sonIslem = islem; sonDeger = x
            var r = x
            if (carpIslem !== "") r = hesapla(carpDeger, r, carpIslem)
            if (topIslem !== "") r = hesapla(topDeger, r, topIslem)
            islem = ""; topIslem = ""; carpIslem = ""
            sonuc(r)
        } else if (sonIslem !== "") sonuc(hesapla(x, sonDeger, sonIslem))
        yeni = true
    }
    function yuzde() {
        if (hata) return
        var x = parseFloat(giris)
        // "200 + 10 %" → 20 (iOS gibi); tek başına ya da × ÷ ile → x / 100
        sonuc(topIslem !== "" && carpIslem === "" ? topDeger * x / 100 : x / 100)
        yeni = false
    }
    function isaret() {
        if (hata) return
        giris = giris.charAt(0) === "-" ? giris.slice(1) : "-" + giris
        if (yeni && islem !== "") { giris = "-0"; yeni = false }
    }
    function sil() {
        if (hata || yeni) return
        giris = giris.length > 1 && giris !== "-0" ? giris.slice(0, -1) : "0"
        if (giris === "-") giris = "0"
    }
    function hepsiniTemizle() { giris = "0"; birikim = 0; islem = ""; topIslem = ""; carpIslem = ""; topDeger = 0; carpDeger = 0
                                yeni = true; sonIslem = ""; hata = false }
    function ac() { if (temizle) { giris = "0"; yeni = true } else hepsiniTemizle() }

    // Ekran biçimi: binlik nokta, ondalık virgül; girilen sondaki sıfırlar korunur
    function bicim(s) {
        if (hata) return "Hata"
        if (s.indexOf("e") >= 0) return s.replace(".", ",")
        var eksi = s.charAt(0) === "-"; if (eksi) s = s.slice(1)
        var n = s.split("."), t = n[0].replace(/\B(?=(\d{3})+(?!\d))/g, ".")
        return (eksi ? "-" : "") + t + (n.length > 1 ? "," + n[1] : "")
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        focus: true
        Keys.onPressed: (e) => {
            var t = e.text
            if (t >= "0" && t <= "9" && t.length === 1) rakam(t)
            else if (t === "," || t === ".") rakam(".")
            else if (t === "+") isle("+")
            else if (t === "-") isle("−")
            else if (t === "*" || t === "x") isle("×")
            else if (t === "/") isle("÷")
            else if (t === "%") yuzde()
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || t === "=") esittir()
            else if (e.key === Qt.Key_Escape || e.key === Qt.Key_Delete) hepsiniTemizle()
            else if (e.key === Qt.Key_Backspace) sil()
            else return
            e.accepted = true
        }

        readonly property real ara: Math.max(10, Math.min(width, height) * 0.03)
        readonly property real tusEn: (width - ara * 5) / 4
        readonly property real tusBoy: Math.min(tusEn, (height * 0.68 - ara * 6) / 5)
        readonly property bool yatay: width > height * 1.1

        // Ekran
        Item {
            id: ekran
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: tuslar.top
                      leftMargin: parent.ara * 2; rightMargin: parent.ara * 2; bottomMargin: parent.ara }
            Text {
                id: islemYazi
                anchors { right: parent.right; bottom: sayi.top; bottomMargin: 2 }
                visible: p.islem !== "" && !p.hata
                text: p.bicim(p.sayiYazi(p.birikim)) + " " + p.islem
                color: "#8E8E93"; font.family: Tema.yazi; font.pixelSize: Math.max(18, sayi.font.pixelSize * 0.28)
                font.features: { "tnum": 1 }
            }
            Text {
                id: sayi
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Math.min(parent.height, tuslar.parent.tusBoy * 1.25)
                horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignBottom
                text: p.bicim(p.giris)
                color: "white"; font.family: Tema.yazi; font.weight: Font.Light
                font.pixelSize: height * 0.92; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 20
                font.features: { "tnum": 1 }
            }
            // Kaydırarak son rakamı silme
            MouseArea {
                anchors.fill: sayi
                property real bx: 0
                onPressed: (m) => bx = m.x
                onReleased: (m) => { if (Math.abs(m.x - bx) > 30) p.sil() }
            }
        }

        Flow {
            id: tuslar
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: parent.ara * 1.5 }
            width: parent.tusEn * 4 + parent.ara * 3; spacing: parent.ara
            readonly property var tanim: [
                { y: p.temizle ? "C" : "AC", t: "ust", f: function () { p.ac() } },
                { s: 0xF14C9, t: "ust", f: function () { p.isaret() } },
                { s: 0xF03F0, t: "ust", f: function () { p.yuzde() } },
                { y: "÷", t: "op", f: function () { p.isle("÷") } },
                { y: "7" }, { y: "8" }, { y: "9" },
                { y: "×", t: "op", f: function () { p.isle("×") } },
                { y: "4" }, { y: "5" }, { y: "6" },
                { y: "−", t: "op", f: function () { p.isle("−") } },
                { y: "1" }, { y: "2" }, { y: "3" },
                { y: "+", t: "op", f: function () { p.isle("+") } },
                { y: "0", genis: true }, { y: ",", f: function () { p.rakam(".") } },
                { y: "=", t: "op", f: function () { p.esittir() } }]
            Repeater {
                model: tuslar.tanim
                Rectangle {
                    id: tus
                    required property var modelData
                    readonly property var d: modelData
                    readonly property bool secili: d.t === "op" && d.y !== "=" && p.islem === d.y && p.yeni
                    width: d.genis ? tuslar.parent.tusEn * 2 + tuslar.spacing : tuslar.parent.tusEn
                    height: tuslar.parent.tusBoy
                    radius: height / 2
                    readonly property color zemin: d.t === "ust" ? "#A5A5A5" : d.t === "op" ? (secili ? "white" : "#FF9F0A") : "#333333"
                    color: basili.pressed ? Qt.lighter(zemin, d.t === "ust" ? 1.25 : 1.6) : zemin
                    Behavior on color { ColorAnimation { duration: basili.pressed ? 0 : 260 } }
                    Text {
                        visible: !tus.d.s
                        anchors.verticalCenter: parent.verticalCenter
                        x: tus.d.genis ? tuslar.parent.tusEn / 2 - width / 2 : (parent.width - width) / 2
                        text: tus.d.y || ""
                        color: tus.d.t === "ust" ? "black" : tus.secili ? "#FF9F0A" : "white"
                        font.family: Tema.yazi; font.pixelSize: tus.height * (tus.d.t === "op" ? 0.46 : 0.4)
                        font.weight: tus.d.t === "ust" ? Font.Medium : Font.Normal
                    }
                    Simge { visible: !!tus.d.s; anchors.centerIn: parent; kod: tus.d.s || 0; boyut: tus.height * 0.38; color: "black" }
                    MouseArea {
                        id: basili
                        anchors.fill: parent
                        onClicked: { if (tus.d.f) tus.d.f(); else p.rakam(tus.d.y) }
                    }
                }
            }
        }
    }
}
