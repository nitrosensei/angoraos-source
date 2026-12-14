// Memoji 3B yumuşak malzeme (ten, göz, saç, sakal, başlık, kıyafet).
// Köşe rengi: R = dudak maskesi, G = allık maskesi, B = ortam kapanması (AO).
// Ten (kafa) ağında: UV0.x = kaş koordinatı a (0.5 + a/4; a = kaşa dik, yarıkalınlık biriminde), UV0.y < 0 = üst kapak
// kenarı alanı (-1 kenar … 0 uzak; > 0 boyun ağırlığı). Kaş, kirpik çizgisi ve çil burada deriye boyanır (ayrı ağ yok).
// Saçta (sacParlak > 0) R,G,UV0.x teğettir: Kajiya-Kay benzeri iki parlak bant; UV0.y = 1 saç dibi kabuğu (kök rengi).
// Sakalda UV0.y kenar alfasıdır (kenarAlfa = 1).
// Işık sarmalı (wrap) ve gölge sınırında sıcak renk: ucuz alt yüzey saçılması (Pixar/Memoji yumuşaklığı).
// Doku (UV1, Rain dokuları — Rain Rig © Blender Foundation | cloud.blender.org, CC-BY 4.0):
//   tur 0 ten : RGB göreli renk ayrıntısı (0.5 = değişmez; ten rengiyle çarpılır), A = pürüzlülük
//   tur 1 göz : R iris maskesi, G iris deseni, B bebek maskesi (iris rengi 'renk')
//   tur 2 kumaş: R atlet dokusu, G fular dokusu (köşe R'si hangisi olduğunu seçer)
//   tur 3 saç : R Rain tutam ayrıntısı, G döşenebilir tel dokusu (UV1.x >= 2 ise; 0.5 = değişmez)
VARYING vec4 vrenk;
VARYING float vcil;
VARYING vec3 vteget;
VARYING vec2 vuv;
VARYING vec3 vpos;
VARYING float vb;
// (gozIris: iris merkezi u,v + yarıçap; Memoji3B.qml veri.gozIris)
vec3 tabanRenk;
vec3 gorus;
float aoDeger;
float puruzD;
float bebekD;
float islakD;
float sacDibi;
float kokD;
float disD;

