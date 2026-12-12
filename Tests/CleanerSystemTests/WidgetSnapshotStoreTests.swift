import Testing
import Foundation
@testable import CleanerCore
@testable import CleanerSystem

@Suite("WidgetSnapshotStore")
struct WidgetSnapshotStoreTests {
    private func makeFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("WidgetSnapshotStoreTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Widget", isDirectory: true)
            .appendingPathComponent(WidgetSnapshot.fileName, isDirectory: false)
    }

    @Test("Saves atomically, loads back, and clears")
    func saveLoadClear() async throws {
        let fileURL = makeFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent().deletingLastPathComponent()) }
        let store = WidgetSnapshotStore(fileURL: fileURL)
        #expect(await store.load() == nil)

        let snapshot = WidgetSnapshot(generatedAt: Date(timeIntervalSince1970: 1_800_000_000), appVersion: "2.0.0")
        try await store.save(snapshot)
        #expect(await store.load() == snapshot)

        await store.clear()
        #expect(await store.load() == nil)
    }

    @Test("Publisher reflects the saved scan snapshot and Trash history")
    func publisherBuildsFromStores() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WidgetPublisherTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let widgetStore = WidgetSnapshotStore(fileURL: root.appendingPathComponent("widget/widget-snapshot.json"))
        let scanStore = ScanSnapshotStore(fileURL: root.appendingPathComponent("session/last-scan.json"))
        let historyStore = CleanHistoryStore(fileURL: root.appendingPathComponent("trash-history.json"))

        try await scanStore.save(ScanSnapshot(
            startedAt: now.addingTimeInterval(-10), finishedAt: now, duration: 10, appVersion: "2.0.0",
            configuration: ScanConfiguration(), progress: ScanProgress(phase: .completed),
            categories: [], duplicateGroups: [], totalReclaimableBytes: 4_242
        ))
        await historyStore.append([TrashHistoryEntry(originalPath: "/a", trashPath: "/t/a", bytes: 7, trashInode: 1, trashedAt: now)])

        let publisher = WidgetSnapshotPublisher(
            store: widgetStore, snapshotStore: scanStore, historyStore: historyStore,
            appVersion: { "9.9.9" }, now: { now }
        )
        #expect(await publisher.publish())

        let published = try #require(await widgetStore.load())
        #expect(published.appVersion == "9.9.9")
        #expect(published.lastScan?.totalReclaimableBytes == 4_242)
        #expect(published.cleanup?.recentBytes == 7)
    }
}
