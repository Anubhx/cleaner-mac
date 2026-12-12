import SwiftUI
import WidgetKit
import CleanerCore

// MARK: - Formatting

private enum WidgetFormat {
    static func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .file)
    }

    static func relative(_ date: Date, to now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        // Entries refresh every 30 minutes, so never show a "in 0 seconds" future time.
        return formatter.localizedString(for: min(date, now), relativeTo: now)
    }
}

/// Fill level cues pair color with the percentage text and icon so state never relies on hue alone.
private enum DiskPressure {
    case normal, high, critical

    init(usedFraction: Double) {
        switch usedFraction {
        case ..<0.75: self = .normal
        case ..<0.90: self = .high
        default: self = .critical
        }
    }

    var tint: Color {
        switch self {
        case .normal: .green
        case .high: .orange
        case .critical: .red
        }
    }
}

// MARK: - Root

struct CleanerStatusView: View {
    let entry: CleanerStatusEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallLayout(entry: entry)
            case .systemMedium:
                MediumLayout(entry: entry)
            default:
                LargeLayout(entry: entry)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
        // Small widgets cannot host Links, so the whole widget carries the action.
        .widgetURL(family == .systemSmall ? WidgetDeepLink.scan.url : WidgetDeepLink.open.url)
    }
}

// MARK: - Small

private struct SmallLayout: View {
    let entry: CleanerStatusEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                DiskRing(disk: entry.disk, lineWidth: 7)
                    .frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Free")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(entry.disk.map { WidgetFormat.bytes($0.availableBytes) } ?? "—")
                        .font(.system(.callout, design: .rounded, weight: .semibold))
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            ReclaimableSummary(entry: entry, compact: true)
            Label("Tap to scan", systemImage: "magnifyingglass")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.tint)
        }
    }
}

// MARK: - Medium

private struct MediumLayout: View {
    let entry: CleanerStatusEntry

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(spacing: 6) {
                DiskRing(disk: entry.disk, lineWidth: 9)
                    .frame(width: 84, height: 84)
                Text(entry.disk.map { "\(WidgetFormat.bytes($0.availableBytes)) free" } ?? "Disk unavailable")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            VStack(alignment: .leading, spacing: 8) {
                ReclaimableSummary(entry: entry, compact: false)
                Spacer(minLength: 0)
                ScanButton()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Large

private struct LargeLayout: View {
    let entry: CleanerStatusEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            MediumLayout(entry: entry)
                .frame(height: 110)
            Divider()
            CategoryList(entry: entry)
            Divider()
            CleanupRow(cleanup: entry.snapshot?.cleanup, now: entry.date)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Pieces

private struct DiskRing: View {
    let disk: VolumeStorageSnapshot?
    let lineWidth: CGFloat

    var body: some View {
        let fraction = disk?.usedFraction ?? 0
        let pressure = DiskPressure(usedFraction: fraction)
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            if disk != nil {
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(pressure.tint.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) {
                if disk != nil {
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .font(.system(.title3, design: .serif, weight: .semibold))
                        .minimumScaleFactor(0.6)
                    Text("used")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "externaldrive.badge.questionmark")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Disk usage")
        .accessibilityValue(
            disk.map { "\(Int((fraction * 100).rounded())) percent used, \(WidgetFormat.bytes($0.availableBytes)) free" }
                ?? "Unavailable"
        )
    }
}

private struct ReclaimableSummary: View {
    let entry: CleanerStatusEntry
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let scan = entry.snapshot?.lastScan {
                let isStale = entry.scanFreshness == .stale
                Text(compact ? "Reclaimable" : "Reclaimable from last scan")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(WidgetFormat.bytes(scan.totalReclaimableBytes))
                    .font(.system(compact ? .title3 : .title, design: .serif, weight: .semibold))
                    .foregroundStyle(isStale ? .secondary : .primary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if isStale {
                    Label("Outdated · \(WidgetFormat.relative(scan.finishedAt, to: entry.date))", systemImage: "clock.badge.exclamationmark")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else {
                    Text("Scanned \(WidgetFormat.relative(scan.finishedAt, to: entry.date))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            } else {
                Text("No scan yet")
                    .font(.system(.headline, design: .serif))
                Text(entry.snapshot == nil ? "Open CleanerMac to get started." : "Run a scan to find reclaimable space.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ScanButton: View {
    var body: some View {
        Link(destination: WidgetDeepLink.scan.url) {
            Label("Scan Now", systemImage: "magnifyingglass")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(.tint, in: Capsule())
                .foregroundStyle(.white)
        }
        .accessibilityHint("Opens CleanerMac and starts a scan. Nothing is deleted.")
    }
}

private struct CategoryList: View {
    let entry: CleanerStatusEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("By category")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if let scan = entry.snapshot?.lastScan, !scan.categories.isEmpty {
                ForEach(scan.categories) { total in
                    HStack(spacing: 8) {
                        Image(systemName: total.category.symbolName)
                            .frame(width: 18)
                            .foregroundStyle(.secondary)
                        Text(total.category.displayName)
                            .font(.callout)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(total.itemCount)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Text(WidgetFormat.bytes(total.reclaimableBytes))
                            .font(.callout.monospacedDigit())
                            .frame(minWidth: 62, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                Text("Category totals appear after your first scan.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct CleanupRow: View {
    let cleanup: WidgetSnapshot.Cleanup?
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "trash")
                .frame(width: 18)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                if let cleanup {
                    Text(cleanup.recentItemCount > 0
                         ? "\(WidgetFormat.bytes(cleanup.recentBytes)) moved to Trash this week"
                         : "Nothing moved to Trash this week")
                        .font(.callout)
                    Text("Last cleanup \(WidgetFormat.relative(cleanup.lastTrashedAt, to: now))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("No cleanups yet")
                        .font(.callout)
                    Text("Items you move to Trash appear here.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
