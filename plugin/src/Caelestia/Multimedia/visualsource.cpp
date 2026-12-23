#include "visualsource.hpp"

#include <algorithm>
#include <qcoreevent.h>
#include <qmimedatabase.h>
#include <qquickwindow.h>
#include <qscopeguard.h>
#include <qvideoframe.h>
#include <qvideosink.h>

#include "imagecache.hpp"
#include "ktxencoder.hpp"
#include "remotecache.hpp"

namespace caelestia::shell::multimedia {

namespace {

constexpr int k_easeDuration = 200;
constexpr qreal k_minRate = 0.1;

} // namespace

VisualSource::VisualSource(QObject* parent)
    : QObject(parent) {
    m_player.setLoops(QMediaPlayer::Infinite);
    QObject::connect(&m_player, &QMediaPlayer::mediaStatusChanged, this, &VisualSource::onMediaStatusChanged);

    m_rateAnim.setDuration(k_easeDuration);
    QObject::connect(&m_rateAnim, &QVariantAnimation::valueChanged, this, [this](const QVariant& rate) {
        m_player.setPlaybackRate(rate.toReal());
        if (m_audioOutput) {
            const qreal gain = std::clamp((rate.toReal() - k_minRate) / (1.0 - k_minRate), 0.0, 1.0);
            m_audioOutput->setVolume(static_cast<float>(m_audioVolume * gain));
        }
    });
    QObject::connect(&m_rateAnim, &QVariantAnimation::finished, this, &VisualSource::onEaseFinished);

    m_unloadTimer.setSingleShot(true);
    QObject::connect(&m_unloadTimer, &QTimer::timeout, this, [this] {
        m_position = m_player.position();
        unload();
    });

    QObject::connect(RemoteCache::instance(), &RemoteCache::updated, this, [this](const QUrl& url, const QUrl& file) {
        if (QUrl(m_source) == url)
            setLocalPath(file.toLocalFile());
    });
}

VisualSource::Type VisualSource::type() const {
    return m_type;
}

bool VisualSource::videoReady() const {
    return m_videoReady;
}

QSize VisualSource::sourceSize() const {
    return m_sourceSize;
}

QRectF VisualSource::imageRect() const {
    return m_imageRect;
}

QUrl VisualSource::imagePath() const {
    return m_imagePath;
}

QString VisualSource::source() const {
    return m_source;
}

void VisualSource::setSource(const QString& source) {
    if (m_source == source)
        return;

    m_source = source;
    emit sourceChanged();

    const QUrl url(m_source);
    if (RemoteCache::isRemote(url)) {
        m_localPath.clear();
        load();
        RemoteCache::instance()->fetch(url).then(this, [this, url](const QUrl& file) {
            if (QUrl(m_source) == url)
                setLocalPath(file.toLocalFile());
        });
    } else {
        m_localPath = url.isLocalFile() ? url.toLocalFile() : m_source;
        load();
    }
}

void VisualSource::setLocalPath(const QString& path) {
    if (m_localPath == path)
        return;

    m_localPath = path;
    load();
}

void VisualSource::load() {
    const auto provider = QUrl(m_source).scheme() == u"image";
    const auto mime =
        m_localPath.isEmpty() || provider ? QString() : QMimeDatabase().mimeTypeForFile(m_localPath).name();
    // We don't use the mime type for svg checking because Qt doesn't.
    // See QQuickPixmap::isScalableImageFormat.
    const auto prettyPath = QUrl(m_source).path(QUrl::PrettyDecoded);
    m_scalable = provider || prettyPath.endsWith(u"svg") || prettyPath.endsWith(u"svgz") || prettyPath.endsWith(u"pdf");

    if (mime.startsWith(u"video/"))
        setType(Type::Live);
    else if (provider || mime.startsWith(u"image/") || mime == u"application/pdf")
        setType(Type::Still);
    else
        setType(Type::Unknown);

    ++m_generation;
    setVideoReady(false);
    m_key.clear();
    m_textureSize = {};
    m_preview.clear();
    m_position = 0;
    refresh();
    syncPlayer();
}

bool VisualSource::playing() const {
    return m_playing;
}

void VisualSource::setPlaying(bool playing) {
    if (m_playing == playing)
        return;

    m_playing = playing;
    emit playingChanged();
    syncPlayer();
    syncAudio();
}

bool VisualSource::audioEnabled() const {
    return m_audioEnabled;
}

void VisualSource::setAudioEnabled(bool audioEnabled) {
    if (m_audioEnabled == audioEnabled)
        return;

    m_audioEnabled = audioEnabled;
    emit audioEnabledChanged();
    syncAudio();
}

qreal VisualSource::audioVolume() const {
    return m_audioVolume;
}

void VisualSource::setAudioVolume(qreal audioVolume) {
    const qreal clamped = std::clamp(audioVolume, 0.0, 1.0);
    if (qFuzzyCompare(m_audioVolume + 1.0, clamped + 1.0))
        return;

    m_audioVolume = clamped;
    emit audioVolumeChanged();
    syncAudio();
}

int VisualSource::unloadDelay() const {
    return m_unloadTimer.interval();
}

void VisualSource::setUnloadDelay(int unloadDelay) {
    if (m_unloadTimer.interval() == unloadDelay)
        return;

    m_unloadTimer.setInterval(unloadDelay);
    emit unloadDelayChanged();
}

VisualSource::FillMode VisualSource::fillMode() const {
    return m_fillMode;
}

void VisualSource::setFillMode(FillMode fillMode) {
    if (m_fillMode == fillMode)
        return;

    m_fillMode = fillMode;
    emit fillModeChanged();
    refresh();
}

QObject* VisualSource::videoOutput() const {
    return m_videoOutput;
}

void VisualSource::setVideoOutput(QObject* videoOutput) {
    if (m_videoOutput == videoOutput)
        return;

    QObject::disconnect(m_sinkConn);
    m_videoOutput = videoOutput;
    emit videoOutputChanged();

    m_player.setVideoOutput(m_videoOutput);
    if (const auto* sink = m_player.videoSink())
        m_sinkConn = QObject::connect(
            sink, &QVideoSink::videoFrameChanged, this,
            [this](const QVideoFrame& frame) {
                if (!frame.isValid())
                    return;

                QMetaObject::invokeMethod(
                    this,
                    [this, generation = m_generation.load()] {
                        if (generation == m_generation && m_type == Type::Live)
                            onVideoFrame();
                    },
                    Qt::QueuedConnection);
            },
            Qt::DirectConnection);
}

QQuickItem* VisualSource::sizeSource() const {
    return m_sizeSource;
}

void VisualSource::setSizeSource(QQuickItem* sizeSource) {
    if (m_sizeSource == sizeSource)
        return;

    if (m_sizeSource)
        QObject::disconnect(m_sizeSource, nullptr, this, nullptr);

    m_sizeSource = sizeSource;
    emit sizeSourceChanged();

    if (m_sizeSource) {
        QObject::connect(m_sizeSource, &QQuickItem::widthChanged, this, &VisualSource::refresh);
        QObject::connect(m_sizeSource, &QQuickItem::heightChanged, this, &VisualSource::refresh);
        QObject::connect(m_sizeSource, &QQuickItem::windowChanged, this, &VisualSource::watchWindow);
    }
    watchWindow(m_sizeSource ? m_sizeSource->window() : nullptr);
}

bool VisualSource::eventFilter(QObject* watched, QEvent* event) {
    if (event->type() == QEvent::DevicePixelRatioChange)
        refresh();
    return QObject::eventFilter(watched, event);
}

void VisualSource::setType(Type type) {
    if (m_type == type)
        return;

    m_type = type;
    emit typeChanged();
}

void VisualSource::setVideoReady(bool videoReady) {
    if (m_videoReady == videoReady)
        return;

    m_videoReady = videoReady;
    emit videoReadyChanged();
}

void VisualSource::setSourceSize(const QSize& sourceSize) {
    if (m_sourceSize == sourceSize)
        return;

    m_sourceSize = sourceSize;
    emit sourceSizeChanged();
}

// Covers the item unless a crop can map the texture 1:1 onto device pixels
void VisualSource::updateImageRect() {
    QRectF rect;
    if (m_sizeSource) {
        const auto size = m_sizeSource->size();
        const auto* window = m_sizeSource->window();
        rect.setSize(size);

        if (window && !m_textureSize.isEmpty() && m_fillMode == FillMode::PreserveAspectCrop) {
            const auto dpr = window->devicePixelRatio();
            // Truncate the overflow like the cached crop does
            const QPoint origin(
                qRound((size.width() * dpr - m_bucket.width()) / 2) - (m_textureSize.width() - m_bucket.width()) / 2,
                qRound((size.height() * dpr - m_bucket.height()) / 2) -
                    (m_textureSize.height() - m_bucket.height()) / 2);
            rect = QRectF(QPointF(origin) / dpr, QSizeF(m_textureSize) / dpr);
        }
    }

    if (m_imageRect == rect)
        return;

    m_imageRect = rect;
    emit imageRectChanged();
}

void VisualSource::setImagePath(const QUrl& imagePath) {
    if (m_imagePath == imagePath)
        return;

    m_imagePath = imagePath;
    emit imagePathChanged();
}

void VisualSource::watchWindow(QQuickWindow* window) {
    QObject::disconnect(m_windowConn);
    if (m_window)
        m_window->removeEventFilter(this);

    m_window = window;
    if (window) {
        m_windowConn = QObject::connect(window, &QWindow::screenChanged, this, &VisualSource::refresh);
        window->installEventFilter(this);
    }
    refresh();
}

void VisualSource::refresh() {
    const auto updateRect = qScopeGuard([this] {
        updateImageRect();
    });

    const auto& path = m_localPath;
    if (path.isEmpty()) {
        setImagePath({});
        return;
    }

    if (!m_sizeSource) {
        setSourceSize({});
        setImagePath(m_type == Type::Live ? QUrl() : rawUrl());
        return;
    }

    const auto* window = m_sizeSource->window();
    if (!window || m_sizeSource->size().isEmpty())
        return;

    if (m_scalable || m_type == Type::Unknown) {
        setSourceSize(m_scalable ? m_sizeSource->size().toSize() : QSize());
        setImagePath(rawUrl());
        return;
    }

    const auto bucket = ImageCache::bucketFor((m_sizeSource->size() * window->devicePixelRatio()).toSize());
    const auto key = ImageCache::keyFor(path, bucket, aspectMode());
    if (key != m_key) {
        m_key = key;
        m_bucket = bucket;
        loadBucket(bucket);
    }
}

void VisualSource::loadBucket(const QSize& bucket) {
    auto* const cache = ImageCache::instance();
    const auto& path = m_localPath;
    const auto cached = cache->lookupSync(m_key);

    m_textureSize = bucket;

    if (m_type == Type::Live) {
        setSourceSize(bucket);
        m_preview = cached;
        setImagePath(m_videoReady ? QUrl() : cached);

        if (cached.isEmpty() && !m_videoReady)
            cache->storeVideo(m_key, path, bucket, aspectMode()).then(this, [this, key = m_key](bool stored) {
                if (stored && key == m_key)
                    onPreviewStored();
            });

        syncPlayer();
        return;
    }

    if (cached.isEmpty()) {
        cache->store(m_key, path, bucket, aspectMode());
        // Qt decodes the whole image, and scales before it transforms
        const auto cover = ktx::coverFor(path, bucket);
        if (m_fillMode == FillMode::PreserveAspectCrop && cover.size.isValid())
            m_textureSize = cover.size;
        setSourceSize(cover.transposed ? bucket.transposed() : bucket);
        setImagePath(QUrl::fromLocalFile(path));
    } else {
        setSourceSize(bucket);
        setImagePath(cached);
    }
}

void VisualSource::onPreviewStored() {
    m_preview = ImageCache::instance()->lookupSync(m_key);
    if (!m_videoReady)
        setImagePath(m_preview);
}

void VisualSource::onVideoFrame() {
    const auto held = m_rateAnim.state() == QAbstractAnimation::Running || m_unloadTimer.isActive();
    if (m_videoReady && (m_playing || held))
        return;

    setVideoReady(true);
    setImagePath({});

    if (!m_playing)
        unload();
}

void VisualSource::onMediaStatusChanged(QMediaPlayer::MediaStatus status) {
    // Stopping also reports LoadedMedia, so only react to loads started here
    if (status != QMediaPlayer::LoadedMedia || !m_loading)
        return;

    m_loading = false;
    if (m_position > 0)
        m_player.setPosition(m_position);

    if (m_playing) {
        syncAudio();
        m_player.setPlaybackRate(k_minRate);
        m_player.play();
        easeTo(1);
    } else {
        m_player.pause();
        syncAudio();
    }
}

void VisualSource::syncPlayer() {
    const auto url = m_type == Type::Live ? QUrl::fromLocalFile(m_localPath) : QUrl();
    if (!m_player.source().isEmpty() && m_player.source() != url)
        unload();

    if (url.isEmpty()) {
        releaseAudio();
        return;
    }

    if (m_player.source() == url) {
        if (m_loading)
            return;

        if (m_playing) {
            m_unloadTimer.stop();
            syncAudio();
            m_player.play();
            easeTo(1);
        } else if (m_videoReady) {
            easeTo(k_minRate);
        }

        return;
    }

    if (m_playing) {
        syncAudio();
        m_loading = true;
        m_player.setSource(url);
    }
}

void VisualSource::syncAudio() {
    const bool wantAudio = m_type == Type::Live && m_audioEnabled && m_audioVolume > 0.0 && m_playing;
    if (!wantAudio) {
        if (m_audioOutput) {
            if (!m_audioEnabled || m_audioVolume <= 0.0 || m_type != Type::Live || m_player.source().isEmpty()) {
                releaseAudio();
            } else {
                m_audioOutput->setMuted(true);
            }
        }
        return;
    }

    if (m_player.source().isEmpty() && !m_loading)
        return;

    if (!m_audioOutput) {
        m_audioOutput = std::make_unique<QAudioOutput>();
        m_player.setAudioOutput(m_audioOutput.get());
    }

    const qreal gain = m_rateAnim.state() == QAbstractAnimation::Running
        ? std::clamp((m_player.playbackRate() - k_minRate) / (1.0 - k_minRate), 0.0, 1.0)
        : 1.0;
    m_audioOutput->setMuted(false);
    m_audioOutput->setVolume(static_cast<float>(m_audioVolume * gain));
}

void VisualSource::releaseAudio() {
    if (!m_audioOutput)
        return;

    m_player.setAudioOutput(nullptr);
    m_audioOutput.reset();
}

void VisualSource::easeTo(qreal rate) {
    if (qFuzzyCompare(m_rateAnim.endValue().toReal() + 1.0, rate + 1.0))
        return;

    m_rateAnim.stop();
    m_rateAnim.setStartValue(m_player.playbackRate());
    m_rateAnim.setEndValue(rate);
    m_rateAnim.start();
}

void VisualSource::onEaseFinished() {
    if (m_playing) {
        if (m_audioOutput)
            m_audioOutput->setVolume(static_cast<float>(m_audioVolume));
        return;
    }

    m_player.pause();
    releaseAudio();
    m_unloadTimer.start();
}

void VisualSource::unload() {
    if (m_player.source().isEmpty()) {
        releaseAudio();
        return;
    }

    m_rateAnim.stop();
    m_rateAnim.setEndValue({});
    m_unloadTimer.stop();
    ++m_generation;
    releaseAudio();
    m_player.setSource({});
}

QUrl VisualSource::rawUrl() const {
    const QUrl url(m_source);
    if (RemoteCache::isRemote(url))
        return QUrl::fromLocalFile(m_localPath);
    return url.isLocalFile() || !url.scheme().isEmpty() ? url : QUrl::fromLocalFile(m_source);
}

Qt::AspectRatioMode VisualSource::aspectMode() const {
    switch (m_fillMode) {
    case FillMode::Stretch:
        return Qt::IgnoreAspectRatio;
    case FillMode::PreserveAspectFit:
        return Qt::KeepAspectRatio;
    case FillMode::PreserveAspectCrop:
        return Qt::KeepAspectRatioByExpanding;
    }

    Q_UNREACHABLE_RETURN(Qt::IgnoreAspectRatio);
}

} // namespace caelestia::shell::multimedia
