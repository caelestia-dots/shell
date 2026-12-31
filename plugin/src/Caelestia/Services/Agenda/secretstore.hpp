#pragma once

#include <qhash.h>
#include <qmutex.h>
#include <qset.h>
#include <qstring.h>

#include <memory>

namespace caelestia::shell::services::agenda {

class SecretStore {
public:
    explicit SecretStore(bool forceFileBackend = false);

    [[nodiscard]] bool isUsingFileBackend() const;
    [[nodiscard]] QString get(const QString& key) const;
    bool set(const QString& key, const QString& value);
    bool remove(const QString& key);
    [[nodiscard]] bool has(const QString& key) const;

    [[nodiscard]] bool isResolved(const QString& key) const;
    [[nodiscard]] QString cached(const QString& key) const;
    [[nodiscard]] bool hasCached(const QString& key) const;
    [[nodiscard]] quint64 revision(const QString& key) const;
    void cacheValue(const QString& key, const QString& value) const;
    void cacheMissing(const QString& key) const;
    void invalidate(const QString& key) const;
    [[nodiscard]] bool invalidateIfUnchanged(const QString& key, quint64 expectedRevision) const;

    [[nodiscard]] bool resolveIfUnchanged(
        const QString& key, quint64 expectedRevision, bool* updatedOut = nullptr) const;
    bool setIfUnchanged(const QString& key, const QString& value, quint64 expectedRevision);
    bool removeIfUnchanged(const QString& key, quint64 expectedRevision);

    [[nodiscard]] static QString secretsFilePath();

private:
    struct Cache {
        mutable QMutex mutex;
        QHash<QString, QString> values;
        QSet<QString> missing;
        QHash<QString, quint64> revisions;
    };

    [[nodiscard]] bool useKeyring() const;
    [[nodiscard]] bool keyringLookup(const QString& key, QString* value, bool* found) const;
    [[nodiscard]] bool keyringStore(const QString& key, const QString& value) const;
    [[nodiscard]] bool keyringClear(const QString& key) const;

    [[nodiscard]] static QString fileGet(const QString& key, bool* found, bool* ok = nullptr);
    static bool fileSet(const QString& key, const QString& value);
    static bool fileRemove(const QString& key);

    [[nodiscard]] QString lookup(
        const QString& key, quint64 expectedRevision, bool* found, bool* updatedOut = nullptr) const;
    [[nodiscard]] bool applyValueIfRevision(const QString& key, const QString& value, quint64 expectedRevision) const;
    [[nodiscard]] bool applyMissingIfRevision(const QString& key, quint64 expectedRevision) const;

    std::shared_ptr<Cache> m_cache;
    bool m_forceFile;
};

} // namespace caelestia::shell::services::agenda
