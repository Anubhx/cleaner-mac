import Foundation
import WidgetKit
import CleanerCore
import CleanerSystem

struct CleanerStatusEntry: TimelineEntry {
    let date: Date
    /// Aggregates published by the app; `nil` until CleanerMac has run once or when the file is unreadable.
    let snapshot: WidgetSnapshot?
    /// Live volume capacity read by the widget itself, so disk usage never goes stale with the app closed.
    let disk: VolumeStorageSnapshot?

    var scanFreshness: WidgetSnapshot.ScanFreshness? { snapshot?.scanFreshness(now: date) }
}

enum WidgetSnapshotReader {
    /// The sandboxed extension sees a container as its home directory, so resolve the real one.
    static func realHomeDirectory() -> URL {
        if let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static func load() -> WidgetSnapshot? {
        let url = WidgetSnapshot.fileURL(homeDirectory: realHomeDirectory())
        guard let data = try? Data(contentsOf: url) else { return nil }
        return WidgetSnapshot.decode(data)
    }

    static func liveDisk() -> VolumeStorageSnapshot? {
        FilesystemProbes.volumeStorageSnapshot(for: realHomeDirectory())
    }
}

struct CleanerStatusProvider: TimelineProvider {
    // DEFAULT (change me): how often WidgetKit may refresh disk usage. The app also forces a reload
    // whenever a scan finishes or files are moved to the Trash.
    private static let refreshInterval: TimeInterval = 30 * 60

    func placeholder(in context: Context) -> CleanerStatusEntry {
        .sample(now: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (CleanerStatusEntry) -> Void) {
        completion(context.isPreview ? .sample(now: Date()) : makeEntry(now: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<CleanerStatusEntry>) -> Void) {
        let now = Date()
        let timeline = Timeline(
            entries: [makeEntry(now: now)],
            policy: .after(now.addingTimeInterval(Self.refreshInterval))
        )
        completion(timeline)
    }

    private func makeEntry(now: Date) -> CleanerStatusEntry {
        let snapshot = WidgetSnapshotReader.load()
        return CleanerStatusEntry(
            date: now,
            snapshot: snapshot,
            disk: WidgetSnapshotReader.liveDisk() ?? snapshot?.disk?.volume
        )
    }
}

extension CleanerStatusEntry {
    static func sample(now: Date) -> CleanerStatusEntry {
        let gigabyte: UInt64 = 1_000_000_000
        let disk = VolumeStorageSnapshot(volumeName: "Macintosh HD", totalBytes: 500 * gigabyte, availableBytes: 142 * gigabyte)
        let snapshot = WidgetSnapshot(
            generatedAt: now,
            appVersion: "2.0.0",
            disk: WidgetSnapshot.Disk(disk),
            lastScan: WidgetSnapshot.LastScan(
                finishedAt: now.addingTimeInterval(-2 * 60 * 60),
                totalReclaimableBytes: 12_400_000_000,
                categories: [
                    .init(category: .duplicates, itemCount: 84, reclaimableBytes: 3_100_000_000),
                    .init(category: .largeFiles, itemCount: 17, reclaimableBytes: 5_200_000_000),
                    .init(category: .oldFiles, itemCount: 203, reclaimableBytes: 1_900_000_000),
                    .init(category: .deadFiles, itemCount: 56, reclaimableBytes: 2_200_000_000),
                ]
            ),
            cleanup: WidgetSnapshot.Cleanup(
                lastTrashedAt: now.addingTimeInterval(-26 * 60 * 60),
                recentBytes: 1_800_000_000,
                recentItemCount: 41
            )
        )
        return CleanerStatusEntry(date: now, snapshot: snapshot, disk: disk)
    }
}
