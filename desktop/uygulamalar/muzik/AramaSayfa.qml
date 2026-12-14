import QtQuick
import Angora

// Arama sonuçları: sanatçılar, albümler, şarkılar.
Kaydirma {
    id: s
    property var ana
    property string sorgu: ""
    readonly property var v: (Muzik.ozet, Muzik.ara(sorgu))
    readonly property int kolon: Math.max(2, Math.floor((width - 56 + 22) / (160 + 22)))
    bosluk: 28
    Column {
        width: parent.width; spacing: 26
        Text { width: parent.width; elide: Text.ElideRight; text: "“" + s.sorgu + "” için sonuçlar"; color: Tema.metin
               font.family: Tema.yazi; font.pixelSize: 26; font.weight: Font.Bold }
        Column {
            visible: s.v.sayi === 0
            width: parent.width; spacing: 6; topPadding: 60
            Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF0349; boyut: 44; color: Tema.metin3 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Sonuç yok"; color: Tema.metin; font.family: Tema.yazi
                   font.pixelSize: 17; font.weight: Font.DemiBold }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Kitaplığınızda bu sözcüklerle eşleşen şarkı, albüm ya da sanatçı bulunamadı."
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
        }
        Column {
            visible: s.v.sarkilar.length > 0
            width: parent.width; spacing: 6
            Text { text: "Şarkılar"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
            Grid {
                width: parent.width; columns: width > 640 ? 2 : 1; columnSpacing: 24
                Repeater {
                    model: s.v.sarkilar.slice(0, 12)
                    SarkiSatiri { required property var modelData; required property int index
                                  width: (parent.width - (parent.columns - 1) * 24) / parent.columns
                                  ana: s.ana; sarki: modelData; altyazi: modelData.sanatci + " · " + modelData.album
                                  onCal: Muzik.cal(s.v.sarkilar.map(function (x) { return x.id }), index) }
                }
            }
        }
        Column {
            visible: s.v.sanatcilar.length > 0
            width: parent.width; spacing: 12
            Text { text: "Sanatçılar"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
            Grid {
                width: parent.width; columns: s.kolon + 1; columnSpacing: 22; rowSpacing: 16
                Repeater {
                    model: s.v.sanatcilar
                    AlbumKarti { required property var modelData
                                 width: (parent.width - s.kolon * 22) / (s.kolon + 1)
                                 ana: s.ana; yuvarlak: true; kaynak: modelData.kapak; baslik: modelData.ad; simge: 0xF0803
                                 onAcildi: s.ana.sanatciAc(modelData.ad) }
                }
            }
        }
        Column {
            visible: s.v.albumler.length > 0
            width: parent.width; spacing: 12
            Text { text: "Albümler"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
            Grid {
                width: parent.width; columns: s.kolon; columnSpacing: 22; rowSpacing: 18
                Repeater {
                    model: s.v.albumler
                    AlbumKarti { required property var modelData
                                 width: (parent.width - (s.kolon - 1) * 22) / s.kolon
                                 ana: s.ana; kaynak: modelData.kapakB; baslik: modelData.ad; altyazi: modelData.sanatci
                                 onAcildi: s.ana.albumAc(modelData.anahtar)
                                 onCalindi: Muzik.cal(Muzik.albumSarkilari(modelData.anahtar).map(function (x) { return x.id }), 0)
                                 onMenu: (x, y) => s.ana.albumMenusu(modelData.anahtar, x, y) }
                }
            }
        }
    }
}
