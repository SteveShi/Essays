import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

struct LoginView: View {
    @Environment(AppState.self) var appState: AppState
    @Environment(\.dismiss) private var dismiss

    enum ServiceMode: String, CaseIterable {
        case remote
        case local

        var displayName: String {
            switch self {
            case .local:
                return String(localized: "Local Mode", comment: "Service mode: local embedded server")
            case .remote:
                return String(localized: "Remote Mode", comment: "Service mode: remote server")
            }
        }
    }

    enum RemoteAuthTab: Int, CaseIterable {
        case token
        case credentials

        var displayName: String {
            switch self {
            case .credentials:
                return String(localized: "Username & Password", comment: "Auth tab: credentials login")
            case .token:
                return String(localized: "Token Login", comment: "Auth tab: token login")
            }
        }
    }

    @State private var selectedMode: ServiceMode = .remote
    @State private var remoteAuthTab: RemoteAuthTab = .token

    @State private var serverURL: String = ""
    @State private var accessToken: String = ""
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var localVaultName: String = ""
    @State private var localDataDirectoryPath: String = ""
    @State private var localFolderBookmark: Data? = nil
    @State private var detectedEncryptedVault: Bool = false
    @State private var showLocalFolderImporter: Bool = false

    @State private var isLoading = false
    @State private var showAccessToken = false
    @State private var errorMessage: String?
    @State private var accountPendingDeletion: Account?

    private var savedAccounts: [Account] {
        AccountManager.shared.accounts
    }

    private var isPresentedAsAddAccountSheet: Bool {
        appState.isLoggedIn
    }

    private var headerSubtitle: String {
        switch selectedMode {
        case .remote:
            return String(localized: "Connect to your Memos server", comment: "Subtitle for login screen")
        case .local:
            return String(localized: "Offline-first local memo workspace", comment: "Subtitle for local mode login screen")
        }
    }

