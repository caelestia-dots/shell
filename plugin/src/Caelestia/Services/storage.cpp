#include "storage.hpp"

#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qhash.h>
#include <qset.h>
#include <qtconcurrentrun.h>

#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/sysmacros.h>

#include <algorithm>
#include <cmath>

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

[[nodiscard]] QString sysfsRealPath(uint major, uint minor) {
    const QString link = u"/sys/dev/block/%1:%2"_s.arg(major).arg(minor);
    const QString resolved = QFileInfo(link).canonicalFilePath();
    return resolved;
}

[[nodiscard]] bool readDevtFromSysfs(const QString& sysfsBlockDir, uint& major, uint& minor) {
    QFile f(sysfsBlockDir + u"/dev"_s);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return false;
    }
    const QByteArray line = f.readLine().trimmed();
    f.close();

    const qsizetype colon = line.indexOf(':');
    if (colon <= 0) {
        return false;
    }
    bool okM = false;
    bool okN = false;
    major = line.left(colon).toUInt(&okM);
    minor = line.mid(colon + 1).toUInt(&okN);
    return okM && okN;
}

QStringList resolveByDevt(uint major, uint minor, int depth = 0);

QStringList resolveAtNode(const QString& node, int depth) {
    if (node.isEmpty() || depth > 8) {
        return {};
    }

    const QFileInfo nodeInfo(node);
    if (!nodeInfo.exists() || !nodeInfo.isDir()) {
        return {};
    }

    if (QFileInfo::exists(node + u"/partition"_s)) {
        const QString diskNode = nodeInfo.path();
        return { QFileInfo(diskNode).fileName() };
    }

    const QDir slavesDir(node + u"/slaves"_s);
    if (slavesDir.exists()) {
        const QStringList slaves = slavesDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
        if (!slaves.isEmpty()) {
            QStringList out;
            for (const QString& slave : slaves) {
                uint sm = 0;
                uint sn = 0;
                const QString slaveDir = u"/sys/class/block/"_s + slave;
                if (!readDevtFromSysfs(slaveDir, sm, sn)) {
                    continue;
                }
                const auto devs = resolveByDevt(sm, sn, depth + 1);
                for (const QString& d : devs) {
                    if (!out.contains(d)) {
                        out.append(d);
                    }
                }
            }
            return out;
        }
    }

    return { nodeInfo.fileName() };
}

QStringList resolveByDevt(uint major, uint minor, int depth) {
    return resolveAtNode(sysfsRealPath(major, minor), depth);
}

struct MountInfo {
    int id;
    int parentId;
    QByteArray mountPoint;
    QByteArray fsType;
    QByteArray source;
};

// The kernel writes whitespace and backslashes in mountinfo fields as \ooo
[[nodiscard]] QByteArray unescapeOctal(const QByteArray& field) {
    QByteArray out;
    out.reserve(field.size());
    for (qsizetype i = 0; i < field.size(); ++i) {
        if (field.at(i) == '\\') {
            bool ok = false;
            const auto code = field.mid(i + 1, 3).toUShort(&ok, 8);
            if (ok) {
                out.append(static_cast<char>(code));
                i += 3;
                continue;
            }
        }
        out.append(field.at(i));
    }
    return out;
}

// Line format: id parentId major:minor root mountPoint options [optional fields...] - fsType source superOptions
[[nodiscard]] QList<MountInfo> parseMountInfo(const QByteArray& mountInfo) {
    QList<MountInfo> mounts;
    const auto lines = mountInfo.split('\n');
    for (const QByteArray& line : lines) {
        const auto fields = line.split(' ');
        const auto separator = fields.indexOf("-", 6);
        if (separator < 0 || separator + 2 >= fields.size())
            continue;

        mounts.append({
            .id = fields.at(0).toInt(),
            .parentId = fields.at(1).toInt(),
            .mountPoint = unescapeOctal(fields.at(4)),
            .fsType = fields.at(separator + 1),
            .source = unescapeOctal(fields.at(separator + 2)),
        });
    }
    return mounts;
}

// A mount is hidden when another one covers its mount point or a directory above it. Only the mounts it is stacked on
// (its ancestors) can share that path without covering it. Querying a hidden mount's path would reach the covering
// filesystem, which could be a stalled FUSE or network mount.
[[nodiscard]] bool isHidden(const MountInfo& mount, const QList<MountInfo>& mounts, const QHash<int, int>& parentIds) {
    QSet<int> ancestry;
    for (int id = mount.id; !ancestry.contains(id); id = parentIds.value(id, id))
        ancestry.insert(id);

    return std::ranges::any_of(mounts, [&](const MountInfo& other) {
        if (ancestry.contains(other.id))
            return false;
        return other.mountPoint == "/" || other.mountPoint == mount.mountPoint ||
               mount.mountPoint.startsWith(other.mountPoint + '/');
    });
}

} // namespace

