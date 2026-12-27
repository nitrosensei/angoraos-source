import QtQuick
import Angora

Kaydirma {
    id: k
    property var veri: ({})
    readonly property var disk: Ayar.kokDisk()      // { bilinen, ad (model/etiket), sifreli }
    property var kalinti: null                       // null: ölçülüyor
    property bool temizleniyor: false
    property string temizlikIleti: ""
    Component.onCompleted: { Ayar.depolamaHesapla(); Ayar.kalintiHesapla() }
    Connections { target: Ayar
        function onDepolamaHazir(d) { k.veri = d }
        function onKalintiHazir(d) { k.kalinti = d }
        function onTemizlikBitti(ok, ileti) { k.temizleniyor = false; k.temizlikIleti = ileti; Ayar.depolamaHesapla() } }
    function kalintiAciklama() {
        var d = k.kalinti
        if (k.temizleniyor) return "Temizleniyor…"
        if (!d) return "Hesaplanıyor…"
        var p = (d.paketler || []).length, c = (d.cekirdekler || []).length, l = []
        if (p > 0) l.push(p + " gereksiz paket" + (c > 0 ? " (" + c + " eski çekirdek parçası)" : ""))
        if (d.onbellek > 0) l.push("indirilmiş paket önbelleği")
        if (d.ayarKalan > 0) l.push(d.ayarKalan + " kaldırılmış paketin ayar kalıntısı")
        if (l.length === 0) return "Temizlenecek kalıntı yok"
        return l.join(", ") + (d.toplam > 0 ? " · " + Tema.boyutYazi(d.toplam) + " yer açılır" : "")
    }
    Column {
        width: parent.width; spacing: 18
        Grup {
            Item { width: parent.width; height: 110
                Column { x: 16; y: 14; width: parent.width - 32; spacing: 10
                    Item { width: parent.width; height: 20
                        Text { text: k.disk.ad || "Dahili disk"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold }
                        Text { anchors.right: parent.right; text: k.veri.toplam ? Tema.boyutYazi(k.veri.bos) + " boş / " + Tema.boyutYazi(k.veri.toplam) : "Hesaplanıyor…"
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                    Rectangle { width: parent.width; height: 22; radius: 6; color: Tema.yuzey2; clip: true
                        Row { height: parent.height
                            Repeater { model: k.veri.bolumler || []
                                Rectangle { required property var modelData; height: parent.height; color: modelData.renk
                                            width: k.veri.toplam ? parent.parent.width * modelData.boyut / k.veri.toplam : 0 } } } }
                    Flow { width: parent.width; spacing: 14
                        Repeater { model: k.veri.bolumler || []
                            Row { required property var modelData; spacing: 5
                                Rectangle { width: 9; height: 9; radius: 5; color: modelData.renk; anchors.verticalCenter: parent.verticalCenter }
                                Text { text: modelData.ad; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } } } }
                } }
        }
        Grup {
            baslik: "Öneriler"
            Satir { simge: Tema.i.cop; simgeRenk: Tema.gri; baslik: "Çöp Sepetini Boşalt"; aciklama: k.veri.cop ? Tema.boyutYazi(k.veri.cop) + " yer açılır" : "Çöp Sepeti boş"
                    Dugme { yazi: "Boşalt"; etkin: k.veri.cop > 0; onTiklandi: { Dosya.copuBosalt(); Qt.callLater(Ayar.depolamaHesapla) } } }
            Satir { simge: Tema.i.cop; simgeRenk: Tema.turuncu; baslik: "Sistem Kalıntılarını Temizle"; aciklama: k.kalintiAciklama()
                    Dugme { yazi: k.temizleniyor ? "Temizleniyor…" : "Temizle"
                            etkin: !k.temizleniyor && k.kalinti !== null && (k.kalinti.toplam > 0 || k.kalinti.ayarKalan > 0 || (k.kalinti.paketler || []).length > 0)
                            onTiklandi: { k.temizleniyor = true; k.temizlikIleti = ""; Ayar.kalintiTemizle() } } }
            Repeater { model: (k.veri.bolumler || []).filter(function (b) { return b.boyut > 0 && ["Belgeler", "İndirilenler", "Resimler", "Müzik", "Videolar", "Masaüstü"].indexOf(b.ad) >= 0 })
                Satir { required property var modelData; baslik: modelData.ad; aciklama: Tema.boyutYazi(modelData.boyut); ok: true
                        onTiklandi: Sistem.calistir(["angora-dosyalar", Dosya.ev(modelData.ad)]) } }
        }
        Text { visible: k.temizlikIleti !== ""; width: parent.width; wrapMode: Text.Wrap; text: k.temizlikIleti
               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        Text { width: parent.width; wrapMode: Text.Wrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
               text: "Temizlik artık gerekmeyen paketleri (eski çekirdekler dahil), indirilmiş paket önbelleğini, kaldırılmış paketlerin ayar kalıntılarını, kullanılmayan Flatpak bileşenlerini ve büyümüş sistem günlüğünü siler. Çalışan çekirdeğe ve kişisel dosyalarınıza dokunulmaz." }
    }
}
