// AngoraOS: Qt 6 Wayland istemci tarafı pencere çerçevesi (QT_WAYLAND_DECORATION=angora)
//
// Pencereyi bileşik yönetici çizmiyorsa (mobil: phoc; sunucu tarafı çerçeve yok) başka kaynaklı Qt uygulamalarının
// başlık çubuğu. KWin çerçevemiz (desktop/kwin/dekor/dekor.cpp) ve kendi uygulamalarımızın Pencere.qml/Isiklar.qml'i
// ile aynı: 28 px başlık, 10 px üst köşe, soldaki 12 px kırmızı/sarı/yeşil daireler (8 px aralık), işaretler yalnız
// düğmelerin üstüne gelince, odakta olmayan pencerede gri; başlık ortada Inter yarı kalın.
// Renkler Angora.Tema (desktop/qml/Angora/Tema.qml) ile aynı; koyu/açık ve düğme düzeni xdg-desktop-portal'dan
// (org.freedesktop.appearance color-scheme, org.gnome.desktop.wm.preferences button-layout) canlı okunur.
// Tablet kipinde düğme düzeni boştur (":"): ekranı kaplayan pencerenin başlık çubuğu tümden gizlenir (iPad gibi).
// Qt'nın adwaita çerçevesinden (qtwayland 6.8, LGPL-3.0 / GPL-2.0 / GPL-3.0) uyarlanmıştır.

#include <QtCore/QDateTime>
#include <QtCore/QTimer>
#include <QtDBus/QDBusArgument>
#include <QtDBus/QDBusConnection>
#include <QtDBus/QDBusMessage>
#include <QtDBus/QDBusPendingCallWatcher>
#include <QtDBus/QDBusPendingReply>
#include <QtDBus/QDBusVariant>
#include <QtDBus/QDBusMetaType>
#include <QtGui/QFontMetricsF>
#include <QtGui/QGuiApplication>
#include <QtGui/QPainter>
#include <QtGui/QPainterPath>
#include <QtGui/qpa/qwindowsysteminterface.h>

#include <QtWaylandClient/private/qwaylandabstractdecoration_p.h>
#include <QtWaylandClient/private/qwaylanddecorationplugin_p.h>
#include <QtWaylandClient/private/qwaylandshellsurface_p.h>
#include <QtWaylandClient/private/qwaylandwindow_p.h>

QT_BEGIN_NAMESPACE

using namespace Qt::StringLiterals;

namespace QtWaylandClient {

constexpr int BASLIK = 28;      // başlık çubuğu yüksekliği
constexpr qreal YARICAP = 10;   // üst köşe yarıçapı
constexpr qreal ALAN = 16;      // düğme tıklama alanı (fare)
constexpr qreal DOKUNMA = 26;   // düğme tıklama alanı (parmak)
constexpr qreal CAP = 12;       // düğme çapı
constexpr qreal ARALIK = 4;     // tıklama alanları arası (daireler arası 8)
constexpr qreal SOL = 10;       // kenardan boşluk
constexpr int GOLGE = 14;       // gölge payı (aynı zamanda boyutlandırma tutamağı)

static const QDBusArgument &operator>>(const QDBusArgument &a, QMap<QString, QVariantMap> &m)
{
    a.beginMap();
    m.clear();
    while (!a.atEnd()) {
        QString k;
        QVariantMap v;
        a.beginMapEntry();
        a >> k >> v;
        a.endMapEntry();
        m.insert(k, v);
    }
    a.endMap();
    return a;
}

static QPainterPath ustuYuvarlak(const QRectF &r, qreal y)
{
    QPainterPath p;
    if (y <= 0) {
        p.addRect(r);
        return p;
    }
    p.moveTo(r.left(), r.bottom());
    p.lineTo(r.left(), r.top() + y);
    p.arcTo(QRectF(r.left(), r.top(), 2 * y, 2 * y), 180, -90);
    p.lineTo(r.right() - y, r.top());
    p.arcTo(QRectF(r.right() - 2 * y, r.top(), 2 * y, 2 * y), 90, -90);
    p.lineTo(r.right(), r.bottom());
    p.closeSubpath();
    return p;
}

class AngoraDekor : public QWaylandAbstractDecoration
{
    Q_OBJECT
public:
    enum Dugme { Yok = -1, Kapat = 0, Kucult = 1, Buyut = 2 };

