import QtQuick
import Angora

// Tarih ve Saat: internetten otomatik eşitleme (systemd-timesyncd), kapalıyken elle ayar, aranabilir saat dilimi.
Kaydirma {
    id: k
    property string dilim: Sistem.saatDilimi()
    property bool ntp: Sistem.agSaati()
    property var esitleme: Sistem.saatEsitleme()
    property var dilimler: Sistem.saatDilimleriAdli()
    property string arama: ""
    property string hata: ""
    readonly property var suzulmus: {
        var q = arama.trim().toLocaleLowerCase(Qt.locale("tr_TR"))
        if (q === "") return dilimler
        var s = []
        for (var i = 0; i < dilimler.length; i++) if (dilimler[i].ara.indexOf(q) >= 0 || dilimler[i].deger === dilim) s.push(dilimler[i])
        return s
    }
    readonly property string dilimAdi: {
        for (var i = 0; i < dilimler.length; i++) if (dilimler[i].deger === dilim) return dilimler[i].ad
        return dilim
    }
    property date simdi: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: k.simdi = new Date() }
    // Eşitleme durumu ağ gelince değişir: arada bir yeniden oku
    Timer { interval: 5000; running: k.ntp && !k.esitleme.esitlendi; repeat: true; onTriggered: k.esitleme = Sistem.saatEsitleme() }
    Connections {
        target: Sistem
        function onIslemBitti(t, b, m) {
            if (t === "saat") { k.dilim = Sistem.saatDilimi(); k.hata = b ? "" : "Saat dilimi değiştirilemedi." }
            if (t === "ntp") { k.ntp = Sistem.agSaati(); k.esitleme = Sistem.saatEsitleme(); k.hata = b ? "" : "Otomatik ayar değiştirilemedi." }
            if (t === "saatElle") { k.hata = b ? "" : "Saat ayarlanamadı. Tarihi GG.AA.YYYY, saati SS:DD biçiminde yazın."; if (b) k.simdi = new Date() }
        }
    }
    readonly property var a: Sistem.ayarlar
    function iki(n) { return (n < 10 ? "0" : "") + n }
    function elleAyarla() {
        var t = tarihAlani.text.trim().match(/^(\d{1,2})[.\/-](\d{1,2})[.\/-](\d{4})$/)
        var s = saatAlani.text.trim().match(/^(\d{1,2})[:.](\d{2})$/)
        if (!t || !s || +t[1] < 1 || +t[1] > 31 || +t[2] < 1 || +t[2] > 12 || +s[1] > 23 || +s[2] > 59) {
            hata = "Tarihi GG.AA.YYYY, saati SS:DD biçiminde yazın (ör. 13.11.2026 ve 12:45)."
            return
        }
        hata = ""
        Sistem.saatElleAyarla(t[3] + "-" + iki(+t[2]) + "-" + iki(+t[1]) + " " + iki(+s[1]) + ":" + s[2] + ":00")
    }
    function alanlariDoldur() {
        var d = new Date()
        tarihAlani.text = iki(d.getDate()) + "." + iki(d.getMonth() + 1) + "." + d.getFullYear()
        saatAlani.text = iki(d.getHours()) + ":" + iki(d.getMinutes())
    }
    onNtpChanged: if (!ntp) alanlariDoldur()
    Component.onCompleted: alanlariDoldur()

    Column {
        width: parent.width; spacing: 18
        Grup {
            Item { width: parent.width; height: 90
                Column { anchors.centerIn: parent
                    Text { anchors.horizontalCenter: parent.horizontalCenter
                           text: k.simdi.toLocaleTimeString(Qt.locale("tr_TR"), k.a.saat_24 !== false ? "HH:mm:ss" : "h:mm:ss AP")
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 34; font.weight: Font.Light }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: k.simdi.toLocaleDateString(Qt.locale("tr_TR"), "d MMMM yyyy, dddd"); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } } }
        }
        Grup {
            Satir { baslik: "Saati ve tarihi otomatik ayarla"
                    aciklama: !k.ntp ? "Kapalı: saat aşağıdan elle ayarlanır"
                            : k.esitleme.esitlendi ? "İnternet saatiyle eşitlendi"
                            : "İnternete bağlanınca eşitlenir"
                    cizgi: !k.ntp
                    Anahtar { acik: k.ntp; onDegisti: (x) => Sistem.agSaatiAyarla(x) } }
            Satir { baslik: "Tarih"; visible: !k.ntp
                    Alan { id: tarihAlani; width: 130; placeholderText: "GG.AA.YYYY"; inputMethodHints: Qt.ImhDate; onAccepted: k.elleAyarla() } }
            Satir { baslik: "Saat"; visible: !k.ntp; cizgi: false
                    Row { spacing: 8
                          Alan { id: saatAlani; width: 80; placeholderText: "SS:DD"; inputMethodHints: Qt.ImhTime; onAccepted: k.elleAyarla() }
                          Dugme { yazi: "Ayarla"; onTiklandi: k.elleAyarla() } } }
        }
        Grup {
            Satir { baslik: "Saat dilimi"; aciklama: k.dilimAdi || "Bilinmiyor"
                    Alan { width: 200; simge: Tema.i.ara; placeholderText: "Şehir ya da ülke ara"; onTextChanged: k.arama = text } }
            Satir { baslik: k.arama === "" ? "Tüm saat dilimleri" : k.suzulmus.length + " sonuç"
                    Secici { width: 300; secenekler: k.suzulmus; bosYazi: k.suzulmus.length ? "Seçin" : "Bulunamadı"
                             currentIndex: k.suzulmus.map(function (d) { return d.deger }).indexOf(k.dilim)
                             onActivated: (i) => Sistem.saatDilimiAyarla(k.suzulmus[i].deger) } }
            Satir { baslik: "24 saat biçimi"; cizgi: false
                    Anahtar { acik: k.a.saat_24 !== false; onDegisti: (x) => Sistem.ayarla("saat_24", x) } }
        }
        Text { visible: k.hata !== ""; width: parent.width; wrapMode: Text.Wrap; text: k.hata
               color: "#FF453A"; font.family: Tema.yazi; font.pixelSize: 12 }
    }
}
