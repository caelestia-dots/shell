#pragma once

#include <qabstractitemmodel.h>
#include <qqmlintegration.h>
#include <qurl.h>

#include <cstdint>

class QFileInfo;

namespace caelestia::shell::models {

class FileShelfModel : public QAbstractListModel {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QAbstractListModel::QAbstractListModel;

    [[nodiscard]] int rowCount(const QModelIndex& parent = {}) const override;
    [[nodiscard]] QVariant data(const QModelIndex& index, int role) const override;
    [[nodiscard]] QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE bool addUrls(const QList<QUrl>& urls);
    Q_INVOKABLE void remove(const QUrl& url);
    Q_INVOKABLE void clear();
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void open(const QUrl& url);
    Q_INVOKABLE void startDrag(const QUrl& url, QObject* source);

private:
    enum Role : std::uint16_t {
        FileUrlRole = Qt::UserRole,
        FileNameRole,
        FilePathRole,
        FolderRole,
        MissingRole,
    };

    enum class Kind : std::uint8_t {
        Missing,
        File,
        Folder,
    };

    struct Entry {
        QUrl url;
        QString path;
        QString name;
        Kind kind;
    };

    [[nodiscard]] int rowForUrl(const QUrl& url) const;
    [[nodiscard]] static Kind fileKind(const QFileInfo& info);
    Kind refreshRow(int row);

    QList<Entry> m_entries;
};

} // namespace caelestia::shell::models
