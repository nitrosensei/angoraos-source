import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Parola üretici: Apple tarzı okunabilir (xxxxxx-xxxxxx-xxxxxx) ya da istenen uzunlukta rastgele.
Tabaka {
    id: u
    property var geri: null                 // Duzenle'den açıldıysa: parolayı alana koyar
    property bool okunabilir: true
    property int uzunluk: 20
    property bool rakam: true
    property bool simge: true
    property string parola: ""
    readonly property var guc: parola ? AnahtarZinciri.guc(parola) : ({})
    baslik: "Parola Üretici"
    altBaslik: okunabilir ? "Akılda kalması ve elle yazılması kolay, yine de tahmin edilemeyen bir parola." : "Tamamen rastgele karakterlerden oluşan bir parola."
    width: Math.min(parent ? parent.width - 60 : 540, 540)

    function ac(fn) { geri = fn || null; yenile(); open() }
    function yenile() { parola = AnahtarZinciri.uret(uzunluk, rakam, simge, okunabilir) }

    // Parola
    Rectangle {
        width: parent.width; height: pm.height + 30; radius: 10
        color: Tema.koyu ? "#1C1C1E" : "#F5F5F7"; border.color: Tema.cizgi
        Text {
            id: pm; x: 16; width: parent.width - 32 - 70; anchors.verticalCenter: parent.verticalCenter
            text: u.parola; wrapMode: Text.WrapAnywhere; color: Tema.metin
            font.family: Tema.mono; font.pixelSize: 19; font.weight: Font.Medium
            textFormat: Text.PlainText
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; spacing: 2
            SimgeDugme { kod: 0xF0450; ipucu: "Yeni Parola Üret"; onTiklandi: u.yenile() }
            SimgeDugme { kod: 0xF018F; ipucu: "Kopyala"; onTiklandi: { AnahtarZinciri.panoya(u.parola, true); p.toast("Parola kopyalandı", AnahtarZinciri.panoSuresi + " saniye sonra panodan silinecek.") } }
        }
    }
    Row {
        spacing: 8
        Repeater {
            model: 4
            Rectangle {
                required property int index
                width: 40; height: 4; radius: 2; anchors.verticalCenter: parent.verticalCenter
                readonly property int dolu: u.guc.zayif ? 1 : (u.guc.bit || 0) < 60 ? 2 : (u.guc.bit || 0) < 80 ? 3 : 4
                color: index < dolu ? (dolu === 1 ? Tema.kirmizi : dolu === 2 ? Tema.turuncu : Tema.yesil) : Tema.cizgi
            }
        }
        Text { text: u.guc.zayif ? "Zayıf" : (u.guc.bit || 0) < 60 ? "Orta" : (u.guc.bit || 0) < 80 ? "Güçlü" : "Çok güçlü"
               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
    }

    Grup {
        Satir {
            baslik: "Biçim"
            Secici { width: 150; secenekler: ["Okunabilir", "Rastgele"]; currentIndex: u.okunabilir ? 0 : 1; onActivated: (i) => { u.okunabilir = i === 0; u.yenile() } }
        }
        Satir {
            visible: !u.okunabilir
            baslik: "Uzunluk"
            Text { text: u.uzunluk + " karakter"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
            Kaydirici { width: 170; anchors.verticalCenter: parent.verticalCenter; deger: (u.uzunluk - 8) / 56
                        onSurukleniyor: (d) => { var n = 8 + Math.round(d * 56); if (n !== u.uzunluk) { u.uzunluk = n; u.yenile() } } }
        }
        Satir {
            visible: !u.okunabilir
            baslik: "Rakamlar (0–9)"
            Anahtar { acik: u.rakam; onDegisti: (a) => { u.rakam = a; u.yenile() } }
        }
        Satir {
            visible: !u.okunabilir; cizgi: false
            baslik: "Simgeler (! # $ % …)"
            Anahtar { acik: u.simge; onDegisti: (a) => { u.simge = a; u.yenile() } }
        }
    }

    dugmeler: [
        Dugme { yazi: u.geri ? "Vazgeç" : "Kapat"; onTiklandi: u.close() },
        Dugme { visible: !!u.geri; yazi: "Bu Parolayı Kullan"; birincil: true; onTiklandi: { var f = u.geri; u.close(); f(u.parola) } }
    ]
}
