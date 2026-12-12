import Foundation

/// Aggregate-only data the main app publishes for the widget extension.
///
/// Contains no file names or paths on purpose: widgets are visible on the desktop and the extension
/// is sandboxed with read access to a single directory, so only totals cross the boundary.
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    /// Directory (relative to the user's home) the app writes to and the widget sandbox may read.
    /// Must match the home-relative-path entitlement in `Resources/CleanerWidget.entitlements`.
    public static let relativeDirectoryPath = "Library/Application Support/CleanerMac/Widget"
    public static let fileName = "widget-snapshot.json"

    /// Scan results older than this are shown as outdated in the widget.
    public static let staleScanInterval: TimeInterval = 7 * 24 * 60 * 60
    /// Window used for the "moved to Trash recently" figure.
    public static let recentCleanupWindow: TimeInterval = 7 * 24 * 60 * 60

    public struct Disk: Codable, Sendable, Equatable {
        public var volumeName: String
        public var totalBytes: UInt64
        public var availableBytes: UInt64

        public init(volumeName: String, totalBytes: UInt64, availableBytes: UInt64) {
            self.volumeName = volumeName
            self.totalBytes = totalBytes
            self.availableBytes = availableBytes
        }

        public init(_ volume: VolumeStorageSnapshot) {
            self.init(
                volumeName: volume.volumeName,
                totalBytes: volume.totalBytes,
                availableBytes: volume.availableBytes
            )
        }

        public var volume: VolumeStorageSnapshot {
            VolumeStorageSnapshot(volumeName: volumeName, totalBytes: totalBytes, availableBytes: availableBytes)
        }
    }

    public struct CategoryTotal: Codable, Sendable, Equatable, Identifiable {
        public var category: ScanCategory
        public var itemCount: Int
        public var reclaimableBytes: UInt64

        public var id: String { category.rawValue }

        public init(category: ScanCategory, itemCount: Int, reclaimableBytes: UInt64) {
            self.category = category
            self.itemCount = itemCount
            self.reclaimableBytes = reclaimableBytes
        }
    }

    public struct LastScan: Codable, Sendable, Equatable {
        public var finishedAt: Date
        public var totalReclaimableBytes: UInt64
        public var categories: [CategoryTotal]

        public init(finishedAt: Date, totalReclaimableBytes: UInt64, categories: [CategoryTotal]) {
            self.finishedAt = finishedAt
            self.totalReclaimableBytes = totalReclaimableBytes
            self.categories = categories
        }

        public var totalItemCount: Int {
            categories.reduce(0) { $0 + $1.itemCount }
        }
    }

    public struct Cleanup: Codable, Sendable, Equatable {
        public var lastTrashedAt: Date
        public var recentBytes: UInt64
        public var recentItemCount: Int

        public init(lastTrashedAt: Date, recentBytes: UInt64, recentItemCount: Int) {
            self.lastTrashedAt = lastTrashedAt
            self.recentBytes = recentBytes
            self.recentItemCount = recentItemCount
        }
    }

    public enum ScanFreshness: Sendable, Equatable {
        case fresh
        case stale
    }

    public var schemaVersion: Int
    public var generatedAt: Date
    public var appVersion: String
    public var disk: Disk?
    public var lastScan: LastScan?
    public var cleanup: Cleanup?

    public init(
        schemaVersion: Int = WidgetSnapshot.currentSchemaVersion,
        generatedAt: Date,
        appVersion: String,
        disk: Disk? = nil,
        lastScan: LastScan? = nil,
        cleanup: Cleanup? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.appVersion = appVersion
        self.disk = disk
        self.lastScan = lastScan
        self.cleanup = cleanup
    }

    public func scanFreshness(now: Date) -> ScanFreshness? {
        guard let lastScan else { return nil }
        return now.timeIntervalSince(lastScan.finishedAt) > Self.staleScanInterval ? .stale : .fresh
    }

    // MARK: - Building

    public static func make(
        now: Date,
        appVersion: String,
        volume: VolumeStorageSnapshot?,
        scan: ScanSnapshot?,
        history: [TrashHistoryEntry]
    ) -> WidgetSnapshot {
        WidgetSnapshot(
            generatedAt: now,
            appVersion: appVersion,
            disk: volume.map(Disk.init),
            lastScan: scan.map(lastScan(from:)),
            cleanup: cleanup(from: history, now: now)
        )
    }

    static func lastScan(from snapshot: ScanSnapshot) -> LastScan {
        let totals: [CategoryTotal] = ScanCategory.allCases.compactMap { category in
            guard let entry = snapshot.categories.first(where: { $0.category == category }) else { return nil }
            var seen = Set<URL>()
            var count = 0
            var bytes: UInt64 = 0
            for item in entry.items where !item.isRecommendedKeep {
                guard seen.insert(item.url).inserted else { continue }
                count += 1
                bytes &+= item.reclaimableDiskBytes
            }
            return CategoryTotal(category: category, itemCount: count, reclaimableBytes: bytes)
        }
        return LastScan(
            finishedAt: snapshot.finishedAt,
            totalReclaimableBytes: snapshot.totalReclaimableBytes,
            categories: totals
        )
    }

    static func cleanup(from history: [TrashHistoryEntry], now: Date) -> Cleanup? {
        guard let latest = history.map(\.trashedAt).max() else { return nil }
        let cutoff = now.addingTimeInterval(-recentCleanupWindow)
        let recent = history.filter { $0.trashedAt >= cutoff }
        return Cleanup(
            lastTrashedAt: latest,
            recentBytes: recent.reduce(0) { $0 &+ $1.bytes },
            recentItemCount: recent.count
        )
    }

    // MARK: - Persistence format

    public static func fileURL(homeDirectory: URL) -> URL {
        homeDirectory
            .appendingPathComponent(relativeDirectoryPath, isDirectory: true)
            .appendingPathComponent(fileName, isDirectory: false)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    /// Returns `nil` for unreadable, corrupt, or newer-schema data so the widget degrades to its empty state.
    public static func decode(_ data: Data) -> WidgetSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(WidgetSnapshot.self, from: data),
              snapshot.schemaVersion == currentSchemaVersion else {
            return nil
        }
        return snapshot
    }
}