    private var isInsecureNonLocalHTTP: Bool {
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("http://"),
              let url = URL(string: trimmed),
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return false
        }
        return !Self.isLocalHost(host)
    }

    private static func isLocalHost(_ host: String) -> Bool {
        if host == "localhost" || host == "127.0.0.1" || host == "::1" || host.hasSuffix(".local") {
            return true
        }
        if host.hasPrefix("10.") || host.hasPrefix("192.168.") {
            return true
        }
        if host.hasPrefix("172.") {
            let parts = host.split(separator: ".")
            if parts.count >= 2, let second = Int(parts[1]), (16...31).contains(second) {
                return true
            }
        }
        return false
    }

    var body: some View {
        Group {
            #if os(iOS)
            iosBody
            #else
            macOSBody
            #endif
        }
        .onAppear {
            configureInitialFormState()
        }
        #if os(iOS)
        .fileImporter(
            isPresented: $showLocalFolderImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let didAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if didAccess { url.stopAccessingSecurityScopedResource() }
                }
                localDataDirectoryPath = url.path
                localFolderBookmark = VaultSessionManager.makeFolderBookmark(for: url)
                detectedEncryptedVault = (try? ShardedVaultStore.readMeta(in: url)?.isEncrypted) ?? false
                if localVaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    localVaultName = url.lastPathComponent
                }
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        #endif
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
    }

    private func configureInitialFormState() {
        if let reauth = appState.accountReauthNeeded, reauth.mode == .remote {
            selectedMode = .remote
            serverURL = reauth.serverURL ?? ""
            username = reauth.username ?? ""
            accessToken = ""
            password = ""
            return
        }

        if isPresentedAsAddAccountSheet {
            serverURL = ""
            accessToken = ""
            username = ""
            password = ""
            localVaultName = ""
            localDataDirectoryPath = ""
            localFolderBookmark = nil
            detectedEncryptedVault = false
            return
        }

        serverURL = appState.serverURL
        accessToken = ""
        if let account = AccountManager.shared.activeAccount, account.mode == .local {
            selectedMode = .local
            localVaultName = account.displayName
            localDataDirectoryPath = account.dataDirectoryPath ?? ""
            localFolderBookmark = account.bookmarkData
            detectedEncryptedVault = account.isVaultEncrypted
        }
    }

    private func prefillRemoteAccountForReauth(_ account: Account) {
        selectedMode = .remote
        serverURL = account.serverURL ?? ""
        username = account.username ?? ""
        accessToken = ""
        password = ""
        errorMessage = nil
    }

    // MARK: - iOS Body

    #if os(iOS)
    private var iosBody: some View {
        NavigationStack {
            Form {
                if !isPresentedAsAddAccountSheet && !savedAccounts.isEmpty {
                    if let reauth = appState.accountReauthNeeded {
                        Section {
                            Label(
                                String(
                                    localized: "Credentials for \"\(reauth.displayName)\" are missing or expired. Sign in again, switch accounts, or delete it.",
                                    comment: "Banner shown when a remote account needs re-authentication"
                                ),
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        }
                    }

                    Section(String(localized: "Saved Accounts", comment: "Saved accounts section header")) {
                        ForEach(savedAccounts) { account in
                            savedAccountRow(account)
                        }
                    }
                }

                Section {
                    Picker(String(localized: "Mode", comment: "Service mode picker label"), selection: $selectedMode) {
                        ForEach(ServiceMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(String(localized: "Service Mode", comment: "Service mode section header"))
                }

                switch selectedMode {
                case .local:
                    Section {
                        TextField(
                            String(localized: "Vault Name (e.g. Personal, Work)", comment: "Placeholder for local vault name"),
                            text: $localVaultName
                        )

                        Button {
                            showLocalFolderImporter = true
                        } label: {
                            HStack {
                                Label(
                                    localDataDirectoryPath.isEmpty
                                        ? String(localized: "Choose Sync / Vault Folder (Optional)", comment: "Button to choose optional local vault folder on iOS")
                                        : URL(fileURLWithPath: localDataDirectoryPath).lastPathComponent,
                                    systemImage: "folder"
                                )
                                Spacer()
                                if !localDataDirectoryPath.isEmpty {
                                    Text(String(localized: "Change", comment: "Change folder label"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        if detectedEncryptedVault {
                            Label(
                                String(localized: "Encrypted vault detected. You will be asked for its password after opening.", comment: "Notice when selected folder contains an encrypted vault"),
                                systemImage: "lock.shield"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Label(String(localized: "Sharded Local Vault", comment: "Local mode storage label"), systemImage: "internaldrive")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(String(localized: "Each memo and attachment is stored as an isolated shard, safe for local storage or cloud sync folders like iCloud Drive.", comment: "Local mode description"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text(String(localized: "Local Vault", comment: "Local mode section header"))
                    }

                case .remote:
                    Section {
                        TextField(String(localized: "https://your-memos-server.com", comment: "Placeholder for server URL field"), text: $serverURL)
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                            .autocorrectionDisabled()

                        if isInsecureNonLocalHTTP {
                            Label(
                                String(localized: "Using unencrypted HTTP on a non-local address exposes credentials in transit. HTTPS is strongly recommended.", comment: "Security warning for non-local HTTP URL"),
                                systemImage: "exclamationmark.shield.fill"
                            )
                            .font(.caption)
                            .foregroundStyle(.orange)
                        }
                    } header: {
                        Text(String(localized: "Server URL", comment: "Label for server URL field"))
                    }

                    Section {
                        Picker(String(localized: "Authentication Method", comment: "Auth method picker label"), selection: $remoteAuthTab) {
                            ForEach(RemoteAuthTab.allCases, id: \.self) { tab in
                                Text(tab.displayName).tag(tab)
                            }
                        }
                        .pickerStyle(.segmented)

                        switch remoteAuthTab {
                        case .token:
                            HStack {
                                Group {
                                    if showAccessToken {
                                        TextField(String(localized: "Access Token", comment: "Placeholder for access token field"), text: $accessToken)
                                    } else {
                                        SecureField(String(localized: "Access Token", comment: "Placeholder for access token field"), text: $accessToken)
                                    }
                                }
                                .textContentType(.password)
                                .autocapitalization(.none)
                                .autocorrectionDisabled()

                                Button {
                                    showAccessToken.toggle()
                                } label: {
                                    Image(systemName: showAccessToken ? "eye.slash" : "eye")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(
                                    showAccessToken
                                        ? String(localized: "Hide Access Token", comment: "Accessibility label to hide token")
                                        : String(localized: "Show Access Token", comment: "Accessibility label to show token")
                                )
                            }
                        case .credentials:
                            TextField(String(localized: "Username", comment: "Placeholder for username field"), text: $username)
                                .textContentType(.username)
                                .autocapitalization(.none)
                                .autocorrectionDisabled()

                            SecureField(String(localized: "Password", comment: "Placeholder for password field"), text: $password)
                                .textContentType(.password)
                        }
                    } header: {
                        Text(String(localized: "Authentication", comment: "Authentication section header"))
                    }
                }

                if let error = errorMessage {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.callout)
                    }
                }

                Section {
                    Button {
                        Task {
                            await signIn()
                        }
                    } label: {
                        HStack {
                            if isLoading {
                                ProgressView()
                            }
                            Text(signInButtonTitle)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .disabled(!canSignIn)
                }
            }
            .navigationTitle(
                isPresentedAsAddAccountSheet
                    ? String(localized: "Add Account", comment: "Sheet title when adding an account")
                    : String(localized: "Essays", comment: "Application name")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isPresentedAsAddAccountSheet {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(String(localized: "Cancel", comment: "Cancel button")) {
                            dismiss()
                        }
                    }
                }
            }
        }
    }
    #endif

    // MARK: - macOS Body

    #if os(macOS)
    private var macOSBody: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 24)

                VStack(spacing: 22) {
                    headerView

                    if !isPresentedAsAddAccountSheet && !savedAccounts.isEmpty {
                        savedAccountsSection
                        Divider()
                    }

                    loginForm
                }
                .padding(28)
                .frame(width: 440)
                .contentCardSurface(cornerRadius: 16)

                Spacer(minLength: 24)
            }
            .frame(maxWidth: .infinity, minHeight: isPresentedAsAddAccountSheet ? 460 : 560)
        }
        .background(LiquidGlassTheme.colors.windowBackground.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            if isPresentedAsAddAccountSheet {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(16)
                .accessibilityLabel(String(localized: "Close", comment: "Close modal button"))
            }
        }
    }

    private var headerView: some View {
        VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.accentColor.opacity(0.14))
                .frame(width: 48, height: 48)
                .overlay(
                    Image(systemName: selectedMode == .local ? "internaldrive" : "note.text")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                )
                .accessibilityHidden(true)

            Text(
                isPresentedAsAddAccountSheet
                    ? String(localized: "Add Account", comment: "Sheet title when adding an account")
                    : String(localized: "Essays", comment: "Application name")
            )
            .font(LiquidGlassTheme.typography.title2)
            .foregroundStyle(LiquidGlassTheme.colors.text)

            Text(headerSubtitle)
                .font(LiquidGlassTheme.typography.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var savedAccountsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let reauth = appState.accountReauthNeeded {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .padding(.top, 1)
                    Text(
                        String(
                            localized: "Credentials for \"\(reauth.displayName)\" are missing or expired. Sign in again, switch accounts, or delete it.",
                            comment: "Banner shown when a remote account needs re-authentication"
                        )
                    )
                    .font(LiquidGlassTheme.typography.caption)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.orange.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.orange.opacity(0.3), lineWidth: 0.5)
                        )
                )
            }

            Text(String(localized: "Saved Accounts", comment: "Saved accounts section header"))
                .font(LiquidGlassTheme.typography.footnote.weight(.semibold))
                .foregroundStyle(.secondary)

            VStack(spacing: 0) {
                ForEach(Array(savedAccounts.enumerated()), id: \.element.id) { index, account in
                    savedAccountRow(account)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                    if index < savedAccounts.count - 1 {
                        Divider()
                            .padding(.leading, 48)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LiquidGlassTheme.colors.tertiaryBackground.opacity(0.75))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(LiquidGlassTheme.colors.border.opacity(0.28), lineWidth: 0.5)
                    )
            )
        }
    }

    private var loginForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker(String(localized: "Service Mode", comment: "Service mode section header"), selection: $selectedMode) {
                ForEach(ServiceMode.allCases, id: \.self) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch selectedMode {
            case .local:
                localModeForm
            case .remote:
                remoteModeForm
            }

            if let error = errorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(LiquidGlassTheme.colors.error)
                        .padding(.top, 1)

                    Text(error)
                        .font(LiquidGlassTheme.typography.callout)
                        .foregroundStyle(LiquidGlassTheme.colors.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(LiquidGlassTheme.colors.error.opacity(0.1))
                )
            }

            signInButton
        }
    }

    private var localModeForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "internaldrive")
                    .font(.body)
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Offline-First Database", comment: "Local mode database header"))
                        .font(LiquidGlassTheme.typography.callout.weight(.medium))
                    Text(String(localized: "Memos are stored locally in your selected folder with no network required.", comment: "Local mode description"))
                        .font(LiquidGlassTheme.typography.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LiquidGlassTheme.colors.tertiaryBackground.opacity(0.7))
            )

            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Vault Name", comment: "Label for local vault name field"))
                    .font(LiquidGlassTheme.typography.footnote.weight(.medium))
                    .foregroundStyle(.secondary)

                TextField(
                    String(localized: "Personal, Work, Journal…", comment: "Placeholder for local vault name field"),
                    text: $localVaultName
                )
                .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Vault Folder (Optional)", comment: "Data folder label in local vault setup"))
                    .font(LiquidGlassTheme.typography.footnote.weight(.medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Text(
                        localDataDirectoryPath.isEmpty
                            ? String(localized: "Default isolated app folder", comment: "Placeholder when local data folder uses default location")
                            : localDataDirectoryPath
                    )
                    .font(LiquidGlassTheme.typography.footnote)
                    .foregroundStyle(localDataDirectoryPath.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(LiquidGlassTheme.colors.tertiaryBackground.opacity(0.85))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(LiquidGlassTheme.colors.border.opacity(0.35), lineWidth: 0.5)
                            )
                    )

                    Button(String(localized: "Choose Folder…", comment: "Button to choose local data folder")) {
                        chooseLocalDataFolder()
                    }
                    .buttonStyle(.bordered)
                }

                if detectedEncryptedVault {
                    Label(
                        String(localized: "Encrypted vault detected. You will be asked for its password after opening.", comment: "Notice when selected folder contains an encrypted vault"),
                        systemImage: "lock.shield"
                    )
                    .font(LiquidGlassTheme.typography.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var remoteModeForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Server URL", comment: "Label for server URL field"))
                    .font(LiquidGlassTheme.typography.footnote.weight(.medium))
                    .foregroundStyle(.secondary)

                TextField(
                    String(localized: "https://your-memos-server.com", comment: "Placeholder for server URL field"),
                    text: $serverURL
                )
                .textFieldStyle(.roundedBorder)
                .font(LiquidGlassTheme.typography.body)
                .autocorrectionDisabled()

                if isInsecureNonLocalHTTP {
                    Label(
                        String(localized: "Using unencrypted HTTP on a non-local address exposes credentials in transit. HTTPS is strongly recommended.", comment: "Security warning for non-local HTTP URL"),
                        systemImage: "exclamationmark.shield.fill"
                    )
                    .font(LiquidGlassTheme.typography.caption)
                    .foregroundStyle(LiquidGlassTheme.colors.warning)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Authentication", comment: "Authentication section header"))
                    .font(LiquidGlassTheme.typography.footnote.weight(.medium))
                    .foregroundStyle(.secondary)

                Picker(String(localized: "Authentication Method", comment: "Auth method picker label"), selection: $remoteAuthTab) {
                    ForEach(RemoteAuthTab.allCases, id: \.self) { tab in
                        Text(tab.displayName).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            switch remoteAuthTab {
            case .token:
                tokenForm
            case .credentials:
                credentialsForm
            }
        }
    }

    private var credentialsForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Username", comment: "Label for username field"))
                    .font(LiquidGlassTheme.typography.footnote.weight(.medium))
                    .foregroundStyle(.secondary)

                TextField(String(localized: "Username", comment: "Placeholder for username field"), text: $username)
                    .textFieldStyle(.roundedBorder)
                    .font(LiquidGlassTheme.typography.body)
                    .autocorrectionDisabled()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Password", comment: "Label for password field"))
                    .font(LiquidGlassTheme.typography.footnote.weight(.medium))
                    .foregroundStyle(.secondary)

                SecureField(String(localized: "Password", comment: "Placeholder for password field"), text: $password)
                    .textFieldStyle(.roundedBorder)
                    .font(LiquidGlassTheme.typography.body)
                    .onSubmit {
                        Task { await signIn() }
                    }
            }
        }
    }

    private var tokenForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Access Token", comment: "Label for access token field"))
                .font(LiquidGlassTheme.typography.footnote.weight(.medium))
                .foregroundStyle(.secondary)

            ZStack(alignment: .trailing) {
                Group {
                    if showAccessToken {
                        TextField(String(localized: "Access Token", comment: "Placeholder for access token field"), text: $accessToken)
                    } else {
                        SecureField(String(localized: "Access Token", comment: "Placeholder for access token field"), text: $accessToken)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .font(LiquidGlassTheme.typography.body)
                .onSubmit {
                    Task { await signIn() }
                }

                Button {
                    showAccessToken.toggle()
                } label: {
                    Image(systemName: showAccessToken ? "eye.slash" : "eye")
                        .font(LiquidGlassTheme.typography.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .accessibilityLabel(
                    showAccessToken
                        ? String(localized: "Hide Access Token", comment: "Accessibility label to hide token")
                        : String(localized: "Show Access Token", comment: "Accessibility label to show token")
                )
            }

            Text(String(localized: "Use personal access token for API authentication", comment: "Help text for access token"))
                .font(LiquidGlassTheme.typography.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var signInButton: some View {
        Button {
            Task {
                await signIn()
            }
        } label: {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }

                Text(signInButtonTitle)
                    .font(LiquidGlassTheme.typography.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .disabled(!canSignIn)
        .padding(.top, 4)
    }
    #endif

    // MARK: - Shared Saved Account Row

    private func savedAccountRow(_ account: Account) -> some View {
        let isHealthy = appState.hasValidCredentials(for: account)
        return HStack(spacing: 10) {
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
                        .font(LiquidGlassTheme.typography.callout.weight(.medium))
                        .lineLimit(1)

                    if !isHealthy {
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

            if isHealthy {
                Button(String(localized: "Switch", comment: "Button to switch to a saved account")) {
                    appState.switchToAccount(account)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Button(String(localized: "Re-authenticate", comment: "Button to prefill broken account for sign-in")) {
                    prefillRemoteAccountForReauth(account)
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

    private var signInButtonTitle: String {
        if isLoading {
            return selectedMode == .local
                ? String(localized: "Starting local mode...", comment: "Button state during local mode start")
                : String(localized: "Signing in...", comment: "Button state during login")
        }
        return selectedMode == .local
            ? String(localized: "Start Local Mode", comment: "Button text to start local mode")
            : String(localized: "Sign In", comment: "Button text to start login")
    }

    private var canSignIn: Bool {
        guard !isLoading else { return false }

        switch selectedMode {
        case .local:
            #if os(macOS)
            return !localDataDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            #else
            return true
            #endif
        case .remote:
            let normalizedServerURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalizedServerURL.isEmpty else { return false }
            switch remoteAuthTab {
            case .credentials:
                return !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
            case .token:
                return !accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }
    }

    // MARK: - Sign In Actions

    private func signIn() async {
        let wasSheet = isPresentedAsAddAccountSheet
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            switch selectedMode {
            case .local:
                await signInLocal()
            case .remote:
                try await signInRemote()
            }
            if errorMessage == nil && appState.isLoggedIn && wasSheet {
                dismiss()
            }
        } catch {
            if error.isCancellationLike {
                return
            }
            errorMessage = error.localizedDescription
        }
    }

    private func signInLocal() async {
        let trimmedPath = localDataDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let dataPath: String? = trimmedPath.isEmpty ? nil : trimmedPath

        let trimmedName = localVaultName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName: String
        if !trimmedName.isEmpty {
            resolvedName = trimmedName
        } else if let dataPath {
            resolvedName = URL(fileURLWithPath: dataPath).lastPathComponent
        } else {
            let existingLocalCount = AccountManager.shared.accounts.filter { $0.mode == .local }.count
            resolvedName = existingLocalCount == 0
                ? String(localized: "Local Vault", comment: "Default first local vault name")
                : String(
                    format: String(localized: "Local Vault %lld", comment: "Default numbered local vault name"),
                    Int64(existingLocalCount + 1)
                )
        }

        let account = Account.localAccount(
            displayName: resolvedName,
            dataDirectoryPath: dataPath,
            bookmarkData: localFolderBookmark,
            isVaultEncrypted: detectedEncryptedVault
        )
        let savedAccount = AccountManager.shared.addAccount(account)
        let resolvedAccount = LocalDatabase.shared.activateStore(for: savedAccount) ?? savedAccount
        AccountManager.shared.setActiveAccount(resolvedAccount)

        appState.accountReauthNeeded = nil
        appState.currentUser = User.localUser(displayName: resolvedAccount.displayName, avatarUrl: resolvedAccount.avatarPath)
        appState.isLoggedIn = true
        appState.saveCredentials()
        appState.loadLocalCachedMemos()
    }

    private func signInRemote() async throws {
        let normalizedServerURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedServerURL.isEmpty else {
            errorMessage = String(localized: "Server URL is required")
            return
        }

        switch remoteAuthTab {
        case .credentials:
            let normalizedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalizedUsername.isEmpty else {
                errorMessage = String(localized: "Username is required", comment: "Error when username empty")
                return
            }
            guard !password.isEmpty else {
                errorMessage = String(localized: "Password is required", comment: "Error when password empty")
                return
            }

            MemosAPIClient.shared.configure(
                serverURL: normalizedServerURL,
                accessToken: "",
                apiVersion: .v1
            )
            let user = try await MemosAPIClient.shared.signIn(username: normalizedUsername, password: password)
            let token = MemosAPIClient.shared.accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else {
                throw MemosAPIError.serverError(
                    String(
                        localized: "Sign-in succeeded but no access token was returned. Please use Access Token mode.",
                        comment: "Error shown when credential sign-in response does not include a token"
                    )
                )
            }

            let account = Account.remoteAccount(
                displayName: user.displayNameResolved,
                serverURL: normalizedServerURL,
                apiVersion: .v1,
                username: normalizedUsername
            )
            let savedAccount = AccountManager.shared.addAccount(account, accessToken: token)
            let resolvedAccount = LocalDatabase.shared.activateStore(for: savedAccount) ?? savedAccount
            AccountManager.shared.setActiveAccount(resolvedAccount)

            appState.accountReauthNeeded = nil
            appState.serverURL = normalizedServerURL
            appState.accessToken = token
            appState.currentUser = user
            appState.isLoggedIn = true
            appState.saveCredentials()
            appState.loadLocalCachedMemos()

        case .token:
            let normalizedAccessToken = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalizedAccessToken.isEmpty else {
                errorMessage = String(localized: "Access token is required")
                return
            }

            MemosAPIClient.shared.configure(
                serverURL: normalizedServerURL,
                accessToken: normalizedAccessToken,
                apiVersion: .v1
            )
            let user = try await MemosAPIClient.shared.getCurrentUser()

            let account = Account.remoteAccount(
                displayName: user.displayNameResolved,
                serverURL: normalizedServerURL,
                apiVersion: .v1,
                username: user.username
            )
            let savedAccount = AccountManager.shared.addAccount(account, accessToken: normalizedAccessToken)
            let resolvedAccount = LocalDatabase.shared.activateStore(for: savedAccount) ?? savedAccount
            AccountManager.shared.setActiveAccount(resolvedAccount)

            appState.accountReauthNeeded = nil
            appState.serverURL = normalizedServerURL
            appState.accessToken = normalizedAccessToken
            appState.currentUser = user
            appState.isLoggedIn = true
            appState.saveCredentials()
            appState.loadLocalCachedMemos()
        }
    }

    #if os(macOS)
    private func chooseLocalDataFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Select", comment: "Confirm button for folder picker")
        panel.message = String(localized: "Choose a new or existing folder to store local account data.", comment: "Message for local data folder picker")

        if panel.runModal() == .OK, let url = panel.url {
            localDataDirectoryPath = url.path
            localFolderBookmark = VaultSessionManager.makeFolderBookmark(for: url)
            detectedEncryptedVault = (try? ShardedVaultStore.readMeta(in: url)?.isEncrypted) ?? false
            if localVaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                localVaultName = url.lastPathComponent
            }
        }
    }
    #endif
}