    AngoraDekor()
    {
        m_font = QFont(u"Inter"_s, 10);
        m_font.setWeight(QFont::DemiBold);
        m_sonTik = QDateTime::currentDateTime();
        ayarlariYukle();
    }

protected:
    QMargins margins(MarginsType tur = Full) const override
    {
        const bool golgesiz = buyukMu();
        const int g = golgesiz ? 0 : GOLGE;
        const int b = baslikGizli() ? 0 : BASLIK;
        if (tur == ShadowsOnly)
            return QMargins(g, g, g, g);
        if (tur == ShadowsExcluded)
            return QMargins(0, b, 0, 0);
        return QMargins(g, g + b, g, g);
    }

    void paint(QPaintDevice *aygit) override
    {
        const QRect yuzey = waylandWindow()->windowContentGeometry() + margins(ShadowsOnly);
        const QMargins g = margins(ShadowsOnly);
        const QRectF cerceve = QRectF(yuzey).adjusted(g.left(), g.top(), -g.right(), -g.bottom());
        const bool aktif = waylandWindow()->windowStates() & Qt::WindowActive;
        const bool buyuk = buyukMu();
        const qreal r = buyuk ? 0 : YARICAP;

        QPainter p(aygit);
        p.setRenderHint(QPainter::Antialiasing);

        // Gölge: kendi çerçevemizi çizmeyen phoc'ta pencereyi zeminden ayırır (KWin çerçevesindeki gölgeye benzer)
        if (!buyuk) {
            p.setBrush(Qt::NoBrush);
            const int tepe = aktif ? 46 : 26;
            for (int i = GOLGE; i >= 1; --i) {
                const qreal t = 1.0 - qreal(i) / GOLGE;
                p.setPen(QPen(QColor(0, 0, 0, int(tepe * t * t)), 1.0));
                const QRectF h = cerceve.adjusted(-i + 0.5, -i + 0.5 + i * 0.25, i - 0.5, i - 0.5 + i * 0.25);
                p.drawRoundedRect(h, r + i * 0.6, r + i * 0.6);
            }
            // İnce dış çizgi (KWin çerçevesi ve Pencere.qml gibi)
            p.setPen(QPen(m_koyu ? QColor(0, 0, 0, 0x55) : QColor(0, 0, 0, 0x33), 1.0));
            QPainterPath dis = ustuYuvarlak(cerceve.adjusted(-0.5, -0.5, 0.5, 0.5), r + 0.5);
            p.drawPath(dis);
        }
        if (baslikGizli())
            return;

        const QRectF baslik(cerceve.left(), cerceve.top(), cerceve.width(), BASLIK);
        p.setPen(Qt::NoPen);
        p.setBrush(zemin());
        p.drawPath(ustuYuvarlak(baslik, r));
        if (m_koyu && !buyuk) {
            p.setPen(QPen(QColor(255, 255, 255, 22), 1.0));
            p.setBrush(Qt::NoBrush);
            p.drawPath(ustuYuvarlak(baslik.adjusted(0.5, 0.5, -0.5, 0), r - 0.5));
        }
        p.setPen(QPen(QColor(0, 0, 0, m_koyu ? 110 : 35), 1.0));
        p.drawLine(QPointF(baslik.left(), baslik.bottom() - 0.5), QPointF(baslik.right(), baslik.bottom() - 0.5));

        // Başlık: pencereye göre ortalı, düğmelerle çakışmaz
        const QString metin = waylandWindow()->windowTitle();
        const qreal pay = SOL + 3 * ALAN + 2 * ARALIK + 12;
        const QRectF yaziAlani = baslik.adjusted(pay, 0, -pay, 0);
        if (!metin.isEmpty() && yaziAlani.width() > 20) {
            QColor yazi = m_koyu ? QColor(0xF5, 0xF5, 0xF7) : QColor(0x1D, 0x1D, 0x1F);
            if (!aktif)
                yazi.setAlphaF(0.45);
            p.setFont(m_font);
            p.setPen(yazi);
            p.drawText(yaziAlani, Qt::AlignCenter, QFontMetricsF(m_font).elidedText(metin, Qt::ElideRight, yaziAlani.width()));
        }

        for (Dugme d : {Kapat, Kucult, Buyut})
            if (m_sira.contains(d))
                dugmeCiz(&p, d, aktif);
    }

