import AppKit
import Combine
import HapticCore
import SwiftUI

enum IslandMode: Equatable {
    case hidden
    case compact
    case expanded
}

enum VixiWorkspaceMode: String, CaseIterable, Identifiable {
    case speech
    case tones
    case music

    var id: String { rawValue }

    var title: String {
        switch self {
        case .speech: return "Speech"
        case .tones: return "Tones"
        case .music: return "Music"
        }
    }

    var symbol: String {
        switch self {
        case .speech: return "waveform"
        case .tones: return "tuningfork"
        case .music: return "music.note"
        }
    }
}

@MainActor
final class IslandViewModel: ObservableObject {
    @Published var mode: IslandMode = .compact
    @Published var workspace: VixiWorkspaceMode = .speech
    @Published var inputText: String = ""
    @Published var focusToken: UUID = UUID()
}

final class DynamicIslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Manages VIXI's notch-anchored floating `NSPanel` with zero-flicker, zero-jump transitions.
@MainActor
final class FloatingWindowController: NSObject {
    static let compactCanvasSize = NSSize(width: 472, height: 84)
    static let expandedCanvasSize = NSSize(width: 552, height: 590)

    private let panel: DynamicIslandPanel
    private let viewModel = IslandViewModel()
    private let playbackManager: PlaybackManager
    private let toneManager: TonePlaybackManager
    private let musicManager: MusicPlaybackManager
    private let settings: SettingsManager
    private let statusItemFrameProvider: () -> NSRect?
    private let onOpenSettings: () -> Void
    private let onShowOnboarding: () -> Void

    private var outsideClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var pendingCollapseResize: DispatchWorkItem?
    private var anchoredScreen: NSScreen?

    init(
        playbackManager: PlaybackManager,
        toneManager: TonePlaybackManager,
        musicManager: MusicPlaybackManager,
        settings: SettingsManager,
        statusItemFrameProvider: @escaping () -> NSRect?,
        onOpenSettings: @escaping () -> Void,
        onShowOnboarding: @escaping () -> Void
    ) {
        self.playbackManager = playbackManager
        self.toneManager = toneManager
        self.musicManager = musicManager
        self.settings = settings
        self.statusItemFrameProvider = statusItemFrameProvider
        self.onOpenSettings = onOpenSettings
        self.onShowOnboarding = onShowOnboarding

        let screen = Self.preferredScreen()
        self.anchoredScreen = screen
        let initialFrame = Self.targetFrame(for: Self.compactCanvasSize, on: screen)
        self.panel = DynamicIslandPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init()

        configurePanel()
    }

