import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Hatırlatıcılar (Apple Anımsatıcılar gibi): akıllı listeler (Bugün, Planlanmış, Tümü, İşaretli, Tamamlanan) ve
// listeler. Veriler 'Hatirlatici' arka ucundan (angora/hatirlatici_arka.py): bu bilgisayardaki listeler + CalDAV
// (iCloud, Nextcloud, Fastmail…) görev listeleri. Hesaplar Sistem Ayarları → İnternet Hesapları'ndan eklenir.
Pencere {
    id: uyg
    title: "Hatırlatıcılar"
    width: 920; height: 640
    minimumWidth: 420; minimumHeight: 400
    kenarCubuguVar: true
    kenarGenislik: 262
    baslikGoster: false

    property string liste: "bugun"
    property bool tamamlananlar: false
    property string arama: ""
    property string secili: ""
    property var bekleyen: ({})          // tamamlanmak üzere işaretlenenler (kısa gecikmeyle listeden düşer, macOS gibi)
    property double simdi: Date.now()
    Timer { interval: 60000; running: true; repeat: true; onTriggered: uyg.simdi = Date.now() }

    readonly property var akillilar: [
        { kimlik: "bugun", ad: "Bugün", renk: "#0A84FF", simge: 0xF00F6 },
        { kimlik: "planli", ad: "Planlanmış", renk: "#FF453A", simge: 0xF00F0 },
        { kimlik: "tumu", ad: "Tümü", renk: Tema.koyu ? "#8E8E93" : "#3A3A3C", simge: 0xF0687 },
        { kimlik: "isaretli", ad: "İşaretli", renk: "#FF9F0A", simge: 0xF023B },
        { kimlik: "tamamlanan", ad: "Tamamlanan", renk: "#8E8E93", simge: 0xF012C }]
    readonly property var listeHarita: { var m = {}; Hatirlatici.takvimler.forEach(function (t) { m[t.kimlik] = t }); return m }
    readonly property var akilli: { for (var i = 0; i < akillilar.length; i++) if (akillilar[i].kimlik === liste) return akillilar[i]; return null }
    readonly property var gecerli: akilli || listeHarita[liste] || null
    readonly property bool akilliMi: !!akilli
    readonly property var maddeler: { Hatirlatici.surum; return arama ? Hatirlatici.bul(arama) : Hatirlatici.maddeler(liste, tamamlananlar || liste === "tamamlanan") }
    readonly property var yazilabilir: Hatirlatici.takvimler.filter(function (t) { return !t.saltOkunur })
    onGecerliChanged: if (!gecerli) liste = "bugun"

    readonly property var aylarKisa: ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]
    function iki(n) { return (n < 10 ? "0" : "") + n }
    function tarihYazi(m) {
        if (!m.tarih) return ""
        var d = new Date(m.tarih), b = new Date(simdi)
        var gun = new Date(d.getFullYear(), d.getMonth(), d.getDate()), bg = new Date(b.getFullYear(), b.getMonth(), b.getDate())
        var fark = Math.round((gun - bg) / 86400000)
        var g = fark === 0 ? "Bugün" : fark === 1 ? "Yarın" : fark === -1 ? "Dün"
              : d.getDate() + " " + aylarKisa[d.getMonth()] + (d.getFullYear() !== b.getFullYear() ? " " + d.getFullYear() : "")
        return g + (m.saatVar ? " " + iki(d.getHours()) + ":" + iki(d.getMinutes()) : "")
    }
    function tamamla(m) {
        if (m.saltOkunur) return
        if (m.tamam) { Hatirlatici.tamamla(m.kimlik, false); return }
        var b = Object.assign({}, bekleyen); b[m.kimlik] = true; bekleyen = b
        tamamlayici.kuyruk.push(m.kimlik); tamamlayici.restart()
    }
    Timer {
        id: tamamlayici
        property var kuyruk: []
        interval: 900
        onTriggered: { var k = kuyruk; kuyruk = []; k.forEach(function (x) { Hatirlatici.tamamla(x, true) }); uyg.bekleyen = ({}) }
    }
    function ayrintiAc(m) { if (m) { secili = m.kimlik; ayrinti.ac(m) } }
    function yeniOdak() { yeniAlan.forceActiveFocus() }

    Shortcut { sequence: StandardKey.New; onActivated: uyg.yeniOdak() }
    Shortcut { sequence: StandardKey.Find; onActivated: aramaAlani.forceActiveFocus() }
    Shortcut { sequence: "Ctrl+R"; onActivated: Hatirlatici.esitle() }
    Shortcut { sequence: "Ctrl+Shift+H"; onActivated: uyg.tamamlananlar = !uyg.tamamlananlar }
    Shortcut { sequences: [StandardKey.Delete]; enabled: uyg.secili !== "" && !ayrinti.opened && !yeniAlan.activeFocus
               onActivated: { Hatirlatici.sil(uyg.secili); uyg.secili = "" } }

    araclar: [
        Text { visible: !uyg.akilliMi || uyg.liste === "tumu" || uyg.liste === "planli" || uyg.liste === "isaretli"
               anchors.verticalCenter: parent.verticalCenter; rightPadding: 8
               text: uyg.tamamlananlar ? "Tamamlananları Gizle" : "Tamamlananları Göster"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12
               MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: uyg.tamamlananlar = !uyg.tamamlananlar } },
        SimgeDugme { id: esitleDugme; kod: 0xF0450; anchors.verticalCenter: parent.verticalCenter; visible: Hatirlatici.hesapVar; etkin: !Hatirlatici.esitleniyor
                     onTiklandi: Hatirlatici.esitle()
                     RotationAnimation on rotation { running: Hatirlatici.esitleniyor; from: 0; to: 360; duration: 900; loops: Animation.Infinite
                                                     onRunningChanged: if (!running) esitleDugme.rotation = 0 } },
        SimgeDugme { kod: Tema.i.arti; anchors.verticalCenter: parent.verticalCenter; etkin: uyg.liste !== "tamamlanan"; onTiklandi: uyg.yeniOdak() }
    ]

    // ── Kenar çubuğu ──────────────────────────────────────────
    kenarIcerik: [
        Item {
            anchors.fill: parent
            Kaydirma {
                anchors.top: parent.top; anchors.bottom: altCubuk.top
                width: parent.width; bosluk: 12
                Column {
                    width: parent.width; spacing: 14
                    Alan { id: aramaAlani; width: parent.width; simge: Tema.i.ara; placeholderText: "Ara"
                           onTextChanged: uyg.arama = text.trim(); Keys.onEscapePressed: { text = ""; focus = false } }
                    Flow {
                        id: karolar
                        width: parent.width; spacing: 8
                        Repeater {
                            model: uyg.akillilar
                            Rectangle {
                                id: kr
                                required property var modelData
                                required property int index
                                readonly property bool sec: uyg.liste === modelData.kimlik && !uyg.arama
                                width: index === 4 ? karolar.width : (karolar.width - 8) / 2; height: 64; radius: 10
                                color: sec ? modelData.renk : (Tema.koyu ? "#3A3A3D" : "#FFFFFF")
                                border.color: sec ? "transparent" : Tema.cizgi
                                Rectangle { x: 10; y: 10; width: 26; height: 26; radius: 13; color: kr.sec ? "white" : kr.modelData.renk
                                    Simge { anchors.centerIn: parent; kod: kr.modelData.simge; boyut: 15; color: kr.sec ? kr.modelData.renk : "white" } }
                                Text { anchors.right: parent.right; anchors.rightMargin: 12; y: 6; text: Hatirlatici.sayilar[kr.modelData.kimlik] || 0
                                       visible: kr.modelData.kimlik !== "tamamlanan"
                                       color: kr.sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold }
                                Text { x: 12; anchors.bottom: parent.bottom; anchors.bottomMargin: 8; text: kr.modelData.ad
                                       color: kr.sec ? "white" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: { uyg.liste = kr.modelData.kimlik; aramaAlani.text = ""; uyg.secili = "" } }
                            }
                        }
                    }
                    Rectangle {
                        visible: !Hatirlatici.hesapVar
                        width: parent.width; height: hk.height + 24; radius: 10
                        color: Tema.saydam(Tema.vurgu, 0.10); border.color: Tema.saydam(Tema.vurgu, 0.30)
                        Column { id: hk; x: 12; y: 12; width: parent.width - 24; spacing: 8
                            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12
                                   text: "Anımsatıcılarınızı iCloud, Nextcloud ya da Fastmail ile eşitlemek için bir hesap ekleyin." }
                            Dugme { yazi: "Hesap Ekle"; birincil: true; onTiklandi: Hatirlatici.hesapEkle() } }
                    }
                    Repeater {
                        model: { var g = []; Hatirlatici.takvimler.forEach(function (t) { if (g.indexOf(t.hesapAd) < 0) g.push(t.hesapAd) }); return g }
                        Column {
                            id: grup
                            required property var modelData
                            width: parent.width; spacing: 2
                            Text { text: Hatirlatici.takvimler.length && Hatirlatici.hesapVar ? grup.modelData : "Listelerim"
                                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold
                                   leftPadding: 4; bottomPadding: 3; width: parent.width; elide: Text.ElideRight }
                            Repeater {
                                model: Hatirlatici.takvimler.filter(function (t) { return t.hesapAd === grup.modelData })
                                Rectangle {
                                    id: ls
                                    required property var modelData
                                    readonly property bool sec: uyg.liste === modelData.kimlik && !uyg.arama
                                    width: parent.width; height: 34; radius: 7
                                    color: sec ? Tema.secimSoluk : lm.containsMouse ? Tema.uzerinde : "transparent"
                                    Rectangle { id: lc; x: 6; width: 24; height: 24; radius: 12; color: ls.modelData.renk; anchors.verticalCenter: parent.verticalCenter
                                        Simge { anchors.centerIn: parent; kod: 0xF0279; boyut: 14; color: "white" } }
                                    Text { anchors.left: lc.right; anchors.leftMargin: 9; anchors.right: sayi.left; anchors.rightMargin: 6
                                           anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                                           text: ls.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                                    Text { id: sayi; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                                           text: Hatirlatici.sayilar[ls.modelData.kimlik] || 0; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                                    MouseArea { id: lm; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                                onClicked: (m) => { if (m.button === Qt.RightButton) uyg.listeMenusu(ls.modelData, ls.mapToItem(null, m.x, m.y))
                                                                    else { uyg.liste = ls.modelData.kimlik; aramaAlani.text = ""; uyg.secili = "" } } }
                                }
                            }
                        }
                    }
                }
            }
            Item {
                id: altCubuk
                anchors.bottom: parent.bottom; width: parent.width; height: 40
                Text { x: 14; anchors.verticalCenter: parent.verticalCenter; text: "+ Liste Ekle"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                       MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                   onClicked: iletisim.soru("Yeni liste", "Bu bilgisayarda yeni bir anımsatıcı listesi oluşturulur.", "Oluştur",
                                                            function (ad) { var k = Hatirlatici.takvimEkle(ad, ""); if (k) uyg.liste = k }, { alan: true, varsayilan: "Yeni Liste" }) } }
                Text { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 130
                       horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; visible: Hatirlatici.hesapVar
                       color: Hatirlatici.hatalar.length ? Tema.turuncu : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
                       text: Hatirlatici.esitleniyor ? "Eşitleniyor…" : Hatirlatici.hatalar.length ? "Eşitlenemedi" : ""
                       MouseArea { anchors.fill: parent; enabled: Hatirlatici.hatalar.length > 0; onClicked: iletisim.bilgi("Eşitleme sorunları", Hatirlatici.hatalar.join("\n")) } }
            }
        }
    ]

    function listeMenusu(t, n) {
        var l = []
        if (t.yerel) {
            l.push({ yazi: "Yeniden Adlandır…", eylem: function () { iletisim.soru("Listeyi yeniden adlandır", "", "Kaydet", function (ad) { Hatirlatici.takvimAdlandir(t.kimlik, ad) }, { alan: true, varsayilan: t.ad }) } })
            l.push({ yazi: "Renk", alt: Hatirlatici.renkler.map(function (r, i) {
                return { yazi: ["Kırmızı", "Turuncu", "Sarı", "Yeşil", "Mavi", "Mor", "Kahverengi", "Açık mavi", "Pembe"][i] || r, tik: r === t.renk,
                         eylem: function () { Hatirlatici.takvimRenk(t.kimlik, r) } } }) })
        }
        l.push({ yazi: "Tamamlananları Sil", eylem: function () { Hatirlatici.tamamlananlariSil(t.kimlik) } })
        if (t.yerel) {
            l.push({ ayrac: true })
            l.push({ yazi: "Listeyi Sil…", eylem: function () {
                iletisim.soru("“" + t.ad + "” silinsin mi?", "Bu liste ve içindeki bütün anımsatıcılar bu bilgisayardan silinir.", "Sil",
                              function () { Hatirlatici.takvimSil(t.kimlik) }, { tehlike: true }) } })
        }
        menu.goster(n.x, n.y, l)
    }

    // ── Liste ─────────────────────────────────────────────────
    Item {
        anchors.fill: parent
        Item {
            id: baslik
            width: parent.width; height: 64
            Text { x: 26; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 120; elide: Text.ElideRight
                   text: uyg.arama ? "“" + uyg.arama + "” sonuçları" : uyg.gecerli ? uyg.gecerli.ad : ""
                   color: uyg.arama ? Tema.metin : uyg.gecerli ? (uyg.liste === "tumu" ? Tema.metin : uyg.gecerli.renk) : Tema.metin
                   font.family: Tema.yazi; font.pixelSize: 28; font.weight: Font.Bold }
            Text { anchors.right: parent.right; anchors.rightMargin: 26; anchors.verticalCenter: parent.verticalCenter
                   visible: uyg.liste !== "tamamlanan" || !!uyg.arama
                   text: uyg.maddeler.filter(function (m) { return !m.tamam }).length
                   color: uyg.gecerli && !uyg.arama && uyg.liste !== "tumu" ? uyg.gecerli.renk : Tema.metin; font.family: Tema.yazi; font.pixelSize: 28; font.weight: Font.Bold }
        }
        MouseArea { anchors.top: baslik.bottom; anchors.bottom: parent.bottom; width: parent.width
                    enabled: uyg.liste !== "tamamlanan" && !uyg.arama; onClicked: { uyg.secili = ""; uyg.yeniOdak() } }
        ListView {
            id: lv
            anchors.top: baslik.bottom; anchors.bottom: parent.bottom
            width: parent.width; clip: true
            model: uyg.maddeler
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: C.ScrollBar {}
            delegate: Madde { width: lv.width }
            footer: Item {
                width: lv.width; height: 60
                visible: uyg.liste !== "tamamlanan" && !uyg.arama
                Row {
                    x: 26; y: 10; spacing: 12
                    Rectangle { width: 20; height: 20; radius: 10; color: "transparent"; border.width: 1.5; border.color: Tema.metin3; opacity: yeniAlan.activeFocus ? 1 : 0.6
                                anchors.verticalCenter: parent.verticalCenter }
                    C.TextField {
                        id: yeniAlanIc
                        width: lv.width - 90
                        placeholderText: "Yeni Anımsatıcı"; placeholderTextColor: Tema.metin3
                        color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14
                        background: Item {}
                        leftPadding: 0
                        Component.onCompleted: uyg.yeniAlanNesne = yeniAlanIc
                        onAccepted: { if (text.trim()) { Hatirlatici.ekle(uyg.liste, text, {}); text = "" } }
                        Keys.onEscapePressed: { text = ""; focus = false }
                    }
                }
                MouseArea { anchors.fill: parent; z: -1; onClicked: { uyg.secili = ""; uyg.yeniOdak() } }
            }
        }
        Column {
            anchors.centerIn: parent; spacing: 6
            visible: uyg.maddeler.length === 0 && !yeniAlan.activeFocus
            Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 16
                   text: uyg.arama ? "Sonuç yok" : uyg.liste === "tamamlanan" ? "Tamamlanan anımsatıcı yok"
                         : uyg.liste === "bugun" ? "Bugün için anımsatıcı yok" : uyg.liste === "isaretli" ? "İşaretli anımsatıcı yok"
                         : uyg.liste === "planli" ? "Tarihli anımsatıcı yok" : "Anımsatıcı yok" }
        }
    }
    property var yeniAlanNesne: null
    readonly property var yeniAlan: yeniAlanNesne || ({ activeFocus: false, forceActiveFocus: function () {} })

    Ayrinti { id: ayrinti }
    Iletisim { id: iletisim }
    AcilirMenu { id: menu }
}
