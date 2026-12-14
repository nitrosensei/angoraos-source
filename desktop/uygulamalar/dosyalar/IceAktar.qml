import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Fotoğrafları İçe Aktar (Fotoğraflar uygulaması gibi): telefondaki fotoğraf ve videolar küçük resimlerle,
// daha önce aktarılanlar soluk ve işaretli. "Tümünü İçe Aktar" yalnızca yenileri alır; seçerek de aktarılabilir.
// Hedef: Resimler/<telefon adı>/YYYY-AA. "İçe aktardıktan sonra telefondan sil" varsayılan olarak kapalı.
Rectangle {
    id: ia
    property var tel: null
    property var aygit: ({})
    property var ogeler: []
    property var ozet: ({})
    property var secili: ({})
    property int seciliSayi: 0
    property bool taraniyor: false
    property bool aktariyor: false
    property int biten: 0
    property int toplam: 0
    property string suankiDosya: ""
    property string sonuc: ""           // bitince gösterilen özet
    property string hedef: ""
    property bool sil: false
    property bool yenileriGoster: false
    readonly property bool acik: visible
    signal kapandi()
    signal klasoruGoster(string yol)

    visible: false
    color: Tema.zemin

    readonly property var gorunen: yenileriGoster ? ogeler.filter(function (o) { return !o.aktarildi }) : ogeler

    function ac(a) {
        aygit = a; ogeler = []; ozet = ({}); secili = ({}); seciliSayi = 0; sonuc = ""; sil = false
        aktariyor = false; taraniyor = true; visible = true
        tel.tara(a.kimlik)
        izgara.forceActiveFocus()
    }
    function kapat() { if (aktariyor) return; visible = false; kapandi() }
    function degistir(o) {
        if (aktariyor) return
        var s = Object.assign({}, secili)
        if (s[o.yol]) delete s[o.yol]; else s[o.yol] = true
        secili = s; seciliSayi = Object.keys(s).length
    }
    function aktar(yollar) {
        if (!yollar.length) return
        aktariyor = true; biten = 0; toplam = yollar.length; sonuc = ""; suankiDosya = ""
        tel.iceAktar(aygit.kimlik, yollar, sil)
    }
    function tumu() { aktar(ogeler.filter(function (o) { return !o.aktarildi }).map(function (o) { return o.yol })) }
    function secilenler() { aktar(Object.keys(secili)) }

    Connections {
        target: ia.tel
        function onTaramaBitti(kimlik, l, oz) {
            if (kimlik !== ia.aygit.kimlik) return
            ia.ogeler = l; ia.ozet = oz; ia.taraniyor = false
            ia.yenileriGoster = oz.yeni > 0 && oz.yeni < oz.toplam
        }
        function onIlerleme(kimlik, b, t, ad) { if (kimlik === ia.aygit.kimlik) { ia.biten = b; ia.toplam = t; ia.suankiDosya = ad } }
        function onAktarmaBitti(kimlik, adet, hatali, hedef, ileti) {
            if (kimlik !== ia.aygit.kimlik) return
            ia.aktariyor = false; ia.hedef = hedef
            ia.sonuc = (adet === 1 ? "1 öğe" : adet + " öğe") + " içe aktarıldı" + (ileti ? ". " + ileti : ".")
            ia.secili = ({}); ia.seciliSayi = 0
            ia.taraniyor = true
            ia.tel.tara(ia.aygit.kimlik)
        }
        function onAygitlarDegisti() {          // kablo çekildi
            if (ia.visible && !ia.tel.aygit(ia.aygit.kimlik).kimlik) { ia.aktariyor = false; ia.taraniyor = false
                ia.sonuc = "Telefon ayrıldı. Kabloyu yeniden takıp devam edebilirsiniz." }
        }
    }

    // ── Üst bilgi ──
    Item {
        id: ust
        width: parent.width; height: 64
        Row {
            x: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 12
            UygSimge { boyut: 40; ad: ia.aygit.simge || ""; anchors.verticalCenter: parent.verticalCenter }
            Column { anchors.verticalCenter: parent.verticalCenter; spacing: 2
                Text { text: "“" + (ia.aygit.ad || "") + "” aygıtından içe aktar"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold; textFormat: Text.PlainText }
                Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                       text: ia.taraniyor ? "Fotoğraflar okunuyor…"
                           : ia.ozet.hata ? ia.ozet.hata
                           : ia.ozet.toplam === 0 ? "Telefonda fotoğraf ya da video bulunamadı"
                           : (ia.ozet.yeni > 0 ? ia.ozet.yeni + " yeni öğe · " + Tema.boyutYazi(ia.ozet.yeniBoyut || 0) : "Tüm öğeler daha önce içe aktarıldı")
                             + "  ·  Toplam " + ia.ozet.toplam } }
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 10
            Row { spacing: 8; visible: (ia.ozet.yeni || 0) > 0 && (ia.ozet.yeni || 0) < (ia.ozet.toplam || 0); anchors.verticalCenter: parent.verticalCenter
                Text { text: "Yalnızca yeniler"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                Anahtar { acik: ia.yenileriGoster; onDegisti: (a) => ia.yenileriGoster = a; anchors.verticalCenter: parent.verticalCenter } }
            Dugme { yazi: "Kapat"; etkin: !ia.aktariyor; onTiklandi: ia.kapat() }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Tema.cizgi }
    }

    // ── Küçük resimler ──
    GridView {
        id: izgara
        anchors { top: ust.bottom; left: parent.left; right: parent.right; bottom: alt.top; margins: 12 }
        clip: true
        focus: true
        cellWidth: Math.floor(width / Math.max(1, Math.floor(width / 132))); cellHeight: cellWidth
        model: ia.gorunen
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { }
        Keys.onEscapePressed: ia.kapat()
        delegate: Item {
            id: h
            required property var modelData
            readonly property bool sec: !!ia.secili[modelData.yol]
            width: izgara.cellWidth; height: izgara.cellHeight
            Rectangle {
                id: kutu
                anchors.fill: parent; anchors.margins: 4
                radius: 6; clip: true
                color: Tema.yuzey2
                border.width: h.sec ? 3 : 0; border.color: Tema.vurgu
                Image {
                    id: res
                    anchors.fill: parent; anchors.margins: h.sec ? 3 : 0
                    visible: h.modelData.onizleme && status !== Image.Error
                    source: h.modelData.onizleme ? Dosya.url(h.modelData.yol) : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true; cache: false
                    sourceSize.width: 256; sourceSize.height: 256
                    opacity: h.modelData.aktarildi ? 0.45 : 1
                }
                Column {   // önizlenemeyen (video, HEIC/RAW): tür simgesi ve uzantı
                    anchors.centerIn: parent; spacing: 4
                    visible: !h.modelData.onizleme || res.status === Image.Error
                    opacity: h.modelData.aktarildi ? 0.45 : 1
                    Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: h.modelData.video ? Tema.i.video : Tema.i.resim; boyut: 30; color: Tema.metin3 }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: h.modelData.ad.split(".").pop().toUpperCase()
                           color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
                }
                Simge { visible: !!h.modelData.video; anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 6
                        kod: 0xF040C; boyut: 18; color: "white"; style: Text.Outline; styleColor: "#66000000" }
                Rectangle {   // seçim / aktarıldı işareti
                    anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 6
                    width: 20; height: 20; radius: 10
                    visible: h.sec || h.modelData.aktarildi
                    color: h.sec ? Tema.vurgu : "#99000000"
                    border.width: 1.5; border.color: "white"
                    Simge { anchors.centerIn: parent; kod: Tema.i.tik; boyut: 13; color: "white" }
                }
            }
            MouseArea { anchors.fill: parent; enabled: !ia.aktariyor; onClicked: ia.degistir(h.modelData) }
        }
        // Boş / okunuyor
        Column {
            anchors.centerIn: parent; spacing: 10
            visible: ia.taraniyor || ia.gorunen.length === 0
            Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: ia.taraniyor ? 0xF0772 : 0xF02EF; boyut: 44; color: Tema.metin3
                    RotationAnimator on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: ia.taraniyor }
                    onVisibleChanged: rotation = 0 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 14
                   text: ia.taraniyor ? "Fotoğraflar okunuyor…" : ia.ozet.hata ? "Fotoğraflara ulaşılamadı" : "İçe aktarılacak fotoğraf yok" }
            Dugme { anchors.horizontalCenter: parent.horizontalCenter; visible: !ia.taraniyor && !!ia.ozet.hata; yazi: "Yeniden Dene"
                    onTiklandi: { ia.taraniyor = true; ia.tel.tara(ia.aygit.kimlik) } }
        }
    }

    // ── Alt çubuk: sil seçeneği, ilerleme, düğmeler ──
    Rectangle {
        id: alt
        anchors.bottom: parent.bottom; width: parent.width; height: 58
        color: Tema.yuzey
        Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
        Row {
            x: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 10
            visible: !ia.aktariyor && !ia.sonuc
            Rectangle {
                id: onay
                width: 18; height: 18; radius: 4; anchors.verticalCenter: parent.verticalCenter
                color: ia.sil ? Tema.vurgu : "transparent"
                border.width: ia.sil ? 0 : 1.5; border.color: Tema.metin3
                Simge { anchors.centerIn: parent; visible: ia.sil; kod: Tema.i.tik; boyut: 13; color: "white" }
            }
            Text { text: "İçe aktardıktan sonra telefondan sil"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea { x: 12; width: 290; height: parent.height; visible: !ia.aktariyor && !ia.sonuc; cursorShape: Qt.PointingHandCursor; onClicked: ia.sil = !ia.sil }

        // İlerleme
        Column {
            x: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 6
            visible: ia.aktariyor
            width: parent.width - 200
            Text { width: parent.width; elide: Text.ElideMiddle; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; textFormat: Text.PlainText
                   text: "İçe aktarılıyor: " + Math.min(ia.biten + 1, ia.toplam) + " / " + ia.toplam + (ia.suankiDosya ? "  ·  " + ia.suankiDosya : "") }
            Rectangle { width: parent.width; height: 6; radius: 3; color: Tema.yuzey2
                Rectangle { height: parent.height; radius: 3; color: Tema.vurgu; width: parent.width * (ia.toplam ? ia.biten / ia.toplam : 0)
                            Behavior on width { NumberAnimation { duration: 200 } } } }
        }
        // Sonuç
        Row {
            x: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 8
            visible: !ia.aktariyor && !!ia.sonuc
            Simge { kod: 0xF05E0; boyut: 20; color: Tema.yesil; anchors.verticalCenter: parent.verticalCenter }
            Text { width: ia.width - 420; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; text: ia.sonuc
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
        }

        Row {
            anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 10
            Dugme { visible: ia.aktariyor; yazi: "Durdur"; onTiklandi: ia.tel.iptal(ia.aygit.kimlik) }
            Dugme { visible: !ia.aktariyor && !!ia.hedef && !!ia.sonuc; yazi: "Klasörü Göster"; onTiklandi: { var y = ia.hedef; ia.kapat(); ia.klasoruGoster(y) } }
            Dugme { visible: !ia.aktariyor && ia.seciliSayi > 0; yazi: "Seçilenleri İçe Aktar (" + ia.seciliSayi + ")"; onTiklandi: ia.secilenler() }
            Dugme { visible: !ia.aktariyor; birincil: true; etkin: !ia.taraniyor && (ia.ozet.yeni || 0) > 0
                    yazi: (ia.ozet.yeni || 0) > 0 ? "Tümünü İçe Aktar (" + ia.ozet.yeni + ")" : "Tümünü İçe Aktar"; onTiklandi: ia.tumu() }
        }
    }
    MouseArea { anchors.fill: parent; z: -1; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }
}
