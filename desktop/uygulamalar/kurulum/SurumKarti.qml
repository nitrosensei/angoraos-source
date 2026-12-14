import QtQuick
import Angora

// Kurtarma → AngoraOS'u Yeniden Yükle, ilk adım (macOS gibi): yüklenecek sürümün kartı.
// "Başka Bir Sürüm…": imzalı sürüm listesi (en son / bu bilgisayardaki / bir önceki); seçilen sürüm indirilir,
// doğrulanır ve bilgisayar o sürümün kurtarma ortamıyla yeniden açılır.
Column {
    id: k
    property var ana
    function t(m, a) { return ana.t(m, a) }
    spacing: 14
    property var liste: null
    property string hata: ""
    readonly property string calisan: Kurtarma.calisanSurum.split(" ")[0]
    readonly property var ind: ana.kIlerleme["surum-indir"] || null
    Connections { target: Kurtarma
        function onBitti(kmt, s) {
            if (kmt === "surumler") { k.liste = s.surumler || []; k.hata = (s.surumler || []).length ? "" : k.t("AngoraOS sunucularına ulaşılamadı. İnternet bağlantısını denetleyin.") }
            else if (kmt === "surum-indir" && !s.tamam) k.hata = k.t(s.hata || "İndirme tamamlanamadı.")
        } }

    Rectangle {
        width: parent.width; height: 128; radius: 14; color: Tema.yuzey; border.color: Tema.cizgi
        Row {
            x: 22; anchors.verticalCenter: parent.verticalCenter; spacing: 20
            Image { width: 84; height: 84; sourceSize.width: 168; source: Sistem.kaynak("angora-simge.svg"); anchors.verticalCenter: parent.verticalCenter }
            Column {
                anchors.verticalCenter: parent.verticalCenter; spacing: 4
                Text { text: "AngoraOS " + Kurtarma.calisanSurum; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold }
                Text { text: k.t("Bu bilgisayara yüklenecek sürüm"); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                Text { visible: Kurtarma.kurulumBoyutu > 0; text: k.t("Gereken alan: yaklaşık %1", k.ana.gb(Kurtarma.kurulumBoyutu))
                       color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
                Text { visible: !!(k.ana.kd && k.ana.kd.surum); text: k.t("Şu an kurulu: AngoraOS %1", k.ana.kd ? k.ana.kd.surum : "")
                       color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
            }
        }
    }
    Text {
        width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; lineHeight: 1.25
        text: k.t("Sistem dosyaları yenilenir; dosyalarınız, hesaplarınız, uygulamalarınız ve ayarlarınız korunur. Şimdiki sistem de saklanır: beğenmezseniz “Zamanda Geri Dön” ile ona dönebilirsiniz.")
    }
    Row {
        spacing: 12
        visible: k.liste === null && !k.ind
        Dugme { yazi: k.t("Başka Bir Sürüm…"); etkin: !Kurtarma.suruyor("surumler"); onTiklandi: { k.hata = ""; Kurtarma.calistir("surumler", {}) } }
        Text { visible: !!k.ana.kIlerleme["surumler"] || Kurtarma.suruyor("surumler"); anchors.verticalCenter: parent.verticalCenter
               text: k.t("Sürümler alınıyor…"); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
    }
    Column {
        visible: k.liste !== null && !k.ind; width: parent.width; spacing: 6
        Repeater {
            model: k.liste || []
            Rectangle {
                required property var modelData
                required property int index
                readonly property string etiket: modelData.surum === k.calisan ? k.t("Şu an açık olan sürüm")
                                               : (k.ana.kd && modelData.surum === k.ana.kd.surum) ? k.t("Bu bilgisayardaki sürüm")
                                               : index === 0 ? k.t("En son AngoraOS") : k.t("Bir önceki sürüm")
                width: parent.width; height: 48; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
                Column { x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 1
                    Text { text: "AngoraOS " + modelData.surum + (modelData.mark ? " (Mark" + modelData.mark + ")" : ""); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                    Text { text: parent.parent.etiket + " · " + k.ana.gb(modelData.boyut); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                Dugme {
                    anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                    visible: modelData.surum !== k.calisan
                    etkin: !(k.ana.kd && k.ana.kd.sifreli)
                    yazi: k.t("İndir ve Aç")
                    onTiklandi: {
                        k.ana.soruSor(k.t("AngoraOS %1 indirilsin mi?", modelData.surum),
                                      k.t("%1 indirilip doğrulanır, sonra bilgisayar bu sürümün kurtarma ortamıyla yeniden açılır. Oradan yeniden yükleyebilirsiniz.", k.ana.gb(modelData.boyut)),
                                      k.t("İndir"), function () { k.hata = ""; Kurtarma.calistir("surum-indir", { surum: modelData.surum }) }, {})
                    }
                }
            }
        }
        Text { visible: !!(k.ana.kd && k.ana.kd.sifreli); width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
               text: k.t("Disk şifreli olduğu için başka bir sürüm bu diske indirilemez; o sürümün AngoraOS belleğiyle açın.") }
    }
    Column {
        visible: !!k.ind; width: parent.width; spacing: 8
        Rectangle { width: parent.width; height: 8; radius: 4; color: Tema.yuzey2
            Rectangle { height: parent.height; radius: 4; color: Tema.vurgu; width: parent.width * (k.ind ? k.ind.yuzde : 0) / 100 } }
        Text { text: k.ind ? k.t(k.ind.metin) + (k.ind.hiz > 0 ? "  ·  " + k.ana.hiz(k.ind.hiz) : "") + (k.ind.kalan > 0 ? "  ·  " + k.t("kalan: %1", k.ana.sure(k.ind.kalan)) : "") : ""
               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
    }
    Text { visible: k.hata !== ""; width: parent.width; wrapMode: Text.WordWrap; text: k.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
}
