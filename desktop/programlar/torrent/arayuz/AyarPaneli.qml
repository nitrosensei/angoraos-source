import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora
// Ayarlar: her değişiklik hemen uygulanır ve yazılır
Panel {
    id: d
    baslik: "Ayarlar"
    en: 720; boy: 640
    readonly property var a: T.ayar
    component Ac: Anahtar { required property string k; acik: d.a[k] === true; onDegisti: function (v) { T.ayarla(k, v); acik = Qt.binding(function () { return d.a[k] === true }) } }
    component Sayi: Alan {
        required property string k
        property string birim: ""
        property int katsayi: 1
        width: Tema.yz(96); horizontalAlignment: TextInput.AlignRight; rightPadding: birim ? bt.width + 14 : 10
        inputMethodHints: Qt.ImhDigitsOnly; maximumLength: 9
        function yenile() { text = String(d.a[k]).replace(".", ",") }
        Component.onCompleted: yenile()
        Connections { target: T; function onAyarDegisti() { if (!activeFocus) yenile() } }
        onEditingFinished: { var v = Number(text.replace(",", ".")); if (!isNaN(v) && v !== d.a[k]) T.ayarla(k, v); yenile() }
        Yz { id: bt; anchors.right: parent.right; anchors.rightMargin: 9; height: parent.height; color: Tema.metin2; boy: 11; text: parent.birim }
    }
    component Metin: Alan {
        required property string k
        width: Tema.yz(190)
        Component.onCompleted: text = d.a[k]
        onEditingFinished: if (text !== d.a[k]) T.ayarla(k, text)
    }
    component Klasor: Row {
        id: kl
        required property string k
        property bool silinir: true
        spacing: 6
        Yz { width: Math.min(implicitWidth, Tema.yz(190)); elide: Text.ElideMiddle; anchors.verticalCenter: parent.verticalCenter; color: Tema.metin2; text: d.a[kl.k] || "Kapalı" }
        Dugme { yazi: "Seç…"; onTiklandi: fd.open() }
        Dugme { visible: kl.silinir && d.a[kl.k] !== ""; yazi: "Kapat"; onTiklandi: T.ayarla(kl.k, "") }
        FolderDialog { id: fd; onAccepted: T.ayarla(kl.k, selectedFolder.toString()) }
    }
    component Sec: Secici {
        required property string k
        width: Tema.yz(210)
        function bul() { for (var i = 0; i < secenekler.length; i++) if (secenekler[i].deger === d.a[k]) return i; return -1 }
        currentIndex: bul()
        onActivated: { T.ayarla(k, currentValue); currentIndex = Qt.binding(bul) }
    }
    Sekmeler { id: sek; x: 20; y: 46; secenekler: ["Genel", "Hız", "Bağlantı", "Gizlilik", "Kuyruk"] }
    Kaydirma {
        anchors.fill: parent; anchors.topMargin: 84; anchors.bottomMargin: 56
        Column {
            width: parent.width; spacing: 18; visible: sek.secili === 0
            Grup { baslik: "Klasörler"
                Satir { baslik: "İndirilenler"; aciklama: "Yeni torrentlerin varsayılan yeri"; Klasor { k: "klasor"; silinir: false } }
                Satir { baslik: "Bitenleri taşı"; aciklama: "İnen dosyalar buraya taşınır, paylaşım sürer"; Klasor { k: "bitenKlasor" } }
                Satir { baslik: "Klasörü izle"; aciklama: "Buraya konan .torrent dosyaları kendiliğinden eklenir"; cizgi: false; Klasor { k: "izlenenKlasor" } } }
            Grup { baslik: "Davranış"
                Satir { baslik: "Eklerken sor"; aciklama: "Klasör ve dosya seçimi penceresini göster"; Ac { k: "eklerkenSor" } }
                Satir { baslik: "Arka planda sürsün"; aciklama: "Pencere kapanınca indirme ve paylaşım devam eder"; Ac { k: "arkaplan" } }
                Satir { baslik: "Oturum açılınca başlat"; aciklama: "Pencere açılmadan, arka planda"; Anahtar { acik: T.otomatik; onDegisti: function (v) { T.otomatikAyarla(v); acik = Qt.binding(function () { return T.otomatik }) } } }
                Satir { baslik: "İndirirken uyuma"; aciklama: "Veri inerken bilgisayar uykuya geçmez"; Ac { k: "uyanik" } }
                Satir { baslik: "Bildirimler"; aciklama: "İndirme bitince ve sorun çıkınca"; Ac { k: "bildirim" } }
                Satir { baslik: "Yeni torrentleri sırayla indir"; aciklama: "Video inerken izlenebilir, toplam hız düşebilir"; Ac { k: "varsayilanSirali" } }
                Satir { baslik: "Diskte yeri baştan ayır"; aciklama: "Parçalanmayı azaltır, başlangıç uzar"; cizgi: false; Ac { k: "onAyir" } } }
            Yz { width: parent.width; color: Tema.metin3; boy: 11; horizontalAlignment: Text.AlignHCenter; text: "Angora Torrent " + T.surum + ", " + T.motorSurumu }
        }
        Column {
            width: parent.width; spacing: 18; visible: sek.secili === 1
            Grup { baslik: "Sınırlar"; altyazi: "0 sınırsız demektir. Aynı yerel ağdaki eşlere bu sınırlar uygulanmaz."
                Satir { baslik: "İndirme"; Sayi { k: "indirmeSinir"; birim: "KB/sn" } }
                Satir { baslik: "Yükleme"; cizgi: false; Sayi { k: "yuklemeSinir"; birim: "KB/sn" } } }
            Grup { baslik: "Yavaş kip"; altyazi: "Kenar çubuğundan açılır ya da belirlediğiniz saatlerde kendiliğinden devreye girer."
                Satir { baslik: "Yavaş kip açık"; Ac { k: "yavasKip" } }
                Satir { baslik: "İndirme"; Sayi { k: "yavasIndirme"; birim: "KB/sn" } }
                Satir { baslik: "Yükleme"; Sayi { k: "yavasYukleme"; birim: "KB/sn" } }
                Satir { baslik: "Takvim"; Ac { k: "takvim" } }
                Satir { baslik: "Saatler"; visible: d.a.takvim; height: visible ? 46 : 0
                    Metin { k: "takvimBas"; width: 70; inputMask: "99:99" } Yz { text: "ile"; anchors.verticalCenter: parent.verticalCenter } Metin { k: "takvimBit"; width: 70; inputMask: "99:99" } }
                Satir { baslik: "Günler"; visible: d.a.takvim; height: visible ? 46 : 0; cizgi: false
                    Repeater { model: ["Pt", "Sa", "Ça", "Pe", "Cu", "Ct", "Pz"]
                        Rectangle {
                            id: g
                            required property string modelData
                            required property int index
                            readonly property bool acik: d.a.takvimGunler.indexOf(index) >= 0
                            function degistir() { var l = d.a.takvimGunler.slice(), i = l.indexOf(index); i < 0 ? l.push(index) : l.splice(i, 1); T.ayarla("takvimGunler", l) }
                            width: 30; height: 28; radius: 7; color: acik ? Tema.vurgu : Tema.dugme; border.color: acik ? Tema.vurgu : Tema.kenar
                            activeFocusOnTab: true; Accessible.role: Accessible.CheckBox; Accessible.name: modelData; Accessible.checked: acik; Accessible.onPressAction: degistir(); Keys.onSpacePressed: degistir()
                            OdakHalkasi { }
                            Yz { anchors.centerIn: parent; text: g.modelData; color: g.acik ? "white" : Tema.metin }
                            MouseArea { anchors.fill: parent; onClicked: g.degistir() }
                        } } } }
        }
        Column {
            width: parent.width; spacing: 18; visible: sek.secili === 2
            Grup { baslik: "Port"; altyazi: "Port dışarıdan açık değilse de indirme olur, ama daha az eşe ulaşılır."
                Satir { baslik: "Dinlenen port"; Sayi { k: "port" } Dugme { yazi: "Rastgele"; onTiklandi: T.ayarla("port", 20000 + Math.floor(Math.random() * 40000)) } }
                Satir { baslik: "Portu modemde kendiliğinden aç"; aciklama: T.ozet.portDurum || "UPnP ve NAT-PMP"; Ac { k: "portEsle" } }
                Satir { baslik: "uTP kullan"; aciklama: "Hattı diğer uygulamalarla daha iyi paylaşır"; cizgi: false; Ac { k: "utp" } } }
            Grup { baslik: "Ağ arabirimi"; altyazi: "VPN arabirimini seçerseniz eş trafiği yalnız oradan geçer: VPN koparsa indirme durur, gerçek adresinize dönülmez. İzleyici adlarının DNS sorguları sistemin ayarını kullanır."
                Satir { baslik: "Yalnız bu arabirimi kullan"; cizgi: false
                    Secici { width: Tema.yz(190); ad: "Ağ arabirimi"; secenekler: d.visible ? T.arabirimler() : []
                             function bul() { for (var i = 0; i < secenekler.length; i++) if (secenekler[i].deger === d.a.arabirim) return i; return 0 }
                             currentIndex: bul(); onActivated: { T.ayarla("arabirim", currentValue); currentIndex = Qt.binding(bul) } } } }
            Grup { baslik: "Bağlantı sayısı"
                Satir { baslik: "Toplam en çok"; Sayi { k: "enCokBaglanti" } }
                Satir { baslik: "Torrent başına en çok"; Sayi { k: "torrentBaglanti" } }
                Satir { baslik: "Aynı anda yükleme yapılan eş"; aciklama: "0: hıza göre kendisi ayarlar"; cizgi: false; Sayi { k: "yuklemeYuvasi" } } }
            Grup { baslik: "Vekil sunucu (proxy)"; altyazi: "Parola bu bilgisayarda, yalnız sizin okuyabildiğiniz ayar dosyasında saklanır."
                Satir { baslik: "Tür"; cizgi: d.a.proxyTur > 0; Sec { k: "proxyTur"; ad: "Vekil sunucu türü"; secenekler: [{ ad: "Yok", deger: 0 }, { ad: "SOCKS5", deger: 1 }, { ad: "HTTP", deger: 2 }, { ad: "SOCKS4", deger: 3 }] } }
                Satir { visible: d.a.proxyTur > 0; height: visible ? 46 : 0; baslik: "Sunucu ve port"; Metin { k: "proxySunucu"; placeholderText: "adres" } Sayi { k: "proxyPort"; width: 70 } }
                Satir { visible: d.a.proxyTur > 0; height: visible ? 46 : 0; baslik: "Kullanıcı"; Metin { k: "proxyKullanici" } }
                Satir { visible: d.a.proxyTur > 0; height: visible ? 46 : 0; baslik: "Parola"; cizgi: false; Metin { k: "proxyParola"; echoMode: TextInput.Password } } }
        }
        Column {
            width: parent.width; spacing: 18; visible: sek.secili === 3
            Grup { baslik: "Eş bulma"; altyazi: "Özel torrentlerde bunlar kendiliğinden kapalıdır."
                Satir { baslik: "DHT"; aciklama: "İzleyici olmadan eş bulur; magnet için gereklidir"; Ac { k: "dht" } }
                Satir { baslik: "Eş değişimi (PEX)"; aciklama: "Bağlı eşlerden yeni eş öğrenir. Açınca çalışan torrentlerde yeniden başlatma gerekebilir"; Ac { k: "pex" } }
                Satir { baslik: "Yerel ağda ara"; aciklama: "Aynı ağdaki bilgisayarlardan indirir"; cizgi: false; Ac { k: "lsd" } } }
            Grup { baslik: "Gizlilik"; altyazi: "Hiçbiri IP adresinizi gizlemez: bağlandığınız eşler adresinizi görür. Bunun için VPN gerekir."
                Satir { baslik: "Şifreleme"; Sec { k: "sifreleme"; ad: "Şifreleme"; secenekler: [{ ad: "Tercih et", deger: 0 }, { ad: "Zorunlu tut", deger: 1 }, { ad: "Kapalı", deger: 2 }] } }
                Satir { baslik: "Anonim kip"; aciklama: "İstemci adını gizler, DHT, PEX ve yerel aramayı kapatır"; cizgi: false; Ac { k: "anonim" } } }
            Grup { baslik: "IP süzgeci"; altyazi: "eMule (.dat), PeerGuardian (.p2p) ve CIDR listeleri; .gz olabilir."
                Satir { baslik: "Engel listesi"; aciklama: d.a.ipSuzgec || "Kapalı"; cizgi: false
                    Dugme { yazi: "Seç…"; onTiklandi: suzgecSec.open() } Dugme { visible: d.a.ipSuzgec !== ""; yazi: "Kapat"; onTiklandi: T.ayarla("ipSuzgec", "") } } }
        }
        Column {
            width: parent.width; spacing: 18; visible: sek.secili === 4
            Grup { baslik: "Aynı anda"; altyazi: "Hızı çok düşük torrentler sayılmaz, sıradaki onların yerine başlar."
                Satir { baslik: "İndirilen"; Sayi { k: "etkinIndirme" } }
                Satir { baslik: "Paylaşılan"; Sayi { k: "etkinPaylasim" } }
                Satir { baslik: "Toplam"; cizgi: false; Sayi { k: "etkinToplam" } } }
            Grup { baslik: "Paylaşımı durdur"; altyazi: "0 sınırsız. Hangisine önce ulaşılırsa torrent durur; oran torrent başına da ayarlanabilir."
                Satir { baslik: "Paylaşım oranı"; aciklama: "1: indirdiğiniz kadar verdiğinizde"; Sayi { k: "oranSinir"; inputMethodHints: Qt.ImhFormattedNumbersOnly } }
                Satir { baslik: "Paylaşım süresi"; cizgi: false; Sayi { k: "sureSinir"; birim: "dk" } } }
        }
    }
    Dugme { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 16; yazi: "Bitti"; birincil: true; onTiklandi: { forceActiveFocus(); d.close() } }
    FileDialog { id: suzgecSec; title: "IP süzgeci"; nameFilters: ["Süzgeç listeleri (*.dat *.p2p *.txt *.gz)", "Bütün dosyalar (*)"]; onAccepted: T.ayarla("ipSuzgec", selectedFile.toString()) }
}
