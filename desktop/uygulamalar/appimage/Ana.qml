import QtQuick
import Angora

// AppImage: Dosyalar'da çift tıklanan .AppImage için küçük pencere. Ad ve simge dosya çalıştırılmadan okunur
// (angora/appimage.py); "Uygulamalara Ekle" Launchpad'e kaydeder, "Yalnızca Aç" eklemeden çalıştırır.
Pencere {
    id: p
    title: "AppImage"
    width: 460; height: 340
    minimumWidth: 420; minimumHeight: 320
    property bool ekleniyor: false
    readonly property var b: AppImage.bilgi

    Connections {
        target: AppImage
        function onBitti(basari, ileti) {
            p.ekleniyor = false
            if (basari) {
                p.close()
            } else iletisim.bilgi("Eklenemedi", ileti)
        }
    }

    Column {
        anchors.centerIn: parent
        width: parent.width - 56
        spacing: 12

        UygSimge { anchors.horizontalCenter: parent.horizontalCenter; boyut: 84; ad: p.b.simge || "application-x-executable" }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
               text: p.b.ad || "AppImage"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.DemiBold }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
               text: !AppImage.gecerli ? "Bu dosya bir AppImage değil ya da bozuk."
                     : (p.b.aciklama ? p.b.aciklama + "  ·  " : "") + AppImage.boyutYazi
               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
               visible: AppImage.gecerli
               text: AppImage.fuseVar ? "Yalnız güvendiğiniz kaynaklardan indirdiğiniz programları açın."
                                      : "Bu bilgisayarda FUSE 2 kitaplığı (libfuse2t64) yok; AppImage açılmayabilir."
               color: AppImage.fuseVar ? Tema.metin3 : Tema.turuncu; font.family: Tema.yazi; font.pixelSize: 12 }
        Item { width: 1; height: 6 }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10
            Dugme { yazi: "Vazgeç"; onTiklandi: p.close() }
            Dugme { yazi: "Yalnızca Aç"; etkin: AppImage.gecerli && !p.ekleniyor
                    onTiklandi: { if (AppImage.ac()) p.close(); else iletisim.bilgi("Açılamadı", "Dosyaya çalıştırma izni verilemedi.") } }
            Dugme { yazi: p.ekleniyor ? "Ekleniyor…" : "Uygulamalara Ekle"; birincil: true
                    etkin: AppImage.gecerli && !p.ekleniyor && !p.b.okunuyor
                    onTiklandi: { p.ekleniyor = true; AppImage.ekle() } }
        }
    }
    Iletisim { id: iletisim }
}
