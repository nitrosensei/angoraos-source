import QtQuick
import QtQuick.Window
import QtQuick.Dialogs
import QtCore
import QtWebEngine
import Angora

// WhatsApp: resmi WhatsApp Web (web.whatsapp.com) sisteme oturan bir pencerede. Oturum kalıcı profilde
// (~/.local/share/angora/whatsapp) durur; QR kodu bir kez okutulur. Bildirimler, Dock rozeti, indirmeler ve
// girişte başlatma 'WhatsApp' arka ucundadır (angora/whatsapp_arka.py). Kapatınca (tercihe göre) arka planda sürer.
Pencere {
    id: p
    title: "WhatsApp"
    width: 1120; height: 740
    minimumWidth: 760; minimumHeight: 520
    ustYukseklik: 40
    readonly property string web: "https://web.whatsapp.com/"
    readonly property bool arkaBasla: (Uyg.argumanlar || []).indexOf("--arka") >= 0
    visible: !arkaBasla
    property int okunmamis: 0
    property bool yuklendi: false        // ilk sayfa yüklendi mi (yükleniyor ekranı)
    property bool cevrimdisi: false      // "Bağlantı yok" ekranı
    property bool aramaAcik: false

    Settings {
        id: tercih
        category: "whatsapp"
        property bool arkaPlan: true
        property real yakinlik: 1.0
        property string izinler: "{}"    // { "mikrofon": "izin", "kamera": …, "ikisi": … }; eski sürümün yanlış yazdığı "red" okunmaz
    }
    Component.onCompleted: {
        p.temaKur(Tema.koyu)
        WhatsApp.arkaPlanAyarla(tercih.arkaPlan)
        var ilk = ""
        for (var i = 0; i < (Uyg.argumanlar || []).length; i++) { ilk = WhatsApp.adres(Uyg.argumanlar[i]) || ilk }
        w.url = ilk || p.web
    }
    // Arka planda başlarken (girişte) Pencere'nin büyütülmüş açma isteği pencereyi göstermesin
    Timer { interval: 60; running: p.arkaBasla; onTriggered: p.hide() }

    function goster() {
        if (!p.visible) p.show()
        if (p.visibility === Window.Minimized) p.showNormal()
        p.raise(); p.requestActivate()
        Sistem.kendiniOneGetir()
    }
    onClosing: (olay) => { if (tercih.arkaPlan) { olay.accepted = false; p.hide() } }
    Connections {
        target: Uyg
        function onIstendi(a) {
            p.goster()
            for (var i = 0; i < a.length; i++) { var u = WhatsApp.adres(a[i]); if (u) w.url = u }
        }
    }
    Connections { target: WhatsApp; function onGoster() { p.goster() } }
    Connections { target: WhatsApp.profil; function onDownloadRequested(istek) { WhatsApp.indir(istek) } }

    // ── Yakınlaştırma ve arama ───────────────────────────────────
    function yakinlas(d) { tercih.yakinlik = d === 0 ? 1.0 : Math.max(0.5, Math.min(2.0, Math.round((tercih.yakinlik + d) * 10) / 10)) }
    function aramaAc() { p.aramaAcik = true; aramaAlan.forceActiveFocus(); aramaAlan.selectAll() }
    function aramaKapat() { p.aramaAcik = false; aramaAlan.text = ""; w.findText(""); w.forceActiveFocus() }
    Shortcut { sequences: ["Ctrl+F"]; onActivated: p.aramaAc() }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; onActivated: p.yakinlas(0.1) }
    Shortcut { sequences: ["Ctrl+-"]; onActivated: p.yakinlas(-0.1) }
    Shortcut { sequences: ["Ctrl+0"]; onActivated: p.yakinlas(0) }
    Shortcut { sequences: ["Ctrl+R", "F5"]; onActivated: w.reload() }
    Shortcut { sequences: ["Ctrl+Q"]; onActivated: WhatsApp.cik() }

    // ── Tema: WhatsApp Web'in kendi koyu/açık teması sistemle aynı ─
    // Belge oluşurken (WhatsApp kodundan önce) çalışan betik localStorage tema tercihini yazar; açıkken anında uygulanır.
    // Giriş (QR) ekranı tarayıcının prefers-color-scheme'ine bakar: platform teması destekliyorsa o da ayarlanır.
    function temaKur(koyu) {
        WhatsApp.renkSemasi(koyu)
        var u = w.userScripts, eski = u.find("angora-tema")
        for (var i = 0; i < eski.length; i++) u.remove(eski[i])
        var s = WebEngine.script()
        s.name = "angora-tema"
        s.sourceCode = WhatsApp.temaBetigi(koyu)
        s.injectionPoint = WebEngineScript.DocumentCreation
        s.worldId = WebEngineScript.MainWorld
        s.runsOnSubFrames = false
        u.insert(s)
    }
    Connections { target: Tema; function onKoyuChanged() { p.temaKur(Tema.koyu); w.runJavaScript(WhatsApp.temaBetigi(Tema.koyu)) } }

    // ── Mikrofon / kamera izni (Türkçe sor, kalıcı hatırla) ──────
    property var bekleyenIzin: null
    property bool izinVerildi: false
    property var oturumRed: ({})          // ret yalnız bu oturumda geçerli: uygulama yeniden açılınca bir daha sorulur
    function izinKarari(tur) { try { return JSON.parse(tercih.izinler)[tur] || "" } catch (e) { return "" } }
    function izinKaydet(tur, karar) {
        var m = {}
        try { m = JSON.parse(tercih.izinler) } catch (e) {}
        m[tur] = karar; tercih.izinler = JSON.stringify(m)
    }
    function izinIste(izin) {
        var T = WebEnginePermission.PermissionType
        var tur = izin.permissionType === T.MediaAudioCapture ? "mikrofon"
                : izin.permissionType === T.MediaVideoCapture ? "kamera" : "ikisi"
        var karar = izinKarari(tur)
        if (karar === "izin") { izin.grant(); return }
        if (p.oturumRed[tur]) { izin.deny(); return }
        p.goster()
        p.bekleyenIzin = { izin: izin, tur: tur }
        p.izinVerildi = false
        var ne = tur === "mikrofon" ? "mikrofonunuzu" : tur === "kamera" ? "kameranızı" : "mikrofonunuzu ve kameranızı"
        iletisim.iptalYazisi = "İzin Verme"
        iletisim.soru("WhatsApp " + ne + " kullanmak istiyor",
                      "Sesli ve görüntülü aramalar ile sesli mesajlar için gerekir. İzin verirseniz hatırlanır; "
                      + "WhatsApp menüsündeki \"İzinleri Sıfırla\" ile değiştirebilirsiniz.",
                      "İzin Ver", function () {
                          p.izinVerildi = true
                          p.izinKaydet(tur, "izin")
                          izin.grant()
                      })
    }
    Connections {
        target: iletisim
        function onClosed() {
            iletisim.iptalYazisi = "Vazgeç"
            var b = p.bekleyenIzin
            p.bekleyenIzin = null
            // Pencere, "İzin Ver" işlevinden önce kapanır; ret kararı o işlev çalıştıktan sonra verilir
            if (b) Qt.callLater(function () { if (!p.izinVerildi) { p.oturumRed[b.tur] = true; b.izin.deny() } })
        }
    }

    // ── Menü çubuğu ve tercih menüsü ─────────────────────────────
    function tercihOgeleri() {
        return [
            { yazi: "Girişte Başlat", tik: WhatsApp.giristeBaslat, eylem: function () { WhatsApp.giristeBaslatAyarla(!WhatsApp.giristeBaslat) } },
            { yazi: "Kapatınca Arka Planda Çalış", tik: tercih.arkaPlan,
              eylem: function () { tercih.arkaPlan = !tercih.arkaPlan; WhatsApp.arkaPlanAyarla(tercih.arkaPlan) } },
            { ayrac: true },
            { yazi: "Mikrofon ve Kamera İzinlerini Sıfırla", eylem: function () { tercih.izinler = "{}"; p.oturumRed = {} } },
            { yazi: "İndirilenler Klasörünü Aç", eylem: function () { WhatsApp.indirmeleriAc() } },
            { ayrac: true },
            { yazi: "WhatsApp'tan Çık", kisayol: "Ctrl+Q", eylem: function () { WhatsApp.cik() } }
        ]
    }
    menuler: [
        { baslik: "WhatsApp", ogeler: p.tercihOgeleri() },
        { baslik: "Düzen", ogeler: [
            { yazi: "Geri Al", kisayol: "Ctrl+Z", eylem: function () { w.triggerWebAction(WebEngineView.Undo) } },
            { yazi: "Yinele", kisayol: "Ctrl+Shift+Z", eylem: function () { w.triggerWebAction(WebEngineView.Redo) } },
            { ayrac: true },
            { yazi: "Kes", kisayol: "Ctrl+X", eylem: function () { w.triggerWebAction(WebEngineView.Cut) } },
            { yazi: "Kopyala", kisayol: "Ctrl+C", eylem: function () { w.triggerWebAction(WebEngineView.Copy) } },
            { yazi: "Yapıştır", kisayol: "Ctrl+V", eylem: function () { w.triggerWebAction(WebEngineView.Paste) } },
            { yazi: "Tümünü Seç", kisayol: "Ctrl+A", eylem: function () { w.triggerWebAction(WebEngineView.SelectAll) } },
            { ayrac: true },
            { yazi: "Bul…", kisayol: "Ctrl+F", eylem: function () { p.aramaAc() } } ] },
        { baslik: "Görünüm", ogeler: [
            { yazi: "Yakınlaştır", kisayol: "Ctrl++", eylem: function () { p.yakinlas(0.1) } },
            { yazi: "Uzaklaştır", kisayol: "Ctrl+-", eylem: function () { p.yakinlas(-0.1) } },
            { yazi: "Gerçek Boyut", kisayol: "Ctrl+0", devre: tercih.yakinlik === 1.0, eylem: function () { p.yakinlas(0) } },
            { ayrac: true },
            { yazi: "Yeniden Yükle", kisayol: "Ctrl+R", eylem: function () { w.reload() } } ] }
    ]

    araclar: [
        Text {
            visible: tercih.yakinlik !== 1.0
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            text: "%" + Math.round(tercih.yakinlik * 100)
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
            MouseArea { anchors.fill: parent; onClicked: p.yakinlas(0) }
        },
        SimgeDugme { kod: Tema.i.ara; ipucu: "Sohbette bul (Ctrl+F)"; secili: p.aramaAcik; onTiklandi: p.aramaAcik ? p.aramaKapat() : p.aramaAc() },
        SimgeDugme {
            id: tercihDugme
            kod: Tema.i.ayar; ipucu: "Tercihler"
            onTiklandi: { var n = tercihDugme.mapToItem(icerikKok, 0, tercihDugme.height + 4); menu.goster(n.x - 200, Math.max(4, n.y), p.tercihOgeleri()) }
        }
    ]

    Item {
        id: icerikKok
        anchors.fill: parent

        WebEngineView {
            id: w
            anchors.fill: parent
            profile: WhatsApp.profil
            backgroundColor: Tema.zemin
            zoomFactor: tercih.yakinlik
            settings.playbackRequiresUserGesture: false
            settings.javascriptCanAccessClipboard: true
            settings.javascriptCanPaste: true
            settings.screenCaptureEnabled: true
            settings.focusOnNavigationEnabled: true

            // Okunmamış sohbet sayısı başlıktan: "(3) WhatsApp" → Dock rozeti
            onTitleChanged: {
                var m = /^\((\d+)\)/.exec(title || "")
                p.okunmamis = m ? Number(m[1]) : 0
                WhatsApp.rozet(p.okunmamis)
            }
            onLoadingChanged: (bilgi) => {
                if (bilgi.status === WebEngineLoadingInfo.LoadSucceededStatus) {
                    p.cevrimdisi = false; p.yuklendi = true
                    w.zoomFactor = tercih.yakinlik
                } else if (bilgi.status === WebEngineLoadingInfo.LoadFailedStatus && bilgi.errorCode !== -3) {
                    p.cevrimdisi = true
                }
            }
            onZoomFactorChanged: if (Math.abs(zoomFactor - tercih.yakinlik) > 0.01) zoomFactor = tercih.yakinlik
            onRenderProcessTerminated: (tur, kod) => yenidenYukle.start()
            // WhatsApp dışındaki bağlantılar varsayılan tarayıcıda açılır
            onNewWindowRequested: (istek) => {
                var u = String(istek.requestedUrl)
                if (/^https:\/\/web\.whatsapp\.com\//.test(u)) w.url = u
                else if (u && u !== "about:blank") WhatsApp.disAc(u)
            }
            onNavigationRequested: (istek) => {
                var u = String(istek.url)
                if (istek.isMainFrame && istek.navigationType === WebEngineNavigationRequest.LinkClickedNavigation
                        && !/^https:\/\/web\.whatsapp\.com\//.test(u) && /^(https?|mailto|tel):/.test(u)) {
                    istek.reject()
                    WhatsApp.disAc(u)
                }
            }
            onPermissionRequested: (izin) => {
                var T = WebEnginePermission.PermissionType
                switch (izin.permissionType) {
                case T.Notifications:
                case T.ClipboardReadWrite:
                case T.DesktopVideoCapture:          // ekran paylaşımı: seçimi masaüstü portalı sorar
                case T.DesktopAudioVideoCapture:
                    izin.grant(); break
                case T.MediaAudioCapture:
                case T.MediaVideoCapture:
                case T.MediaAudioVideoCapture:
                    p.izinIste(izin); break
                default:
                    izin.deny()
                }
            }
            onFileDialogRequested: (istek) => {
                istek.accepted = true
                dosyaSec.istek = istek
                dosyaSec.fileMode = istek.mode === FileDialogRequest.FileModeOpenMultiple ? FileDialog.OpenFiles
                                  : istek.mode === FileDialogRequest.FileModeSave ? FileDialog.SaveFile : FileDialog.OpenFile
                dosyaSec.open()
            }
            onFindTextFinished: (sonuc) => { aramaSonuc.text = aramaAlan.text === "" ? "" : sonuc.numberOfMatches === 0 ? "Bulunamadı"
                                                : sonuc.activeMatch + " / " + sonuc.numberOfMatches }
            // Türkçe sağ tık menüsü (yazım önerileri dahil)
            onContextMenuRequested: (istek) => {
                istek.accepted = true
                var l = [], R = ContextMenuRequest, f = istek.editFlags
                if (istek.misspelledWord) {
                    var o = istek.spellCheckerSuggestions || []
                    for (var i = 0; i < Math.min(5, o.length); i++)
                        l.push({ yazi: o[i], eylem: (function (k) { return function () { w.replaceMisspelledWord(k) } })(o[i]) })
                    if (!o.length) l.push({ yazi: "Öneri yok", devre: true })
                    l.push({ ayrac: true })
                }
                if (String(istek.linkUrl)) {
                    var bag = String(istek.linkUrl)
                    l.push({ yazi: "Bağlantıyı Tarayıcıda Aç", eylem: function () { WhatsApp.disAc(bag) } })
                    l.push({ yazi: "Bağlantıyı Kopyala", eylem: function () { w.triggerWebAction(WebEngineView.CopyLinkToClipboard) } })
                    l.push({ ayrac: true })
                }
                if (istek.mediaType === R.MediaTypeImage) {
                    l.push({ yazi: "Resmi Kopyala", eylem: function () { w.triggerWebAction(WebEngineView.CopyImageToClipboard) } })
                    l.push({ yazi: "Resmi İndirilenler'e Kaydet", eylem: function () { w.triggerWebAction(WebEngineView.DownloadImageToDisk) } })
                    l.push({ ayrac: true })
                }
                if (istek.isContentEditable) {
                    l.push({ yazi: "Geri Al", devre: !(f & R.CanUndo), eylem: function () { w.triggerWebAction(WebEngineView.Undo) } })
                    l.push({ yazi: "Yinele", devre: !(f & R.CanRedo), eylem: function () { w.triggerWebAction(WebEngineView.Redo) } })
                    l.push({ ayrac: true })
                    l.push({ yazi: "Kes", devre: !(f & R.CanCut), eylem: function () { w.triggerWebAction(WebEngineView.Cut) } })
                    l.push({ yazi: "Kopyala", devre: !(f & R.CanCopy), eylem: function () { w.triggerWebAction(WebEngineView.Copy) } })
                    l.push({ yazi: "Yapıştır", devre: !(f & R.CanPaste), eylem: function () { w.triggerWebAction(WebEngineView.Paste) } })
                    l.push({ yazi: "Tümünü Seç", eylem: function () { w.triggerWebAction(WebEngineView.SelectAll) } })
                } else if (istek.selectedText) {
                    l.push({ yazi: "Kopyala", eylem: function () { w.triggerWebAction(WebEngineView.Copy) } })
                }
                while (l.length && l[l.length - 1].ayrac) l.pop()
                if (l.length) menu.goster(istek.position.x, istek.position.y, l)
            }
        }
        Timer { id: yenidenYukle; interval: 1000; onTriggered: w.reload() }

        // Bul çubuğu (Ctrl+F): sağ üstte yüzen alan
        Rectangle {
            visible: p.aramaAcik
            anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10
            width: 340; height: 44; radius: 10
            color: Tema.yuzey; border.color: Tema.cizgi
            Row {
                anchors.verticalCenter: parent.verticalCenter; x: 8; spacing: 4
                Alan {
                    id: aramaAlan
                    width: 190; simge: Tema.i.ara
                    placeholderText: "Sayfada bul"
                    onTextChanged: w.findText(text)
                    onAccepted: w.findText(text)
                    Keys.onEscapePressed: p.aramaKapat()
                    Keys.onPressed: (o) => { if (o.key === Qt.Key_Return && (o.modifiers & Qt.ShiftModifier)) { w.findText(text, WebEngineView.FindBackward); o.accepted = true } }
                }
                Text { id: aramaSonuc; width: 62; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignHCenter
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                SimgeDugme { kod: Tema.i.yukari; boyut: 16; anchors.verticalCenter: parent.verticalCenter; onTiklandi: w.findText(aramaAlan.text, WebEngineView.FindBackward) }
                SimgeDugme { kod: Tema.i.asagi; boyut: 16; anchors.verticalCenter: parent.verticalCenter; onTiklandi: w.findText(aramaAlan.text) }
                SimgeDugme { kod: Tema.i.kapat; boyut: 16; width: 26; anchors.verticalCenter: parent.verticalCenter; onTiklandi: p.aramaKapat() }
            }
        }

        // Yükleniyor: nötr dönen gösterge (WhatsApp logosu değil)
        Rectangle {
            anchors.fill: parent
            color: Tema.zemin
            visible: opacity > 0
            opacity: !p.yuklendi && !p.cevrimdisi ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tema.sure(250) } }
            Column {
                anchors.centerIn: parent; spacing: 16
                Item {
                    id: donen
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 36; height: 36
                    property int adim: 0
                    Timer { interval: 80; repeat: true; running: donen.visible && donen.opacity > 0 && p.visible; onTriggered: donen.adim = (donen.adim + 1) % 12 }
                    Repeater {
                        model: 12
                        Rectangle {
                            id: cubukDis
                            required property int index
                            x: 16.5; y: 0; width: 3; height: 10; radius: 1.5
                            color: Tema.metin2
                            opacity: 1 - ((donen.adim - cubukDis.index + 12) % 12) / 12 * 0.85
                            transform: Rotation { origin.x: 1.5; origin.y: 18; angle: cubukDis.index * 30 }
                        }
                    }
                }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Yükleniyor…"
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            }
        }

        // Bağlantı yok
        Rectangle {
            anchors.fill: parent
            color: Tema.zemin
            visible: p.cevrimdisi
            Timer { interval: 10000; repeat: true; running: p.cevrimdisi && p.visible; onTriggered: w.reload() }
            Column {
                anchors.centerIn: parent; spacing: 12; width: 360
                Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: Tema.i.wifiYok; boyut: 54; color: Tema.metin3 }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "İnternet bağlantısı yok"
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.DemiBold }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                       text: "WhatsApp'a ulaşılamıyor. Wi‑Fi ya da kablolu bağlantınızı denetleyin; bağlantı gelince kendiliğinden yeniden denenir."
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                Item { width: 1; height: 4 }
                Dugme { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Yeniden Dene"; birincil: true
                        onTiklandi: { p.cevrimdisi = false; p.yuklendi = false; w.url = p.web } }
            }
        }

        AcilirMenu { id: menu; genislik: 250 }
        Iletisim { id: iletisim }
    }

    FileDialog {
        id: dosyaSec
        property var istek: null
        title: "WhatsApp — Dosya Seç"
        currentFolder: StandardPaths.standardLocations(StandardPaths.HomeLocation)[0]
        onAccepted: {
            var l = (fileMode === FileDialog.OpenFiles ? selectedFiles : [selectedFile]).map(function (u) {
                return decodeURIComponent(String(u).replace(/^file:\/\//, ""))
            })
            if (istek) istek.dialogAccept(l)
            istek = null
        }
        onRejected: { if (istek) istek.dialogReject(); istek = null }
    }
}
