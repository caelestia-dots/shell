#include "fileshelfmodel.hpp"

#include <qdesktopservices.h>
#include <qdrag.h>
#include <qfileinfo.h>
#include <qmimedata.h>
#include <qpointer.h>
#include <qset.h>

#include <utility>

using namespace Qt::StringLiterals;

namespace caelestia::shell::models {

int FileShelfModel::rowCount(const QModelIndex& parent) const {
    return parent.isValid() ? 0 : static_cast<int>(m_entries.size());
}

QVariant FileShelfModel::data(const QModelIndex& index, int role) const {
    if (!index.isValid() || !checkIndex(index, CheckIndexOption::ParentIsInvalid))
        return {};

    const auto& entry = m_entries.at(index.row());
    switch (role) {
    case FileUrlRole:
        return entry.url;
    case FileNameRole:
        return entry.name;
    case FilePathRole:
        return entry.path;
    case FolderRole:
        return entry.kind == Kind::Folder;
    case MissingRole:
        return entry.kind == Kind::Missing;
    default:
        return {};
    }
}

QHash<int, QByteArray> FileShelfModel::roleNames() const {
    return {
        { FileUrlRole, "fileUrl"_ba },
        { FileNameRole, "fileName"_ba },
        { FilePathRole, "filePath"_ba },
        { FolderRole, "isFolder"_ba },
        { MissingRole, "missing"_ba },
    };
}

bool FileShelfModel::addUrls(const QList<QUrl>& urls) {
    QSet<QUrl> seen;
    for (const auto& entry : std::as_const(m_entries))
        seen.insert(entry.url);

    bool accepted = false;
    QList<Entry> added;
    for (auto url : urls) {
        if (!url.isLocalFile() || url.hasQuery() || url.hasFragment() || !url.userInfo().isEmpty() || url.port() != -1)
            continue;
        if (url.host() == "localhost"_L1)
            url.setHost({});
        if (!url.host().isEmpty())
            continue;

        auto path = url.toLocalFile();
        if (!path.startsWith(u'/') || path.contains(QChar::Null))
            continue;
        while (path.size() > 1 && path.endsWith(u'/'))
            path.chop(1);

        const QFileInfo info(path);
        const auto kind = fileKind(info);
        if (kind == Kind::Missing)
            continue;

        accepted = true;
        const auto localUrl = QUrl::fromLocalFile(path);
        if (seen.contains(localUrl))
            continue;

        seen.insert(localUrl);
        auto name = info.fileName();
        if (name.isEmpty())
            name = path;
        added.append({ .url = localUrl, .path = path, .name = name, .kind = kind });
    }

    if (!added.isEmpty()) {
        const auto first = rowCount();
        beginInsertRows({}, first, first + static_cast<int>(added.size()) - 1);
        m_entries.append(added);
        endInsertRows();
    }
    return accepted;
}

void FileShelfModel::remove(const QUrl& url) {
    const auto row = rowForUrl(url);
    if (row < 0)
        return;

    beginRemoveRows({}, row, row);
    m_entries.removeAt(row);
    endRemoveRows();
}

void FileShelfModel::clear() {
    if (m_entries.isEmpty())
        return;

    beginRemoveRows({}, 0, rowCount() - 1);
    m_entries.clear();
    endRemoveRows();
}

void FileShelfModel::refresh() {
    for (int row = 0; row < rowCount(); ++row)
        refreshRow(row);
}

void FileShelfModel::open(const QUrl& url) {
    const auto row = rowForUrl(url);
    if (row >= 0 && refreshRow(row) != Kind::Missing)
        QDesktopServices::openUrl(url);
}

void FileShelfModel::startDrag(const QUrl& url, QObject* source) {
    // QDrag runs a nested event loop. Let the QML handler return before the popout can close during the drag.
    QMetaObject::invokeMethod(
        this,
        [this, url, source = QPointer(source)] {
            const auto row = rowForUrl(url);
            if (!source || row < 0 || refreshRow(row) == Kind::Missing)
                return;

            auto* drag = new QDrag(source);
            auto* mime = new QMimeData;
            mime->setUrls({ url });
            drag->setMimeData(mime);
            drag->exec(Qt::CopyAction);
        },
        Qt::QueuedConnection);
}

int FileShelfModel::rowForUrl(const QUrl& url) const {
    for (int row = 0; row < rowCount(); ++row) {
        if (m_entries.at(row).url == url)
            return row;
    }
    return -1;
}

FileShelfModel::Kind FileShelfModel::fileKind(const QFileInfo& info) {
    if (info.isDir())
        return Kind::Folder;
    return info.isFile() ? Kind::File : Kind::Missing;
}

FileShelfModel::Kind FileShelfModel::refreshRow(int row) {
    auto& entry = m_entries[row];
    const auto kind = fileKind(QFileInfo(entry.path));
    if (entry.kind != kind) {
        entry.kind = kind;
        const auto item = index(row);
        emit dataChanged(item, item, { FolderRole, MissingRole });
    }
    return kind;
}

} // namespace caelestia::shell::models
