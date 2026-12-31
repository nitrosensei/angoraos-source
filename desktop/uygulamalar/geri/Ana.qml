import QtQuick
import Angora

// Yeniden yüklemeden sonra: önceki sistemde olup yenisinde olmayan uygulamalar (bin/angora-uygulama-geri bildir açar)
Pencere {
    id: p
    readonly property bool tr: Qt.locale().name.indexOf("tr") === 0 || Qt.locale().name.indexOf("az") === 0
    function t(a, b) { return tr ? a : b }
    property var secili: ({})
    property string asama: "sec"          // sec | kur | son
    property int yuzde: 0
    property string sonuc: ""
    readonly property int secilen: Object.keys(secili).filter(function (k) { return secili[k] }).length
    function sec(paket, acik) { var s = Object.assign({}, secili); s[paket] = acik; secili = s }

    title: t("Uygulamaları Geri Yükle", "Restore Apps")
    baslikGoster: false
    ustYukseklik: 40
    kapatKisayolu: asama !== "kur"
    kayitAdi: ""
    width: 540
    // Boy içeriğe göre; aşama değişince pencere yöneticisi eski boyu tutmasın diye ayrıca yazılır
    readonly property int boy: Math.ceil(icerik.height) + ustYukseklik + 48
    height: boy
    onBoyChanged: height = boy
    minimumWidth: 540; maximumWidth: 540
    minimumHeight: boy; maximumHeight: boy

    Component.onCompleted: {
        var s = {}
        for (var i = 0; i < Geri.liste.length; i++) s[Geri.liste[i].paket] = true
        secili = s
    }
    Connections {
        target: Geri
        function onIlerleme(y, tur) { p.yuzde = Math.max(p.yuzde, y) }
        function onBitti(olmayan, hata) {
            if (hata === "yetki") { p.asama = "sec"; return }      // parola girilmedi: seçim ekranına dön
            p.sonuc = hata ? p.t("Uygulamalar geri yüklenemedi. İnternet bağlantınızı denetleyip yeniden deneyin.",
                                 "The apps couldn't be restored. Check your internet connection and try again.")
                : olmayan.length ? p.t("Şunlar geri yüklenemedi: ", "These couldn't be restored: ") + olmayan.join(", ")
                    + p.t(". Bunları yeniden indirip kurmanız gerekiyor.", ". You'll need to download and install them again.")
                : p.t("Seçtiğiniz uygulamalar geri yüklendi.", "The apps you selected have been restored.")
            p.asama = "son"
        }
    }

    Column {
        id: icerik
        x: 28; y: 22; width: parent.width - 56
        spacing: 18
        Row {
            width: parent.width
            spacing: 18
            Image {
                width: 56; height: 56; sourceSize.width: 112; sourceSize.height: 112
                source: Sistem.kaynak("angora-simge.svg")
            }
            Column {
                width: parent.width - 74
                spacing: 8
                Text {
                    width: parent.width; wrapMode: Text.WordWrap
                    text: p.t("Önceki uygulamalarınızı geri yükleyin", "Restore your previous apps")
                    color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.DemiBold
                }
                Text {
                    width: parent.width; wrapMode: Text.WordWrap; lineHeight: 1.15
                    text: p.asama === "son" ? p.sonuc
                        : p.asama === "kur" ? p.t("Uygulamalar geri yükleniyor. Bu birkaç dakika sürebilir.", "Restoring apps. This may take a few minutes.")
                        : p.t("AngoraOS yeniden yüklendi. Aşağıdaki uygulamalar önceki sisteminizde vardı, bu sistemde yok.",
                              "AngoraOS was reinstalled. The apps below were on your previous system but aren't on this one.")
                    color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12.5)
                }
            }
        }
        Rectangle {
            visible: p.asama === "sec"
            width: parent.width; height: Math.min(Geri.liste.length, 5) * 48
            radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
            clip: true
            ListView {
                id: liste
                anchors.fill: parent
                model: Geri.liste
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                delegate: Item {
                    required property var modelData
                    required property int index
                    width: liste.width; height: 48
                    Rectangle { visible: index > 0; x: 14; width: parent.width - 28; height: 1; color: Tema.cizgi }
                    Text {
                        x: 14; width: parent.width - 80; anchors.verticalCenter: parent.verticalCenter
                        text: modelData.ad; elide: Text.ElideRight
                        color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
                    }
                    Anahtar {
                        anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                        ad: modelData.ad
                        acik: p.secili[modelData.paket] === true
                        onDegisti: (a) => p.sec(modelData.paket, a)
                    }
                }
            }
        }
        Rectangle {
            visible: p.asama === "kur"
            width: parent.width; height: 6; radius: 3; color: Tema.cizgi
            Rectangle { width: Math.max(6, parent.width * p.yuzde / 100); height: 6; radius: 3; color: Tema.vurgu
                        Behavior on width { NumberAnimation { duration: 250 } } }
        }
        Row {
            anchors.right: parent.right
            spacing: 10
            visible: p.asama !== "kur"
            Dugme { visible: p.asama === "sec"; yazi: p.t("Şimdi Değil", "Not Now"); onTiklandi: Uyg.cik() }
            Dugme {
                birincil: true; focus: true
                etkin: p.asama === "son" || p.secilen > 0
                yazi: p.asama === "son" ? p.t("Tamam", "OK") : p.t("Geri Yükle", "Restore")
                onTiklandi: {
                    if (p.asama === "son") { Uyg.cik(); return }
                    p.yuzde = 0; p.asama = "kur"
                    Geri.kur(Object.keys(p.secili).filter(function (k) { return p.secili[k] }))
                }
            }
        }
    }
    Shortcut { sequence: "Escape"; enabled: p.asama !== "kur"; onActivated: Uyg.cik() }
    onClosing: (c) => { if (p.asama === "kur") c.accepted = false; else Uyg.cik() }
}
