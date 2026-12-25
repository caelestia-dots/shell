#include <qatomic.h>
#include <qcolor.h>
#include <qimage.h>
#include <qpixmap.h>
#include <qqmlcomponent.h>
#include <qqmlengine.h>
#include <qquickimageprovider.h>
#include <qtemporarydir.h>
#include <qtest.h>
#include <qthread.h>
#include <qthreadpool.h>

#include <memory>

using namespace Qt::StringLiterals;

namespace {

struct Requests {
    QAtomicInt active;
    QAtomicInt total;
    QAtomicInt overlaps;
};

// Stands in for Quickshell's icon provider, which is not thread-safe. The id is the colour to return.
class SlowProvider : public QQuickImageProvider {
public:
    SlowProvider(ImageType type, Requests* requests)
        : QQuickImageProvider(type)
        , m_requests(requests) {}

    QImage requestImage(const QString& id, QSize* size, const QSize& requestedSize) override {
        if (m_requests->active.fetchAndAddOrdered(1) > 0)
            m_requests->overlaps.ref();
        m_requests->total.ref();
        QThread::msleep(5);

        QImage image(requestedSize.isEmpty() ? QSize(16, 16) : requestedSize, QImage::Format_ARGB32_Premultiplied);
        image.fill(QColor::fromString(id.section(u'/', 0, 0)));
        *size = image.size();

        m_requests->active.deref();
        return image;
    }

    QPixmap requestPixmap(const QString& id, QSize* size, const QSize& requestedSize) override {
        return QPixmap::fromImage(requestImage(id, size, requestedSize));
    }

private:
    Requests* m_requests;
};

class TestVisualAnalyser : public QObject {
    Q_OBJECT

public:
    static void initMain() {
        static const QTemporaryDir k_cache;
        qputenv("QT_QPA_PLATFORM", "offscreen");
        qputenv("XDG_CACHE_HOME", k_cache.path().toUtf8());
    }

private slots:
    void init();
    void cleanup();

    // Qt Test requires the _data suffix
    // NOLINTNEXTLINE(readability-identifier-naming)
    static void neverOverlapsAsyncImages_data() { providerTypes(); }

    void neverOverlapsAsyncImages();

    // NOLINTNEXTLINE(readability-identifier-naming)
    static void rapidSourceChanges_data() { providerTypes(); }

    void rapidSourceChanges();

    // NOLINTNEXTLINE(readability-identifier-naming)
    static void clearedWhilePending_data() { providerTypes(); }

    void clearedWhilePending();

    // NOLINTNEXTLINE(readability-identifier-naming)
    static void destroyedWhilePending_data() { providerTypes(); }

    void destroyedWhilePending();

private:
    static void providerTypes();
    [[nodiscard]] std::unique_ptr<QObject> create(const QByteArray& body);
    [[nodiscard]] bool idle() const;

    Requests m_requests;
    std::unique_ptr<QQmlEngine> m_engine;
};

void TestVisualAnalyser::providerTypes() {
    QTest::addColumn<QQmlImageProviderBase::ImageType>("type");
    QTest::newRow("image") << QQmlImageProviderBase::Image;
    QTest::newRow("pixmap") << QQmlImageProviderBase::Pixmap;
}

void TestVisualAnalyser::init() {
    QFETCH(const QQmlImageProviderBase::ImageType, type);

    m_requests.active = 0;
    m_requests.total = 0;
    m_requests.overlaps = 0;
    m_engine = std::make_unique<QQmlEngine>();
    m_engine->addImportPath(QStringLiteral(QML_IMPORT_DIR));
    m_engine->addImageProvider(u"slow"_s, new SlowProvider(type, &m_requests));
}

void TestVisualAnalyser::cleanup() {
    // Pool threads must be done with the provider before the engine deletes it
    QThreadPool::globalInstance()->waitForDone();
    m_engine.reset();
}

std::unique_ptr<QObject> TestVisualAnalyser::create(const QByteArray& body) {
    QQmlComponent component(m_engine.get());
    component.setData("import QtQuick\nimport Caelestia.Multimedia\n" + body, QUrl());
    std::unique_ptr<QObject> object(component.create());
    if (!object)
        qWarning().noquote() << component.errorString();
    return object;
}

bool TestVisualAnalyser::idle() const {
    return m_requests.active == 0 && QThreadPool::globalInstance()->activeThreadCount() == 0;
}

void TestVisualAnalyser::neverOverlapsAsyncImages() {
    // Every analyser runs while the other images are still loading, as in the system tray
    const auto root = create(R"(
        Item {
            id: root

            property int analysed

            Repeater {
                model: 10

                Image {
                    id: image

                    required property int index

                    asynchronous: true
                    source: "image://slow/red/" + index

                    VisualAnalyser {
                        source: image.source
                        onDominantColourChanged: root.analysed++
                    }
                }
            }
        }
    )");
    QVERIFY(root);

    QTRY_COMPARE(root->property("analysed").toInt(), 10);
    QCOMPARE(m_requests.overlaps.loadRelaxed(), 0);
}

void TestVisualAnalyser::rapidSourceChanges() {
    const auto analyser = create("VisualAnalyser {}");
    QVERIFY(analyser);

    for (int i = 0; i < 30; i++) {
        analyser->setProperty("source", u"image://slow/blue/%1"_s.arg(i));
        if (i % 3 == 0)
            QTest::qWait(2);
    }
    analyser->setProperty("source", u"image://slow/red"_s);

    const auto isRed = [&analyser] {
        const auto colour = analyser->property("dominantColour").value<QColor>();
        return colour.isValid() && colour.red() > colour.blue();
    };
    QTRY_VERIFY(isRed());

    // No late result from an earlier source may replace it
    QTRY_VERIFY(idle());
    QTest::qWait(20);
    QVERIFY(isRed());
    QCOMPARE(m_requests.overlaps.loadRelaxed(), 0);
}

void TestVisualAnalyser::clearedWhilePending() {
    const auto analyser = create("VisualAnalyser { source: 'image://slow/red' }");
    QVERIFY(analyser);
    QTRY_VERIFY(analyser->property("dominantColour").value<QColor>().isValid());
    const auto colour = analyser->property("dominantColour").value<QColor>();

    // The QML callers clear the source while their image loads, which must not reset the colour on screen
    analyser->setProperty("source", u"image://slow/blue"_s);
    analyser->setProperty("source", QString());
    QTest::qWait(50);
    QTRY_VERIFY(idle());
    QCOMPARE(analyser->property("dominantColour").value<QColor>(), colour);
}

void TestVisualAnalyser::destroyedWhilePending() {
    for (int i = 0; i < 30; i++) {
        auto analyser = create("VisualAnalyser {}");
        QVERIFY(analyser);
        analyser->setProperty("source", u"image://slow/red/%1"_s.arg(i));
        // Vary how far the request gets: queued, inside the provider, or being analysed
        QTest::qWait(i % 10);
        analyser.reset();
    }

    QTRY_VERIFY(idle());
    QTest::qWait(20);
    QVERIFY(m_requests.total > 0);
    QCOMPARE(m_requests.overlaps.loadRelaxed(), 0);
}

} // namespace

QTEST_MAIN(TestVisualAnalyser)

#include "tst_visualanalyser.moc"
