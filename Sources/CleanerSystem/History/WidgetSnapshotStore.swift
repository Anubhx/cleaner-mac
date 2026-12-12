import Foundation
import CleanerCore

/// Writes the aggregate widget snapshot that the sandboxed widget extension reads.
public actor WidgetSnapshotStore {
    public nonisolated let fileURL: URL

    public static var defaultFileURL: URL {
        WidgetSnapshot.fileURL(homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
    }

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL
    }

    public func load() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return WidgetSnapshot.decode(data)
    }

    public func save(_ snapshot: WidgetSnapshot) throws {
        try AtomicJSONFile.saveData(try snapshot.encoded(), to: fileURL)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// Rebuilds the widget snapshot from the app's own stores (scan snapshot, Trash history, volume capacity).
public struct WidgetSnapshotPublisher: Sendable {
    private let store: WidgetSnapshotStore
    private let snapshotStore: ScanSnapshotStore
    private let historyStore: CleanHistoryStore
    private let appVersion: @Sendable () -> String
    private let now: @Sendable () -> Date

    public init(
        store: WidgetSnapshotStore = WidgetSnapshotStore(),
        snapshotStore: ScanSnapshotStore,
        historyStore: CleanHistoryStore,
        appVersion: @escaping @Sendable () -> String = {
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0.0"
        },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.snapshotStore = snapshotStore
        self.historyStore = historyStore
        self.appVersion = appVersion
        self.now = now
    }

    /// Returns `true` when a new snapshot was written.
    @discardableResult
    public func publish() async -> Bool {
        let scan = await snapshotStore.load()
        let history = await historyStore.loadEntries()
        let volume = FilesystemProbes.volumeStorageSnapshot(for: FileManager.default.homeDirectoryForCurrentUser)
        let snapshot = WidgetSnapshot.make(
            now: now(),
            appVersion: appVersion(),
            volume: volume,
            scan: scan,
            history: history
        )
        do {
            try await store.save(snapshot)
            return true
        } catch {
            return false
        }
    }
}
