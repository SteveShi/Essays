import SwiftUI
import QuickLook

struct AttachmentsGridView: View {
    @Environment(AppState.self) var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    
    @State private var quickLookURL: URL?
    
    var images: [(memo: Memo, attachment: Attachment)] {
        var all: [(Memo, Attachment)] = []
        for memo in appState.memos {
            for attachment in memo.attachments {
                if attachment.isImage {
                    all.append((memo, attachment))
                }
            }
        }
        return all.sorted { (a: (memo: Memo, attachment: Attachment), b: (memo: Memo, attachment: Attachment)) -> Bool in
            let timeA = a.attachment.createTime ?? a.memo.createdAt
            let timeB = b.attachment.createTime ?? b.memo.createdAt
            return timeA > timeB
        }
    }
    
    let columns = [
        GridItem(.adaptive(minimum: 160, maximum: 200), spacing: 16)
    ]
    
    var body: some View {
        Group {
            if images.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "No Attachments Yet", comment: "Empty state title for attachments gallery"), systemImage: "photo.on.rectangle.angled")
                } description: {
                    Text(String(localized: "Images attached to your memos will appear here.", comment: "Empty state description for attachments gallery"))
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(images, id: \.attachment.id) { item in
                            GalleryItemView(memo: item.memo, attachment: item.attachment, quickLookURL: $quickLookURL)
                        }
                    }
                    .padding(20)
                }
            }
        }
        .quickLookPreview($quickLookURL)
        .navigationTitle(String(localized: "Attachments", comment: "Gallery view title"))
    }
}

struct GalleryItemView: View {
    let memo: Memo
    let attachment: Attachment
    @Binding var quickLookURL: URL?
    @Environment(AppState.self) var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    
    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                let attachmentURLs = attachment.resolvedURLs(serverURL: appState.serverURL)
                AuthAsyncImage(urls: attachmentURLs) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } placeholder: {
                    Rectangle()
                        .fill(LiquidGlassTheme.colors.tertiaryBackground)
                }
                .frame(minWidth: 0, maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                
                Button {
                    jumpToMemo()
                } label: {
                    Image(systemName: "arrow.up.right.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white, .black.opacity(0.45))
                        .frame(minWidth: 32, minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(6)
                #if os(macOS)
                .opacity(isHovered ? 1 : 0.72)
                #endif
                .accessibilityLabel(String(localized: "Open Source Memo", comment: "Accessibility label for jump to memo button"))
            }
            .onTapGesture {
                openQuickLook()
            }
        }
        .contentCardSurface(isHovered: isHovered, cornerRadius: 12)
        .contextMenu {
            Button {
                openQuickLook()
            } label: {
                Label(String(localized: "Quick Look", comment: "Context menu to preview attachment"), systemImage: "eye")
            }
            Button {
                jumpToMemo()
            } label: {
                Label(String(localized: "Open Source Memo", comment: "Context menu to jump to memo"), systemImage: "doc.text")
            }
        }
        #if os(macOS)
        .onHover { hovering in
            withAnimation(LiquidGlassTheme.animation.adaptive(LiquidGlassTheme.animation.easeOut, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .scaleEffect(isHovered && !reduceMotion ? 1.015 : 1.0)
        #endif
    }

    private func openQuickLook() {
        Task {
            let attachmentURLs = attachment.resolvedURLs(serverURL: appState.serverURL)
            if let local = await ImageStorageHelper.shared.ensureLocalImage(for: attachmentURLs) {
                quickLookURL = local
            }
        }
    }

    private func jumpToMemo() {
        withAnimation(LiquidGlassTheme.animation.adaptive(LiquidGlassTheme.animation.spring, reduceMotion: reduceMotion)) {
            appState.selectedMemoForDetail = memo
            appState.isGalleryMode = false
        }
    }
}
