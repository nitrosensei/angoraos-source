import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Kuzgun Asistan katmanının içeriği (pencereden bağımsız: AsistanPencere layer-shell, AsistanPencereDuz önizleme).
// Ekranın alt ortasında beliren buzlu cam panel: konuşma, yanıt kartları, dinlerken dalga biçimi, yazı alanı.
// Klavye: yazıp Enter gönderir, Ctrl+Space / mikrofon düğmesi dinler, Tab ile kartlardaki denetimlere gidilir, Esc kapatır.
// Arka uç: Asistan (angora_asistan/hizmet.py: AsistanArka).
Item {
    id: k
    implicitWidth: 620
    implicitHeight: kolon.implicitHeight + 28
    readonly property bool dinliyor: Asistan.durum === "dinliyor"
    readonly property bool mesgul: Asistan.durum === "dusunuyor" || Asistan.durum === "model_yukleniyor" || Asistan.durum === "yaziya_dokuyor"
    readonly property string durumYazi: ({
        dinliyor: "Dinliyorum…", yaziya_dokuyor: "Anlamaya çalışıyorum…", dusunuyor: "Düşünüyorum…",
        model_yukleniyor: "Model yükleniyor (ilk istekte birkaç saniye sürer)…", konusuyor: "Konuşuyorum…", bos: ""
    })[Asistan.durum] || ""

    function odakla() { alan.forceActiveFocus() }
    Connections {
        target: Asistan
        function onYanitGeldi(metin) {
            // Sesli Anlatım açıksa yanıt hemen okunur (Qt 6.8+: Accessible.announce)
            try { yanitDuyuru.Accessible.announce(metin) } catch (e) { }
            liste.positionViewAtEnd()
        }
        function onGosterildi() { k.odakla() }
    }
    Item { id: yanitDuyuru; Accessible.role: Accessible.StaticText; Accessible.name: "Kuzgun yanıtı" }

    Keys.onEscapePressed: Asistan.kapat()
    Shortcut { sequences: ["Esc"]; onActivated: Asistan.kapat() }
    Shortcut { sequences: ["Ctrl+Space"]; onActivated: k.dinliyor ? Asistan.dinlemeyiBitir() : Asistan.dinle() }
    Shortcut { sequences: ["Ctrl+N"]; onActivated: Asistan.yeniKonusma() }

    Cam {
        id: zemin
        anchors.fill: parent
        radius: 22
        Accessible.role: Accessible.Dialog
        Accessible.name: "Kuzgun Asistan"
    }

    Column {
        id: kolon
        x: 14; y: 14; width: parent.width - 28
        spacing: 10

        // ── İlk açılış: model seçimi (varsayılan hiçbir veri dışarı gitmez) ──
        Column {
            visible: Asistan.ilkKurulum
            width: parent.width; spacing: 10
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi
                   font.pixelSize: Tema.yz(15); font.weight: Font.DemiBold
                   text: "Merhaba, ben Kuzgun. Nasıl çalışayım?" }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                   text: "Basit komutlar (uygulama açma, ayarlar, zamanlayıcı) her seçenekte bu bilgisayarda çalışır. Serbest sohbet ve metin özetleme için bir model gerekir. Daha sonra Ayarlar → Kuzgun Asistan'dan değiştirebilirsin." }
            Repeater {
                model: [
                    { id: "kapali", ad: "Yalnız komutlar", alt: "Model yok. Sorular bu bilgisayardan çıkmaz.", simge: Tema.i.kilit },
                    { id: "yerel", ad: "Bu bilgisayarda küçük model", alt: Asistan.yerelAciklama, simge: Tema.i.indir },
                    { id: "kuzgun", ad: "Kuzgun hesabı", alt: "Ücretsiz. Sorular NitroByte'ın Kuzgun sunucusuna gider; en güçlü seçenek.", simge: 0xF0674 },
                    { id: "ag", ad: "Ağdaki Kuzgun sunucusu", alt: "Sorular yerel ağındaki ya da senin belirlediğin sunucuya gider.", simge: Tema.i.ag }
                ]
                delegate: Rectangle {
                    id: sec
                    required property var modelData
                    width: kolon.width; height: secK.implicitHeight + 18; radius: 12
                    color: secMa.containsMouse || activeFocus ? Tema.uzerinde : (Tema.koyu ? "#14FFFFFF" : "#0A000000")
                    border.color: Tema.cizgi
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.ad
                    Accessible.description: modelData.alt
                    Accessible.onPressAction: Asistan.ilkSecim(modelData.id)
                    Keys.onReturnPressed: Asistan.ilkSecim(modelData.id)
                    Keys.onSpacePressed: Asistan.ilkSecim(modelData.id)
                    OdakHalkasi { }
                    Row {
                        id: secK; x: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 12
                        AyarKaro { boyut: 28; renk: modelData.id === "kapali" ? "#8E8E93" : modelData.id === "yerel" ? "#30D158" : modelData.id === "kuzgun" ? "#1C1C1E" : "#0A84FF"
                                   kod: modelData.simge; anchors.verticalCenter: parent.verticalCenter }
                        Column { width: kolon.width - 70; anchors.verticalCenter: parent.verticalCenter
                            Text { text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.DemiBold }
                            Text { text: modelData.alt; width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) } }
                    }
                    MouseArea { id: secMa; anchors.fill: parent; hoverEnabled: true; onClicked: Asistan.ilkSecim(modelData.id) }
                }
            }
        }

        // ── Konuşma ──
        ListView {
            id: liste
            visible: !Asistan.ilkKurulum && count > 0
            width: parent.width
            // Plan kartında bütün gruplar ve düğmeler birlikte görünsün
            readonly property bool planVar: count > 0 && (Asistan.konusma[count - 1].kartlar || []).some((x) => x.tur === "plan")
            height: Math.min(contentHeight, planVar ? Math.max(300, Math.min(560, Screen.height - 300)) : 380)
            clip: true; spacing: 10
            model: Asistan.konusma
            boundsBehavior: Flickable.StopAtBounds
            onCountChanged: Qt.callLater(positionViewAtEnd)
            Accessible.role: Accessible.List
            Accessible.name: "Konuşma"
            delegate: Column {
                id: ogeK
                required property var modelData
                width: liste.width; spacing: 8
                Text {
                    visible: ogeK.modelData.rol === "kullanici"
                    width: parent.width; horizontalAlignment: Text.AlignRight; wrapMode: Text.WordWrap
                    text: ogeK.modelData.metin; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
                    Accessible.role: Accessible.StaticText; Accessible.name: "Sen: " + text
                }
                TextEdit {
                    visible: ogeK.modelData.rol === "asistan" && ogeK.modelData.metin !== ""
                    width: parent.width; wrapMode: Text.WordWrap; readOnly: true; selectByMouse: true
                    text: ogeK.modelData.metin; color: ogeK.modelData.hata ? Tema.turuncu : Tema.metin
                    font.family: Tema.yazi; font.pixelSize: Tema.yz(17); font.weight: Font.Medium
                    Accessible.role: Accessible.StaticText; Accessible.name: "Kuzgun: " + text
                }
                Repeater {
                    model: ogeK.modelData.kartlar || []
                    delegate: Kart { required property var modelData; kart: modelData; width: liste.width }
                }
            }
        }

        // ── Durum ve dalga biçimi ──
        Item {
            width: parent.width; height: k.durumYazi !== "" || k.dinliyor ? 34 : 0
            visible: height > 0
            Dalga { id: dalga; anchors.centerIn: parent; width: 220; height: 30; seviye: Asistan.seviye; etkin: k.dinliyor; mesgul: k.mesgul }
            Text { anchors.horizontalCenter: parent.horizontalCenter; anchors.top: dalga.bottom; text: k.durumYazi
                   color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); visible: !k.dinliyor
                   Accessible.role: Accessible.StaticText; Accessible.name: text }
        }

        // ── Giriş ──
        Row {
            visible: !Asistan.ilkKurulum
            width: parent.width; spacing: 10
            Rectangle {
                id: kure
                width: 40; height: 40; radius: 20
                color: k.dinliyor ? Tema.kirmizi : Tema.vurgu
                opacity: Asistan.dikteVar ? 1 : 0.4
                Behavior on color { ColorAnimation { duration: Tema.sure(150) } }
                Simge { anchors.centerIn: parent; kod: k.dinliyor ? 0xF04DB : Tema.i.mikrofon; boyut: 20; color: "white" }
                activeFocusOnTab: Asistan.dikteVar
                Accessible.role: Accessible.Button
                Accessible.name: k.dinliyor ? "Dinlemeyi bitir" : "Sesle sor"
                Accessible.description: Asistan.dikteVar ? "Ctrl+Boşluk" : "Dikte bu bilgisayarda kurulu değil"
                Accessible.onPressAction: kure.bas()
                Keys.onSpacePressed: kure.bas()
                Keys.onReturnPressed: kure.bas()
                function bas() { if (!Asistan.dikteVar) return; k.dinliyor ? Asistan.dinlemeyiBitir() : Asistan.dinle() }
                OdakHalkasi { }
                MouseArea { anchors.fill: parent; onClicked: kure.bas() }
            }
            Alan {
                id: alan
                width: parent.width - kure.width - gonderD.width - 20; height: 40
                placeholderText: k.dinliyor ? "Dinliyorum…" : "Kuzgun'a sor ya da bir şey yaptır"
                ad: "Kuzgun'a sor"
                enabled: !k.mesgul
                focus: true
                onAccepted: { if (text.trim() !== "") { Asistan.gonder(text); text = "" } }
                Keys.onEscapePressed: Asistan.kapat()
                Keys.onUpPressed: { var s = Asistan.oncekiSoru(); if (s) text = s }
            }
            SimgeDugmeYuvarlak {
                id: gonderD
                kod: Asistan.sesliYanit ? Tema.i.ses : Tema.i.sesYok
                ad: Asistan.sesliYanit ? "Sesli yanıt açık" : "Sesli yanıt kapalı"
                onTik: Asistan.sesliYanitDegistir(!Asistan.sesliYanit)
            }
        }
        Text {
            visible: !Asistan.ilkKurulum
            width: parent.width; horizontalAlignment: Text.AlignHCenter
            text: Asistan.arkaUcYazi + "  ·  Esc kapatır"
            color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(10)
        }
    }

    // ── Yuvarlak simge düğmesi ──
    component SimgeDugmeYuvarlak: Rectangle {
        id: sd
        property int kod
        property string ad
        signal tik
        width: 40; height: 40; radius: 20
        color: sdMa.pressed ? Tema.cizgi : (sdMa.containsMouse ? Tema.uzerinde : "transparent")
        border.color: Tema.cizgi
        activeFocusOnTab: true
        Accessible.role: Accessible.Button; Accessible.name: sd.ad; Accessible.onPressAction: sd.tik()
        Keys.onSpacePressed: sd.tik(); Keys.onReturnPressed: sd.tik()
        Simge { anchors.centerIn: parent; kod: sd.kod; boyut: 18; color: Tema.metin2 }
        OdakHalkasi { }
        MouseArea { id: sdMa; anchors.fill: parent; hoverEnabled: true; onClicked: sd.tik() }
    }

    // ── Dalga biçimi: dinlerken mikrofon seviyesi, düşünürken yavaş nabız ──
    component Dalga: Item {
        id: d
        property real seviye: 0
        property bool etkin: false
        property bool mesgul: false
        property real faz: 0
        // Mikrofon seviyesi 20 Hz gelir: yumuşatılır (sürekli değişen hedefte Behavior+NumberAnimation hiç ilerlemiyordu)
        property real duz: d.etkin ? d.seviye : 0
        Behavior on duz { SmoothedAnimation { velocity: 3 } }
        Accessible.ignored: true
        NumberAnimation on faz { from: 0; to: Math.PI * 2; duration: 1400; loops: Animation.Infinite; running: (d.etkin || d.mesgul) && !Tema.azHareket }
        Row {
            anchors.centerIn: parent; spacing: 4
            Repeater {
                model: 21
                Rectangle {
                    required property int index
                    readonly property real orta: 1 - Math.abs(index - 10) / 11
                    width: 4; radius: 2
                    height: Math.max(4, d.height * (d.etkin ? Math.min(1, d.duz * (0.5 + 0.5 * Math.abs(Math.sin(d.faz * 2 + index * 0.7)))) * orta + 0.08
                                                         : d.mesgul ? 0.18 + 0.22 * orta * (0.5 + 0.5 * Math.sin(d.faz + index * 0.35)) : 0.1))
                    anchors.verticalCenter: parent.verticalCenter
                    color: d.etkin ? Tema.vurgu : Tema.metin3
                    opacity: 0.55 + 0.45 * orta
                }
            }
        }
    }

    // ── Yanıt kartları ──
    component Kart: Rectangle {
        id: kr
        property var kart: ({})
        readonly property string tur: kart.tur || ""
        height: icK.implicitHeight + 20; radius: 14
        color: Tema.koyu ? "#1AFFFFFF" : "#0D000000"
        border.color: kr.tur === "onay" && kr.kart.tehlike ? Tema.saydam(Tema.kirmizi, 0.6) : Tema.cizgi
        Accessible.role: Accessible.Grouping
        Accessible.name: kr.kart.baslik || kr.kart.soru || ""
        property var simdi: new Date()
        Timer { interval: 1000; repeat: true; running: kr.tur === "zamanlayici" && kr.visible; onTriggered: kr.simdi = new Date() }
        function kalan() {
            var ms = Math.max(0, (kr.kart.bitis || 0) - kr.simdi.getTime()), s = Math.round(ms / 1000)
            var sa = Math.floor(s / 3600), dk = Math.floor(s % 3600 / 60), sn = s % 60
            return (sa ? sa + ":" + (dk < 10 ? "0" : "") : "") + dk + ":" + (sn < 10 ? "0" : "") + sn
        }
        Column {
            id: icK
            x: 12; y: 10; width: parent.width - 24; spacing: 8

            // Anahtar: ayar değiştirildi (yerinde geri alınabilir)
            Row {
                visible: kr.tur === "anahtar"; spacing: 12; width: parent.width
                AyarKaro { boyut: 30; renk: kr.kart.acik ? Tema.vurgu : "#8E8E93"; kod: Tema.i[kr.kart.simge] || Tema.i.ayar; anchors.verticalCenter: parent.verticalCenter }
                Text { text: kr.kart.baslik || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(14); font.weight: Font.DemiBold
                       width: parent.width - 30 - 38 - 24; anchors.verticalCenter: parent.verticalCenter }
                Anahtar { acik: kr.kart.acik === true; ad: kr.kart.baslik || ""; anchors.verticalCenter: parent.verticalCenter
                          onDegisti: (x) => Asistan.ayarDegistir(kr.kart.ayar, x ? "ac" : "kapat") }
            }
            // Kaydırıcı: ses / parlaklık
            Column {
                visible: kr.tur === "kaydirici"; width: parent.width; spacing: 6
                Text { text: (kr.kart.baslik || "") + "  %" + Math.round(kay.deger * 100); color: Tema.metin; font.family: Tema.yazi
                       font.pixelSize: Tema.yz(13); font.weight: Font.DemiBold }
                Kaydirici { id: kay; width: parent.width; kalin: true; deger: (kr.kart.deger || 0) / 100; ad: kr.kart.baslik || ""
                            solSimge: Tema.i[kr.kart.simge] || 0
                            onBirakildi: (v) => Asistan.ayarDegistir(kr.kart.ayar, String(Math.round(v * 100))) }
            }
            // Uygulama açıldı
            Row {
                visible: kr.tur === "uygulama"; spacing: 12
                UygSimge { ad: kr.tur === "uygulama" ? (kr.kart.simge || "application-x-executable") : ""; boyut: 40; anchors.verticalCenter: parent.verticalCenter }
                Text { text: (kr.kart.ad || "") + " açılıyor"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(14)
                       font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
            }
            // Zamanlayıcı / hatırlatıcı
            Row {
                visible: kr.tur === "zamanlayici"; spacing: 12; width: parent.width
                AyarKaro { boyut: 30; renk: kr.kart.hatirlatici ? "#FF9F0A" : "#FF453A"; kod: kr.kart.hatirlatici ? Tema.i.bildirim : Tema.i.saat; anchors.verticalCenter: parent.verticalCenter }
                Column { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 42
                    Text { text: kr.kart.baslik || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); width: parent.width; elide: Text.ElideRight }
                    Text { text: kr.kart.hatirlatici ? new Date(kr.kart.bitis || 0).toLocaleString(Qt.locale("tr_TR"), "d MMMM dddd HH:mm") : kr.kalan()
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(kr.kart.hatirlatici ? 15 : 26); font.weight: Font.DemiBold
                           font.features: { "tnum": 1 } } }
            }
            // Bilgi satırları
            Repeater {
                model: kr.tur === "bilgi" ? (kr.kart.satirlar || []) : []
                delegate: Row {
                    required property var modelData
                    width: icK.width
                    Text { width: parent.width * 0.35; text: modelData.ad; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
                    Text { width: parent.width * 0.65; text: modelData.deger; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi
                           font.pixelSize: Tema.yz(13); font.weight: Font.Medium }
                }
            }
            // Dosyalar
            Repeater {
                model: kr.tur === "dosyalar" ? (kr.kart.liste || []) : []
                delegate: Rectangle {
                    id: dsat
                    required property var modelData
                    width: icK.width; height: 30; radius: 7
                    color: dMa.containsMouse || activeFocus ? Tema.uzerinde : "transparent"
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button; Accessible.name: "Aç: " + modelData.ad
                    Accessible.onPressAction: Asistan.ac(modelData.yol)
                    Keys.onReturnPressed: Asistan.ac(modelData.yol)
                    OdakHalkasi { }
                    Row { x: 6; spacing: 8; anchors.verticalCenter: parent.verticalCenter
                        Simge { kod: dsat.modelData.klasor ? Tema.i.klasor : Tema.i.dosya; boyut: 16; color: Tema.vurgu }
                        Text { text: dsat.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); width: icK.width - 40; elide: Text.ElideMiddle } }
                    MouseArea { id: dMa; anchors.fill: parent; hoverEnabled: true; onClicked: Asistan.ac(dsat.modelData.yol) }
                }
            }
            // Web: arama sonuçları ya da okunan sayfa
            Repeater {
                model: kr.tur === "web" ? (kr.kart.liste || []) : []
                delegate: Rectangle {
                    id: wsat
                    required property var modelData
                    width: icK.width; height: wsK.implicitHeight + 8; radius: 7
                    color: wMa.containsMouse || activeFocus ? Tema.uzerinde : "transparent"
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Link; Accessible.name: modelData.baslik
                    Accessible.onPressAction: Asistan.baglantiAc(modelData.adres)
                    Keys.onReturnPressed: Asistan.baglantiAc(modelData.adres)
                    OdakHalkasi { }
                    Column { id: wsK; x: 6; width: parent.width - 12; anchors.verticalCenter: parent.verticalCenter
                        Text { text: wsat.modelData.baslik; textFormat: Text.PlainText; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); width: parent.width; elide: Text.ElideRight }
                        Text { text: wsat.modelData.adres.split("/")[2] || ""; textFormat: Text.PlainText; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); width: parent.width; elide: Text.ElideRight } }
                    MouseArea { id: wMa; anchors.fill: parent; hoverEnabled: true; onClicked: Asistan.baglantiAc(wsat.modelData.adres) }
                }
            }
            // Metin (özet, çeviri)
            Text { visible: kr.tur === "metin" && !!kr.kart.baslik; text: kr.kart.baslik || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); font.weight: Font.DemiBold }
            TextEdit { visible: kr.tur === "metin" && !!kr.kart.metin; width: parent.width; wrapMode: Text.WordWrap; readOnly: true; selectByMouse: true
                       text: kr.kart.metin || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
            // Toplama planı ve geri alınabilir işlemler
            Loader { active: kr.tur === "plan"; visible: active; width: parent.width; sourceComponent: PlanKarti { kart: kr.kart } }
            Loader { active: ["islem", "geri", "islemler"].indexOf(kr.tur) >= 0; visible: active; width: parent.width
                     sourceComponent: IslemKarti { kart: kr.kart } }
            // Onay: geri alınamaz ya da yetki isteyen iş
            Column {
                visible: kr.tur === "onay"; width: parent.width; spacing: 10
                Row { spacing: 10; width: parent.width
                    Simge { kod: 0xF0026; boyut: 22; color: kr.kart.tehlike ? Tema.kirmizi : Tema.turuncu }
                    Text { width: parent.width - 34; wrapMode: Text.WordWrap; text: kr.kart.soru || ""; color: Tema.metin
                           font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.Medium } }
                Row { anchors.right: parent.right; spacing: 8
                    visible: !kr.kart.yanitlandi
                    Dugme { yazi: "Vazgeç"; onTiklandi: Asistan.reddet(kr.kart.jeton) }
                    Dugme { yazi: "Onayla"; birincil: !kr.kart.tehlike; tehlike: kr.kart.tehlike === true; onTiklandi: Asistan.onayla(kr.kart.jeton) } }
            }
        }
    }
}
