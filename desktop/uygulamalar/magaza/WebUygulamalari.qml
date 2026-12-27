import QtQuick
import Angora

// Mağaza → Web Uygulamaları: bir siteyi kendi penceresi, simgesi ve ayrı profiliyle (çerezler, oturumlar yalnız o
// uygulamada) Launchpad'e ekler. Hazır liste tek tıkla; elle adres de girilebilir. Arka uç: Magaza (webuyg.py).
Kaydirma {
    id: wu
    property var iletisim
    property int yenile: 0
    property var bilgi: ({})                 // adres girildikten sonra okunan {adres, ad, simge, hata}
    property bool okunuyor: false
    property bool olusturuluyor: false
    property string ekleniyor: ""            // hazır listeden eklenen kimlik
    readonly property var kayitli: (yenile, Magaza.webUygulamalari())
    readonly property var hazirlar: (yenile, Magaza.webHazirlar())
    bosluk: 28

    function sifirla() { adresAlan.text = ""; adAlan.text = ""; wu.bilgi = ({}); wu.okunuyor = false }
    Connections {
        target: Magaza
        function onWebBilgi(d) {
            wu.okunuyor = false
            wu.bilgi = d
            if (d.adres && !adAlan.text) adAlan.text = d.ad || ""
        }
        function onWebBitti(basari, deger) {
            wu.olusturuluyor = false
            wu.ekleniyor = ""
            if (!basari) { wu.iletisim.bilgi("Web uygulaması oluşturulamadı", deger); return }
            wu.sifirla()
            Magaza.webAc(deger)
        }
        function onYerelDegisti() { wu.yenile++ }
    }

    Column {
        width: parent.width; spacing: 22
        Baslik { text: "Web Uygulamaları"; font.pixelSize: 28 }
        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
               text: "Sık kullandığınız siteleri uygulamaya çevirin: kendi penceresi ve Dock simgesi olur, bildirim gönderebilir. "
                     + "Her web uygulamasının oturumu ve çerezleri ayrıdır; tarayıcınızla ya da birbirleriyle paylaşılmaz." }

        // ── Elle ekle ──
        Rectangle {
            width: parent.width; height: ekleSutun.implicitHeight + 32; radius: 14; color: Tema.yuzey; border.color: Tema.cizgi
            Column {
                id: ekleSutun
                x: 16; y: 16; width: parent.width - 32; spacing: 10
                Text { text: "Site ekle"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                Row {
                    width: parent.width; spacing: 10
                    Alan {
                        id: adresAlan
                        width: parent.width - adAlan.width - devamDugme.width - 20
                        simge: Tema.i.ag; placeholderText: "Adres (ör. eba.gov.tr)"; ad: "Web adresi"
                        onAccepted: devamDugme.tiklandi()
                        onTextChanged: if (wu.bilgi.adres || wu.bilgi.hata) wu.bilgi = ({})
                    }
                    Alan { id: adAlan; width: 200; placeholderText: "Ad (isteğe bağlı)"; ad: "Uygulama adı" }
                    Dugme {
                        id: devamDugme
                        yazi: wu.olusturuluyor ? "Ekleniyor…" : wu.okunuyor ? "Okunuyor…" : wu.bilgi.adres ? "Ekle" : "Devam"
                        birincil: true
                        etkin: adresAlan.text.trim() !== "" && !wu.okunuyor && !wu.olusturuluyor
                        onTiklandi: {
                            if (!wu.bilgi.adres) { wu.okunuyor = true; Magaza.webBilgiAl(adresAlan.text); return }
                            wu.olusturuluyor = true
                            Magaza.webOlustur(adAlan.text || wu.bilgi.ad || "", wu.bilgi.adres, wu.bilgi.simge || "", [], "")
                        }
                    }
                }
                Row {
                    visible: !!wu.bilgi.adres
                    spacing: 12
                    Image { width: 40; height: 40; sourceSize.width: 80; sourceSize.height: 80; fillMode: Image.PreserveAspectFit
                            source: wu.bilgi.simge || ""; asynchronous: true; visible: status === Image.Ready }
                    Column { anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Text { text: adAlan.text || wu.bilgi.ad || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                        Text { text: wu.bilgi.adres || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                }
                Text { visible: !!wu.bilgi.hata; width: parent.width; wrapMode: Text.WordWrap
                       text: (wu.bilgi.hata || "") + (wu.bilgi.adres ? " Yine de eklenebilir; simge sitenin baş harfinden oluşturulur." : "")
                       color: Tema.turuncu; font.family: Tema.yazi; font.pixelSize: 12 }
            }
        }

        // ── Eklenmiş olanlar ──
        Grup {
            visible: wu.kayitli.length > 0
            baslik: "Eklenmiş web uygulamaları"
            Repeater {
                model: wu.kayitli
                Satir {
                    required property var modelData
                    uygSimge: modelData.simge; baslik: modelData.ad; aciklama: modelData.adres
                    Dugme { yazi: "Aç"; onTiklandi: Magaza.webAc(modelData.kimlik) }
                    Dugme { yazi: "Kaldır"; tehlike: true
                            onTiklandi: { var k = modelData.kimlik
                                wu.iletisim.soru("“" + modelData.ad + "” kaldırılsın mı?", "Bu uygulamadaki oturumunuz ve kayıtlı site verileri de silinir.",
                                                 "Kaldır", function () { Magaza.webKaldir(k) }, { tehlike: true }) } }
                }
            }
        }

        // ── Hazır liste ──
        Text { text: "Önerilenler"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
        Grid {
            width: parent.width; columns: width > 900 ? 3 : width > 520 ? 2 : 1; columnSpacing: 18; rowSpacing: 4
            Repeater {
                model: wu.hazirlar
                Rectangle {
                    required property var modelData
                    width: (parent.width - parent.columnSpacing * (parent.columns - 1)) / parent.columns
                    height: 68; radius: 12
                    color: hm.containsMouse ? Tema.uzerinde : "transparent"
                    MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true }
                    Rectangle {
                        id: harf
                        x: 8; anchors.verticalCenter: parent.verticalCenter
                        width: 48; height: 48; radius: 12; color: modelData.simge ? "transparent" : modelData.renk
                        Image { anchors.centerIn: parent; width: 58; height: 58; sourceSize.width: 116; source: modelData.simge || ""; smooth: true; mipmap: true }
                        Text { visible: !modelData.simge; anchors.centerIn: parent; text: modelData.ad.charAt(0); color: "white"; font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold }
                    }
                    Column {
                        anchors.left: harf.right; anchors.leftMargin: 12; anchors.right: hd.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Text { width: parent.width; text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold; elide: Text.ElideRight }
                        Text { width: parent.width; text: modelData.ozet; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; elide: Text.ElideRight }
                    }
                    Rectangle {
                        id: hd
                        anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(74, hdt.implicitWidth + 26); height: 26; radius: 13
                        color: modelData.kurulu ? Tema.yuzey2 : (Tema.koyu ? "#3A3A3C" : "#E9E9EB")
                        Text { id: hdt; anchors.centerIn: parent; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Bold
                               text: wu.ekleniyor === modelData.kimlik ? "…" : modelData.kurulu ? "AÇ" : "EKLE" }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; enabled: wu.ekleniyor === ""
                            onClicked: {
                                if (modelData.kurulu) Magaza.webAc(modelData.kurulu_kimlik)
                                else { wu.ekleniyor = modelData.kimlik; Magaza.webHazirEkle(modelData.kimlik) }
                            } }
                    }
                }
            }
        }
        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
               text: "Not: Netflix, Spotify ve Disney+ gibi kopya korumalı (DRM) video ve müzik siteleri web uygulamasında oynatılamaz; bunlar için tarayıcıyı ya da Mağaza'daki uygulamalarını kullanın." }
    }
}
