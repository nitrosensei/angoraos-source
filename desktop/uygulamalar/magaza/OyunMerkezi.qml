import QtQuick
import Angora

// Mağaza → Oyun ve Windows: oyun bileşenlerinin durumu, Proton sürüm yöneticisi (GE-Proton), Launchpad'e eklenmiş
// Windows programları, ipuçları ve hile koruması hakkında dürüst bilgi. Arka uç: Magaza (oyun.py, proton.py).
Kaydirma {
    id: om
    property var iletisim                     // Ana.qml'deki Iletisim
    property var bilesenler: []
    property bool denetleniyor: true
    property bool paketKuruluyor: false
    property var yayinlar: []
    property string yayinDurum: ""            // "" alınıyor, tamam, yok
    property var protonIlerleme: ({})         // sürüm → {yuzde, metin}
    property int yenile: 0                    // yerel listeleri yeniden okutmak için
    bosluk: 28

    function ac() {
        om.denetleniyor = true
        Magaza.oyunDenetle()
        if (om.yayinDurum !== "tamam") { om.yayinDurum = ""; Magaza.protonYayinlariAl() }
    }
    readonly property var eksikler: bilesenler.filter(function (b) { return b.zorunlu && !b.kurulu })
    readonly property var kurulular: (yenile, Magaza.protonSurumleri())
    readonly property var winProgramlar: (yenile, Magaza.windowsProgramlari())
    function kuruluMu(etiket) { for (var i = 0; i < kurulular.length; i++) if (kurulular[i].ad === etiket) return true; return false }
    function boyutYazi(n) { return n > 0 ? (n / 1048576).toFixed(0) + " MB" : "" }

    Connections {
        target: Magaza
        function onOyunDurumu(l) { om.bilesenler = l; om.denetleniyor = false }
        function onOyunPaketiBitti(basari, ileti) {
            om.paketKuruluyor = false
            if (!basari) om.iletisim.bilgi("Oyun paketi kurulamadı", ileti)
        }
        function onProtonYayinlari(l) { om.yayinlar = l.slice(0, 6); om.yayinDurum = l.length ? "tamam" : "yok" }
        function onProtonIlerleme(s, yuzde, metin) {
            var x = Object.assign({}, om.protonIlerleme)
            if (metin) x[s] = { yuzde: yuzde, metin: metin }; else delete x[s]
            om.protonIlerleme = x
        }
        function onProtonBitti(s, basari, ileti) { if (!basari) om.iletisim.bilgi(s + " kurulamadı", ileti) }
        function onYerelDegisti() { om.yenile++ }
        function onYukluDegisti() { om.yenile++; Magaza.oyunDenetle() }
    }

    Column {
        width: parent.width; spacing: 22

        // ── Başlık kartı ──
        Rectangle {
            width: parent.width; height: 150; radius: 16; clip: true
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#0F172A" } GradientStop { position: 1; color: "#14532D" } }
            Column {
                x: 28; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 200; spacing: 6
                Text { text: "OYUN VE WINDOWS"; color: "#B3FFFFFF"; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 1 }
                Text { text: "Oynamaya hazır"; color: "white"; font.family: Tema.yazi; font.pixelSize: 26; font.weight: Font.Bold }
                Text { width: parent.width; wrapMode: Text.WordWrap; color: "#E0FFFFFF"; font.family: Tema.yazi; font.pixelSize: 13
                       text: "Steam, Epic, GOG ve Windows programları Proton ile çalışır. Bir .exe dosyasına çift tıklamanız yeter." }
            }
            Simge { anchors.right: parent.right; anchors.rightMargin: 40; anchors.verticalCenter: parent.verticalCenter
                    kod: Tema.i.oyun; boyut: 84; color: "#4ADE80" }
        }

        // ── Bileşenler ──
        Item {
            width: parent.width; height: 34
            Baslik { text: "Oyun Paketi"; anchors.verticalCenter: parent.verticalCenter; seviye: 2 }
            Dugme {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                visible: om.eksikler.length > 0
                yazi: om.paketKuruluyor ? "Kuruluyor…" : "Eksikleri Kur (" + om.eksikler.length + ")"
                birincil: true; etkin: !om.paketKuruluyor
                onTiklandi: { om.paketKuruluyor = true; Magaza.oyunPaketiKur() }
            }
        }
        Text { visible: om.denetleniyor && om.bilesenler.length === 0; text: "Denetleniyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
        Grup {
            visible: om.bilesenler.length > 0
            Repeater {
                model: om.bilesenler
                Satir {
                    required property var modelData
                    uygSimge: modelData.simge; baslik: modelData.ad + (modelData.zorunlu ? "" : "  ·  isteğe bağlı"); aciklama: modelData.ozet
                    Text {
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        visible: !modelData.kurulu
                        text: om.paketKuruluyor && modelData.zorunlu ? "Kuruluyor…" : "Kurulu değil"
                        color: Tema.turuncu; font.family: Tema.yazi; font.pixelSize: 12
                    }
                    Simge { visible: modelData.kurulu; kod: Tema.i.tik; boyut: 18; color: Tema.yesil; anchors.verticalCenter: parent ? parent.verticalCenter : undefined }
                    Dugme {
                        visible: modelData.kurulu && (modelData.kimlik === "steam" || modelData.kimlik === "lutris" || modelData.tur === "flatpak")
                        yazi: "Aç"
                        onTiklandi: modelData.tur === "flatpak" ? Magaza.ac(modelData.paket)
                                    : Sistem.baslat(modelData.kimlik === "steam" ? "steam" : "net.lutris.Lutris") || Sistem.calistir([modelData.komut])
                    }
                    Dugme {
                        visible: !modelData.kurulu && modelData.tur === "flatpak"
                        yazi: "Al"
                        onTiklandi: Magaza.yukle(modelData.paket)
                    }
                }
            }
        }
        Row {
            spacing: 10
            Dugme { yazi: "Oyun Hızlandırıcı ve Performans…"; simge: Tema.i.enerji; onTiklandi: Magaza.performansAc() }
        }

        // ── Proton sürümleri ──
        Baslik { text: "Proton Sürümleri"; seviye: 2 }
        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
               text: "GE-Proton, Valve'ın Proton'una ek oyun düzeltmeleri ve video kodekleri içerir. Kurduğunuz sürüm Windows programlarında "
                     + "varsayılan olur; Steam, Heroic ve Lutris'te de seçilebilir. Hiç kurmazsanız ilk Windows programında Valve'ın Proton'u kendiliğinden indirilir." }
        Grup {
            visible: om.kurulular.length > 0
            baslik: "Bu bilgisayarda"
            Repeater {
                model: om.kurulular
                Satir {
                    required property var modelData
                    simge: Tema.i.oyun; simgeRenk: Tema.yesil
                    baslik: modelData.ad; aciklama: modelData.varsayilan ? "Varsayılan" : (modelData.sistem ? "Sistem geneli" : "")
                    Dugme { visible: !modelData.varsayilan; yazi: "Varsayılan Yap"; onTiklandi: Magaza.protonVarsayilan(modelData.ad) }
                    Dugme { visible: !modelData.sistem; yazi: "Kaldır"; tehlike: true
                            onTiklandi: { var ad = modelData.ad; om.iletisim.soru(ad + " kaldırılsın mı?", "Bu sürümü seçmiş Steam oyunları Steam'in kendi Proton'una döner.", "Kaldır", function () { Magaza.protonKaldir(ad) }, { tehlike: true }) } }
                }
            }
        }
        Grup {
            baslik: "İndirilebilir"
            Text { visible: om.yayinDurum === ""; leftPadding: 12; topPadding: 12; bottomPadding: 12; text: "GitHub'dan sürümler alınıyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            Satir { visible: om.yayinDurum === "yok"; baslik: "Sürümler alınamadı"; aciklama: "İnternet bağlantınızı kontrol edin."
                    Dugme { yazi: "Tekrar Dene"; onTiklandi: { om.yayinDurum = ""; Magaza.protonYayinlariAl() } } }
            Repeater {
                model: om.yayinlar
                Satir {
                    id: ys
                    required property var modelData
                    required property int index
                    readonly property var il: om.protonIlerleme[modelData.etiket]
                    simge: Tema.i.indir
                    baslik: modelData.etiket + (index === 0 ? "  ·  en yeni" : "")
                    aciklama: modelData.tarih + (modelData.boyut ? "  ·  " + om.boyutYazi(modelData.boyut) + " indirme" : "")
                    Text { visible: !!ys.il; anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                           text: ys.il ? ys.il.metin + "  %" + ys.il.yuzde : ""
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                    Text { visible: om.kuruluMu(modelData.etiket); text: "Kurulu"; color: Tema.yesil; font.family: Tema.yazi; font.pixelSize: 12
                           anchors.verticalCenter: parent ? parent.verticalCenter : undefined }
                    Dugme { visible: !om.kuruluMu(modelData.etiket) && !om.protonIlerleme[modelData.etiket]; yazi: "İndir"
                            onTiklandi: Magaza.protonKur(modelData) }
                }
            }
        }

        // ── Windows programları ──
        Baslik { text: "Windows Programları"; seviye: 2 }
        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
               text: "Dosyalar'da bir .exe ya da .msi dosyasına çift tıklayın: program Proton ile kendi ayrı ortamında çalışır, kurulum bitince Uygulamalar'a eklenir." }
        Grup {
            visible: om.winProgramlar.length > 0
            Repeater {
                model: om.winProgramlar
                Satir {
                    required property var modelData
                    uygSimge: modelData.simge || "wine"; baslik: modelData.ad; aciklama: "Ortam: " + modelData.onek
                    Dugme { yazi: "Aç"; onTiklandi: Magaza.uygulamaAc(modelData.desktop) }
                    Dugme { yazi: "Kaldır"; tehlike: true
                            onTiklandi: {
                                var d = modelData.desktop, ad = modelData.ad
                                om.iletisim.soru("“" + ad + "” kaldırılsın mı?",
                                    "Programın kurulu dosyaları ve ayarları (\"" + modelData.onek + "\" ortamı) da silinir. Aynı ortamdaki diğer programlar da kalkar.",
                                    "Kaldır", function () { Magaza.windowsKaldir(d, true) }, { tehlike: true })
                            } }
                }
            }
        }
        Text { visible: om.winProgramlar.length === 0; text: "Henüz Uygulamalar'a eklenmiş Windows programı yok."; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 13 }

        // ── İpuçları ──
        Baslik { text: "İpuçları"; seviye: 2 }
        Grid {
            width: parent.width; columns: width > 760 ? 2 : 1; columnSpacing: 14; rowSpacing: 14
            Repeater {
                model: Magaza.oyunIpuclari()
                Rectangle {
                    required property var modelData
                    width: (parent.width - parent.columnSpacing * (parent.columns - 1)) / parent.columns
                    height: ipucuSutun.implicitHeight + 28; radius: 12; color: Tema.yuzey; border.color: Tema.cizgi
                    Column { id: ipucuSutun; x: 14; y: 14; width: parent.width - 28; spacing: 6
                        Text { text: modelData.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                        Text { width: parent.width; wrapMode: Text.WordWrap; text: modelData.metin; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; lineHeight: 1.2 } }
                }
            }
        }

        // ── Hile koruması ──
        Rectangle {
            width: parent.width; height: hileSutun.implicitHeight + 28; radius: 12
            color: Tema.koyu ? "#2A2113" : "#FFF7E6"; border.color: Tema.turuncu
            Row { x: 14; y: 14; spacing: 12; width: parent.width - 28
                Simge { kod: Tema.i.kalkan; boyut: 22; color: Tema.turuncu }
                Column { id: hileSutun; width: parent.width - 40; spacing: 6
                    Text { text: "Çok oyunculu oyunlar ve hile koruması"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { width: parent.width; wrapMode: Text.WordWrap; text: Magaza.hileKorumasi(); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; lineHeight: 1.2 }
                    Text { text: "<a href='https://areweanticheatyet.com'>areweanticheatyet.com</a>  ·  <a href='https://www.protondb.com'>protondb.com</a>"
                           color: Tema.vurgu; linkColor: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12; onLinkActivated: (l) => Sistem.ac(l) } }
            }
        }
    }
}
