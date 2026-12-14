import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// "Bilgisayarınız bir sorun nedeniyle yeniden başlatıldı." (macOS'taki yeniden başlatma bildirimi gibi)
// angora-panik açar; tek argüman JSON: { tur, kod, neden, zaman, cekirdek, modul, metin, analiz }.
// tur "kabuk": masaüstü kısa sürede art arda çöktü uyarısı (çekirdek ayrıntısı yok).
Pencere {
    id: p
    readonly property var v: {
        try { return JSON.parse(Uyg.argumanlar.length ? Uyg.argumanlar[0] : "{}") } catch (e) { return ({}) }
    }
    // "kabuk": masaüstü art arda çöktü (oturum sürüyor) · "oturum": önceki oturum KWin çökmesiyle kapandı
    readonly property bool kabukKipi: v.tur === "kabuk" || v.tur === "oturum"
    readonly property bool tr: Qt.locale().name.indexOf("tr") === 0 || Qt.locale().name.indexOf("az") === 0
    function t(a, b) { return tr ? a : b }
    property bool acik: v.ayrintili === true      // deneme/ekran görüntüsü için açık başlatılabilir
    property bool kopyalandi: false

    title: t("Sorun Raporu", "Problem Report")
    baslikGoster: false
    ustYukseklik: 40
    kapatKisayolu: true
    kayitAdi: ""          // iletişim penceresi: boyut ve konum hatırlanmaz (ayrıntılar açık/kapalı boyu değişir)
    width: 540
    // Kapalıyken yükseklik içeriğe göre (sabit, boyutlandırılamaz); Ayrıntılar açılınca büyür ve boyutlandırılabilir
    readonly property int kapaliBoy: Math.ceil(ozet.height) + ustYukseklik + 22 + 26
    height: acik ? 600 : kapaliBoy
    minimumWidth: 540; maximumWidth: acik ? 1200 : 540
    minimumHeight: acik ? 460 : kapaliBoy; maximumHeight: acik ? 1400 : kapaliBoy

    readonly property string baslik: v.tur === "oturum"
        ? t("Oturumunuz bir sorun nedeniyle kapandı.", "Your session closed because of a problem.")
        : v.tur === "kabuk"
        ? t("Masaüstü art arda sorun yaşadı.", "The desktop ran into a problem several times.")
        : t("Bilgisayarınız bir sorun nedeniyle yeniden başlatıldı.", "Your computer was restarted because of a problem.")
    readonly property string aciklama: v.tur === "oturum"
        ? t("Ekran yönetimi beklenmedik biçimde durdu ve açık uygulamalar kapandı. Kaydedilmemiş bir çalışmanız varsa ilgili uygulamayı açıp kontrol edin.",
            "The display manager stopped unexpectedly and open apps were closed. If you had unsaved work, open the app and check it.")
        : v.tur === "kabuk"
        ? t("Masaüstü kısa sürede birkaç kez kapandı ve her seferinde kendiliğinden yeniden açıldı. Açık uygulamalarınız çalışmaya devam ediyor. Sorun sürerse bilgisayarı yeniden başlatın.",
            "The desktop closed several times in a short period and reopened automatically each time. Your open apps are still running. If this keeps happening, restart your computer.")
        : t("Bilgisayarınız beklenmeyen bir hatayla karşılaştı ve güvenle yeniden başlatıldı. Kaydedilmemiş bir çalışmanız varsa ilgili uygulamayı açıp kontrol edin.",
            "Your computer ran into an unexpected error and was safely restarted. If you had unsaved work, open the app and check it.")

    function ozetMetni() {
        var tur = {
            sysrq: t("Sorun klavyeden (SysRq) bilerek tetiklendi.", "The problem was triggered on purpose from the keyboard (SysRq)."),
            kok_disk: t("Sistem diski açılışta bulunamadı ya da okunamadı.", "The system disk could not be found or read during startup."),
            init: t("Sistemin temel süreci beklenmedik biçimde kapandı.", "A core system process closed unexpectedly."),
            bellek: t("Bilgisayarın belleği tükendi.", "The computer ran out of memory."),
            kilitlenme: t("Sistem uzun süre yanıt vermedi.", "The system stopped responding for too long."),
            donanim: t("İşlemci ya da bellek donanımı bir hata bildirdi.", "The processor or memory hardware reported an error."),
            surucu: t("Bir donanım sürücüsünde hata oluştu.", "An error occurred in a hardware driver."),
            genel: t("Sistem çekirdeği beklenmeyen bir hatayla durdu.", "The system kernel stopped because of an unexpected error.")
        }
        return tur[v.tur] || tur.genel
    }
    function zamanMetni() {
        if (!v.zaman) return ""
        var d = new Date(v.zaman)
        return isNaN(d) ? "" : d.toLocaleString(Qt.locale(), tr ? "d MMMM yyyy HH:mm" : "MMMM d, yyyy HH:mm")
    }
    function teknik() {
        var s = []
        s.push((tr ? "Hata kodu: " : "Error code: ") + (v.kod || "—"))
        if (v.neden) s.push((tr ? "Neden: " : "Reason: ") + v.neden)
        if (v.modul) s.push((tr ? "Sürücü: " : "Driver: ") + v.modul)
        if (v.cekirdek) s.push((tr ? "Çekirdek: " : "Kernel: ") + v.cekirdek)
        if (zamanMetni()) s.push((tr ? "Zaman: " : "Time: ") + zamanMetni())
        return s.join("\n") + (v.metin ? "\n\n" + v.metin : "")
    }

    Item {
        anchors.fill: parent

        Column {
            id: ozet
            x: 28; y: 22; width: parent.width - 56
            spacing: 18

            Row {
                width: parent.width
                spacing: 18
                Image {
                    width: 56; height: 56; sourceSize.width: 112; sourceSize.height: 112
                    source: Sistem.kaynak("angora-simge.svg")
                }
                Column {
                    width: parent.width - 74
                    spacing: 8
                    Text {
                        width: parent.width; wrapMode: Text.WordWrap
                        text: p.baslik
                        color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.DemiBold
                    }
                    Text {
                        width: parent.width; wrapMode: Text.WordWrap; lineHeight: 1.15
                        text: p.aciklama
                        color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12.5)
                    }
                    Text {
                        width: parent.width; wrapMode: Text.WordWrap; lineHeight: 1.15
                        visible: !p.kabukKipi
                        text: p.v.analiz
                            ? t("Analiz ve İyileştirmeler açık: bu sorunun teknik özeti, adınız ve dosyalarınız olmadan AngoraOS'a gönderilecek.",
                                "Analytics & Improvements is on: a technical summary of this problem will be sent to AngoraOS without your name or files.")
                            : t("Sorun raporu yalnız bu bilgisayarda tutulur, hiçbir yere gönderilmez.",
                                "The problem report stays on this computer and is not sent anywhere.")
                        color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(11.5)
                    }
                }
            }

            Row {
                anchors.right: parent.right
                spacing: 10
                Dugme {
                    visible: !p.kabukKipi
                    yazi: p.acik ? t("Ayrıntıları Gizle", "Hide Details") : t("Ayrıntılar", "Details")
                    onTiklandi: p.acik = !p.acik
                }
                Dugme {
                    id: tamam
                    yazi: t("Tamam", "OK"); birincil: true
                    focus: true
                    onTiklandi: Uyg.cik()
                }
            }
        }

        // Ayrıntılar: sade özet + teknik metin (kopyalanabilir)
        Column {
            visible: p.acik
            opacity: p.acik ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
            x: 28; width: parent.width - 56
            anchors.top: ozet.bottom; anchors.topMargin: 20
            anchors.bottom: parent.bottom; anchors.bottomMargin: 22
            spacing: 12

            Rectangle {
                width: parent.width; height: ozetIc.implicitHeight + 24
                radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
                Column {
                    id: ozetIc
                    x: 14; y: 12; width: parent.width - 28
                    spacing: 4
                    Text { width: parent.width; wrapMode: Text.WordWrap; text: p.ozetMetni()
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.Medium }
                    Text { width: parent.width; wrapMode: Text.WordWrap
                           visible: !!p.v.modul
                           text: t("Sorun büyük olasılıkla şu sürücüdeydi: ", "The problem most likely was in this driver: ") + (p.v.modul || "")
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                    Text { width: parent.width; wrapMode: Text.WordWrap
                           text: [p.zamanMetni(), (p.tr ? "Hata kodu " : "Error code ") + (p.v.kod || "—")].filter(function (x) { return x }).join("  ·  ")
                           color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(11.5) }
                }
            }

            Rectangle {
                width: parent.width
                height: parent.height - y - kopyaSatir.height - 12
                radius: 10; color: Tema.koyu ? "#161618" : "#FAFAFC"; border.color: Tema.cizgi
                C.ScrollView {
                    anchors.fill: parent; anchors.margins: 1
                    clip: true
                    C.TextArea {
                        readOnly: true; selectByMouse: true
                        wrapMode: Text.WrapAnywhere
                        text: p.teknik()
                        color: Tema.metin2; selectionColor: Tema.secim
                        font.family: Tema.mono; font.pixelSize: Tema.yz(11)
                        padding: 12
                        background: null
                    }
                }
            }

            Item {
                id: kopyaSatir
                width: parent.width; height: kopya.height
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: p.kopyalandi
                    text: t("Panoya kopyalandı", "Copied to clipboard")
                    color: Tema.yesil; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                }
                Dugme {
                    id: kopya
                    anchors.right: parent.right
                    yazi: t("Teknik Metni Kopyala", "Copy Technical Text")
                    simge: Tema.i.kopyala
                    onTiklandi: { Sistem.panoyaYaz(p.teknik()); p.kopyalandi = true; kopyaZaman.restart() }
                }
                Timer { id: kopyaZaman; interval: 2500; onTriggered: p.kopyalandi = false }
            }
        }
    }
    Shortcut { sequence: "Escape"; onActivated: Uyg.cik() }
    onClosing: Uyg.cik()
}
