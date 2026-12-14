// rain_uret.py tarafından üretildi; elle değiştirmeyin.
.pragma library
var V = {
 "gozler": {
  "L": [
   0.33712,
   0.00677,
   0.42884
  ],
  "R": [
   -0.33712,
   0.00677,
   0.42884
  ]
 },
 "RE": 0.26358,
 "RL": 0.28334,
 "gozIris": [
  0.45059,
  0.46297,
  0.12015
 ],
 "kasX": [
  0.12914,
  0.6419
 ],
 "kasUV": [
  0.548698,
  0.522534,
  -5.93478,
  14.45785,
  0.008789,
  -0.261693,
  13.037633,
  -28.723588,
  -0.153958
 ],
 "kulak": [
  0.91092,
  -0.03268,
  -0.1907
 ],
 "agiz": [
  0.0,
  -0.64636,
  0.80503
 ],
 "gozOlcek": {
  "yasCocuk": 0.05263,
  "yasYetiskin": -0.06316,
  "gozBuyuk": 0.1,
  "gozKucuk": -0.1
 },
 "anahtarKafa": [
  "eyeBlinkLeft",
  "eyeBlinkRight",
  "eyeSquintLeft",
  "eyeSquintRight",
  "eyeWideLeft",
  "eyeWideRight",
  "browDownLeft",
  "browDownRight",
  "browInnerUp",
  "browOuterUpLeft",
  "browOuterUpRight",
  "jawOpen",
  "jawForward",
  "jawLeft",
  "jawRight",
  "mouthClose",
  "mouthFunnel",
  "mouthPucker",
  "mouthLeft",
  "mouthRight",
  "mouthSmileLeft",
  "mouthSmileRight",
  "mouthFrownLeft",
  "mouthFrownRight",
  "mouthDimpleLeft",
  "mouthDimpleRight",
  "mouthStretchLeft",
  "mouthStretchRight",
  "mouthRollLower",
  "mouthRollUpper",
  "mouthShrugLower",
  "mouthShrugUpper",
  "mouthPressLeft",
  "mouthPressRight",
  "mouthLowerDownLeft",
  "mouthLowerDownRight",
  "mouthUpperUpLeft",
  "mouthUpperUpRight",
  "cheekPuff",
  "cheekSquintLeft",
  "cheekSquintRight",
  "noseSneerLeft",
  "noseSneerRight",
  "tongueOut",
  "kapakUstAsagi",
  "kapakAltYukari",
  "kapakEgik",
  "kapakDusukEgik",
  "kasCatik",
  "dudakKoseDonL",
  "dudakKoseDonR",
  "yanakIcYukari",
  "yuzGenis",
  "yuzDar",
  "ceneSivri",
  "ceneGenis",
  "yanakDolgun",
  "burunKucuk",
  "burunBuyuk",
  "burunGenis",
  "burunKalkik",
  "burunUzun",
  "dudakDolgun",
  "dudakInce",
  "agizGenis",
  "agizKucuk",
  "elmacik",
  "kasKemeri",
  "yuzUzun",
  "kulakKucuk",
  "kulakBuyuk",
  "kulakSivri",
  "kulakGizli",
  "gozBuyuk",
  "gozKucuk",
  "yasCocuk",
  "yasYetiskin",
  "yasYasli",
  "kasInce",
  "kasKalin",
  "kasKavisli",
  "kasDuz",
  "kasGur",
  "kasYok",
  "gozKalemi",
  "kk_cheekSquintLeft",
  "kk_cheekSquintRight",
  "kk_mouthSmileLeft",
  "kk_mouthSmileRight",
  "kk_eyeSquintLeft",
  "kk_eyeSquintRight",
  "kk_ortaLeft",
  "kk_ortaRight"
 ],
 "anahtarKas": [
  "eyeBlinkLeft",
  "eyeBlinkRight",
  "eyeSquintLeft",
  "eyeSquintRight",
  "eyeWideLeft",
  "eyeWideRight",
  "browDownLeft",
  "browDownRight",
  "browInnerUp",
  "browOuterUpLeft",
  "browOuterUpRight",
  "jawOpen",
  "jawForward",
  "jawLeft",
  "jawRight",
  "mouthClose",
  "mouthFunnel",
  "mouthPucker",
  "mouthLeft",
  "mouthRight",
  "mouthSmileLeft",
  "mouthSmileRight",
  "mouthFrownLeft",
  "mouthFrownRight",
  "mouthDimpleLeft",
  "mouthDimpleRight",
  "mouthStretchLeft",
  "mouthStretchRight",
  "mouthRollLower",
  "mouthRollUpper",
  "mouthShrugLower",
  "mouthShrugUpper",
  "mouthPressLeft",
  "mouthPressRight",
  "mouthLowerDownLeft",
  "mouthLowerDownRight",
  "mouthUpperUpLeft",
  "mouthUpperUpRight",
  "cheekPuff",
  "cheekSquintLeft",
  "cheekSquintRight",
  "noseSneerLeft",
  "noseSneerRight",
  "tongueOut",
  "kapakUstAsagi",
  "kapakAltYukari",
  "kapakEgik",
  "kapakDusukEgik",
  "kasCatik",
  "dudakKoseDonL",
  "dudakKoseDonR",
  "yanakIcYukari",
  "yuzGenis",
  "yuzDar",
  "ceneSivri",
  "ceneGenis",
  "yanakDolgun",
  "burunKucuk",
  "burunBuyuk",
  "burunGenis",
  "burunKalkik",
  "burunUzun",
  "dudakDolgun",
  "dudakInce",
  "agizGenis",
  "agizKucuk",
  "elmacik",
  "kasKemeri",
  "yuzUzun",
  "kulakKucuk",
  "kulakBuyuk",
  "kulakSivri",
  "kulakGizli",
  "gozBuyuk",
  "gozKucuk",
  "yasCocuk",
  "yasYetiskin",
  "yasYasli",
  "kasInce",
  "kasKalin",
  "kasKavisli",
  "kasDuz",
  "kasGur",
  "kasYok",
  "gozKalemi",
  "kk_cheekSquintLeft",
  "kk_cheekSquintRight",
  "kk_mouthSmileLeft",
  "kk_mouthSmileRight",
  "kk_eyeSquintLeft",
  "kk_eyeSquintRight",
  "kk_ortaLeft",
  "kk_ortaRight"
 ],
 "anahtarCene": [
  "jawOpen",
  "jawForward",
  "jawLeft",
  "jawRight",
  "tongueOut"
 ],
 "saclar": [
  {
   "kod": "kisa",
   "ad": "Kısa",
   "nesne": "sac_kisa",
   "kulakGizle": false,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.0425,
    0.615,
    -0.0275
   ],
   "gecis": 0.06
  },
  {
   "kod": "tiras",
   "ad": "Kısa Kazıtma",
   "nesne": "sac_tiras",
   "kulakGizle": false,
   "parlak": 0.12,
   "doku": true,
   "cizgi": [
    0.075,
    0.53,
    0.005
   ],
   "gecis": 0.13
  },
  {
   "kod": "yan_ayrik",
   "ad": "Yan Ayrık",
   "nesne": "sac_yan_ayrik",
   "kulakGizle": false,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.0425,
    0.615,
    -0.0275
   ],
   "gecis": 0.06
  },
  {
   "kod": "kivircik",
   "ad": "Kıvırcık",
   "nesne": "sac_kivircik",
   "kulakGizle": false,
   "parlak": 0.12,
   "doku": true,
   "cizgi": [
    0.01,
    0.58,
    0.02
   ],
   "gecis": 0.08
  },
  {
   "kod": "dalgali",
   "ad": "Dalgalı",
   "nesne": "sac_dalgali",
   "kulakGizle": true,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.1725,
    0.555,
    -0.1175
   ],
   "gecis": 0.06
  },
  {
   "kod": "uzun",
   "ad": "Uzun Düz",
   "nesne": "sac_uzun",
   "kulakGizle": true,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.1725,
    0.555,
    -0.1175
   ],
   "gecis": 0.06
  },
  {
   "kod": "kakul",
   "ad": "Kâküllü Kısa",
   "nesne": "sac_kakul",
   "kulakGizle": false,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.0425,
    0.615,
    -0.0275
   ],
   "gecis": 0.06
  },
  {
   "kod": "atkuyrugu",
   "ad": "At Kuyruğu",
   "nesne": "sac_atkuyrugu",
   "kulakGizle": false,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.0425,
    0.615,
    -0.0275
   ],
   "gecis": 0.06
  },
  {
   "kod": "orgu",
   "ad": "Örgü",
   "nesne": "sac_orgu",
   "kulakGizle": false,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.0425,
    0.615,
    -0.0275
   ],
   "gecis": 0.06
  },
  {
   "kod": "topuz",
   "ad": "Topuz",
   "nesne": "sac_topuz",
   "kulakGizle": false,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.0425,
    0.615,
    -0.0275
   ],
   "gecis": 0.06
  },
  {
   "kod": "afro",
   "ad": "Afro",
   "nesne": "sac_afro",
   "kulakGizle": true,
   "parlak": 0.07,
   "doku": true,
   "cizgi": [
    -0.0775,
    0.595,
    0.0525
   ],
   "gecis": 0.08
  },
  {
   "kod": "bob",
   "ad": "Kısa Bob",
   "nesne": "sac_bob",
   "kulakGizle": true,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.1725,
    0.555,
    -0.1175
   ],
   "gecis": 0.06
  },
  {
   "kod": "yarim_toplu",
   "ad": "Yarım Toplu",
   "nesne": "sac_yarim_toplu",
   "kulakGizle": true,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.1725,
    0.555,
    -0.1175
   ],
   "gecis": 0.06
  },
  {
   "kod": "percemli",
   "ad": "Perçemli Uzun",
   "nesne": "sac_percemli",
   "kulakGizle": true,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.1725,
    0.555,
    -0.1175
   ],
   "gecis": 0.06
  },
  {
   "kod": "omuz",
   "ad": "Omuz Hizası",
   "nesne": "sac_omuz",
   "kulakGizle": true,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.1725,
    0.555,
    -0.1175
   ],
   "gecis": 0.06
  },
  {
   "kod": "dalgali_uzun",
   "ad": "Omuz Altı Dalgalı",
   "nesne": "sac_dalgali_uzun",
   "kulakGizle": true,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.1725,
    0.555,
    -0.1175
   ],
   "gecis": 0.06
  },
  {
   "kod": "bel",
   "ad": "Bel Hizası Uzun",
   "nesne": "sac_bel",
   "kulakGizle": true,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.1725,
    0.555,
    -0.1175
   ],
   "gecis": 0.06
  },
  {
   "kod": "yan_uzun",
   "ad": "Yandan Ayrık Uzun",
   "nesne": "sac_yan_uzun",
   "kulakGizle": true,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.1725,
    0.555,
    -0.1175
   ],
   "gecis": 0.06
  },
  {
   "kod": "uzun_kivircik",
   "ad": "Uzun Kıvırcık",
   "nesne": "sac_uzun_kivircik",
   "kulakGizle": true,
   "parlak": 0.12,
   "doku": true,
   "cizgi": [
    0.1725,
    0.555,
    -0.1175
   ],
   "gecis": 0.06
  },
  {
   "kod": "erkek_topuz",
   "ad": "Erkek Topuzu",
   "nesne": "sac_erkek_topuz",
   "kulakGizle": false,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.0425,
    0.615,
    -0.0275
   ],
   "gecis": 0.06
  },
  {
   "kod": "iki_orgu",
   "ad": "İki Yandan Örgü",
   "nesne": "sac_iki_orgu",
   "kulakGizle": false,
   "parlak": 0.55,
   "doku": true,
   "cizgi": [
    0.1725,
    0.555,
    -0.1175
   ],
   "gecis": 0.06
  }
 ],
 "kaslar": [
  {
   "kod": "ince",
   "ad": "İnce",
   "anahtar": "kasInce"
  },
  {
   "kod": "normal",
   "ad": "Normal",
   "anahtar": null
  },
  {
   "kod": "kalin",
   "ad": "Kalın",
   "anahtar": "kasKalin"
  },
  {
   "kod": "kavisli",
   "ad": "Kavisli",
   "anahtar": "kasKavisli"
  },
  {
   "kod": "duz",
   "ad": "Düz",
   "anahtar": "kasDuz"
  },
  {
   "kod": "gur",
   "ad": "Gür",
   "anahtar": "kasGur"
  }
 ],
 "sakallar": [
  {
   "kod": "kirli",
   "ad": "Kirli Sakal",
   "nesne": "sakal_kirli"
  },
  {
   "kod": "biyik",
   "ad": "Bıyık",
   "nesne": "sakal_biyik"
  },
  {
   "kod": "keci",
   "ad": "Keçi Sakalı",
   "nesne": "sakal_keci"
  },
  {
   "kod": "kisa",
   "ad": "Kısa Sakal",
   "nesne": "sakal_kisa"
  },
  {
   "kod": "tam",
   "ad": "Tam Sakal",
   "nesne": "sakal_tam"
  }
 ],
 "gozlukler": [
  {
   "kod": "yuvarlak",
   "ad": "Yuvarlak",
   "nesne": "gozluk_yuvarlak",
   "cam": "gozluk_yuvarlak_cam",
   "koyuluk": 0.1
  },
  {
   "kod": "koseli",
   "ad": "Köşeli",
   "nesne": "gozluk_koseli",
   "cam": "gozluk_koseli_cam",
   "koyuluk": 0.1
  },
  {
   "kod": "kalin",
   "ad": "Kalın Çerçeve",
   "nesne": "gozluk_kalin",
   "cam": "gozluk_kalin_cam",
   "koyuluk": 0.1
  },
  {
   "kod": "gunes",
   "ad": "Pilot Güneş",
   "nesne": "gozluk_gunes",
   "cam": "gozluk_gunes_cam",
   "koyuluk": 0.85
  },
  {
   "kod": "kedi",
   "ad": "Kedi Gözü",
   "nesne": "gozluk_kedi",
   "cam": "gozluk_kedi_cam",
   "koyuluk": 0.12
  }
 ],
 "basliklar": [
  {
   "kod": "bere",
   "ad": "Bere",
   "nesne": "baslik_bere",
   "sacGizle": [
    "afro",
    "kivircik"
   ],
   "sacBas": "bereBas"
  },
  {
   "kod": "kep",
   "ad": "Kep",
   "nesne": "baslik_kep",
   "sacGizle": [
    "afro",
    "kivircik"
   ],
   "sacBas": "kepBas"
  },
  {
   "kod": "sapka",
   "ad": "Fötr Şapka",
   "nesne": "baslik_sapka",
   "sacGizle": [
    "afro",
    "topuz",
    "kivircik"
   ]
  },
  {
   "kod": "basortusu",
   "ad": "Başörtüsü",
   "nesne": "baslik_basortusu",
   "sacGizle": [
    "*"
   ],
   "kulakGizle": true,
   "boyunGizle": true,
   "ifade": true
  }
 ],
 "kiyafetler": [
  {
   "kod": "tisort",
   "ad": "Tişört",
   "nesne": "govde_tisort",
   "ikinci": "#F3F1EC"
  },
  {
   "kod": "vyaka",
   "ad": "V Yaka Kazak",
   "nesne": "govde_vyaka",
   "ikinci": "#F3F1EC"
  },
  {
   "kod": "gomlek",
   "ad": "Gömlek",
   "nesne": "govde_gomlek",
   "ikinci": "#F3F1EC"
  },
  {
   "kod": "ceket",
   "ad": "Ceket ve Gömlek",
   "nesne": "govde_ceket",
   "ikinci": "#F3F1EC"
  },
  {
   "kod": "balikci",
   "ad": "Balıkçı Yaka",
   "nesne": "govde_balikci",
   "ikinci": "#F3F1EC"
  },
  {
   "kod": "kazak",
   "ad": "Örgü Kazak",
   "nesne": "govde_kazak",
   "ikinci": "#F3F1EC"
  },
  {
   "kod": "kapusonlu",
   "ad": "Kapüşonlu",
   "nesne": "govde_kapusonlu",
   "ikinci": "#F3F1EC"
  },
  {
   "kod": "fermuarli",
   "ad": "Fermuarlı Üst",
   "nesne": "govde_fermuarli",
   "ikinci": "#D9DCE1"
  },
  {
   "kod": "rain",
   "ad": "Atlet ve Fular",
   "nesne": "govde_rain",
   "ten": "govde_rain_ten",
   "ikinci": "#3F8FB0"
  }
 ],
 "kupeler": [
  {
   "kod": "halka",
   "ad": "Halka",
   "nesne": "kupe_halka"
  },
  {
   "kod": "top",
   "ad": "İnci",
   "nesne": "kupe_top"
  }
 ],
 "kulaklar": [
  {
   "kod": "normal",
   "ad": "Normal"
  },
  {
   "kod": "kucuk",
   "ad": "Küçük"
  },
  {
   "kod": "buyuk",
   "ad": "Büyük"
  },
  {
   "kod": "sivri",
   "ad": "Sivri"
  }
 ],
 "atif": "Rain Rig © Blender Foundation | cloud.blender.org (CC-BY 4.0)"
};
