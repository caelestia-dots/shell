#include "notifdata.hpp"

#include <qbuffer.h>
#include <qcryptographichash.h>
#include <qdatetime.h>
#include <qfile.h>
#include <qimage.h>
#include <qimagereader.h>
#include <qloggingcategory.h>
#include <qmetaobject.h>
#include <qqml.h>
#include <qquickimageprovider.h>
#include <qtconcurrentrun.h>
#include <quuid.h>

#include <caelestia/utils/process.hpp>

#include <algorithm>

#include "config/rootnodes.hpp"
#include "util/i18n.hpp"

namespace {

Q_LOGGING_CATEGORY(lcNotifData, "caelestia.notifs.data", QtInfoMsg)

}

namespace caelestia::shell::models {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr int k_cacheVersion = 1;
constexpr QSize k_cacheSize(128, 128);

template <typename T> bool assign(T& field, const T& value) {
    if (field == value)
        return false;
    field = value;
    return true;
}

QString normaliseAppIcon(const QString& icon) {
    const QUrl url(icon);
    return url.isLocalFile() ? url.toLocalFile() : icon;
}

utils::FileCache& imageCache() {
    static utils::FileCache s_cache(u"notifs/images"_s, 512ll * 1024 * 1024, {}, k_cacheVersion);
    return s_cache;
}

QString keyForImage(const QImage& image) {
    if (image.isNull())
        return {};

    QCryptographicHash hash(QCryptographicHash::Sha256);
    hash.addData(u"%1x%2|%3|"_s
            .arg(QString::number(image.width()), QString::number(image.height()), QString::number(image.format()))
            .toUtf8());
    hash.addData(QByteArrayView(reinterpret_cast<const char*>(image.constBits()), image.sizeInBytes()));
    return QString::fromLatin1(hash.result().toHex());
}

QByteArray encodeImage(const QImage& image) {
    QByteArray bytes;
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::WriteOnly);
    image.save(&buffer, "PNG");
    return bytes;
}

// Smallest size covering k_cacheSize, never upscaled
QSize cacheSizeFor(const QSize& size) {
    const auto scaled = size.scaled(k_cacheSize, Qt::KeepAspectRatioByExpanding);
    return scaled.width() < size.width() ? scaled : size;
}

QByteArray readThumbnail(QFile& file) {
    const auto readRaw = [&file] {
        file.seek(0);
        return file.readAll();
    };

    QImageReader reader(&file);
    const auto size = reader.size();
    const auto scaled = cacheSizeFor(size);
    if (!size.isValid() || scaled == size)
        return readRaw();

    reader.setScaledSize(scaled);
    const auto image = reader.read();
    return image.isNull() ? readRaw() : encodeImage(image);
}

QString thumbnailKey(const QString& path) {
    return utils::Cache::keyForPath(path, QString::number(k_cacheSize.width()));
}

} // namespace

NotifAction::NotifAction(NotifData* parent, QString identifier, QString text, QObject* backer)
    : m_parent(parent)
    , m_backer(backer)
    , m_identifier(std::move(identifier))
    , m_text(std::move(text)) {}

QString NotifAction::identifier() const {
    return m_identifier;
}

QString NotifAction::text() const {
    return m_text;
}

void NotifAction::invoke() {
    if (m_parent) {
        const auto argv = m_parent->hints().value(u"x-caelestia-action-"_s + m_identifier).toStringList();
        if (!argv.isEmpty()) {
            utils::execDetached(argv.first(), argv.mid(1));
            return;
        }
    }

    if (m_backer)
        QMetaObject::invokeMethod(m_backer, "invoke");
    else if (m_parent)
        m_parent->dismiss();
}

NotifData::NotifData(QObject* parent)
    : util::RefGated(parent)
    , m_createdAt(QDateTime::currentMSecsSinceEpoch())
    , m_id(QUuid::createUuid().toString(QUuid::WithoutBraces))
    , m_expireTimeout(config::ConfigSingleton::instance()->notifs()->defaultExpireTimeout()) {}

NotifData::NotifData(QObject* backer, QObject* parent)
    : NotifData(parent) {
    m_backer = backer;
    m_backer->setProperty("tracked", true);
    m_transient = m_backer->property("transient").toBool();

    QObject::connect(m_backer, &QObject::destroyed, this, [this] {
        m_backer = nullptr;
    });

    syncFromBacker();
    connectBacker();
}

QString NotifData::id() const {
    return m_id;
}

QString NotifData::summary() const {
    return m_summary;
}

QString NotifData::body() const {
    return m_body;
}

QString NotifData::appIcon() const {
    return m_appIcon;
}

QString NotifData::appName() const {
    return m_appName;
}

QString NotifData::image() const {
    return m_image;
}

QVariantMap NotifData::hints() const {
    return m_hints;
}

int NotifData::progress() const {
    return m_progress;
}

