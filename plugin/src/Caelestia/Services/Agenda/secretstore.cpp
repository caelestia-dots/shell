#include "secretstore.hpp"

#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qjsonparseerror.h>
#include <qloggingcategory.h>

#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <cerrno>
#include <cstdint>

#ifdef CAELESTIA_HAVE_LIBSECRET
#ifdef signals
#undef signals
#endif
#ifdef slots
#undef slots
#endif
#include <libsecret/secret.h>
#endif

namespace caelestia::shell::services::agenda {

using Qt::StringLiterals::operator""_s;

namespace {

Q_LOGGING_CATEGORY(lcAgendaSecrets, "caelestia.agenda.secrets", QtWarningMsg)

#ifdef CAELESTIA_HAVE_LIBSECRET
const SecretSchema* agendaSchema() {
    static const SecretSchema k_schema = {
        .name = "org.caelestia.shell.agenda",
        .flags = SECRET_SCHEMA_NONE,
        .attributes = {
            { .name = "key", .type = SECRET_SCHEMA_ATTRIBUTE_STRING },
            { .name = nullptr, .type = SECRET_SCHEMA_ATTRIBUTE_STRING },
        },
        .reserved = 0,
        .reserved1 = nullptr,
        .reserved2 = nullptr,
        .reserved3 = nullptr,
        .reserved4 = nullptr,
        .reserved5 = nullptr,
        .reserved6 = nullptr,
        .reserved7 = nullptr,
    };
    return &k_schema;
}
#endif

QString dataHome() {
    QString env = qEnvironmentVariable("XDG_DATA_HOME");
    if (!env.isEmpty())
        return env;
    return QDir::homePath() + u"/.local/share"_s;
}

enum class JsonReadStatus : std::uint8_t {
    Missing,
    Ok,
    Error,
};

struct JsonReadResult {
    JsonReadStatus status = JsonReadStatus::Missing;
    QJsonObject object;
};

JsonReadResult readJsonObjectStrict(const QString& path) {
    QFile file(path);
    if (!file.exists())
        return { .status = JsonReadStatus::Missing, .object = {} };
    if (!file.open(QIODevice::ReadOnly)) {
        qCWarning(lcAgendaSecrets) << "Unable to read secrets file";
        return { .status = JsonReadStatus::Error, .object = {} };
    }

    QJsonParseError parseError;
    const auto doc = QJsonDocument::fromJson(file.readAll(), &parseError);
    if (parseError.error != QJsonParseError::NoError || !doc.isObject()) {
        qCWarning(lcAgendaSecrets) << "Unable to parse secrets file";
        return { .status = JsonReadStatus::Error, .object = {} };
    }
    return { .status = JsonReadStatus::Ok, .object = doc.object() };
}

bool writeJsonObjectAtomic(const QString& path, const QJsonObject& object) {
    const QString dirPath = QFileInfo(path).absolutePath();
    if (!QDir().mkpath(dirPath)) {
        qCWarning(lcAgendaSecrets) << "Unable to create secrets directory";
        return false;
    }
    QFile::setPermissions(dirPath, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);

    const QByteArray payload = QJsonDocument(object).toJson(QJsonDocument::Indented);
    QByteArray pattern = QFile::encodeName(dirPath + u"/.agenda-secrets-XXXXXX"_s);
    const int fd = ::mkstemp(pattern.data());
    if (fd < 0) {
        qCWarning(lcAgendaSecrets) << "Unable to create temporary secrets file";
        return false;
    }

    const QString tempPath = QFile::decodeName(pattern);
    bool ok = ::fchmod(fd, S_IRUSR | S_IWUSR) == 0;
    if (!ok)
        qCWarning(lcAgendaSecrets) << "Unable to set secrets file permissions";

    if (ok) {
        qsizetype offset = 0;
        while (offset < payload.size()) {
            const ssize_t written =
                ::write(fd, payload.constData() + offset, static_cast<size_t>(payload.size() - offset));
            if (written < 0) {
                if (errno == EINTR)
                    continue;
                ok = false;
                break;
            }
            offset += written;
        }
    }

    if (ok && ::fsync(fd) != 0)
        ok = false;
    if (::close(fd) != 0)
        ok = false;
    if (ok && ::rename(QFile::encodeName(tempPath).constData(), QFile::encodeName(path).constData()) != 0)
        ok = false;

    if (!ok) {
        ::unlink(QFile::encodeName(tempPath).constData());
        qCWarning(lcAgendaSecrets) << "Unable to save secrets file";
        return false;
    }
    return true;
}

} // namespace

SecretStore::SecretStore(bool forceFileBackend)
    : m_cache(std::make_shared<Cache>())
    , m_forceFile(forceFileBackend) {}

QString SecretStore::secretsFilePath() {
    return dataHome() + u"/caelestia/agenda-secrets.json"_s;
}

bool SecretStore::isUsingFileBackend() const {
    return !useKeyring();
}

bool SecretStore::useKeyring() const {
    if (m_forceFile)
        return false;
    if (qEnvironmentVariable("CAELESTIA_AGENDA_SECRET_BACKEND").compare(u"file"_s, Qt::CaseInsensitive) == 0)
        return false;
#ifdef CAELESTIA_HAVE_LIBSECRET
    return qEnvironmentVariableIsSet("DBUS_SESSION_BUS_ADDRESS");
#else
    return false;
#endif
}

bool SecretStore::keyringLookup(const QString& key, QString* value, bool* found) const {
    *found = false;
#ifdef CAELESTIA_HAVE_LIBSECRET
    if (!useKeyring())
        return false;

    GError* error = nullptr;
    gchar* password =
        secret_password_lookup_sync(agendaSchema(), nullptr, &error, "key", key.toUtf8().constData(), nullptr);
    if (error) {
        g_error_free(error);
        return false;
    }
    if (!password)
        return true;
    *found = true;
    if (value)
        *value = QString::fromUtf8(password);
    secret_password_free(password);
    return true;
#else
    Q_UNUSED(key);
    Q_UNUSED(value);
    return false;
#endif
}

bool SecretStore::keyringStore(const QString& key, const QString& value) const {
#ifdef CAELESTIA_HAVE_LIBSECRET
    if (!useKeyring())
        return false;

    GError* error = nullptr;
    const gboolean ok = secret_password_store_sync(agendaSchema(), SECRET_COLLECTION_DEFAULT, "Caelestia Agenda",
        value.toUtf8().constData(), nullptr, &error, "key", key.toUtf8().constData(), nullptr);
    if (error) {
        g_error_free(error);
        return false;
    }
    return ok == TRUE;
#else
    Q_UNUSED(key);
    Q_UNUSED(value);
    return false;
#endif
}

bool SecretStore::keyringClear(const QString& key) const {
#ifdef CAELESTIA_HAVE_LIBSECRET
    if (!useKeyring())
        return false;

    GError* error = nullptr;
    static_cast<void>(
        secret_password_clear_sync(agendaSchema(), nullptr, &error, "key", key.toUtf8().constData(), nullptr));
    if (error) {
        g_error_free(error);
        return false;
    }
    return true;
#else
    Q_UNUSED(key);
    return false;
#endif
}

QString SecretStore::fileGet(const QString& key, bool* found, bool* ok) {
    *found = false;
    if (ok)
        *ok = false;
    const auto result = readJsonObjectStrict(secretsFilePath());
    if (result.status == JsonReadStatus::Error)
        return {};
    if (ok)
        *ok = true;
    if (result.status != JsonReadStatus::Ok)
        return {};
    if (!result.object.contains(key))
        return {};
    *found = true;
    return result.object.value(key).toString();
}

bool SecretStore::fileSet(const QString& key, const QString& value) {
    const auto result = readJsonObjectStrict(secretsFilePath());
    if (result.status == JsonReadStatus::Error) {
        qCWarning(lcAgendaSecrets) << "Refusing to overwrite unreadable or corrupted secrets file";
        return false;
    }
    QJsonObject obj = result.status == JsonReadStatus::Ok ? result.object : QJsonObject();
    obj.insert(key, value);
    return writeJsonObjectAtomic(secretsFilePath(), obj);
}

bool SecretStore::fileRemove(const QString& key) {
    const auto result = readJsonObjectStrict(secretsFilePath());
    if (result.status == JsonReadStatus::Missing)
        return true;
    if (result.status == JsonReadStatus::Error) {
        qCWarning(lcAgendaSecrets) << "Refusing to modify unreadable or corrupted secrets file";
        return false;
    }
    QJsonObject obj = result.object;
    if (!obj.contains(key))
        return true;
    obj.remove(key);
    return writeJsonObjectAtomic(secretsFilePath(), obj);
}

quint64 SecretStore::revision(const QString& key) const {
    if (key.isEmpty())
        return 0;
    const QMutexLocker locker(&m_cache->mutex);
    return m_cache->revisions.value(key, 0);
}

void SecretStore::cacheValue(const QString& key, const QString& value) const {
    if (key.isEmpty())
        return;
    const QMutexLocker locker(&m_cache->mutex);
    ++m_cache->revisions[key];
    m_cache->missing.remove(key);
    m_cache->values.insert(key, value);
}

void SecretStore::cacheMissing(const QString& key) const {
    if (key.isEmpty())
        return;
    const QMutexLocker locker(&m_cache->mutex);
    ++m_cache->revisions[key];
    m_cache->values.remove(key);
    m_cache->missing.insert(key);
}

void SecretStore::invalidate(const QString& key) const {
    if (key.isEmpty())
        return;
    const QMutexLocker locker(&m_cache->mutex);
    ++m_cache->revisions[key];
    m_cache->values.remove(key);
    m_cache->missing.remove(key);
}

bool SecretStore::invalidateIfUnchanged(const QString& key, quint64 expectedRevision) const {
    if (key.isEmpty())
        return false;
    const QMutexLocker locker(&m_cache->mutex);
    if (m_cache->revisions.value(key, 0) != expectedRevision)
        return false;
    ++m_cache->revisions[key];
    m_cache->values.remove(key);
    m_cache->missing.remove(key);
    return true;
}

bool SecretStore::applyValueIfRevision(const QString& key, const QString& value, quint64 expectedRevision) const {
    if (key.isEmpty())
        return false;
    const QMutexLocker locker(&m_cache->mutex);
    if (m_cache->revisions.value(key, 0) != expectedRevision)
        return false;
    m_cache->missing.remove(key);
    m_cache->values.insert(key, value);
    return true;
}

bool SecretStore::applyMissingIfRevision(const QString& key, quint64 expectedRevision) const {
    if (key.isEmpty())
        return false;
    const QMutexLocker locker(&m_cache->mutex);
    if (m_cache->revisions.value(key, 0) != expectedRevision)
        return false;
    m_cache->values.remove(key);
    m_cache->missing.insert(key);
    return true;
}

bool SecretStore::isResolved(const QString& key) const {
    if (key.isEmpty())
        return false;
    const QMutexLocker locker(&m_cache->mutex);
    return m_cache->values.contains(key) || m_cache->missing.contains(key);
}

QString SecretStore::cached(const QString& key) const {
    const QMutexLocker locker(&m_cache->mutex);
    return m_cache->values.value(key);
}

bool SecretStore::hasCached(const QString& key) const {
    if (key.isEmpty())
        return false;
    const QMutexLocker locker(&m_cache->mutex);
    return m_cache->values.contains(key);
}

QString SecretStore::lookup(const QString& key, quint64 expectedRevision, bool* foundOut, bool* updatedOut) const {
    *foundOut = false;
    if (updatedOut)
        *updatedOut = false;
    if (key.isEmpty())
        return {};

    bool anyError = false;

    if (useKeyring()) {
        QString value;
        bool found = false;
        const bool keyringOk = keyringLookup(key, &value, &found);
        if (keyringOk && found) {
            const bool updated = applyValueIfRevision(key, value, expectedRevision);
            if (updatedOut)
                *updatedOut = updated;
            *foundOut = true;
            return value;
        }
        if (!keyringOk)
            anyError = true;
        // Keyring is reachable; still check the file fallback for entries stored before keyring became available.
    }

    bool found = false;
    bool fileOk = false;
    QString value = fileGet(key, &found, &fileOk);
    if (found) {
        const bool updated = applyValueIfRevision(key, value, expectedRevision);
        if (updatedOut)
            *updatedOut = updated;
        *foundOut = true;
        return value;
    }
    if (!fileOk)
        anyError = true;
    if (!anyError) {
        const bool updated = applyMissingIfRevision(key, expectedRevision);
        if (updatedOut)
            *updatedOut = updated;
    }
    return {};
}

QString SecretStore::get(const QString& key) const {
    bool found = false;
    return lookup(key, revision(key), &found);
}

bool SecretStore::resolveIfUnchanged(const QString& key, quint64 expectedRevision, bool* updatedOut) const {
    bool found = false;
    static_cast<void>(lookup(key, expectedRevision, &found, updatedOut));
    return found;
}

bool SecretStore::set(const QString& key, const QString& value) {
    return setIfUnchanged(key, value, revision(key));
}

bool SecretStore::setIfUnchanged(const QString& key, const QString& value, quint64 expectedRevision) {
    if (key.isEmpty())
        return false;

    if (useKeyring() && keyringStore(key, value)) {
        bool found = false;
        static_cast<void>(fileGet(key, &found));
        if (found)
            static_cast<void>(fileRemove(key));
        static_cast<void>(applyValueIfRevision(key, value, expectedRevision));
        return true;
    }

    if (!fileSet(key, value))
        return false;
    static_cast<void>(applyValueIfRevision(key, value, expectedRevision));
    return true;
}

bool SecretStore::remove(const QString& key) {
    return removeIfUnchanged(key, revision(key));
}

bool SecretStore::removeIfUnchanged(const QString& key, quint64 expectedRevision) {
    if (key.isEmpty())
        return false;

    bool ok = true;
    if (useKeyring() && !keyringClear(key))
        ok = false;
    bool found = false;
    bool fileOk = false;
    static_cast<void>(fileGet(key, &found, &fileOk));
    if (!fileOk)
        ok = false;
    if (found && !fileRemove(key))
        ok = false;
    if (ok)
        static_cast<void>(applyMissingIfRevision(key, expectedRevision));
    return ok;
}

bool SecretStore::has(const QString& key) const {
    bool found = false;
    static_cast<void>(lookup(key, revision(key), &found));
    return found;
}

} // namespace caelestia::shell::services::agenda
