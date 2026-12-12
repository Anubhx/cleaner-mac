import Foundation
import WidgetKit
import CleanerCore
import CleanerSystem
import CleanerUI

/// Publishes the widget snapshot and asks WidgetKit to reload after the app's own stores change.
struct WidgetPublishing: Sendable {
    let publisher: WidgetSnapshotPublisher

    func refresh() async {
        guard await publisher.publish() else { return }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Decorates the scan snapshot store so the widget updates whenever a snapshot is saved or cleared.
struct WidgetPublishingSnapshotStore: ScanSnapshotStoring {
    let base: ScanSnapshotStore
    let widget: WidgetPublishing

    func load() async -> ScanSnapshot? {
        await base.load()
    }

    func save(_ snapshot: ScanSnapshot) async throws {
        try await base.save(snapshot)
        await widget.refresh()
    }

    func clear() async {
        await base.clear()
        await widget.refresh()
    }
}

/// Decorates the Trash history store so the widget updates after cleanups and restores.
struct WidgetPublishingHistoryStore: HistoryStoring {
    let base: CleanHistoryStore
    let widget: WidgetPublishing

    func loadEntries() async -> [TrashHistoryEntry] {
        await base.loadEntries()
    }

    func append(_ newEntries: [TrashHistoryEntry]) async {
        await base.append(newEntries)
        await widget.refresh()
    }

    func remove(ids: Set<UUID>) async {
        await base.remove(ids: ids)
        await widget.refresh()
    }
}

/// Hands widget deep links to the workspace once the app has finished loading its saved state.
@MainActor
final class WidgetLinkRouter {
    static let shared = WidgetLinkRouter()

    private var pending: [WidgetDeepLink] = []
    private var handler: (@MainActor (WidgetDeepLink) -> Void)?

    func receive(_ urls: [URL]) {
        for link in urls.compactMap(WidgetDeepLink.init(url:)) {
            if let handler {
                handler(link)
            } else {
                pending.append(link)
            }
        }
    }

    func install(_ handler: @escaping @MainActor (WidgetDeepLink) -> Void) {
        self.handler = handler
        let queued = pending
        pending.removeAll()
        queued.forEach(handler)
    }
}
