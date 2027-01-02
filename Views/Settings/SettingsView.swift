import SwiftUI
#if os(macOS)
import AppKit
import KeyboardShortcuts
import UniformTypeIdentifiers
#else
import PhotosUI
#endif

struct SettingsView: View {
    @Environment(AppState.self) var appState: AppState
    @Environment(\.dismiss) private var dismiss
    
    @AppStorage("editorFontSize") private var editorFontSize: Double = 14
    @AppStorage("autoSave") private var autoSave = true
    @AppStorage("theme") private var theme = "system"
    @AppStorage("enableAIFeatures") private var enableAIFeatures = true
    @AppStorage("targetTranslationLanguage") private var targetTranslationLanguage = "auto"
    @State private var aiAvailabilityState: AIAssistantAvailabilityState = .currentSync
    @State private var replaceExistingOnImport = true
    @State private var dataTransferStatus: String?
    @State private var isDataTransferRunning = false
    @State private var showSignOutConfirmation = false
    @State private var showAddAccountSheet = false
    @State private var accountPendingDeletion: Account?
    @State private var localNicknameInput: String = ""
    @State private var localProfileStatus: String?
    #if os(iOS)
    @State private var selectedLocalAvatarItem: PhotosPickerItem?
    #endif
    #if os(macOS)
    @State private var updaterViewModel = UpdaterViewModel.shared
    #endif
    #if os(iOS)
    @State private var showExportPicker = false
    @State private var showImportPicker = false
    @State private var exportData: Data?
    @State private var showShareSheet = false
    @State private var shareItems: [Any] = []
    #endif
    
    var body: some View {
        #if os(macOS)
        TabView {
            generalTab
                .tabItem {
                    Label(String(localized: "General", comment: "Settings tab label"), systemImage: "gear")
                }
            
            editorTab
                .tabItem {
                    Label(String(localized: "Editor", comment: "Settings tab label"), systemImage: "textformat")
                }

            aiTab
                .tabItem {
                    Label(
                        String(localized: "Apple Intelligence", comment: "Settings tab label for AI"),
                        systemImage: AIAssistantAvailabilityState.standardIconName
                    )
                }
            
            accountTab
                .tabItem {
                    Label(String(localized: "Account", comment: "Settings tab label"), systemImage: "person.circle")
                }
        }
        .frame(width: 600, height: 500)
        #else
        Form {
            generalSections
            editorSections
            aiSections
            accountSections
        }
        .navigationTitle(String(localized: "Settings", comment: "Settings navigation title"))
        .task {
            await refreshAIAvailability()
        }
        #endif
    }

    private var generalTab: some View {
        Form {
            generalSections
        }
        .formStyle(.grouped)
        .padding()
    }

