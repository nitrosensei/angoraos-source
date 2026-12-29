import QtQuick
import QtQuick.Window
import QtQuick.Dialogs
import QtCore
import QtWebEngine
import Angora

// Web uygulaması: Mağaza → Web Uygulamaları'ndan oluşturulan bir siteyi kendi penceresinde açar (angora-webuyg <kimlik>).
// Profil uygulamaya özel ve kalıcıdır (WebUyg.profil); siteden çıkan bağlantılar varsayılan tarayıcıda açılır,
// oturum açma pencereleri (Google, Microsoft, e-Devlet…) uygulamanın içinde kalır. Bildirim, mikrofon, kamera ve konum
// izni Türkçe sorulur ve hatırlanır. İndirmeler İndirilenler klasörüne. Yapı WhatsApp uygulamasıyla aynıdır
// (ortak arka uç: angora/web_temel.py).
Pencere {
    id: p
    title: WebUyg.ad
    width: 1180; height: 780
    minimumWidth: 480; minimumHeight: 400
    ustYukseklik: 40
    property bool yuklendi: false
    property bool cevrimdisi: false
    property bool aramaAcik: false
    property int okunmamis: 0

    Settings { id: tercih; category: "webuyg-" + WebUyg.kimlik; property real yakinlik: 1.0 }
    Component.onCompleted: {
        if (!WebUyg.gecerli) { iletisim.bilgi("Web uygulaması bulunamadı", "Bu uygulama kaldırılmış olabilir. Mağaza → Web Uygulamaları'ndan yeniden ekleyin."); return }
        w.url = WebUyg.adres
    }
    Connections { target: WebUyg; function onGoster() { p.goster() } }
    Connections { target: WebUyg.profil; function onDownloadRequested(istek) { WebUyg.indir(istek) } }
    Connections { target: Uyg; function onIstendi(a) { p.goster() } }
    function goster() {
        if (!p.visible) p.show()
        if (p.visibility === Window.Minimized) p.showNormal()
        p.raise(); p.requestActivate()
        Sistem.kendiniOneGetir()
    }

    // ── Yakınlaştırma ve arama ───────────────────────────────────
    function yakinlas(d) { tercih.yakinlik = d === 0 ? 1.0 : Math.max(0.5, Math.min(2.0, Math.round((tercih.yakinlik + d) * 10) / 10)) }
    function aramaAc() { p.aramaAcik = true; aramaAlan.forceActiveFocus(); aramaAlan.selectAll() }
    function aramaKapat() { p.aramaAcik = false; aramaAlan.text = ""; w.findText(""); w.forceActiveFocus() }
    Shortcut { sequences: ["Ctrl+F"]; onActivated: p.aramaAc() }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; onActivated: p.yakinlas(0.1) }
    Shortcut { sequences: ["Ctrl+-"]; onActivated: p.yakinlas(-0.1) }
    Shortcut { sequences: ["Ctrl+0"]; onActivated: p.yakinlas(0) }
    Shortcut { sequences: ["Ctrl+R", "F5"]; onActivated: w.reload() }
    Shortcut { sequences: ["Alt+Left", "Ctrl+["]; onActivated: w.goBack() }
    Shortcut { sequences: ["Alt+Right", "Ctrl+]"]; onActivated: w.goForward() }
    Shortcut { sequences: ["Alt+Home"]; onActivated: w.url = WebUyg.adres }

    // ── İzinler (bildirim, mikrofon, kamera, konum): Türkçe sor, kalıcı hatırla ──
    property var bekleyenIzin: null
    property bool izinVerildi: false
    property var oturumRed: ({})          // ret yalnız bu oturumda geçerli: uygulama yeniden açılınca bir daha sorulur
    function izinIste(izin, tur) {
        var karar = WebUyg.izinKarari(tur)
        if (karar === "izin") { izin.grant(); return }
        if (p.oturumRed[tur]) { izin.deny(); return }
        p.goster()
        p.bekleyenIzin = { izin: izin, tur: tur }
        p.izinVerildi = false
        var ne = { bildirim: "size bildirim göndermek", mikrofon: "mikrofonunuzu kullanmak", kamera: "kameranızı kullanmak",
                   ikisi: "mikrofonunuzu ve kameranızı kullanmak", konum: "konumunuzu öğrenmek" }[tur]
        iletisim.iptalYazisi = "İzin Verme"
        iletisim.soru(WebUyg.ad + " " + ne + " istiyor",
                      "İzin verirseniz hatırlanır; uygulama menüsündeki \"İzinleri Sıfırla\" ile değiştirebilirsiniz.",
                      "İzin Ver", function () {
                          p.izinVerildi = true
                          WebUyg.izinKaydet(tur, "izin")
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
    function izinIstegi(izin) {
        var T = WebEnginePermission.PermissionType
        switch (izin.permissionType) {
        case T.Notifications: p.izinIste(izin, "bildirim"); break
        case T.MediaAudioCapture: p.izinIste(izin, "mikrofon"); break
        case T.MediaVideoCapture: p.izinIste(izin, "kamera"); break
        case T.MediaAudioVideoCapture: p.izinIste(izin, "ikisi"); break
        case T.Geolocation: p.izinIste(izin, "konum"); break
        case T.ClipboardReadWrite:
        case T.DesktopVideoCapture:          // ekran paylaşımı: seçimi masaüstü portalı sorar
        case T.DesktopAudioVideoCapture:
            izin.grant(); break
        default:
            izin.deny()
        }
    }

    // ── Menüler ──────────────────────────────────────────────────
    menuler: [
        { baslik: WebUyg.ad, ogeler: [
            { yazi: "Ana Sayfa", kisayol: "Alt+Home", eylem: function () { w.url = WebUyg.adres } },
            { yazi: "Bu Sayfayı Tarayıcıda Aç", eylem: function () { WebUyg.disAc(String(w.url)) } },
            { yazi: "Adresi Kopyala", eylem: function () { Sistem.panoyaYaz(String(w.url)) } },
            { ayrac: true },
            { yazi: "İzinleri Sıfırla", eylem: function () { WebUyg.izinleriSifirla(); p.oturumRed = {} } },
            { yazi: "İndirilenler Klasörünü Aç", eylem: function () { WebUyg.indirmeleriAc() } },
            { ayrac: true },
            { yazi: "Kapat", kisayol: "Ctrl+Q", eylem: function () { WebUyg.cik() } } ] },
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
            { yazi: "Geri", kisayol: "Alt+←", devre: !w.canGoBack, eylem: function () { w.goBack() } },
            { yazi: "İleri", kisayol: "Alt+→", devre: !w.canGoForward, eylem: function () { w.goForward() } },
            { yazi: "Yeniden Yükle", kisayol: "Ctrl+R", eylem: function () { w.reload() } },
            { ayrac: true },
            { yazi: "Yakınlaştır", kisayol: "Ctrl++", eylem: function () { p.yakinlas(0.1) } },
            { yazi: "Uzaklaştır", kisayol: "Ctrl+-", eylem: function () { p.yakinlas(-0.1) } },
            { yazi: "Gerçek Boyut", kisayol: "Ctrl+0", devre: tercih.yakinlik === 1.0, eylem: function () { p.yakinlas(0) } } ] }
    ]
    Shortcut { sequences: ["Ctrl+Q"]; onActivated: WebUyg.cik() }

    solAraclar: [
        SimgeDugme { kod: Tema.i.geri; ipucu: "Geri (Alt+←)"; opacity: w.canGoBack ? 1 : 0.35; onTiklandi: w.goBack() },
        SimgeDugme { kod: Tema.i.ileri; ipucu: "İleri (Alt+→)"; opacity: w.canGoForward ? 1 : 0.35; onTiklandi: w.goForward() }
    ]
    araclar: [
        Text {
            visible: tercih.yakinlik !== 1.0
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            text: "%" + Math.round(tercih.yakinlik * 100)
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
            MouseArea { anchors.fill: parent; onClicked: p.yakinlas(0) }
        },
        SimgeDugme { kod: Tema.i.guncelle; ipucu: "Yeniden yükle (Ctrl+R)"; onTiklandi: w.reload() },
        SimgeDugme { kod: Tema.i.ara; ipucu: "Sayfada bul (Ctrl+F)"; secili: p.aramaAcik; onTiklandi: p.aramaAcik ? p.aramaKapat() : p.aramaAc() }
    ]

    Item {
        id: icerikKok
        anchors.fill: parent

        WebEngineView {
            id: w
            anchors.fill: parent
            profile: WebUyg.profil
            backgroundColor: Tema.zemin
            zoomFactor: tercih.yakinlik
            settings.playbackRequiresUserGesture: false
            settings.javascriptCanAccessClipboard: true
            settings.javascriptCanPaste: true
            settings.screenCaptureEnabled: true
            settings.focusOnNavigationEnabled: true

            // Okunmamış sayısı başlıktan ("(3) Gelen Kutusu") → Dock rozeti
            onTitleChanged: {
                var m = /^\((\d+)\)/.exec(title || "")
                p.okunmamis = m ? Number(m[1]) : 0
                WebUyg.rozet(p.okunmamis)
            }
            onLoadingChanged: (bilgi) => {
                if (bilgi.status === WebEngineLoadingInfo.LoadSucceededStatus) {
                    p.cevrimdisi = false; p.yuklendi = true
                    w.zoomFactor = tercih.yakinlik
                } else if (bilgi.status === WebEngineLoadingInfo.LoadFailedStatus && bilgi.errorCode !== -3
                           && bilgi.errorDomain !== WebEngineLoadingInfo.HttpErrorDomain && !p.yuklendi) {
                    p.cevrimdisi = true
                }
            }
            onZoomFactorChanged: if (Math.abs(zoomFactor - tercih.yakinlik) > 0.01) zoomFactor = tercih.yakinlik
            onRenderProcessTerminated: (tur, kod) => yenidenYukle.start()
            // Yeni pencere: site içiyse (ya da oturum açma penceresiyse) uygulamada açılır pencere, değilse tarayıcı
            onNewWindowRequested: (istek) => {
                var u = String(istek.requestedUrl)
                if (u && u !== "about:blank" && !WebUyg.izinli(u)) { WebUyg.disAc(u); return }
                if (istek.destination === WebEngineNewWindowRequest.InNewTab
                        || istek.destination === WebEngineNewWindowRequest.InNewBackgroundTab) {
                    if (u && u !== "about:blank") { w.url = u; return }
                }
                var pen = acilir.createObject(null, { })
                istek.openIn(pen.gorunum)
                pen.show()
            }
            // Siteden çıkan bağlantılar varsayılan tarayıcıda (yönlendirmeler ve form gönderimleri serbest:
            // oturum açma akışları başka alan adlarından geçer)
            onNavigationRequested: (istek) => {
                var u = String(istek.url)
                if (!istek.isMainFrame) return
                if (/^(mailto|tel|sms|whatsapp|magnet|zoommtg|msteams):/.test(u)) { istek.reject(); WebUyg.disAc(u); return }
                if (istek.navigationType === WebEngineNavigationRequest.LinkClickedNavigation && /^https?:/.test(u) && !WebUyg.izinli(u)) {
                    istek.reject()
                    WebUyg.disAc(u)
                }
            }
            onPermissionRequested: (izin) => p.izinIstegi(izin)
            onFileDialogRequested: (istek) => {
                istek.accepted = true
                dosyaSec.istek = istek
                dosyaSec.fileMode = istek.mode === FileDialogRequest.FileModeOpenMultiple ? FileDialog.OpenFiles
                                  : istek.mode === FileDialogRequest.FileModeSave ? FileDialog.SaveFile : FileDialog.OpenFile
                dosyaSec.open()
            }
            onFindTextFinished: (sonuc) => { aramaSonuc.text = aramaAlan.text === "" ? "" : sonuc.numberOfMatches === 0 ? "Bulunamadı"
                                                : sonuc.activeMatch + " / " + sonuc.numberOfMatches }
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
                    l.push({ yazi: "Bağlantıyı Tarayıcıda Aç", eylem: function () { WebUyg.disAc(bag) } })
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
                } else {
                    l.push({ yazi: "Geri", devre: !w.canGoBack, eylem: function () { w.goBack() } })
                    l.push({ yazi: "İleri", devre: !w.canGoForward, eylem: function () { w.goForward() } })
                    l.push({ yazi: "Yeniden Yükle", eylem: function () { w.reload() } })
                }
                while (l.length && l[l.length - 1].ayrac) l.pop()
                if (l.length) menu.goster(istek.position.x, istek.position.y, l)
            }
        }
        Timer { id: yenidenYukle; interval: 1000; onTriggered: w.reload() }

        // Yükleme çubuğu (ince, üstte)
        Rectangle {
            anchors.top: parent.top; anchors.left: parent.left
            height: 2; color: Tema.vurgu
            width: parent.width * w.loadProgress / 100
            visible: w.loading && p.yuklendi
        }

        // Bul çubuğu (Ctrl+F)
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
                }
                Text { id: aramaSonuc; width: 62; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignHCenter
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                SimgeDugme { kod: Tema.i.yukari; boyut: 16; anchors.verticalCenter: parent.verticalCenter; onTiklandi: w.findText(aramaAlan.text, WebEngineView.FindBackward) }
                SimgeDugme { kod: Tema.i.asagi; boyut: 16; anchors.verticalCenter: parent.verticalCenter; onTiklandi: w.findText(aramaAlan.text) }
                SimgeDugme { kod: Tema.i.kapat; boyut: 16; width: 26; anchors.verticalCenter: parent.verticalCenter; onTiklandi: p.aramaKapat() }
            }
        }

        // Yükleniyor: uygulamanın simgesi ve adı
        Rectangle {
            anchors.fill: parent
            color: Tema.zemin
            visible: opacity > 0
            opacity: !p.yuklendi && !p.cevrimdisi ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tema.sure(250) } }
            Column {
                anchors.centerIn: parent; spacing: 14
                UygSimge { anchors.horizontalCenter: parent.horizontalCenter; ad: WebUyg.simge; boyut: 72 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: WebUyg.ad
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.DemiBold }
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
                       text: WebUyg.ad + " açılamadı. Bağlantınızı denetleyin; bağlantı gelince kendiliğinden yeniden denenir."
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                Item { width: 1; height: 4 }
                Dugme { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Yeniden Dene"; birincil: true
                        onTiklandi: { p.cevrimdisi = false; p.yuklendi = false; w.url = WebUyg.adres } }
            }
        }

        AcilirMenu { id: menu; genislik: 250 }
        Iletisim { id: iletisim }
    }

    // Oturum açma ve site içi açılır pencereler (aynı profil: oturum ana pencereye geçer)
    Component {
        id: acilir
        Window {
            id: ap
            property alias gorunum: apv
            width: 560; height: 700
            title: apv.title || WebUyg.ad
            color: Tema.zemin
            WebEngineView {
                id: apv
                anchors.fill: parent
                profile: WebUyg.profil
                onWindowCloseRequested: ap.destroy()
                onPermissionRequested: (izin) => p.izinIstegi(izin)
                onNewWindowRequested: (istek) => { var u = String(istek.requestedUrl); if (u && u !== "about:blank") { if (WebUyg.izinli(u)) w.url = u; else WebUyg.disAc(u) } }
            }
            onClosing: ap.destroy()
        }
    }

    FileDialog {
        id: dosyaSec
        property var istek: null
        title: WebUyg.ad + " — Dosya Seç"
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