Storage::Storage(QObject* parent)
    : TickingService(parent)
    , m_futureWatcher(new QFutureWatcher<AccumHash>(this)) {
    QObject::connect(m_futureWatcher, &QFutureWatcher<AccumHash>::finished, this, [this] {
        applyDisks(m_futureWatcher->result());
    });
}

qreal Storage::percentage() const {
    qreal totalUsed = 0.0;
    qreal totalSize = 0.0;
    for (const DiskInfo* d : m_disks) {
        totalUsed += d->used();
        totalSize += d->total();
    }
    return totalSize > 0.0 ? totalUsed / totalSize : 0.0;
}

bool Storage::sameOrder(const QList<DiskInfo*>& a, const QList<DiskInfo*>& b) {
    if (a.size() != b.size()) {
        return false;
    }
    for (qsizetype i = 0; i < a.size(); ++i) {
        if (a.at(i) != b.at(i)) {
            return false;
        }
    }
    return true;
}

QQmlListProperty<DiskInfo> Storage::disksProp() {
    return { this, nullptr, &Storage::disksCount, &Storage::disksAt };
}

qsizetype Storage::disksCount(QQmlListProperty<DiskInfo>* prop) {
    return static_cast<Storage*>(prop->object)->m_disks.size();
}

DiskInfo* Storage::disksAt(QQmlListProperty<DiskInfo>* prop, qsizetype i) {
    return static_cast<Storage*>(prop->object)->m_disks.at(i);
}

DiskInfo* Storage::manualPrimaryDisk() const {
    return m_manualPrimaryDisk.data();
}

void Storage::setManualPrimaryDisk(DiskInfo* disk) {
    if (m_manualPrimaryDisk.data() == disk) {
        return;
    }
    m_manualPrimaryDisk = disk;
    emit manualPrimaryDiskChanged();
    emit primaryDiskChanged();
}

DiskInfo* Storage::primaryDisk() const {
    if (auto* m = m_manualPrimaryDisk.data()) {
        return m;
    }
    return m_disks.isEmpty() ? nullptr : m_disks.first();
}

bool Storage::isPseudoFs(QByteArrayView fsType) {
    static constexpr const char* k_pseudo[] = {
        "tmpfs",
        "devtmpfs",
        "proc",
        "sysfs",
        "cgroup",
        "cgroup2",
        "overlay",
        "squashfs",
        "devpts",
        "mqueue",
        "ramfs",
        "rpc_pipefs",
        "autofs",
        "configfs",
        "debugfs",
        "tracefs",
        "securityfs",
        "pstore",
        "bpf",
        "binfmt_misc",
        "hugetlbfs",
        "fuse",
        "fusectl",
        "efivarfs",
        "selinuxfs",
    };
    for (const char* p : k_pseudo) {
        if (fsType == QByteArrayView(p)) {
            return true;
        }
    }
    return fsType.startsWith(QByteArrayView("fuse."));
}

QStringList Storage::resolveToPhysicalDisks(const QString& devicePath) {
    if (devicePath.isEmpty() || !devicePath.startsWith(u'/')) {
        return {};
    }
    struct stat st{};
    if (::stat(devicePath.toLocal8Bit().constData(), &st) != 0) {
        return {};
    }
    if (!S_ISBLK(st.st_mode)) {
        return {};
    }
    return resolveByDevt(major(st.st_rdev), minor(st.st_rdev));
}

QHash<QByteArray, Storage::DeviceEntry> Storage::collectDevices() {
    QFile f(u"/proc/self/mountinfo"_s);
    if (!f.open(QIODevice::ReadOnly))
        return {};

    return collectDevices(f.readAll(), [](const QByteArray& mountPoint) -> std::optional<FsUsage> {
        struct statvfs st{};
        if (::statvfs(mountPoint.constData(), &st) != 0)
            return std::nullopt;
        return FsUsage{
            .totalBytes = static_cast<quint64>(st.f_blocks) * st.f_frsize,
            .availableBytes = static_cast<quint64>(st.f_bavail) * st.f_frsize,
        };
    });
}

