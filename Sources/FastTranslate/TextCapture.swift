import AppKit

struct CapturedSelection: Equatable {
    let text: String
    let canReplace: Bool
    let processID: pid_t
}

enum SelectionRead {
    case text(CapturedSelection)
    case unavailable
    case excluded
}

enum TextCapture {
    private static var copying = false

    static func readSelection(in processID: pid_t, at point: CGPoint? = nil) -> SelectionRead {
        if let point, !isInSourceWindow(at: point, processID: processID) { return .excluded }
        let system = AXUIElementCreateSystemWide()
        let focused = element(kAXFocusedUIElementAttribute, of: system)
        let hit = point.flatMap { hitElement(at: $0, in: system) }

        if [focused, hit].compactMap({ $0 }).contains(where: isExcluded) {
            return .excluded
        }

        let focusedApplicationMatches = self.processID(of: element(kAXFocusedApplicationAttribute, of: system)) == processID
        let canUseFocus = point == nil || sharesWindow(focused, hit)
            || (point.flatMap { point in focused.map { bounds(of: $0)?.contains(point) == true } } ?? false)
        let paths = [(element: hit, usesFocus: false), (element: canUseFocus ? focused : nil, usesFocus: true)]
        for (start, usesFocus) in paths {
            let ownsFocus = usesFocus && focusedApplicationMatches
            var candidate = start
            for _ in 0..<5 {
                guard let current = candidate, let owner = self.processID(of: current),
                      owner == processID || ownsFocus else { break }
                let role = value(kAXRoleAttribute, of: current) as? String
                if role == kAXApplicationRole || role == kAXWindowRole { break }
                if isExcluded(current) { return .excluded }
                if let text = selectedString(in: current) {
                    return .text(CapturedSelection(text: text,
                                                   canReplace: focused.map { CFEqual($0, current) } == true && canSetSelection(in: current),
                                                   processID: owner))
                }
                candidate = element(kAXParentAttribute, of: current)
            }
        }
        return .unavailable
    }

    static func selectedTextForAction(in expectedPID: pid_t? = nil, at point: CGPoint? = nil,
                                      preserveClipboard: Bool = true, useCopy: Bool = false) -> CapturedSelection? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              expectedPID == nil || app.processIdentifier == expectedPID else { return nil }
        switch readSelection(in: app.processIdentifier, at: point) {
        case .text(let selection):
            if !useCopy { return selection }
        case .excluded:
            return nil
        case .unavailable:
            break
        }
        guard let id = app.bundleIdentifier, Config.copyCaptureApplicationIDs.contains(id),
              let text = clipboardFallback(in: app.processIdentifier, preserveClipboard: preserveClipboard) else {
            return nil
        }
        return CapturedSelection(text: text, canReplace: false, processID: app.processIdentifier)
    }

    static func replaceSelection(original: String, in processID: pid_t, with replacement: String) -> Bool {
        let system = AXUIElementCreateSystemWide()
        guard let focused = element(kAXFocusedUIElementAttribute, of: system),
              self.processID(of: focused) == processID, !isExcluded(focused), canSetSelection(in: focused),
              selectedString(in: focused) == original.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return AXUIElementSetAttributeValue(focused, kAXSelectedTextAttribute as CFString, replacement as CFString) == .success
    }

    private static func selectedString(in target: AXUIElement) -> String? {
        if let text = value(kAXSelectedTextAttribute, of: target) as? String,
           let trimmed = nonblank(text) {
            return trimmed
        }
        guard let raw = value(kAXSelectedTextRangeAttribute, of: target),
              CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        let range = raw as! AXValue
        var bounds = CFRange()
        guard AXValueGetValue(range, .cfRange, &bounds), bounds.location >= 0, bounds.length > 0 else { return nil }
        var selected: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            target, kAXStringForRangeParameterizedAttribute as CFString, range, &selected
        ) == .success, let text = selected as? String else { return nil }
        return nonblank(text)
    }

    private static func nonblank(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func isExcluded(_ target: AXUIElement) -> Bool {
        if value(kAXSubroleAttribute, of: target) as? String == kAXSecureTextFieldSubrole { return true }
        switch value(kAXRoleAttribute, of: target) as? String {
        case kAXMenuBarRole, kAXMenuBarItemRole, kAXMenuRole, kAXMenuItemRole,
             kAXMenuButtonRole, kAXPopUpButtonRole, kAXComboBoxRole:
            return true
        default:
            return false
        }
    }

    private static func hitElement(at point: CGPoint, in system: AXUIElement) -> AXUIElement? {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success else { return nil }
        return hit
    }

    private static func isInSourceWindow(at point: CGPoint, processID: pid_t) -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return true }
        for window in windows {
            guard window[kCGWindowLayer as String] as? Int == 0,
                  let owner = window[kCGWindowOwnerPID as String] as? pid_t,
                  let frame = window[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: frame as CFDictionary),
                  bounds.contains(point) else { continue }
            return owner == processID
        }
        return true
    }

    private static func sharesWindow(_ first: AXUIElement?, _ second: AXUIElement?) -> Bool {
        guard let first, let second else { return false }
        if CFEqual(first, second) { return true }
        guard let firstWindow = element(kAXWindowAttribute, of: first),
              let secondWindow = element(kAXWindowAttribute, of: second) else { return false }
        return CFEqual(firstWindow, secondWindow)
    }

    private static func bounds(of target: AXUIElement) -> CGRect? {
        guard let origin = value(kAXPositionAttribute, of: target), CFGetTypeID(origin) == AXValueGetTypeID(),
              let dimensions = value(kAXSizeAttribute, of: target), CFGetTypeID(dimensions) == AXValueGetTypeID() else { return nil }
        var point = CGPoint()
        var size = CGSize()
        guard AXValueGetValue(origin as! AXValue, .cgPoint, &point),
              AXValueGetValue(dimensions as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    private static func element(_ attribute: String, of target: AXUIElement) -> AXUIElement? {
        guard let raw = value(attribute, of: target), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    private static func value(_ attribute: String, of target: AXUIElement) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(target, attribute as CFString, &result) == .success else { return nil }
        return result
    }

    private static func processID(of element: AXUIElement?) -> pid_t? {
        guard let element else { return nil }
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    private static func canSetSelection(in target: AXUIElement) -> Bool {
        var allowed = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(target, kAXSelectedTextAttribute as CFString, &allowed) == .success
            && allowed.boolValue
    }

    private static func clipboardFallback(in processID: pid_t, preserveClipboard: Bool) -> String? {
        guard !copying else { return nil }
        copying = true
        defer { copying = false }

        let pasteboard = NSPasteboard.general
        let before = pasteboard.changeCount
        let backup = pasteboard.pasteboardItems?.map { item in
            item.types.reduce(into: [NSPasteboard.PasteboardType: Data]()) { contents, type in
                contents[type] = item.data(forType: type)
            }
        } ?? []
        guard pasteboard.changeCount == before,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == processID else { return nil }

        simulateCopy()
        let deadline = Date().addingTimeInterval(0.4)
        while pasteboard.changeCount == before, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        let copied = pasteboard.changeCount
        guard copied != before,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == processID else { return nil }
        let text = pasteboard.string(forType: .string).flatMap(nonblank)
        guard pasteboard.changeCount == copied else { return nil }

        if preserveClipboard || text == nil {
            pasteboard.clearContents()
            if !backup.isEmpty {
                pasteboard.writeObjects(backup.map { contents in
                    let item = NSPasteboardItem()
                    for (type, data) in contents { item.setData(data, forType: type) }
                    return item
                })
            }
        }
        return text
    }

    private static func simulateCopy() {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}
