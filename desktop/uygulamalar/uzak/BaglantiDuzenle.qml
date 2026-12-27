import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora

// Bağlantı tabakası. mstsc gibi iki görünüm: sade (Bilgisayar, kullanıcı, parola) ve "Seçenekleri Göster" ile
// protokole göre sekmeler. Bağlantı türü varsayılan olarak "Otomatik": arka uç bilgisayarı yoklayıp türü kendisi bulur.
// Ayarlar 'fa' nesnesinde tutulur; kaydedince Uzak.kaydet() ile arka uca gider. Parola yalnızca anahtarlığa yazılır.
Tabaka {
    id: d
    property string bid: ""
    property string protokol: "otomatik"
    property var fa: ({})
    property bool parolaKayitli: false
    property bool parolaKaydet: true
    property bool sik: false
    property bool genis: false
    property int sekme: 0
    property string hataMetni: ""
    property string hedefLogo: ""        // keşifte türü anlaşılan bilgisayarın simgesi (Mac, AngoraOS…)
    signal kaydedildi(string kimlik)

    width: 640
    height: Math.min(parent ? parent.height - 24 : 600, genis ? 600 : 400)

    readonly property var turler: (bid === "" ? [{ ad: "Otomatik bul", deger: "otomatik" }] : []).concat([
        { ad: "Windows Uzak Masaüstü (RDP)", deger: "rdp" }, { ad: "Ekran Paylaşımı (VNC)", deger: "vnc" },
        { ad: "Terminal (SSH)", deger: "ssh" }, { ad: "Sanal Makine (SPICE)", deger: "spice" }, { ad: "Linux Oturumu (X2Go)", deger: "x2go" }])
    readonly property var sekmeler: !genis || protokol === "otomatik" ? ["Genel"]
                                  : protokol === "rdp" ? ["Genel", "Ekran", "Yerel Kaynaklar", "Deneyim", "Gelişmiş"]
                                  : protokol === "vnc" ? ["Genel", "Ekran", "Gelişmiş"]
                                  : protokol === "ssh" ? ["Genel", "Gelişmiş"]
                                  : protokol === "x2go" ? ["Genel", "Ekran", "Gelişmiş"] : ["Genel", "Ekran"]
    readonly property var bilgi: { var l = Uzak.protokoller; for (var i = 0; i < l.length; i++) if (l[i].kimlik === protokol) return l[i]; return {} }
    readonly property var anahtarSecenekleri: [{ ad: "Varsayılan (~/.ssh)", deger: "" }].concat(
        Uzak.sshAnahtarlari.map(function (a) { return { ad: a, deger: a } }))

    function ayarla(k, v) { var x = Object.assign({}, fa); x[k] = v; fa = x }
    function yukle(b) {
        bid = b.id || ""
        hedefLogo = b.isletim ? (b.logo || "") : ""
        protokol = b.protokol || "otomatik"
        fa = Object.assign(Uzak.varsayilanAyar(protokol), b.ayar || {})
        alAd.text = b.ad || ""; alAdres.metin = b.adres || ""; alPort.metin = b.port ? String(b.port) : ""
        alKullanici.metin = (b.alan ? b.alan + "\\" : "") + (b.kullanici || ""); alGrup.metin = b.grup || ""
        alParola.metin = ""; alGecitParola.metin = ""
        parolaKayitli = !!b.parolaKayitli
        parolaKaydet = b.id ? !!b.parolaKayitli : Uzak.anahtarlikVar
        sik = !!b.sik
        sekme = 0; hataMetni = ""
    }
    function ac(kimlik) {
        var b = Uzak.baglanti(kimlik)
        if (!b.id) return
        yukle(b)
        genis = true
        open()
    }
    function yeni(adres) {
        var c = adres ? Uzak.adresCoz(adres, "rdp") : ({})
        yukle({ protokol: c.kesin ? c.protokol : "otomatik", adres: c.adres || "", port: c.port || 0, kullanici: c.kullanici || "", alan: c.alan || "" })
        genis = false
        open()
        if (alAdres.metin) alKullanici.odakla(); else alAdres.odakla()
    }
    function protokolDegistir(pr) {
        if (pr === protokol) return
        protokol = pr
        fa = Uzak.varsayilanAyar(pr)
        alPort.metin = ""
        sekme = 0
    }
    function veri() {
        var k = alKullanici.metin.trim(), a = ""
        if (k.indexOf("\\") > 0) { a = k.substring(0, k.indexOf("\\")); k = k.substring(k.indexOf("\\") + 1) }
        return { id: bid, protokol: protokol, ad: alAd.text.trim(), adres: alAdres.metin.trim(), port: Number(alPort.metin) || 0,
                 kullanici: k, alan: protokol === "rdp" || protokol === "otomatik" ? a : "", grup: alGrup.metin.trim(),
                 sik: sik, ayar: fa }
    }
    function kaydet(baglan) {
        // Adres alanına "vnc://mac.local:5901" ya da "ali@sunucu" gibi bir şey yazıldıysa çözümle
        if (alAdres.metin.indexOf("://") > 0 || alAdres.metin.indexOf("@") > 0 || alAdres.metin.indexOf(":") > 0) {
            var c = Uzak.adresCoz(alAdres.metin, protokol === "otomatik" ? "rdp" : protokol)
            alAdres.metin = c.adres
            if (c.port) alPort.metin = String(c.port)
            if (c.kullanici) alKullanici.metin = (c.alan ? c.alan + "\\" : "") + c.kullanici
            if (c.kesin && c.protokol !== protokol) { protokol = c.protokol; fa = Uzak.varsayilanAyar(protokol) }
        }
        var v = veri()
        var h = Uzak.dogrula(v)
        if (h) { hataMetni = h; sekme = 0; return }
        var id = Uzak.kaydet(v, alParola.metin, parolaKaydet, alGecitParola.metin)
        if (!id) { hataMetni = "Bağlantı kaydedilemedi."; return }
        alParola.metin = ""; alGecitParola.metin = ""
        close()
        d.kaydedildi(id)
        if (baglan) Uzak.baglan(id)
    }
    onClosed: { alParola.metin = ""; alGecitParola.metin = "" }

    FileDialog {
        id: anahtarDiyalog
        title: "SSH özel anahtarı seçin"
        onAccepted: d.ayarla("anahtar", decodeURIComponent(selectedFile.toString().replace(/^file:\/\//, "")))
    }
    FileDialog {
        id: disaDiyalog
        title: ".rdp olarak dışa aktar"
        fileMode: FileDialog.SaveFile
        nameFilters: ["Uzak Masaüstü dosyaları (*.rdp)"]
        onAccepted: Uzak.disaAktar(d.bid, selectedFile.toString())
    }

    contentItem: Item {
        // Başlık: simge, ad
        Item {
            id: ust
            x: 22; y: 20; width: parent.width - 44; height: 48
            Image { id: logo; width: 44; height: 44; anchors.verticalCenter: parent.verticalCenter; visible: !!(d.hedefLogo || d.bilgi.logo)
                    source: d.hedefLogo || d.bilgi.logo || ""; sourceSize.width: 88; sourceSize.height: 88; smooth: true; mipmap: true }
            Rectangle { visible: !d.hedefLogo && !d.bilgi.logo; width: 44; height: 44; radius: 11; anchors.verticalCenter: parent.verticalCenter
                        color: Tema.saydam(Tema.vurgu, 0.14)
                        Simge { anchors.centerIn: parent; kod: 0xF08B9; boyut: 26; color: Tema.vurgu } }
            C.TextField {
                id: alAd
                x: 56; anchors.verticalCenter: parent.verticalCenter; width: parent.width - x; height: 36
                placeholderText: alAdres.metin.trim() || (d.bid ? "Bağlantı adı" : "Yeni bağlantı")
                placeholderTextColor: Tema.metin3; color: Tema.metin
                selectionColor: Tema.secim; selectedTextColor: "white"
                font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.DemiBold
                leftPadding: 6
                background: Rectangle { radius: 7; color: alAd.activeFocus ? (Tema.koyu ? "#1C1C1E" : "#F5F5F7") : "transparent"
                                        border.color: alAd.activeFocus ? Tema.saydam(Tema.vurgu, 0.55) : "transparent"; border.width: 2 }
            }
        }
        Text {
            id: aciklama
            x: 84; y: ust.y + ust.height; width: parent.width - 106
            text: d.protokol === "otomatik" ? "Bağlantı türü bilgisayara bakılarak kendiliğinden seçilir"
                  : (d.bilgi.aciklama || "") + (d.bilgi.kurulu === false ? "  ·  Gerekli program kurulu değil" : "")
            color: d.bilgi.kurulu === false ? Tema.turuncu : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; elide: Text.ElideRight
        }
        Sekmeler {
            id: sekmeSec
            visible: d.sekmeler.length > 1
            anchors.horizontalCenter: parent.horizontalCenter; y: aciklama.y + 28
            secenekler: d.sekmeler
            Binding { target: sekmeSec; property: "secili"; value: d.sekme }
            onSecildi: (i) => d.sekme = i
        }
        Rectangle { id: ustCizgi; y: sekmeSec.visible ? sekmeSec.y + sekmeSec.height + 12 : aciklama.y + 28; width: parent.width; height: 1; color: Tema.cizgi }

        Kaydirma {
            id: govde
            y: ustCizgi.y + 1
            width: parent.width; height: alt.y - y - 1
            bosluk: 18
            readonly property string ad: d.sekmeler[d.sekme] || "Genel"
            Column {
                width: parent.width; spacing: 16

                // ── Genel ──
                Grup {
                    visible: govde.ad === "Genel"
                    AyarAlani { id: alAdres; baslik: "Bilgisayar"; yer: "Ad ya da IP adresi (örn. 192.168.1.20)"
                                onOnaylandi: alKullanici.odakla() }
                    AyarAlani { id: alKullanici; baslik: "Kullanıcı adı"
                                aciklama: d.protokol === "vnc" ? "Mac'lerde gerekli, çoğu cihazda boş" : d.protokol === "spice" ? "Genellikle gerekmez" : ""
                                yer: d.protokol === "rdp" || d.protokol === "otomatik" ? "kullanıcı ya da ŞİRKET\\kullanıcı" : "kullanıcı"
                                onOnaylandi: alParola.odakla() }
                    AyarAlani { id: alParola; parola: true; baslik: "Parola"
                                yer: d.parolaKayitli ? "•••••••• (kayıtlı)" : "Bağlanırken sorulur"
                                onOnaylandi: d.kaydet(true) }
                    AyarAnahtari { baslik: "Parolayı hatırla"; cizgi: false
                                   aciklama: Uzak.anahtarlikVar ? "Bu bilgisayarın anahtarlığında şifreli saklanır" : "Parola saklama bu bilgisayarda kullanılamıyor"
                                   etkin: Uzak.anahtarlikVar; deger: d.parolaKaydet && Uzak.anahtarlikVar; onDegistir: (v) => d.parolaKaydet = v }
                }
                Grup {
                    visible: govde.ad === "Genel" && d.genis
                    baslik: "Bağlantı"
                    AyarSecici { baslik: "Bağlantı türü"; genislik: 260; secenekler: d.turler; deger: d.protokol
                                 onDegistir: (v) => d.protokolDegistir(v) }
                    AyarAlani { id: alPort; baslik: "Bağlantı noktası"; aciklama: "Genellikle boş bırakılır"; genislik: 100; cizgi: false
                                yer: String(d.bilgi.port || "") }
                }
                Grup {
                    visible: govde.ad === "Genel" && d.genis && d.protokol === "ssh"
                    baslik: "Kimlik doğrulama"
                    AyarSecici { baslik: "SSH anahtarı"; genislik: 260; cizgi: false
                                 secenekler: d.fa.anahtar && d.anahtarSecenekleri.every(function (x) { return x.deger !== d.fa.anahtar })
                                             ? d.anahtarSecenekleri.concat([{ ad: d.fa.anahtar, deger: d.fa.anahtar }]) : d.anahtarSecenekleri
                                 deger: d.fa.anahtar || ""; onDegistir: (v) => d.ayarla("anahtar", v) }
                    Satir { baslik: ""; height: 40; cizgi: false
                            Dugme { yazi: "Anahtar Dosyası Seç…"; implicitHeight: 26; onTiklandi: anahtarDiyalog.open() } }
                }
                Grup {
                    visible: govde.ad === "Genel" && d.genis && d.protokol === "x2go"
                    baslik: "Oturum"
                    AyarSecici { baslik: "Masaüstü"; aciklama: "Uzak bilgisayarda kurulu olmalı"
                                 secenekler: [{ ad: "Xfce", deger: "XFCE" }, { ad: "MATE", deger: "MATE" }, { ad: "LXDE", deger: "LXDE" },
                                              { ad: "KDE Plasma", deger: "KDE" }, { ad: "GNOME", deger: "GNOME" }, { ad: "Cinnamon", deger: "CINNAMON" },
                                              { ad: "Yalnızca terminal", deger: "TERMINAL" }]
                                 deger: d.fa.masaustu; onDegistir: (v) => d.ayarla("masaustu", v) }
                    AyarSecici { baslik: "SSH anahtarı"; genislik: 260; cizgi: false
                                 secenekler: d.anahtarSecenekleri; deger: d.fa.anahtar || ""; onDegistir: (v) => d.ayarla("anahtar", v) }
                }
                Grup {
                    visible: govde.ad === "Genel" && d.genis
                    baslik: "Düzen"
                    AyarAlani { id: alGrup; baslik: "Grup"; aciklama: "Kenar çubuğunda gruplanır"; yer: "örn. Ofis, Ev, Sunucular" }
                    AyarAnahtari { baslik: "Sık kullanılanlara ekle"; cizgi: false; deger: d.sik; onDegistir: (v) => d.sik = v }
                }

                // ── RDP: Ekran ──
                Grup {
                    visible: d.protokol === "rdp" && govde.ad === "Ekran"
                    baslik: "Ekran"
                    AyarSecici { baslik: "Görüntü"; secenekler: [{ ad: "Pencerede", deger: "pencere" }, { ad: "Tam ekran", deger: "tamEkran" }]
                                 deger: d.fa.ekran; onDegistir: (v) => d.ayarla("ekran", v) }
                    AyarSecici { baslik: "Pencere boyutu"; etkin: d.fa.ekran !== "tamEkran"
                                 secenekler: [{ ad: "Otomatik (ekranın %90'ı)", deger: "otomatik" }, { ad: "1280 × 720", deger: "1280x720" },
                                              { ad: "1366 × 768", deger: "1366x768" }, { ad: "1600 × 900", deger: "1600x900" },
                                              { ad: "1920 × 1080", deger: "1920x1080" }, { ad: "2560 × 1440", deger: "2560x1440" },
                                              { ad: "3840 × 2160", deger: "3840x2160" }]
                                 deger: d.fa.cozunurluk; onDegistir: (v) => d.ayarla("cozunurluk", v) }
                    AyarAnahtari { baslik: "Uzak masaüstünü pencereye uydur"; aciklama: "Pencere boyutu değişince uzak çözünürlük de değişir"
                                   deger: !!d.fa.dinamik; onDegistir: (v) => d.ayarla("dinamik", v) }
                    AyarAnahtari { baslik: "Tüm ekranlarımı kullan"; aciklama: "Yalnızca tam ekranda"; etkin: d.fa.ekran === "tamEkran"
                                   deger: !!d.fa.cokluMonitor; onDegistir: (v) => d.ayarla("cokluMonitor", v) }
                    AyarSecici { baslik: "Ölçek"; genislik: 140
                                 secenekler: [{ ad: "%100", deger: 100 }, { ad: "%125", deger: 125 }, { ad: "%150", deger: 150 },
                                              { ad: "%175", deger: 175 }, { ad: "%200", deger: 200 }]
                                 deger: d.fa.olcek; onDegistir: (v) => d.ayarla("olcek", v) }
                    AyarSecici { baslik: "Renk derinliği"; cizgi: false; genislik: 200
                                 secenekler: [{ ad: "En yüksek (32 bit)", deger: 32 }, { ad: "24 bit", deger: 24 }, { ad: "16 bit", deger: 16 }]
                                 deger: d.fa.renk; onDegistir: (v) => d.ayarla("renk", v) }
                }

                // ── RDP: Yerel Kaynaklar ──
                Grup {
                    visible: d.protokol === "rdp" && govde.ad === "Yerel Kaynaklar"
                    baslik: "Ses"
                    AyarSecici { baslik: "Uzak ses"; secenekler: [{ ad: "Bu bilgisayarda çal", deger: "yerel" }, { ad: "Uzak bilgisayarda çal", deger: "uzak" },
                                                                  { ad: "Çalma", deger: "yok" }]
                                 deger: d.fa.ses; onDegistir: (v) => d.ayarla("ses", v) }
                    AyarAnahtari { baslik: "Mikrofonu kullan"; aciklama: "Uzak bilgisayar bu bilgisayarın mikrofonunu kullanabilir"; cizgi: false
                                   deger: !!d.fa.mikrofon; onDegistir: (v) => d.ayarla("mikrofon", v) }
                }
                Grup {
                    visible: d.protokol === "rdp" && govde.ad === "Yerel Kaynaklar"
                    baslik: "Paylaşılacak yerel aygıtlar"
                    AyarAnahtari { baslik: "Pano"; aciklama: "Kopyala ve yapıştır iki yönde çalışır"; deger: !!d.fa.pano; onDegistir: (v) => d.ayarla("pano", v) }
                    AyarAnahtari { baslik: "Yazıcılar"; deger: !!d.fa.yazici; onDegistir: (v) => d.ayarla("yazici", v) }
                    AyarSecici { baslik: "Sürücüler"; cizgi: false
                                 secenekler: [{ ad: "Paylaşma", deger: "yok" }, { ad: "Ev klasörümü paylaş", deger: "ev" }, { ad: "Tüm sürücüleri paylaş", deger: "tum" }]
                                 deger: d.fa.surucu; onDegistir: (v) => d.ayarla("surucu", v) }
                }

                // ── RDP: Deneyim ──
                Grup {
                    visible: d.protokol === "rdp" && govde.ad === "Deneyim"
                    baslik: "Performans"
                    AyarSecici { baslik: "Bağlantı hızı"; genislik: 250
                                 secenekler: [{ ad: "Otomatik algıla", deger: "otomatik" }, { ad: "Yerel ağ (10 Mbit/sn ve üstü)", deger: "lan" },
                                              { ad: "Geniş bant (yüksek)", deger: "genis" }, { ad: "Geniş bant (düşük)", deger: "orta" },
                                              { ad: "Modem (56 Kbit/sn)", deger: "modem" }]
                                 deger: d.fa.hiz; onDegistir: (v) => d.ayarla("hiz", v) }
                    AyarAnahtari { baslik: "Masaüstü arka planı"; etkin: d.fa.hiz !== "otomatik"; deger: !!d.fa.arkaPlan; onDegistir: (v) => d.ayarla("arkaPlan", v) }
                    AyarAnahtari { baslik: "Yazı tipi yumuşatma"; etkin: d.fa.hiz !== "otomatik"; deger: !!d.fa.yaziYumusatma; onDegistir: (v) => d.ayarla("yaziYumusatma", v) }
                    AyarAnahtari { baslik: "Menü ve pencere animasyonları"; etkin: d.fa.hiz !== "otomatik"; cizgi: false
                                   deger: !!d.fa.animasyon; onDegistir: (v) => d.ayarla("animasyon", v) }
                }
                Grup {
                    visible: d.protokol === "rdp" && govde.ad === "Deneyim"
                    baslik: "Görüntü kalitesi"
                    AyarAnahtari { baslik: "Daha net metin ve renkler"; aciklama: "Destekleyen bilgisayarlarda; daha çok işlemci kullanır"
                                   deger: !!d.fa.avc444; onDegistir: (v) => d.ayarla("avc444", v) }
                    AyarAnahtari { baslik: "Bağlantı koparsa yeniden bağlan"; cizgi: false; deger: !!d.fa.yenidenBaglan; onDegistir: (v) => d.ayarla("yenidenBaglan", v) }
                }

                // ── RDP: Gelişmiş ──
                Grup {
                    visible: d.protokol === "rdp" && govde.ad === "Gelişmiş"
                    baslik: "Uzak Masaüstü Ağ Geçidi"
                    altyazi: "Şirket ağındaki bilgisayarlara internet üzerinden bağlanmak için (RD Gateway)."
                    AyarAlani { baslik: "Ağ geçidi sunucusu"; yer: "gateway.sirket.com"; metin: d.fa.gecit || ""; onDuzenlendi: (m) => d.ayarla("gecit", m.trim()) }
                    AyarAnahtari { baslik: "Uzak bilgisayarla aynı kimlik bilgilerini kullan"; etkin: !!d.fa.gecit
                                   deger: !!d.fa.gecitAyni; onDegistir: (v) => d.ayarla("gecitAyni", v); cizgi: !!d.fa.gecit && !d.fa.gecitAyni }
                    AyarAlani { visible: !!d.fa.gecit && !d.fa.gecitAyni; baslik: "Ağ geçidi kullanıcısı"; metin: d.fa.gecitKullanici || ""
                                onDuzenlendi: (m) => d.ayarla("gecitKullanici", m.trim()) }
                    AyarAlani { id: alGecitParola; visible: !!d.fa.gecit && !d.fa.gecitAyni; parola: true; baslik: "Ağ geçidi parolası"; cizgi: false
                                yer: d.parolaKayitli ? "•••••••• (kayıtlı olabilir)" : "" }
                }
                Grup {
                    visible: d.protokol === "rdp" && govde.ad === "Gelişmiş"
                    baslik: "Güvenlik"
                    altyazi: "Sunucu sertifikası ilk bağlantıda kaydedilir; sonradan değişirse size sorulur."
                    AyarAnahtari { baslik: "Bağlanmadan önce kimliğimi doğrula"; aciklama: "Daha güvenli; eski bilgisayarlarda kapatın (NLA)"
                                   deger: !!d.fa.nla; onDegistir: (v) => d.ayarla("nla", v) }
                    AyarAnahtari { baslik: "Yönetici oturumuna bağlan"; aciklama: "Windows Server konsol oturumu (/admin)"; cizgi: false
                                   deger: !!d.fa.yonetici; onDegistir: (v) => d.ayarla("yonetici", v) }
                }
                Grup {
                    visible: d.protokol === "rdp" && govde.ad === "Gelişmiş"
                    baslik: "İstemci"
                    AyarSecici { baslik: "Görüntüleme yöntemi"; genislik: 250
                                 secenekler: [{ ad: "Otomatik", deger: "otomatik" }, { ad: "Yeni (önerilen)", deger: "sdl" },
                                              { ad: "Uyumlu (X11)", deger: "x11" }, { ad: "Eski", deger: "wayland" }]
                                 deger: d.fa.istemci; onDegistir: (v) => d.ayarla("istemci", v) }
                    AyarAlani { baslik: "Ek komut satırı seçenekleri"; aciklama: "Uzmanlar için (FreeRDP)"; mono: true; yer: "/kbd:layout:0x041F"
                                metin: d.fa.ekArg || ""; onDuzenlendi: (m) => d.ayarla("ekArg", m) }
                    Satir { visible: d.bid !== ""; baslik: ".rdp dosyası"; aciklama: "Windows'ta açılabilen bağlantı dosyası (parola yazılmaz)"; cizgi: false
                            Dugme { yazi: "Dışa Aktar…"; implicitHeight: 26
                                    onTiklandi: { disaDiyalog.selectedFile = "file:///" + (alAd.text || alAdres.metin || "baglanti").replace(/[\\/:*?"<>|]/g, "_") + ".rdp"; disaDiyalog.open() } } }
                }

                // ── VNC ──
                Grup {
                    visible: d.protokol === "vnc" && govde.ad === "Ekran"
                    baslik: "Ekran"
                    AyarAnahtari { baslik: "Tam ekran"; deger: !!d.fa.tamEkran; onDegistir: (v) => d.ayarla("tamEkran", v) }
                    AyarAnahtari { baslik: "Yalnızca izle"; aciklama: "Fare ve klavye gönderilmez (TigerVNC)"; etkin: d.fa.istemci === "tigervnc"
                                   deger: !!d.fa.saltOkunur; onDegistir: (v) => d.ayarla("saltOkunur", v) }
                    AyarAnahtari { baslik: "Paylaşımlı oturum"; aciklama: "Başkaları da bağlıyken onları düşürme (TigerVNC)"; cizgi: false; etkin: d.fa.istemci === "tigervnc"
                                   deger: !!d.fa.paylasimli; onDegistir: (v) => d.ayarla("paylasimli", v) }
                }
                Grup {
                    visible: d.protokol === "vnc" && govde.ad === "Gelişmiş"
                    baslik: "İstemci"
                    AyarSecici { baslik: "Görüntüleyici"; genislik: 250
                                 secenekler: [{ ad: "Otomatik", deger: "otomatik" }, { ad: "Yeni (önerilen)", deger: "remote-viewer" },
                                              { ad: "TigerVNC", deger: "tigervnc" }]
                                 deger: d.fa.istemci; onDegistir: (v) => d.ayarla("istemci", v) }
                    AyarAlani { baslik: "Ek argümanlar"; aciklama: "Yalnızca TigerVNC"; mono: true; cizgi: false; yer: "-QualityLevel=9"
                                metin: d.fa.ekArg || ""; onDuzenlendi: (m) => d.ayarla("ekArg", m) }
                }

                // ── SSH ──
                Grup {
                    visible: d.protokol === "ssh" && govde.ad === "Gelişmiş"
                    baslik: "SSH"
                    AyarAlani { baslik: "Atlama sunucusu"; aciklama: "Önce bu sunucuya bağlanıp oradan geçer"; yer: "kullanıcı@ara-sunucu"
                                metin: d.fa.atlama || ""; onDuzenlendi: (m) => d.ayarla("atlama", m.trim()) }
                    AyarAlani { baslik: "Bağlanınca çalıştır"; yer: "tmux new -A -s ana"; mono: true
                                metin: d.fa.komut || ""; onDuzenlendi: (m) => d.ayarla("komut", m) }
                    AyarAnahtari { baslik: "X11 yönlendirme"; aciklama: "Uzak grafik uygulamaları burada açılır (ssh -X)"; deger: !!d.fa.x11; onDegistir: (v) => d.ayarla("x11", v) }
                    AyarAnahtari { baslik: "Sıkıştırma"; aciklama: "Yavaş bağlantılarda yararlı (ssh -C)"; deger: !!d.fa.sikistir; onDegistir: (v) => d.ayarla("sikistir", v) }
                    AyarAlani { baslik: "Ek argümanlar"; mono: true; cizgi: false; yer: "-o ServerAliveInterval=30"
                                metin: d.fa.ekArg || ""; onDuzenlendi: (m) => d.ayarla("ekArg", m) }
                }

                // ── SPICE ──
                Grup {
                    visible: d.protokol === "spice" && govde.ad === "Ekran"
                    baslik: "Ekran ve aygıtlar"
                    AyarAnahtari { baslik: "Tam ekran"; deger: !!d.fa.tamEkran; onDegistir: (v) => d.ayarla("tamEkran", v) }
                    AyarAnahtari { baslik: "USB aygıtlarını yönlendir"; aciklama: "Takılan USB aygıtları sanal makineye bağlanabilir"; cizgi: false
                                   deger: !!d.fa.usb; onDegistir: (v) => d.ayarla("usb", v) }
                }

                // ── X2Go ──
                Grup {
                    visible: d.protokol === "x2go" && govde.ad === "Ekran"
                    baslik: "Ekran"
                    altyazi: "Parolayla bağlanırken X2Go oturumu her zaman tam ekran açılır."
                    AyarAnahtari { baslik: "Tam ekran"; deger: !!d.fa.tamEkran; onDegistir: (v) => d.ayarla("tamEkran", v) }
                    AyarSecici { baslik: "Pencere boyutu"; etkin: !d.fa.tamEkran
                                 secenekler: [{ ad: "1280 × 720", deger: "1280x720" }, { ad: "1366 × 768", deger: "1366x768" },
                                              { ad: "1600 × 900", deger: "1600x900" }, { ad: "1920 × 1080", deger: "1920x1080" },
                                              { ad: "2560 × 1440", deger: "2560x1440" }]
                                 deger: d.fa.cozunurluk; onDegistir: (v) => d.ayarla("cozunurluk", v) }
                    AyarAnahtari { baslik: "Ses"; deger: !!d.fa.ses; onDegistir: (v) => d.ayarla("ses", v) }
                    AyarAnahtari { baslik: "Pano"; cizgi: false; deger: !!d.fa.pano; onDegistir: (v) => d.ayarla("pano", v) }
                }
                Grup {
                    visible: d.protokol === "x2go" && govde.ad === "Gelişmiş"
                    baslik: "Bağlantı"
                    AyarSecici { baslik: "Bağlantı hızı"; genislik: 220
                                 secenekler: [{ ad: "Yerel ağ", deger: "lan" }, { ad: "WAN", deger: "wan" }, { ad: "ADSL", deger: "adsl" },
                                              { ad: "ISDN", deger: "isdn" }, { ad: "Modem", deger: "modem" }]
                                 deger: d.fa.hiz; onDegistir: (v) => d.ayarla("hiz", v) }
                    AyarAlani { baslik: "Ek argümanlar"; aciklama: "pyhoca-cli seçenekleri"; mono: true; cizgi: false; yer: "--kbd-layout tr"
                                metin: d.fa.ekArg || ""; onDuzenlendi: (m) => d.ayarla("ekArg", m) }
                }
            }
        }

        // Alt düğmeler
        Rectangle {
            id: alt
            y: parent.height - height; width: parent.width; height: 58
            color: "transparent"
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Row {
                x: 22; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                Simge { kod: d.genis ? 0xF0143 : 0xF0140; boyut: 18; color: Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
                Text { id: secLink; text: d.genis ? "Seçenekleri Gizle" : "Seçenekleri Göster"; color: Tema.vurgu; font.family: Tema.yazi
                       font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
            }
            MouseArea { x: 16; width: secLink.width + 34; height: parent.height; cursorShape: Qt.PointingHandCursor
                        onClicked: { d.genis = !d.genis; if (!d.genis) d.sekme = 0 } }
            Text { x: 22; y: 4; width: parent.width - dug.width - 60; visible: d.hataMetni !== ""
                   text: d.hataMetni; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 11; elide: Text.ElideRight }
            Row {
                id: dug
                anchors.right: parent.right; anchors.rightMargin: 22; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                Dugme { yazi: "Vazgeç"; onTiklandi: d.close() }
                Dugme { yazi: "Kaydet"; onTiklandi: d.kaydet(false) }
                Dugme { yazi: "Kaydet ve Bağlan"; birincil: true; onTiklandi: d.kaydet(true) }
            }
        }
    }
}
