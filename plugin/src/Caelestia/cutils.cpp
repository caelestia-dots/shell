#include "cutils.hpp"

#include <qcryptographichash.h>
#include <qdir.h>
#include <qdirlisting.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qloggingcategory.h>
#include <qmetaobject.h>
#include <qqmlengine.h>
#include <qquickitemgrabresult.h>
#include <qquickwindow.h>
#include <qregularexpression.h>
#include <qsavefile.h>
#include <qtconcurrentrun.h>
#include <qtextcursor.h>
#include <qtextdocument.h>
#include <qtextlayout.h>
#include <qtextobject.h>

#include "util/metaenum.hpp"

namespace {

Q_LOGGING_CATEGORY(lcCUtils, "caelestia.cutils", QtInfoMsg)

} // namespace

namespace caelestia::shell {

using Qt::StringLiterals::operator""_s;

void CUtils::dependency(const QVariant& value) {
    Q_UNUSED(value);
}

bool CUtils::matchesGlob(const QString& text, const QString& pattern, bool caseSensitive) {
    const auto re = QRegularExpression::fromWildcard(pattern, caseSensitive ? Qt::CaseSensitive : Qt::CaseInsensitive);
    return re.match(text).hasMatch();
}

QString CUtils::elideMarkdown(const QString& markdown, const QFont& font, qreal width) {
    QTextDocument source;
    source.setMarkdown(markdown);

    QTextDocument line;
    line.setDefaultFont(font);
    line.setDocumentMargin(0);

    QTextCursor cursor(&line);
    for (auto block = source.begin(); block.isValid(); block = block.next()) {
        if (!line.isEmpty())
            cursor.insertText(u" "_s, {});

        for (auto it = block.begin(); !it.atEnd(); ++it) {
            const auto fragment = it.fragment();
            auto format = fragment.charFormat();
            if (format.isImageFormat())
                continue;

            format.clearProperty(QTextFormat::FontSizeAdjustment);
            cursor.insertText(fragment.text().replace(QChar::LineSeparator, u' '), format);
        }
    }

    if (line.isEmpty() || line.idealWidth() <= width)
        return line.toHtml();

    auto option = line.defaultTextOption();
    option.setWrapMode(QTextOption::WrapAnywhere);
    line.setDefaultTextOption(option);
    line.setTextWidth(qMax(0.0, width));
    // Forces a layout
    line.size();

    cursor.setPosition(line.firstBlock().layout()->lineAt(0).textLength());
    cursor.movePosition(QTextCursor::End, QTextCursor::KeepAnchor);
    cursor.removeSelectedText();
    line.setTextWidth(-1);

    while (!cursor.atStart()) {
        cursor.insertText(u"\u2026"_s, cursor.charFormat());
        if (line.idealWidth() <= width)
            return line.toHtml();

        // Remove the ellipsis and the character before it
        cursor.movePosition(QTextCursor::PreviousCharacter, QTextCursor::KeepAnchor, 2);
        cursor.removeSelectedText();
    }

    return {};
}

void CUtils::saveItem(QQuickItem* target, const QUrl& path, const QJSValue& onSaved, const QJSValue& onFailed) {
    this->saveItem(target, path, QRect(), onSaved, onFailed);
}

void CUtils::saveItem(
    QQuickItem* target, const QUrl& path, const QRect& rect, const QJSValue& onSaved, const QJSValue& onFailed) {
    if (!target) {
        qCWarning(lcCUtils) << "saveItem: a target is required";
        return;
    }

    if (!path.isLocalFile()) {
        qCWarning(lcCUtils) << "saveItem:" << path << "is not a local file";
        return;
    }

    if (!target->window()) {
        qCWarning(lcCUtils) << "saveItem: unable to save target" << target << "without a window";
        return;
    }

    auto scaledRect = rect;
    const auto scale = target->window()->devicePixelRatio();
    if (rect.isValid() && !qFuzzyCompare(scale + 1.0, 2.0)) {
        scaledRect =
            QRectF(rect.left() * scale, rect.top() * scale, rect.width() * scale, rect.height() * scale).toRect();
    }

    const auto grabResult = target->grabToImage();
    if (!grabResult) {
        qCWarning(lcCUtils) << "saveItem: failed to grab" << target;
        return;
    }

    QObject::connect(
        grabResult.data(), &QQuickItemGrabResult::ready, this,
        [grabResult, scaledRect, path, onSaved, onFailed, this] {
            QtConcurrent::run([image = grabResult->image(), scaledRect, file = path.toLocalFile()] {
                const auto img = scaledRect.isValid() ? image.copy(scaledRect) : image;
                const auto parent = QFileInfo(file).absolutePath();
                return QDir().mkpath(parent) && img.save(file);
            }).then(this, [path, onSaved, onFailed](bool ok) {
                const auto* cb = ok ? &onSaved : &onFailed;
                if (!ok)
                    qCWarning(lcCUtils) << "saveItem: failed to save" << path;

                if (cb->isCallable())
                    cb->call({ path.toLocalFile() });
            });
        },
        Qt::SingleShotConnection);
}

bool CUtils::copyFile(const QUrl& source, const QUrl& target, bool overwrite) {
    if (!source.isLocalFile()) {
        qCWarning(lcCUtils) << "copyFile: source" << source << "is not a local file";
        return false;
    }
    if (!target.isLocalFile()) {
        qCWarning(lcCUtils) << "copyFile: target" << target << "is not a local file";
        return false;
    }

    if (overwrite && QFile::exists(target.toLocalFile()) && !QFile::remove(target.toLocalFile())) {
        qCWarning(lcCUtils) << "copyFile: overwrite was specified but failed to remove" << target.toLocalFile();
        return false;
    }

    return QFile::copy(source.toLocalFile(), target.toLocalFile());
}

bool CUtils::deleteFile(const QUrl& path) {
    if (!path.isLocalFile()) {
        qCWarning(lcCUtils) << "deleteFile: path" << path << "is not a local file";
        return false;
    }

    return QFile::remove(path.toLocalFile());
}

QString CUtils::toLocalFile(const QUrl& url) {
    if (!url.isLocalFile()) {
        qCWarning(lcCUtils) << "toLocalFile: given url is not a local file" << url;
        return {};
    }

    return url.toLocalFile();
}

qreal CUtils::clamp(qreal value, qreal min, qreal max) {
    return qBound(min, value, max);
}

QString CUtils::enumToString(QObject* target, const QString& property, const QVariant& value) {
    if (!target) {
        qCWarning(lcCUtils) << "enumToString: a target is required";
        return {};
    }

    const auto* meta = target->metaObject();
    const auto index = meta->indexOfProperty(property.toUtf8().constData());
    if (index < 0) {
        qCWarning(lcCUtils) << "enumToString:" << target << "has no property" << property;
        return {};
    }

    const auto prop = meta->property(index);
    const auto metaEnum = prop.isEnumType() ? prop.enumerator() : util::metaEnumFor(prop.metaType());
    if (!metaEnum.isValid() || metaEnum.is64Bit()) {
        qCWarning(lcCUtils) << "enumToString: property" << property << "of" << target << "is not a supported enum";
        return {};
    }

    const auto val = value.isValid() ? value : prop.read(target);
    const auto* key = util::enumKeyFor(metaEnum, val);
    if (!key) {
        qCWarning(lcCUtils, "enumToString: no enumerator of %s::%s has the value %lld", metaEnum.scope(),
            metaEnum.name(), val.toLongLong());
        return {};
    }

    return QString::fromUtf8(key);
}

QString CUtils::readTextFile(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text))
        return {};
    const auto data = file.readAll();
    if (file.error() != QFileDevice::NoError) {
        qCWarning(lcCUtils) << "Failed to read" << path << ":" << file.errorString();
        return {};
    }
    return QString::fromUtf8(data);
}

