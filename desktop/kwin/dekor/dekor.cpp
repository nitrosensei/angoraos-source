// AngoraOS KWin pencere çerçevesi (KDecoration3 eklentisi).
// Kendi başlığını çizmeyen tüm uygulamalar (Qt/KDE, Electron, Java, Wine, X11) bu çerçeveyle açılır:
// solda trafik ışıkları (üstüne gelince işaretler), ortada başlık, yuvarlak üst köşeler, macOS gibi gölge.
#include <KDecoration3/DecoratedWindow>
#include <KDecoration3/Decoration>
#include <KDecoration3/DecorationButton>
#include <KDecoration3/DecorationButtonGroup>
#include <KDecoration3/DecorationSettings>
#include <KDecoration3/DecorationShadow>
#include <KPluginFactory>

#include <QFontMetricsF>
#include <QImage>
#include <QPainter>
#include <QPainterPath>

#include <algorithm>
#include <memory>
#include <vector>

namespace Angora
{
using namespace KDecoration3;

constexpr qreal BASLIK = 28;   // başlık çubuğu yüksekliği
constexpr qreal YARICAP = 10;  // üst köşe yarıçapı
constexpr qreal ALAN = 16;     // düğme tıklama alanı
constexpr qreal CAP = 12;      // düğme çapı
constexpr qreal ARALIK = 4;    // tıklama alanları arası (daireler arası 8)
constexpr qreal SOL = 10;      // soldan boşluk (daire 12 px'ten başlar)
constexpr qreal TUTAMAK = 6;   // pencere dışında boyutlandırma payı

static QPainterPath ustuYuvarlak(const QRectF &r, qreal y)
{
    QPainterPath p;
    p.moveTo(r.left(), r.bottom());
    p.lineTo(r.left(), r.top() + y);
    p.arcTo(QRectF(r.left(), r.top(), 2 * y, 2 * y), 180, -90);
    p.lineTo(r.right() - y, r.top());
    p.arcTo(QRectF(r.right() - 2 * y, r.top(), 2 * y, 2 * y), 90, -90);
    p.lineTo(r.right(), r.bottom());
    p.closeSubpath();
    return p;
}

// Yalnızca alfa kanalında 3 geçişli kutu bulanıklığı (Gauss'a yakın)
static void bulaniklastir(std::vector<int> &a, int w, int h, int r)
{
    std::vector<int> t(a.size());
    const int n = 2 * r + 1;
    for (int gecis = 0; gecis < 3; ++gecis) {
        for (int y = 0; y < h; ++y) {
            int top = 0;
            for (int x = -r; x <= r; ++x)
                top += a[y * w + std::clamp(x, 0, w - 1)];
            for (int x = 0; x < w; ++x) {
                t[y * w + x] = top / n;
                top += a[y * w + std::min(x + r + 1, w - 1)] - a[y * w + std::max(x - r, 0)];
            }
        }
        for (int x = 0; x < w; ++x) {
            int top = 0;
            for (int y = -r; y <= r; ++y)
                top += t[std::clamp(y, 0, h - 1) * w + x];
            for (int y = 0; y < h; ++y) {
                a[y * w + x] = top / n;
                top += t[std::min(y + r + 1, h - 1) * w + x] - t[std::max(y - r, 0) * w + x];
            }
        }
    }
}

static std::shared_ptr<DecorationShadow> golge(bool aktif)
{
    static std::shared_ptr<DecorationShadow> onbellek[2];
    auto &s = onbellek[aktif ? 1 : 0];
    if (s)
        return s;

    const int B = aktif ? 36 : 22;      // gölge yayılımı
    const int dy = aktif ? 12 : 6;      // aşağı kayma
    const int alfa = aktif ? 150 : 90;
    const int ic = int(2 * YARICAP) + 4;
    const int W = ic + 2 * B, H = ic + 2 * B + dy;

    QImage img(W, H, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    {
        QPainter p(&img);
        p.setRenderHint(QPainter::Antialiasing);
        p.setPen(Qt::NoPen);
        p.setBrush(QColor(0, 0, 0, alfa));
        p.drawPath(ustuYuvarlak(QRectF(B, B + dy, ic, ic), YARICAP));
    }
    std::vector<int> a(size_t(W) * H);
    for (int y = 0; y < H; ++y) {
        const QRgb *satir = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        for (int x = 0; x < W; ++x)
            a[y * W + x] = qAlpha(satir[x]);
    }
    bulaniklastir(a, W, H, std::max(1, B / 3));
    for (int y = 0; y < H; ++y) {
        QRgb *satir = reinterpret_cast<QRgb *>(img.scanLine(y));
        for (int x = 0; x < W; ++x)
            satir[x] = qRgba(0, 0, 0, a[y * W + x]);
    }

    const QRectF pencere(B, B, ic, ic);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    // İnce dış çizgi: pencereyi zeminden ayırır
    p.setPen(QPen(QColor(0, 0, 0, aktif ? 70 : 45), 1.0));
    p.setBrush(Qt::NoBrush);
    p.drawPath(ustuYuvarlak(pencere.adjusted(-0.5, -0.5, 0.5, 0.5), YARICAP + 0.5));
    // Pencerenin altını boşalt (yarı saydam pencerelerin altında gölge görünmesin)
    p.setCompositionMode(QPainter::CompositionMode_DestinationOut);
    p.setPen(Qt::NoPen);
    p.setBrush(Qt::black);
    p.drawPath(ustuYuvarlak(pencere, YARICAP));
    p.end();

    s = std::make_shared<DecorationShadow>();
    s->setPadding(QMarginsF(B, B, B, B + dy));
    s->setInnerShadowRect(pencere);
    s->setShadow(img);
    return s;
}

class Dekor : public Decoration
{
    Q_OBJECT
public:
    explicit Dekor(QObject *parent = nullptr, const QVariantList &args = QVariantList())
        : Decoration(parent, args)
    {
    }

    bool init() override;
    void paint(QPainter *p, const QRectF &alan) override;

    bool grupUstunde() const
    {
        if (!m_sol)
            return false;
        const auto dugmeler = m_sol->buttons();
        return std::any_of(dugmeler.begin(), dugmeler.end(), [](DecorationButton *b) {
            return b->isHovered();
        });
    }
    bool koyu() const
    {
        return window()->palette().color(QPalette::Window).lightness() < 128;
    }

private:
    void yerlesim();
    DecorationButtonGroup *m_sol = nullptr;
};

class Dugme : public DecorationButton
{
    Q_OBJECT
public:
    Dugme(DecorationButtonType tur, Dekor *d, QObject *parent)
        : DecorationButton(tur, d, parent)
    {
        setGeometry(QRectF(0, 0, ALAN, ALAN));
        // Grubun üstüne gelince üç düğmenin işaretleri birlikte görünür
        connect(this, &DecorationButton::hoveredChanged, d, [d] { d->update(); });
    }

    void paint(QPainter *p, const QRectF &) override
    {
        if (!isVisible())
            return;
        auto *d = static_cast<Dekor *>(decoration());
        const bool grup = d->grupUstunde() && isEnabled();
        const bool koyu = d->koyu();
        const QPointF m = geometry().center();
        const qreal r = CAP / 2;

        QColor renk;
        switch (type()) {
        case DecorationButtonType::Close:
            renk = QColor(0xFF, 0x5F, 0x57);
            break;
        case DecorationButtonType::Minimize:
            renk = QColor(0xFE, 0xBC, 0x2E);
            break;
        default:
            renk = QColor(0x28, 0xC8, 0x40);
        }
        if (!isEnabled() || (!d->window()->isActive() && !grup))
            renk = koyu ? QColor(0x4A, 0x4A, 0x4D) : QColor(0xD6, 0xD6, 0xD8);
        if (isPressed())
            renk = renk.darker(125);

        p->save();
        p->setRenderHint(QPainter::Antialiasing);
        p->setPen(QPen(QColor(0, 0, 0, 45), 0.5));
        p->setBrush(renk);
        p->drawEllipse(m, r, r);

        if (grup) {
            const QColor isaret(0, 0, 0, 150);
            QPen kalem(isaret, 1.2);
            kalem.setCapStyle(Qt::RoundCap);
            p->setPen(kalem);
            p->setBrush(Qt::NoBrush);
            switch (type()) {
            case DecorationButtonType::Close:
                p->drawLine(m + QPointF(-2.6, -2.6), m + QPointF(2.6, 2.6));
                p->drawLine(m + QPointF(2.6, -2.6), m + QPointF(-2.6, 2.6));
                break;
            case DecorationButtonType::Minimize:
                p->drawLine(m + QPointF(-3.2, 0), m + QPointF(3.2, 0));
                break;
            default:
                p->setPen(Qt::NoPen);
                p->setBrush(isaret);
                if (!isChecked()) { // büyüt: dışa bakan iki üçgen
                    p->drawPolygon(QPolygonF({m + QPointF(-3.0, 3.0), m + QPointF(-3.0, -1.3), m + QPointF(1.3, 3.0)}));
                    p->drawPolygon(QPolygonF({m + QPointF(3.0, -3.0), m + QPointF(3.0, 1.3), m + QPointF(-1.3, -3.0)}));
                } else { // geri al: içe bakan iki üçgen
                    p->drawPolygon(QPolygonF({m + QPointF(-0.6, 0.6), m + QPointF(-0.6, 4.0), m + QPointF(-4.0, 0.6)}));
                    p->drawPolygon(QPolygonF({m + QPointF(0.6, -0.6), m + QPointF(0.6, -4.0), m + QPointF(4.0, -0.6)}));
                }
            }
        }
        p->restore();
    }
};

bool Dekor::init()
{
    auto *w = window();

    m_sol = new DecorationButtonGroup(this);
    m_sol->setSpacing(ARALIK);
    for (auto tur : {DecorationButtonType::Close, DecorationButtonType::Minimize, DecorationButtonType::Maximize})
        m_sol->addButton(new Dugme(tur, this, m_sol));

    auto yenile = [this] { update(); };
    connect(w, &DecoratedWindow::widthChanged, this, &Dekor::yerlesim);
    connect(w, &DecoratedWindow::maximizedChanged, this, [this] { yerlesim(); update(); });
    connect(w, &DecoratedWindow::activeChanged, this, [this](bool aktif) { setShadow(golge(aktif)); update(); });
    connect(w, &DecoratedWindow::captionChanged, this, yenile);
    connect(w, &DecoratedWindow::paletteChanged, this, yenile);
    connect(settings().get(), &DecorationSettings::fontChanged, this, yenile);

    setOpaque(false);
    setShadow(golge(w->isActive()));
    yerlesim();
    return true;
}

void Dekor::yerlesim()
{
    auto *w = window();
    const bool buyuk = w->isMaximized();
    setBorders(QMarginsF(0, BASLIK, 0, 0));
    setResizeOnlyBorders(buyuk ? QMarginsF() : QMarginsF(TUTAMAK, TUTAMAK, TUTAMAK, TUTAMAK));
    setTitleBar(QRectF(0, 0, w->width(), BASLIK));
    m_sol->setPos(QPointF(SOL, (BASLIK - ALAN) / 2));
}

void Dekor::paint(QPainter *p, const QRectF &alan)
{
    auto *w = window();
    const bool aktif = w->isActive();
    const bool buyuk = w->isMaximized();
    const QPalette pal = w->palette();
    const QRectF baslik(0, 0, w->width(), BASLIK);
    const bool koyuTema = koyu();

    p->save();
    p->setRenderHint(QPainter::Antialiasing);
    p->setPen(Qt::NoPen);
    p->setBrush(pal.color(QPalette::Window));
    if (buyuk)
        p->drawRect(baslik);
    else
        p->drawPath(ustuYuvarlak(baslik, YARICAP));

    // Koyu temada üst kenarda ince ışık, altta ayırıcı çizgi
    if (koyuTema && !buyuk) {
        p->setPen(QPen(QColor(255, 255, 255, 22), 1.0));
        p->setBrush(Qt::NoBrush);
        p->drawPath(ustuYuvarlak(baslik.adjusted(0.5, 0.5, -0.5, 0), YARICAP - 0.5));
    }
    p->setPen(QPen(QColor(0, 0, 0, koyuTema ? 110 : 35), 1.0));
    p->drawLine(QPointF(0, BASLIK - 0.5), QPointF(w->width(), BASLIK - 0.5));

    // Başlık: pencereye göre ortalı, düğmelerle çakışmaz
    const qreal kenar = m_sol->geometry().right() + 12;
    const QRectF yaziAlani(kenar, 0, w->width() - 2 * kenar, BASLIK);
    if (yaziAlani.width() > 20) {
        QFont f = settings()->font();
        f.setWeight(QFont::DemiBold);
        p->setFont(f);
        QColor yazi = pal.color(QPalette::WindowText);
        if (!aktif)
            yazi.setAlphaF(0.45);
        p->setPen(yazi);
        const QString metin = QFontMetricsF(f).elidedText(w->caption(), Qt::ElideRight, yaziAlani.width());
        p->drawText(yaziAlani, Qt::AlignCenter, metin);
    }
    p->restore();

    m_sol->paint(p, alan);
}

} // namespace Angora

K_PLUGIN_FACTORY_WITH_JSON(AngoraDekorFabrika, "angora.json", registerPlugin<Angora::Dekor>();)

#include "dekor.moc"
