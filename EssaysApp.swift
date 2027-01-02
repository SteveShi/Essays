import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@main
struct EssaysApp: App {
#if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
#else
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
#endif
    @State private var appState = AppState()
    @State private var databaseReloadToken = UUID()
    #if os(macOS)
    @State private var updaterViewModel = UpdaterViewModel.shared
    #endif
    @AppStorage("theme") private var theme = "system"
    
    private var preferredColorScheme: ColorScheme? {
        switch theme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
    
    private var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    var body: some Scene {
        WindowGroup {
            if isRunningUnitTests {
                EmptyView()
            } else {
                ContentView()
                    .id(databaseReloadToken)
                    .environment(appState)
                    .modelContainer(LocalDatabase.shared.container)
                    .preferredColorScheme(preferredColorScheme)
                    #if os(macOS)
                    .frame(minWidth: 900, minHeight: 600)
                    .background(MainWindowAutosaveConfigurator())
                    #endif
                    .task {
                        LocalDatabase.shared.onLocalVaultMutationsRecorded = { account, count in
                            LocalBackupReminderService.shared.recordMutation(for: account, count: count)
                        }
                        LocalBackupReminderService.shared.installNotificationDelegate()
                        if let active = AccountManager.shared.activeAccount, active.mode == .local {
                            LocalBackupService.shared.runAutoBackupIfDue(for: active)
                        }
                        #if os(macOS)
                        HotkeyManager.shared.start()
                        #endif
                        #if canImport(FoundationModels)
                        if #available(macOS 26.0, iOS 26.0, *) {
                            await MemosAIAssistant.shared.initialize()
                        }
                        #endif
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .databaseContainerDidChange)) { _ in
                        databaseReloadToken = UUID()
                    }
            }
        }
#if os(macOS)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(String(localized: "New Memo", comment: "Menu command for new memo")) {
                    NotificationCenter.default.post(name: .createNewMemo, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)
            }
            
            CommandGroup(after: .newItem) {
                Button(String(localized: "Search", comment: "Menu command for search")) {
                    NotificationCenter.default.post(name: .focusSearch, object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)

                if appState.isLocalMode {
                    Divider()

                    Button(String(localized: "Sync Local Vault Folder", comment: "Menu command to reconcile local sync folder")) {
                        _ = LocalDatabase.shared.reconcileActiveLocalVaultWithDisk()
                        appState.loadLocalCachedMemos()
                    }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(VaultSessionManager.shared.requiresUnlockToAccess)

                    if VaultSessionManager.shared.isActiveVaultEncrypted {
                        Button(String(localized: "Lock Local Vault", comment: "Menu command to lock encrypted local vault")) {
                            VaultSessionManager.shared.lockCurrentVault()
                        }
                        .keyboardShortcut("l", modifiers: [.command, .shift])
                        .disabled(VaultSessionManager.shared.isLocked)
                    }
                }
            }
            
            CommandGroup(after: .appInfo) {
                Button(String(localized: "Check for Updates...", comment: "Menu command to check for updates")) {
                    updaterViewModel.checkForUpdates()
                }
            }

            CommandGroup(replacing: .help) {
                Button(String(localized: "What's New in Essays", comment: "Help menu command for What's New")) {
                    NotificationCenter.default.post(name: .showWhatsNew, object: nil)
                }
            }
        }
#endif
        
        #if os(macOS)
        Settings {
            SettingsView()
                .id(databaseReloadToken)
                .environment(appState)
                .modelContainer(LocalDatabase.shared.container)
                .preferredColorScheme(preferredColorScheme)
        }
        #endif
    }
}


#if os(macOS)
class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            return
        }
        setupMenuBar()
        UpdaterViewModel.shared.checkForUpdatesInBackground()
    }

    func applicationWillTerminate(_ notification: Notification) {
        HotkeyManager.shared.stop()
        Task { @MainActor in
            if let active = AccountManager.shared.activeAccount, active.mode == .local {
                LocalBackupService.shared.runAutoBackupIfDue(for: active)
            }
            VaultSessionManager.shared.purgeDecryptedCaches()
        }
    }

    @MainActor
    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "pencil.line", accessibilityDescription: String(localized: "Essays Quick Input", comment: "Accessibility description for menu bar icon"))
            button.action = #selector(statusBarButtonClicked(sender:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.target = self
        }
    }

    @MainActor
    @objc func statusBarButtonClicked(sender: NSStatusBarButton) {
        let event = NSApp.currentEvent!
        if event.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(NSMenuItem(title: String(localized: "Quit Essays"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            QuickInputPanelManager.shared.togglePanel()
        }
    }
}

private struct MainWindowAutosaveConfigurator: NSViewRepresentable {
    private static let autosaveName = NSWindow.FrameAutosaveName("EssaysMainWindowFrame")
    private static let autosaveDefaultsKey = "NSWindow Frame EssaysMainWindowFrame"
    private static let defaultSize = NSSize(width: 1200, height: 780)
    @MainActor private static var configuredWindows = Set<ObjectIdentifier>()

    func makeNSView(context: Context) -> NSView {
        let view = WindowAttachObserverView(frame: .zero)
        view.onAttachWindow = { window in
            configureWindow(window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let window = nsView.window else { return }
        configureWindow(window)
    }

    @MainActor
    private func configureWindow(_ window: NSWindow) {
        let windowID = ObjectIdentifier(window)
        if !Self.configuredWindows.contains(windowID) {
            let hasSavedFrame = UserDefaults.standard.object(forKey: Self.autosaveDefaultsKey) != nil
            window.setFrameAutosaveName(Self.autosaveName)
            if hasSavedFrame {
                _ = window.setFrameUsingName(Self.autosaveName)
            } else {
                window.setContentSize(Self.defaultSize)
                window.center()
            }
            Self.configuredWindows.insert(windowID)
            return
        }

        if window.frameAutosaveName != Self.autosaveName {
            window.setFrameAutosaveName(Self.autosaveName)
        }
    }

    private final class WindowAttachObserverView: NSView {
        var onAttachWindow: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            onAttachWindow?(window)
        }
    }
}
#else
class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let shortcutItem = options.shortcutItem {
            QuickActionService.shared.handleShortcutItem(shortcutItem)
        }

        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        QuickActionService.shared.handleShortcutItem(shortcutItem)
        completionHandler(true)
    }
}
#endif

extension Notification.Name {
    static let createNewMemo = Notification.Name("createNewMemo")
    static let focusSearch = Notification.Name("focusSearch")
    static let focusQuickCapture = Notification.Name("focusQuickCapture")
    static let toggleSidebar = Notification.Name("toggleSidebar")
    static let toggleInspector = Notification.Name("toggleInspector")
    static let toggleQuickInput = Notification.Name("toggleQuickInput")
    static let showWhatsNew = Notification.Name("showWhatsNew")
}