    bool handleMouse(QWaylandInputDevice *aygit, const QPointF &yer, const QPointF &, Qt::MouseButtons b,
                     Qt::KeyboardModifiers) override
    {
        const QRect yuzey = waylandWindow()->windowContentGeometry() + margins(ShadowsOnly);
        const QMargins g = margins(ShadowsOnly);
        const QRectF cerceve = QRectF(yuzey).adjusted(g.left(), g.top(), -g.right(), -g.bottom());
        const QRectF baslik(cerceve.left(), cerceve.top(), cerceve.width(), baslikGizli() ? 0 : BASLIK);

        if (!cerceve.contains(yer)) {
            // Gölge payı: boyutlandırma (köşelerde iki yön)
            Qt::Edges k;
            const qreal kose = 16;
            if (yer.x() < cerceve.left() + (yer.y() < cerceve.top() || yer.y() > cerceve.bottom() ? kose : 0))
                k |= Qt::LeftEdge;
            if (yer.x() > cerceve.right() - (yer.y() < cerceve.top() || yer.y() > cerceve.bottom() ? kose : 0))
                k |= Qt::RightEdge;
            if (yer.y() < cerceve.top() + (yer.x() < cerceve.left() || yer.x() > cerceve.right() ? kose : 0))
                k |= Qt::TopEdge;
            if (yer.y() > cerceve.bottom() - (yer.x() < cerceve.left() || yer.x() > cerceve.right() ? kose : 0))
                k |= Qt::BottomEdge;
            uzerinde(Yok, false);
#if QT_CONFIG(cursor)
            Qt::CursorShape s = Qt::ArrowCursor;
            if (k == (Qt::LeftEdge | Qt::TopEdge) || k == (Qt::RightEdge | Qt::BottomEdge))
                s = Qt::SizeFDiagCursor;
            else if (k == (Qt::RightEdge | Qt::TopEdge) || k == (Qt::LeftEdge | Qt::BottomEdge))
                s = Qt::SizeBDiagCursor;
            else if (k & (Qt::LeftEdge | Qt::RightEdge))
                s = Qt::SizeHorCursor;
            else if (k)
                s = Qt::SizeVerCursor;
            waylandWindow()->setMouseCursor(aygit, s);
#endif
            if (k && !buyukMu())
                startResize(aygit, k, b);
        } else if (baslik.contains(yer)) {
#if QT_CONFIG(cursor)
            waylandWindow()->restoreMouseCursor(aygit);
#endif
            const Dugme d = dugmeBul(yer, ALAN);
            uzerinde(d, grupAlani().contains(yer));
            if (d != Yok) {
                if (isLeftClicked(b)) {
                    m_basili = d;
                    yenidenCiz();
                } else if (isLeftReleased(b)) {
                    if (m_basili == d)
                        uygula(d);
                    m_basili = Yok;
                    yenidenCiz();
                }
            } else if (isLeftClicked(b) && ciftTik(yer)) {
                window()->setWindowStates(window()->windowStates() ^ Qt::WindowMaximized);
            } else if (b == Qt::RightButton) {
                showWindowMenu(aygit);
            } else {
                startMove(aygit, b);
            }
        } else {
            uzerinde(Yok, false);
#if QT_CONFIG(cursor)
            waylandWindow()->restoreMouseCursor(aygit);
#endif
        }
        if (isLeftReleased(b) && m_basili != Yok) {
            m_basili = Yok;
            yenidenCiz();
        }
        setMouseButtons(b);
        return false;
    }

