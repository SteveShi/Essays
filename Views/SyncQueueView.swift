import SwiftUI
import SwiftData

struct SyncQueueView: View {
    @Environment(AppState.self) var appState: AppState
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \OutboxTask.createdAt, order: .reverse) private var tasks: [OutboxTask]
    
    var body: some View {
        VStack(spacing: 0) {
            header
            
            Divider()
            
            Group {
                if tasks.isEmpty {
                    VStack {
                        emptyStateView
                            .padding(.top, 40)
                        Spacer()
                    }
                } else {
                    taskList
                }
            }
        }
        .background(LiquidGlassTheme.colors.background)
    }
    
    private var header: some View {
        HStack {
            Text(String(localized: "Sync Queue", comment: "Header title for sync queue popover"))
                .font(LiquidGlassTheme.typography.headline)
            
            Spacer()
            
            if !appState.isLocalMode {
                Button {
                    SyncEngine.shared.triggerSync()
                } label: {
                    Image(systemName: "arrow.clockwise.icloud")
                }
                .disabled(SyncEngine.shared.isSyncing)
                .help(String(localized: "Sync Now", comment: "Trigger sync button"))
                .accessibilityLabel(String(localized: "Sync Now", comment: "Accessibility label for trigger sync button"))
            }
        }
        .padding()
    }
    
    private var taskList: some View {
        List {
            let pendingTasks = tasks.filter { $0.state != .completed }
            let completedTasks = tasks.filter { $0.state == .completed }
            
            if !pendingTasks.isEmpty {
                Section(header: Text(String(localized: "Pending", comment: "Section header for pending tasks"))) {
                    ForEach(pendingTasks) { task in
                        taskRow(for: task)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
            }
            
            if !completedTasks.isEmpty {
                Section(header: headerWithClearButton(completedTasks: completedTasks)) {
                    ForEach(completedTasks) { task in
                        taskRow(for: task)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .opacity(0.7)
                    }
                }
            }
        }
        .listStyle(.inset)
    }
    
    private func headerWithClearButton(completedTasks: [OutboxTask]) -> some View {
        HStack {
            Text(String(localized: "Recently Completed", comment: "Section header for completed tasks"))
            Spacer()
            Button {
                for task in completedTasks {
                    modelContext.delete(task)
                }
                try? modelContext.save()
            } label: {
                Text(String(localized: "Clear", comment: "Clear history button"))
                    .font(.caption)
                    .foregroundStyle(LiquidGlassTheme.colors.accent)
            }
            .buttonStyle(.plain)
        }
    }
    
    private func taskRow(for task: OutboxTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(task.type.displayName, systemImage: task.type.icon)
                    .font(LiquidGlassTheme.typography.headline)
                
                Spacer()
                
                statusBadge(for: task)
            }
            
            if let memoId = task.memoId {
                let content = task.contentSummary ?? appState.memos.first(where: { $0.name == memoId })?.content
                
                if let content = content {
                    Text(content)
                        .font(LiquidGlassTheme.typography.body)
                        .lineLimit(2)
                        .padding(.vertical, 4)
                        .foregroundColor(LiquidGlassTheme.colors.text)
                } else if task.type == .deleteMemo {
                    Text(String(localized: "Deleted Memo", comment: "Placeholder for deleted memo in sync queue"))
                        .font(LiquidGlassTheme.typography.body)
                        .italic()
                        .padding(.vertical, 4)
                        .foregroundColor(LiquidGlassTheme.colors.tertiaryText)
                } else {
                    Text(
                        String(
                            localized: "Memo: \(memoId)",
                            comment: "Label showing the memo resource identifier in sync queue"))
                        .font(LiquidGlassTheme.typography.caption)
                        .foregroundStyle(LiquidGlassTheme.colors.tertiaryText)
                }
            }
            
            if let error = task.lastError {
                Text(error)
                    .font(LiquidGlassTheme.typography.caption)
                    .foregroundStyle(.red)
                    .padding(8)
                    .background(Color.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            
            HStack {
                Text(task.createdAt.formatted(.relative(presentation: .numeric)))
                    .font(LiquidGlassTheme.typography.caption2)
                    .foregroundStyle(LiquidGlassTheme.colors.tertiaryText)
                
                Spacer()
                
                if task.attempts > 0 {
                    Text(String(localized: "Attempts: \(task.attempts)", comment: "Retry attempts count"))
                        .font(LiquidGlassTheme.typography.caption2)
                        .foregroundStyle(LiquidGlassTheme.colors.tertiaryText)
                }
            }
        }
        .padding(16)
        .contentCardSurface(cornerRadius: 12)
    }
    
    private func statusBadge(for task: OutboxTask) -> some View {
        let (text, color, icon) = switch task.state {
        case .pending: (String(localized: "Pending"), Color.gray, "clock")
        case .running: (String(localized: "Syncing"), Color.blue, "arrow.triangle.2.circlepath")
        case .retry: (String(localized: "Retrying"), Color.orange, "arrow.clockwise")
        case .error: (String(localized: "Failed"), Color.red, "exclamationmark.circle")
        case .completed: (String(localized: "Completed"), Color.green, "checkmark.circle.fill")
        }
        
        return Label(text, systemImage: icon)
            .font(LiquidGlassTheme.typography.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.1))
            .clipShape(Capsule())
    }
    
    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                appState.isLocalMode
                    ? String(localized: "Local Mode", comment: "Sync queue empty title in local mode")
                    : String(localized: "Queue Clear", comment: "Empty queue title"),
                systemImage: appState.isLocalMode ? "internaldrive.fill" : "checkmark.icloud"
            )
        } description: {
            Text(
                appState.isLocalMode
                    ? String(localized: "Changes are saved directly on this device without cloud synchronization.", comment: "Sync queue empty description in local mode")
                    : String(localized: "All local changes have been synchronized with the server.", comment: "Empty queue description")
            )
        }
    }
}

extension OutboxTaskType {
    var displayName: String {
        switch self {
        case .createMemo: return String(localized: "Create Memo")
        case .updateMemo: return String(localized: "Update Memo")
        case .deleteMemo: return String(localized: "Delete Memo")
        case .archiveMemo: return String(localized: "Archive Memo")
        case .unarchiveMemo: return String(localized: "Unarchive Memo")
        case .togglePinMemo: return String(localized: "Toggle Pin")
        case .unknown: return String(localized: "Unknown Task")
        }
    }
    
    var icon: String {
        switch self {
        case .createMemo: return "plus.square"
        case .updateMemo: return "pencil.and.outline"
        case .deleteMemo: return "trash"
        case .archiveMemo: return "archivebox"
        case .unarchiveMemo: return "arrow.up.bin"
        case .togglePinMemo: return "pin"
        case .unknown: return "questionmark.square"
        }
    }
}