    @ViewBuilder
    private var generalSections: some View {
        Section {
            Picker(String(localized: "Appearance", comment: "Theme picker label"), selection: $theme) {
                Text(String(localized: "System", comment: "System theme option")).tag("system")
                Text(String(localized: "Light", comment: "Light theme option")).tag("light")
                Text(String(localized: "Dark", comment: "Dark theme option")).tag("dark")
            }
            #if os(macOS)
            .pickerStyle(.radioGroup)
            #else
            .pickerStyle(.segmented)
            #endif
        } header: {
            Text(String(localized: "Theme", comment: "Theme section header"))
        }
        
        #if os(macOS)
        Section {
            KeyboardShortcuts.Recorder(String(localized: "Quick Input Shortcut", comment: "Shortcut picker label"), name: .toggleQuickInput)
        } header: {
            Text(String(localized: "Shortcuts", comment: "Shortcuts section header"))
        }
        #endif
        
        Section {
            if appState.isLocalMode {
                LabeledContent(String(localized: "Storage Mode", comment: "Storage mode label in local mode")) {
                    Label(
                        String(localized: "Local Mode", comment: "Status label for local server mode"),
                        systemImage: "internaldrive.fill"
                    )
                    .foregroundStyle(.green)
                }
            } else {
                LabeledContent(String(localized: "Network Status", comment: "Network status label")) {
                    Button {
                        appState.checkServerReachability()
                    } label: {
                        let statusDisplay: (text: String, icon: String, color: Color) = {
                            switch appState.connectionState {
                            case .local:
                                return (String(localized: "Local Mode", comment: "Status label for local server mode"), "internaldrive.fill", .green)
                            case .checking:
                                return (String(localized: "Checking…", comment: "Network status: Checking connection"), "arrow.triangle.2.circlepath", .secondary)
                            case .online:
                                return (String(localized: "Online", comment: "Network status: Online"), "checkmark.circle.fill", .green)
                            case .authExpired:
                                return (String(localized: "Auth Expired", comment: "Network status: Authentication expired or invalid"), "exclamationmark.shield.fill", .red)
                            case .serverError:
                                return (String(localized: "Server Error", comment: "Network status: Server returned an error"), "exclamationmark.triangle.fill", .orange)
                            case .serverOffline:
                                return (String(localized: "Server Offline", comment: "Network status: Server unreachable"), "icloud.slash", .orange)
                            case .offline:
                                return (String(localized: "Offline", comment: "Network status: Offline"), "wifi.slash", .secondary)
                            }
                        }()
                        Label(statusDisplay.text, systemImage: statusDisplay.icon)
                            .foregroundStyle(statusDisplay.color)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(String(localized: "Recheck server connectivity", comment: "Accessibility hint for network status"))
                }
                
                if let error = appState.lastConnectionError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Toggle(String(localized: "Auto-save drafts", comment: "Toggle for auto-save"), isOn: $autoSave)
            #if os(macOS)
            Toggle(
                String(localized: "Automatically check for updates", comment: "Toggle for Sparkle automatic update checks"),
                isOn: Binding(
                    get: { updaterViewModel.automaticallyChecksForUpdates },
                    set: { updaterViewModel.automaticallyChecksForUpdates = $0 }
                )
            )
            #endif
        } header: {
            Text(String(localized: "Behavior", comment: "Behavior section header"))
        }
    }
    
    private var editorTab: some View {
        Form {
            editorSections
        }
        .formStyle(.grouped)
        .padding()
    }

    @ViewBuilder
    private var editorSections: some View {
        Section {
            Slider(value: $editorFontSize, in: 10...24, step: 1) {
                HStack {
                    Text(String(localized: "Font Size", comment: "Font size slider label"))
                    Spacer()
                    Text(
                        String(
                            localized: "\(Int(editorFontSize)) pt",
                            comment: "Font size value with points unit"))
                        .monospacedDigit()
                        .foregroundStyle(LiquidGlassTheme.colors.secondaryText)
                }
            }
        } header: {
            Text(String(localized: "Editor Settings", comment: "Editor settings section header"))
        }
        
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(String(localized: "Markdown Support", comment: "Markdown support title"))
                    .font(LiquidGlassTheme.typography.subheadline)
                    .foregroundStyle(LiquidGlassTheme.colors.secondaryText)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "• Headers (# to ######)", comment: "Markdown header help"))
                    Text(String(localized: "• Bold (**text**) and Italic (*text*)", comment: "Markdown style help"))
                    Text(String(localized: "• Links ([text](url))", comment: "Markdown link help"))
                    Text(String(localized: "• Code (`code`) and Code Blocks (```)", comment: "Markdown code help"))
                    Text(String(localized: "• Tags (#tag)", comment: "Markdown tag help"))
                }
                .font(LiquidGlassTheme.typography.footnote)
                .foregroundStyle(LiquidGlassTheme.colors.tertiaryText)
            }
        } header: {
            Text(String(localized: "Formatting", comment: "Formatting section header"))
        }
    }
    
    private var aiTab: some View {
        Form {
            aiSections
        }
        .formStyle(.grouped)
        .padding()
        .task {
            await refreshAIAvailability()
        }
    }

    @ViewBuilder
    private var aiSections: some View {
        let isAppleIntelligenceSupported = aiAvailabilityState.isAvailable

        Section {
            Toggle(
                String(localized: "Enable Apple Intelligence", comment: "Toggle for on-device Apple Intelligence features"),
                isOn: Binding(
                    get: { isAppleIntelligenceSupported ? enableAIFeatures : false },
                    set: { enableAIFeatures = $0 }
                )
            )
            .disabled(!isAppleIntelligenceSupported)
            .opacity(isAppleIntelligenceSupported ? 1.0 : 0.55)

            LabeledContent(String(localized: "Status", comment: "AI status label")) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(isAppleIntelligenceSupported ? Color.green : Color.secondary)
                        .frame(width: 8, height: 8)
                    Text(aiAvailabilityState.localizedTitle)
                        .foregroundStyle(LiquidGlassTheme.colors.secondaryText)
                    Button {
                        Task { await refreshAIAvailability() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(String(localized: "Recheck Availability", comment: "Accessibility label for recheck AI availability button"))
                }
            }

            if !isAppleIntelligenceSupported {
                Text(aiAvailabilityState.localizedDescription)
                    .font(LiquidGlassTheme.typography.caption)
                    .foregroundStyle(LiquidGlassTheme.colors.secondaryText)
                    .opacity(0.8)
            }

            Picker(
                String(localized: "Target Language", comment: "AI translation target language picker"),
                selection: $targetTranslationLanguage
            ) {
                Text(String(localized: "Auto (Chinese ↔ English)", comment: "Auto translation language option")).tag("auto")
                Text(String(localized: "Simplified Chinese", comment: "Simplified Chinese translation option")).tag("zh-Hans")
                Text(String(localized: "Traditional Chinese", comment: "Traditional Chinese translation option")).tag("zh-Hant")
                Text(String(localized: "English", comment: "English translation option")).tag("en")
                Text(String(localized: "Japanese", comment: "Japanese translation option")).tag("ja")
                Text(String(localized: "Spanish", comment: "Spanish translation option")).tag("es")
                Text(String(localized: "French", comment: "French translation option")).tag("fr")
            }
            .disabled(!isAppleIntelligenceSupported || !enableAIFeatures)
            .opacity((isAppleIntelligenceSupported && enableAIFeatures) ? 1.0 : 0.55)
        } header: {
            Label(
                String(localized: "Apple Intelligence", comment: "Apple Intelligence settings section header"),
                systemImage: AIAssistantAvailabilityState.standardIconName
            )
            .foregroundStyle(isAppleIntelligenceSupported ? LiquidGlassTheme.colors.text : LiquidGlassTheme.colors.secondaryText)
            .opacity(isAppleIntelligenceSupported ? 1.0 : 0.6)
        } footer: {
            Text(String(localized: "AI features use Apple Intelligence on-device processing and will not send any data to the cloud.", comment: "Privacy notice for on-device Apple Intelligence"))
                .opacity(isAppleIntelligenceSupported ? 1.0 : 0.65)
        }
    }

    @MainActor
    private func refreshAIAvailability() async {
        aiAvailabilityState = .checking
        aiAvailabilityState = await AIAssistantAvailabilityState.current()
    }

    private var accountTab: some View {
        Form {
            accountSections
        }
        .formStyle(.grouped)
        .padding()
    }

    @ViewBuilder
    private var accountSections: some View {
            Section {
                if let user = appState.currentUser {
                    HStack(spacing: 16) {
                        AccountAvatarView(
                            displayName: user.displayNameResolved,
                            avatarPath: appState.activeAccount?.avatarPath ?? user.avatarUrl,
                            isLocalMode: appState.isLocalMode,
                            size: 48,
                            revision: appState.avatarRevision
                        )
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text(user.displayNameResolved)
                                .font(LiquidGlassTheme.typography.headline)
                            
                            if appState.isLocalMode {
                                Text(String(localized: "Local Mode", comment: "Account mode label in settings"))
                                    .font(LiquidGlassTheme.typography.subheadline)
                                    .foregroundStyle(.green)
                            } else {
                                Text(user.email ?? user.username)
                                    .font(LiquidGlassTheme.typography.subheadline)
                                    .foregroundStyle(LiquidGlassTheme.colors.secondaryText)
                            }
                        }
                    }

                    if appState.isLocalMode {
                        HStack(spacing: 10) {
                            TextField(
                                String(localized: "Nickname", comment: "Label for local account nickname"),
                                text: $localNicknameInput
                            )
                            .onSubmit {
                                saveLocalNickname()
                            }

                            Button(String(localized: "Save", comment: "Save button text")) {
                                saveLocalNickname()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(
                                localNicknameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    || localNicknameInput.trimmingCharacters(in: .whitespacesAndNewlines) == user.displayNameResolved
                            )
                        }

                        HStack(spacing: 10) {
                            #if os(macOS)
                            Button {
                                pickLocalAvatarOnMac()
                            } label: {
                                Label(
                                    String(localized: "Change Avatar…", comment: "Button to pick local account avatar"),
                                    systemImage: "photo"
                                )
                            }
                            .buttonStyle(.bordered)
                            #else
                            PhotosPicker(selection: $selectedLocalAvatarItem, matching: .images) {
                                Label(
                                    String(localized: "Change Avatar…", comment: "Button to pick local account avatar"),
                                    systemImage: "photo"
                                )
                            }
                            .buttonStyle(.bordered)
                            #endif

                            if !(appState.activeAccount?.avatarPath?.isEmpty ?? true) {
                                Button(role: .destructive) {
                                    appState.removeLocalAccountAvatar()
                                    localProfileStatus = String(localized: "Avatar removed.", comment: "Status after removing custom avatar")
                                } label: {
                                    Label(
                                        String(localized: "Remove Avatar", comment: "Button to remove custom avatar"),
                                        systemImage: "trash"
                                    )
                                }
                                .buttonStyle(.bordered)
                            }
                        }

                        if let localProfileStatus {
                            Text(localProfileStatus)
                                .font(LiquidGlassTheme.typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(String(localized: "Profile", comment: "Profile section header"))
            }
            .onAppear {
                localNicknameInput = appState.activeAccount?.displayName
                    ?? appState.currentUser?.displayNameResolved
                    ?? ""
            }
            .onChange(of: appState.currentUser?.displayNameResolved) { _, newValue in
                if let newValue {
                    localNicknameInput = newValue
                }
            }
            #if os(iOS)
            .onChange(of: selectedLocalAvatarItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    do {
                        if let data = try await newItem.loadTransferable(type: Data.self) {
                            try appState.updateLocalAccountAvatar(imageData: data)
                            localProfileStatus = String(localized: "Avatar updated.", comment: "Status after updating local account avatar")
                        }
                    } catch {
                        localProfileStatus = error.localizedDescription
                    }
                }
            }
            #endif
            
            Section {
                LabeledContent(
                    String(localized: "Version", comment: "App version label"),
                    value: appState.appVersion)

                if appState.isLocalMode {
                    LabeledContent(String(localized: "Mode", comment: "Mode label"),
                                   value: String(localized: "Offline First (Local DB)", comment: "Offline first mode value"))
                    if let folderPath = AccountManager.shared.activeAccount?.dataDirectoryPath,
                       !folderPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        LabeledContent(String(localized: "Data Folder", comment: "Data folder label in account settings")) {
                            HStack(spacing: 8) {
                                Text(folderPath)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                #if os(macOS)
                                Button {
                                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: folderPath)
                                } label: {
                                    Image(systemName: "folder")
                                }
                                .buttonStyle(.borderless)
                                .help(String(localized: "Reveal in Finder", comment: "Tooltip to open local data folder in Finder"))
                                .accessibilityLabel(String(localized: "Reveal in Finder", comment: "Accessibility label for reveal in Finder"))
                                #endif
                            }
                        }
                    }
                } else {
                    LabeledContent(String(localized: "Server", comment: "Server info label"), value: appState.serverURL)
                    if let serverVersion = appState.serverVersion, !serverVersion.isEmpty {
                        LabeledContent(String(localized: "Server Version", comment: "Server version info label"), value: serverVersion)
                    }
                    LabeledContent(
                        String(localized: "AI Tag Suggestions", comment: "Server AI tag suggestions capability label"),
                        value: appState.supportsAITagSuggestions
                            ? String(localized: "Available", comment: "Capability available")
                            : String(localized: "Unavailable", comment: "Capability unavailable")
                    )
                    LabeledContent(
                        String(localized: "AI Transcription", comment: "Server AI transcription capability label"),
                        value: appState.supportsAITranscription
                            ? String(localized: "Available", comment: "Capability available")
                            : String(localized: "Unavailable", comment: "Capability unavailable")
                    )
                }
                
                LabeledContent(
                    String(localized: "Total Memos", comment: "Memos count label"),
                    value: "\(appState.memos.count)")
                
                LabeledContent(
                    String(localized: "Total Tags", comment: "Tags count label"),
                    value: "\(appState.tags.count)")
            } header: {
                Text(String(localized: "Statistics", comment: "Statistics section header"))
                    .font(LiquidGlassTheme.typography.headline)
            }

            Section {
                Toggle(
                    String(localized: "Replace current data when importing", comment: "Toggle for replacing data during archive import"),
                    isOn: $replaceExistingOnImport
                )

                HStack {
                    #if os(iOS)
                    Menu {
                        Button {
                            exportDataArchive()
                        } label: {
                            Label(
                                String(localized: "Save to Files", comment: "Export to Files app"),
                                systemImage: "folder"
                            )
                        }

                        Button {
                            shareDataArchive()
                        } label: {
                            Label(
                                String(localized: "Share (AirDrop, etc.)", comment: "Share via system share sheet"),
                                systemImage: "square.and.arrow.up"
                            )
                        }
                    } label: {
                        Label(
                            String(localized: "Export Data", comment: "Button to export all app data"),
                            systemImage: "square.and.arrow.up"
                        )
                    }
                    .disabled(isDataTransferRunning)
                    #else
                    Button {
                        exportDataArchive()
                    } label: {
                        Label(
                            String(localized: "Export Data", comment: "Button to export all app data"),
                            systemImage: "square.and.arrow.up"
                        )
                    }
                    .disabled(isDataTransferRunning)
                    #endif

                    Button {
                        importDataArchive()
                    } label: {
                        Label(
                            String(localized: "Import Data", comment: "Button to import all app data"),
                            systemImage: "square.and.arrow.down"
                        )
                    }
                    .disabled(isDataTransferRunning)
                }

                Button {
                    exportMarkdownBundle()
                } label: {
                    Label(
                        String(localized: "Export Markdown…", comment: "Button to export all memos as Markdown files"),
                        systemImage: "doc.richtext"
                    )
                }
                .disabled(isDataTransferRunning)

                #if os(macOS)
                if appState.isLocalMode {
                    Button {
                        chooseActiveLocalDataFolder()
                    } label: {
                        Label(
                            String(localized: "Use Existing Local Folder", comment: "Button to select an existing local data folder"),
                            systemImage: "folder"
                        )
                    }
                    .disabled(isDataTransferRunning)
                }
                #endif

                Button {
                    Task {
                        await ImageStorageHelper.shared.clearCache()
                        dataTransferStatus = String(localized: "Cached images cleared.", comment: "Status after clearing image cache")
                    }
                } label: {
                    Label(
                        String(localized: "Clear Image Cache", comment: "Button to clear cached attachment images"),
                        systemImage: "trash"
                    )
                }
                .disabled(isDataTransferRunning)

                if let dataTransferStatus {
                    Text(dataTransferStatus)
                        .font(.caption)
                        .foregroundColor(LiquidGlassTheme.colors.secondaryText)
                        .textSelection(.enabled)
                }
            } header: {
                Text(String(localized: "Data Transfer", comment: "Data transfer settings section header"))
                    .font(LiquidGlassTheme.typography.headline)
            } footer: {
                Text(
                    appState.isLocalMode
                        ? String(localized: "Archives and Markdown exports include text, images, references, comments, locations, tags, and archive state.", comment: "Data transfer archive contents footer for local mode")
                        : String(localized: "Archives include text, images, references, comments, locations, tags, visibility, and archive state.", comment: "Data transfer archive contents footer")
                )
            }
            
            // 已保存的账户列表（支持切换、直接删除与新增）
            Section {
                ForEach(AccountManager.shared.accounts) { account in
                    let isActive = account.id == AccountManager.shared.activeAccountID
                    let isHealthy = appState.hasValidCredentials(for: account)
                    HStack(spacing: 10) {
                        AccountAvatarView(
                            displayName: account.displayName,
                            avatarPath: account.avatarPath,
                            isLocalMode: account.mode == .local,
                            size: 28,
                            revision: appState.avatarRevision
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(account.displayName)
                                    .font(LiquidGlassTheme.typography.body)
                                    .lineLimit(1)

                                if isActive {
                                    Text(String(localized: "Active", comment: "Badge for current active account"))
                                        .font(LiquidGlassTheme.typography.caption2.weight(.medium))
                                        .foregroundStyle(.green)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(Color.green.opacity(0.14)))
                                } else if !isHealthy {
                                    Text(String(localized: "Needs Sign-In", comment: "Badge when remote account token is missing"))
                                        .font(LiquidGlassTheme.typography.caption2.weight(.medium))
                                        .foregroundStyle(.orange)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(Color.orange.opacity(0.14)))
                                }
                            }

                            Text(
                                account.mode == .local
                                    ? String(localized: "Local Mode", comment: "Account mode label")
                                    : (account.serverURL ?? "")
                            )
                            .font(LiquidGlassTheme.typography.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        }

                        Spacer(minLength: 8)

                        if !isActive {
                            Button(String(localized: "Switch", comment: "Button to switch to a saved account")) {
                                appState.switchToAccount(account)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Button(role: .destructive) {
                            accountPendingDeletion = account
                        } label: {
                            Image(systemName: "trash")
                                .font(LiquidGlassTheme.typography.caption)
                                .frame(minWidth: 24, minHeight: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.red)
                        .help(String(localized: "Delete Account", comment: "Tooltip for delete account button"))
                        .accessibilityLabel(String(localized: "Delete Account", comment: "Accessibility label for delete account button"))
                    }
                }

                Button {
                    showAddAccountSheet = true
                } label: {
                    Label(String(localized: "Add Account", comment: "Menu item for adding account"), systemImage: "person.badge.plus")
                }
            } header: {
                Text(String(localized: "Saved Accounts", comment: "Saved accounts section header"))
            }
            .sheet(isPresented: $showAddAccountSheet) {
                LoginView()
                    .environment(appState)
            }
            .confirmationDialog(
                String(localized: "Delete Account?", comment: "Confirmation title for deleting a saved account"),
                isPresented: Binding(
                    get: { accountPendingDeletion != nil },
                    set: { if !$0 { accountPendingDeletion = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = accountPendingDeletion {
                    Button(String(localized: "Delete", comment: "Confirm delete account action"), role: .destructive) {
                        appState.removeAccount(target)
                        accountPendingDeletion = nil
                    }
                }
                Button(String(localized: "Cancel", comment: "Cancel button"), role: .cancel) {
                    accountPendingDeletion = nil
                }
            } message: {
                if let target = accountPendingDeletion {
                    Text(
                        String(
                            localized: "Remove \"\(target.displayName)\" and its saved credentials from this device?",
                            comment: "Confirmation message for deleting a saved account"
                        )
                    )
                }
            }
            
            Section {
                HStack {
                    Spacer()

                    Button(
                        appState.isLocalMode
                            ? String(localized: "Exit Local Mode", comment: "Exit local mode button text")
                            : String(localized: "Sign Out", comment: "Sign out button text"),
                        role: .destructive
                    ) {
                        showSignOutConfirmation = true
                    }
                    .buttonStyle(.bordered)

                    Spacer()
                }
            }
            .confirmationDialog(
                appState.isLocalMode
                    ? String(localized: "Exit Local Mode?", comment: "Exit local mode confirmation title")
                    : String(localized: "Sign Out of Current Account?", comment: "Sign out confirmation title"),
                isPresented: $showSignOutConfirmation,
                titleVisibility: .visible
            ) {
                Button(
                    appState.isLocalMode
                        ? String(localized: "Exit Local Mode", comment: "Confirm exiting local mode action")
                        : String(localized: "Sign Out", comment: "Confirm sign out action"),
                    role: .destructive
                ) {
                    appState.clearCredentials()
                    dismiss()
                }
                Button(String(localized: "Cancel", comment: "Cancel button"), role: .cancel) {}
            } message: {
                Text(
                    appState.isLocalMode
                        ? String(localized: "Your local memos and attachments remain saved on this device. You can switch back to your local account at any time.", comment: "Exit local mode confirmation message")
                        : String(localized: "Local cached images will be cleared. You can sign in again at any time.", comment: "Sign out confirmation message")
                )
            }
        #if os(iOS)
        .fileExporter(
            isPresented: $showExportPicker,
            document: JSONDocument(data: exportData ?? Data()),
            contentType: .json,
            defaultFilename: "Essays Archive.\(DataTransferService.archiveFileExtension)"
        ) { result in
            switch result {
            case .success:
                dataTransferStatus = String(localized: "Data export completed.", comment: "Status after data export succeeds")
            case .failure(let error):
                dataTransferStatus = String(
                    format: String(localized: "Data export failed: %@", comment: "Status after data export fails"),
                    error.localizedDescription
                )
            }
        }
        .fileImporter(
            isPresented: $showImportPicker,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                isDataTransferRunning = true
                defer { isDataTransferRunning = false }

                do {
                    let _ = url.startAccessingSecurityScopedResource()
                    defer { url.stopAccessingSecurityScopedResource() }

                    let data = try Data(contentsOf: url)
                    let importedCount = try DataTransferService.importArchive(
                        from: data,
                        intoAccountID: appState.activeAccountID,
                        replaceExisting: replaceExistingOnImport
                    )
                    appState.loadLocalCachedMemos()
                    NotificationCenter.default.post(name: .syncCompleted, object: nil)
                    dataTransferStatus = String(
                        format: String(localized: "Data import completed: %lld memos.", comment: "Status after data import succeeds"),
                        Int64(importedCount)
                    )
                } catch {
                    dataTransferStatus = String(
                        format: String(localized: "Data import failed: %@", comment: "Status after data import fails"),
                        error.localizedDescription
                    )
                }
            case .failure(let error):
                dataTransferStatus = String(
                    format: String(localized: "Data import failed: %@", comment: "Status after data import fails"),
                    error.localizedDescription
                )
            }
        }
        .sheet(isPresented: $showShareSheet) {
            if !shareItems.isEmpty {
                ShareSheet(items: shareItems)
            }
        }
        #endif
    }

    #if os(iOS)
    private func shareDataArchive() {
        do {
            let data = try DataTransferService.exportArchive(forAccountID: appState.activeAccountID)

            // 创建临时文件
            let tempDir = FileManager.default.temporaryDirectory
            let filename = "Essays Archive \(Date().formatted(date: .numeric, time: .omitted)).\(DataTransferService.archiveFileExtension)"
            let fileURL = tempDir.appendingPathComponent(filename)

            try data.write(to: fileURL, options: .atomic)

            shareItems = [fileURL]
            showShareSheet = true
        } catch {
            dataTransferStatus = String(
                format: String(localized: "Data export failed: %@", comment: "Status after data export fails"),
                error.localizedDescription
            )
        }
    }
    #endif

    private func exportDataArchive() {
        #if os(macOS)
        isDataTransferRunning = true
        defer { isDataTransferRunning = false }

        do {
            let data = try DataTransferService.exportArchive(forAccountID: appState.activeAccountID)
            let panel = NSSavePanel()
            panel.canCreateDirectories = true
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = String(localized: "Essays Archive", comment: "Default export archive file name")
                + "."
                + DataTransferService.archiveFileExtension
            panel.message = String(localized: "Choose where to save the Essays data archive.", comment: "Message for export archive save panel")
            panel.prompt = String(localized: "Export", comment: "Confirm button for export archive panel")

            if panel.runModal() == .OK, let url = panel.url {
                try data.write(to: url, options: .atomic)
                dataTransferStatus = String(localized: "Data export completed.", comment: "Status after data export succeeds")
            }
        } catch {
            dataTransferStatus = String(
                format: String(localized: "Data export failed: %@", comment: "Status after data export fails"),
                error.localizedDescription
            )
        }
        #else
        do {
            exportData = try DataTransferService.exportArchive(forAccountID: appState.activeAccountID)
            showExportPicker = true
        } catch {
            dataTransferStatus = String(
                format: String(localized: "Data export failed: %@", comment: "Status after data export fails"),
                error.localizedDescription
            )
        }
        #endif
    }

    private func importDataArchive() {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        panel.message = String(localized: "Choose an Essays data archive to import.", comment: "Message for import archive open panel")
        panel.prompt = String(localized: "Import", comment: "Confirm button for import archive panel")

        guard panel.runModal() == .OK, let url = panel.url else { return }

        isDataTransferRunning = true
        defer { isDataTransferRunning = false }

        do {
            let data = try Data(contentsOf: url)
            let importedCount = try DataTransferService.importArchive(
                from: data,
                intoAccountID: appState.activeAccountID,
                replaceExisting: replaceExistingOnImport
            )
            appState.loadLocalCachedMemos()
            NotificationCenter.default.post(name: .syncCompleted, object: nil)
            dataTransferStatus = String(
                format: String(localized: "Data import completed: %lld memos.", comment: "Status after data import succeeds"),
                Int64(importedCount)
            )
        } catch {
            dataTransferStatus = String(
                format: String(localized: "Data import failed: %@", comment: "Status after data import fails"),
                error.localizedDescription
            )
        }
        #else
        showImportPicker = true
        #endif
    }

    private func saveLocalNickname() {
        do {
            try appState.updateLocalAccountNickname(localNicknameInput)
            localProfileStatus = String(localized: "Nickname updated.", comment: "Status after updating local account nickname")
        } catch {
            localProfileStatus = error.localizedDescription
        }
    }

    #if os(macOS)
    private func pickLocalAvatarOnMac() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.prompt = String(localized: "Choose", comment: "Confirm button for avatar image picker")
        panel.message = String(localized: "Choose an image for your local account avatar.", comment: "Message for avatar picker panel")

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            try appState.updateLocalAccountAvatar(imageData: data)
            localProfileStatus = String(localized: "Avatar updated.", comment: "Status after updating local account avatar")
        } catch {
            localProfileStatus = error.localizedDescription
        }
    }
    #endif

    private func exportMarkdownBundle() {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Export", comment: "Confirm button for Markdown export folder picker")
        panel.message = String(localized: "Choose a folder to export your memos as Markdown files.", comment: "Message for Markdown export folder picker")

        guard panel.runModal() == .OK, let parentURL = panel.url else { return }

        isDataTransferRunning = true
        defer { isDataTransferRunning = false }

        do {
            let result = try DataTransferService.exportMarkdownBundle(
                forAccountID: appState.activeAccountID,
                isLocalMode: appState.isLocalMode,
                into: parentURL
            )
            dataTransferStatus = String(
                format: String(localized: "Exported %lld memos (%lld attachments) to Markdown.", comment: "Status after Markdown export succeeds"),
                Int64(result.memoCount),
                Int64(result.attachmentCount)
            )
            NSWorkspace.shared.activateFileViewerSelecting([result.directoryURL])
        } catch {
            dataTransferStatus = String(
                format: String(localized: "Markdown export failed: %@", comment: "Status after Markdown export fails"),
                error.localizedDescription
            )
        }
        #else
        isDataTransferRunning = true
        defer { isDataTransferRunning = false }

        do {
            let result = try DataTransferService.exportMarkdownBundle(
                forAccountID: appState.activeAccountID,
                isLocalMode: appState.isLocalMode,
                into: FileManager.default.temporaryDirectory
            )
            shareItems = [result.directoryURL]
            showShareSheet = true
            dataTransferStatus = String(
                format: String(localized: "Exported %lld memos (%lld attachments) to Markdown.", comment: "Status after Markdown export succeeds"),
                Int64(result.memoCount),
                Int64(result.attachmentCount)
            )
        } catch {
            dataTransferStatus = String(
                format: String(localized: "Markdown export failed: %@", comment: "Status after Markdown export fails"),
                error.localizedDescription
            )
        }
        #endif
    }

    private func chooseActiveLocalDataFolder() {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Select", comment: "Confirm button for folder picker")
        panel.message = String(localized: "Choose an existing local data folder to restore or sync local data.", comment: "Message for choosing an existing local data folder")

        if panel.runModal() == .OK, let url = panel.url {
            appState.updateLocalDataFolder(url)
            dataTransferStatus = String(localized: "Local data folder updated.", comment: "Status after local data folder selection")
        }
        #else
        dataTransferStatus = String(localized: "Local folder selection is not available on this device.", comment: "Status when local folder selection is unavailable")
        #endif
    }
}

#if os(iOS)
import UniformTypeIdentifiers

struct JSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        return FileWrapper(regularFileWithContents: data)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        // No update needed
    }
}
#endif

