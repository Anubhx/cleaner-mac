import Testing
import Foundation
@testable import CleanerCore

@Suite("WidgetSnapshot")
struct WidgetSnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(
        _ path: String,
        category: ScanCategory,
        bytes: UInt64,
        keep: Bool = false
    ) -> ScannedItem {
        ScannedItem(
            url: URL(fileURLWithPath: path),
            name: URL(fileURLWithPath: path).lastPathComponent,
            logicalSize: bytes,
            allocatedSize: bytes,
            isDirectory: false,
            category: category,
            isRecommendedKeep: keep
        )
    }

    private func scanSnapshot(finishedAt: Date) -> ScanSnapshot {
        ScanSnapshot(
            startedAt: finishedAt.addingTimeInterval(-30),
            finishedAt: finishedAt,
            duration: 30,
            appVersion: "2.0.0",
            configuration: ScanConfiguration(),
            progress: ScanProgress(phase: .completed),
            categories: [
                CategorySnapshot(category: .duplicates, items: [
                    item("/a/original.bin", category: .duplicates, bytes: 100, keep: true),
                    item("/a/copy.bin", category: .duplicates, bytes: 100),
                ]),
                CategorySnapshot(category: .largeFiles, items: [
                    item("/b/big1.mov", category: .largeFiles, bytes: 1_000),
                    item("/b/big1.mov", category: .largeFiles, bytes: 1_000),
                ]),
            ],
            duplicateGroups: [],
            totalReclaimableBytes: 1_100
        )
    }

    @Test("Builds category totals that skip Keep Original items and repeated URLs")
    func categoryTotals() throws {
        let snapshot = WidgetSnapshot.make(
            now: now,
            appVersion: "2.0.0",
            volume: nil,
            scan: scanSnapshot(finishedAt: now),
            history: []
        )
        let scan = try #require(snapshot.lastScan)
        #expect(scan.totalReclaimableBytes == 1_100)
        #expect(scan.categories.map(\.category) == [.duplicates, .largeFiles])
        #expect(scan.categories[0].itemCount == 1)
        #expect(scan.categories[0].reclaimableBytes == 100)
        #expect(scan.categories[1].itemCount == 1)
        #expect(scan.categories[1].reclaimableBytes == 1_000)
        #expect(scan.totalItemCount == 2)
    }

    @Test("Never serializes file paths or names")
    func omitsPaths() throws {
        let snapshot = WidgetSnapshot.make(
            now: now,
            appVersion: "2.0.0",
            volume: VolumeStorageSnapshot(volumeName: "Macintosh HD", totalBytes: 100, availableBytes: 40),
            scan: scanSnapshot(finishedAt: now),
            history: [TrashHistoryEntry(originalPath: "/Users/me/secret.txt", trashPath: "/Users/me/.Trash/secret.txt", bytes: 5, trashInode: 1, trashedAt: now)]
        )
        let text = try #require(String(data: try snapshot.encoded(), encoding: .utf8))
        #expect(!text.contains("secret"))
        #expect(!text.contains("original.bin"))
        #expect(!text.contains("/a/"))
    }

    @Test("Cleanup totals only count the recent window but report the latest cleanup")
    func cleanupWindow() throws {
        let day: TimeInterval = 86_400
        let history = [
            TrashHistoryEntry(originalPath: "/x", trashPath: "/t/x", bytes: 10, trashInode: 1, trashedAt: now.addingTimeInterval(-1 * day)),
            TrashHistoryEntry(originalPath: "/y", trashPath: "/t/y", bytes: 20, trashInode: 2, trashedAt: now.addingTimeInterval(-3 * day)),
            TrashHistoryEntry(originalPath: "/z", trashPath: "/t/z", bytes: 400, trashInode: 3, trashedAt: now.addingTimeInterval(-30 * day)),
        ]
        let cleanup = try #require(WidgetSnapshot.cleanup(from: history, now: now))
        #expect(cleanup.recentBytes == 30)
        #expect(cleanup.recentItemCount == 2)
        #expect(cleanup.lastTrashedAt == now.addingTimeInterval(-1 * day))
        #expect(WidgetSnapshot.cleanup(from: [], now: now) == nil)
    }

    @Test("Scan freshness flips to stale after the configured interval")
    func freshness() {
        let fresh = WidgetSnapshot.make(now: now, appVersion: "2.0.0", volume: nil,
                                        scan: scanSnapshot(finishedAt: now.addingTimeInterval(-3_600)), history: [])
        #expect(fresh.scanFreshness(now: now) == .fresh)

        let old = WidgetSnapshot.make(now: now, appVersion: "2.0.0", volume: nil,
                                      scan: scanSnapshot(finishedAt: now.addingTimeInterval(-WidgetSnapshot.staleScanInterval - 1)), history: [])
        #expect(old.scanFreshness(now: now) == .stale)

        let none = WidgetSnapshot.make(now: now, appVersion: "2.0.0", volume: nil, scan: nil, history: [])
        #expect(none.scanFreshness(now: now) == nil)
    }

    @Test("Round-trips, and rejects corrupt or newer-schema data")
    func persistenceFormat() throws {
        let snapshot = WidgetSnapshot.make(
            now: now, appVersion: "2.0.0",
            volume: VolumeStorageSnapshot(volumeName: "Macintosh HD", totalBytes: 100, availableBytes: 40),
            scan: scanSnapshot(finishedAt: now), history: []
        )
        #expect(WidgetSnapshot.decode(try snapshot.encoded()) == snapshot)
        #expect(WidgetSnapshot.decode(Data("not json".utf8)) == nil)

        var future = snapshot
        future.schemaVersion = WidgetSnapshot.currentSchemaVersion + 1
        #expect(WidgetSnapshot.decode(try future.encoded()) == nil)
    }

    @Test("File location sits under the home-relative directory the widget sandbox allows")
    func fileLocation() {
        let url = WidgetSnapshot.fileURL(homeDirectory: URL(fileURLWithPath: "/Users/tester", isDirectory: true))
        #expect(url.path == "/Users/tester/Library/Application Support/CleanerMac/Widget/widget-snapshot.json")
    }

    @Test("Deep links round-trip and reject foreign URLs")
    func deepLinks() {
        for link in WidgetDeepLink.allCases {
            #expect(WidgetDeepLink(url: link.url) == link)
        }
        #expect(WidgetDeepLink(url: URL(string: "cleanermac://delete")!) == nil)
        #expect(WidgetDeepLink(url: URL(string: "https://scan")!) == nil)
    }
}
