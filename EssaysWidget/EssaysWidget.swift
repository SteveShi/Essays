import WidgetKit
import SwiftUI

private struct WidgetMemoSnapshot: Codable {
    let memoCount: Int
    let recentMemos: [MemoPreview]
    let isEncryptedLocked: Bool

    init(memoCount: Int, recentMemos: [MemoPreview], isEncryptedLocked: Bool = false) {
        self.memoCount = memoCount
        self.recentMemos = recentMemos
        self.isEncryptedLocked = isEncryptedLocked
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.memoCount = try container.decodeIfPresent(Int.self, forKey: .memoCount) ?? 0
        self.recentMemos = try container.decodeIfPresent([MemoPreview].self, forKey: .recentMemos) ?? []
        self.isEncryptedLocked = try container.decodeIfPresent(Bool.self, forKey: .isEncryptedLocked) ?? false
    }
}

struct Provider: TimelineProvider {
    private static let suiteName = "group.com.essays.app"
    private static let snapshotKey = "essays_widget_snapshot"

    private func loadSnapshot() -> WidgetMemoSnapshot {
        guard let defaults = UserDefaults(suiteName: Self.suiteName),
              let data = defaults.data(forKey: Self.snapshotKey),
              let snapshot = try? JSONDecoder().decode(WidgetMemoSnapshot.self, from: data) else {
            return WidgetMemoSnapshot(memoCount: 0, recentMemos: [], isEncryptedLocked: false)
        }
        return snapshot
    }

    func placeholder(in context: Context) -> SimpleEntry {
        SimpleEntry(date: Date(), memoCount: 0, recentMemos: [], isEncryptedLocked: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> Void) {
        let snapshot = loadSnapshot()
        let entry = SimpleEntry(
            date: Date(),
            memoCount: snapshot.memoCount,
            recentMemos: snapshot.recentMemos,
            isEncryptedLocked: snapshot.isEncryptedLocked
        )
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let currentDate = Date()
        let snapshot = loadSnapshot()
        let entry = SimpleEntry(
            date: currentDate,
            memoCount: snapshot.memoCount,
            recentMemos: snapshot.recentMemos,
            isEncryptedLocked: snapshot.isEncryptedLocked
        )

        let nextUpdate = Calendar.current.date(byAdding: .hour, value: 1, to: currentDate) ?? currentDate.addingTimeInterval(3600)
        let timeline = Timeline(entries: [entry], policy: .after(nextUpdate))
        completion(timeline)
    }
}

struct SimpleEntry: TimelineEntry {
    let date: Date
    let memoCount: Int
    let recentMemos: [MemoPreview]
    var isEncryptedLocked: Bool = false
}

struct MemoPreview: Identifiable, Codable {
    let id: String
    let content: String
    let createdAt: Date
}

struct EssaysWidgetEntryView: View {
    var entry: Provider.Entry
    @Environment(\.widgetFamily) var family

    var body: some View {
        if entry.isEncryptedLocked {
            EncryptedVaultWidgetView()
        } else {
            switch family {
            case .systemSmall:
                SmallWidgetView(entry: entry)
            case .systemMedium:
                MediumWidgetView(entry: entry)
            case .systemLarge:
                LargeWidgetView(entry: entry)
            default:
                SmallWidgetView(entry: entry)
            }
        }
    }
}

private struct EncryptedVaultWidgetView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(String(localized: "Encrypted Vault", comment: "Widget title when active local vault is encrypted"))
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(String(localized: "Open Essays to unlock", comment: "Widget subtitle when active local vault is encrypted"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct SmallWidgetView: View {
    let entry: Provider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "note.text")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Spacer()
            }

            Text(String(localized: "Essays", comment: "Widget app name"))
                .font(.headline)

            Spacer()

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(entry.memoCount, format: .number)
                    .font(.title.weight(.bold))
                    .monospacedDigit()
                Text(String(localized: "memos", comment: "Widget memo count label"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct MediumWidgetView: View {
    let entry: Provider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(String(localized: "Recent Memos", comment: "Widget section title"), systemImage: "note.text")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                Text(entry.memoCount, format: .number)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            if entry.recentMemos.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "square.and.pencil")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(String(localized: "No memos yet", comment: "Widget empty state"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(entry.recentMemos.prefix(2)) { memo in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(memo.content)
                                .font(.footnote)
                                .lineLimit(2)
                            Text(memo.createdAt, style: .relative)
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
        .padding()
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct LargeWidgetView: View {
    let entry: Provider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(String(localized: "Recent Memos", comment: "Widget section title"), systemImage: "note.text")
                    .font(.headline)
                Spacer()
                Text(String(localized: "\(entry.memoCount) total", comment: "Widget total count"))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            if entry.recentMemos.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "square.and.pencil")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(String(localized: "No memos yet", comment: "Widget empty state"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(String(localized: "Open Essays to create your first memo", comment: "Widget empty state hint"))
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(entry.recentMemos.prefix(5)) { memo in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(memo.content)
                                .font(.footnote)
                                .lineLimit(2)
                            Text(memo.createdAt, style: .relative)
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
        .padding()
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct EssaysWidget: Widget {
    let kind: String = "EssaysWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            EssaysWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(String(localized: "Essays", comment: "Widget display name"))
        .description(String(localized: "View your recent memos at a glance.", comment: "Widget description"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

#Preview(as: .systemSmall) {
    EssaysWidget()
} timeline: {
    SimpleEntry(date: .now, memoCount: 42, recentMemos: [])
}

#Preview(as: .systemMedium) {
    EssaysWidget()
} timeline: {
    SimpleEntry(date: .now, memoCount: 42, recentMemos: [
        MemoPreview(id: "1", content: "This is a sample memo with some content", createdAt: Date().addingTimeInterval(-3600)),
        MemoPreview(id: "2", content: "Another memo example", createdAt: Date().addingTimeInterval(-7200))
    ])
}
