import QtQuick
import Angora

// "Bu Bilgisayar Hakkında": macOS gibi solda etiket, sağda marka + model + özellik.
// Liste angora-donanim rapor'dan gelir (Ayar.donanimOku); okunamayan satır hiç gelmez.
Kaydirma {
    id: k
    readonly property var d: Sistem.durum
    property var donanim: []
    property bool hazir: false
    property bool saygi: false
    property bool markNotu: false
    // Rapor gelene kadar anında bilinenler (boş sayfa görünmesin)
    readonly property var satirlar: {
        var l = [{ etiket: "Ad", deger: d.makine || "" }]
        var kaynak = hazir ? donanim : [{ etiket: "İşlemci", deger: d.islemci || "" },
                                        { etiket: "Bellek", deger: d.bellek ? d.bellek + " GB" : "" },
                                        { etiket: "Ekran kartı", deger: d.gpu || "" }]
        for (var i = 0; i < kaynak.length; i++)
            if (kaynak[i].deger) l.push(kaynak[i])
        return l
    }
    Component.onCompleted: Ayar.donanimOku()
    Connections { target: Ayar; function onDonanimHazir(l) { k.donanim = l; k.hazir = true } }
    // USB kipi (yalnız AngoraOS Mobile'da dolu gelir). Kablo takılıp çıkarılırsa sayfa açıkken de güncellenir.
    property var usb: Ayar.usbBilgi ? Ayar.usbBilgi() : ({})
    property bool usbSuruyor: false
    function usbAyarla(kip) { usbSuruyor = true; Ayar.usbModuAyarla(kip) }
    Timer { interval: 2000; repeat: true; running: k.usb.destek === true && k.visible && !k.usbSuruyor
            onTriggered: { k.usb = Ayar.usbBilgi(); if (!iletisim.visible) usbA.acik = k.usb.kayitli === "tani" } }
    Connections {
        target: Ayar
        function onSonuc(t, b, m) {
            if (t !== "usb") return
            k.usbSuruyor = false
            k.usb = Ayar.usbBilgi()
            usbA.acik = k.usb.kayitli === "tani"
            if (!b) iletisim.bilgi("USB ayarı değiştirilemedi", m)
        }
    }
    Column {
        width: parent.width; spacing: 20
        Column {
            anchors.horizontalCenter: parent.horizontalCenter; spacing: 6
            UygSimge {
                id: logo
                anchors.horizontalCenter: parent.horizontalCenter; boyut: 110; ad: Sistem.kaynakYolu("angora-simge.svg")
                // Gizli: logoya art arda 7 tık → omuzlarında durduğumuz insanlara teşekkür
                property int tik: 0
                Timer { id: tikSay; interval: 1500; onTriggered: logo.tik = 0 }
                MouseArea {
                    anchors.fill: parent
                    onClicked: { logo.tik++; tikSay.restart(); if (logo.tik >= 7) { logo.tik = 0; k.saygi = !k.saygi } }
                }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "AngoraOS"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 28; font.weight: Font.Bold }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter; visible: !!d.surum
                // Sürüme tıklayınca: Mark adlarının nereden geldiği
                text: k.markNotu ? "Mark sürümleri bir atölyeye selam · S.I." : "Sürüm " + d.surum
                color: k.markNotu ? Tema.vurgu : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                MouseArea { anchors.fill: parent; onClicked: { k.markNotu = true; markGeri.restart() } }
                Timer { id: markGeri; interval: 3000; onTriggered: k.markNotu = false }
            }
        }
        // Teşekkür kartları (gizli)
        Column {
            width: parent.width; spacing: 10; visible: k.saygi
            opacity: k.saygi ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tema.azHareket ? 0 : 300 } }
            Text { text: "Omuzlarında durduklarımız"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold; leftPadding: 4 }
            Repeater {
                model: [
                    { ad: "Linus Torvalds", alt: "Linux çekirdeği · 1991",
                      metin: "21 yaşında bir öğrenci “sadece bir hobi” diye duyurdu. O hobi bugün bu bilgisayarı çalıştırıyor.",
                      soz: "“Talk is cheap. Show me the code.”", renk: "#F5C211", vga: false },
                    { ad: "Terry A. Davis", alt: "TempleOS · 1969 – 2018",
                      metin: "Çekirdeğini, derleyicisini, kendi dili HolyC’yi ve oyunlarını tek başına yazdı. 640×480, 16 renk, tek bir insan.",
                      soz: "“An idiot admires complexity, a genius admires simplicity.”", renk: "#5555FF", vga: true }
                ]
                Rectangle {
                    required property var modelData
                    width: parent.width; height: kart.implicitHeight + 28; radius: 12
                    color: Tema.yuzey; border.color: Tema.cizgi; border.width: 1
                    Rectangle { width: 4; radius: 2; color: modelData.renk; anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 12 } }
                    Column {
                        id: kart
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14; leftMargin: 28 }
                        spacing: 4
                        Text { text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Text { text: modelData.alt; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
                        Text { width: parent.width; wrapMode: Text.WordWrap; text: modelData.metin; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; topPadding: 4 }
                        Text { width: parent.width; wrapMode: Text.WordWrap; text: modelData.soz; color: Tema.metin; font.family: Tema.mono; font.pixelSize: 12; topPadding: 4 }
                        // TempleOS'un 16 renkli VGA paleti
                        Row {
                            visible: modelData.vga; topPadding: 6; spacing: 0
                            Repeater {
                                model: ["#000000","#0000AA","#00AA00","#00AAAA","#AA0000","#AA00AA","#AA5500","#AAAAAA",
                                        "#555555","#5555FF","#55FF55","#55FFFF","#FF5555","#FF55FF","#FFFF55","#FFFFFF"]
                                Rectangle { required property string modelData; width: 14; height: 8; color: modelData }
                            }
                        }
                    }
                }
            }
            Text { text: "Terminalde de selamları var: torvalds · terry · jarvis"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; leftPadding: 4 }
        }
        Grup {
            Repeater {
                model: k.satirlar
                Satir {
                    id: sat
                    required property var modelData
                    required property int index
                    // Aynı türden ikinci satırda (iki ekran kartı, iki disk) etiket tekrar yazılmaz
                    baslik: index > 0 && k.satirlar[index - 1].etiket === modelData.etiket ? "" : modelData.etiket
                    cizgi: index < k.satirlar.length - 1 && k.satirlar[index + 1].etiket !== modelData.etiket
                    Text { text: sat.modelData.deger; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                           elide: Text.ElideRight; width: Math.min(implicitWidth, sat.width - 170) }
                }
            }
        }
        // ── USB (AngoraOS Mobile): kablo durumu ve tanılama portu. Masaüstünde / desteklemeyen aygıtta görünmez ──
        Grup {
            baslik: "USB"
            visible: k.usb.destek === true
            altyazi: "Tanılama portu acil durum ve geliştirme içindir (Samsung’daki gibi). Açıkken USB kablosuyla bağlanan bilgisayar bu cihaza ağ üzerinden erişebilir; yalnız güvendiğiniz bilgisayarda açın, işiniz bitince kapatın. Cihaz açılmıyorsa Kurtarma ekranından da açılabilir."
            Satir {
                simge: k.usb.kablo ? Tema.i.pilSarj : Tema.i.usb; simgeRenk: k.usb.kablo ? Tema.yesil : "#8E8E93"
                baslik: k.usb.kablo === "adaptor" ? "Şarj adaptörüne bağlı"
                      : k.usb.kablo === "bilgisayar" ? "Bilgisayara bağlı" : "Kablo takılı değil"
                aciklama: k.usb.kablo === "bilgisayar"
                          ? "Bilgisayar portu yavaş şarj eder" + (k.usb.akim > 0 ? " (en çok " + (k.usb.akim / 1000).toLocaleString(Qt.locale("tr_TR"), "f", k.usb.akim % 1000 === 0 ? 0 : 1) + " A)" : "")
                            + "; ekran açıkken pil yine de azalabilir. Hızlı şarj için şarj adaptörü kullanın."
                          : ""
            }
            Satir {
                simge: Tema.i.terminal; simgeRenk: k.usb.kayitli === "tani" ? Tema.turuncu : "#8E8E93"
                baslik: "Tanılama portu"; cizgi: false
                aciklama: k.usb.kayitli === "tani" ? "Açık: bağlı bilgisayar bu cihaza erişebilir." : "Kapalı: kablo takılınca yalnızca şarj olur."
                Anahtar {
                    id: usbA
                    acik: k.usb.kayitli === "tani"
                    etkin: !k.usbSuruyor
                    onDegisti: (x) => {
                        if (!x) { k.usbAyarla("sarj"); return }
                        usbA.acik = false
                        iletisim.soru("Tanılama portu açılsın mı?",
                                      "USB kablosuyla bağlanan bilgisayar bu cihaza ağ üzerinden erişebilir. Yalnız acil durumda ya da geliştirme için, güvendiğiniz bir bilgisayarda açın.",
                                      "Aç", function () { k.usbAyarla("tani") }, { tehlike: true })
                    }
                }
            }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
            Dugme { yazi: "Depolama Ayrıntıları"; onTiklandi: p.git("depolama") }
            Dugme { yazi: "Yazılım Güncelleme"; onTiklandi: p.git("guncelleme") }
        }
        // Yasal: üçüncü taraf içerik atıfları (lisansın istediği biçimde)
        Column {
            width: parent.width; spacing: 6
            Text { text: "Yasal"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold; leftPadding: 4 }
            Grup {
                Satir {
                    id: rainSat
                    baslik: "Memoji karakteri"; cizgi: false
                    Text { text: "Rain Rig © Blender Foundation | cloud.blender.org"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                           elide: Text.ElideRight; width: Math.min(implicitWidth, rainSat.width - 170) }
                }
            }
            Text {
                width: parent.width; wrapMode: Text.WordWrap; leftPadding: 4; rightPadding: 4
                text: "Memoji’nin yüzü, gözleri, kaşları, kirpikleri, dişleri, at kuyruğu saçı, atlet ve fuları ile ten, göz, saç ve kumaş dokuları Blender Studio’nun “Rain” karakterinden uyarlanmıştır. Creative Commons Atıf 4.0 (CC BY 4.0) lisansıyla kullanılır. Lisans metni: /usr/share/doc/angora/LISANS-RAIN.txt"
                color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
            }
            Grup {
                Satir {
                    id: sesSat
                    baslik: "Türkçe ses"; cizgi: false
                    Text { text: "tr_TR-dfki-medium · Piper · DFKI / MaryTTS"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                           elide: Text.ElideRight; width: Math.min(implicitWidth, sesSat.width - 170) }
                }
            }
            Text {
                width: parent.width; wrapMode: Text.WordWrap; leftPadding: 4; rightPadding: 4
                text: "Sesli Anlatım’ın doğal Türkçe sesi, DFKI’nin MaryTTS için yayımladığı “dfki-ot” ses verisiyle eğitilmiş Piper sesidir (rhasspy/piper-voices). Creative Commons Atıf-GayriTicari-AynıLisanslaPaylaş 4.0 (CC BY-NC-SA 4.0) lisansıyla, yalnız ticari olmayan kullanım için dağıtılır. Lisans metni ve kaynak: /usr/share/doc/angora/LISANS-PIPER-SES.txt"
                color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
            }
        }
        Column {
            anchors.horizontalCenter: parent.horizontalCenter; spacing: 3
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Açık kaynak ve ücretsiz · angora.org.tr"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; visible: !!d.kernel
                   text: (d.isletim ? d.isletim + (/debian/i.test(d.temel || "") ? ", Debian tabanlı" : "") + " · " : "") + "Çekirdek " + d.kernel
                   color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10 }
        }
    }
}
