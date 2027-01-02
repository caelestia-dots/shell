#include "util/mediatypes.hpp"

#include <qimagereader.h>
#include <qmimedatabase.h>
#include <qset.h>

#include <array>

namespace util::media {

using Qt::StringLiterals::operator""_L1;
using Qt::StringLiterals::operator""_s;

namespace {

struct VideoTypes {
    QSet<QString> mimeTypes;
    QStringList globs;
};

const VideoTypes& videoTypes() {
    static const VideoTypes k_types = [] {
        // QMediaFormat would load the FFmpeg backend and probe Vulkan just to list these
        static constexpr std::array k_mimeTypes{
            "video/mp4"_L1,
            "video/webm"_L1,
            "video/x-matroska"_L1,
            "video/quicktime"_L1,
            "video/x-msvideo"_L1,
            "video/x-ms-wmv"_L1,
            "video/ogg"_L1,
            "video/mpeg"_L1,
        };

        VideoTypes types;
        const QMimeDatabase db;
        for (const auto name : k_mimeTypes) {
            // Resolves aliases, since canonical names differ between database versions
            const auto mimeType = db.mimeTypeForName(name);
            if (!mimeType.isValid())
                continue;

            types.mimeTypes << mimeType.name();
            types.globs << mimeType.globPatterns();
        }
        return types;
    }();
    return k_types;
}

} // namespace

bool isImage(const QString& path) {
    return QImageReader(path).canRead();
}

bool isVideo(const QString& path) {
    static const QMimeDatabase k_db;
    return videoTypes().mimeTypes.contains(k_db.mimeTypeForFile(path).name());
}

QStringList imageGlobs() {
    static const QStringList k_globs = [] {
        QStringList globs;
        const auto formats = QImageReader::supportedImageFormats();
        for (const auto& format : formats)
            globs << u"*."_s + QString::fromUtf8(format);
        return globs;
    }();
    return k_globs;
}

QStringList videoGlobs() {
    return videoTypes().globs;
}

} // namespace util::media
