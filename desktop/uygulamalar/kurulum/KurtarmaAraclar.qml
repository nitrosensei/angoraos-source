import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// AngoraOS Kurtarma araç sayfaları: Zamanda Geri Dön, Disk İzlencesi (İlk Yardım), Dosyaları Kurtar, Donanım Testi,
// Başlangıç Diski, Başlangıç Güvenliği İzlencesi, Ağ Durumu, Sistem Raporu. İşleri angora-kurtarma-arac yapar.
Item {
    id: a
    property var ana
    function t(m, x) { return ana.t(m, x) }
    readonly property string sayfa: ana.arac
    readonly property var kd: ana.kd || ({})
    function ilr(k) { return ana.kIlerleme[k] || null }
    function tarih(z) {   // "2026-11-12_09-41-17" → "12 Kasım 2026, 09:41"
        var m = /^(\d{4})-(\d{2})-(\d{2})_(\d{2})-(\d{2})/.exec(z || "")
        if (!m) return z
        var d = new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5])
        return d.toLocaleString(Qt.locale(ana.dil.split(".")[0]), "d MMMM yyyy, HH:mm")
    }
    // Sonuçlar
    property var sonuc: ({})
    property string hata: ""
    onSayfaChanged: {
        hata = ""; sonuc = {}; adim = 0
        if (sayfa === "baslangic") Kurtarma.calistir("baslangic", {})
        else if (sayfa === "guvenlik") Kurtarma.calistir("guvenlik", {})
        else if (sayfa === "rapor") Kurtarma.calistir("rapor", {})
        else if (sayfa === "ag") Kurtarma.agDurumu()
        else if (sayfa === "dosya") { Kurtarma.calistir("evler", {}) }
    }
    property int adim: 0
    property var kim: null
    Connections { target: Kurtarma
        function onBitti(k, s) {
            var x = Object.assign({}, a.sonuc); x[k] = s; a.sonuc = x
            if (s.tamam === false && s.hata) a.hata = a.t(s.hata)
            if (k === "geri-don" && s.tamam) a.adim = 2
            if (k === "kopyala") a.adim = 3
        }
        function onAgDurumuHazir(d) { var x = Object.assign({}, a.sonuc); x.ag = d; a.sonuc = x } }

    readonly property var basliklar: ({ zaman: t("Zamanda Geri Dön"), izlence: t("Disk İzlencesi"), dosya: t("Dosyaları Kurtar"),
                                        donanim: t("Donanım Testi"), baslangic: t("Başlangıç Diski"), guvenlik: t("Başlangıç Güvenliği İzlencesi"),
                                        ag: t("Ağ Durumu"), rapor: t("Sistem Raporu") })
    readonly property var simgeler: ({ zaman: "zaman", izlence: "disk-izlencesi", dosya: "dosya-kurtar", donanim: "donanim",
                                       baslangic: "baslangic", guvenlik: "guvenlik", ag: "yardim", rapor: "disk-izlencesi" })
    readonly property bool mesgul: Object.keys(ana.kIlerleme).length > 0 && ["geri-don", "kopyala", "ilk-yardim", "disk-testi", "guvenlik"].some(function (k) { return Kurtarma.suruyor(k) })

    // Başlık
    Row {
        x: 24; y: 44; spacing: 14
        Image { width: 48; height: 48; sourceSize.width: 96; source: a.sayfa ? "file://" + Sistem.kaynakYolu("kurtarma/" + (a.simgeler[a.sayfa] || "zaman") + ".svg") : "" }
        Column { anchors.verticalCenter: parent.verticalCenter; spacing: 2
            Text { text: a.basliklar[a.sayfa] || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
            Text { visible: !!a.ana.girisHesap; text: a.ana.girisHesap ? a.t("Giriş: %1", a.ana.girisHesap.ad) : ""; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 } }
    }
    Item {
        id: icerik
        x: 24; y: 110; width: parent.width - 48; height: parent.height - y - 70

        // ── Zamanda Geri Dön ──
        Column {
            visible: a.sayfa === "zaman"; width: parent.width; spacing: 8
            Text { visible: a.adim === 0; width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                   text: a.t("Sistemi seçtiğiniz andaki hâline döndürün. Belgeleriniz, fotoğraflarınız ve ev klasörünüzdeki her şey olduğu gibi kalır; yalnız sistem, uygulamalar ve sistem ayarları geri döner.") }
            ListView {
                id: anlar; visible: a.adim === 0; width: parent.width; height: icerik.height - 50; clip: true; spacing: 4
                model: a.kd.anliklar || []
                currentIndex: 0
                C.ScrollBar.vertical: C.ScrollBar { }
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool sec: ListView.isCurrentItem
                    width: anlar.width; height: 54; radius: 10
                    color: sec ? Tema.vurgu : zm.containsMouse ? Tema.uzerinde : Tema.yuzey
                    Column { x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Row { spacing: 8
                            Text { text: a.tarih(modelData.zaman); color: parent.parent.parent.sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                            Rectangle { visible: index === 0; width: on.width + 12; height: 18; radius: 9; color: parent.parent.parent.sec ? "#33FFFFFF" : Tema.saydam(Tema.yesil, 0.2)
                                        Text { id: on; anchors.centerIn: parent; text: a.t("Önerilen"); color: parent.parent.parent.parent.sec ? "white" : Tema.yesil; font.family: Tema.yazi; font.pixelSize: 10; font.weight: Font.DemiBold } } }
                        Text { text: a.t(modelData.neden) + (modelData.surum ? " · AngoraOS " + modelData.surum : "")
                               color: parent.parent.sec ? "#DDFFFFFF" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                    MouseArea { id: zm; anchors.fill: parent; hoverEnabled: true; onClicked: anlar.currentIndex = index }
                }
            }
            Column {
                visible: a.adim === 1; width: parent.width; spacing: 10; topPadding: 30
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: a.t("Sistem geri döndürülüyor…"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15 }
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 360; height: 8; radius: 4; color: Tema.yuzey2
                    Rectangle { height: parent.height; radius: 4; color: Tema.vurgu; width: parent.width * (a.ilr("geri-don") ? a.ilr("geri-don").yuzde : 5) / 100 } }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: a.ilr("geri-don") ? a.t(a.ilr("geri-don").metin) : ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            }
            Column {
                visible: a.adim === 2; width: parent.width; spacing: 12; topPadding: 20
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 64; height: 64; radius: 32; color: Tema.yesil
                            Simge { anchors.centerIn: parent; kod: Tema.i.tik; boyut: 40; color: "white" } }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: a.t("Sistem seçtiğiniz ana döndü."); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15 }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                       text: a.t("Dosyalarınız etkilenmedi. Geri dönmeden önceki hâl de saklandı; beğenmezseniz buradan ona dönebilirsiniz.") }
            }
        }

        // ── Disk İzlencesi + İlk Yardım ──
        Column {
            visible: a.sayfa === "izlence"; width: parent.width; spacing: 10
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                   text: a.t("İlk Yardım diskleri ve disk sağlığını denetler; bulunan hataları sade bir dille gösterir. Bölümlemek ve biçimlendirmek için Disk İzlencesi'ni açın.") }
            Row { spacing: 10
                Dugme { birincil: true; yazi: a.ilr("ilk-yardim") ? a.t("Denetleniyor…") : a.t("İlk Yardım"); etkin: !a.ilr("ilk-yardim")
                        onTiklandi: Kurtarma.calistir("ilk-yardim", {}) }
                Dugme { yazi: a.t("Disk İzlencesi'ni Aç"); onTiklandi: Kurulum.diskIzlencesiAc() } }
            Rectangle { visible: !!a.ilr("ilk-yardim"); width: parent.width; height: 6; radius: 3; color: Tema.yuzey2
                Rectangle { height: parent.height; radius: 3; color: Tema.vurgu; width: parent.width * (a.ilr("ilk-yardim") ? a.ilr("ilk-yardim").yuzde : 0) / 100 } }
            Text { visible: !!a.ilr("ilk-yardim"); text: a.ilr("ilk-yardim") ? a.t(a.ilr("ilk-yardim").metin) : ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            Flickable {
                width: parent.width; height: icerik.height - 110; clip: true; contentHeight: iyCol.height
                Column {
                    id: iyCol; width: parent.width; spacing: 8
                    Repeater {
                        model: a.sonuc["ilk-yardim"] ? a.sonuc["ilk-yardim"].diskler : []
                        Rectangle {
                            required property var modelData
                            width: iyCol.width; height: dc.height + 20; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
                            Column { id: dc; x: 14; y: 10; width: parent.width - 28; spacing: 5
                                Row { spacing: 8
                                    Text { text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                                    Text { text: a.ana.gb(modelData.boyut); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter } }
                                Text { visible: modelData.saglik !== ""; color: modelData.saglik === "iyi" ? Tema.yesil : Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12
                                       text: modelData.saglik === "iyi" ? a.t("Disk sağlığı: iyi") : a.t("Disk sağlığı: sorun var — dosyalarınızı hemen yedekleyin, diski değiştirin.") }
                                Repeater { model: modelData.bolumler
                                    Row { required property var modelData; spacing: 8
                                        Simge { kod: modelData.durum === "iyi" || modelData.durum === "onarildi" ? Tema.i.tik : Tema.i.bilgi; boyut: 14
                                                color: modelData.durum === "iyi" || modelData.durum === "onarildi" ? Tema.yesil : Tema.turuncu }
                                        Text { color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12
                                               text: modelData.ad + ": " + ({ iyi: a.t("sorun yok"), onarildi: a.t("hata bulundu, onarıldı"), hata: a.t("hata bulundu"),
                                                                              onarilamadi: a.t("onarılamadı — dosyaları kurtarıp yeniden yükleyin"),
                                                                              kurtar: a.t("güvenle onarılamayan hata — önce dosyaları kurtarın, sonra Zamanda Geri Dön ya da Yeniden Yükle") })[modelData.durum] } } }
                            }
                        }
                    }
                    Row { visible: !!a.sonuc["ilk-yardim"]; spacing: 10
                        Text { anchors.verticalCenter: parent.verticalCenter; color: a.sonuc["ilk-yardim"] && a.sonuc["ilk-yardim"].sorun ? Tema.turuncu : Tema.yesil; font.family: Tema.yazi; font.pixelSize: 13
                               text: a.sonuc["ilk-yardim"] && a.sonuc["ilk-yardim"].sorun ? a.t("Bazı sorunlar bulundu.") : a.t("Disklerde sorun bulunmadı.") }
                        Dugme { visible: !!(a.sonuc["ilk-yardim"] && a.sonuc["ilk-yardim"].diskler.some(function (d) { return d.bolumler.some(function (b) { return b.durum === "hata" }) }))
                                yazi: a.t("Onar"); onTiklandi: Kurtarma.calistir("ilk-yardim", { onar: true }) } }
                }
            }
        }

        // ── Dosyaları Kurtar ──
        Column {
            visible: a.sayfa === "dosya"; width: parent.width; spacing: 10
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                   text: a.adim === 0 ? a.t("Kimin dosyaları kurtarılsın?") : a.adim === 1 ? a.t("Dosyalar nereye kopyalansın? Bir USB bellek ya da harici disk takın.") : "" }
            Text { visible: a.adim === 0 && !a.sonuc.evler; text: a.t("Boyutlar hesaplanıyor…"); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
            Repeater {
                model: a.adim === 0 && a.sonuc.evler ? a.sonuc.evler.evler : []
                Rectangle { required property var modelData
                    width: icerik.width; height: 46; radius: 10; color: em.containsMouse ? Tema.uzerinde : Tema.yuzey; border.color: Tema.cizgi
                    Text { x: 14; anchors.verticalCenter: parent.verticalCenter; text: modelData.kim; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; text: a.ana.gb(modelData.boyut); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                    MouseArea { id: em; anchors.fill: parent; hoverEnabled: true; onClicked: { a.kim = modelData; a.adim = 1; Kurtarma.calistir("hedefler", {}) } } }
            }
            Repeater {
                model: a.adim === 1 && a.sonuc.hedefler ? a.sonuc.hedefler.hedefler : []
                Rectangle { required property var modelData
                    readonly property bool sigar: modelData.bos >= (a.kim ? a.kim.boyut : 0)
                    width: icerik.width; height: 52; radius: 10; color: hm2.containsMouse && sigar ? Tema.uzerinde : Tema.yuzey; border.color: Tema.cizgi; opacity: sigar ? 1 : 0.55
                    UygSimge { x: 12; anchors.verticalCenter: parent.verticalCenter; boyut: 32; ad: Sistem.kaynakYolu(modelData.usb ? "servis/drive-removable-media.svg" : "servis/drive-harddisk.svg") }
                    Column { x: 54; anchors.verticalCenter: parent.verticalCenter; spacing: 1
                        Text { text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                        Text { text: parent.parent.sigar ? a.t("Boş: %1", a.ana.gb(modelData.bos)) : a.t("Yeterli boş yer yok (%1 gerekiyor)", a.ana.gb(a.kim ? a.kim.boyut : 0))
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                    MouseArea { id: hm2; anchors.fill: parent; hoverEnabled: true; enabled: parent.sigar
                                onClicked: { a.adim = 2; Kurtarma.calistir("kopyala", { kim: a.kim.kim, hedef: modelData.aygit }) } } }
            }
            Row { visible: a.adim === 1; spacing: 10
                Dugme { yazi: a.t("Yeniden Bak"); onTiklandi: Kurtarma.calistir("hedefler", {}) }
                Text { visible: !!a.sonuc.hedefler && a.sonuc.hedefler.hedefler.length === 0; anchors.verticalCenter: parent.verticalCenter
                       text: a.t("Takılı bir USB bellek ya da harici disk bulunamadı."); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 } }
            Column {
                visible: a.adim === 2; width: parent.width; spacing: 10; topPadding: 30
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: a.t("“%1” dosyaları kopyalanıyor…", a.kim ? a.kim.kim : ""); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15 }
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 420; height: 8; radius: 4; color: Tema.yuzey2
                    Rectangle { height: parent.height; radius: 4; color: Tema.vurgu; width: parent.width * (a.ilr("kopyala") ? a.ilr("kopyala").yuzde : 0) / 100 } }
                Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                       text: a.ilr("kopyala") ? ("%" + a.ilr("kopyala").yuzde + (a.ilr("kopyala").hiz > 0 ? "  ·  " + a.ana.hiz(a.ilr("kopyala").hiz) : "")
                                                 + (a.ilr("kopyala").kalan > 0 ? "  ·  " + a.t("kalan: %1", a.ana.sure(a.ilr("kopyala").kalan)) : "")) : a.t("Hazırlanıyor…") }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: a.t("Kopyalama bitene kadar belleği çıkarmayın."); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
            }
            Column {
                visible: a.adim === 3; width: parent.width; spacing: 10; topPadding: 20
                readonly property var s: a.sonuc.kopyala || {}
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 64; height: 64; radius: 32; color: parent.s.tamam ? Tema.yesil : Tema.kirmizi
                            Simge { anchors.centerIn: parent; kod: parent.parent.s.tamam ? Tema.i.tik : Tema.i.kapat; boyut: 40; color: "white" } }
                Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15
                       text: parent.s.tamam ? (parent.s.eksik ? a.t("Tamamlandı; %1 dosya kopyalanamadı.", parent.s.eksik) : a.t("Tamamlandı. Belleği artık çıkarabilirsiniz."))
                                            : a.t(parent.s.hata || "Kopyalanamadı.") }
                Text { visible: !!parent.s.klasor; anchors.horizontalCenter: parent.horizontalCenter; text: a.t("Klasör: %1", parent.s.klasor || ""); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            }
        }

        // ── Donanım Testi ──
        Column {
            visible: a.sayfa === "donanim"; width: parent.width; spacing: 10
            Rectangle { visible: !!a.kd.bellekTesti; width: parent.width; height: 74; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
                Column { x: 14; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 170; spacing: 3
                    Text { text: a.t("Bellek testi"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { width: parent.width; wrapMode: Text.WordWrap; text: a.t("Bilgisayar yeniden başlar ve belleği baştan sona sınar (birkaç dakikadan bir saate kadar). Bitince Esc ile çıkın."); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                Dugme { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; yazi: a.t("Yeniden Başlat ve Sına")
                        onTiklandi: a.ana.soruSor(a.t("Bellek testi için yeniden başlatılsın mı?"), a.t("Bilgisayar bellek testiyle açılır; bitince yeniden AngoraOS'u açabilirsiniz."), a.t("Yeniden Başlat"),
                                                  function () { Kurtarma.calistir("bellek-testi", {}) }) } }
            Rectangle { visible: !!a.kd.diskTesti; width: parent.width; height: 74; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
                Column { x: 14; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 170; spacing: 3
                    Text { text: a.t("Kısa disk testi"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { width: parent.width; wrapMode: Text.WordWrap; text: a.t("Diskin kendi sınamasını çalıştırır (1-2 dakika)."); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                Dugme { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; birincil: true
                        yazi: a.ilr("disk-testi") ? "%" + a.ilr("disk-testi").yuzde : a.t("Sına"); etkin: !a.ilr("disk-testi"); onTiklandi: Kurtarma.calistir("disk-testi", {}) } }
            Repeater { model: a.sonuc["disk-testi"] ? a.sonuc["disk-testi"].diskler : []
                Row { required property var modelData; spacing: 8
                    Simge { kod: modelData.iyi ? Tema.i.tik : Tema.i.bilgi; boyut: 16; color: modelData.iyi ? Tema.yesil : Tema.kirmizi }
                    Text { text: modelData.ad + ": " + (modelData.iyi ? a.t("sorun yok") : a.t("sorun bulundu — dosyalarınızı hemen yedekleyin")); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 } } }
            Text { visible: !!a.sonuc["disk-testi"]; text: a.t("Sonuç açılış bölümüne rapor olarak kaydedildi (/boot/kurtarma)."); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
        }

        // ── Başlangıç Diski ──
        Column {
            visible: a.sayfa === "baslangic"; width: parent.width; spacing: 10
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                   text: a.t("Bilgisayarın bir sonraki açılışta başlatacağı sistemi seçin.") }
            Flow { width: parent.width; spacing: 14
                Repeater { model: a.sonuc.baslangic ? a.sonuc.baslangic.sistemler : []
                    Rectangle { required property var modelData
                        readonly property bool sec: a.seciliSistem === modelData.id
                        width: 150; height: 130; radius: 12; color: sec ? Tema.secimSoluk : bm.containsMouse ? Tema.uzerinde : Tema.yuzey
                        border.width: sec ? 2 : 1; border.color: sec ? Tema.vurgu : Tema.cizgi
                        Column { anchors.centerIn: parent; spacing: 6
                            Image { anchors.horizontalCenter: parent.horizontalCenter; width: 56; height: 56; sourceSize.width: 112
                                    source: modelData.tur === "angora" ? Sistem.kaynak("angora-simge.svg") : "file://" + Sistem.kaynakYolu("kurtarma/baslangic.svg") }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; width: 136; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                   text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold } }
                        MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; onClicked: a.seciliSistem = modelData.id } } } }
            Text { visible: !!a.sonuc.baslangic && a.sonuc.baslangic.sistemler.length === 0; text: a.t("Açılabilecek bir sistem bulunamadı."); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
        }

        // ── Başlangıç Güvenliği İzlencesi ──
        Column { id: gs
            visible: a.sayfa === "guvenlik"; width: parent.width; spacing: 10
            readonly property var g: a.sonuc.guvenlik || null
            Grup { width: parent.width
                Satir { simge: Tema.i.kalkan; baslik: a.t("Güvenli Önyükleme")
                        aciklama: !gs.g ? a.t("Okunuyor…") : !gs.g.efi ? a.t("Bu bilgisayar eski BIOS kipinde açılıyor; Güvenli Önyükleme yok.")
                                  : gs.g.secureBoot === true ? a.t("Açık: yalnız imzalı açılış yazılımları çalışır.")
                                  : gs.g.secureBoot === false ? a.t("Kapalı. Açmak için bilgisayarın UEFI ayarlarını kullanın.") : a.t("Durumu okunamadı.") }
                Satir { simge: Tema.i.kilit; baslik: a.t("Açılış parolası"); cizgi: false
                        aciklama: a.t("Açılış menüsünü düzenlemek, başka bir sistemi ya da kurtarmayı başlatmak için parola sorulur. AngoraOS'un kendisi parolasız açılır.")
                        Anahtar { acik: !!(parent.parent.parent.g && parent.parent.parent.g.acilisParolasi); onDegisti: (x) => { if (x) gp.visible = true; else Kurtarma.calistir("guvenlik", { parola: "" }) } } }
            }
            Row { id: gp; visible: false; spacing: 10
                Alan { id: gp1; width: 200; echoMode: TextInput.Password; placeholderText: a.t("Yeni açılış parolası") }
                Alan { id: gp2; width: 200; echoMode: TextInput.Password; placeholderText: a.t("Yeniden yazın") }
                Dugme { birincil: true; yazi: a.t("Ayarla"); etkin: gp1.text.length >= 4 && gp1.text === gp2.text
                        onTiklandi: { Kurtarma.calistir("guvenlik", { parola: gp1.text }); gp.visible = false; gp1.text = ""; gp2.text = "" } } }
            Text { visible: !!a.ilr("guvenlik") || Kurtarma.suruyor("guvenlik"); text: a.t("Kaydediliyor…"); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
        }

        // ── Ağ Durumu ──
        Column {
            visible: a.sayfa === "ag"; width: parent.width; spacing: 8
            readonly property var d: a.sonuc.ag || null
            Text { visible: !parent.d; text: a.t("Denetleniyor…"); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
            Repeater { model: parent.d ? parent.d.baglantilar : []
                Row { required property var modelData; spacing: 10
                    Simge { kod: modelData.tur === "wifi" ? Tema.i.wifi : Tema.i.ethernet; boyut: 18; color: modelData.bagli ? Tema.yesil : Tema.metin3 }
                    Text { color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                           text: (modelData.tur === "wifi" ? "Wi-Fi" : a.t("Kablolu ağ")) + ": " + (modelData.bagli ? (modelData.ad + (modelData.adres ? "  ·  " + modelData.adres : "")) : a.t("bağlı değil")) } } }
            Item { width: 1; height: 6 }
            Repeater { model: parent.d ? [[a.t("İnternet"), parent.d.internet], [a.t("AngoraOS sunucusu (angora.org.tr)"), parent.d.sunucu]] : []
                Row { required property var modelData; spacing: 10
                    Simge { kod: modelData[1] ? Tema.i.tik : Tema.i.kapat; boyut: 16; color: modelData[1] ? Tema.yesil : Tema.kirmizi }
                    Text { text: modelData[0] + ": " + (modelData[1] ? a.t("erişilebiliyor") : a.t("erişilemiyor")); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 } } }
            Dugme { yazi: a.t("Yeniden Denetle"); onTiklandi: { var x = Object.assign({}, a.sonuc); delete x.ag; a.sonuc = x; Kurtarma.agDurumu() } }
        }

        // ── Sistem Raporu ──
        Rectangle {
            visible: a.sayfa === "rapor"; width: parent.width; height: parent.height; radius: 8; color: Tema.yuzey; border.color: Tema.cizgi
            Flickable { anchors.fill: parent; anchors.margins: 12; clip: true; contentHeight: rm.height; C.ScrollBar.vertical: C.ScrollBar { }
                TextEdit { id: rm; width: parent.width - 10; readOnly: true; selectByMouse: true; wrapMode: Text.WrapAnywhere
                           text: a.sonuc.rapor ? a.sonuc.rapor.metin : a.t("Rapor hazırlanıyor…"); color: Tema.metin; font.family: Tema.mono; font.pixelSize: 11 } }
        }
        Text { visible: a.hata !== "" && a.sayfa !== "rapor"; anchors.bottom: parent.bottom; width: parent.width; wrapMode: Text.WordWrap
               text: a.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
    }
    property string seciliSistem: ""

    // Alt düğmeler
    Dugme { anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 20; yazi: a.t("Kurtarma Araçları"); etkin: !a.mesgul && a.adim !== 1
            onTiklandi: { a.ana.arac = ""; if (a.sayfa === "zaman" && a.adim === 2) a.ana.durumOku() } }
    Dugme { visible: a.sayfa === "zaman" && a.adim === 0; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 20; birincil: true
            yazi: a.t("Geri Dön"); etkin: anlar.currentIndex >= 0
            onTiklandi: { var s = (a.kd.anliklar || [])[anlar.currentIndex]; if (!s) return
                          a.ana.soruSor(a.t("Sistem %1 hâline döndürülsün mü?", a.tarih(s.zaman)),
                                        a.t("O andan sonraki güncellemeler ve sistem ayarı değişiklikleri geri alınır. Dosyalarınız olduğu gibi kalır."),
                                        a.t("Geri Dön"), function () { a.adim = 1; a.hata = ""; Kurtarma.calistir("geri-don", { yol: s.yol }) }) } }
    Dugme { visible: (a.sayfa === "zaman" && a.adim === 2) || (a.sayfa === "baslangic"); anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 20; birincil: true
            yazi: a.t("Yeniden Başlat"); etkin: a.sayfa !== "baslangic" || a.seciliSistem !== ""
            onTiklandi: { if (a.sayfa === "baslangic") Kurtarma.calistir("baslangic", { id: a.seciliSistem }); else Sistem.guc("yeniden") } }
    Dugme { visible: a.sayfa === "dosya" && a.adim === 1; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 20; yazi: a.t("Geri"); onTiklandi: a.adim = 0 }
}