QHash<QByteArray, Storage::DeviceEntry> Storage::collectDevices(
    const QByteArray& mountInfo, const QueryUsage& queryUsage) {
    QHash<QByteArray, DeviceEntry> byDevice;

    const auto mounts = parseMountInfo(mountInfo);
    QHash<int, int> parentIds;
    parentIds.reserve(mounts.size());
    for (const MountInfo& mount : mounts)
        parentIds.insert(mount.id, mount.parentId);

    for (const MountInfo& mount : mounts) {
        // Querying an unreachable FUSE or network mount can block in the kernel, and querying an autofs mount can
        // trigger it. Skip them before touching the path. Network sources such as "//host/share" and "host:/path"
        // are never /dev paths.
        const bool isLocalDevice = mount.source.startsWith("/dev/") && !isPseudoFs(mount.fsType);
        if ((!isLocalDevice && mount.fsType != "zfs") || isHidden(mount, mounts, parentIds))
            continue;

        const auto usage = queryUsage(mount.mountPoint);
        if (!usage || usage->totalBytes == 0)
            continue;

        DeviceEntry& e = byDevice[mount.source];
        e.device = mount.source;
        e.fsType = mount.fsType;
        e.totalBytes = usage->totalBytes;
        e.usedBytes = usage->totalBytes > usage->availableBytes ? usage->totalBytes - usage->availableBytes : 0;
        e.hasRoot = e.hasRoot || mount.mountPoint == "/";
    }

    return byDevice;
}

Storage::AccumHash Storage::foldToDisks(const QHash<QByteArray, DeviceEntry>& byDevice) {
    AccumHash byDisk;

    for (auto it = byDevice.constBegin(); it != byDevice.constEnd(); ++it) {
        const auto& e = it.value();
        const auto disks = resolveToPhysicalDisks(QString::fromLocal8Bit(e.device));

        if (disks.isEmpty()) {
            // ZFS has no /dev block device to resolve, its "device" is a
            // "pool/dataset" name (e.g. rpool/root), so resolveToPhysicalDisks
            // returns nothing and the whole pool would be dropped. Fall back to
            // keying by the pool name. Datasets in a pool share the pool's free
            // space, so keep a single representative entry per pool (preferring
            // the root dataset, else the largest) rather than summing them.
            if (e.fsType != QByteArrayView("zfs"))
                continue;

            const auto slash = e.device.indexOf('/');
            const auto pool = QString::fromLocal8Bit(slash > 0 ? e.device.left(slash) : e.device);
            Accum& a = byDisk[pool];
            if (!a.hasRoot && (e.hasRoot || e.totalBytes > a.totalBytes)) {
                a.usedBytes = e.usedBytes;
                a.totalBytes = e.totalBytes;
                a.hasRoot = e.hasRoot;
            }
            continue;
        }

        for (const auto& d : disks) {
            if (d.startsWith(u"zram"))
                continue;

            Accum& a = byDisk[d];
            a.usedBytes += e.usedBytes;
            a.totalBytes += e.totalBytes;
            a.hasRoot = a.hasRoot || e.hasRoot;
        }
    }

    return byDisk;
}

void Storage::tick() {
    if (m_futureWatcher->isRunning())
        return;

    m_futureWatcher->setFuture(QtConcurrent::run([] {
        return foldToDisks(collectDevices());
    }));
}

void Storage::applyDisks(const AccumHash& byDisk) {
    const auto prevPercentage = percentage();

    QHash<QString, DiskInfo*> existing;
    existing.reserve(m_disks.size());

    for (auto* const d : std::as_const(m_disks))
        existing.insert(d->mount(), d);

    QList<DiskInfo*> next;
    next.reserve(byDisk.size());
    for (auto it = byDisk.constBegin(); it != byDisk.constEnd(); ++it) {
        if (auto* const survivor = existing.take(it.key())) {
            survivor->update(it.value().usedBytes, it.value().totalBytes, it.value().hasRoot);
            next.append(survivor);
        } else {
            next.append(new DiskInfo(it.key(), it.value().usedBytes, it.value().totalBytes, it.value().hasRoot, this));
        }
    }

    std::ranges::sort(next, [](const DiskInfo* a, const DiskInfo* b) {
        if (a->hasRoot() != b->hasRoot())
            return a->hasRoot();
        return a->mount() < b->mount();
    });

    bool manualCleared = false;
    if (const auto* m = m_manualPrimaryDisk.data(); m && existing.contains(m->mount())) {
        m_manualPrimaryDisk.clear();
        manualCleared = true;
    }
    for (auto* const stale : std::as_const(existing))
        stale->deleteLater();

    const auto listChanged = !sameOrder(m_disks, next);
    const auto* prevPrimary = primaryDisk();
    m_disks = std::move(next);

    if (listChanged)
        emit disksChanged();
    if (std::abs(percentage() - prevPercentage) > 0.0001)
        emit percentageChanged();
    if (manualCleared)
        emit manualPrimaryDiskChanged();
    if (primaryDisk() != prevPrimary)
        emit primaryDiskChanged();
}

} // namespace caelestia::shell::services