    bool handleTouch(QWaylandInputDevice *aygit, const QPointF &yer, const QPointF &, QEventPoint::State durum,
                     Qt::KeyboardModifiers) override
    {
        if (durum != QEventPoint::Pressed || baslikGizli())
            return false;
        const QMargins g = margins(ShadowsOnly);
        if (yer.y() < g.top() || yer.y() > g.top() + BASLIK)
            return false;
        const Dugme d = dugmeBul(yer, DOKUNMA);
        if (d != Yok)
            uygula(d);
        else
            waylandWindow()->shellSurface()->move(aygit);
        return true;
    }

private Q_SLOTS:
    void ayarDegisti(const QString &grup, const QString &anahtar, const QDBusVariant &deger)
    {
        if (grup == "org.freedesktop.appearance"_L1 && anahtar == "color-scheme"_L1) {
            m_koyu = deger.variant().toUInt() == 1;
            yenidenCiz();
        } else if (grup == "org.gnome.desktop.wm.preferences"_L1 && anahtar == "button-layout"_L1) {
            duzenKur(deger.variant().toString());
        }
    }

private:
    bool buyukMu() const
    {
        return (waylandWindow()->windowStates() & (Qt::WindowMaximized | Qt::WindowFullScreen))
                || waylandWindow()->toplevelWindowTilingStates() != QWaylandWindow::WindowNoState;
    }
    // Tablet kipi: düğme yok ve pencere ekranı kaplıyor → başlık çubuğu da yok (uygulama tam ekran, iPad gibi)
    bool baslikGizli() const { return m_sira.isEmpty() && buyukMu(); }

    QColor zemin() const { return m_koyu ? QColor(0x1E, 0x1E, 0x20) : QColor(0xF5, 0xF5, 0xF7); }

    // Açılışta eşzamanlı okunur (en çok 800 ms): ilk boyutlandırma doğru başlık yüksekliğiyle yapılsın. Eskiden yanıt
    // sonradan geliyordu; tablet kipinde pencere önce başlıklı boyutlanıp sonra yeniden boyutlanıyordu.
    // waylandWindow() kurucuda henüz yok: burada yalnız değerler okunur, çizim/boyut işi yapılmaz.
    void ayarlariYukle()
    {
        qDBusRegisterMetaType<QMap<QString, QVariantMap>>();
        auto bag = QDBusConnection::sessionBus();
        QDBusMessage m = QDBusMessage::createMethodCall(u"org.freedesktop.portal.Desktop"_s, u"/org/freedesktop/portal/desktop"_s,
                                                        u"org.freedesktop.portal.Settings"_s, u"ReadAll"_s);
        m << QStringList{u"org.gnome.desktop.wm.preferences"_s, u"org.freedesktop.appearance"_s};
        QDBusPendingReply<QMap<QString, QVariantMap>> y = bag.call(m, QDBus::Block, 800);
        if (y.isValid()) {
            const auto a = y.value();
            m_koyu = a.value(u"org.freedesktop.appearance"_s).value(u"color-scheme"_s).toUInt() == 1;
            const QVariant d = a.value(u"org.gnome.desktop.wm.preferences"_s).value(u"button-layout"_s);
            if (d.isValid())
                m_sira = siraCoz(d.toString());
        } else {
            // Portal yoğunken (yük altındaki telefon/tablet) süre yetmeyebilir: yanıt gelince yine uygulanır
            auto *izle = new QDBusPendingCallWatcher(bag.asyncCall(m), this);
            connect(izle, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
                QDBusPendingReply<QMap<QString, QVariantMap>> g = *w;
                if (g.isValid() && waylandWindow()) {
                    const auto a = g.value();
                    m_koyu = a.value(u"org.freedesktop.appearance"_s).value(u"color-scheme"_s).toUInt() == 1;
                    const QVariant d = a.value(u"org.gnome.desktop.wm.preferences"_s).value(u"button-layout"_s);
                    if (d.isValid())
                        duzenKur(d.toString());
                    yenidenCiz();
                }
                w->deleteLater();
            });
        }
        bag.connect(QString(), u"/org/freedesktop/portal/desktop"_s, u"org.freedesktop.portal.Settings"_s,
                    u"SettingChanged"_s, this, SLOT(ayarDegisti(QString, QString, QDBusVariant)));
    }

