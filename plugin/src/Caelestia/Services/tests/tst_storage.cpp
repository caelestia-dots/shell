#include <qbytearraylist.h>
#include <qtest.h>

#include "../storage.hpp"

namespace caelestia::shell::services {

class TestStorage : public QObject {
    Q_OBJECT

private slots:
    // Qt Test requires the _data suffix
    static void skipsNonLocalMounts_data(); // NOLINT(readability-identifier-naming)
    void skipsNonLocalMounts();
    static void queriesLocalMounts_data(); // NOLINT(readability-identifier-naming)
    void queriesLocalMounts();
    static void skipsLocalMountsHiddenByAnotherMount_data(); // NOLINT(readability-identifier-naming)
    void skipsLocalMountsHiddenByAnotherMount();
    void queriesLocalMountOnTriggeredAutomount();
    void mergesMountsOfOneDevice();
    void ignoresMountsWithoutCapacity();
    void ignoresMalformedLines();
    void reportsZfsPoolOnce();

private:
    using Devices = QHash<QByteArray, Storage::DeviceEntry>;

    static constexpr auto k_root = "34 2 0:31 /@ / rw,relatime shared:1 - btrfs /dev/nvme0n1p2 rw,subvol=/@\n";

    // Runs collectDevices with a stat helper that records each path it is given
    Devices collect(const QByteArray& mountInfo) {
        m_queried.clear();
        return Storage::collectDevices(mountInfo, [this](const QByteArray& path) {
            m_queried.append(path);
            return m_usage.value(path, Storage::FsUsage{ .totalBytes = 1000, .availableBytes = 400 });
        });
    }

