import SwiftUI
import WidgetKit

struct CleanerStatusWidget: Widget {
    static let kind = "io.cleanermac.widget.status"

    // DEFAULT (change me): offered sizes. Add `.systemExtraLarge` only after designing a layout for it.
    private static let families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: CleanerStatusProvider()) { entry in
            CleanerStatusView(entry: entry)
        }
        .configurationDisplayName("Disk Health")
        .description("Disk usage, reclaimable space from your last scan, and a shortcut to start a new scan.")
        .supportedFamilies(Self.families)
    }
}
