import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora

// Kişi düzenleme kipi (yeni kişi de burada): alanlar, çok değerli satırlar (telefon, e-posta, adres, web), profil resmi.
Item {
    id: d
    property var kisi: ({})
    property string defter: ""
    property bool aktif: false
    property var t: ({})                 // taslak
    property string foto: ""             // "" değişmedi, "-" kaldır, dosya yolu
    signal bitti(string kimlik)
    signal vazgecildi
    signal silIstendi

    readonly property var telTurleri: ["cep", "iş", "ev", "ana", "iPhone", "faks", "diğer"]
    readonly property var epostaTurleri: ["ev", "iş", "diğer"]
    readonly property var adresTurleri: ["ev", "iş", "diğer"]
    readonly property bool yeni: !kisi || !kisi.kimlik
    readonly property string defterAdi: { var l = Kisiler.defterler; for (var i = 0; i < l.length; i++) if (l[i].kimlik === defter) return l[i].ad; return "" }

    onAktifChanged: if (aktif) hazirla()
    function hazirla() {
        var k = kisi && kisi.kimlik ? JSON.parse(JSON.stringify(kisi)) : {}
        ;(k.telefonlar || []).forEach(function (x) { if (telTurleri.indexOf(x.tur) < 0) x.tur = x.tur ? "diğer" : "cep" })
        ;(k.epostalar || []).forEach(function (x) { if (epostaTurleri.indexOf(x.tur) < 0) x.tur = x.tur ? "diğer" : "ev" })
        ;(k.adresler || []).forEach(function (x) { if (adresTurleri.indexOf(x.tur) < 0) x.tur = x.tur ? "diğer" : "ev" })
        t = {
            adi: k.adi || (k.kimlik && !k.adi && !k.soyad && !k.sirketMi ? k.ad : "") || "", soyad: k.soyad || "", onek: k.onek || "",
            ikinci: k.ikinci || "", sonek: k.sonek || "", sirket: k.sirket || "", bolum: k.bolum || "", unvan: k.unvan || "",
            takma: k.takma || "", not: k.not || "", sirketMi: !!k.sirketMi,
            telefonlar: k.telefonlar && k.telefonlar.length ? k.telefonlar : [{ tur: "cep", deger: "" }],
            epostalar: k.epostalar && k.epostalar.length ? k.epostalar : [{ tur: "ev", deger: "" }],
            adresler: k.adresler || [], webler: (k.webler || []).map(function (w) { return { deger: w } }),
            dogum: dogumYazi(k.dogum || "")
        }
        foto = ""
        hata.text = ""
        f.contentY = 0
        adAlani.forceActiveFocus()
    }
    function dogumYazi(v) {           // 1990-04-12 → 12.04.1990 ; -04-12 → 12.04
        var m = /^(\d{4})?-(\d{2})-(\d{2})$/.exec(v)
        return m ? m[3] + "." + m[2] + (m[1] ? "." + m[1] : "") : v
    }
    function dogumDeger(v) {
        v = v.trim()
        if (!v) return ""
        var m = /^(\d{1,2})[.\/ -](\d{1,2})(?:[.\/ -](\d{4}))?$/.exec(v)
        if (!m) return null
        var g = parseInt(m[1], 10), a = parseInt(m[2], 10)
        if (g < 1 || g > 31 || a < 1 || a > 12) return null
        return (m[3] || "") + "-" + (a < 10 ? "0" : "") + a + "-" + (g < 10 ? "0" : "") + g
    }
    function ekle(alan, oge) { t[alan].push(oge); tChanged() }
    function cikar(alan, i) { t[alan].splice(i, 1); tChanged() }
    function kaydet() {
        var dg = dogumDeger(t.dogum)
        if (dg === null) { hata.text = "Doğum gününü GG.AA.YYYY biçiminde yazın (yıl isteğe bağlı)."; return }
        var dolu = function (l) { return l.some(function (x) { return (x.deger || "").trim() !== "" }) }
        if (!t.adi.trim() && !t.soyad.trim() && !t.sirket.trim() && !dolu(t.telefonlar) && !dolu(t.epostalar)) {
            hata.text = "Kişinin adını ya da bir telefon/e-posta bilgisini yazın."; return }
        var v = JSON.parse(JSON.stringify(t))
        v.dogum = dg
        v.webler = v.webler.map(function (w) { return w.deger })
        v.fotoYolu = foto
        var k = Kisiler.kaydet(d.defter, yeni ? "" : kisi.kimlik, v)
        if (k) d.bitti(k)
    }
    Keys.onEscapePressed: d.vazgecildi()

    readonly property string onizleme: foto === "-" ? "" : foto !== "" ? Kisiler.fotoOnizleme(foto) : (kisi && kisi.foto ? kisi.foto : "")

    Flickable {
        id: f
        anchors.fill: parent; anchors.bottomMargin: alt.height
        contentHeight: ic.height + 50; clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { policy: f.contentHeight > f.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
        Column {
            id: ic
            x: 36; y: 26; width: Math.min(f.width - 72, 560)
            spacing: 16

            Row {
                spacing: 18
                Item {
                    width: 92; height: 92
                    Avatar { anchors.fill: parent; boyut: 92; foto: d.onizleme
                             harfler: ((d.t.adi || "").charAt(0) + (d.t.soyad || "").charAt(0)).toLocaleUpperCase(Qt.locale("tr_TR"))
                             sirket: !!d.t.sirketMi }
                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                        width: 62; height: 20; radius: 10; color: "#99000000"
                        Text { anchors.centerIn: parent; text: "düzenle"; color: "white"; font.family: Tema.yazi; font.pixelSize: 11 }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { var g = mapToItem(null, 0, height + 4)
                            menu.goster(g.x, g.y, [
                                { yazi: "Resim Seç…", simge: 0xF02E9, eylem: function () { resimDiyalog.open() } },
                                { yazi: "Memoji Kullan…", simge: 0xF0785, eylem: function () { memojiPencere.ac() } },
                                { ayrac: true },
                                { yazi: "Resmi Kaldır", simge: Tema.i.cop, devre: d.onizleme === "", eylem: function () { d.foto = "-" } }]) }
                    }
                }
                Column {
                    spacing: 8; anchors.verticalCenter: parent.verticalCenter
                    width: ic.width - 110
                    Row {
                        spacing: 8; width: parent.width
                        Alan { id: adAlani; width: (parent.width - 8) / 2; placeholderText: "Ad"; text: d.t.adi || ""; onTextEdited: d.t.adi = text
                               KeyNavigation.tab: soyadAlani }
                        Alan { id: soyadAlani; width: (parent.width - 8) / 2; placeholderText: "Soyad"; text: d.t.soyad || ""; onTextEdited: d.t.soyad = text }
                    }
                    Row {
                        spacing: 8; width: parent.width
                        Alan { width: (parent.width - 8) / 2; placeholderText: "Şirket"; text: d.t.sirket || ""; onTextEdited: d.t.sirket = text }
                        Alan { width: (parent.width - 8) / 2; placeholderText: "Unvan"; text: d.t.unvan || ""; onTextEdited: d.t.unvan = text }
                    }
                    Row {
                        spacing: 8
                        Anahtar { acik: !!d.t.sirketMi; onDegisti: (a) => { d.t.sirketMi = a; d.tChanged() } }
                        Text { text: "Şirket olarak göster"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                    }
                }
            }

            Text { visible: d.yeni && d.defterAdi !== ""; text: "Kaydedileceği yer: " + d.defterAdi; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }

            // Telefonlar
            CokluSatirlar {
                width: parent.width; baslik: "telefon"; ekleYazi: "telefon ekle"
                ogeler: d.t.telefonlar || []; turler: d.telTurleri
                yerTutucu: "+90 5xx xxx xx xx"; girdi: Qt.ImhDialableCharactersOnly
                onEkle: d.ekle("telefonlar", { tur: "cep", deger: "" })
                onCikar: (i) => d.cikar("telefonlar", i)
                onDegisti: (i, alan, deger) => d.t.telefonlar[i][alan] = deger
            }
            CokluSatirlar {
                width: parent.width; baslik: "e-posta"; ekleYazi: "e-posta ekle"
                ogeler: d.t.epostalar || []; turler: d.epostaTurleri
                yerTutucu: "ad@ornek.com"; girdi: Qt.ImhEmailCharactersOnly
                onEkle: d.ekle("epostalar", { tur: "ev", deger: "" })
                onCikar: (i) => d.cikar("epostalar", i)
                onDegisti: (i, alan, deger) => d.t.epostalar[i][alan] = deger
            }
            // Adresler
            Column {
                width: parent.width; spacing: 8
                Repeater {
                    model: d.t.adresler || []
                    Row {
                        id: ar
                        required property var modelData
                        required property int index
                        spacing: 8
                        SilDugmesi { onTiklandi: d.cikar("adresler", ar.index) }
                        Secici { width: 92; secenekler: d.adresTurleri; currentIndex: Math.max(0, d.adresTurleri.indexOf(ar.modelData.tur || "ev"))
                                 onActivated: (i) => d.t.adresler[ar.index].tur = d.adresTurleri[i] }
                        Column {
                            spacing: 6; width: ic.width - 136
                            Alan { width: parent.width; placeholderText: "Sokak, bina, daire"; text: ar.modelData.sokak || ""; onTextEdited: d.t.adresler[ar.index].sokak = text }
                            Row { spacing: 6; width: parent.width
                                Alan { width: 90; placeholderText: "Posta kodu"; text: ar.modelData.posta || ""; onTextEdited: d.t.adresler[ar.index].posta = text }
                                Alan { width: parent.width - 96; placeholderText: "İlçe / şehir"; text: ar.modelData.sehir || ""; onTextEdited: d.t.adresler[ar.index].sehir = text } }
                            Row { spacing: 6; width: parent.width
                                Alan { width: (parent.width - 6) / 2; placeholderText: "İl / bölge"; text: ar.modelData.bolge || ""; onTextEdited: d.t.adresler[ar.index].bolge = text }
                                Alan { width: (parent.width - 6) / 2; placeholderText: "Ülke"; text: ar.modelData.ulke || ""; onTextEdited: d.t.adresler[ar.index].ulke = text } }
                        }
                    }
                }
                EkleBaglantisi { yazi: "adres ekle"; onTiklandi: d.ekle("adresler", { tur: "ev", sokak: "", sehir: "", bolge: "", posta: "", ulke: "Türkiye" }) }
            }
            CokluSatirlar {
                width: parent.width; baslik: "web"; ekleYazi: "web sitesi ekle"
                ogeler: d.t.webler || []; turler: []
                yerTutucu: "ornek.com"; girdi: Qt.ImhUrlCharactersOnly
                onEkle: d.ekle("webler", { deger: "" })
                onCikar: (i) => d.cikar("webler", i)
                onDegisti: (i, alan, deger) => d.t.webler[i][alan] = deger
            }
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Grid {
                columns: 2; columnSpacing: 12; rowSpacing: 10
                verticalItemAlignment: Grid.AlignVCenter
                Text { width: 100; horizontalAlignment: Text.AlignRight; text: "doğum günü"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                Alan { width: 160; placeholderText: "GG.AA.YYYY"; text: d.t.dogum || ""; onTextEdited: d.t.dogum = text }
                Text { width: 100; horizontalAlignment: Text.AlignRight; text: "takma ad"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                Alan { width: ic.width - 112; text: d.t.takma || ""; onTextEdited: d.t.takma = text }
                Text { width: 100; horizontalAlignment: Text.AlignRight; text: "not"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                C.TextArea {
                    width: ic.width - 112; height: Math.max(70, implicitHeight)
                    text: d.t.not || ""; onTextChanged: if (d.aktif) d.t.not = text
                    wrapMode: TextEdit.Wrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                    selectionColor: Tema.secim; selectedTextColor: "white"
                    background: Rectangle { radius: 7; color: Tema.koyu ? "#1C1C1E" : "#FFFFFF"; border.color: Tema.koyu ? "#48484A" : "#D1D1D6" }
                }
            }
            Text { id: hata; visible: text !== ""; width: parent.width; wrapMode: Text.WordWrap; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
        }
    }
    Item {
        id: alt
        anchors.bottom: parent.bottom; width: parent.width; height: 48
        Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
        Dugme { visible: !d.yeni; x: 16; anchors.verticalCenter: parent.verticalCenter; yazi: "Kişiyi Sil…"; tehlike: true; onTiklandi: d.silIstendi() }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 8
            Dugme { yazi: "Vazgeç"; onTiklandi: d.vazgecildi() }
            Dugme { yazi: "Bitti"; birincil: true; onTiklandi: d.kaydet() }
        }
    }

    FileDialog {
        id: resimDiyalog
        title: "Profil resmi seçin"
        nameFilters: ["Resimler (*.jpg *.jpeg *.png *.webp *.heic *.bmp)", "Tüm dosyalar (*)"]
        onAccepted: d.foto = decodeURIComponent(selectedFile.toString().replace(/^file:\/\//, ""))
    }
    C.Popup {
        id: memojiPencere
        parent: C.Overlay.overlay
        property var liste: []
        function ac() { liste = Kisiler.memojiler(); open() }
        modal: true; dim: true
        width: 420; padding: 20
        x: (parent.width - width) / 2; y: 70
        C.Overlay.modal: Rectangle { color: "#40000000" }
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
        contentItem: Column {
            spacing: 14
            Text { text: "Memoji seçin"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
            Grid {
                visible: memojiPencere.liste.length > 0
                columns: 6; spacing: 8
                Repeater {
                    model: memojiPencere.liste
                    Rectangle {
                        required property string modelData
                        width: 56; height: 56; radius: 28
                        color: mfa.containsMouse ? Tema.secimSoluk : Tema.yuzey2
                        Image { anchors.fill: parent; anchors.margins: 4; source: "file://" + parent.modelData; fillMode: Image.PreserveAspectFit
                                sourceSize.width: 112; sourceSize.height: 112; asynchronous: true }
                        MouseArea { id: mfa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { d.foto = parent.modelData; memojiPencere.close() } }
                    }
                }
            }
            Text { visible: memojiPencere.liste.length === 0; width: 380; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                   text: "Henüz bir Memoji oluşturmadınız. Memoji Stüdyosu'nda kendinize benzeyen bir Memoji yapın; burada profil resmi olarak seçebilirsiniz." }
            Row {
                anchors.right: parent.right; spacing: 8
                Dugme { visible: memojiPencere.liste.length === 0; yazi: "Memoji Stüdyosu'nu Aç"; onTiklandi: { memojiPencere.close(); Sistem.calistir(["angora-memoji"]) } }
                Dugme { yazi: "Kapat"; onTiklandi: memojiPencere.close() }
            }
        }
    }
}