float hash12(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void MAIN()
{
    vec4 vc = vrenk;
    vec3 c = renk.rgb;
    float sacMi = step(0.001, sacParlak);
    float bebek = 0.0; bebekD = 0.0; islakD = 0.0; kokD = 0.0; disD = 0.0;
    puruzD = puruz; sacDibi = 0.0;
    vec4 tx = texture(doku, vuv);
    if (tur > 0.5 && tur < 1.5) {
        // göz: Rain göz dokusundan iris/bebek maskeleri, iris seçilen renkte
        // iris diski parça başına doku koordinatından (merkez/yarıçap gozIris): kenarı pürüzsüz daire, göz akı temiz
        float ru = length(vuv - gozIris.xy) / gozIris.z;
        float ew = max(fwidth(ru), 0.012);
        float irisM = (1.0 - smoothstep(1.0 - ew, 1.0 + ew, ru)) * step(0.5, vc.g);
        float lim = smoothstep(0.72, 1.0, ru);                              // limbus: kenara doğru koyulaşan halka
        float ic = 1.0 - smoothstep(0.35, 0.75, ru);                        // bebek çevresi hafif aydınlık
        vec3 iris = c * (0.42 + 1.1 * tx.g) * (1.0 - 0.55 * lim) * (1.0 + 0.18 * ic);
        // alt yarıda yumuşak aydınlık hilal (kornea içinden kırılan ışık): göze derinlik ve ıslaklık verir
        vec2 du = (vuv - gozIris.xy) / gozIris.z;
        float hilal = smoothstep(0.25, 0.8, ru) * (1.0 - smoothstep(0.8, 1.0, ru)) * smoothstep(0.1, 0.9, -du.y / max(ru, 0.01));
        iris += c * 0.55 * hilal;
        c = mix(vec3(0.95, 0.94, 0.935), iris, irisM);
        bebek = max(smoothstep(0.995, 0.75, vc.r), smoothstep(0.2, 0.6, tx.b)); bebekD = bebek;
        c = mix(c, vec3(0.012, 0.01, 0.01), bebek);
        // göz akı kenara doğru çok hafif pembeleşip koyulaşır (küre hissi), iris çevresinde ince yumuşak gölge
        float ak = (1.0 - irisM);
        c *= 1.0 - 0.10 * ak * (1.0 - smoothstep(1.0, 1.35, ru));
        // üst kapak gölgesi ve köşe kararması (kapağın göze düşürdüğü temas gölgesi; bakışla birlikte doğru kalır)
        vec3 q = (vpos - vec3(sign(vpos.x) * gozMerkez.x, gozMerkez.y, gozMerkez.z)) / gozR;
        c *= (1.0 - 0.5 * smoothstep(-0.15, 0.7, q.y)) * (1.0 - 0.25 * smoothstep(0.45, 0.95, abs(q.x)));
        vc = vec4(0.0, 0.0, 1.0, 1.0);
    } else if (tur > 3.5) {
        // köşe rengi doğrudan (dişler, diş eti, dil). vcil = 1: diş — ağız içinin gölgesinde gri/metalik kalmasın diye
        // ışık daha çok sarar ve hafif kendi ışığı vardır (Memoji dişi: temiz, yumuşak beyaz)
        c = vc.rgb;
        disD = clamp(vcil, 0.0, 1.0);
        islakD = 0.6 * (1.0 - disD);
        vc = vec4(0.0, 0.0, 1.0, 1.0);
    } else if (tur < 0.5 && vuv.x > 3.5) {
        c = vec3(0.045, 0.035, 0.03);                         // kirpik şeridi (yalnız "Kirpikli" gözde dışarıda)
        puruzD = 0.8; bebekD = 0.9;
        vc = vec4(0.0, 0.0, vc.b, 1.0);
    } else {
        c = mix(c, dudakRenk.rgb, clamp(vc.r * dudakGuc * (1.0 - sacMi), 0.0, 1.0));
        c = mix(c, allikRenk.rgb, clamp(vc.g * allikGuc * (1.0 - sacMi), 0.0, 1.0));
        if (cilGuc > 0.0) {
            // çil: elmacık ve burun sırtında küçük, seyrek, yumuşak noktalar (doku koordinatına bağlı: ifadede kaymaz)
            vec3 ap = vec3(abs(vpos.x), vpos.y, vpos.z);
            vec3 q1 = (ap - vec3(0.34, -0.2, 0.8)) / vec3(0.17, 0.11, 0.4);
            vec3 q2 = (ap - vec3(0.0, -0.1, 0.95)) / vec3(0.1, 0.12, 0.3);
            float bol = clamp(exp(-dot(q1, q1)) + 0.8 * exp(-dot(q2, q2)), 0.0, 1.0);
            vec2 g = vuv * 230.0;
            vec2 ci = floor(g);
            float h = hash12(ci);
            float h2 = hash12(ci + 17.0);
            vec2 o = vec2(h2, hash12(ci + 41.0)) - 0.5;
            float r = length(fract(g) - 0.5 - o * 0.5);
            float nokta = (1.0 - smoothstep(0.1, 0.26, r)) * step(1.0 - bol * 0.4, h);
            float net = clamp(1.6 - length(fwidth(g)) * 1.5, 0.0, 1.0);
            float cil = mix(bol * 0.08, nokta * (0.5 + 0.4 * h2), net);
            c = mix(c, cilRenk.rgb, cil * cilGuc);
        }
        if (sacBoya > 0.0) {
            // saç çizgisi: kabuğun girdiği eğrinin altına kadar deri, saç kabuğuyla AYNI düz kök rengine boyanır;
            // aşağıda geniş, yumuşak ve ince tel tel biten bir geçiş (bant değil)
            float fi = atan(vpos.x, vpos.z);
            float cz = sacCizgi.x + sacCizgi.y * cos(fi) + sacCizgi.z * cos(2.0 * fi);
            float tel = 0.004 * sin(fi * 53.0) * sin(fi * 17.0 + 0.7);
            float y = vpos.y - cz + tel * smoothstep(-0.07, -0.02, vpos.y - cz);
            // kabuk kenarı (pürüzsüz, saç çizgisinin 0.03 üstünde) boyanın içinde kalır; boya kenarın hemen altında
            // kısa bir mesafede söner (sacGecis): geniş koyu bant yok, yalnız yumuşak kök geçişi
            float w = smoothstep(0.035 - sacGecis, 0.035, y);
            w = w * w * (3.0 - 2.0 * w);
            vec3 kul = vec3(abs(vpos.x), vpos.y, vpos.z) - kulakNokta.xyz;
            w *= smoothstep(0.24, 0.36, length(kul)) * sacBoya;
            w *= 1.0 - step(1.5, vuv.x);
            // saçın alna düşürdüğü yumuşak gölge: saç çizgisinin altında hafif, sıcak bir koyulaşma (saç–alın ton geçişi)
            float golge = smoothstep(-0.26, -0.03, y) * (1.0 - w) * smoothstep(0.24, 0.36, length(kul)) * sacBoya * (1.0 - step(1.5, vuv.x));
            c *= mix(vec3(1.0), vec3(0.86, 0.82, 0.8), golge);
            c = mix(c, sacBoyaRenk.rgb * 0.8, w * 0.95);
            sacDibi = w;
        }
        if (dokuGuc > 0.0) {
            if (tur < 0.5) {
                // kapak kenarı çevresinde doku ayrıntısı söner: Rain dokusunun pembe kapak içi şeridi kapalı gözde kapağın üstüne çıkıyordu
                float kapakYak = (vb < 0.0) ? smoothstep(0.0, 0.3, -vb) : 0.0;
                c *= mix(vec3(1.0), tx.rgb * 2.0, dokuGuc * (1.0 - 0.7 * sacDibi) * (1.0 - kapakYak));
                puruzD = puruz * mix(1.0, 0.45 + 1.1 * tx.a, dokuGuc);
                islakD = clamp(vc.r * dudakGuc * 1.6, 0.0, 1.0) * (1.0 - sacMi);
                puruzD = mix(puruzD, 0.26, islakD);
            } else if (tur < 2.5) {
                float d = mix(tx.r, tx.g, vc.r);
                c *= mix(1.0, 0.62 + 0.76 * d, dokuGuc);
            } else {
                // saç: Rain tutam dokusu yumuşatılmış (ince teller kırpışıp çamurlu girdap gibi görünüyordu);
                // tutam yönünde akan yumuşak şeritler kalır
                float d = vuv.x > 1.5 ? tx.g : texture(doku, vuv, 1.6).r;
                d = 0.5 + (d - 0.5) * (vuv.x > 1.5 ? (kenarAlfa > 0.5 ? 0.85 : 0.75) : 0.55);   // sakal: biraz daha belirgin kıl dokusu
                c *= mix(1.0, d * 2.0, dokuGuc);
            }
        }
        if (tur < 0.5 && kasGuc > 0.0) {
            // kaş: deriye boyanmış dolu, yumuşak kenarlı Memoji kaşı; içte dik, dışa doğru yatan ince kıl dokusu
            // Kaş koordinatları DOKU koordinatından (parça başına sürekli; veri.kasUV uydurması): köşe başına yazılan
            // koordinat kaba ağda aradeğerlenince kenar üçgen sınırlarında kırılıyordu (zigzag, köşeli kaş).
            float ks = abs(vuv.x - 0.5);
            float u = kasUB.x + kasUB.y * ks + kasUB.z * ks * ks + kasUB.w * vuv.y;
            float a = (vuv.y - (kasUA.x + kasUA.y * ks + kasUA.z * ks * ks + kasUA.w * ks * ks * ks)) / kasUH;
            float uc = clamp(u, 0.0, 1.0);
            float sh = kasBicim.z + kasBicim.w * sin(3.14159 * clamp(uc * 1.15, 0.0, 1.0));
            // gövde: iç uç yuvarlak (çeyrek daire), ortada dolgun, kuyruğa doğru akıcı biçimde sivrilen tek yumuşak biçim
            float ic = clamp((u + 0.01) / 0.2, 0.0, 1.0);
            float kuyruk = clamp((1.0 - u) / 0.62, 0.0, 1.0);
            float yari = mix(kasBicim.x, kasBicim.y, uc) * sqrt(ic * (2.0 - ic)) * (0.12 + 0.88 * kuyruk * (2.0 - kuyruk));   // türevi sürekli: köşe yok
            float am = a - sh + 0.5 * smoothstep(0.5, 1.0, u) * (1.0 - kuyruk) * kasBicim.y;   // kuyruk hafifçe aşağı süzülür
            float mes = (abs(am) - yari);                             // kenara işaretli uzaklık (yarıkalınlık birimi)
            float e = clamp(fwidth(am) * 1.0, 0.0, 0.4) + 0.10;
            // kenarda ince kıl uçları: kenar çizgisi kıl yönünde çok hafif dalgalanır (cetvelle çizilmiş gibi durmasın)
            float s1 = u * 54.0 + am * mix(2.0, 7.0, uc);
            float h1 = hash12(vec2(floor(s1), 3.0));
            float kil = 1.0 - smoothstep(0.1, 0.5, abs(fract(s1) - 0.5));
            float net = clamp(1.6 - fwidth(s1) * 2.5, 0.0, 1.0);
            mes += (0.5 - kil) * 0.035 * net * (0.4 + 1.2 * h1);
            float gov = 1.0 - smoothstep(-e, e, mes);
            gov *= smoothstep(-0.02, 0.02, u) * (1.0 - smoothstep(0.985, 1.03, u));
            gov *= smoothstep(0.3, 0.45, vpos.z);
            float ort = gov;
            // hacim: üst yarı ışık alır, alt kenar koyulaşır (kabartma hissi); içte çok hafif kıl dokusu
            float dik = clamp(am / max(yari, 0.05), -1.0, 1.0);
            vec3 kas = pow(ikinciRenk.rgb, vec3(1.1)) * (0.92 + 0.10 * dik - 0.06 * smoothstep(0.55, 1.0, -dik))
                       * (1.0 + 0.07 * (kil - 0.5) * net + 0.04 * (h1 - 0.5) * net);
            // kaşın altında deride çok hafif temas gölgesi (kaş deriden kabarık okunur)
            float altg = (1.0 - smoothstep(0.0, 0.55, mes)) * step(am, 0.0) * (1.0 - gov) * smoothstep(0.02, 0.1, u) * (1.0 - smoothstep(0.8, 1.0, u)) * smoothstep(0.3, 0.45, vpos.z);
            c *= 1.0 - 0.07 * altg * kasGuc;
            c = mix(c, kas, clamp(ort, 0.0, 1.0) * 0.97 * kasGuc);
            bebekD = max(bebekD, 0.85 * ort * kasGuc);
            puruzD = mix(puruzD, 0.85, ort);
        }
        if (tur < 0.5 && vb < 0.0) {
            // üst kapak kenarı: ince koyu kirpik çizgisi (açık gözde kapak kenarında, kapalı gözde kapanma çizgisi);
            // makyaj "göz kalemi" seçilince biraz kalınlaşır (yine ince)
            float d = (1.0 + vb) * 0.04;
            float t = mix(0.016, 0.024, kalem);
            float e = max(fwidth(d), 0.0012);
            float L = 1.0 - smoothstep(t - e, t + e, d);
            c = mix(c, vec3(0.045, 0.035, 0.03), L * 0.93);
            bebekD = max(bebekD, L);
        }
        if (tur > 2.5 && kenarAlfa < 0.5) {
            // saç dibi kabuğu: deriye boyanan saç çizgisiyle aynı kök rengi (renk sıçraması yok)
            kokD = clamp(vb, 0.0, 1.0);
            c = mix(c, renk.rgb * 0.8 * mix(1.0, tx.g * 2.0, 0.25), kokD);
        }
    }
    float ao = mix(1.0, (tur < 0.5) ? max(vc.b, 0.62) : vc.b, aoGuc * (1.0 - 0.6 * kokD));
    aoDeger = ao;
    c *= mix(1.0, ao, 0.85);
    // sakal: kenar alfası × tel dokusu (kenarda tel tel erir)
    float alfa = mix(1.0, vrenk.g, soluk) * mix(1.0, clamp(vb, 0.0, 1.0) * clamp(0.55 + 0.9 * (tx.g - 0.5) + 0.45 * clamp(vb, 0.0, 1.0), 0.0, 1.0), kenarAlfa) * alfaGuc;
    if (benek > 0.5) {
        // kirli sakal: düz yama yerine ince, seyrek kıl dipleri (noktalı); uzaktan yumuşak gölgeye döner
        // iki döndürülmüş, farklı ölçekli nokta katmanı: düzenli ızgara (kumaş dokusu) görünmez
        vec2 g = mat2(0.866, -0.5, 0.5, 0.866) * vuv * 210.0;
        vec2 g2 = mat2(0.602, 0.799, -0.799, 0.602) * vuv * 287.0 + 13.7;
        vec2 ci = floor(g), ci2 = floor(g2);
        float r = length(fract(g) - 0.5 - (vec2(hash12(ci + 17.0), hash12(ci + 41.0)) - 0.5) * 0.7);
        float r2 = length(fract(g2) - 0.5 - (vec2(hash12(ci2 + 5.0), hash12(ci2 + 29.0)) - 0.5) * 0.7);
        float nokta = max((1.0 - smoothstep(0.1, 0.34, r)) * step(0.3, hash12(ci)), (1.0 - smoothstep(0.1, 0.3, r2)) * step(0.45, hash12(ci2)));
        float net = clamp(1.7 - length(fwidth(g2)) * 1.6, 0.0, 1.0);
        alfa *= mix(0.8, 0.5 + 0.75 * nokta, net);
    }
    BASE_COLOR = vec4(c, clamp(alfa, 0.0, 1.0));
    tabanRenk = c;
    ROUGHNESS = puruzD; SPECULAR_AMOUNT = parlaklik * ao * (1.0 - sacMi) * (1.0 - bebekD) * (1.0 - sacDibi); METALNESS = 0.0;
    gorus = normalize(VIEW_VECTOR);
    float f = 1.0 - clamp(dot(normalize(NORMAL), gorus), 0.0, 1.0);
    EMISSIVE_COLOR = kenarRenk.rgb * pow(f, 2.6) * kenarGuc * ao * (1.0 - kokD) + c * 0.2 * disD;
}

void DIRECTIONAL_LIGHT()
{
    float ndl = dot(NORMAL, TO_LIGHT_DIR);
    float d = clamp((ndl + sarma) / (1.0 + sarma), 0.0, 1.0);
    // terminatör çevresinde sıcak, kırmızımsı geçiş (deri altı saçılma hissi)
    float sinir = smoothstep(0.0, 0.5, d) * (1.0 - smoothstep(0.3, 0.85, d));
    // ucuz SSS (ön-hesaplı rampa yerine kanal başına sarma): kırmızı ışık gölgeye daha derin taşar
    vec3 w3 = (sarma + 0.9 * disD) * mix(vec3(1.0), vec3(1.6, 0.85, 0.7), sss);
    vec3 d3 = clamp((vec3(ndl) + w3) / (vec3(1.0) + w3), 0.0, 1.0);
    vec3 l = BASE_COLOR.rgb * pow(d3, vec3(1.25)) + BASE_COLOR.rgb * sicak.rgb * sinir * 0.55;
    DIFFUSE += l * LIGHT_COLOR * SHADOW_CONTRIB;
    if (sacParlak > 0.0) {
        vec3 H = normalize(TO_LIGHT_DIR + gorus);
        vec3 t1 = normalize(vteget + NORMAL * 0.12);
        vec3 t2 = normalize(vteget - NORMAL * 0.18);
        float th1 = dot(t1, H), th2 = dot(t2, H);
        float s1 = pow(max(0.0, sqrt(max(0.0, 1.0 - th1 * th1))), 60.0);
        float s2 = pow(max(0.0, sqrt(max(0.0, 1.0 - th2 * th2))), 22.0);
        float gor = smoothstep(-0.1, 0.4, ndl) * aoDeger;
        vec3 acik = mix(BASE_COLOR.rgb, vec3(1.0), 0.45);
        vec3 spec = acik * s1 * 0.35 + BASE_COLOR.rgb * 1.4 * s2 * 0.3;
        DIFFUSE += spec * sacParlak * gor * (1.0 - kokD) * LIGHT_COLOR * SHADOW_CONTRIB;
        // koyu saç: ışık alan yüzlerde yumuşak, renksiz bir aydınlanma (siyah saç simsiyah kütle olmasın; tutam ve
        // bukle hacmi ışıkla okunur). Açık renklerde sıfıra iner; pişmiş AO ile çarpılır (oluklar koyu kalır).
        float koyu = 1.0 - smoothstep(0.015, 0.12, dot(BASE_COLOR.rgb, vec3(0.3, 0.59, 0.11)));
        DIFFUSE += vec3(0.034, 0.031, 0.03) * koyu * pow(d, 2.2) * aoDeger * aoDeger * (1.0 - kokD) * LIGHT_COLOR * SHADOW_CONTRIB;
    }
}

// Kendi parlaması: yumuşak Blinn tepe ışığı yalnızca 'parlaklik' ile (saçta 0 → beklenmedik pırıltı yok)
void SPECULAR_LIGHT()
{
    float g = parlaklik * aoDeger * (1.0 - step(0.001, sacParlak)) * (1.0 - bebekD) * (1.0 - sacDibi) * (1.0 + 1.4 * islakD);
    if (g <= 0.0) return;
    vec3 H = normalize(TO_LIGHT_DIR + gorus);
    float r = max(puruzD, 0.08);
    float e = 2.0 / (r * r * r * r) - 2.0;
    float ndl = clamp(dot(NORMAL, TO_LIGHT_DIR), 0.0, 1.0);
    float sp = pow(max(dot(NORMAL, H), 0.0), e) * (e + 8.0) / 25.13;
    SPECULAR += LIGHT_COLOR * SHADOW_CONTRIB * sp * ndl * g * 0.12;
}

void AMBIENT_LIGHT()
{
    float h = NORMAL.y * 0.5 + 0.5;
    vec3 ortam = mix(yerRenk.rgb, gokRenk.rgb, h);
    DIFFUSE += tabanRenk * (TOTAL_AMBIENT_COLOR + ortam * ortamGuc);
}
