.pragma library
// Sayı, süre ve hız yazıları
// Aktarım renkleri sabittir: vurgu rengi kırmızı ya da yeşil seçilince indirme, hata ya da yükleme gibi okunmasın
var IND = "#2E8FFF"
function yuk(tema) { return tema.koyu ? "#30D158" : "#1E9E42" }
function ondalik(v, d) { return Number(v).toFixed(d).replace(".", ",") }
function boyut(b) {
    var i = 0, l = ["bayt", "KB", "MB", "GB", "TB"]
    while (b >= 1000 && i < 4) { b /= 1000; i++ }
    return (i < 1 ? Math.round(b) : ondalik(b, b < 10 && i > 1 ? 2 : 1)) + " " + l[i]
}
function hiz(b) { return b < 100 ? "" : boyut(b) + "/sn" }
function hiz0(b) { return b < 100 ? "0 KB/sn" : boyut(b) + "/sn" }
function yuzde(o) { return "%" + (o >= 1 ? "100" : ondalik(Math.floor(o * 1000) / 10, 1)) }
function sure(s) {
    if (s < 0) return ""
    if (s < 60) return Math.round(s) + " sn"
    if (s < 3600) return Math.floor(s / 60) + " dk " + Math.round(s % 60) + " sn"
    if (s < 86400) return Math.floor(s / 3600) + " sa " + Math.floor(s % 3600 / 60) + " dk"
    return s > 86400 * 365 ? "1 yıldan uzun" : Math.floor(s / 86400) + " gün " + Math.floor(s % 86400 / 3600) + " sa"
}
function tarih(t) { return t > 0 ? Qt.formatDateTime(new Date(t * 1000), "dd.MM.yyyy HH:mm") : "" }
// Ortak bileşenler metni zengin metin sayabilir: torrentten gelen ad içindeki "<" etiket başlatamasın
function guvenli(s) { return String(s).replace(/</g, "‹").replace(/&/g, "＆") }
function renk(tema, durum) {
    return durum === "hata" ? tema.kirmizi : durum === "paylasim" ? tema.yesil : durum === "iniyor" ? IND
         : durum === "denetim" ? tema.turuncu : tema.gri
}
