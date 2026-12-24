import AppKit
import Combine
import HapticCore

/// Manages VIXI's custom Fox logo in the macOS menu bar (State A — Idle).
@MainActor
final class MenuBarController: NSObject {
    private var statusItem: NSStatusItem?
    private let playbackManager: PlaybackManager
    private let toneManager: TonePlaybackManager
    private let musicManager: MusicPlaybackManager
    private let settings: SettingsManager

    private let onToggleIsland: () -> Void
    private let onExpandIsland: () -> Void
    private let onOpenSettings: () -> Void
    private let onTestTrackpad: () -> Void
    private let onStopAll: () -> Void
    private let onQuit: () -> Void

    private var cancellables: Set<AnyCancellable> = []

    var statusItemScreenFrame: NSRect? {
        guard let button = statusItem?.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    init(
        playbackManager: PlaybackManager,
        toneManager: TonePlaybackManager,
        musicManager: MusicPlaybackManager,
        settings: SettingsManager,
        onToggleIsland: @escaping () -> Void,
        onExpandIsland: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onTestTrackpad: @escaping () -> Void,
        onStopAll: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.playbackManager = playbackManager
        self.toneManager = toneManager
        self.musicManager = musicManager
        self.settings = settings
        self.onToggleIsland = onToggleIsland
        self.onExpandIsland = onExpandIsland
        self.onOpenSettings = onOpenSettings
        self.onTestTrackpad = onTestTrackpad
        self.onStopAll = onStopAll
        self.onQuit = onQuit
        super.init()

        configureStatusItem()
        observeState()
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.isVisible = settings.showMenuBarIcon
        if let button = item.button {
            applyIcon(isPlaying: false, to: button)
            button.toolTip = "VIXI — Trackpad Speech, Tones & Music"
            button.target = self
            button.action = #selector(handleStatusButtonClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = item
    }

    private func observeState() {
        Publishers.CombineLatest3(
            playbackManager.$state,
            toneManager.$isPlaying,
            musicManager.$isPlaying
        )
        .sink { [weak self] speechState, tonePlaying, musicPlaying in
            guard let self, let button = self.statusItem?.button else { return }
            let playing = speechState == .playing || tonePlaying || musicPlaying
            self.applyIcon(isPlaying: playing, to: button)
        }
        .store(in: &cancellables)

        settings.$showMenuBarIcon
            .sink { [weak self] visible in
                self?.statusItem?.isVisible = visible
            }
            .store(in: &cancellables)
    }

    private func applyIcon(isPlaying: Bool, to button: NSStatusBarButton) {
        button.image = nil
        button.title = isPlaying ? "🦊 ·" : "🦊"
        button.font = NSFont.systemFont(ofSize: 14, weight: .medium)
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            onToggleIsland()
            return
        }

        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu(from: sender)
        } else {
            onToggleIsland()
        }
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()

        let header = NSMenuItem(title: "VIXI", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let openItem = NSMenuItem(title: "Toggle VIXI", action: #selector(menuToggle), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let expandItem = NSMenuItem(title: "Open Expanded Workspace", action: #selector(menuExpand), keyEquivalent: "")
        expandItem.target = self
        menu.addItem(expandItem)

        if playbackManager.state.isActive || toneManager.isPlaying || musicManager.isPlaying {
            let stopItem = NSMenuItem(title: "Stop Playback", action: #selector(menuStop), keyEquivalent: "")
            stopItem.target = self
            menu.addItem(stopItem)
        }

        menu.addItem(.separator())

        let testItem = NSMenuItem(title: "Test Trackpad Motor", action: #selector(menuTest), keyEquivalent: "")
        testItem.target = self
        menu.addItem(testItem)

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(menuSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit VIXI", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
        button.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func menuToggle() { onToggleIsland() }
    @objc private func menuExpand() { onExpandIsland() }
    @objc private func menuStop() { onStopAll() }
    @objc private func menuTest() { onTestTrackpad() }
    @objc private func menuSettings() { onOpenSettings() }
    @objc private func menuQuit() { onQuit() }
}
