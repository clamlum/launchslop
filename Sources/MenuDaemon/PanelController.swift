import AppKit
import MenuProtocol
import SwiftUI

final class MenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private let state = MenuState()
    private let panel: MenuPanel
    private let hostingView: NSHostingView<MenuView>

    private var activeCompletion: ((MenuResponse) -> Void)?
    private var localKeyMonitor: Any?
    private var globalMouseMonitor: Any?
    private var previousApp: NSRunningApplication?

    override init() {
        let initialRect = NSRect(x: 0, y: 0, width: 520, height: 340)
        self.panel = MenuPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.hostingView = NSHostingView(rootView: MenuView(state: state))

        super.init()

        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.contentView = hostingView
        panel.delegate = self

        state.onSelectItem = { [weak self] item in
            self?.finish(with: .selected(item))
        }

        // Pre-warm layout and rendering pipeline without displaying the window.
        hostingView.layoutSubtreeIfNeeded()
    }

    func present(request: MenuRequest, completion: @escaping (MenuResponse) -> Void) {
        if activeCompletion != nil {
            finish(with: .cancelled)
        }

        activeCompletion = completion
        state.configure(with: request)

        let frontApp = NSWorkspace.shared.frontmostApplication
        if frontApp?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = frontApp
        }

        let targetFrame = computePanelFrame(for: request)
        panel.setFrame(targetFrame, display: true)

        installMonitors()

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        state.focusTrigger = UUID()
    }

    func windowDidResignKey(_ notification: Notification) {
        if activeCompletion != nil {
            finish(with: .cancelled)
        }
    }

    private func computePanelFrame(for request: MenuRequest) -> NSRect {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first

        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        // Interpret values <= 160 as character columns (fuzzel convention); larger values as points.
        let requestedWidth: CGFloat = request.width <= 160
            ? CGFloat(max(20, request.width)) * 9.5 + 32.0
            : CGFloat(request.width)
        let panelWidth = min(max(260, requestedWidth), visibleFrame.width - 40)

        let rowSlots = max(1, min(request.lines, max(1, request.items.count)))
        let listHeight = CGFloat(rowSlots) * (MenuView.rowHeight + 2) + MenuView.verticalPadding
        let rawHeight = MenuView.inputBarHeight + 1 + listHeight
        let panelHeight = min(rawHeight, visibleFrame.height - 80)

        let originX = visibleFrame.midX - panelWidth / 2.0
        let originY = visibleFrame.midY - panelHeight / 2.0

        return NSRect(
            x: round(originX),
            y: round(originY),
            width: round(panelWidth),
            height: round(panelHeight)
        )
    }

    private func installMonitors() {
        removeMonitors()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.activeCompletion != nil else { return event }
            return self.handleKeyDown(event)
        }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeCompletion != nil else { return }
                let mouseLoc = NSEvent.mouseLocation
                if !self.panel.frame.contains(mouseLoc) {
                    self.finish(with: .cancelled)
                }
            }
        }
    }

    private func removeMonitors() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let keyCode = event.keyCode
        let chars = event.charactersIgnoringModifiers?.lowercased()

        // Esc
        if keyCode == 53 {
            finish(with: .cancelled)
            return nil
        }

        // Ctrl+C / Ctrl+G -> cancel
        if flags.contains(.control), let chars {
            switch chars {
            case "c", "g":
                finish(with: .cancelled)
                return nil
            case "p":
                state.moveSelection(by: -1)
                return nil
            case "n":
                state.moveSelection(by: 1)
                return nil
            default:
                break
            }
        }

        // Enter / Return (main or numpad)
        if keyCode == 36 || keyCode == 76 {
            acceptCurrentSelection()
            return nil
        }

        // Tab / Shift+Tab
        if keyCode == 48 {
            if flags.contains(.shift) {
                state.moveSelection(by: -1)
            } else if state.tabAccept {
                acceptCurrentSelection()
            } else {
                state.moveSelection(by: 1)
            }
            return nil
        }

        // Up arrow
        if keyCode == 126 {
            state.moveSelection(by: -1)
            return nil
        }

        // Down arrow
        if keyCode == 125 {
            state.moveSelection(by: 1)
            return nil
        }

        return event
    }

    private func acceptCurrentSelection() {
        if let value = state.currentSelection {
            finish(with: .selected(value))
        } else {
            finish(with: .cancelled)
        }
    }

    private func finish(with response: MenuResponse) {
        guard let completion = activeCompletion else { return }
        activeCompletion = nil

        removeMonitors()
        panel.orderOut(nil)

        if let prev = previousApp, !prev.isTerminated {
            prev.activate(options: [])
        }
        previousApp = nil

        completion(response)
    }
}
