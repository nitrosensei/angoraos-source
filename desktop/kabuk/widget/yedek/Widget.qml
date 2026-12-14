import QtQuick
import Angora
import AngoraWidget

// Yedekleme: angora-yedek'in durum dosyalarından gerçek durum. Sürüyorsa ilerleme halkası, bittiyse son yedeğin
// zamanı ve sonucu; hiç iş yoksa "Yedeklemeyi Ayarla".
WidgetKutu {
    id: w
    yenileme: 5000
    readonly property var v: veri("yedek")
    readonly property bool yuklendi: v.isSayisi !== undefined
    readonly property var calisan: v.calisan || null
    readonly property var son: v.son || null
    readonly property bool bos: yuklendi && v.isSayisi === 0 && !son
    readonly property var sonuc: !son ? null
        : son.durum === "basarili" ? { yazi: "Başarılı", renk: "#30D158", simge: 0xF05E0 }
        : son.durum === "uyari" ? { yazi: "Uyarılarla bitti", renk: "#FF9F0A", simge: 0xF0026 }
        : son.durum === "iptal" ? { yazi: "İptal edildi", renk: "#8E8E93", simge: 0xF0028 }
        : { yazi: "Başarısız", renk: "#FF453A", simge: 0xF0028 }
    function uygAc() {
        if (w.onizleme) return
        if (Sistem.uygulama("angora-yedek").ad) w.ac("angora-yedek")
        else { Sistem.calistir(["angora-yedek"]); if (w.yuva && w.yuva.kapat) w.yuva.kapat() }
    }
    function kalan(s) { return s < 0 ? "" : s < 60 ? "1 dk'dan az kaldı" : s < 3600 ? Math.round(s / 60) + " dk kaldı" : Math.floor(s / 3600) + " sa " + Math.round(s % 3600 / 60) + " dk kaldı" }

    Bos { visible: !w.yuklendi; simge: 0xF006F; yazi: w.hataVar("yedek") ? "Yedekleme durumu okunamadı" : "Yükleniyor…" }

    // ── Hiç iş yok ──
    Column {
        visible: w.bos
        anchors.centerIn: parent; width: parent.width
        spacing: w.kucuk ? 8 : 10
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 44; height: 44; radius: 11
                    gradient: Gradient { GradientStop { position: 0; color: "#4CD964" } GradientStop { position: 1; color: "#28A745" } }
                    WSimge { anchors.centerIn: parent; kod: 0xF006F; boyut: 26; color: "white" } }
        WYazi { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "Yedekleme ayarlanmadı"; tur: 2; boyut: 12 }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: ayY.implicitWidth + 24; height: 26; radius: 13; color: w.dolgu2
            WYazi { id: ayY; anchors.centerIn: parent; text: "Yedeklemeyi Ayarla"; boyut: 12; kalinlik: Font.DemiBold; color: "#30D158" }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.uygAc() }
        }
    }

    // ── Durum ──
    Item {
        visible: w.yuklendi && !w.bos
        anchors.fill: parent
        WBaslik { id: bas; simge: 0xF006F; yazi: "Yedekleme"; renk: "#30D158"
                  sag: !w.kucuk && w.v.isSayisi > 0 ? w.v.isSayisi + " iş" : "" }
        // Simge / ilerleme halkası
        Halka {
            id: halka
            y: bas.height + (w.kucuk ? 10 : 14)
            width: w.kucuk ? 52 : 74; height: width; kalinlik: w.kucuk ? 5 : 6
            deger: w.calisan ? w.calisan.oran : (w.son ? 1 : 0)
            renk: w.calisan ? "#30D158" : (w.sonuc ? w.sonuc.renk : "#8E8E93"); iz: w.dolgu2
            Behavior on deger { NumberAnimation { duration: 500 } }
            WYazi { visible: !!w.calisan; anchors.centerIn: parent; text: w.calisan ? "%" + Math.floor(w.calisan.oran * 100) : ""
                    boyut: w.kucuk ? 13 : 16; kalinlik: Font.DemiBold }
            WSimge { visible: !w.calisan; anchors.centerIn: parent; kod: w.sonuc ? w.sonuc.simge : 0xF006F
                     boyut: w.kucuk ? 24 : 32; color: w.sonuc ? w.sonuc.renk : w.metin3 }
        }
        Column {
            x: w.kucuk ? 0 : halka.width + 16
            y: w.kucuk ? halka.y + halka.height + 8 : halka.y + (halka.height - height) / 2
            width: parent.width - x
            spacing: 1
            WYazi { width: parent.width; boyut: w.kucuk ? 14 : 16; kalinlik: Font.DemiBold
                    text: w.calisan ? "Yedekleniyor…" : w.son ? w.onceYazi(w.son.bitis) : "Henüz yedeklenmedi" }
            WYazi { width: parent.width; tur: 2; boyut: 12
                    text: w.calisan ? w.calisan.ad : w.son ? w.son.ad + (w.kucuk || !w.sonuc ? "" : " · " + w.sonuc.yazi) : "Yedeklemeyi başlatmak için açın" }
            WYazi { visible: !w.kucuk; width: parent.width; tur: 3; boyut: 11
                    text: w.calisan ? [w.calisan.hiz > 0 ? w.hiz(w.calisan.hiz) : "", w.kalan(w.calisan.eta)].filter(function (x) { return !!x }).join(" · ")
                        : w.son ? (w.son.durum === "basarili" ? (w.son.aktarilan > 0 ? w.son.aktarilan + " dosya · " : "") + w.bayt(w.son.bayt) : (w.son.ileti || "")) : "" }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.uygAc() }
    }
}