bool CUtils::writeTextFile(const QString& path, const QString& text) {
    if (!QDir().mkpath(QFileInfo(path).absolutePath())) {
        qCWarning(lcCUtils) << "Failed to create directory for" << path;
        return false;
    }
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text)) {
        qCWarning(lcCUtils) << "Failed to open" << path << "for writing:" << file.errorString();
        return false;
    }
    const auto data = text.toUtf8();
    const auto written = file.write(data);
    if (written != data.size()) {
        qCWarning(lcCUtils) << "Failed to write" << path << "- expected" << data.size() << "bytes, wrote" << written
                            << "-" << file.errorString();
        file.cancelWriting();
        return false;
    }
    if (!file.commit()) {
        qCWarning(lcCUtils) << "Failed to commit" << path << ":" << file.errorString();
        return false;
    }
    return true;
}

QStringList CUtils::listFiles(const QString& dir, const QString& suffix) {
    QStringList out;
    const QDirListing listing(
        dir, { u'*' + suffix }, QDirListing::IteratorFlag::FilesOnly | QDirListing::IteratorFlag::Recursive);
    for (const auto& entry : listing)
        out << entry.filePath();
    return out;
}

QString CUtils::fileFingerprint(const QStringList& paths) {
    if (paths.isEmpty())
        return {};
    auto sorted = paths;
    sorted.sort();

    QCryptographicHash hash(QCryptographicHash::Sha256);

    for (const auto& path : std::as_const(sorted)) {
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly)) {
            qCWarning(lcCUtils) << "Failed to open" << path << "for fingerprinting";
            return {};
        }
        QCryptographicHash contentHash(QCryptographicHash::Sha256);
        if (!contentHash.addData(&file) || file.error() != QFileDevice::NoError) {
            qCWarning(lcCUtils) << "Failed to read" << path << "for fingerprinting";
            return {};
        }
        const auto encodedPath = path.toUtf8();

        hash.addData(QByteArray::number(encodedPath.size()));
        hash.addData(QByteArrayLiteral(":"));
        hash.addData(encodedPath);
        hash.addData(contentHash.result());
    }
    return QString::fromLatin1(hash.result().toHex());
}

