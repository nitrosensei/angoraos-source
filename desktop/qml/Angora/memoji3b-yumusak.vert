// Memoji 3B yumuşak malzeme: köşe rengi ve çil kanalını parça gölgelendiricisine taşır.
// Saçta (sacParlak > 0) R,G ve UV0.x saç tutamının teğetini taşır (uret.py teget_renk).
// UV0.y: boyun ağırlığı. Kafa ağı boynu da içerir; baş dönerken boyun köşeleri boyunDuzelt ile
// dönüşün çoğunu geri alır (boyun gövdeyi izler, baş serbest döner). UV1: doku koordinatı (Rain dokuları).
VARYING vec4 vrenk;
VARYING float vcil;
VARYING vec3 vteget;
VARYING vec2 vuv;
VARYING vec3 vpos;
VARYING float vb;

void MAIN()
{
    vrenk = COLOR;
    vcil = UV0.x;
    vuv = UV1;
    float w = UV0.y;
    vpos = VERTEX;                 // nesne uzayı (göz kapağı gölgesi, saç çizgisi)
    vb = w;                        // kafa dışı ağlarda boyunDuzelt birim: UV0.y kenar alfası olarak kullanılır
    if (w > 0.0) {
        vec4 q = boyunDuzelt * vec4(VERTEX, 1.0);
        vec3 m = mix(VERTEX, q.xyz, w);
        // dönme ekseni (x = 0, z = -0.12) çevresinde yarıçap korunur: büyük açıda (başörtüsü, baş 70° dönük)
        // doğrusal karışım kumaşı eksene doğru daraltıp alttaki kıyafeti dışarı taşırıyordu
        vec2 ra = VERTEX.xz - vec2(0.0, -0.12);
        vec2 rq = q.xz - vec2(0.0, -0.12);
        vec2 rm = m.xz - vec2(0.0, -0.12);
        float lm = length(rm);
        if (lm > 1e-4) m.xz = vec2(0.0, -0.12) + rm * (mix(length(ra), length(rq), w) / lm);
        VERTEX = m;
        NORMAL = normalize(mix(NORMAL, mat3(boyunDuzelt) * NORMAL, w));
    }
    vec3 t = vec3(COLOR.r, COLOR.g, UV0.x) * 2.0 - 1.0;
    vteget = normalize(mat3(MODEL_MATRIX) * t + vec3(0.0, 0.0, 1e-5));
    POSITION = MODELVIEWPROJECTION_MATRIX * vec4(VERTEX, 1.0);
}