    private func configurePanel() {
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false

        let rootView = DynamicIslandView(
            viewModel: viewModel,
            playbackManager: playbackManager,
            toneManager: toneManager,
            musicManager: musicManager,
            settings: settings,
            onToggleExpand: { [weak self] in self?.toggleExpand() },
            onClose: { [weak self] in self?.hide() },
            onOpenSettings: onOpenSettings,
            onShowOnboarding: onShowOnboarding
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView = hostingView
    }

    var isVisible: Bool {
        panel.isVisible && viewModel.mode != .hidden
    }

    private var isAnyPlaybackActive: Bool {
        playbackManager.state.isActive || toneManager.isPlaying || musicManager.isPlaying
    }

    private var shouldReduceMotion: Bool {
        settings.reduceMotionOverride || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func toggle() {
        if isVisible {
            hide()
        } else {
            showDefault()
        }
    }

    func showDefault() {
        switch settings.defaultInterfaceState {
        case .compact:
            showCompact()
        case .expanded:
            showExpanded()
        }
    }

    func showCompact() {
        pendingCollapseResize?.cancel()
        pendingCollapseResize = nil
        playbackManager.refreshDiagnostics()

        let screen = Self.preferredScreen()
        anchoredScreen = screen
        viewModel.mode = .compact
        presentPanel(canvasSize: Self.compactCanvasSize, on: screen)
    }

    func showExpanded() {
        pendingCollapseResize?.cancel()
        pendingCollapseResize = nil
        playbackManager.refreshDiagnostics()

        let screen = Self.preferredScreen()
        anchoredScreen = screen
        if isVisible {
            panel.setFrame(Self.targetFrame(for: Self.expandedCanvasSize, on: screen), display: true)
            viewModel.mode = .expanded
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            viewModel.focusToken = UUID()
        } else {
            viewModel.mode = .expanded
            presentPanel(canvasSize: Self.expandedCanvasSize, on: screen)
        }
    }

    func toggleExpand() {
        pendingCollapseResize?.cancel()
        pendingCollapseResize = nil

        let screen = anchoredScreen ?? panel.screen ?? Self.preferredScreen()
        anchoredScreen = screen

        if viewModel.mode == .compact {
            panel.setFrame(Self.targetFrame(for: Self.expandedCanvasSize, on: screen), display: true)
            viewModel.mode = .expanded
            viewModel.focusToken = UUID()
        } else if viewModel.mode == .expanded {
            viewModel.mode = .compact
            viewModel.focusToken = UUID()

            let shrinkDelay: TimeInterval = shouldReduceMotion ? 0.20 : 0.42
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.viewModel.mode == .compact, self.panel.isVisible else { return }
                self.panel.setFrame(Self.targetFrame(for: Self.compactCanvasSize, on: screen), display: true)
            }
            pendingCollapseResize = work
            DispatchQueue.main.asyncAfter(deadline: .now() + shrinkDelay, execute: work)
        }
    }

    func hide() {
        pendingCollapseResize?.cancel()
        pendingCollapseResize = nil
        removeEventMonitors()
        viewModel.mode = .hidden

        let duration: TimeInterval = shouldReduceMotion ? 0.08 : 0.16
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.viewModel.mode == .hidden else { return }
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1
            }
        }
    }

    private func presentPanel(canvasSize: NSSize, on screen: NSScreen?) {
        let frame = Self.targetFrame(for: canvasSize, on: screen)
        let reduceMotion = shouldReduceMotion

        if !panel.isVisible {
            var startFrame = frame
            if !reduceMotion { startFrame.origin.y += 8 }
            panel.setFrame(startFrame, display: false)
            panel.alphaValue = 0
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = reduceMotion ? 0.10 : 0.22
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().setFrame(frame, display: true)
                panel.animator().alphaValue = 1
            }
        } else {
            panel.setFrame(frame, display: true)
            panel.alphaValue = 1
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }

        viewModel.focusToken = UUID()
        installEventMonitors()
    }

    static func preferredScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        if let underMouse = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return underMouse
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    static func targetFrame(for size: NSSize, on screen: NSScreen?) -> NSRect {
        guard let screen else {
            return NSRect(origin: .zero, size: size)
        }

        let visible = screen.visibleFrame
        let full = screen.frame
        let hasNotch: Bool
        if #available(macOS 12.0, *) {
            hasNotch = screen.safeAreaInsets.top > 0
        } else {
            hasNotch = false
        }

        let clampedWidth = min(size.width, max(320, visible.width - 16))
        let clampedHeight = min(size.height, max(72, visible.height - 16))

        let idealX = full.midX - clampedWidth / 2.0
        let minX = visible.minX + 8
        let maxX = visible.maxX - clampedWidth - 8
        let x = min(maxX, max(minX, idealX))

        let topGap: CGFloat = hasNotch ? 4.0 : 6.0
        let idealY = visible.maxY - topGap - clampedHeight
        let y = max(visible.minY + 8, idealY)

        return NSRect(
            x: x.rounded(),
            y: y.rounded(),
            width: clampedWidth.rounded(),
            height: clampedHeight.rounded()
        )
    }

    private func installEventMonitors() {
        removeEventMonitors()

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isVisible else { return }
                let clickLocation = NSEvent.mouseLocation
                if let statusFrame = self.statusItemFrameProvider(),
                   statusFrame.insetBy(dx: -6, dy: -6).contains(clickLocation) {
                    return
                }
                if !self.isAnyPlaybackActive {
                    self.hide()
                }
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            if event.keyCode == 53 { // Escape
                if self.isAnyPlaybackActive {
                    self.playbackManager.stop()
                    self.toneManager.stop()
                    self.musicManager.stop()
                } else {
                    self.hide()
                }
                return nil
            }
            return event
        }
    }

    private func removeEventMonitors() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}