int NotifData::expireTimeout() const {
    return m_expireTimeout;
}

bool NotifData::hasCustomTimeout() const {
    return m_hasCustomTimeout;
}

bool NotifData::transient() const {
    return m_transient;
}

NotifData::Urgency NotifData::urgency() const {
    return m_urgency;
}

bool NotifData::resident() const {
    return m_resident;
}

bool NotifData::hasActionIcons() const {
    return m_hasActionIcons;
}

QList<NotifAction> NotifData::actions() const {
    return m_actions;
}

QString NotifData::timeStr() const {
    return m_timeStr;
}

qint64 NotifData::createdAt() const {
    return m_createdAt;
}

void NotifData::dismiss() {
    if (released())
        return;

    if (m_backer)
        QMetaObject::invokeMethod(m_backer, "dismiss");
    else
        onBackerClosed();
}

void NotifData::invokeDefaultAction() {
    if (m_actions.isEmpty())
        return;

    const auto it = std::ranges::find(m_actions, u"default"_s, &NotifAction::identifier);
    auto action = it == m_actions.end() ? m_actions.first() : *it;
    action.invoke();
}

bool NotifData::isSameImage(const QString& path) const {
    return path == m_image || path == m_originalImage;
}

bool NotifData::isSameAppIcon(const QString& path) const {
    return path == m_appIcon || path == m_originalAppIcon;
}

void NotifData::refreshTimeStr() {
    const auto mins = (QDateTime::currentMSecsSinceEpoch() - m_createdAt) / 60000;
    const auto hours = mins / 60;
    const auto days = hours / 24;

    QString str;
    if (mins < 1)
        str = util::i18n::mark(u"now"_s);
    else if (days > 0)
        str = util::i18n::markCtx(u"%1d"_s, u"abbreviated notification age, days"_s, { QString::number(days) });
    else if (hours > 0)
        str = util::i18n::markCtx(u"%1h"_s, u"abbreviated notification age, hours"_s, { QString::number(hours) });
    else
        str = util::i18n::markCtx(u"%1m"_s, u"abbreviated notification age, minutes"_s, { QString::number(mins) });

    if (assign(m_timeStr, str))
        emit timeStrChanged();
}

int NotifData::timeStrInterval() const {
    const auto mins = (QDateTime::currentMSecsSinceEpoch() - m_createdAt) / 60000;
    if (mins < 1)
        return 5000;
    if (mins >= 1440)
        return 3600000;
    if (mins >= 60)
        return 300000;
    return mins < 10 ? 30000 : 60000;
}

void NotifData::syncFromBacker() {
    if (!m_backer)
        return;

    bool dirty = false;

    if (assign(m_summary, m_backer->property("summary").toString())) {
        dirty = true;
        emit summaryChanged();
    }
    if (assign(m_body, m_backer->property("body").toString())) {
        dirty = true;
        emit bodyChanged();
    }
    if (assign(m_originalAppIcon, normaliseAppIcon(m_backer->property("appIcon").toString()))) {
        m_appIcon = m_originalAppIcon;
        dirty = true;
        cacheIcon();
        emit appIconChanged();
    }
    if (assign(m_appName, m_backer->property("appName").toString())) {
        dirty = true;
        emit appNameChanged();
    }
    if (assign(m_originalImage, m_backer->property("image").toString())) {
        m_image = m_originalImage;
        dirty = true;
        cacheImage();
        emit imageChanged();
    }
    if (assign(m_hints, m_backer->property("hints").toMap()))
        emit hintsChanged();
    if (const auto value = m_hints.value(u"value"_s); assign(m_progress, value.isValid() ? value.toInt() : -1)) {
        dirty = true;
        emit progressChanged();
    }
    if (const auto timeout = static_cast<int>(m_backer->property("expireTimeout").toReal() * 1000); timeout > 0) {
        m_hasCustomTimeout = true;
        if (assign(m_expireTimeout, timeout)) {
            dirty = true;
            emit expireTimeoutChanged();
        }
    }
    if (assign(m_urgency, m_backer->property("urgency").value<Urgency>())) {
        dirty = true;
        emit urgencyChanged();
    }
    if (assign(m_resident, m_backer->property("resident").toBool())) {
        dirty = true;
        emit residentChanged();
    }
    if (assign(m_hasActionIcons, m_backer->property("hasActionIcons").toBool())) {
        dirty = true;
        emit hasActionIconsChanged();
    }
    if (assign(m_actions, readBackerActions())) {
        dirty = true;
        emit actionsChanged();
    }

    if (dirty)
        emit changed();
}

void NotifData::onBackerClosed() {
    release();
    emit closed();
}

