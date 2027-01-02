#include <qdir.h>
#include <qfile.h>
#include <qsignalspy.h>
#include <qtemporarydir.h>
#include <qtest.h>

#include "models/filesystemmodel.hpp"
#include "util/mediatypes.hpp"

using caelestia::shell::models::FileSystemModel;
using Qt::StringLiterals::operator""_s;
using Qt::StringLiterals::operator""_ba;

namespace {

QStringList videoFiles() {
    return {
        u"clip.avi"_s,
        u"clip.m4v"_s,
        u"clip.mkv"_s,
        u"clip.mov"_s,
        u"clip.mp4"_s,
        u"clip.mpeg"_s,
        u"clip.mpg"_s,
        u"clip.ogv"_s,
        u"clip.webm"_s,
        u"clip.wmv"_s,
    };
}

QStringList otherFiles() {
    return {
        u"archive.zip"_s,
        u"image.png"_s,
        u"notes.txt"_s,
        u"song.mp3"_s,
        u"source.ts"_s,
    };
}

// Loading either of these lets MangoHud's Vulkan layer crash the shell
bool mediaBackendLoaded() {
    QFile maps(u"/proc/self/maps"_s);
    if (!maps.open(QIODevice::ReadOnly))
        qFatal("Unable to read /proc/self/maps");
    const auto libs = maps.readAll();
    return libs.contains("/plugins/multimedia/"_ba) || libs.contains("/libvulkan.so"_ba);
}

class TestMediaTypes : public QObject {
    Q_OBJECT

private slots:
    void initTestCase();
    void videosFilterListsOnlyVideos();
    static void videoGlobsMatchVideoNames();
    void isVideoAcceptsOnlyVideos();

private:
    QTemporaryDir m_dir;
};

void TestMediaTypes::initTestCase() {
    QVERIFY(m_dir.isValid());
    const auto files = videoFiles() + otherFiles();
    for (const auto& name : files) {
        QFile file(m_dir.filePath(name));
        QVERIFY(file.open(QIODevice::WriteOnly));
    }
    QVERIFY(!mediaBackendLoaded());
}

void TestMediaTypes::videosFilterListsOnlyVideos() {
    FileSystemModel model;
    const QSignalSpy spy(&model, &FileSystemModel::entriesChanged);
    model.setFilter(FileSystemModel::Filter::Videos);
    model.setPath(m_dir.path());
    QTRY_VERIFY(!spy.isEmpty());
    QVERIFY2(!mediaBackendLoaded(), "Listing videos loaded the Qt Multimedia backend");

    QStringList names;
    for (int row = 0; row < model.rowCount(); ++row)
        names << model.data(model.index(row), Qt::UserRole).value<QObject*>()->property("name").toString();
    names.sort();

    QCOMPARE(names, videoFiles());
}

void TestMediaTypes::videoGlobsMatchVideoNames() {
    const auto globs = util::media::videoGlobs();
    const auto videos = videoFiles();
    for (const auto& name : videos)
        QVERIFY2(QDir::match(globs, name), qPrintable(name));
    const auto others = otherFiles();
    for (const auto& name : others)
        QVERIFY2(!QDir::match(globs, name), qPrintable(name));
}

void TestMediaTypes::isVideoAcceptsOnlyVideos() {
    const auto videos = videoFiles();
    for (const auto& name : videos)
        QVERIFY2(util::media::isVideo(m_dir.filePath(name)), qPrintable(name));
    const auto others = otherFiles();
    for (const auto& name : others)
        QVERIFY2(!util::media::isVideo(m_dir.filePath(name)), qPrintable(name));
}

} // namespace

QTEST_GUILESS_MAIN(TestMediaTypes)

#include "tst_mediatypes.moc"
