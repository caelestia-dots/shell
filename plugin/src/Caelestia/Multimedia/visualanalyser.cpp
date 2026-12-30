#include "visualanalyser.hpp"

#include <qqmlengine.h>
#include <qquickimageprovider.h>
#include <qsize.h>
#include <qtconcurrentrun.h>

#include "remotecache.hpp"

namespace caelestia::shell::multimedia {

namespace {

constexpr QSize k_providerSize(64, 64);

} // namespace

VisualAnalyser::VisualAnalyser(QObject* parent)
    : QObject(parent) {
    QObject::connect(RemoteCache::instance(), &RemoteCache::updated, this, [this](const QUrl& url, const QUrl& file) {
        if (QUrl(m_source) == url)
            analyse(file.toLocalFile());
    });
}

QString VisualAnalyser::source() const {
    return m_source;
}

void VisualAnalyser::setSource(const QString& source) {
    if (m_source == source)
        return;

    m_source = source;
    emit sourceChanged();

    if (m_complete)
        resolve();
}

void VisualAnalyser::classBegin() {}

void VisualAnalyser::componentComplete() {
    m_complete = true;
    resolve();
}

void VisualAnalyser::resolve() {
    if (m_analysis.dominant.isValid()) {
        m_analysis = {};
        emit dominantColourChanged();
        emit luminanceChanged();
    }
    if (m_source.isEmpty())
        return;

    const auto source =
        m_source.startsWith(u"image://icon//") ? m_source.sliced(QStringView(u"image://icon/").size()) : m_source;
    const QUrl url(source);
    if (RemoteCache::isRemote(url)) {
        RemoteCache::instance()->fetch(url).then(this, [this, url](const QUrl& file) {
            if (QUrl(m_source) == url) // image://icon// can't be remote, so this is fine
                analyse(file.toLocalFile());
        });
    } else if (url.scheme() == u"image") {
        analyseProvider(url);
    } else {
        analyse(url.isLocalFile() ? url.toLocalFile() : source);
    }
}

void VisualAnalyser::analyse(const QString& path) {
    if (!path.isEmpty())
        apply(media::analyseForPath(path));
}

void VisualAnalyser::analyseProvider(const QUrl& url) {
    const auto* engine = qmlEngine(this);
    if (!engine)
        return;

    auto* const base = engine->imageProvider(url.host());
    if (!base)
        return;

    // Keep the ?path= / ?fallback= query, drop only scheme, host and leading slash
    const auto id = url.toString(QUrl::RemoveScheme | QUrl::RemoveAuthority).mid(1);

    QImage image;
    if (base->imageType() == QQmlImageProviderBase::Image) {
        auto* const provider = static_cast<QQuickImageProvider*>(base);
        image = provider->requestImage(id, nullptr, k_providerSize).copy();
    } else if (base->imageType() == QQmlImageProviderBase::Pixmap) {
        auto* const provider = static_cast<QQuickImageProvider*>(base);
        image = provider->requestPixmap(id, nullptr, k_providerSize).toImage();
    }

    if (image.isNull())
        return;

    apply(QtConcurrent::run([image = std::move(image)] {
        return media::analyseImage(image);
    }));
}

void VisualAnalyser::apply(QFuture<media::Analysis> future) {
    future.then(this, [this, source = m_source](media::Analysis analysis) {
        if (source != m_source)
            return;

        m_analysis = std::move(analysis);
        emit dominantColourChanged();
        emit luminanceChanged();
    });
}

QColor VisualAnalyser::dominantColour() const {
    return m_analysis.dominant;
}

qreal VisualAnalyser::luminance() const {
    return m_analysis.luminance;
}

} // namespace caelestia::shell::multimedia
