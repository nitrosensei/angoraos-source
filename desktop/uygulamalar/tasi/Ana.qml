import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Windows'tan Taşı: aynı bilgisayardaki Windows'tan Masaüstü, Belgeler, Resimler, Müzik, Videolar, İndirilenler,
// tarayıcı yer imleri ve duvar kâğıdı; kurulu Windows programlarına Linux karşılıkları.
// Windows bölümü salt okunur açılır, hiçbir şey yazılmaz (iş mantığı: angora/windows_tasi.py, arka uç: Tasi).
Pencere {
    id: p
    title: "Windows'tan Taşı"
    width: 760; height: 620
    minimumWidth: 640; minimumHeight: 540
    baslikGoster: false

    property string sayfa: "disk"        // disk, profil, sec, tasiniyor, bitti
    property var bolumler: []
    property bool araniyor: true
    property string aciliyor: ""         // açılan bölümün aygıtı
    property var disk: ({})              // Tasi.acildi sonucu
    property string profil: ""
    property var boyutlar: ({})          // klasör anahtarı → {bayt, sayi}
    property var secili: ({})            // klasör anahtarı → bool
    property var tarama: null            // {yerimleri, duvar, programlar}
    property var yerimiSecili: ({})
    property bool duvarSecili: true
    property double bitenBayt: 0
    property double toplamBayt: 1
    property string suankiDosya: ""
    property var sonuc: ({})

    readonly property var profilVeri: (disk.profiller || []).find(function (x) { return x.ad === p.profil }) || null
    readonly property double gereken: {
        var t = 0
        for (var k in secili) if (secili[k] && boyutlar[k]) t += boyutlar[k].bayt
        return t
    }
    readonly property bool boyutlarHazir: profilVeri ? profilVeri.klasorler.every(function (k) { return p.boyutlar[k.anahtar] !== undefined }) : false
    property double bos: Tasi.bosYer()
    readonly property bool yerVar: !boyutlarHazir || Tasi.yerYeterli(gereken)
    readonly property bool secimVar: Object.keys(secili).some(function (k) { return p.secili[k] })
                                     || Object.keys(yerimiSecili).some(function (k) { return p.yerimiSecili[k] })
                                     || (duvarSecili && tarama !== null && tarama.duvar)

    readonly property var klasorSimge: ({ masaustu: Tema.i.masaustu, belgeler: Tema.i.belge, resimler: Tema.i.resim,
                                          muzik: Tema.i.muzik, videolar: Tema.i.video, indirilenler: Tema.i.indir })

    Component.onCompleted: Tasi.bolumleriBul()
    onClosing: Tasi.ayir()

    function bolumAc(b) {
        if (b.kilitli) return
        p.aciliyor = b.aygit
        Tasi.bolumAc(b.aygit, b.bagli)
    }
    function profilSec(ad) {
        p.profil = ad; p.boyutlar = ({}); p.tarama = null; p.yerimiSecili = ({}); p.duvarSecili = true
        var s = {}
        p.profilVeri.klasorler.forEach(function (k) { s[k.anahtar] = true })
        p.secili = s
        p.bos = Tasi.bosYer()
        p.sayfa = "sec"
        Tasi.profilIncele(ad)
    }
    function degistir(nesne, anahtar, deger) { var y = Object.assign({}, nesne); y[anahtar] = deger; return y }
    function baslat() {
        p.bitenBayt = 0; p.toplamBayt = Math.max(1, p.gereken); p.suankiDosya = ""
        p.sayfa = "tasiniyor"
        Tasi.tasi({ profil: p.profil,
                    klasorler: Object.keys(p.secili).filter(function (k) { return p.secili[k] }),
                    yerimleri: Object.keys(p.yerimiSecili).filter(function (k) { return p.yerimiSecili[k] }),
                    duvar: p.duvarSecili && p.tarama !== null && p.tarama.duvar })
    }

    Connections {
        target: Tasi
        function onBolumlerHazir(l) { p.bolumler = l; p.araniyor = false }
        function onAcildi(d) {
            p.aciliyor = ""
            if (d.hata) { iletisim.soru("Bu disk açılamadı", d.hata, "Tamam", null, { tek: true }); return }
            p.disk = d
            if (d.profiller.length === 1) p.profilSec(d.profiller[0].ad)
            else p.sayfa = "profil"
        }
        function onBoyutHazir(profil, anahtar, bayt, sayi) {
            if (profil === p.profil) p.boyutlar = p.degistir(p.boyutlar, anahtar, { bayt: bayt, sayi: sayi })
        }
        function onTaramaHazir(d) {
            if (d.profil !== p.profil) return
            var s = {}
            d.yerimleri.forEach(function (y) { s[y.id] = true })
            p.yerimiSecili = s
            p.tarama = d
        }
        function onIlerleme(b, t, ad) { p.bitenBayt = b; p.toplamBayt = Math.max(1, t); if (ad) p.suankiDosya = ad }
        function onBitti(s) {
            if (s.hata) { p.sayfa = "sec"; iletisim.soru("Taşıma başlatılamadı", s.hata, "Tamam", null, { tek: true }); return }
            p.sonuc = s
            if (s.duvar) {
                Sistem.ayarla("duvar", s.duvar)
                if (Object.keys(Sistem.ayarlar.duvar_ekran || {}).length) Sistem.ayarla("duvar_ekran", {})
            }
            p.sayfa = "bitti"
            Sistem.sesCal("tamam")
        }
    }

    Iletisim { id: iletisim; parent: C.Overlay.overlay }

    // ── Ortak başlık ─────────────────────────────────────────
    component Ust: Column {
        property string baslik
        property string metin
        width: parent.width; spacing: 6
        Text { text: parent.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(22); font.weight: Font.Bold
               width: parent.width; wrapMode: Text.WordWrap; Accessible.role: Accessible.Heading; Accessible.name: text }
        Text { visible: text !== ""; text: parent.metin; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
               width: parent.width; wrapMode: Text.WordWrap; lineHeight: 1.15 }
    }
    component Not: Rectangle {
        property string metin
        property color renk: Tema.turuncu
        width: parent.width; height: nm.implicitHeight + 20; radius: 10
        color: Tema.saydam(renk, 0.13); border.color: Tema.saydam(renk, 0.4)
        Text { id: nm; x: 14; y: 10; width: parent.width - 28; text: parent.metin; color: Tema.metin; wrapMode: Text.WordWrap
               font.family: Tema.yazi; font.pixelSize: Tema.yz(12); lineHeight: 1.12 }
    }

    // ── 1) Disk seçimi ───────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "disk"
        bosluk: 32
        Column {
            width: parent.width; spacing: 18
            Ust { baslik: "Windows'tan Taşı"
                  metin: "Bu bilgisayardaki ya da takılı bir diskteki Windows'tan belgelerinizi, fotoğraflarınızı, tarayıcı yer imlerinizi ve duvar kâğıdınızı getirin. Windows diski yalnızca okunur; üzerinde hiçbir şey değiştirilmez ya da silinmez." }
            Grup {
                baslik: "Windows diskleri"
                Satir { visible: p.araniyor; baslik: "Diskler aranıyor…"; cizgi: false }
                Satir { visible: !p.araniyor && p.bolumler.length === 0; cizgi: false; simge: Tema.i.disk; simgeRenk: Tema.gri
                        baslik: "Windows diski bulunamadı"
                        aciklama: "Windows başka bir diskteyse diski takıp yeniden arayın." }
                Repeater {
                    model: p.bolumler
                    Satir {
                        required property var modelData
                        required property int index
                        simge: modelData.kilitli ? Tema.i.kilit : Tema.i.disk
                        simgeRenk: modelData.kilitli ? Tema.turuncu : Tema.vurgu
                        baslik: (modelData.etiket || "Windows") + " · " + modelData.boyutYazi
                        aciklama: modelData.kilitli ? "BitLocker ile şifreli: açılamaz" : modelData.aygit
                        ok: !modelData.kilitli && p.aciliyor === ""
                        cizgi: index < p.bolumler.length - 1
                        onTiklandi: p.bolumAc(modelData)
                        Text { visible: p.aciliyor === modelData.aygit; text: "Açılıyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                    }
                }
            }
            Not {
                visible: p.bolumler.some(function (b) { return b.kilitli })
                metin: "BitLocker ile şifrelenmiş Windows diskleri buradan açılamaz. Windows'u açıp Ayarlar → Gizlilik ve güvenlik → Cihaz şifreleme (ya da Denetim Masası → BitLocker) bölümünden şifrelemeyi kapatın ya da dosyalarınızı Windows'tayken bir USB diske kopyalayın."
            }
            Row {
                spacing: 8
                Dugme { yazi: "Yeniden Ara"; simge: Tema.i.yenidenBaslat; etkin: !p.araniyor; onTiklandi: { p.araniyor = true; Tasi.bolumleriBul() } }
            }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(11)
                   text: "Wi-Fi parolaları taşınmaz: Windows onları yalnız kendisinin çözebildiği biçimde şifreler. Ağa bir kez yeniden bağlanmanız yeterli." }
        }
    }

    // ── 2) Kullanıcı seçimi ──────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "profil"
        bosluk: 32
        Column {
            width: parent.width; spacing: 18
            Ust { baslik: "Hangi Windows hesabı?"; metin: "Dosyaları taşınacak Windows kullanıcısını seçin." }
            Not { visible: p.disk.hizliBaslatma === true; metin: hizliNot.text }
            Grup {
                Repeater {
                    model: p.disk.profiller || []
                    Satir {
                        required property var modelData
                        required property int index
                        simge: Tema.i.kullanici
                        baslik: modelData.ad
                        aciklama: modelData.klasorler.map(function (k) { return k.ad }).join(", ")
                        ok: true
                        cizgi: index < (p.disk.profiller || []).length - 1
                        onTiklandi: p.profilSec(modelData.ad)
                    }
                }
            }
            Dugme { yazi: "Geri"; onTiklandi: p.sayfa = "disk" }
        }
    }
    Text { id: hizliNot; visible: false
           text: "Windows tam kapatılmamış (hızlı başlatma ya da hazırda bekletme). Disk yine güvenle, yalnızca okunarak açıldı; ama Windows'ta en son kaydettiğiniz dosyalar burada görünmeyebilir. Eksik bir şey olursa Windows'u açıp Başlat → Güç → Yeniden başlat ile kapatın ve tekrar deneyin." }

    // ── 3) Seçim ─────────────────────────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "sec"
        bosluk: 32
        Column {
            width: parent.width; spacing: 18
            Ust { baslik: "Neleri taşıyalım?"
                  metin: "“" + p.profil + "” hesabından. Dosyalar kendi klasörlerinize kopyalanır; aynı adla bir dosya varsa üzerine yazılmaz, yanına “(Windows)” ekiyle konur." }
            Not { visible: p.disk.hizliBaslatma === true; metin: hizliNot.text }
            Grup {
                baslik: "Klasörler"
                Repeater {
                    model: p.profilVeri ? p.profilVeri.klasorler : []
                    Satir {
                        required property var modelData
                        required property int index
                        readonly property var b: p.boyutlar[modelData.anahtar]
                        simge: p.klasorSimge[modelData.anahtar] || Tema.i.klasor
                        baslik: modelData.ad
                        aciklama: b === undefined ? "Hesaplanıyor…"
                                  : b.sayi === 0 ? "Boş" : Tema.boyutYazi(b.bayt) + " · " + b.sayi + " dosya"
                                    + (modelData.kaynaklar.length > 1 ? " (OneDrive dahil)" : "")
                        cizgi: index < p.profilVeri.klasorler.length - 1
                        Anahtar { acik: p.secili[modelData.anahtar] === true
                                  onDegisti: (x) => p.secili = p.degistir(p.secili, modelData.anahtar, x) }
                    }
                }
            }
            Grup {
                baslik: "Diğer"
                Satir { visible: p.tarama === null; baslik: "Tarayıcılar ve ayarlar aranıyor…"; cizgi: false }
                Repeater {
                    model: p.tarama ? p.tarama.yerimleri : []
                    Satir {
                        required property var modelData
                        simge: Tema.i.yildiz; simgeRenk: Tema.turuncu
                        baslik: modelData.ad + " yer imleri"
                        aciklama: modelData.sayi + " yer imi · Firefox'a eklenir"
                        Anahtar { acik: p.yerimiSecili[modelData.id] === true
                                  onDegisti: (x) => p.yerimiSecili = p.degistir(p.yerimiSecili, modelData.id, x) }
                    }
                }
                Satir {
                    visible: p.tarama !== null && p.tarama.duvar
                    simge: Tema.i.boya; simgeRenk: Tema.yesil
                    baslik: "Duvar kâğıdı"; aciklama: "Windows'taki duvar kâğıdınız Resimler'e kopyalanır ve kullanılır"
                    cizgi: false
                    Anahtar { acik: p.duvarSecili; onDegisti: (x) => p.duvarSecili = x }
                }
                Satir {
                    visible: p.tarama !== null && p.tarama.yerimleri.length === 0 && !p.tarama.duvar
                    baslik: "Taşınacak yer imi ya da duvar kâğıdı bulunamadı"; cizgi: false
                }
            }
            Not {
                visible: p.boyutlarHazir
                renk: p.yerVar ? Tema.vurgu : Tema.kirmizi
                metin: "Taşınacak: " + Tema.boyutYazi(p.gereken) + " · Bu bilgisayarda boş: " + Tema.boyutYazi(p.bos)
                       + (p.yerVar ? "" : "\nYeterli yer yok (taşıdıktan sonra en az 1 GB boş kalmalı). Bazı klasörleri kapatın.")
            }
            Row {
                spacing: 8
                Dugme { yazi: "Geri"; onTiklandi: p.sayfa = (p.disk.profiller || []).length > 1 ? "profil" : "disk" }
                Dugme { yazi: p.boyutlarHazir ? "Taşı" : "Boyutlar hesaplanıyor…"; birincil: true
                        etkin: p.boyutlarHazir && p.tarama !== null && p.yerVar && p.secimVar
                        onTiklandi: p.baslat() }
            }
        }
    }

    // ── 4) Taşınıyor ─────────────────────────────────────────
    Column {
        visible: p.sayfa === "tasiniyor"
        anchors.centerIn: parent
        width: Math.min(parent.width - 64, 480); spacing: 14
        Ust { baslik: "Taşınıyor…"; metin: "Windows'u kapatmayın, bilgisayarı uyutmayın. İstediğiniz an durdurabilirsiniz; kopyalanan dosyalar kalır." }
        Rectangle {
            width: parent.width; height: 8; radius: 4; color: Tema.yuzey2
            Accessible.role: Accessible.ProgressBar
            Accessible.name: "Taşıma ilerlemesi"
            Rectangle { height: parent.height; radius: 4; color: Tema.vurgu
                        width: parent.width * Math.min(1, p.bitenBayt / p.toplamBayt) }
        }
        Text { width: parent.width; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
               text: Tema.boyutYazi(p.bitenBayt) + " / " + Tema.boyutYazi(p.toplamBayt) + "  ·  %" + Math.floor(100 * Math.min(1, p.bitenBayt / p.toplamBayt)) }
        Text { width: parent.width; elide: Text.ElideMiddle; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(11)
               text: p.suankiDosya }
        Dugme { yazi: "Durdur"; tehlike: true; onTiklandi: Tasi.iptal() }
    }

    // ── 5) Bitti + program önerileri ─────────────────────────
    Kaydirma {
        anchors.fill: parent
        visible: p.sayfa === "bitti"
        bosluk: 32
        Column {
            width: parent.width; spacing: 18
            Ust { baslik: p.sonuc.iptal ? "Taşıma durduruldu" : "Taşıma tamamlandı"
                  metin: (p.sonuc.kopyalanan || 0) + " dosya kopyalandı"
                         + ((p.sonuc.atlanan || 0) ? ", zaten olan " + p.sonuc.atlanan + " dosya atlandı" : "") + "." }
            Not { visible: !!p.sonuc.yerimi; renk: Tema.vurgu; metin: p.sonuc.yerimi || "" }
            Not { visible: !!p.sonuc.duvar; renk: Tema.yesil; metin: "Duvar kâğıdınız ayarlandı." }
            Grup {
                visible: (p.sonuc.hatalar || []).length > 0
                baslik: "Kopyalanamayanlar"
                altyazi: "Bu dosyalar okunamadı (bozuk ya da Windows'un kilitlediği dosyalar olabilir)."
                Text { width: parent.width; padding: 12; wrapMode: Text.WrapAnywhere; color: Tema.metin2; font.family: Tema.mono; font.pixelSize: Tema.yz(11)
                       text: (p.sonuc.hatalar || []).join("\n") }
            }
            Row {
                spacing: 8
                Dugme { yazi: "Belgeler'i Aç"; simge: Tema.i.klasor; onTiklandi: Tasi.klasorAc("belgeler") }
                Dugme { yazi: "Başka Bir Şey Taşı"; onTiklandi: { p.sayfa = "sec"; p.bos = Tasi.bosYer(); Tasi.profilIncele(p.profil) } }
            }
            Ust { visible: p.tarama !== null && p.tarama.programlar.length > 0
                  baslik: "Windows'taki programlarınızın karşılıkları"
                  metin: "Windows programları AngoraOS'ta doğrudan çalışmaz. Kullandıklarınızın yerine bunlar var; tek tıkla Mağaza'dan kurabilirsiniz." }
            Grup {
                visible: p.tarama !== null && p.tarama.programlar.length > 0
                Repeater {
                    model: p.tarama ? p.tarama.programlar : []
                    Column {
                        id: pr
                        required property var modelData
                        required property int index
                        width: parent.width
                        Text { x: 12; topPadding: 10; bottomPadding: 2; text: pr.modelData.ad; color: Tema.metin3
                               font.family: Tema.yazi; font.pixelSize: Tema.yz(11); font.weight: Font.DemiBold }
                        Repeater {
                            model: pr.modelData.oneriler
                            Satir {
                                required property var modelData
                                baslik: modelData.ad || modelData.yerlesik || "Not"
                                aciklama: modelData.not || (modelData.yerlesik ? "AngoraOS'ta kurulu" : "")
                                simge: modelData.flathub ? Tema.i.magaza : modelData.yerlesik ? Tema.i.tik : Tema.i.bilgi
                                simgeRenk: modelData.flathub ? Tema.vurgu : modelData.yerlesik ? Tema.yesil : Tema.gri
                                cizgi: false
                                Dugme { visible: !!modelData.flathub
                                        yazi: modelData.kurulu ? "Kurulu" : "Mağaza'da Aç"; etkin: !modelData.kurulu
                                        onTiklandi: Tasi.magazadaAc(modelData.flathub) }
                            }
                        }
                        Rectangle { visible: pr.index < p.tarama.programlar.length - 1; width: parent.width - 24; x: 12; height: 1; color: Tema.cizgi }
                    }
                }
            }
            Dugme { yazi: "Bitti"; birincil: true; onTiklandi: p.close() }
        }
    }
}
