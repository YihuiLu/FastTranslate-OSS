import AppKit
import OSLog

final class SelectionMonitor {
    static let shared = SelectionMonitor()

    private var mouseMonitor: Any?
    private var mouseDownLocation: NSPoint?
    private var didDrag = false
    private var pendingCapture: DispatchWorkItem?
    private let logger = Logger(subsystem: "com.local.fasttranslate", category: "Selection")

    private init() {}

    func start() {
        guard mouseMonitor == nil else { return }
        let mouseEvents: NSEvent.EventTypeMask = [
            .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .otherMouseDown
        ]
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { [weak self] event in
            self?.handleMouseEvent(event)
        }
        logger.debug("Selection monitor registered: \(self.mouseMonitor != nil)")
    }

    private func handleMouseEvent(_ event: NSEvent) {
        let location = event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        switch event.type {
        case .leftMouseDragged:
            if Self.isContentArea(location) { didDrag = true }
            return
        case .leftMouseUp:
            break
        default:
            cancelPendingCapture()
            mouseDownLocation = event.type == .leftMouseDown ? location : nil
            didDrag = false
            return
        }
        let start = mouseDownLocation
        let wasDragged = didDrag
        mouseDownLocation = nil
        didDrag = false
        guard Self.isContentArea(location), !FloatingPanelController.shared.isMouseInside() else { return }

        let panel = FloatingPanelController.shared
        if panel.isVisible { panel.hide() }
        let moved = start.map { hypot(location.x - $0.x, location.y - $0.y) >= 4 } ?? false
        guard start.map(Self.isContentArea) ?? true,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              wasDragged || moved || event.clickCount > 1 || event.modifierFlags.contains(.shift),
              let app = NSWorkspace.shared.frontmostApplication else { return }
        let point = event.cgEvent?.location
            ?? CGPoint(x: location.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - location.y)
        let canOfferCopy = (wasDragged || moved) && !event.modifierFlags.contains(.shift)
        logger.debug("Selection gesture: \(app.bundleIdentifier ?? "unknown", privacy: .public)")
        scheduleCapture(at: point, in: app, canOfferCopy: canOfferCopy)
    }

    private static func isContentArea(_ point: NSPoint) -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.contains(point) }
    }

    private func scheduleCapture(at point: CGPoint, in app: NSRunningApplication, canOfferCopy: Bool) {
        cancelPendingCapture()
        let item = DispatchWorkItem { [weak self] in
            self?.captureSelection(at: point, in: app, canOfferCopy: canOfferCopy)
        }
        pendingCapture = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    func cancelPendingCapture() {
        pendingCapture?.cancel()
        pendingCapture = nil
    }

    private func captureSelection(at point: CGPoint, in app: NSRunningApplication, canOfferCopy: Bool) {
        guard AXIsProcessTrusted(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
              Self.isContentArea(NSEvent.mouseLocation),
              !FloatingPanelController.shared.isMouseInside() else { return }
        let bundleIdentifier = app.bundleIdentifier ?? ""
        let policy = Config.applicationPolicy(for: bundleIdentifier)
        guard policy != .disabled,
              let mode = policy.triggerMode ?? (Config.enabled ? Config.triggerMode : nil) else { return }
        switch TextCapture.readSelection(in: app.processIdentifier, at: point) {
        case .text(let selection):
            guard selection.text.count <= 4000 else { return }
            logger.debug("Accessible selection: \(bundleIdentifier, privacy: .public)")
            FloatingPanelController.shared.handleSelection(selection, triggerMode: mode)
        case .unavailable:
            if canOfferCopy, Config.copyCaptureApplicationIDs.contains(bundleIdentifier) {
                logger.debug("Copy-on-click toolbar offered: \(bundleIdentifier, privacy: .public)")
                FloatingPanelController.shared.offerCopySelection(in: app.processIdentifier, at: point)
            }
        case .excluded:
            logger.debug("Selection excluded: \(bundleIdentifier, privacy: .public)")
        }
    }
}
