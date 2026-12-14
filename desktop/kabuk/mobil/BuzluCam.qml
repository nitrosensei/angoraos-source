import QtQuick
import Angora

// Panel, dock ve kart zemini (iOS malzemesi). Gerçek zamanlı bulanıklık ve katman (FBO) kullanılmaz:
//  - köşesiz tam ekran zeminlerde (Kontrol/Bildirim Merkezi, değiştirici, kod sayfası): duvar kâğıdının 48 piksellik
//    örneği ton rengi işlenmiş olarak arka uçta bir kez, arka planda üretilir (Mobil.buzlu, diskte önbellekli) ve ekranda büyütülür:
//    buzlu cam görünümü, kare başına TEK OPAK tam ekran katman (önceden resim + saydam ton = iki katman;
//    GE8320'de her tam ekran saydam katman ~3 ms). Arka uç yoksa eski yol: küçük örnek + ton.
//  - yuvarlak köşeli küçük yüzeylerde yarı saydam ton (köşe kırpma katman ister; bu sürücüde katman dokuları bozuyor)
// ekranX/ekranY: yüzeyin ekrandaki yeri (duvar kâğıdı ekranla hizalı kalsın).
Item {
    id: c
    property real radius: 24
    property color renk: Tema.koyu ? "#8C1C1C1E" : "#99F2F2F7"
    property real ekranX: 0
    property real ekranY: 0
    property bool kenar: true
    // buzluSurum: arka uç yeni resmi üretince artar, bağ yeniden sorar (üretilene dek eski yol çizilir)
    readonly property string hazirResim: c.radius === 0 && typeof Mobil !== "undefined" && Mobil && Mobil.buzlu
                                         && Mobil.buzluSurum >= 0 ? Mobil.buzlu(kabuk.duvar, String(c.renk)) : ""
    Item {
        anchors.fill: parent
        visible: c.radius === 0
        clip: true
        Item {
            x: -c.ekranX; y: -c.ekranY
            width: kabuk.ekranEn; height: kabuk.ekranBoy
            Image {
                id: hazir
                anchors.fill: parent
                visible: c.hazirResim !== "" && status === Image.Ready
                source: c.hazirResim
                fillMode: Image.PreserveAspectCrop
                smooth: true; cache: true; asynchronous: false
            }
            DuvarResmi { anchors.fill: parent; bulanik: true; visible: !hazir.visible }
        }
    }
    Rectangle { anchors.fill: parent; radius: c.radius
                color: c.radius === 0 && hazir.visible ? "transparent" : c.renk
                visible: !(c.radius === 0 && hazir.visible) || c.kenar
                border.width: c.kenar ? 1 : 0; border.color: Tema.koyu ? "#22FFFFFF" : "#40FFFFFF" }
}
