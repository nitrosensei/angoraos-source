import QtQuick
import Angora

// Sistem Ayarları: macOS Ventura düzeni + Windows'un pratik ayarları (varsayılan uygulamalar, başlangıç, güç modu, ölçek…)
Pencere {
    id: p
    title: bolme ? bolme.ad : "Sistem Ayarları"
    width: 860; height: 640
    minimumWidth: 420
    kenarCubuguVar: true
    kenarGenislik: 240
    property string secili: Uyg.argumanlar.length ? Uyg.argumanlar[0] : "wifi"
    // Donanımı olmayan bölme listede görünmez (ör. Wi‑Fi'sız masaüstü, Bluetooth'suz bilgisayar)
    readonly property var bolmeler: tumBolmeler.filter(function (b) {
        return !(b.id === "wifi" && !Sistem.durum.wifiVar) && !(b.id === "bluetooth" && !Sistem.durum.btVar)
            && !(b.id === "ses" && p.sesYok) && !(b.id === "yuz" && Sistem.durum.mobil !== true)
            && !(b.id === "okul" && Sistem.durum.mobil === true)
    })
    // Gösterilen bölme: istenen bölmenin donanımı yoksa Ağ açılır
    readonly property string gorunen: (secili === "wifi" && !Sistem.durum.wifiVar) || (secili === "bluetooth" && !Sistem.durum.btVar) ? "ag"
                                      : secili === "ses" && sesYok ? "genel" : secili
    // Hiç ses aygıtı (çıkış ya da mikrofon) yoksa Ses bölmesi boş kalacağından gizlenir
    readonly property bool sesYok: Sistem.durum.sesVar === false && Sistem.durum.mikrofonVar !== true
    readonly property var tumBolmeler: [
        { id: "hesap", ad: Sistem.durum.tamAd, alt: "Hesap, parola, avatar", grup: 0 },
        { id: "wifi", ad: "Wi‑Fi", simge: Tema.i.wifi, renk: "#0A84FF", grup: 1 },
        { id: "bluetooth", ad: "Bluetooth", simge: Tema.i.bt, renk: "#0A84FF", grup: 1 },
        { id: "ag", ad: "Ağ", simge: Tema.i.ag, renk: "#0A84FF", grup: 1 },
        { id: "hesaplar", ad: "İnternet Hesapları", simge: Tema.i.bulut, renk: "#0A84FF", grup: 1 },
        { id: "bildirim", ad: "Bildirimler", simge: Tema.i.bildirim, renk: "#FF453A", grup: 2 },
        { id: "ses", ad: "Ses", simge: Tema.i.ses, renk: "#FF375F", grup: 2 },
        { id: "odak", ad: "Odak", simge: Tema.i.ay, renk: "#5E5CE6", grup: 2 },
        { id: "asistan", ad: "Kuzgun Asistan", simge: 0xF0674, renk: "#1C1C1E", grup: 2 },
        { id: "genel", ad: "Genel", simge: Tema.i.ayar, renk: "#8E8E93", grup: 3 },
        { id: "gorunum", ad: "Görünüm", simge: Tema.i.boya, renk: "#1C1C1E", grup: 3 },
        { id: "erisim", ad: "Erişilebilirlik", simge: Tema.i.erisim, renk: "#0A84FF", grup: 3 },
        { id: "dock", ad: "Masaüstü ve Dock", simge: Tema.i.dock, renk: "#1C1C1E", grup: 3 },
        { id: "ekran", ad: "Ekranlar", simge: Tema.i.ekran, renk: "#0A84FF", grup: 3 },
        { id: "duvar", ad: "Duvar Kâğıdı", simge: Tema.i.resim, renk: "#64D2FF", grup: 3 },
        { id: "pil", ad: Sistem.durum.pil >= 0 ? "Pil" : "Güç", simge: Sistem.durum.pil >= 0 ? Tema.i.pil : Tema.i.enerji, renk: "#30D158", grup: 4 },
        // Mobil: Yüz Tanıma ve kilit ekranı kodu (iPadOS "Face ID ve Parola" gibi üst düzey bölme)
        { id: "yuz", ad: "Yüz Tanıma ve Kod", simge: 0xF0C7B, renk: "#30D158", grup: 4 },
        { id: "gizlilik", ad: "Gizlilik ve Güvenlik", simge: Tema.i.kalkan, renk: "#0A84FF", grup: 4 },
        { id: "parmak", ad: Parmak.okuyucu ? "Parmak İzi ve Şifre" : "Şifre", simge: Parmak.okuyucu ? Tema.i.parmakIzi : Tema.i.kilit, renk: "#FF375F", grup: 4 },
        { id: "kullanici", ad: "Kullanıcılar ve Gruplar", simge: Tema.i.kullanici, renk: "#0A84FF", grup: 4 },
        { id: "klavye", ad: "Klavye", simge: Tema.i.klavye, renk: "#8E8E93", grup: 5 },
        { id: "fare", ad: Sistem.durum.dokunmatikVar === true ? "Fare ve Dokunmatik Yüzey" : "Fare", simge: Tema.i.fare, renk: "#8E8E93", grup: 5 },
        { id: "uygulamalar", ad: "Uygulamalar", simge: Tema.i.uygulama, renk: "#FF9F0A", grup: 5 },
        { id: "terminal", ad: "Terminal", simge: 0xF018D, renk: "#1C1C1E", grup: 5 },
        // MEB sertifikası, etkileşimli tahta, Sınıf kipi (okul_arka.py)
        { id: "okul", ad: "Okul ve Eğitim", simge: 0xF0474, renk: "#FF9F0A", grup: 5 }
    ]
    // Genel altındaki sayfalar (macOS'taki gibi)
    readonly property var altBolmeler: ({
        hakkinda: "Hakkında", guncelleme: "Yazılım Güncelleme", depolama: "Depolama", saat: "Tarih ve Saat",
        dil: "Dil ve Bölge", baslangic: "Başlangıç Öğeleri", varsayilan: "Varsayılan Uygulamalar", sifirla: "Aktar veya Sıfırla",
        yardim: "Yardım", nitrodrop: "NitroDrop",
        analiz: "Analiz ve İyileştirmeler", konum: "Konum Servisleri", gezinti: "Gezinti"
    })
    // Genel dışındaki bir bölmenin alt sayfaları (yan çubukta o bölme seçili görünür)
    readonly property var altUst: ({ analiz: "gizlilik", konum: "gizlilik" })
    readonly property var bolme: {
        for (var i = 0; i < bolmeler.length; i++) if (bolmeler[i].id === gorunen) return bolmeler[i]
        if (altBolmeler[secili]) return { id: secili, ad: altBolmeler[secili], ust: altUst[secili] || "genel" }
        return null
    }
    function git(id) { gecmis = gecmis.concat([secili]); ileriler = []; secili = id }
    function geri() { if (!gecmis.length) return; ileriler = ileriler.concat([secili]); secili = gecmis[gecmis.length - 1]; gecmis = gecmis.slice(0, -1) }
    function ileri() { if (!ileriler.length) return; gecmis = gecmis.concat([secili]); secili = ileriler[ileriler.length - 1]; ileriler = ileriler.slice(0, -1) }
    property var ileriler: []
    Shortcut { sequences: ["Ctrl+[", "Alt+Left"]; onActivated: p.geri() }
    Shortcut { sequences: ["Ctrl+]", "Alt+Right"]; onActivated: p.ileri() }
    Shortcut { sequences: [StandardKey.Find]; onActivated: { ara.forceActiveFocus(); ara.selectAll() } }
    // Arama: bölme adlarının yanında bölmelerdeki ayar satırlarını da bulur (ör. "otomatik giriş" → Kullanıcılar)
    readonly property var dosyaHarita: ({ hesap: "Hesap", wifi: "Wifi", bluetooth: "Bluetooth", ag: "Ag", hesaplar: "InternetHesaplari", nitrodrop: "NitroDrop", bildirim: "Bildirimler",
                           ses: "Ses", genel: "Genel", gorunum: "Gorunum", erisim: "Erisim", dock: "Dock",
                           ekran: "Ekranlar", duvar: "Duvar", pil: "Pil", gizlilik: "Gizlilik", kullanici: "Kullanicilar",
                           klavye: "Klavye", fare: "Fare", uygulamalar: "Uygulamalar", terminal: "Terminal", parmak: "ParmakIzi", hakkinda: "Hakkinda", guncelleme: "Guncelleme",
                           depolama: "Depolama", saat: "Saat", dil: "Dil", baslangic: "Baslangic", varsayilan: "Varsayilan",
                           sifirla: "Sifirla", yardim: "Yardim", analiz: "Analiz", konum: "Konum", yuz: "YuzTanima", gezinti: "Gezinti", asistan: "Asistan", okul: "Okul" })
    readonly property var aramaMetinleri: Ayar.aramaMetinleri(Qt.resolvedUrl("bolmeler"))
    function bolmeAdi(id) { for (var i = 0; i < bolmeler.length; i++) if (bolmeler[i].id === id) return bolmeler[i]; return altBolmeler[id] ? { id: id, ad: altBolmeler[id], simge: Tema.i.ayar, renk: "#8E8E93" } : null }
    property var gecmis: []
    Connections { target: Uyg; function onIstendi(a) { if (a.length) p.secili = a[0] } }

    solAraclar: [
        SimgeDugme { kod: Tema.i.geri; etkin: p.gecmis.length > 0; onTiklandi: p.geri() },
        SimgeDugme { kod: Tema.i.ileri; etkin: p.ileriler.length > 0; onTiklandi: p.ileri() }
    ]

    kenarIcerik: [
        Alan {
            id: ara
            x: 12; y: 0; width: parent.width - 24
            simge: Tema.i.ara; placeholderText: "Ara"
            onAccepted: if (liste.count > 0 && liste.model[0].id !== p.secili) p.git(liste.model[0].id)
            Keys.onEscapePressed: text = ""
        },
        ListView {
            id: liste
            x: 8; y: 40; width: parent.width - 16; height: parent.height - 48
            clip: true
            spacing: 1
            model: {
                var q = ara.text.toLocaleLowerCase("tr")
                if (!q) return p.bolmeler
                var tum = p.bolmeler.slice()
                for (var k in p.altBolmeler) tum.push({ id: k, ad: p.altBolmeler[k], simge: Tema.i.ayar, renk: "#8E8E93", grup: 3 })
                var l = tum.filter(function (b) { return b.ad.toLocaleLowerCase("tr").indexOf(q) >= 0 })
                // Ayar satırları: "Bölme › Satır" (bölme adıyla zaten eşleşenler tekrar edilmez)
                var bulunan = {}
                l.forEach(function (b) { bulunan[b.id] = true })
                for (var id in p.dosyaHarita) {
                    if (bulunan[id]) continue
                    var satirlar = p.aramaMetinleri[p.dosyaHarita[id]] || []
                    for (var j = 0; j < satirlar.length; j++) {
                        if (satirlar[j].toLocaleLowerCase("tr").indexOf(q) < 0) continue
                        var b = p.bolmeAdi(id)
                        if (b) l.push({ id: id, ad: satirlar[j], ust_: id === "hesap" ? "Hesap" : b.ad, simge: b.simge || Tema.i.ayar, renk: b.renk || "#8E8E93", grup: 9 })
                        if (l.length > 40) return l
                    }
                }
                return l
            }
            section.property: "grup"
            section.delegate: Item { width: liste.width; height: 10 }
            delegate: Rectangle {
                required property var modelData
                width: liste.width
                height: modelData.grup === 0 ? 58 : modelData.ust_ ? 40 : 30
                radius: 7
                color: p.gorunen === modelData.id || (p.bolme && p.bolme.ust === modelData.id) ? Tema.secim : (ma.containsMouse ? Tema.uzerinde : "transparent")
                readonly property bool sec: p.gorunen === modelData.id || (p.bolme && p.bolme.ust === modelData.id)
                // Hesap kartı
                Row {
                    visible: modelData.grup === 0
                    x: 8; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                    ProfilResmi { boyut: 40; kaynak: Ayar.avatar(); memoji: Ayar.memoji(); ad: Sistem.durum.tamAd; yazi: Tema.yazi
                                  halkaRengi: Tema.koyu ? "#26FFFFFF" : "#1A000000" }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text { text: modelData.ad; color: sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                        Text { text: modelData.alt || ""; color: sec ? "#D0FFFFFF" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                    }
                }
                Row {
                    visible: modelData.grup !== 0
                    x: 8; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    AyarKaro { boyut: 22; renk: modelData.renk || "#8E8E93"; kod: modelData.simge || 0 }
                    Column { anchors.verticalCenter: parent.verticalCenter
                        Text { text: modelData.ad; color: sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                               width: Math.min(implicitWidth, liste.width - 46); elide: Text.ElideRight }
                        Text { visible: !!modelData.ust_; text: modelData.ust_ || ""; color: sec ? "#D0FFFFFF" : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10 } }
                }
                MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: if (p.secili !== modelData.id) p.git(modelData.id) }
            }
        }
    ]

    Loader {
        anchors.fill: parent
        source: {
            var harita = { hesap: "Hesap", wifi: "Wifi", bluetooth: "Bluetooth", ag: "Ag", hesaplar: "InternetHesaplari", nitrodrop: "NitroDrop", bildirim: "Bildirimler",
                           ses: "Ses", odak: "Bildirimler", genel: "Genel", gorunum: "Gorunum", erisim: "Erisim", dock: "Dock",
                           ekran: "Ekranlar", duvar: "Duvar", pil: "Pil", gizlilik: "Gizlilik", kullanici: "Kullanicilar",
                           klavye: "Klavye", fare: "Fare", uygulamalar: "Uygulamalar", terminal: "Terminal", parmak: "ParmakIzi", hakkinda: "Hakkinda", guncelleme: "Guncelleme",
                           depolama: "Depolama", saat: "Saat", dil: "Dil", baslangic: "Baslangic", varsayilan: "Varsayilan",
                           sifirla: "Sifirla", yardim: "Yardim", analiz: "Analiz", konum: "Konum", yuz: "YuzTanima", gezinti: "Gezinti", asistan: "Asistan", okul: "Okul" }
            var ad = harita[p.gorunen] || "Wifi"
            // AngoraOS Mobile: sistem tam görüntüyle, Angora Kurtarma'da güncellenir (docs/mobil.md §12)
            if (ad === "Guncelleme" && Sistem.durum.mobil === true) ad = "GuncellemeMobil"
            return "bolmeler/" + ad + ".qml"
        }
    }

    Iletisim { id: iletisim }
}