    QByteArrayList m_queried;
    QHash<QByteArray, Storage::FsUsage> m_usage;
};

void TestStorage::skipsNonLocalMounts_data() {
    QTest::addColumn<QByteArray>("mount");

    const auto row = [](const char* name, const char* typeAndSource) {
        QTest::newRow(name) << QByteArray("90 34 0:80 / /mnt/x rw,relatime shared:9 - ") + typeAndSource + " rw\n";
    };

    row("autofs", "autofs systemd-1");
    row("autofs map file", "autofs /etc/auto.nas");
    row("fuse.rclone", "fuse.rclone gdrive:");
    row("fuse.sshfs", "fuse.sshfs me@host:/srv");
    row("fuse with a device-like name", "fuse.archivemount /dev/fuse");
    row("fuse without subtype", "fuse /dev/fuse");
    row("fuse.portal", "fuse.portal portal");
    row("cifs", "cifs //nas/share\\040name");
    row("smb3", "smb3 //nas/share");
    row("nfs", "nfs nas:/export");
    row("nfs4", "nfs4 nas:/export");
    row("sshfs", "sshfs me@host:/srv");
    row("davfs", "davfs https://dav.example.com/");
    row("ceph", "ceph 10.0.0.1:6789:/");
    row("9p", "9p hostshare");
    row("tmpfs", "tmpfs tmpfs");
    row("proc", "proc proc");
    row("overlay", "overlay overlay");
    row("squashfs on a loop device", "squashfs /dev/loop0");
    row("empty source", "tmpfs ");
}

void TestStorage::skipsNonLocalMounts() {
    QFETCH(const QByteArray, mount);

    const auto devices = collect(k_root + mount);

    QCOMPARE(m_queried, QByteArrayList{ "/" });
    QCOMPARE(devices.keys(), QByteArrayList{ "/dev/nvme0n1p2" });
}

void TestStorage::queriesLocalMounts_data() {
    QTest::addColumn<QByteArray>("mount");
    QTest::addColumn<QByteArray>("path");
    QTest::addColumn<QByteArray>("device");

    QTest::newRow("ext4") << QByteArray("90 34 8:1 / /mnt/data rw shared:9 - ext4 /dev/sda1 rw\n")
                          << QByteArray("/mnt/data") << QByteArray("/dev/sda1");
    QTest::newRow("btrfs") << QByteArray("90 34 0:50 /@d /mnt/data rw shared:9 - btrfs /dev/sda1 rw\n")
                           << QByteArray("/mnt/data") << QByteArray("/dev/sda1");
    QTest::newRow("device-mapper") << QByteArray("90 34 254:0 / /mnt/data rw - ext4 /dev/mapper/luks-data rw\n")
                                   << QByteArray("/mnt/data") << QByteArray("/dev/mapper/luks-data");
    QTest::newRow("mdadm") << QByteArray("90 34 9:0 / /mnt/data rw - xfs /dev/md0 rw\n") << QByteArray("/mnt/data")
                           << QByteArray("/dev/md0");
    QTest::newRow("ntfs-3g") << QByteArray("90 34 8:1 / /mnt/data rw - fuseblk /dev/sda1 rw\n")
                             << QByteArray("/mnt/data") << QByteArray("/dev/sda1");
    QTest::newRow("zfs") << QByteArray("90 34 0:50 / /tank rw shared:9 - zfs tank/my\\040data rw\n")
                         << QByteArray("/tank") << QByteArray("tank/my data");
    QTest::newRow("escaped path") << QByteArray("90 34 8:1 / /mnt/a\\040b\\011c\\012d\\134040 rw - ext4 /dev/sda1 rw\n")
                                  << QByteArray("/mnt/a b\tc\nd\\040") << QByteArray("/dev/sda1");
    QTest::newRow("several optional fields")
        << QByteArray("90 34 8:1 / /mnt/data rw shared:9 master:3 propagate_from:2 - ext4 /dev/sda1 rw\n")
        << QByteArray("/mnt/data") << QByteArray("/dev/sda1");
}

void TestStorage::queriesLocalMounts() {
    QFETCH(const QByteArray, mount);
    QFETCH(const QByteArray, path);
    QFETCH(const QByteArray, device);

    const auto devices = collect(k_root + mount);

    QCOMPARE(m_queried, (QByteArrayList{ "/", path }));
    QCOMPARE(devices.size(), 2);
    QVERIFY(devices.contains(device));
    QCOMPARE(devices[device].totalBytes, 1000);
    QCOMPARE(devices[device].usedBytes, 600);
    QVERIFY(!devices[device].hasRoot);
    QVERIFY(devices["/dev/nvme0n1p2"].hasRoot);
}

void TestStorage::skipsLocalMountsHiddenByAnotherMount_data() {
    QTest::addColumn<QByteArray>("cover");

    QTest::newRow("same path") << QByteArray("91 90 0:80 / /mnt/data rw - fuse.rclone gdrive: rw\n");
    QTest::newRow("parent directory") << QByteArray("91 34 0:80 / /mnt rw - autofs systemd-1 rw\n");
}

// statvfs on the hidden mount's path would reach the covering filesystem instead
void TestStorage::skipsLocalMountsHiddenByAnotherMount() {
    QFETCH(const QByteArray, cover);

    collect(k_root + QByteArray("90 34 8:1 / /mnt/data rw - ext4 /dev/sda1 rw\n") + cover);

    QCOMPARE(m_queried, QByteArrayList{ "/" });
}

void TestStorage::queriesLocalMountOnTriggeredAutomount() {
    collect(k_root + QByteArray("90 34 0:80 / /mnt/data rw - autofs systemd-1 rw\n"
                                "91 90 8:1 / /mnt/data rw - ext4 /dev/sda1 rw\n"
                                "92 34 0:81 / /mnt/data2 rw - fuse.rclone gdrive: rw\n"));

    QCOMPARE(m_queried, (QByteArrayList{ "/", "/mnt/data" }));
}

void TestStorage::mergesMountsOfOneDevice() {
    const auto devices = collect(k_root + QByteArray("60 34 0:31 /@home /home rw - btrfs /dev/nvme0n1p2 rw\n"));

    QCOMPARE(devices.size(), 1);
    QCOMPARE(devices["/dev/nvme0n1p2"].totalBytes, 1000);
    QCOMPARE(devices["/dev/nvme0n1p2"].usedBytes, 600);
    QVERIFY(devices["/dev/nvme0n1p2"].hasRoot);
}

void TestStorage::ignoresMountsWithoutCapacity() {
    m_usage.insert("/mnt/data", {});
    const auto devices = collect(k_root + QByteArray("90 34 8:1 / /mnt/data rw - ext4 /dev/sda1 rw\n"));
    m_usage.clear();

    QCOMPARE(devices.keys(), QByteArrayList{ "/dev/nvme0n1p2" });
}

void TestStorage::ignoresMalformedLines() {
    collect(QByteArray("\ngarbage\n90 34 8:1 / /mnt/data rw\n90 34 8:1 / /mnt/data rw - ext4\n") + k_root);

    QCOMPARE(m_queried, QByteArrayList{ "/" });
}

void TestStorage::reportsZfsPoolOnce() {
    m_usage.insert("/data", { .totalBytes = 5000, .availableBytes = 4000 });
    const auto devices = collect("34 2 0:31 / / rw - zfs rpool/root rw\n"
                                 "60 34 0:32 / /home rw - zfs rpool/home rw\n"
                                 "61 34 0:33 / /data rw - zfs rpool/data rw\n");
    m_usage.clear();
    const auto disks = Storage::foldToDisks(devices);

    QCOMPARE(m_queried, (QByteArrayList{ "/", "/home", "/data" }));
    QCOMPARE(disks.keys(), QStringList{ QStringLiteral("rpool") });
    const auto pool = disks.value(QStringLiteral("rpool"));
    QVERIFY(pool.hasRoot);
    QCOMPARE(pool.totalBytes, 1000);
    QCOMPARE(pool.usedBytes, 600);
}

} // namespace caelestia::shell::services

QTEST_GUILESS_MAIN(caelestia::shell::services::TestStorage)

#include "tst_storage.moc"
