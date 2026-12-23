#pragma once

#include <qaudiooutput.h>
#include <qmediaplayer.h>
#include <qobject.h>
#include <qpointer.h>
#include <qqmlintegration.h>
#include <qquickitem.h>
#include <qrect.h>
#include <qsize.h>
#include <qtimer.h>
#include <qurl.h>
#include <qvariantanimation.h>

#include <atomic>
#include <memory>

namespace caelestia::shell::multimedia {

class VisualSource : public QObject {
    Q_OBJECT
    QML_NAMED_ELEMENT(VisualSource)

    Q_PROPERTY(caelestia::shell::multimedia::VisualSource::Type type READ type NOTIFY typeChanged)
    Q_PROPERTY(bool videoReady READ videoReady NOTIFY videoReadyChanged)
    // The decode size for imagePath, in logical pixels for scalable sources and device pixels otherwise
    Q_PROPERTY(QSize sourceSize READ sourceSize NOTIFY sourceSizeChanged)
    // Where to draw the image or video in sizeSource, may overflow it so the texture maps 1:1 to device pixels
    Q_PROPERTY(QRectF imageRect READ imageRect NOTIFY imageRectChanged)
    // The path to the image (source or a cached file when type is Still), or preview if type is Live.
    // The preview is cleared when the video is ready.
    Q_PROPERTY(QUrl imagePath READ imagePath NOTIFY imagePathChanged)
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool playing READ playing WRITE setPlaying NOTIFY playingChanged)
    Q_PROPERTY(bool audioEnabled READ audioEnabled WRITE setAudioEnabled NOTIFY audioEnabledChanged)
    Q_PROPERTY(qreal audioVolume READ audioVolume WRITE setAudioVolume NOTIFY audioVolumeChanged)
    // How long a paused video stays loaded, in milliseconds
    Q_PROPERTY(int unloadDelay READ unloadDelay WRITE setUnloadDelay NOTIFY unloadDelayChanged)
    Q_PROPERTY(caelestia::shell::multimedia::VisualSource::FillMode fillMode READ fillMode WRITE setFillMode NOTIFY
            fillModeChanged)
    // A QML VideoOutput element from QtMultimedia
    Q_PROPERTY(QObject* videoOutput READ videoOutput WRITE setVideoOutput NOTIFY videoOutputChanged)
    // A QML item to use for the size of the loaded media
    Q_PROPERTY(QQuickItem* sizeSource READ sizeSource WRITE setSizeSource NOTIFY sizeSourceChanged)

public:
    enum class Type : quint8 {
        Unknown,
        Still,
        Live,
    };
    Q_ENUM(Type)

    enum class FillMode : quint8 {
        Stretch = 0,
        PreserveAspectFit,
        PreserveAspectCrop,
    };
    Q_ENUM(FillMode)

    explicit VisualSource(QObject* parent = nullptr);

    [[nodiscard]] Type type() const;
    [[nodiscard]] bool videoReady() const;
    [[nodiscard]] QSize sourceSize() const;
    [[nodiscard]] QRectF imageRect() const;
    [[nodiscard]] QUrl imagePath() const;

    [[nodiscard]] QString source() const;
    void setSource(const QString& source);

    [[nodiscard]] bool playing() const;
    void setPlaying(bool playing);

    [[nodiscard]] bool audioEnabled() const;
    void setAudioEnabled(bool audioEnabled);

    [[nodiscard]] qreal audioVolume() const;
    void setAudioVolume(qreal audioVolume);

    [[nodiscard]] int unloadDelay() const;
    void setUnloadDelay(int unloadDelay);

    [[nodiscard]] FillMode fillMode() const;
    void setFillMode(FillMode fillMode);

    [[nodiscard]] QObject* videoOutput() const;
    void setVideoOutput(QObject* videoOutput);

    [[nodiscard]] QQuickItem* sizeSource() const;
    void setSizeSource(QQuickItem* sizeSource);

    bool eventFilter(QObject* watched, QEvent* event) override;

signals:
    void typeChanged();
    void videoReadyChanged();
    void sourceSizeChanged();
    void imageRectChanged();
    void imagePathChanged();
    void sourceChanged();
    void playingChanged();
    void audioEnabledChanged();
    void audioVolumeChanged();
    void unloadDelayChanged();
    void fillModeChanged();
    void videoOutputChanged();
    void sizeSourceChanged();

private:
    void setType(Type type);
    void setVideoReady(bool videoReady);
    void setSourceSize(const QSize& sourceSize);
    void updateImageRect();
    void setImagePath(const QUrl& imagePath);
    void load();
    void setLocalPath(const QString& path);
    void refresh();
    void loadBucket(const QSize& bucket);
    void watchWindow(QQuickWindow* window);
    void onPreviewStored();
    void onVideoFrame();
    void onMediaStatusChanged(QMediaPlayer::MediaStatus status);
    void syncPlayer();
    void syncAudio();
    void releaseAudio();
    void easeTo(qreal rate);
    void onEaseFinished();
    void unload();
    [[nodiscard]] QUrl rawUrl() const;
    [[nodiscard]] Qt::AspectRatioMode aspectMode() const;

    Type m_type = Type::Unknown;
    bool m_videoReady = false;
    QSize m_sourceSize;
    QRectF m_imageRect;
    bool m_scalable = false;
    QUrl m_imagePath;
    QString m_source;
    QString m_localPath;
    bool m_playing = false;
    bool m_audioEnabled = false;
    qreal m_audioVolume = 0.5;
    FillMode m_fillMode = FillMode::PreserveAspectCrop;
    QObject* m_videoOutput = nullptr;
    QQuickItem* m_sizeSource = nullptr;
    QString m_key;
    QSize m_bucket;
    QSize m_textureSize;
    QUrl m_preview;
    qint64 m_position = 0;
    bool m_loading = false;
    std::atomic<quint32> m_generation = 0;
    QPointer<QQuickWindow> m_window;
    QMetaObject::Connection m_windowConn;
    QMetaObject::Connection m_sinkConn;
    QMediaPlayer m_player;
    std::unique_ptr<QAudioOutput> m_audioOutput;
    QVariantAnimation m_rateAnim;
    QTimer m_unloadTimer;
};

} // namespace caelestia::shell::multimedia
