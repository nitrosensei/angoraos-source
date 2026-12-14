import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Kurtarma → Gelişmiş Araçlar: kategori kartları → işlemler. Her işlemde "Ne yapacak?" açıklaması, gerekirse alanlar,
// tehlikeli olanlarda onay; ilerleme ve sonuç (başarılı/başarısız + ne yapmalı + ham çıktı).
// İşleri angora-kurtarma-arac gelismis yapar (kök; diske yazanlar yönetici girişi ister).
Item {
    id: g
    property var ana
    function t(m, x) { return ana.t(m, x) }
    property string kat: ""
    property var diskler: []
    property var hedefler: []
    property var sonuclar: ({})        // işlem → sonuç
    property string calisan: ""
    property var cekirdekler: []
    readonly property var kd: ana.kd || ({})
    onVisibleChanged: if (visible) { kat = ""; Kurtarma.calistir("diskler", {}); Kurtarma.calistir("hedefler", {}) }
    Connections { target: Kurtarma
        function onBitti(k, s) {
            if (k === "diskler") { g.diskler = s.diskler || []; return }
            if (k === "hedefler") { g.hedefler = s.hedefler || []; return }
            if (k !== "gelismis") return
            var x = Object.assign({}, g.sonuclar); x[g.calisan] = s; g.sonuclar = x
            if (g.calisan === "cekirdekler") g.cekirdekler = s.cekirdekler || []
            if (["anlik-al", "anlik-sil", "surum-dusur", "luks-geri"].indexOf(g.calisan) >= 0) Kurtarma.calistir("durum", {})
            g.calisan = ""
        } }
    function calistir(is_, veri) {
        if (calisan !== "") return
        var x = Object.assign({}, sonuclar); delete x[is_]; sonuclar = x
        calisan = is_
        Kurtarma.calistir("gelismis", Object.assign({ is: is_ }, veri || {}))
    }

    readonly property var kategoriler: [
        { id: "terminal", s: Tema.i.terminal, b: t("Terminal"), a: t("Kök yetkili komut satırı; kurulu sisteme de girebilirsiniz.") },
        { id: "onyukleme", s: Tema.i.yenidenBaslat, b: t("Önyükleme Onarımı"), a: t("Açılış yükleyicisi, açılış girdileri ve çekirdekler.") },
        { id: "paket", s: Tema.i.indir, b: t("Paket Onarımı"), a: t("Yarım kalan güncellemeler ve bozuk paketler.") },
        { id: "anlik", s: Tema.i.saat, b: t("Anlık Görüntüler"), a: t("Sistemin kayıtlı anlarını görün, yenisini alın, silin.") },
        { id: "disk", s: Tema.i.disk, b: t("Disk Ayrıntıları"), a: t("Disk sağlığı raporu, bölüm tablosu, şifreleme başlığı.") },
        { id: "ag", s: Tema.i.ag, b: t("Ağ Araçları"), a: t("Adres bilgisi, bağlantı sınaması, sabit IP, vekil sunucu.") },
        { id: "gunluk", s: Tema.i.belge, b: t("Günlükler"), a: t("Önceki açılışın kayıtları, çökme kayıtları, tanılama paketi.") },
        { id: "donanim", s: Tema.i.ekran, b: t("Donanım Bilgisi"), a: t("İşlemci, bellek, diskler, kartlar ve sürücüleri.") },
        { id: "guvenlik", s: Tema.i.kalkan, b: t("Başlangıç Güvenliği"), a: t("Güvenli Önyükleme, sürücü anahtarları, açılış parolası.") },
        { id: "firmware", s: Tema.i.guncelle, b: t("Aygıt Yazılımı"), a: t("Bilgisayarın aygıt yazılımı (BIOS/UEFI) güncellemeleri.") }]

    // Alan türleri: metin, parola, disk, bolum, hedef, kip
    readonly property var islemler: ({
        terminal: [
            { id: "t-kurtarma", terminal: [], b: t("Kurtarma terminali"), a: t("Kök yetkili bir komut satırı açar. Sık kullanılan komutlar ekranda yazar.") },
            { id: "t-kurulu", terminal: ["kurulu"], b: t("Kurulu sisteme bağlan"), a: t("Bu bilgisayardaki AngoraOS'un içinde komut satırı açar (chroot). Diskler, açılış bölümü ve şifreli disk kendiliğinden bağlanır; çıkınca (exit) düzgünce ayrılır.") }],
        onyukleme: [
            { id: "grub-onar", tehlike: true, b: t("Açılış yükleyicisini yeniden kur"), a: t("GRUB'u yeniden kurar (UEFI ya da BIOS kendiliğinden seçilir) ve açılış menüsünü yeniden oluşturur. Bilgisayar AngoraOS'u açamıyorsa ilk deneyin.") },
            { id: "efi-liste", b: t("Açılış girdilerini göster"), a: t("Bilgisayarın UEFI açılış girdilerini ve sırasını listeler.") },
            { id: "efi-sira", tehlike: true, alanlar: [{ ad: "sira", tur: "metin", e: t("Yeni sıra (ör. 0001,0000)") }], b: t("Açılış sırasını değiştir"), a: t("Hangi girdinin önce deneneceğini belirler. Numaraları “Açılış girdilerini göster”den alın.") },
            { id: "efi-sil", tehlike: true, alanlar: [{ ad: "no", tur: "metin", e: t("Girdi numarası (ör. 0003)") }], b: t("Açılış girdisini sil"), a: t("Artık olmayan bir sistemin açılış girdisini kaldırır.") },
            { id: "initramfs", b: t("Açılış dosyalarını yeniden üret"), a: t("Çekirdeğin açılış dosyalarını (initramfs) ve açılış menüsünü yeniden üretir. Yarım kalan bir güncellemeden sonra işe yarar.") },
            { id: "cekirdekler", b: t("Eski çekirdekle aç"), a: t("Kurulu çekirdekleri listeler; seçtiğinizle bilgisayarı bir kez açar. Yeni bir çekirdekle sorun yaşıyorsanız deneyin.") }],
        paket: [
            { id: "dpkg", b: t("Bozuk paketleri onar"), a: t("Yarım kalan paket kurulumlarını tamamlar ve eksik bağımlılıkları düzeltir (internet gerekebilir).") },
            { id: "guncelleme-tamamla", b: t("Yarım kalan güncellemeyi tamamla"), a: t("Güncelleme sırasında kapanan bilgisayarda güncellemeyi sonuna kadar götürür (internet gerekir). Geri almak isterseniz Zamanda Geri Dön'ü kullanın.") },
            { id: "surum-dusur", tehlike: true, b: t("Önceki AngoraOS paketlerine dön"), a: t("AngoraOS paketlerini güncelleme deposundaki bir önceki imzalı sürüme döndürür. Önce anlık görüntü alınır.") }],
        anlik: [
            { id: "alt-birimler", b: t("Alt birimleri göster"), a: t("Sistem diskindeki tüm btrfs alt birimlerini ve anlık görüntüleri listeler.") },
            { id: "anlik-al", b: t("Şimdi anlık görüntü al"), a: t("Sistemin şimdiki hâlini kaydeder; sonra Zamanda Geri Dön ile buna dönebilirsiniz.") },
            { id: "anlik-sil", tehlike: true, alanlar: [{ ad: "yol", tur: "anlik", e: t("Silinecek an") }], b: t("Anlık görüntüyü sil"), a: t("Seçtiğiniz anı siler ve yer açar. Geri alınamaz.") }],
        disk: [
            { id: "smart-tam", alanlar: [{ ad: "disk", tur: "disk" }], b: t("Disk sağlığı tam raporu"), a: t("Diskin kendi kayıtlarını (SMART) eksiksiz gösterir: sıcaklık, çalışma saati, hatalı bölgeler.") },
            { id: "tablo", alanlar: [{ ad: "disk", tur: "disk" }], b: t("Bölüm tablosunu göster"), a: t("Diskin bölüm tablosunu (GPT ya da MBR) ve bölümlerini listeler.") },
            { id: "tablo-yedek", alanlar: [{ ad: "disk", tur: "disk" }, { ad: "hedef", tur: "hedef" }], b: t("Bölüm tablosunu yedekle"), a: t("Bölüm tablosunu USB belleğe kaydeder.") },
            { id: "tablo-geri", tehlike: true, alanlar: [{ ad: "disk", tur: "disk" }, { ad: "hedef", tur: "hedef" }], b: t("Bölüm tablosunu geri yükle"), a: t("USB bellekteki en son yedekten bölüm tablosunu geri yazar. Yanlış disk seçilirse veri kaybolur.") },
            { id: "fs-denetle", alanlar: [{ ad: "bolum", tur: "bolum" }, { ad: "kip", tur: "kip" }], b: t("Dosya sistemini denetle"), a: t("Seçtiğiniz bölümü yalnız okuyarak denetler, onarır ya da derinlemesine tarar.") },
            { id: "luks-yedek", sifreli: true, alanlar: [{ ad: "hedef", tur: "hedef" }], b: t("Şifreleme başlığını yedekle"), a: t("Şifreli diskin anahtar bilgilerini USB belleğe kaydeder. Başlık bozulursa dosyalarınızı yalnız bu yedek kurtarır.") },
            { id: "luks-geri", sifreli: true, tehlike: true, alanlar: [{ ad: "hedef", tur: "hedef" }], b: t("Şifreleme başlığını geri yükle"), a: t("USB bellekteki yedekten şifreleme başlığını geri yazar.") }],
        ag: [
            { id: "ag-bilgi", b: t("Ağ bilgisi"), a: t("IP adresleri, ağ geçidi ve DNS sunucuları.") },
            { id: "ping", alanlar: [{ ad: "adres", tur: "metin", e: "angora.org.tr", bos: true }], b: t("Bağlantıyı sına"), a: t("Bir adrese dört kez ulaşmayı dener (ping).") },
            { id: "iz", alanlar: [{ ad: "adres", tur: "metin", e: "angora.org.tr", bos: true }], b: t("Yolu izle"), a: t("Bir adrese giden yolu adım adım gösterir (traceroute).") },
            { id: "statik-ip", tehlike: true, alanlar: [{ ad: "aygit", tur: "metin", e: t("Aygıt (ör. enp1s0)") }, { ad: "adres", tur: "metin", e: "192.168.1.50/24" }, { ad: "gecit", tur: "metin", e: t("Ağ geçidi") }, { ad: "dns", tur: "metin", e: "DNS", bos: true }],
              b: t("Sabit IP ayarla"), a: t("Kurumsal ağlarda otomatik adres alınamıyorsa adresi elle girin.") },
            { id: "vekil", alanlar: [{ ad: "adres", tur: "metin", e: "http://vekil.kurum.local:8080", bos: true }], b: t("Vekil sunucu (proxy)"), a: t("Kurumsal ağlarda internete vekil sunucuyla çıkılıyorsa yazın; boş bırakırsanız kaldırılır.") },
            { id: "gizli-wifi", alanlar: [{ ad: "ad", tur: "metin", e: t("Ağ adı") }, { ad: "parola", tur: "parola", e: t("Parola (açık ağsa boş)"), bos: true }], b: t("Gizli Wi-Fi ağına bağlan"), a: t("Adını yayınlamayan bir Wi-Fi ağına bağlanır.") }],
        gunluk: [
            { id: "onceki-gunluk", b: t("Önceki açılışın günlüğü"), a: t("Kurulu sistemin son açılışındaki kayıtları ve hataları gösterir.") },
            { id: "panik", b: t("Çökme kayıtları"), a: t("Sistemin çöktüğü (çekirdek paniği) anlarda kaydedilenleri gösterir.") },
            { id: "gunluk-aktar", alanlar: [{ ad: "hedef", tur: "hedef" }], b: t("Günlüğü USB'ye kaydet"), a: t("Önceki açılışın günlüğünü USB belleğe yazar.") },
            { id: "tanilama", alanlar: [{ ad: "hedef", tur: "hedef" }], b: t("Tanılama paketi oluştur"), a: t("Donanım bilgisi, günlükler ve güncelleme kayıtlarını tek bir zip dosyasında USB belleğe kaydeder. Parola ve kişisel dosya içermez; destek isterseniz paylaşabilirsiniz.") }],
        donanim: [
            { id: "donanim-bilgi", b: t("Donanım bilgisi"), a: t("İşlemci, bellek, diskler, ekran/Wi-Fi/ses kartları ve kullandıkları sürücüler. Sürücüsü olmayan kart burada görünür.") }],
        guvenlik: [
            { id: "mok", b: t("Güvenli Önyükleme durumu"), a: t("Güvenli Önyükleme açık mı ve kaç ek sürücü anahtarı (MOK) kayıtlı.") },
            { id: "mok-kaydet", tehlike: true, alanlar: [{ ad: "parola", tur: "parola", e: t("Tek kullanımlık parola") }], b: t("Sürücü anahtarını kaydet (MOK)"), a: t("Ek sürücülerin (ör. ekran kartı) Güvenli Önyükleme açıkken çalışması için anahtarlarını kayda hazırlar. Yeniden başlatınca mavi ekranda bu parola sorulur.") },
            { id: "acilis-parolasi", sayfa: "guvenlik", b: t("Açılış parolası"), a: t("Açılış menüsünü ve başka sistemleri parolayla korur; Başlangıç Güvenliği İzlencesi'ni açar.") }],
        firmware: [
            { id: "fw-denetle", b: t("Güncellemeleri denetle"), a: t("Bilgisayar üreticisinin yayımladığı aygıt yazılımı güncellemelerini arar (internet gerekir).") },
            { id: "fw-uygula", tehlike: true, b: t("Güncellemeleri uygula"), a: t("Bulunan aygıt yazılımı güncellemelerini yükler. Bilgisayarı prize takın; işlem sırasında kapatmayın.") }]
    })

    // Başlık
    Row {
        x: 24; y: 44; spacing: 12
        Rectangle { width: 30; height: 30; radius: 8; color: geriFare.containsMouse ? Tema.uzerinde : "transparent"; visible: g.kat !== ""
                    Simge { anchors.centerIn: parent; kod: Tema.i.geri; boyut: 18; color: Tema.metin }
                    MouseArea { id: geriFare; anchors.fill: parent; hoverEnabled: true; onClicked: g.kat = "" } }
        Text { text: g.kat === "" ? g.t("Gelişmiş Araçlar") : g.kategoriler.filter(function (k) { return k.id === g.kat })[0].b
               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
    }
    Text { x: 24; y: 80; visible: g.kat === ""; width: parent.width - 48; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
           text: g.t("Deneyimli kullanıcılar ve destek için. Her işlem ne yapacağını anlatır; diske yazanlar onay ister.") }

    // Kategori kartları
    Grid {
        visible: g.kat === ""; x: 24; y: 110; columns: 2; spacing: 10
        Repeater {
            model: g.kategoriler
            Rectangle {
                required property var modelData
                width: (g.width - 58) / 2; height: 64; radius: 12; color: km.containsMouse ? Tema.uzerinde : Tema.yuzey; border.color: Tema.cizgi
                Accessible.role: Accessible.Button; Accessible.name: modelData.b; Accessible.description: modelData.a; Accessible.onPressAction: g.kat = modelData.id
                Rectangle { x: 12; anchors.verticalCenter: parent.verticalCenter; width: 40; height: 40; radius: 10; color: Tema.secimSoluk
                            Simge { anchors.centerIn: parent; kod: modelData.s; boyut: 22; color: Tema.vurgu } }
                Column { x: 64; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 76; spacing: 2
                    Text { text: modelData.b; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                    Text { width: parent.width; text: modelData.a; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; onClicked: g.kat = modelData.id }
            }
        }
    }

    // İşlemler
    Flickable {
        visible: g.kat !== ""; x: 24; y: 88; width: parent.width - 48; height: parent.height - y - 70; clip: true
        contentHeight: islemCol.height; C.ScrollBar.vertical: C.ScrollBar { }
        Column {
            id: islemCol; width: parent.width - 12; spacing: 10
            Repeater {
                model: g.kat ? (g.islemler[g.kat] || []).filter(function (i) { return !i.sifreli || g.kd.sifreli }) : []
                Rectangle {
                    id: kart
                    required property var modelData
                    readonly property var s: g.sonuclar[modelData.id] || null
                    readonly property bool suruyor: g.calisan === modelData.id
                    property var deger: ({})
                    width: islemCol.width; height: ic.height + 24; radius: 12; color: Tema.yuzey; border.color: Tema.cizgi
                    function veri() {
                        var v = Object.assign({}, deger)
                        ;(modelData.alanlar || []).forEach(function (a) { if (v[a.ad] === undefined && a.tur === "kip") v[a.ad] = "salt" })
                        return v
                    }
                    function baslat() {
                        if (modelData.terminal) { Sistem.calistir(["kgx", "--", "sudo", "-n", "/usr/lib/angora/angora-kurtarma-arac", "kabuk"].concat(modelData.terminal)); return }
                        if (modelData.sayfa) { g.ana.aracAc(modelData.sayfa); return }
                        var v = veri()
                        if (modelData.tehlike)
                            g.ana.soruSor(modelData.b + "?", modelData.a, g.t("Devam Et"), function () { g.calistir(modelData.id, v) }, { tehlike: true })
                        else g.calistir(modelData.id, v)
                    }
                    Column {
                        id: ic; x: 14; y: 12; width: parent.width - 28; spacing: 8
                        Item { width: parent.width; height: Math.max(bc.height, cd.height)
                            Column { id: bc; width: parent.width - 150; spacing: 3
                                Text { text: kart.modelData.b + (kart.modelData.tehlike ? "  ⚠" : ""); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                                Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                                       text: g.t("Ne yapacak? ") + kart.modelData.a } }
                            Dugme { id: cd; anchors.right: parent.right; birincil: !kart.modelData.tehlike; tehlike: !!kart.modelData.tehlike
                                    yazi: kart.suruyor ? g.t("Çalışıyor…") : kart.modelData.terminal ? g.t("Aç") : kart.modelData.sayfa ? g.t("Aç") : g.t("Çalıştır")
                                    etkin: !kart.suruyor && g.calisan === "" && (kart.modelData.alanlar || []).every(function (a) {
                                        return a.tur === "kip" || a.bos || !!kart.deger[a.ad] })
                                    onTiklandi: kart.baslat() } }
                        // Alanlar
                        Flow { width: parent.width; spacing: 8; visible: (kart.modelData.alanlar || []).length > 0
                            Repeater { model: kart.modelData.alanlar || []
                                Item { required property var modelData
                                    width: modelData.tur === "metin" || modelData.tur === "parola" ? 200 : 240; height: 32
                                    Alan { visible: modelData.tur === "metin" || modelData.tur === "parola"; anchors.fill: parent; placeholderText: modelData.e || ""
                                           echoMode: modelData.tur === "parola" ? TextInput.Password : TextInput.Normal
                                           onTextChanged: { var d = Object.assign({}, kart.deger); d[modelData.ad] = text; kart.deger = d } }
                                    Secici { visible: ["disk", "bolum", "hedef", "kip", "anlik"].indexOf(modelData.tur) >= 0; anchors.fill: parent
                                             readonly property var liste: modelData.tur === "disk" ? g.diskler.map(function (d) { return { ad: d.ad + " — " + g.ana.gb(d.boyut), d: d.aygit } })
                                                                        : modelData.tur === "bolum" ? [].concat.apply([], g.diskler.map(function (d) { return d.bolumler.map(function (b) { return { ad: b.ad + " (" + b.aygit.replace("/dev/", "") + ")", d: b.aygit } }) }))
                                                                        : modelData.tur === "hedef" ? g.hedefler.map(function (h) { return { ad: h.ad, d: h.aygit } })
                                                                        : modelData.tur === "anlik" ? (g.kd.anliklar || []).map(function (a) { return { ad: a.zaman.replace("_", " ") + " — " + g.t(a.neden), d: a.yol } })
                                                                        : [{ ad: g.t("Yalnız denetle"), d: "salt" }, { ad: g.t("Denetle ve onar"), d: "onar" }, { ad: g.t("Derinlemesine"), d: "derin" }]
                                             secenekler: liste.length ? liste.map(function (x) { return x.ad }) : [modelData.tur === "hedef" ? g.t("USB bellek takın") : g.t("Bulunamadı")]
                                             currentIndex: -1
                                             onActivated: (i) => { if (!liste[i]) return; var d = Object.assign({}, kart.deger); d[modelData.ad] = liste[i].d; kart.deger = d } }
                                }
                            }
                            Dugme { visible: (kart.modelData.alanlar || []).some(function (a) { return a.tur === "hedef" }); yazi: g.t("Yeniden Bak"); onTiklandi: Kurtarma.calistir("hedefler", {}) }
                        }
                        // İlerleme
                        Column { visible: kart.suruyor; width: parent.width; spacing: 4
                            Rectangle { width: parent.width; height: 6; radius: 3; color: Tema.yuzey2
                                Rectangle { height: parent.height; radius: 3; color: Tema.vurgu
                                            width: parent.width * (g.ana.kIlerleme.gelismis ? g.ana.kIlerleme.gelismis.yuzde : 8) / 100 } }
                            Text { text: g.ana.kIlerleme.gelismis ? g.t(g.ana.kIlerleme.gelismis.metin) : g.t("Çalışıyor…"); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                        // Sonuç
                        Rectangle {
                            visible: !!kart.s; width: parent.width; height: sc.height + 16; radius: 8
                            color: kart.s && kart.s.tamam ? Tema.saydam(Tema.yesil, 0.12) : Tema.saydam(Tema.kirmizi, 0.12)
                            Column { id: sc; x: 10; y: 8; width: parent.width - 20; spacing: 4
                                Row { spacing: 6
                                    Simge { kod: kart.s && kart.s.tamam ? Tema.i.tik : Tema.i.bilgi; boyut: 15; color: kart.s && kart.s.tamam ? Tema.yesil : Tema.kirmizi }
                                    Text { text: kart.s && kart.s.tamam ? g.t("Başarılı") : g.t("Başarısız"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold } }
                                TextEdit { width: parent.width; readOnly: true; selectByMouse: true; wrapMode: Text.Wrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12
                                           text: kart.s ? g.t(kart.s.ozet || kart.s.hata || "") : "" }
                                Text { visible: !!(kart.s && kart.s.ne); width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                                       text: kart.s && kart.s.ne ? g.t("Ne yapmalı: ") + g.t(kart.s.ne) : "" }
                                // Eski çekirdekle aç: listeden seçim
                                Flow { visible: kart.modelData.id === "cekirdekler"; width: parent.width; spacing: 6
                                    Repeater { model: kart.modelData.id === "cekirdekler" ? g.cekirdekler : []
                                        Dugme { required property var modelData; yazi: modelData.surum
                                                onTiklandi: g.ana.soruSor(g.t("%1 çekirdeğiyle açılsın mı?", modelData.surum), g.t("Bilgisayar bir kez bu çekirdekle açılır; sonraki açılışlarda varsayılana döner."),
                                                                          g.t("Yeniden Başlat"), function () { g.calistir("eski-cekirdek", { id: modelData.id }) }) } } }
                                Text { visible: !!(kart.s && kart.s.cikti); text: dt.acik ? g.t("Ayrıntıları gizle") : g.t("Ayrıntıları göster"); color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12
                                       MouseArea { id: dt; property bool acik: false; anchors.fill: parent; onClicked: acik = !acik } }
                                Rectangle { visible: dt.acik && !!(kart.s && kart.s.cikti); width: parent.width; height: Math.min(260, ct.contentHeight + 16); radius: 6; color: Tema.koyu ? "#111113" : "#FAFAFA"
                                    Flickable { anchors.fill: parent; anchors.margins: 8; clip: true; contentHeight: ct.contentHeight; C.ScrollBar.vertical: C.ScrollBar { }
                                        TextEdit { id: ct; width: parent.width - 10; readOnly: true; selectByMouse: true; wrapMode: Text.WrapAnywhere
                                                   text: kart.s ? (kart.s.cikti || "") : ""; color: Tema.metin; font.family: Tema.mono; font.pixelSize: 11 } } }
                            }
                        }
                    }
                }
            }
        }
    }
    Dugme { anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 20; yazi: g.t("Kurtarma Araçları"); etkin: g.calisan === ""
            onTiklandi: g.ana.arac = "" }
}
