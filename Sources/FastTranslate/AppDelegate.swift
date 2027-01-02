import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private let navigation = WorkspaceNavigation()
    private var onboardingWindow: NSWindow?
    private var workspaceWindow: NSWindow?
    private lazy var selectionHotKey = SelectionHotKey { [weak self] in self?.translateSelection() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let defaults = UserDefaults.standard
        let priorInstall = defaults.bool(forKey: "legacyPreferencesImported")
        Config.migrateLegacyDefaults()
        let isNew = Config.applyFirstRunDefaults(to: defaults, previouslyImported: priorInstall)
        navigation.benchmark.service = Config.translationService
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(lockCredentials), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(lockCredentials), name: NSWorkspace.willSleepNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(lockCredentials), name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(expireDraft), name: NSWorkspace.didWakeNotification, object: nil)
        Config.migrateCredentials()
        _ = ManualDraft.shared
        Config.migrateCopyCapturePreferences()
        NSApp.appearance = ThemeSettings.shared.selection.appearance
        NotificationCenter.default.addObserver(self, selector: #selector(openCostEstimate), name: .showCostEstimate, object: nil)
        setupMainMenu()
        setupStatusItem()
        registerSelectionShortcut()
        AppUpdates.shared.start()
        if ProcessInfo.processInfo.environment["FASTTRANSLATE_UPDATE_RESULT"] != nil {
            SettingsNavigation.shared.section = .support
            openSettings()
        }

        if AXIsProcessTrusted() { SelectionMonitor.shared.start() }
        // 常驻轮询权限状态：授权后自动开始工作，被撤销时菜单状态同步变化
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.syncPermissionState() }
        }
        if isNew && !CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }) {
            showWorkspace(.text)
            navigation.showWelcome = true
            defaults.set(true, forKey: "hasSeenGuide")
        }
        if CommandLine.arguments.contains("--estimate") { openCostEstimate() }
        if CommandLine.arguments.contains("--guide") { showWorkspace(.text); navigation.showWelcome = true }
        if CommandLine.arguments.contains("--translate") { openManualTranslation() }
        if CommandLine.arguments.contains("--settings") { openSettings() }
        if CommandLine.arguments.contains("--captions") {
            CaptionWindowController.shared.showMain()
        }
        if CommandLine.arguments.contains("--floating") {
            CaptionWindowController.shared.showFloating()
        }
        if CommandLine.arguments.contains("--records") {
            CaptionWindowController.shared.showRecords()
        }
        if CommandLine.arguments.contains("--start-captions") {
            let session = CaptionWindowController.shared.session
            if CommandLine.arguments.contains("--online-meeting") {
                session.mode = .onlineMeeting
            }
            CaptionWindowController.shared.showMain()
            Task { await session.start() }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        AppUpdates.shared.check(manual: false)
    }

    @objc private func showUpdates() {
        SettingsNavigation.shared.section = .support
        openSettings()
        AppUpdates.shared.check(manual: true)
    }

    @objc private func lockCredentials() {
        BailianAccess.shared.reset()
        ManualDraft.shared.forgetKey()
    }

    @objc private func expireDraft() { ManualDraft.shared.expire() }

    func applicationWillTerminate(_ notification: Notification) {
        ManualDraft.shared.flush()
    }

    private var waitingForStop = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let session = CaptionWindowController.shared.session
        if waitingForStop { return .terminateLater }
        guard session.isRunning || session.isPreparing || session.isStopping ||
                session.hasUnsavedTranscript || session.hasUnfinishedTranslations else { return .terminateNow }
        waitingForStop = true
        Task { @MainActor in
            await session.stop()
            while session.isPreparing || session.isStopping {
                try? await Task.sleep(for: .milliseconds(80))
            }
            let canQuit = !session.isRunning && CaptionQuitPrompt(
                unsaved: session.hasUnsavedTranscript, translating: session.hasUnfinishedTranslations
            ).confirm(save: session.saveFinishedSession)
            if !canQuit { CaptionWindowController.shared.showMain() }
            waitingForStop = false
            sender.reply(toApplicationShouldTerminate: canQuit)
        }
        return .terminateLater
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if flag { return true }
        if workspaceWindow?.isMiniaturized == true { present(workspaceWindow); return false }
        if CaptionWindowController.shared.reopenCaptionWindow() { return false }
        openManualTranslation()
        return false
    }

    func refreshDockVisibility() {
        let visible = [workspaceWindow].compactMap { $0 }.contains { $0.isVisible || $0.isMiniaturized }
            || CaptionWindowController.shared.hasVisibleWindow
        let policy: NSApplication.ActivationPolicy = visible ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === workspaceWindow { navigation.benchmark.stop() }
        DispatchQueue.main.async { [weak self] in self?.refreshDockVisibility() }
    }

    private func present(_ window: NSWindow?) {
        guard let window else { return }
        window.delegate = self
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func syncPermissionState() {
        updatePermissionMenuItem()
        if AXIsProcessTrusted() {
            SelectionMonitor.shared.start()
            if onboardingWindow != nil {
                onboardingWindow?.close()
                onboardingWindow = nil
            }
        }
    }

    // MARK: - 菜单

    // LSUIElement 应用默认没有编辑菜单，导致文本框里 ⌘V/⌘C 等快捷键失效
    private func setupMainMenu() {
        let mainMenu = NSMenu()
        let application = NSMenuItem()
        mainMenu.addItem(application)
        let appMenu = NSMenu(title: "FastTranslate")
        appMenu.addItem(withTitle: "关于 FastTranslate", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "检查更新…", action: #selector(showUpdates), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 FastTranslate", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "退出 FastTranslate", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        application.submenu = appMenu
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        let windows = NSMenu(title: "窗口")
        let windowsItem = NSMenuItem()
        mainMenu.addItem(windowsItem)
        windowsItem.submenu = windows
        windows.addItem(withTitle: "文本翻译", action: #selector(openManualTranslation), keyEquivalent: "1").target = self
        windows.addItem(withTitle: "AI 同传", action: #selector(openLiveCaptions), keyEquivalent: "2").target = self
        windows.addItem(withTitle: "会议记录", action: #selector(openCaptionRecords), keyEquivalent: "3").target = self
        windows.addItem(.separator())
        windows.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = TranslationMark.menuImage()
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.toolTip = "FastTranslate"

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "文本翻译…", action: #selector(openManualTranslation), keyEquivalent: "").tag = 102
        menu.addItem(withTitle: "翻译所选文字", action: #selector(translateSelectionFromMenu), keyEquivalent: "").tag = 101
        let service = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        service.tag = 104
        let serviceMenu = NSMenu()
        for option in TranslationService.allCases {
            let item = serviceMenu.addItem(withTitle: option.title, action: #selector(setTranslationService(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = option.rawValue
        }
        service.submenu = serviceMenu
        menu.addItem(.separator())
        menu.addItem(withTitle: CaptionControlAction.start.title, action: #selector(toggleLiveCaptions), keyEquivalent: "").tag = 201
        menu.addItem(withTitle: "AI 同传…", action: #selector(openLiveCaptions), keyEquivalent: "").tag = 203
        menu.addItem(withTitle: "显示悬浮字幕", action: #selector(toggleFloatingCaptions), keyEquivalent: "").tag = 202
        menu.addItem(withTitle: "同传记录与总结…", action: #selector(openCaptionRecords), keyEquivalent: "").tag = 204
        menu.addItem(.separator())
        let triggerHeading = NSMenuItem(title: "划词后", action: nil, keyEquivalent: "")
        triggerHeading.isEnabled = false
        menu.addItem(triggerHeading)
        menu.addItem(withTitle: "自动翻译", action: #selector(setSelectionMode(_:)), keyEquivalent: "").tag = 301
        menu.addItem(withTitle: "显示工具条", action: #selector(setSelectionMode(_:)), keyEquivalent: "").tag = 302
        menu.addItem(withTitle: "关闭默认划词触发", action: #selector(setSelectionMode(_:)), keyEquivalent: "").tag = 303
        menu.addItem(.separator())
        let appearance = menu.addItem(withTitle: "外观", action: nil, keyEquivalent: "")
        appearance.tag = 105
        let themes = NSMenu()
        for option in AppTheme.allCases {
            let item = themes.addItem(withTitle: option.title, action: #selector(setTheme(_:)), keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: option.symbol, accessibilityDescription: nil)
            item.representedObject = option.rawValue
        }
        appearance.submenu = themes
        menu.addItem(withTitle: permissionTitle(), action: #selector(openAccessibilitySettings), keyEquivalent: "").tag = 100
        menu.addItem(.separator())
        menu.addItem(withTitle: "费用估算…", action: #selector(openCostEstimate), keyEquivalent: "").tag = 106
        menu.addItem(withTitle: "检查更新…", action: #selector(showUpdates), keyEquivalent: "").tag = 107
        menu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let symbols = [101: "text.cursor", 102: "character.book.closed", 104: "network", 105: "circle.lefthalf.filled", 106: "function",
                       203: "waveform", 204: "clock.arrow.circlepath", 100: "accessibility"]
        for (tag, icon) in symbols {
            menu.item(withTag: tag)?.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        }
        for item in menu.items where item.action != nil {
            item.target = item.action == #selector(NSApplication.terminate(_:)) ? NSApp : self
        }
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        SelectionMonitor.shared.cancelPendingCapture()
        menu.item(withTag: 107)?.title = AppUpdates.shared.notification.map { "发现新版本 \($0.tag)…" } ?? "检查更新…"
        let titles = ["翻译所选文字", selectionHotKey.activeShortcut == .off ? "" : selectionHotKey.activeShortcut.title]
        menu.item(withTag: 101)?.title = titles.filter { !$0.isEmpty }.joined(separator: "   ")
        if let service = menu.item(withTag: 104) {
            service.title = "翻译服务 · \(Config.translationService.title)"
            for item in service.submenu?.items ?? [] {
                item.state = item.representedObject as? String == Config.translationService.rawValue ? .on : .off
            }
        }
        if let appearance = menu.item(withTag: 105) {
            let theme = ThemeSettings.shared.selection
            appearance.title = "外观 · \(theme.title)"
            for item in appearance.submenu?.items ?? [] {
                item.state = item.representedObject as? String == theme.rawValue ? .on : .off
            }
        }
        let captions = CaptionWindowController.shared
        let control = captions.session.controlAction
        let captureItem = menu.item(withTag: 201)
        captureItem?.title = control.title
        captureItem?.image = NSImage(systemSymbolName: control.menuSymbol, accessibilityDescription: nil)
        captureItem?.action = control == .finishing ? nil : #selector(toggleLiveCaptions)
        captureItem?.isEnabled = control != .finishing
        let floatingItem = menu.item(withTag: 202)
        floatingItem?.title = captions.isFloatingVisible ? "隐藏悬浮字幕" : "显示悬浮字幕"
        floatingItem?.image = NSImage(systemSymbolName: "pip", accessibilityDescription: nil)
        menu.item(withTag: 301)?.state = Config.enabled && Config.triggerMode == .auto ? .on : .off
        menu.item(withTag: 302)?.state = Config.enabled && Config.triggerMode == .icon ? .on : .off
        menu.item(withTag: 303)?.state = Config.enabled ? .off : .on
        updatePermissionMenuItem()
    }

    @objc private func setTheme(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let theme = AppTheme(rawValue: value) else { return }
        ThemeSettings.shared.selection = theme
    }

    @objc private func setTranslationService(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let service = TranslationService(rawValue: value) else { return }
        Config.translationService = service
    }

    @objc private func setSelectionMode(_ sender: NSMenuItem) {
        if sender.tag == 301 && !Self.confirmAutomaticTranslation() { return }
        Config.enabled = sender.tag != 303
        if Config.enabled {
            Config.triggerMode = sender.tag == 301 ? .auto : .icon
        }
        SelectionMonitor.shared.cancelPendingCapture()
        FloatingPanelController.shared.hide()
        if Config.enabled && !AXIsProcessTrusted() { showOnboarding() }
    }

    @discardableResult
    func registerSelectionShortcut() -> Bool {
        let rawValue = UserDefaults.standard.string(forKey: "selectionShortcut") ?? ""
        return selectionHotKey.register(SelectionShortcut(rawValue: rawValue) ?? .off)
    }

    @objc private func translateSelectionFromMenu() {
        DispatchQueue.main.async { [weak self] in self?.translateSelection() }
    }

    private func translateSelection() {
        SelectionMonitor.shared.cancelPendingCapture()
        FloatingPanelController.shared.hide()
        guard AXIsProcessTrusted() else {
            showOnboarding()
            return
        }
        guard let captured = TextCapture.selectedTextForAction() else {
            openManualTranslation()
            return
        }
        let text = captured.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            openManualTranslation()
            return
        }
        FloatingPanelController.shared.handleSelection(
            CapturedSelection(text: text, canReplace: captured.canReplace, processID: captured.processID), triggerMode: .auto
        )
    }

    static func confirmAutomaticTranslation() -> Bool {
        if Config.enabled && Config.triggerMode == .auto { return true }
        let alert = NSAlert()
        alert.messageText = "开启自动翻译？"
        alert.informativeText = "拖选的文字可能直接发送给所选翻译服务并产生费用。选择工具条模式可在每次发送前手动确认。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "开启自动翻译")
        return alert.runModal() == .alertSecondButtonReturn
    }

    @objc func openManualTranslation() { showWorkspace(.text) }

    func hideWorkspace() {
        workspaceWindow?.orderOut(nil)
        navigation.benchmark.stop()
    }

    func showWorkspace(_ page: WorkspacePage) {
        let controller = CaptionWindowController.shared
        if controller.isFloatingVisible { controller.hideFloating() }
        navigation.select(page)
        if workspaceWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1032, height: 708),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.contentMinSize = NSSize(width: 850, height: 610)
            window.contentView = NSHostingView(rootView: WorkspaceView(navigation: navigation, controller: controller))
            window.isReleasedWhenClosed = false
            window.center()
            workspaceWindow = window
        }
        workspaceWindow?.title = "FastTranslate · " + page.rawValue
        present(workspaceWindow)
    }

    // MARK: - 权限

    private func permissionTitle() -> String {
        AXIsProcessTrusted() ? "辅助功能：已授权 ✓" : "辅助功能：未授权，点击去开启"
    }

    private func updatePermissionMenuItem() {
        if let item = statusItem.menu?.item(withTag: 100) {
            let title = permissionTitle()
            if item.title != title { item.title = title }
            item.isHidden = AXIsProcessTrusted()
        }
    }

    private func showOnboarding() {
        if let onboardingWindow {
            onboardingWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 456, height: 330),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "FastTranslate"
        window.contentView = NSHostingView(rootView: OnboardingView())
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow = window
    }

    @objc private func openAccessibilitySettings() {
        if !AXIsProcessTrusted() {
            showOnboarding()
            return
        }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    // MARK: - 设置

    @objc private func openLiveCaptions() {
        CaptionWindowController.shared.showMain()
    }

    @objc private func toggleLiveCaptions() {
        CaptionWindowController.shared.toggleSession(openMainWindow: true)
    }

    @objc private func toggleFloatingCaptions() {
        let captions = CaptionWindowController.shared
        if captions.isFloatingVisible {
            captions.hideFloating()
        } else {
            captions.showFloating()
        }
    }

    @objc private func openCaptionRecords() {
        CaptionWindowController.shared.showRecords()
    }

    @objc func openSettings() { showWorkspace(.settings) }

    @objc func openCostEstimate() {
        SettingsNavigation.shared.section = .estimate
        openSettings()
    }

    func configureService() {
        SettingsNavigation.shared.open(Config.translationService == .compatible ? .text : .bailian)
        openSettings()
    }
}
