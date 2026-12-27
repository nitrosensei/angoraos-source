import QtQuick
import Angora

// Ayarlar → Pil (dizüstü) / Güç (pilsiz bilgisayar). Pil takılıp çıkarılınca ya da UPS bağlanınca bölme kendini uyarlar.
// Yalnız gerçek veriler: okunamayan alanın satırı hiç görünmez.
Kaydirma {
    id: k
    readonly property var a: Sistem.ayarlar
    readonly property bool pilVar: Sistem.durum.pil >= 0
    readonly property var ups: Sistem.durum.ups || ({})
    readonly property bool upsVar: k.ups.pil !== undefined

    property string mod: Ayar.gucModu()
    property var modlar: Ayar.gucModlari()
    property var pil: ({})                 // Ayar.pilBilgi(): sağlık, döngü, üretici, model, kimya, şarj sınırı, geçmiş
    property string gucDugmesi: Ayar.gucDugmesi()
    property string kapak: Ayar.kapak()     // "" = kapak yok (masaüstü bilgisayar)
    property var wol: []
    property var hafif: Ayar.hafifBilgi()   // ram (MiB), onerilir (≤ 4 GB), sistem (zram/hizmet parçası açık mı)
    function oku() {
        k.pil = k.pilVar ? Ayar.pilBilgi() : ({})
        k.wol = Sistem.durum.ethernetVar === true ? Ayar.agdanUyandirma() : []
    }
    Component.onCompleted: oku()
    onPilVarChanged: oku()
    readonly property bool ethernetVar: Sistem.durum.ethernetVar === true
    onEthernetVarChanged: oku()
    Timer { interval: 60000; running: k.pilVar; repeat: true; onTriggered: k.pil = Ayar.pilBilgi() }   // geçmiş grafiği
    Connections { target: Ayar
        function onSonuc(t, b, m) {
            if (t === "sarj") { k.pil = Ayar.pilBilgi(); if (!b) iletisim.bilgi("Şarj sınırı değiştirilemedi", m) }
            else if (t === "kapak") { k.kapak = Ayar.kapak(); if (!b) iletisim.bilgi("Kapak ayarı değiştirilemedi", m) }
            else if (t === "gucdugmesi") { k.gucDugmesi = Ayar.gucDugmesi(); if (!b) iletisim.bilgi("Güç düğmesi ayarlanamadı", m) }
            else if (t === "wol") { k.wol = Ayar.agdanUyandirma(); if (!b) iletisim.bilgi("Ağdan uyandırma ayarlanamadı", m) }
            else if (t === "hafif") {
                k.hafif = Ayar.hafifBilgi()
                if (!b) iletisim.bilgi("Sistem ayarları değiştirilemedi",
                                       "Görünüm ve efekt ayarları uygulandı; bellek (zram) ve arka plan hizmeti ayarları için yönetici izni gerekiyor. " + m)
            }
        } }

    readonly property var modAdlari: ({ "power-saver": k.pilVar ? "Pil tasarrufu" : "Güç tasarrufu", "balanced": "Dengeli", "performance": "En iyi performans" })

    Column {
        width: parent.width; spacing: 18

        // ── Pil düzeyi ──
        Grup {
            visible: k.pilVar
            Item { width: parent.width; height: 90
                Row { x: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 16
                    Simge { kod: Sistem.durum.sarj ? Tema.i.pilSarj : Tema.i.pil; boyut: 48; color: Sistem.durum.pil <= 20 ? Tema.kirmizi : Tema.yesil; rotation: Sistem.durum.sarj ? 0 : 90 }
                    Column { anchors.verticalCenter: parent.verticalCenter
                        Text { text: "%" + Sistem.durum.pil; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 28; font.weight: Font.Bold }
                        Text { text: Sistem.durum.sarj ? (k.pil.sinir > 0 && k.pil.sinir < 100 && Sistem.durum.pil >= k.pil.sinir ? "Prize takılı, şarj %" + k.pil.sinir + "'de tutuluyor" : "Şarj oluyor")
                                                       : "Pil gücüyle çalışıyor"
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } } } }
        }

        // ── Son 24 saat şarj düzeyi (upower geçmişi) ──
        Grup {
            baslik: "Son 24 saat"
            visible: k.pilVar && (k.pil.gecmis || []).length >= 2
            Canvas {
                id: grafik
                width: parent.width; height: 140
                property var veri: k.pil.gecmis || []
                onVeriChanged: requestPaint()
                onWidthChanged: requestPaint()
                Connections { target: Tema; function onKoyuChanged() { grafik.requestPaint() } }
                onPaint: {
                    var c = getContext("2d"), w = width, h = height, sol = 40, sag = 12, ust = 12, alt = 24
                    c.reset()
                    c.font = "11px sans-serif"; c.fillStyle = Tema.metin3; c.strokeStyle = Tema.cizgi; c.lineWidth = 1
                    ;[0, 50, 100].forEach(function (y) {
                        var py = ust + (h - ust - alt) * (1 - y / 100)
                        c.beginPath(); c.moveTo(sol, py); c.lineTo(w - sag, py); c.stroke()
                        c.fillText("%" + y, 6, py + 4)
                    })
                    var son = Date.now() / 1000, bas = son - 86400
                    function px(t) { return sol + (w - sol - sag) * (t - bas) / 86400 }
                    function py(y) { return ust + (h - ust - alt) * (1 - y / 100) }
                    ;[24, 12, 0].forEach(function (s) {
                        var t = son - s * 3600, d = new Date(t * 1000)
                        c.fillText(s === 0 ? "Şimdi" : ("0" + d.getHours()).slice(-2) + ":00", Math.min(px(t) - 12, w - sag - 30), h - 6)
                    })
                    if (veri.length < 2) return
                    c.beginPath()
                    c.moveTo(px(veri[0][0]), py(veri[0][1]))
                    for (var i = 1; i < veri.length; i++) c.lineTo(px(veri[i][0]), py(veri[i][1]))
                    c.strokeStyle = Tema.yesil; c.lineWidth = 2; c.stroke()
                    c.lineTo(px(veri[veri.length - 1][0]), py(0)); c.lineTo(px(veri[0][0]), py(0)); c.closePath()
                    c.globalAlpha = 0.18; c.fillStyle = Tema.yesil; c.fill(); c.globalAlpha = 1
                }
            }
        }

        // ── Pil sağlığı ──
        Grup {
            baslik: "Pil sağlığı"
            visible: k.pilVar && (k.pil.saglik !== undefined || k.pil.dongu !== undefined || !!k.pil.model || !!k.pil.uretici || !!k.pil.kimya)
            altyazi: k.pil.saglik === undefined ? "" : k.pil.saglik >= 80
                     ? "Pil normal çalışıyor."
                     : "Pilin tutabildiği şarj yeni haline göre belirgin biçimde azaldı. Daha kısa sürede bitebilir; değiştirilmesi önerilir."
            Satir { visible: k.pil.saglik !== undefined; baslik: "Durum"
                    Text { text: k.pil.saglik >= 80 ? "Normal" : "Bakım önerilir"; color: k.pil.saglik >= 80 ? Tema.yesil : Tema.turuncu
                           font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold } }
            Satir { visible: k.pil.saglik !== undefined; baslik: "En yüksek kapasite"
                    aciklama: k.pil.kapasite !== undefined ? "Şu an tam doluyken " + String(k.pil.kapasite).replace(".", ",") + " Wh, yeniyken " + String(k.pil.tasarim).replace(".", ",") + " Wh" : "Yeni haline göre tutabildiği şarj"
                    Text { text: "%" + (k.pil.saglik || 0); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
            Satir { visible: k.pil.dongu !== undefined; baslik: "Şarj döngüsü"; aciklama: "Pilin toplamda kaç kez baştan sona dolduğu"
                    Text { text: String(k.pil.dongu || 0); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
            Satir { visible: !!k.pil.uretici || !!k.pil.model; baslik: "Pil"
                    Text { text: [k.pil.uretici || "", k.pil.model || ""].filter(function (x) { return x !== "" }).join(" "); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
            Satir { visible: !!k.pil.kimya; baslik: "Pil türü"; cizgi: false
                    Text { text: k.pil.kimya || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
        }

        // ── Şarj sınırı (yalnız destekleyen dizüstülerde) ──
        Grup {
            visible: k.pilVar && k.pil.sinir !== undefined
            Satir { simge: Tema.i.pilSarj; simgeRenk: Tema.yesil; baslik: "Şarjı %80'de durdur"; cizgi: false
                    aciklama: "Bilgisayar çoğunlukla prize takılıysa pilin ömrünü uzatır"
                    Anahtar { acik: k.pil.sinir > 0 && k.pil.sinir <= 80; onDegisti: (x) => Ayar.sarjSiniriAyarla(x) } }
        }

        // ── UPS (kesintisiz güç kaynağı) ──
        Grup {
            baslik: "Kesintisiz güç kaynağı"
            visible: k.upsVar
            Satir { simge: Tema.i.enerji; simgeRenk: k.ups.sarj ? Tema.yesil : Tema.turuncu
                    baslik: k.ups.sarj ? "Elektrikle çalışıyor" : "Elektrik kesik: güç kaynağından çalışıyor"
                    aciklama: !k.ups.sarj && k.ups.dakika > 0 ? "Yaklaşık " + k.ups.dakika + " dakika daha yeter" : ""
                    cizgi: false
                    Text { text: "%" + (k.ups.pil || 0); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
        }

        // ── Güç modu (yalnız bu bilgisayarda olan modlar) ──
        Grup {
            baslik: "Güç modu"
            visible: k.modlar.length > 1
            altyazi: k.pilVar ? "Pil ömrü ile hız arasında denge kurar." : "Elektrik tüketimi ile hız arasında denge kurar."
            Item { width: parent.width; height: 56
                Sekmeler { anchors.centerIn: parent; secenekler: k.modlar.map(function (m) { return k.modAdlari[m] })
                           secili: Math.max(0, k.modlar.indexOf(k.mod) < 0 ? k.modlar.indexOf("balanced") : k.modlar.indexOf(k.mod))
                           onSecildi: (i) => { Ayar.gucModuAyarla(k.modlar[i]); k.mod = k.modlar[i] } } }
        }

        // ── Hafif kip (angora/hafif.py): tek anahtar; düşük donanımda (≤ 4 GB RAM) önerilir ──
        Grup {
            baslik: "Hafif kip"
            altyazi: "Buzlu cam, gölgeler ve pencere efektleri kapanır; hareketler kısalır; sıkıştırılmış takas (zram) "
                     + "bellek kadar büyür ve isteğe bağlı arka plan işleri seyrekleşir. Bellek boyutu ayarı yeniden başlatınca geçerli olur."
            Satir { simge: Tema.i.enerji; simgeRenk: "#30D158"; baslik: "Hafif kip"; cizgi: false
                    aciklama: k.hafif.ram > 0 ? "Bu bilgisayarda " + (Math.round(k.hafif.ram / 102.4) / 10).toString().replace(".", ",") + " GB bellek var"
                                                + (k.hafif.onerilir ? " — önerilir" : "") : ""
                    Anahtar { acik: k.a.hafif_kip === true
                              onDegisti: (x) => { Sistem.ayarla("hafif_kip", x); Ayar.hafifKipAyarla(x) } } }
        }

        Grup {
            baslik: "Ekran ve uyku"
            Satir { baslik: "Ekranı kapat"
                    Secici { width: 170; property var degerler: [60, 120, 300, 600, 900, 1800, 0]
                             secenekler: ["1 dakika sonra", "2 dakika sonra", "5 dakika sonra", "10 dakika sonra", "15 dakika sonra", "30 dakika sonra", "Hiçbir zaman"]
                             currentIndex: Math.max(0, degerler.indexOf(a.ekran_kapanma === undefined ? 600 : a.ekran_kapanma))
                             onActivated: (i) => Sistem.ayarla("ekran_kapanma", degerler[i]) } }
            Satir { baslik: "Uyku"; cizgi: k.gucDugmesi !== "" || k.kapak !== ""
                    Secici { width: 170; property var degerler: [900, 1800, 3600, 0]
                             secenekler: ["15 dakika sonra", "30 dakika sonra", "1 saat sonra", "Hiçbir zaman"]
                             currentIndex: Math.max(0, degerler.indexOf(a.uyku === undefined ? 1800 : a.uyku))
                             onActivated: (i) => Sistem.ayarla("uyku", degerler[i]) } }
            Satir { visible: k.kapak !== ""; baslik: "Kapak kapanınca"; cizgi: k.gucDugmesi !== ""
                    aciklama: "Harici ekrana bağlıyken kapak kapansa da çalışmaya devam eder"
                    Secici { width: 170; property var degerler: ["suspend", "lock", "ignore", "poweroff"]
                             secenekler: ["Uyut", "Ekranı kilitle", "Hiçbir şey yapma", "Kapat"]
                             currentIndex: Math.max(0, degerler.indexOf(k.kapak))
                             onActivated: (i) => Ayar.kapakAyarla(degerler[i]) } }
            Satir { visible: k.gucDugmesi !== ""; baslik: "Güç düğmesine basınca"; aciklama: "Basılı tutmak her zaman kapatır"; cizgi: false
                    Secici { width: 170; property var degerler: ["suspend", "poweroff", "ignore"]
                             secenekler: ["Uyut", "Kapat", "Hiçbir şey yapma"]
                             currentIndex: Math.max(0, degerler.indexOf(k.gucDugmesi))
                             onActivated: (i) => Ayar.gucDugmesiAyarla(degerler[i]) } }
        }

        // ── Ağdan uyandırma (Wake-on-LAN): yalnız destekleyen kablolu kart varsa ──
        Grup {
            visible: k.wol.length > 0
            Repeater {
                model: k.wol
                Satir { required property var modelData; required property int index
                        simge: Tema.i.ethernet; baslik: "Ağdan uyandırma" + (k.wol.length > 1 ? " (" + modelData.arabirim + ")" : "")
                        aciklama: "Aynı ağdaki başka bir aygıt bu bilgisayarı uykudan uyandırabilir"
                        cizgi: index < k.wol.length - 1
                        Anahtar { acik: modelData.acik; onDegisti: (x) => Ayar.agdanUyandirmaAyarla(modelData.baglanti, x) } }
            }
        }

        Grup {
            baslik: "Bağlı cihazlar"
            visible: (Sistem.durum.cihazlar || []).length > 0
            Repeater { model: Sistem.durum.cihazlar || []
                Satir { required property var modelData; baslik: modelData.ad
                        Text { text: "%" + modelData.pil; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } } }
        }
    }
}