namespace {

// DFS over the visual item tree (childItems), returning the first descendant matching the predicate. Unlike
// QObject::findChild, this walks parentItem/childItems relationships so it traverses the QML visual hierarchy.
template <typename Predicate> QQuickItem* findChildDfs(QQuickItem* root, Predicate&& match) {
    const auto children = root->childItems();
    for (QQuickItem* const child : children) {
        if (match(child)) {
            return child;
        }
        if (QQuickItem* const found = findChildDfs(child, match)) {
            return found;
        }
    }
    return nullptr;
}

// DFS over the visual item tree, appending every descendant matching the predicate to out.
template <typename Predicate> void findChildrenDfs(QQuickItem* root, Predicate&& match, QList<QQuickItem*>& out) {
    const auto children = root->childItems();
    for (QQuickItem* const child : children) {
        if (match(child)) {
            out.append(child);
        }
        findChildrenDfs(child, match, out);
    }
}

} // namespace

QQuickItem* CUtils::findChild(QQuickItem* root, const QString& name) {
    if (!root) {
        return nullptr;
    }

    return findChildDfs(root, [&name](const QQuickItem* item) {
        return item->objectName() == name;
    });
}

QList<QQuickItem*> CUtils::findChildren(QQuickItem* root, const QString& name) {
    QList<QQuickItem*> children;
    if (root) {
        findChildrenDfs(
            root,
            [&name](const QQuickItem* item) {
                return item->objectName() == name;
            },
            children);
    }
    return children;
}

QList<QQuickItem*> CUtils::findChildrenMatching(QQuickItem* root, const QString& pattern) {
    QList<QQuickItem*> children;
    if (root) {
        const QRegularExpression re(pattern);
        findChildrenDfs(
            root,
            [&re](const QQuickItem* item) {
                return re.match(item->objectName()).hasMatch();
            },
            children);
    }
    return children;
}

#ifndef CAELESTIA_VERSION
#define CAELESTIA_VERSION ""
#endif

QString CUtils::version() {
    return QStringLiteral(CAELESTIA_VERSION);
}

#ifndef GIT_REVISION
#define GIT_REVISION ""
#endif

QString CUtils::gitRevision() {
    return QStringLiteral(GIT_REVISION);
}

QString CUtils::qtVersion() {
    return QStringLiteral(QT_VERSION_STR);
}

} // namespace caelestia::shell
