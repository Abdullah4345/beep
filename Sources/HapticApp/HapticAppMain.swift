import AppKit
import Combine
import HapticCore
import ServiceManagement
import SwiftUI

@main
struct VixiAppEntry {
    static func main() {
        let app = NSApplication.shared
        let delegate = VixiAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class VixiAppDelegate: NSObject, NSApplicationDelegate {
    let settings = SettingsManager()
    let settingsViewState = SettingsViewState()
    let rawTrackpadController = MultitouchTrackpadController()
    lazy var safetyEngine = HardwareSafetyEngine(underlyingActuator: rawTrackpadController)
    lazy var safetyObserver = SafetyStateObserver(engine: safetyEngine)
    lazy var playbackManager = PlaybackManager(settings: settings, actuator: safetyEngine)
    lazy var toneManager = TonePlaybackManager(engine: playbackManager.engine, settings: settings)
    lazy var musicManager = MusicPlaybackManager(engine: playbackManager.engine, settings: settings)

    private var menuBarController: MenuBarController?
    private var floatingWindowController: FloatingWindowController?
    private var settingsWindowController: NSWindowController?
    private var onboardingWindowController: NSWindowController?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        installStandardMenus()
        applyAppearance(settings.appearance)
        wireMutualExclusion()

        var menuBarRef: MenuBarController?

        let floating = FloatingWindowController(
            playbackManager: playbackManager,
            toneManager: toneManager,
            musicManager: musicManager,
            settings: settings,
            statusItemFrameProvider: { menuBarRef?.statusItemScreenFrame },
            onOpenSettings: { [weak self] in self?.openSettingsWindow() },
            onShowOnboarding: { [weak self] in self?.showOnboardingWindow() }
        )
        self.floatingWindowController = floating

        let menuBar = MenuBarController(
            playbackManager: playbackManager,
            toneManager: toneManager,
            musicManager: musicManager,
            settings: settings,
            onToggleIsland: { [weak floating] in floating?.toggle() },
            onExpandIsland: { [weak floating] in floating?.showExpanded() },
            onOpenSettings: { [weak self] in self?.openSettingsWindow() },
            onTestTrackpad: { [weak self] in self?.playbackManager.playDiagnosticChime() },
            onStopAll: { [weak self] in self?.stopAllPlayback() },
            onQuit: { NSApplication.shared.terminate(nil) }
        )
        menuBarRef = menuBar
        self.menuBarController = menuBar

        settings.$appearance
            .sink { [weak self] appearance in
                self?.applyAppearance(appearance)
            }
            .store(in: &cancellables)

        settings.$launchAtLogin
            .dropFirst()
            .sink { enabled in
                Self.updateLaunchAtLogin(enabled: enabled)
            }
            .store(in: &cancellables)

        if !settings.hasCompletedOnboarding {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.showOnboardingWindow()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopAllPlayback()
        playbackManager.shutdown()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        floatingWindowController?.showDefault()
        return true
    }

    /// Guarantees Speech, Tones, and Music never attempt to drive the Force Touch actuator simultaneously,
    /// and connects the Hardware Safety Engine's global Emergency Stop to all three managers.
    private func wireMutualExclusion() {
        _ = safetyObserver // ensure observer attaches to safetyEngine.onStateChanged
        safetyEngine.onForceStopAllPlayback = { [weak self] in
            Task { @MainActor [weak self] in
                self?.playbackManager.stop()
                self?.toneManager.stop()
                self?.musicManager.stop()
            }
        }
        playbackManager.onWillStartPlayback = { [weak self] in
            self?.toneManager.stop()
            self?.musicManager.stop()
        }
        toneManager.onWillStartPlayback = { [weak self] in
            self?.playbackManager.stop()
            self?.musicManager.stop()
        }
        musicManager.onWillStartPlayback = { [weak self] in
            self?.playbackManager.stop()
            self?.toneManager.stop()
        }
    }

    private func stopAllPlayback() {
        safetyEngine.triggerEmergencyStop()
    }

    private func installStandardMenus() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(handleOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit VIXI", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func handleOpenSettings() {
        openSettingsWindow()
    }

    private func applyAppearance(_ appearance: AppAppearance) {
        switch appearance {
        case .system:
            NSApp.appearance = nil
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        }
    }

    func openSettingsWindow() {
        if let existing = settingsWindowController {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = SettingsView(
            settings: settings,
            playbackManager: playbackManager,
            safetyObserver: safetyObserver,
            viewState: settingsViewState,
            onReplayOnboarding: { [weak self] in self?.showOnboardingWindow() }
        )
        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.title = "VIXI Settings"
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.setContentSize(NSSize(width: 680, height: 500))
        window.minSize = NSSize(width: 620, height: 460)
        window.center()
        window.isReleasedWhenClosed = false
        window.level = .floating

        let controller = NSWindowController(window: window)
        self.settingsWindowController = controller
        controller.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showOnboardingWindow() {
        if let existing = onboardingWindowController {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = OnboardingView(
            playbackManager: playbackManager,
            settings: settings,
            onContinue: { [weak self] in
                self?.settings.hasCompletedOnboarding = true
                self?.onboardingWindowController?.close()
                self?.floatingWindowController?.showDefault()
            }
        )
        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Welcome to VIXI"
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.setContentSize(NSSize(width: 460, height: 460))
        window.center()
        window.isReleasedWhenClosed = false
        window.level = .floating

        let controller = NSWindowController(window: window)
        self.onboardingWindowController = controller
        controller.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private static func updateLaunchAtLogin(enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // SMAppService requires running from a signed .app bundle in Applications.
            }
        }
    }
}