    static QList<Dugme> siraCoz(const QString &duzen)
    {
        QList<Dugme> s;
        for (const QString &parca : duzen.split(QLatin1Char(':'))) {
            for (const QString &ad : parca.split(QLatin1Char(','))) {
                const QString a = ad.trimmed();
                if (a == "close"_L1)
                    s.append(Kapat);
                else if (a == "minimize"_L1)
                    s.append(Kucult);
                else if (a == "maximize"_L1)
                    s.append(Buyut);
            }
        }
        return s;
    }

    // "close,minimize,maximize:" → soldan sıra. Düğmeler sağdaysa da AngoraOS düzeninde solda çizilir
    // (kabuk ve KWin çerçevesi hep soldadır); boş düzen (":") tablet kipidir.
    void duzenKur(const QString &duzen)
    {
        const bool eskiGizli = baslikGizli();
        const int eskiUst = margins().top();
        m_sira = siraCoz(duzen);
        if (eskiGizli != baslikGizli()) {
            // Başlık çubuğu açılıp kapanınca yüzey boyu aynı kalsın: içerik başlık kadar uzar/kısalır
            const int fark = eskiUst - margins().top();
            QMetaObject::invokeMethod(this, [this, fark] {
                QRect gm = waylandWindow()->geometry();
                gm.setHeight(gm.height() + fark);
                waylandWindow()->setGeometry(gm);
                yenidenCiz();
            }, Qt::QueuedConnection);
        }
        yenidenCiz();
    }

    QPointF dugmeMerkezi(Dugme d) const
    {
        const QMargins g = margins(ShadowsOnly);
        const int i = m_sira.indexOf(d);
        return QPointF(g.left() + SOL + ALAN / 2 + i * (ALAN + ARALIK), g.top() + BASLIK / 2.0);
    }
    QRectF grupAlani() const
    {
        const QMargins g = margins(ShadowsOnly);
        return QRectF(g.left() + SOL - 4, g.top(), m_sira.size() * (ALAN + ARALIK) + 8, BASLIK);
    }
    Dugme dugmeBul(const QPointF &yer, qreal alan) const
    {
        for (Dugme d : m_sira) {
            const QPointF m = dugmeMerkezi(d);
            if (QRectF(m.x() - alan / 2, m.y() - alan / 2, alan, alan).contains(yer))
                return d;
        }
        return Yok;
    }

