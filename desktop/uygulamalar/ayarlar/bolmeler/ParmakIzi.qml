import QtQuick
import Angora

// Parmak İzi ve Şifre (macOS "Touch ID ve Parola"): kayıtlı parmaklar, parmak ekle/sil/adlandır,
// parmak izinin nerede kullanılacağı ve şifre değiştirme. Okuyucu yoksa yalnız şifre bölümü ve bilgi görünür.
Item {
    id: k
    // Kayıt penceresi
    property bool kayitAcik: false
    property int secim: 0
    property string kayitParmak: ""
    property int gecen: 0
    property bool tamam: false
    property bool hataVar: false
    property string yonerge: ""
    property string alt: ""
    property string duzenlenen: ""        // adı değiştirilen parmak
    readonly property int sayi: Parmak.parmaklar.length

    Component.onCompleted: Parmak.denetle()      // bölme açılınca yeniden bak (okuyucu sonradan takılmış olabilir)

    function kayitPenceresi() {
        secim = 0; gecen = 0; tamam = false; hataVar = false; kayitParmak = ""
        yonerge = "Hangi parmağınızı ekleyeceğinizi seçin"; alt = ""
        kayitAcik = true
    }
    function basla() {
        var bos = Parmak.bosParmaklar
        if (!bos.length) return
        kayitParmak = bos[Math.max(0, Math.min(secim, bos.length - 1))].kimlik
        gecen = 0; tamam = false; hataVar = false
        yonerge = "Okuyucu hazırlanıyor…"; alt = ""
        Parmak.kaydet(kayitParmak)
    }
    function kapat() { if (Parmak.kayitta) Parmak.kayitIptal(); kayitAcik = false }

    Connections { target: Parmak
        function onKayitBasladi(m) {
            k.yonerge = m
            k.alt = Parmak.kaydirmali ? "Parmağınızı her seferinde aynı hızda, baştan sona kaydırın."
                                      : "Her dokunuşta parmağınızı biraz oynatın ki farklı bölümleri de okunsun."
        }
        function onKayitOlayi(o) {
            k.gecen = o.gecen
            if (o.bitti) return
            k.yonerge = o.ileti
            if (o.sonuc === "enroll-stage-passed") gorsel.dokundu(); else gorsel.salla()
        }
        function onKayitBitti(ok, m) {
            if (ok) { k.tamam = true; k.yonerge = "Parmak izi eklendi"
                      k.alt = "Kilidi açarken ve yönetici işlemlerinde bu parmağı kullanabilirsiniz." }
            else if (m) { k.hataVar = true; k.yonerge = "Parmak izi eklenemedi"; k.alt = m; gorsel.salla() }
            else k.kayitAcik = false
        }
        function onSilindi(ok, m) { if (!ok) iletisim.bilgi("Parmak izi silinemedi", m) }
        function onDurumDegisti() { yonAnahtar.acik = Parmak.yoneticiAcik }
    }
    Connections { target: Sistem
        function onIslemBitti(t, b, m) { if (t === "parola") iletisim.bilgi(b ? "Şifre değiştirildi" : "Şifre değiştirilemedi", m) } }

    Kaydirma {
        anchors.fill: parent
        Column {
            width: parent.width; spacing: 18

            // Başlık
            Column {
                width: parent.width; spacing: 6
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 64; height: 64; radius: 16; color: "#FF375F"
                    Simge { anchors.centerIn: parent; kod: Parmak.okuyucu ? Tema.i.parmakIzi : Tema.i.kilit; boyut: 38; color: "white" }
                }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: Parmak.okuyucu ? "Parmak İzi ve Şifre" : "Şifre"
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                       visible: Parmak.okuyucu
                       text: "Şifreniz yerine parmak izinizle bilgisayarın kilidini açabilir ve yönetici işlemlerini onaylayabilirsiniz."
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            }

            Text { visible: !Parmak.hazir; anchors.horizontalCenter: parent.horizontalCenter; text: "Parmak izi okuyucu aranıyor…"
                   color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 13 }

            // Okuyucu yok
            Grup {
                visible: Parmak.hazir && !Parmak.okuyucu
                altyazi: Parmak.desteksiz
                         ? "Bilgisayarınızda bir parmak izi okuyucu var ama bu model henüz desteklenmiyor. Okuyucu kimliği: " + Parmak.desteksiz
                         : "Parmak izi okuyucusu olan bir bilgisayarda ya da USB parmak izi okuyucu takıldığında burada ayarlanır."
                Satir { simge: Tema.i.parmakIziYok; simgeRenk: Tema.gri; cizgi: false
                        baslik: Parmak.desteksiz ? "Parmak izi okuyucu desteklenmiyor" : "Bu bilgisayarda parmak izi okuyucu yok" }
            }

            // Kayıtlı parmaklar
            Grup {
                visible: Parmak.okuyucu
                baslik: "Parmak izleri"
                altyazi: "En çok " + Parmak.enCok + " parmak izi ekleyebilirsiniz. Parmak izleriniz bu bilgisayardan dışarı gönderilmez."
                Satir { visible: k.sayi === 0; baslik: "Henüz parmak izi eklenmedi"; simge: Tema.i.parmakIzi; simgeRenk: Tema.gri }
                Repeater {
                    model: Parmak.parmaklar
                    Satir {
                        required property var modelData
                        simge: Tema.i.parmakIzi; simgeRenk: "#FF375F"
                        baslik: k.duzenlenen === modelData.kimlik ? "" : modelData.ad
                        aciklama: k.duzenlenen !== modelData.kimlik && modelData.ad !== modelData.varsayilanAd ? modelData.varsayilanAd : ""
                        Alan {
                            id: adAlani
                            visible: k.duzenlenen === modelData.kimlik
                            width: 200; placeholderText: modelData.varsayilanAd
                            onVisibleChanged: if (visible) { text = modelData.ad; forceActiveFocus(); selectAll() }
                            onAccepted: { Parmak.adDegistir(modelData.kimlik, text); k.duzenlenen = "" }
                            Keys.onEscapePressed: k.duzenlenen = ""
                        }
                        Dugme { visible: k.duzenlenen === modelData.kimlik; yazi: "Kaydet"; birincil: true
                                onTiklandi: { Parmak.adDegistir(modelData.kimlik, adAlani.text); k.duzenlenen = "" } }
                        Dugme { visible: k.duzenlenen !== modelData.kimlik; yazi: "Adını Değiştir"; onTiklandi: k.duzenlenen = modelData.kimlik }
                        Dugme { visible: k.duzenlenen !== modelData.kimlik; yazi: "Sil"; tehlike: true; etkin: !Parmak.kayitta
                                onTiklandi: { var p = modelData.kimlik
                                              iletisim.soru("“" + modelData.ad + "” silinsin mi?", "Bu parmakla artık kilit açılamaz ve yönetici işlemleri onaylanamaz.", "Sil",
                                                            function () { Parmak.sil(p) }, { tehlike: true }) } }
                    }
                }
                Satir {
                    cizgi: false
                    baslik: k.sayi >= Parmak.enCok ? "En çok " + Parmak.enCok + " parmak izi eklenebilir" : ""
                    Dugme { simge: Tema.i.arti; yazi: "Parmak İzi Ekle…"; etkin: k.sayi < Parmak.enCok && !Parmak.kayitta; onTiklandi: k.kayitPenceresi() }
                }
            }

            // Kullanım
            Grup {
                visible: Parmak.okuyucu
                baslik: "Parmak izini şunlar için kullan"
                altyazi: "Bilgisayar açıldığında ilk girişte şifreniz istenir: kayıtlı şifrelerinizi tutan anahtarlık yalnız şifreyle açılabilir. "
                         + "Sonraki kilit açmalarda parmak izinizi kullanabilirsiniz. Parmak izi tanınmazsa her zaman şifrenizi girebilirsiniz."
                Satir { simge: Tema.i.kilit; simgeRenk: "#0A84FF"; baslik: "Kilit ekranını açma"
                        aciklama: k.sayi ? "Kilitliyken parmağınızı okuyucuya koymanız yeter" : "Önce bir parmak izi ekleyin"
                        Anahtar { acik: Sistem.ayarlar.parmakKilit !== false; etkin: k.sayi > 0; onDegisti: (x) => Sistem.ayarla("parmakKilit", x) } }
                Satir { simge: Tema.i.kalkan; simgeRenk: "#FF9F0A"; baslik: "Yönetici onayı"; cizgi: false
                        aciklama: k.sayi ? "Uygulama yükleme, sistem ayarları ve terminalde sudo" : "Önce bir parmak izi ekleyin"
                        Anahtar { id: yonAnahtar; acik: Parmak.yoneticiAcik; etkin: k.sayi > 0 || Parmak.yoneticiAcik
                                  onDegisti: (x) => Parmak.yoneticiAyarla(x) } }
            }

            // Şifre
            Grup {
                baslik: "Şifre"
                altyazi: "Giriş ekranında, kilit ekranında ve yönetici işlemlerinde bu şifre kullanılır."
                Satir { simge: Tema.i.kilit; simgeRenk: Tema.gri; baslik: "Giriş şifresi"; cizgi: false
                        Dugme { yazi: "Şifreyi Değiştir…"
                                onTiklandi: iletisim.soru("Mevcut şifre", "", "Devam", function (eski) {
                                    iletisim.soru("Yeni şifre", "En az 8 karakter önerilir.", "Değiştir", function (yeni) { Sistem.parolaDegistir(eski, yeni) },
                                                  { alan: true, parola: true }) }, { alan: true, parola: true }) } }
            }
        }
    }

    // ── Parmak izi ekleme penceresi ─────────────────────────────
    Rectangle {
        anchors.fill: parent
        visible: opacity > 0; opacity: k.kayitAcik ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        color: "#59000000"
        MouseArea { anchors.fill: parent; hoverEnabled: true; onClicked: {} }
        focus: k.kayitAcik
        Keys.onEscapePressed: k.kapat()

        Rectangle {
            anchors.centerIn: parent
            width: 400; height: kart.implicitHeight + 48; radius: 14
            color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi
            scale: k.kayitAcik ? 1 : 0.94
            Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Column {
                id: kart
                x: 24; y: 24; width: parent.width - 48; spacing: 14
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Parmak İzi Ekle"; color: Tema.metin
                       font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold }
                ParmakIzi {
                    id: gorsel
                    anchors.horizontalCenter: parent.horizontalCenter
                    boyut: 160
                    ilerleme: Parmak.asamaSayisi > 0 ? Math.min(1, k.gecen / Parmak.asamaSayisi) : 0
                    belirsiz: Parmak.kayitta && Parmak.asamaSayisi <= 0
                    bekliyor: Parmak.kayitta
                    tamam: k.tamam
                }
                Secici {
                    anchors.horizontalCenter: parent.horizontalCenter; width: 240
                    visible: !Parmak.kayitta && !k.tamam && !k.hataVar
                    secenekler: Parmak.bosParmaklar
                    currentIndex: k.secim
                    onActivated: (i) => k.secim = i
                }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: k.yonerge
                       color: k.hataVar ? Tema.kirmizi : Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; visible: text !== ""; text: k.alt
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
                    Dugme { visible: !k.tamam; yazi: "Vazgeç"; onTiklandi: k.kapat() }
                    Dugme { visible: !Parmak.kayitta && !k.tamam; birincil: true; yazi: k.hataVar ? "Yeniden Dene" : "Başla"
                            etkin: Parmak.bosParmaklar.length > 0; onTiklandi: k.basla() }
                    Dugme { visible: k.tamam && k.sayi < Parmak.enCok; yazi: "Başka Parmak Ekle"; onTiklandi: k.kayitPenceresi() }
                    Dugme { visible: k.tamam; birincil: true; yazi: "Bitti"; onTiklandi: k.kayitAcik = false }
                }
            }
        }
    }
}
