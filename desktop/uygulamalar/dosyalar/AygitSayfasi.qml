import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Dosyalar → Aygıtlar'da bir telefona / fotoğraf makinesine tıklanınca: adı, modeli, pili, ne yapılması gerektiği
// (Güven'e dokunun, Dosya aktarımı'nı seçin…), göz atılacak konumlar, Fotoğrafları İçe Aktar ve telefondan internet.
Item {
    id: s
    property var aygit: ({})
    property bool baglaniyor: false            // bir konum bağlanıyor (gio mount)
    signal gozat(var konum)
    signal iceAktar()
    signal cikar()

    readonly property string durum: aygit.durum || ""
    readonly property bool iphone: aygit.tur === "iphone"
    readonly property bool kamera: aygit.tur === "kamera"
    readonly property bool bagliKonum: (aygit.konumlar || []).some(function (k) { return k.bagli })
    readonly property var net: aygit.internet || null

    function pilKodu(p, sarj) {
        if (sarj) return Tema.i.pilSarj
        if (p >= 95) return 0xF0079
        if (p < 10) return 0xF008E
        return 0xF007A + Math.min(8, Math.floor(p / 10) - 1)
    }

    component Adim: Row {
        property int no
        property string yazi
        spacing: 10
        width: parent ? parent.width : 300
        Rectangle { width: 22; height: 22; radius: 11; color: Tema.secimSoluk
            Text { anchors.centerIn: parent; text: parent.parent.no; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.Bold } }
        Text { width: parent.width - 32; anchors.verticalCenter: parent.verticalCenter; text: parent.yazi; wrapMode: Text.Wrap
               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; textFormat: Text.PlainText }
    }
    component Kart: Rectangle {
        default property alias ic: kartSutun.data
        property alias aralik: kartSutun.spacing
        width: parent ? parent.width : 300
        height: kartSutun.height + 32
        radius: 12
        color: Tema.yuzey
        border.width: 1; border.color: Tema.cizgi
        Column { id: kartSutun; x: 16; y: 16; width: parent.width - 32; spacing: 12 }
    }
    component Bekle: Simge {
        kod: 0xF0772; boyut: 18; color: Tema.metin2
        RotationAnimator on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: visible }
    }

    Flickable {
        anchors.fill: parent
        contentHeight: sutun.height + 60
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { }

        Column {
            id: sutun
            width: Math.min(parent.width - 48, 520)
            x: (parent.width - width) / 2; y: 36
            spacing: 18

            // ── Başlık: simge, ad, model, pil ──
            Column {
                width: parent.width; spacing: 6
                UygSimge { anchors.horizontalCenter: parent.horizontalCenter; boyut: 104; ad: s.aygit.simge || "" }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: s.aygit.ad || ""; elide: Text.ElideRight
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold; textFormat: Text.PlainText }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
                    Text { visible: !!s.aygit.model; text: s.aygit.model || ""; anchors.verticalCenter: parent.verticalCenter
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; textFormat: Text.PlainText }
                    Row { visible: (s.aygit.pil === undefined ? -1 : s.aygit.pil) >= 0; spacing: 3; anchors.verticalCenter: parent.verticalCenter
                        Simge { kod: s.pilKodu(s.aygit.pil || 0, !!s.aygit.sarjda); boyut: 16; rotation: 90
                                color: s.aygit.sarjda ? Tema.yesil : (s.aygit.pil || 0) < 20 ? Tema.kirmizi : Tema.metin2 }
                        Text { text: "%" + (s.aygit.pil || 0) + (s.aygit.sarjda ? " · şarj oluyor" : ""); color: Tema.metin2
                               font.family: Tema.yazi; font.pixelSize: 13 } }
                }
            }

            // ── iPhone: güven bekleniyor / kilitli / reddedildi ──
            Kart {
                visible: s.iphone && (s.durum === "guven-bekliyor" || s.durum === "kilitli" || s.durum === "baglaniyor")
                Row { spacing: 10
                    Bekle { anchors.verticalCenter: parent.verticalCenter }
                    Text { text: s.durum === "baglaniyor" ? (s.aygit.sinif || "iPhone") + " hazırlanıyor…" : "Telefonunuzda onay bekleniyor"
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold } }
                Adim { no: 1; yazi: (s.aygit.sinif || "iPhone") + "'un kilidini açın." }
                Adim { no: 2; yazi: "Ekranda “Bu Bilgisayara Güvenilsin mi?” sorusu çıkınca “Güven”e dokunun." }
                Adim { no: 3; yazi: "İstenirse telefonunuzun parolasını girin. Fotoğraflarınız birkaç saniye içinde burada görünür." }
            }
            Kart {
                visible: s.iphone && s.durum === "reddedildi"
                Text { text: "Telefon bu bilgisayara güvenmedi"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                Adim { no: 1; yazi: "Kabloyu telefondan çıkarıp yeniden takın." }
                Adim { no: 2; yazi: "Soru yeniden çıkınca “Güven”e dokunun." }
                Text { width: parent.width; wrapMode: Text.Wrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                       text: "Soru hiç çıkmıyorsa telefonda Ayarlar → Genel → Aktar veya iPhone'u Sıfırla → Sıfırla → Konumu ve Gizliliği Sıfırla ile güven ayarlarını sıfırlayabilirsiniz." }
            }

            // ── Android: yalnızca şarj ──
            Kart {
                visible: s.durum === "sadece-sarj"
                Text { width: parent.width; wrapMode: Text.Wrap; text: "Telefon yalnızca şarj oluyor"
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                Adim { no: 1; yazi: "Telefonun kilidini açın ve bildirimleri aşağı çekin." }
                Adim { no: 2; yazi: "“Bu cihaz USB ile şarj ediliyor” bildirimine dokunun." }
                Adim { no: 3; yazi: "“Dosya aktarımı”nı seçin. Telefonunuz birkaç saniye içinde burada görünür." }
            }
            Kart {
                visible: !s.iphone && s.durum === "baglaniyor"
                Row { spacing: 10
                    Bekle { anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "Telefon hazırlanıyor…"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold } }
                Text { width: parent.width; wrapMode: Text.Wrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                       text: "Telefonun kilidi açık olsun. Telefonda izin sorulursa “İzin ver”e dokunun." }
            }

            // ── Hazır: içe aktar, konumlar ──
            Kart {
                visible: s.durum === "hazir"
                aralik: 14
                Row {
                    width: parent.width; spacing: 14
                    Rectangle { width: 44; height: 44; radius: 10; color: Tema.secimSoluk; anchors.verticalCenter: parent.verticalCenter
                        Simge { anchors.centerIn: parent; kod: 0xF02EF; boyut: 24; color: Tema.vurgu } }
                    Column { width: parent.width - 58 - iceDugme.width - 14; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Text { text: "Fotoğraflar ve videolar"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                        Text { width: parent.width; wrapMode: Text.Wrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                               text: "Yeni fotoğrafları Resimler klasörüne kopyalayın. Daha önce aktarılanlar atlanır." } }
                    Dugme { id: iceDugme; yazi: "İçe Aktar…"; birincil: true; anchors.verticalCenter: parent.verticalCenter; onTiklandi: s.iceAktar() }
                }
                Rectangle { width: parent.width; height: 1; color: Tema.cizgi; visible: konumTekrar.count > 0 }
                Repeater {
                    id: konumTekrar
                    model: s.aygit.konumlar || []
                    Row {
                        required property var modelData
                        width: parent.width; spacing: 14
                        Rectangle { width: 44; height: 44; radius: 10; color: Tema.yuzey2; anchors.verticalCenter: parent.verticalCenter
                            Simge { anchors.centerIn: parent; kod: modelData.tur === "belge" ? Tema.i.uygulama : 0xF024F; boyut: 24; color: Tema.metin2 } }
                        Column { width: parent.width - 58 - gz.width - 14; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                            Text { width: parent.width; text: modelData.ad; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold; textFormat: Text.PlainText }
                            Text { width: parent.width; wrapMode: Text.Wrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                                   text: modelData.tur === "belge" ? "Dosya paylaşımına izin veren uygulamaların belgeleri"
                                       : s.kamera ? "Fotoğraf makinesindeki tüm dosyalar" : s.iphone ? "Fotoğraf ve video klasörlerine göz atın" : "Telefondaki klasörlere göz atın" } }
                        Dugme { id: gz; yazi: s.baglaniyor ? "Açılıyor…" : "Göz At"; etkin: !s.baglaniyor; anchors.verticalCenter: parent.verticalCenter
                                onTiklandi: s.gozat(modelData) }
                    }
                }
            }

            // ── Telefondan internet ──
            Kart {
                visible: s.durum === "hazir" && !s.kamera
                Row { spacing: 10; width: parent.width
                    Simge { kod: 0xF0003; boyut: 20; color: s.net && s.net.bagli ? Tema.yesil : Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
                    Text { width: parent.width - 30; anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.Wrap
                           text: s.net && s.net.bagli ? "Bu bilgisayar telefonun internetini kullanıyor" : "Telefonun internetini kullanın"
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold } }
                Text { visible: !(s.net && s.net.bagli); width: parent.width; wrapMode: Text.Wrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                       text: s.iphone ? "iPhone'da Ayarlar → Kişisel Erişim Noktası'nı açın ve “Başkalarının Katılmasına İzin Ver”i etkinleştirin. Bilgisayar kendiliğinden bağlanır."
                                      : "Telefonda Ayarlar → Ağ ve internet → Erişim noktası ve tethering bölümünden “USB tethering”i açın. Bilgisayar kendiliğinden bağlanır." }
                Text { visible: !!(s.net && s.net.bagli); width: parent.width; wrapMode: Text.Wrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                       text: "Mobil veri kullanılabilir. Wi‑Fi'a bağlanınca bilgisayar önce Wi‑Fi'ı kullanır." }
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: s.bagliKonum
                Dugme { yazi: "Çıkar"; simge: 0xF01EA; onTiklandi: s.cikar() }
            }
        }
    }
}