    void dugmeCiz(QPainter *p, Dugme d, bool aktif)
    {
        const QPointF m = dugmeMerkezi(d);
        const qreal r = CAP / 2;
        static const QColor renkler[3] = {QColor(0xFF, 0x5F, 0x57), QColor(0xFE, 0xBC, 0x2E), QColor(0x28, 0xC8, 0x40)};
        static const QColor kenarlar[3] = {QColor(0xE0, 0x44, 0x3E), QColor(0xDE, 0xA1, 0x23), QColor(0x1A, 0xAB, 0x29)};
        QColor renk = renkler[d];
        QColor kenar = kenarlar[d];
        if (!aktif && !m_grup) {
            renk = m_koyu ? QColor(0x4A, 0x4A, 0x4D) : QColor(0xD6, 0xD6, 0xD8);
            kenar = Qt::transparent;
        }
        if (m_basili == d)
            renk = renk.darker(125);
        p->save();
        p->setPen(QPen(kenar, 0.5));
        p->setBrush(renk);
        p->drawEllipse(m, r, r);
        if (m_grup) {
            const QColor isaret(0, 0, 0, 150);
            QPen kalem(isaret, 1.2);
            kalem.setCapStyle(Qt::RoundCap);
            p->setPen(kalem);
            p->setBrush(Qt::NoBrush);
            if (d == Kapat) {
                p->drawLine(m + QPointF(-2.6, -2.6), m + QPointF(2.6, 2.6));
                p->drawLine(m + QPointF(2.6, -2.6), m + QPointF(-2.6, 2.6));
            } else if (d == Kucult) {
                p->drawLine(m + QPointF(-3.2, 0), m + QPointF(3.2, 0));
            } else {
                p->setPen(Qt::NoPen);
                p->setBrush(isaret);
                if (!(waylandWindow()->windowStates() & Qt::WindowMaximized)) {
                    p->drawPolygon(QPolygonF({m + QPointF(-3.0, 3.0), m + QPointF(-3.0, -1.3), m + QPointF(1.3, 3.0)}));
                    p->drawPolygon(QPolygonF({m + QPointF(3.0, -3.0), m + QPointF(3.0, 1.3), m + QPointF(-1.3, -3.0)}));
                } else {
                    p->drawPolygon(QPolygonF({m + QPointF(-0.6, 0.6), m + QPointF(-0.6, 4.0), m + QPointF(-4.0, 0.6)}));
                    p->drawPolygon(QPolygonF({m + QPointF(0.6, -0.6), m + QPointF(0.6, -4.0), m + QPointF(4.0, -0.6)}));
                }
            }
        }
        p->restore();
    }

    void uygula(Dugme d)
    {
        if (d == Kapat)
            QWindowSystemInterface::handleCloseEvent(window());
        else if (d == Kucult)
            window()->setWindowState(Qt::WindowMinimized);
        else if (d == Buyut)
            window()->setWindowStates(window()->windowStates() ^ Qt::WindowMaximized);
        m_grup = false;
        m_ustteki = Yok;
    }

    void uzerinde(Dugme d, bool grup)
    {
        if (d == m_ustteki && grup == m_grup)
            return;
        m_ustteki = d;
        m_grup = grup;
        yenidenCiz();
    }

    bool ciftTik(const QPointF &yer)
    {
        const QDateTime simdi = QDateTime::currentDateTime();
        const bool cift = m_sonTik.msecsTo(simdi) <= 500 && (m_sonYer - yer).manhattanLength() <= 10;
        m_sonTik = simdi;
        m_sonYer = yer;
        return cift;
    }

    void yenidenCiz() const
    {
        if (waylandWindow()->decoration())
            waylandWindow()->decoration()->update();
        waylandWindow()->window()->requestUpdate();
    }

    QList<Dugme> m_sira = {Kapat, Kucult, Buyut};
    bool m_koyu = true;
    bool m_grup = false;
    Dugme m_ustteki = Yok;
    Dugme m_basili = Yok;
    QDateTime m_sonTik;
    QPointF m_sonYer;
    QFont m_font;
};

class AngoraDekorEklentisi : public QWaylandDecorationPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QWaylandDecorationFactoryInterface_iid FILE "angora.json")
public:
    QWaylandAbstractDecoration *create(const QString &anahtar, const QStringList &) override
    {
        if (!anahtar.compare("angora"_L1, Qt::CaseInsensitive))
            return new AngoraDekor();
        return nullptr;
    }
};

} // namespace QtWaylandClient

QT_END_NAMESPACE

#include "dekor.moc"