void NotifData::connectBacker() {
    if (!m_backer)
        return;

    const auto* const backerMeta = m_backer->metaObject();
    const auto* const meta = metaObject();
    const auto sync = meta->method(meta->indexOfSlot("syncFromBacker()"));
    const auto closedSlot = meta->method(meta->indexOfSlot("onBackerClosed()"));

    for (int i = backerMeta->methodOffset(); i < backerMeta->methodCount(); ++i) {
        const auto signal = backerMeta->method(i);
        if (signal.methodType() != QMetaMethod::Signal)
            continue;

        if (signal.name() == "closed")
            QObject::connect(m_backer, signal, this, closedSlot);
        else if (signal.name().endsWith("Changed"))
            QObject::connect(m_backer, signal, this, sync);
    }
}

QList<NotifAction> NotifData::readBackerActions() {
    if (!m_backer)
        return {};

    const auto list = m_backer->property("actions").toList();
    QList<NotifAction> actions;
    actions.reserve(list.size());

    for (const auto& item : list) {
        auto* const action = item.value<QObject*>();
        if (!action)
            continue;

        actions.emplaceBack(
            this, action->property("identifier").toString(), action->property("text").toString(), action);
    }

    return actions;
}

void NotifData::cacheIcon() {
    if (m_appIcon.isEmpty() || m_appIcon.startsWith(imageCache().dir()))
        return;

    const QUrl url(m_appIcon);
    const auto path = url.isLocalFile() ? url.toLocalFile() : m_appIcon;
    if (!path.startsWith(u'/'))
        return;

    auto file = std::make_shared<QFile>(path);
    if (!file->open(QIODevice::ReadOnly))
        return;

    storeImage(m_appIcon, thumbnailKey(path), [file = std::move(file)] {
        return readThumbnail(*file);
    });
}

void NotifData::cacheImage() {
    if (m_image.isEmpty() || m_image.startsWith(imageCache().dir()))
        return;

    const auto source =
        m_image.startsWith(u"image://icon//") ? m_image.sliced(QStringView(u"image://icon/").size()) : m_image;
    const QUrl url(source);
    if (url.scheme() != u"image") {
        const auto path = url.isLocalFile() ? url.toLocalFile() : source;
        auto file = std::make_shared<QFile>(path);
        if (!file->open(QIODevice::ReadOnly))
            return;

        storeImage(m_image, thumbnailKey(path), [file = std::move(file)] {
            return readThumbnail(*file);
        });
        return;
    }

    // Don't cache named icons
    if (url.host() == u"icon" && !url.path().mid(1).contains(u'/'))
        return;

    const auto* engine = qmlEngine(parent());
    if (!engine) {
        qCWarning(lcNotifData) << "Failed to cache image from provider - no QML engine";
        return;
    }

    auto* const base = engine->imageProvider(url.host());
    if (!base) {
        qCWarning(lcNotifData) << "Failed to cache image from provider - no image provider";
        return;
    }

    // Keep the ?path= / ?fallback= query, drop only scheme, host and leading slash
    const auto id = url.toString(QUrl::RemoveScheme | QUrl::RemoveAuthority).mid(1);

    QImage image;
    if (base->imageType() == QQmlImageProviderBase::Image) {
        auto* const provider = static_cast<QQuickImageProvider*>(base);
        image = provider->requestImage(id, nullptr, k_cacheSize).copy();
    } else if (base->imageType() == QQmlImageProviderBase::Pixmap) {
        auto* const provider = static_cast<QQuickImageProvider*>(base);
        image = provider->requestPixmap(id, nullptr, k_cacheSize).toImage();
    } else {
        qCWarning(lcNotifData) << "Failed to cache image from provider - unsupported image type";
        return;
    }

    if (image.isNull())
        return;

    QtConcurrent::run([img = std::move(image)] {
        const auto thumbnail = img.scaled(cacheSizeFor(img.size()), Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        return std::pair{ keyForImage(thumbnail), thumbnail };
    }).then(this, [this, original = m_image](const std::pair<QString, QImage>& result) {
        if (m_image != original)
            return;

        storeImage(m_image, result.first, [img = result.second] {
            return encodeImage(img);
        });
    });
}

void NotifData::storeImage(QString& target, const QString& key, utils::Cache::Producer producer) {
    if (key.isEmpty())
        return;

    imageCache().lookup(key).then(
        this, [this, &target, original = target, key, producer = std::move(producer)](const QUrl& cached) {
            if (target != original)
                return;

            if (!cached.isEmpty()) {
                target = cached.toLocalFile();
                if (&target == &m_image)
                    emit imageChanged();
                else
                    emit appIconChanged();
                emit changed();
                return;
            }

            imageCache().store(key, producer).then(this, [this, &target, original, key](bool ok) {
                if (!ok || target != original)
                    return;

                target = imageCache().pathFor(key);
                if (&target == &m_image)
                    emit imageChanged();
                else
                    emit appIconChanged();
                emit changed();
            });
        });
}

} // namespace caelestia::shell::models
