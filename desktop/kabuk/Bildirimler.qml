import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Sağ üstte kayarak gelen bildirimler (macOS gibi). Kabuğun kendi bildirimleri ve diğer uygulamalardan
// angora-bildirim (org.freedesktop.Notifications) üzerinden gelenler. Fare üstündeyken süre işlemez.
// Denetim Merkezi açıkken kartlar panelin altında görünür; Bildirim Merkezi açıkken kart çıkmaz.
// Sağa kaydırınca kapanır; "Yanıtla" destekleyen uygulamalarda (KDE inline-reply) kartta yanıt alanı açılır.
//
// Kararlılık kuralları (eşleme onayı gibi düğmeli kartlarda titreme olmasın diye):
//  - Kartlar kabuk.bildirimler dizisinden doğrudan değil, kimliğe göre eşitlenen bir ListModel'den çizilir:
//    liste değişince yalnız eklenen/çıkan kart kurulur ya da silinir, diğerleri (ve üzerindeki fare) yerinde kalır.
//  - Fare kartın üstüne gelince kartın boyu DEĞİŞMEZ. (Eskiden metin uzuyordu → pencere yeniden boyutlanıyordu →
//    Wayland fareyi bir an dışarıda sayıyordu → kart kısalıyordu: sonsuz titreme.)
//  - Pencere menü çubuğunun altından başlar; menü çubuğundaki simgeleri örtmez.
Window {
    id: w
    readonly property bool panelli: kabuk.panel === "denetim" && kabuk.panelAlt > 0
    visible: kartlar.count > 0 && kabuk.panel !== "merkez" && !gecis
    // Etkin ekranda görünür. Layer-shell yüzeyinin ekranı ancak yeniden kurulunca değişir.
    screen: kabuk.ekran(kabuk.etkinEkranAd)
    property bool gecis: false
    function yenidenKur() { if (visible) { gecis = true; gecis = false } }
    onScreenChanged: Qt.callLater(yenidenKur)
    color: "transparent"
    title: "Angora Bildirimler"
    width: 380
    height: Math.max(10, sutun.y + sutun.height + 12)
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.margins.top: w.panelli ? kabuk.panelAlt : kabuk.ustYukseklik
    // Klavye yalnız "Yanıtla" alanı açıkken alınır
    property int yanitSayisi: 0
    LS.Window.keyboardInteractivity: yanitSayisi > 0 ? LS.Window.KeyboardInteractivityOnDemand : LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-bildirim"

    // Ayarlar → Bildirimler → Önizlemeleri göster: "asla" ise başlık ve metin gizlenir
    readonly property bool onizleme: kabuk.a.bildirim_onizleme !== "asla"

    // ── kabuk.bildirimler → kartlar (kimliğe göre eşitleme) ──
    ListModel { id: kartlar }
    function veri(b) {
        return { kid: b.id, nid: String(b.nid || ""), uygulama: b.uygulama || "", baslik: b.baslik || "",
                 govde: b.govde || "", simge: b.simge || "", zaman: b.zaman || Date.now(),
                 sure: b.sure === undefined ? -1 : Number(b.sure), eylemlerMetin: JSON.stringify(b.eylemler || []) }
    }
    function esitle() {
        var l = kabuk.bildirimler || []
        var var_ = {}
        for (var i = 0; i < l.length; i++) var_[l[i].id] = true
        for (var j = kartlar.count - 1; j >= 0; j--)
            if (!var_[kartlar.get(j).kid]) kartlar.remove(j)
        for (var k = 0; k < l.length; k++) {
            var v = veri(l[k]), yer = -1
            for (var m = 0; m < kartlar.count; m++) if (kartlar.get(m).kid === v.kid) { yer = m; break }
            if (yer < 0) { kartlar.insert(Math.min(k, kartlar.count), v); continue }
            if (yer !== k) kartlar.move(yer, k, 1)
            var e = kartlar.get(k)
            // Yalnız değişen alan yazılır (aynı içerik yeniden yazılınca bağlamalar boşuna tetiklenmez)
            for (var ad in v) if (e[ad] !== v[ad]) kartlar.setProperty(k, ad, v[ad])
        }
    }
    Connections { target: kabuk; function onBildirimlerChanged() { w.esitle() } }
    Component.onCompleted: esitle()

    // Buzlu cam: her kartın arkası (kayma ve sürükleme dahil)
    Bulanik {
        pencere: w; yaricap: 18
        etkin: bolgeler.length > 0
        bolgeler: {
            var l = []
            for (var i = 0; i < sutun.children.length; i++) {
                var c = sutun.children[i]
                if (c.visible && c.height > 0 && c.surukle !== undefined)
                    l.push(Qt.rect(sutun.x + c.x + c.kayma + c.surukle, sutun.y + c.y, c.width, c.height))
            }
            return l
        }
    }

    Column {
        id: sutun
        x: 6; y: w.panelli ? 10 : 6
        width: parent.width - 18
        spacing: 8
        move: Transition { NumberAnimation { properties: "y"; duration: Tema.sure(220); easing.type: Easing.OutCubic } }

        Repeater {
            model: kartlar
            delegate: Cam {
                id: b
                required property int index
                required property real kid
                required property string nid
                required property string uygulama
                required property string baslik
                required property string govde
                required property string simge
                required property real zaman
                required property real sure
                required property string eylemlerMetin
                readonly property var tumEylemler: { try { return JSON.parse(eylemlerMetin) } catch (e) { return [] } }
                readonly property var eylemler: tumEylemler.filter(function (e) { return e.anahtar !== "default" && e.ad })
                readonly property bool ustunde: uzerinde.hovered
                property bool yanit: false
                onYanitChanged: w.yanitSayisi += yanit ? 1 : -1
                Component.onDestruction: if (yanit) w.yanitSayisi--
                property real surukle: 0          // sağa kaydırarak kapatma
                Behavior on surukle { enabled: !fa.pressed; NumberAnimation { duration: Tema.sure(200); easing.type: Easing.OutCubic } }
                width: sutun.width
                height: icerik.height + 24
                radius: 18
                Accessible.role: Accessible.AlertMessage
                Accessible.name: (uygulama ? uygulama + ": " : "") + baslik
                Accessible.description: w.onizleme ? govde : ""
                border.width: kabuk.a.gorsel_uyari === true ? 2.5 : 1
                border.color: kabuk.a.gorsel_uyari === true ? Tema.turuncu : Tema.yuksekKarsitlik ? Tema.cizgi : Tema.koyu ? "#38FFFFFF" : "#22000000"

                // Yalnız yeni eklenen kart sağdan kayarak gelir
                property real kayma: 420
                transform: Translate { x: b.kayma + b.surukle }
                opacity: 1 - Math.min(0.7, b.surukle / 300)
                Component.onCompleted: kayma = 0
                Behavior on kayma { NumberAnimation { duration: Tema.sure(320); easing.type: Easing.OutCubic } }

                function kaldir(neden) { kabuk.bildirimKaldir(kid, neden) }

                // 0 = kalıcı; -1 = varsayılan (5.5 sn); düğmeli bildirimler biraz daha uzun kalır. Fare üstündeyken durur.
                Timer {
                    interval: b.sure > 0 ? Math.max(3000, b.sure) : (b.eylemler.length ? 9000 : 5500)
                    running: b.sure !== 0 && !b.ustunde && !b.yanit && !fa.pressed
                    onTriggered: b.kaldir(1)
                }

                // Fare üstünde mi: alt öğeler (düğmeler) üstündeyken de doğru kalır, boyutu etkilemez
                HoverHandler { id: uzerinde }

                MouseArea {
                    id: fa
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    property real basX: 0
                    onPressed: (m) => basX = m.x
                    onPositionChanged: (m) => { if (pressed) b.surukle = Math.max(0, m.x - basX) }
                    onReleased: { if (b.surukle > 110) b.kaldir(2); else b.surukle = 0 }
                    onClicked: function (o) {
                        if (Math.abs(o.x - basX) > 6) return
                        if (o.button === Qt.RightButton || !b.nid) b.kaldir(2)
                        else kabuk.bildirimEylem(b.kid, "default")
                    }
                }

                Column {
                    id: icerik
                    x: 12; y: 12
                    width: parent.width - 24
                    spacing: 8

                    Row {
                        width: parent.width
                        spacing: 10
                        UygSimge {
                            boyut: 36
                            anchors.verticalCenter: parent.verticalCenter
                            ad: !b.simge || b.simge === "angora"
                                ? Sistem.kaynakYolu("angora-simge.svg") + "|dialog-information"
                                : b.simge + "|dialog-information"
                        }
                        Column {
                            width: parent.width - 46
                            spacing: 1
                            Item {
                                width: parent.width; height: 16
                                Text {
                                    width: parent.width - zamanYazi.width - 8
                                    text: b.uygulama
                                    visible: text !== ""
                                    color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                                    font.capitalization: Font.AllUppercase; font.letterSpacing: 0.3
                                    elide: Text.ElideRight
                                }
                                Text {
                                    id: zamanYazi
                                    anchors.right: parent.right
                                    text: kabuk.goreliZaman(b.zaman)
                                    color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
                                }
                            }
                            Text {
                                text: w.onizleme ? b.baslik : "Bildirim"
                                color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                                width: parent.width; elide: Text.ElideRight
                            }
                            Text {
                                text: w.onizleme ? b.govde : ""
                                visible: text !== ""
                                color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                                // Sabit satır sınırı: düğmeli kartlarda (eşleme kodu gibi) metnin tamamı görünsün
                                width: parent.width; maximumLineCount: b.eylemler.length ? 4 : 3
                                wrapMode: Text.Wrap; elide: Text.ElideRight
                                textFormat: Text.PlainText
                            }
                        }
                    }

                    // Yanıtla (KDE inline-reply): Enter gönderir, Esc vazgeçer
                    Rectangle {
                        visible: b.yanit
                        width: parent.width; height: 32; radius: 8
                        color: Tema.koyu ? "#33FFFFFF" : "#CCFFFFFF"
                        border.width: 1; border.color: yanitAlan.activeFocus ? Tema.vurgu : "transparent"
                        TextInput {
                            id: yanitAlan
                            x: 10; width: parent.width - 52; anchors.verticalCenter: parent.verticalCenter
                            color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; clip: true
                            selectByMouse: true
                            Text { visible: !parent.text; text: "Yanıtınızı yazın"; color: Tema.metin3; font: parent.font }
                            Keys.onEscapePressed: { b.yanit = false; text = "" }
                            onAccepted: if (text.trim()) { Sistem.bildirimYanit(b.nid, text.trim()); b.kaldir(2) }
                        }
                        Rectangle {
                            anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter
                            width: 26; height: 26; radius: 13; color: yanitAlan.text.trim() ? Tema.vurgu : Tema.cizgi
                            Simge { anchors.centerIn: parent; kod: Tema.i.yukari; boyut: 16; color: "white" }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: yanitAlan.accepted() }
                        }
                    }

                    // Eylem düğmeleri (ör. "Eşleştir" / "Reddet"). Bir kez tıklanınca kilitlenir (çift tıklama iki kez yollamaz).
                    Row {
                        id: dugmeler
                        visible: b.eylemler.length > 0 && !b.yanit
                        width: parent.width
                        spacing: 8
                        property bool gonderildi: false
                        Repeater {
                            model: b.eylemler.slice(0, 3)
                            delegate: Rectangle {
                                required property var modelData
                                width: (icerik.width - 8 * (Math.min(3, b.eylemler.length) - 1)) / Math.min(3, b.eylemler.length)
                                height: 28; radius: 8
                                // Telefon araması: Yanıtla yeşil, Reddet/Kapat kırmızı (bir bakışta ayırt edilsin)
                                readonly property bool aramaDugmesi: b.uygulama === "Telefon" && ["yanitla", "reddet", "bitir"].indexOf(modelData.anahtar) >= 0
                                color: aramaDugmesi ? Qt.darker(modelData.anahtar === "yanitla" ? "#1E8E3E" : "#D92D20", ea.pressed ? 1.25 : ea.containsMouse ? 1.1 : 1)
                                     : ea.pressed ? Tema.cizgi : (ea.containsMouse ? Tema.yuzey2 : (Tema.koyu ? "#33FFFFFF" : "#CCFFFFFF"))
                                Text {
                                    anchors.centerIn: parent; width: parent.width - 12
                                    horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                    text: modelData.ad; color: parent.aramaDugmesi ? "white" : Tema.metin
                                    font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.Medium
                                }
                                MouseArea {
                                    id: ea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (modelData.anahtar === "inline-reply") { b.yanit = true; Qt.callLater(yanitAlan.forceActiveFocus); return }
                                        if (dugmeler.gonderildi) return
                                        dugmeler.gonderildi = true
                                        kabuk.bildirimEylem(b.kid, modelData.anahtar)
                                    }
                                }
                            }
                        }
                    }
                }

                // Kapat (×): fare üstündeyken sol üstte. Görünmesi kartın boyunu değiştirmez.
                Rectangle {
                    x: -6; y: -6; width: 20; height: 20; radius: 10
                    opacity: b.ustunde ? 1 : 0
                    enabled: b.ustunde
                    color: Tema.koyu ? "#5A5A5E" : "#E5E5EA"
                    border.width: 0.5; border.color: Tema.koyu ? "#33000000" : "#22000000"
                    Text { anchors.centerIn: parent; text: "×"; color: Tema.metin; font.pixelSize: 14; font.family: Tema.yazi }
                    MouseArea { anchors.fill: parent; anchors.margins: -3; cursorShape: Qt.PointingHandCursor
                                onClicked: b.kaldir(2) }
                }
            }
        }
    }
}
