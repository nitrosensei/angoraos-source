import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora

// Kişiler: macOS Kişiler düzeni — kenar çubuğunda adres defterleri, ortada aranabilir alfabetik liste, sağda kart.
// Veriler 'Kisiler' arka ucundan (angora/kisiler_arka.py): yerel vCard deposu + CardDAV hesapları (iCloud, Google,
// Nextcloud…) + NitroDrop ile bağlı telefonun kişileri (Ayarlar → NitroDrop → Telefon → Kişileri Al). Hesaplar Sistem Ayarları → İnternet Hesapları'ndan eklenir.
Pencere {
    id: p
    title: defterAdi
    altBaslik: liste.length === 1 ? "1 kişi" : liste.length + " kişi"
    width: 1000; height: 660
    minimumWidth: 780; minimumHeight: 480
    kenarCubuguVar: true
    kenarGenislik: 214

    property string defter: ""            // "" = Tüm Kişiler
    property string arama: ""
    property string secili: ""
    property bool duzenle: false
    property string yeniDefter: ""        // yeni kişi bu deftere
    property var liste: []
    property var kisi: ({})
    property double simdi: Date.now()

    readonly property var defterBilgi: { var l = Kisiler.defterler; for (var i = 0; i < l.length; i++) if (l[i].kimlik === defter) return l[i]; return null }
    readonly property string defterAdi: defter === "" ? "Tüm Kişiler" : (defterBilgi ? defterBilgi.ad : "Kişiler")
    readonly property bool yazilabilir: defter === "" || (defterBilgi && !defterBilgi.salt)

    function yenile() {
        liste = Kisiler.liste(defter, arama)
        if (secili && !duzenle) {
            kisi = Kisiler.kisi(secili)
            if (!kisi.kimlik) secili = ""
        }
        if (!secili && !duzenle && liste.length) sec(liste[0].kimlik)
        if (!liste.length && !duzenle) { secili = ""; kisi = ({}) }
    }
    function sec(k) {
        if (duzenle) return
        secili = k
        kisi = k ? Kisiler.kisi(k) : ({})
    }
    function yeniKisi() {
        yeniDefter = (defter !== "" && yazilabilir) ? defter : Kisiler.varsayilanDefter()
        secili = ""
        kisi = ({})
        duzenle = true
    }
    function bitti(kimlik) {
        duzenle = false
        if (kimlik) { secili = kimlik; arama = ""; aramaAlani.text = "" }
        yenile()
    }
    function vcfAc(yol) {
        var n = Kisiler.kartSayisi(yol)
        var hedef = (defter !== "" && yazilabilir) ? defter : Kisiler.varsayilanDefter()
        var hedefAd = "Bu Bilgisayarda"
        Kisiler.defterler.forEach(function (d) { if (d.kimlik === hedef) hedefAd = d.ad })
        var ad = decodeURIComponent(yol.toString().split("/").pop())
        if (n <= 0) { iletisim.bilgi("“" + ad + "” açılamadı", "Bu dosyada okunabilir bir kişi kartı bulunamadı."); return }
        iletisim.soru("“" + ad + "” içe aktarılsın mı?", (n === 1 ? "1 kişi" : n + " kişi") + " “" + hedefAd + "” adres defterine eklenecek. Aynı kişi zaten varsa güncellenir.",
                      "İçe Aktar", function () {
                          var s = Kisiler.iceAktar(yol.toString(), hedef)
                          if (s > 0) p.defter = (p.defter === hedef ? p.defter : "")
                      })
    }
    function argumanlar(a) {
        for (var i = 0; i < a.length; i++) {
            var x = a[i]
            if (/\.vcf$/i.test(x) || /\.vcard$/i.test(x)) vcfAc(x.indexOf("://") > 0 ? x : "file://" + x)
        }
    }

    onDefterChanged: { secili = ""; yenile() }
    onAramaChanged: yenile()
    Connections { target: Kisiler; function onKisilerDegisti() { p.yenile() }
                  function onBildirim(b, m) { iletisim.bilgi(b, m) } }
    Connections { target: Uyg; function onIstendi(a) { p.argumanlar(a) } }
    Component.onCompleted: { yenile(); argumanlar(Uyg.argumanlar) }
    Timer { interval: 30000; running: true; repeat: true; onTriggered: p.simdi = Date.now() }

    function oncesi(t) {
        if (!t) return ""
        var fark = (simdi - t) / 1000
        if (fark < 60) return "Az önce eşitlendi"
        if (fark < 3600) return Math.floor(fark / 60) + " dk önce eşitlendi"
        var d = new Date(t)
        return "Eşitlendi: " + (d.getHours() < 10 ? "0" : "") + d.getHours() + ":" + (d.getMinutes() < 10 ? "0" : "") + d.getMinutes()
    }

    // ── Araç çubuğu ───────────────────────────────────────────
    araclar: [
        SimgeDugme {
            kod: 0xF0450; visible: Kisiler.hesapVar; etkin: !Kisiler.esitleniyor
            RotationAnimation on rotation { running: Kisiler.esitleniyor; from: 0; to: 360; duration: 900; loops: Animation.Infinite
                                            onStopped: parent.rotation = 0 }
            onTiklandi: Kisiler.esitle()
            C.ToolTip.visible: hov.hovered; C.ToolTip.text: "Şimdi eşitle"; C.ToolTip.delay: 600
            HoverHandler { id: hov }
        },
        SimgeDugme {
            kod: 0xF01D8
            onTiklandi: { var g = mapToItem(null, 0, height + 4)
                menu.goster(g.x - 200, g.y, [
                    { yazi: "Yeni Kişi", simge: Tema.i.arti, eylem: p.yeniKisi, devre: !p.yazilabilir },
                    { ayrac: true },
                    { yazi: "vCard İçe Aktar…", simge: 0xF0220, eylem: function () { iceDiyalog.open() }, devre: !p.yazilabilir },
                    { yazi: "Seçili Kişiyi Dışa Aktar…", simge: 0xF021D, devre: !p.secili,
                      eylem: function () { disaDiyalog.kimlikler = [p.secili]; disaDiyalog.currentFile = "file:///" + Kisiler.disaAktarAdi(p.secili); disaDiyalog.open() } },
                    { yazi: "Bu Listeyi Dışa Aktar…", simge: 0xF021D, devre: p.liste.length === 0,
                      eylem: function () { disaDiyalog.kimlikler = p.liste.map(function (x) { return x.kimlik }); disaDiyalog.currentFile = "file:///" + p.defterAdi + ".vcf"; disaDiyalog.open() } },
                    { ayrac: true },
                    { yazi: "Hesaplar…", simge: Tema.i.bulut, eylem: function () { Sistem.calistir(["angora-ayarlar", "hesaplar"]) } }
                ]) }
        },
        SimgeDugme { kod: Tema.i.arti; etkin: p.yazilabilir && !p.duzenle; onTiklandi: p.yeniKisi() }
    ]

    // ── Kenar çubuğu ──────────────────────────────────────────
    kenarIcerik: Item {
        anchors.fill: parent
        Flickable {
            id: kf
            anchors.fill: parent; anchors.bottomMargin: altBilgi.height + 8
            contentHeight: kenarSutun.height + 16; clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: kenarSutun
                x: 10; y: 6; width: parent.width - 20
                spacing: 2
                KenarSatir { yazi: "Tüm Kişiler"; simge: 0xF000E; sayi: Kisiler ? Kisiler.toplam : 0; secili: p.defter === ""; onTiklandi: p.defter = "" }
                Repeater {
                    model: Kisiler.defterler
                    Column {
                        id: dg
                        required property var modelData
                        required property int index
                        width: parent.width
                        readonly property bool grupBasi: !!Kisiler && Kisiler.defterler.length > 1 && (index === 0 || Kisiler.defterler[index - 1].grup !== modelData.grup)
                        Text { visible: dg.grupBasi; text: dg.modelData.grup; width: parent.width; elide: Text.ElideRight
                               topPadding: 14; bottomPadding: 4; leftPadding: 8
                               color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
                        KenarSatir {
                            yazi: dg.modelData.ad
                            simge: dg.modelData.tur === "telefon" ? Tema.i.telefon : dg.modelData.tur === "yerel" ? 0xF0322 : 0xF0006
                            sayi: dg.modelData.sayi
                            kilitli: dg.modelData.salt
                            secili: p.defter === dg.modelData.kimlik
                            onTiklandi: p.defter = dg.modelData.kimlik
                        }
                    }
                }
            }
        }
        // Eşitleme durumu ve hesap ekleme
        Column {
            id: altBilgi
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.margins: 12
            spacing: 8
            Rectangle {
                visible: !Kisiler.hesapVar
                width: parent.width; height: hk.height + 24; radius: 10
                color: Tema.koyu ? "#22FFFFFF" : "#0D000000"
                Column {
                    id: hk
                    x: 12; y: 12; width: parent.width - 24; spacing: 8
                    Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                           text: "Kişilerinizi iCloud, Google, Nextcloud… ile eşitlemek için bir hesap ekleyin." }
                    Dugme { yazi: "Hesap Ekle"; width: parent.width; onTiklandi: Sistem.calistir(["angora-ayarlar", "hesaplar"]) }
                }
            }
            Text {
                visible: Kisiler.hesapVar
                width: parent.width; elide: Text.ElideRight; leftPadding: 4
                color: Kisiler.hatalar.length ? Tema.kirmizi : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
                text: Kisiler.esitleniyor ? "Eşitleniyor…" : Kisiler.hatalar.length ? "Eşitlenemedi: " + Kisiler.hatalar[0].hesap
                      : p.oncesi(Kisiler.sonEsitleme)
                MouseArea { anchors.fill: parent; enabled: Kisiler.hatalar.length > 0; cursorShape: Qt.PointingHandCursor
                            onClicked: iletisim.bilgi("Eşitlenemedi", Kisiler.hatalar.map(function (h) { return h.hesap + ": " + h.ileti }).join("\n")) }
            }
        }
    }

    // ── Liste + kart ──────────────────────────────────────────
    Item {
        anchors.fill: parent

        Rectangle {
            id: listePanel
            width: 290; height: parent.height
            color: Tema.koyu ? "#202022" : "#FAFAFC"
            Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Tema.cizgi }

            Alan {
                id: aramaAlani
                x: 12; y: 10; width: parent.width - 24
                simge: Tema.i.ara
                placeholderText: "Ara"
                onTextChanged: aramaZaman.restart()
                Keys.onDownPressed: lv.incrementCurrentIndex()
                Keys.onUpPressed: lv.decrementCurrentIndex()
                Keys.onEscapePressed: text = ""
                Timer { id: aramaZaman; interval: 150; onTriggered: p.arama = aramaAlani.text }
            }

            ListView {
                id: lv
                anchors.top: aramaAlani.bottom; anchors.topMargin: 8
                anchors.left: parent.left; anchors.right: parent.right; anchors.rightMargin: 1; anchors.bottom: parent.bottom
                clip: true
                model: p.liste
                boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: C.ScrollBar { policy: lv.contentHeight > lv.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
                currentIndex: { for (var i = 0; i < p.liste.length; i++) if (p.liste[i].kimlik === p.secili) return i; return -1 }
                onCurrentIndexChanged: if (currentIndex >= 0 && p.liste[currentIndex] && p.liste[currentIndex].kimlik !== p.secili) p.sec(p.liste[currentIndex].kimlik)
                section.property: "harf"
                section.delegate: Item {
                    required property string section
                    width: lv.width; height: 26
                    Text { x: 16; anchors.bottom: parent.bottom; anchors.bottomMargin: 3; text: parent.section
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.Bold }
                    Rectangle { x: 16; width: parent.width - 28; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
                }
                delegate: Item {
                    id: sat
                    required property var modelData
                    required property int index
                    width: lv.width; height: 38
                    readonly property bool sec: modelData.kimlik === p.secili
                    Rectangle { anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; anchors.topMargin: 1; anchors.bottomMargin: 1; radius: 7
                                color: sat.sec ? Tema.secim : sfa.containsMouse ? Tema.uzerinde : "transparent" }
                    Avatar { id: av; x: 16; anchors.verticalCenter: parent.verticalCenter; boyut: 26
                             foto: sat.modelData.foto; harfler: sat.modelData.basHarf; sirket: sat.modelData.sirketMi }
                    Text {
                        anchors.left: av.right; anchors.leftMargin: 9; anchors.right: parent.right; anchors.rightMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight; textFormat: Text.StyledText
                        color: sat.sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                        // macOS gibi: soyad kalın
                        text: { var m = sat.modelData
                                function k(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;") }
                                if (!m.sirketMi && m.adi && m.soyad && m.ad.indexOf(m.soyad) >= 0)
                                    return k(m.ad.substring(0, m.ad.lastIndexOf(m.soyad))) + "<b>" + k(m.soyad) + "</b>" + k(m.ad.substring(m.ad.lastIndexOf(m.soyad) + m.soyad.length))
                                return "<b>" + k(m.ad) + "</b>" }
                    }
                    MouseArea { id: sfa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: (e) => {
                            p.sec(sat.modelData.kimlik); lv.forceActiveFocus()
                            if (e.button === Qt.RightButton) {
                                var g = mapToItem(null, e.x, e.y)
                                var k = Kisiler.kisi(sat.modelData.kimlik)
                                menu.goster(g.x, g.y, [
                                    { yazi: "Düzenle", simge: Tema.i.duzenle, devre: k.salt, eylem: function () { p.duzenle = true } },
                                    { yazi: "vCard Olarak Dışa Aktar…", simge: 0xF021D, eylem: function () {
                                        disaDiyalog.kimlikler = [sat.modelData.kimlik]; disaDiyalog.currentFile = "file:///" + Kisiler.disaAktarAdi(sat.modelData.kimlik); disaDiyalog.open() } },
                                    { ayrac: true },
                                    { yazi: "Kişiyi Sil…", simge: Tema.i.cop, devre: k.salt, eylem: function () { p.silSor(k) } }])
                            }
                        } }
                }
                Keys.onDeletePressed: if (p.secili && !p.kisi.salt) p.silSor(p.kisi)
                Keys.onReturnPressed: if (p.secili && !p.kisi.salt) p.duzenle = true

                // Boş liste
                Column {
                    anchors.centerIn: parent; width: parent.width - 48; spacing: 10
                    visible: p.liste.length === 0
                    Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: p.arama ? Tema.i.ara : 0xF000E; boyut: 40; color: Tema.metin3 }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold
                           text: p.arama ? "“" + p.arama + "” için sonuç yok" : "Kişi yok" }
                    Text { visible: !p.arama; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                           color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12
                           text: p.defterBilgi && p.defterBilgi.tur === "telefon" ? "Telefonunuzdaki kişiler Ayarlar → NitroDrop → Telefon'da “Kişileri Al”a bastığınızda burada görünür."
                                 : p.yazilabilir ? "Yeni bir kişi ekleyin ya da bir vCard dosyasını içe aktarın." : "" }
                    Dugme { visible: !p.arama && p.yazilabilir; anchors.horizontalCenter: parent.horizontalCenter; yazi: "Yeni Kişi"; birincil: true; onTiklandi: p.yeniKisi() }
                    Dugme { visible: !p.arama && p.yazilabilir; anchors.horizontalCenter: parent.horizontalCenter; yazi: "vCard İçe Aktar…"; onTiklandi: iceDiyalog.open() }
                }
            }
        }

        Item {
            anchors.left: listePanel.right; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
            Kart {
                anchors.fill: parent
                visible: !p.duzenle && !!p.kisi.kimlik
                kisi: p.kisi
                onDuzenleIstendi: p.duzenle = true
                onDisaAktarIstendi: { disaDiyalog.kimlikler = [p.secili]; disaDiyalog.currentFile = "file:///" + Kisiler.disaAktarAdi(p.secili); disaDiyalog.open() }
            }
            Duzenleyici {
                id: duz
                anchors.fill: parent
                visible: p.duzenle
                aktif: p.duzenle
                kisi: p.secili ? p.kisi : ({})
                defter: p.secili ? (p.kisi.defter || "") : p.yeniDefter
                onBitti: (k) => p.bitti(k)
                onVazgecildi: { p.duzenle = false; p.yenile() }
                onSilIstendi: p.silSor(p.kisi)
            }
            Column {
                anchors.centerIn: parent; spacing: 6
                visible: !p.duzenle && !p.kisi.kimlik && p.liste.length > 0
                Text { text: "Kişi seçilmedi"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 15 }
            }
        }
    }

    function silSor(k) {
        if (!k || !k.kimlik) return
        iletisim.soru("“" + k.ad + "” silinsin mi?",
                      k.defterGrup && k.defterGrup !== "Bu Bilgisayarda" ? "Kişi, eşitlenen bütün aygıtlarınızdan da silinir." : "Bu işlem geri alınamaz.",
                      "Sil", function () { p.duzenle = false; Kisiler.sil(k.kimlik); p.secili = "" }, { tehlike: true })
    }

    AcilirMenu { id: menu; genislik: 250 }
    Iletisim { id: iletisim; parent: C.Overlay.overlay }
    FileDialog {
        id: iceDiyalog
        title: "vCard dosyasını içe aktar"
        nameFilters: ["Kişi kartları (*.vcf *.vcard)", "Tüm dosyalar (*)"]
        onAccepted: p.vcfAc(selectedFile.toString())
    }
    FileDialog {
        id: disaDiyalog
        property var kimlikler: []
        title: "vCard olarak dışa aktar"
        fileMode: FileDialog.SaveFile
        nameFilters: ["Kişi kartları (*.vcf)"]
        onAccepted: if (!Kisiler.disaAktar(kimlikler, selectedFile.toString())) iletisim.bilgi("Dışa aktarılamadı", "Seçili kişiler dosyaya yazılamadı.")
    }
}
