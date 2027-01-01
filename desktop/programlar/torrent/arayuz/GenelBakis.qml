import QtQuick
import Angora
import "bicim.js" as B
// Bütün oturum: hız grafiği ve ağ durumu
Kaydirma {
    id: g
    readonly property var o: T.ozet
    Column {
        width: parent.width; spacing: 16
        Row {
            spacing: 28
            component Hiz: Column { property string ad; property real deger; property color renk
                Yz { boy: 12; color: Tema.metin2; text: parent.ad } Yz { boy: 24; font.weight: Font.Bold; color: parent.renk; text: B.hiz0(parent.deger); font.features: ({ "tnum": 1 }) } }
            Hiz { ad: "İndirme"; deger: g.o.ind || 0; renk: B.IND } Hiz { ad: "Yükleme"; deger: g.o.yuk || 0; renk: B.yuk(Tema) }
        }
        Rectangle {
            width: parent.width; height: 270; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
            Sekmeler { id: gs; x: 12; y: 10; secenekler: ["2 dk", "10 dk", "1 sa"]; secili: 1; ad: "Süre" }
            Grafik { anchors.fill: parent; anchors.margins: 12; anchors.topMargin: 48; saniye: [120, 600, 3600][gs.secili] }
        }
        Row {
            width: parent.width; spacing: 16
            Grup { width: (parent.width - 16) / 2; baslik: "Ağ"
                component S: Satir { id: ss; property string deger; height: 38; Yz { text: ss.deger; color: Tema.metin2 } }
                S { baslik: "Dışarıdan bağlantı"; deger: g.o.gelen ? "Geliyor" : "Henüz gelmedi" }
                S { baslik: "Dinlenen port"; deger: g.o.port || "—" }
                S { baslik: "Modem"; deger: !T.ayar.portEsle ? "Kapalı" : g.o.portDurum || "Yanıt bekleniyor" }
                S { baslik: "Dış adres"; deger: g.o.disIp || "—" }
                S { baslik: "DHT düğümü"; deger: String(g.o.dht || 0) }
                S { baslik: "Açık bağlantı"; deger: String(g.o.baglanti || 0); cizgi: false } }
            Grup { width: (parent.width - 16) / 2; baslik: "Bu oturum"
                component S2: Satir { id: s2; property string deger; height: 38; Yz { text: s2.deger; color: Tema.metin2 } }
                S2 { baslik: "İndirilen"; deger: B.boyut(g.o.topInd || 0) }
                S2 { baslik: "Verilen"; deger: B.boyut(g.o.topYuk || 0) }
                S2 { baslik: "Protokol yükü"; deger: B.boyut((g.o.ekInd || 0) + (g.o.ekYuk || 0)) }
                S2 { baslik: "Boşa giden"; deger: B.boyut(g.o.bosa || 0) }
                S2 { baslik: "Diske yazılmayı bekleyen"; deger: B.boyut(g.o.diskBekleyen || 0) }
                S2 { baslik: "Diskte boş"; deger: g.o.bos >= 0 ? B.boyut(g.o.bos) : "—"; cizgi: false } }
        }
    }
}
