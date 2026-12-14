import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Aygıt özeti (iTunes gibi): kapasite çubuğu, aygıttaki müzik, eşzamanlama seçenekleri, ilerleme.
Kaydirma {
    id: s
    property var ana
    property string kimlik: ""
    readonly property var a: { var l = Muzik.aygitlar; for (var i = 0; i < l.length; i++) if (l[i].kimlik === kimlik) return l[i]; return ({}) }
    property var secim: ({})
    property var plan: ({})
    readonly property bool hazir: a.durum === "hazir"
    readonly property var es: Muzik.esitleme
    readonly property bool buAktif: es.aktif && es.aygit === kimlik
    bosluk: 28
    onKimlikChanged: yukle()
    Component.onCompleted: yukle()
    function yukle() { if (!kimlik) return; secim = Muzik.aygitSecimi(kimlik); planla() }
    function degistir(anahtar, deger) { var x = Object.assign({}, secim); x[anahtar] = deger; secim = x; Muzik.aygitSecimiKaydet(kimlik, x); planZaman.restart() }
    function ac_kapa(liste, deger) {
        var l = (secim[liste] || []).slice(), i = l.indexOf(deger)
        if (i >= 0) l.splice(i, 1); else l.push(deger)
        degistir(liste, l)
    }
    function planla() { if (s.hazir) Muzik.esitlemePlani(kimlik, secim) }
    Timer { id: planZaman; interval: 350; onTriggered: s.planla() }
    Connections { target: Muzik; function onPlanHazir(k, p) { if (k === s.kimlik) s.plan = p } }
    onHazirChanged: planla()

    readonly property real toplam: a.toplam || 0
    readonly property real muzik: a.muzikBoyut || 0
    readonly property real bos: a.bos || 0
    readonly property real diger: Math.max(0, toplam - bos - muzik)

    component Kutu: Item {
        id: kt
        property bool acik: false
        property string yazi: ""
        property string ek: ""
        signal degisti
        width: parent ? parent.width : 200; height: 30
        Rectangle { id: kare; x: 4; anchors.verticalCenter: parent.verticalCenter; width: 16; height: 16; radius: 4
                    color: kt.acik ? s.ana.tint : (Tema.koyu ? "#1C1C1E" : "white"); border.color: kt.acik ? s.ana.tint : (Tema.koyu ? "#5A5A5E" : "#C7C7CC")
                    Simge { anchors.centerIn: parent; visible: kt.acik; kod: 0xF012C; boyut: 13; color: "white" } }
        Text { anchors.left: kare.right; anchors.leftMargin: 9; anchors.right: ekT.left; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
               text: kt.yazi; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
        Text { id: ekT; anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
               text: kt.ek; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: kt.degisti() }
    }
    component SecimKutusu: Column {
        id: sk
        property string baslik
        property alias icerik: ic.data
        spacing: 6
        Text { text: sk.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; leftPadding: 4 }
        Rectangle {
            width: sk.width; height: 230; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi; clip: true
            Flickable {
                id: f
                anchors.fill: parent; anchors.margins: 6
                contentHeight: ic.height; boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: C.ScrollBar { policy: f.contentHeight > f.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
                Column { id: ic; width: f.width - 8 }
            }
        }
    }

    Column {
        width: parent.width; spacing: 24

        // ── Başlık ─────────────────────────────────────────────
        Item {
            width: parent.width; height: 84
            Image { id: lg; width: 76; height: 76; anchors.verticalCenter: parent.verticalCenter; source: s.a.logo || ""
                    sourceSize.width: 152; sourceSize.height: 152; smooth: true }
            Column {
                anchors.left: lg.right; anchors.leftMargin: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                Text { text: s.a.ad || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 26; font.weight: Font.Bold }
                Text { text: [s.a.model || "", s.a.tur === "mtp" ? "MTP" : s.a.tur === "usb" ? "USB depolama" : "NitroDrop",
                              s.toplam ? Tema.boyutYazi(s.toplam) : ""].filter(function (x) { return x && x !== s.a.ad }).join(" · ")
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                Text { visible: s.hazir && s.a.istatistik === true
                       text: (s.a.muzikSayi || 0) + " şarkı aygıtta" + (s.a.yonetilen ? " · " + s.a.yonetilen + " tanesi Müzik ile eşzamanlandı" : "")
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            }
            Row {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                Dugme { visible: s.a.tur === "usb" && s.a.durum === "bagli_degil"; yazi: "Bağla"; onTiklandi: Muzik.aygitBagla(s.kimlik) }
                Dugme { visible: s.a.tur !== "angora"; yazi: "Çıkar"; simge: 0xF01EA; etkin: !s.buAktif; onTiklandi: Muzik.aygitCikar(s.kimlik) }
            }
        }

        BilgiKarti {
            visible: !s.hazir && !!s.a.ileti
            width: parent.width
            simge: s.a.durum === "eslesmemis" ? 0xF0339 : 0xF02FD
            renk: s.a.durum === "kilitli" ? Tema.turuncu : Tema.vurgu
            baslik: s.a.durum === "kilitli" ? "Telefon kilitli ya da dosya aktarımı kapalı" : s.a.durum === "eslesmemis" ? "Eşleştirme gerekli" : "Aygıt hazır değil"
            metin: s.a.ileti || ""
        }

        // ── Kapasite ───────────────────────────────────────────
        Column {
            visible: s.toplam > 0
            width: parent.width; spacing: 10
            Rectangle {
                width: parent.width; height: 22; radius: 6; clip: true
                color: Tema.koyu ? "#3A3A3D" : "#E5E5EA"
                Row {
                    height: parent.height
                    Rectangle { height: parent.height; width: parent.parent.width * s.muzik / s.toplam; color: s.ana.tint
                                Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } } }
                    Rectangle { height: parent.height; width: parent.parent.width * s.diger / s.toplam; color: Tema.sari
                                Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } } }
                }
            }
            Row {
                spacing: 22
                Repeater {
                    model: [["Müzik", s.muzik, s.ana.tint], ["Diğer", s.diger, Tema.sari], ["Boş", s.bos, Tema.koyu ? "#5A5A5E" : "#C7C7CC"]]
                    Row { required property var modelData; spacing: 6
                        Rectangle { width: 10; height: 10; radius: 3; color: modelData[2]; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: modelData[0]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.Medium }
                        Text { text: Tema.boyutYazi(modelData[1]); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                }
            }
        }

        // ── Eşzamanlama seçenekleri ────────────────────────────
        Column {
            visible: s.hazir
            width: parent.width; spacing: 16
            Row {
                spacing: 12
                Text { text: "Eşzamanla"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                Sekmeler { secenekler: ["Tüm kitaplık", "Seçili öğeler"]; secili: s.secim.mod === "secili" ? 1 : 0; anchors.verticalCenter: parent.verticalCenter
                           onSecildi: (i) => s.degistir("mod", i === 1 ? "secili" : "hepsi") }
            }
            Row {
                visible: s.secim.mod === "secili"
                width: parent.width; spacing: 14
                SecimKutusu {
                    width: (parent.width - 28) / 3; baslik: "Çalma Listeleri"
                    icerik: Repeater {
                        model: Muzik.listeler
                        Kutu { required property var modelData; yazi: modelData.ad; ek: String(modelData.sayi)
                               acik: (s.secim.listeler || []).indexOf(modelData.id) >= 0; onDegisti: s.ac_kapa("listeler", modelData.id) }
                    }
                }
                SecimKutusu {
                    width: (parent.width - 28) / 3; baslik: "Sanatçılar"
                    icerik: Repeater {
                        model: Muzik.sanatciModeli
                        Kutu { required property var veri; yazi: veri.ad; ek: String(veri.sarkiSayi)
                               acik: (s.secim.sanatcilar || []).indexOf(veri.ad) >= 0; onDegisti: s.ac_kapa("sanatcilar", veri.ad) }
                    }
                }
                SecimKutusu {
                    width: (parent.width - 28) / 3; baslik: "Albümler"
                    icerik: Repeater {
                        model: Muzik.albumModeli
                        Kutu { required property var veri; yazi: veri.ad; ek: veri.sanatci
                               acik: (s.secim.albumler || []).indexOf(veri.anahtar) >= 0; onDegisti: s.ac_kapa("albumler", veri.anahtar) }
                    }
                }
            }
            Grup {
                Satir { baslik: "Kitaplıkta olmayan şarkıları aygıttan sil"; aciklama: "Yalnızca Müzik'in daha önce kopyaladığı dosyalar silinir; sizin koyduklarınıza dokunulmaz."
                        Anahtar { acik: !!s.secim.sil; onDegisti: (v) => s.degistir("sil", v) } }
                Satir { visible: s.a.tur !== "angora"; baslik: "Çalma listelerini aygıta yaz"; aciklama: "Music/Playlists klasörüne M3U olarak; çoğu müzik uygulaması okur."
                        Anahtar { acik: s.secim.listeleriYaz !== false; onDegisti: (v) => s.degistir("listeleriYaz", v) } }
                Satir { visible: s.a.tur !== "angora"; baslik: "Yer kazanmak için dönüştür"; aciklama: "Kayıpsız ve yüksek bit hızlı şarkılar aygıta kopyalanırken küçültülür."; cizgi: false
                        Secici { width: 170; secenekler: [{ ad: "Dönüştürme", deger: "" }, { ad: "AAC 256 kbit/sn", deger: "aac256" },
                                                          { ad: "AAC 128 kbit/sn", deger: "aac128" }, { ad: "MP3 256 kbit/sn", deger: "mp3" }]
                                 currentIndex: Math.max(0, ["", "aac256", "aac128", "mp3"].indexOf(s.secim.donusum || ""))
                                 onActivated: (i) => s.degistir("donusum", ["", "aac256", "aac128", "mp3"][i]) } }
            }

            // Özet + düğme / ilerleme
            Rectangle {
                width: parent.width; height: 64; radius: 12; color: Tema.yuzey; border.color: Tema.cizgi
                Column {
                    visible: !s.buAktif
                    x: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                    width: parent.width - 200
                    Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                           text: s.plan.angora ? (s.plan.toplam || 0) + " şarkı eşzamanlanacak"
                                 : s.plan.ekleSayi === undefined ? "Hesaplanıyor…"
                                 : s.plan.ekleSayi === 0 && s.plan.silSayi === 0 ? "Aygıt güncel"
                                 : [s.plan.ekleSayi ? s.plan.ekleSayi + " şarkı eklenecek (" + Tema.boyutYazi(s.plan.gereken) + ")" : "",
                                    s.plan.silSayi ? s.plan.silSayi + " şarkı silinecek" : ""].filter(function (x) { return x }).join(" · ") }
                    Text { width: parent.width; elide: Text.ElideRight; font.family: Tema.yazi; font.pixelSize: 12
                           color: s.plan.sigar === false ? Tema.kirmizi : Tema.metin2
                           text: s.plan.angora ? "Çalma sayıları ve listeler iki yönlü birleştirilir."
                                 : s.plan.sigar === false ? "Yeterli boş alan yok: " + Tema.boyutYazi(s.plan.gereken - s.plan.kazanilan) + " gerekli, " + Tema.boyutYazi(s.bos) + " boş."
                                 : (s.plan.toplam || 0) + " şarkı seçili · eşzamanlamadan sonra " + Tema.boyutYazi(Math.max(0, s.bos - (s.plan.gereken || 0) + (s.plan.kazanilan || 0))) + " boş kalacak" }
                }
                Column {
                    visible: s.buAktif
                    x: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 7
                    width: parent.width - 150
                    Text { width: parent.width; elide: Text.ElideRight; text: s.es.metin || "Hazırlanıyor…"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12 }
                    Rectangle {
                        width: parent.width; height: 6; radius: 3; color: Tema.koyu ? "#3A3A3D" : "#E5E5EA"
                        Rectangle { height: parent.height; radius: 3; color: s.ana.tint; width: parent.width * (s.es.toplam ? s.es.yapilan / s.es.toplam : 0)
                                    Behavior on width { NumberAnimation { duration: 250 } } }
                    }
                }
                AnaDugme {
                    anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                    ana: s.ana; birincil: !s.buAktif
                    yazi: s.buAktif ? "Durdur" : "Eşzamanla"; simge: s.buAktif ? 0xF04DB : 0xF04E6
                    etkin: s.buAktif || (!Muzik.esitleme.aktif && s.plan.sigar !== false)
                    onTiklandi: s.buAktif ? Muzik.esitlemeIptal() : Muzik.esitle(s.kimlik, s.secim)
                }
            }
        }
    }
}
