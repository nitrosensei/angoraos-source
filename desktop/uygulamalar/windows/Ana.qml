import QtQuick
import Angora

// Windows programı: Dosyalar'da çift tıklanan .exe / .msi için küçük pencere. Program Proton ile (umu-run, GE-Proton)
// kendi öneğinde çalışır; kurulum bitince Başlat menüsüne eklenen programlar Launchpad'e gelir (angora/windows_arka.py).
Pencere {
    id: p
    title: "Windows Programı"
    width: 500; height: 430
    minimumWidth: 440; minimumHeight: 400
    property var eklenen: []
    property int cikis: 0
    property bool yeniOnek: true

    Connections {
        target: Windows
        function onBitti(kod, l) { p.eklenen = l; p.cikis = kod }
    }

    Column {
        anchors.centerIn: parent
        width: parent.width - 56
        spacing: 12

        UygSimge { anchors.horizontalCenter: parent.horizontalCenter; boyut: 72; ad: "application-x-ms-dos-executable|wine|application-x-executable" }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle
               text: Windows.dosyaAdi; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold }

        // ── Hazır: önek seçimi ve çalıştır ──
        Column {
            width: parent.width; spacing: 10
            visible: Windows.durum === "hazir"
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                   text: Windows.umuVar
                         ? "Bu Windows programı Proton ile çalıştırılacak" + (Windows.protonSurumu ? " (" + Windows.protonSurumu + ")." : ".")
                           + (Windows.kurulumMu ? " Kurulum bitince program Uygulamalar'a eklenir." : "")
                         : "Proton çalıştırıcısı (umu-launcher) bu bilgisayarda kurulu değil. Mağaza → Oyun ve Windows'tan kurabilirsiniz."
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                visible: Windows.umuVar && Windows.onekler().length > 0
                Dugme { yazi: "Yeni program"; birincil: p.yeniOnek; onTiklandi: p.yeniOnek = true }
                Dugme { yazi: "Kurulu bir programa ekle"; birincil: !p.yeniOnek; onTiklandi: p.yeniOnek = false }
            }
            Alan {
                id: onekAlan
                visible: Windows.umuVar && p.yeniOnek
                anchors.horizontalCenter: parent.horizontalCenter
                width: 260; text: Windows.onerilenOnek
                ad: "Program adı"; placeholderText: "Program adı"
            }
            Secici {
                id: onekSec
                visible: Windows.umuVar && !p.yeniOnek
                anchors.horizontalCenter: parent.horizontalCenter
                width: 260
                secenekler: Windows.onekler().map(function (o) { return o.ad })
            }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                   text: "Yalnız güvendiğiniz kaynaklardan indirdiğiniz programları çalıştırın."
                   color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
                Dugme { yazi: "Vazgeç"; onTiklandi: p.close() }
                Dugme { visible: Windows.bottlesVar; yazi: "Bottles ile Aç"; onTiklandi: { Windows.bottlesIleAc(); p.close() } }
                Dugme { visible: !Windows.umuVar; yazi: "Mağaza'yı Aç"; birincil: true; onTiklandi: { Windows.magazaAc(); p.close() } }
                Dugme { visible: Windows.umuVar; yazi: "Çalıştır"; birincil: true; etkin: Windows.dosyaVar
                        onTiklandi: Windows.calistir(p.yeniOnek ? onekAlan.text : (onekSec.currentText || onekAlan.text)) }
            }
        }

        // ── Çalışıyor ──
        Column {
            width: parent.width; spacing: 10
            visible: Windows.durum === "calisiyor"
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                   text: "Program çalışıyor. İlk çalıştırmada Proton çalışma ortamı indirilir; bu birkaç dakika sürebilir."
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                   text: "Bu pencereyi kapatabilirsiniz; kurulum bitince program Uygulamalar'a eklenir ve bildirim gelir."
                   color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
            Dugme { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Pencereyi Kapat"; onTiklandi: p.close() }
        }

        // ── Bitti ──
        Column {
            width: parent.width; spacing: 10
            visible: Windows.durum === "bitti"
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                   text: p.eklenen.length > 0 ? "Uygulamalar'a eklendi: " + p.eklenen.map(function (e) { return e.ad }).join(", ")
                         : p.cikis === 0 ? "Program kapandı. Kurulum gerektirmeyen bir programsa Uygulamalar'a ekleyebilirsiniz."
                         : "Program bir hatayla kapandı. Uyumluluk için Mağaza → Oyun ve Windows'taki ipuçlarına bakın."
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
                Dugme { visible: p.eklenen.length === 0; yazi: "Uygulamalar'a Ekle"
                        onTiklandi: { if (Windows.uygulamalaraEkle(onekAlan.text)) p.close() } }
                Dugme { yazi: "Tamam"; birincil: true; onTiklandi: p.close() }
            }
        }
    }
}
