import AppKit
import SwiftUI

/// Central orchestrator connecting the menu bar status item, global selection monitor,
/// floating overlay panel, settings window, and onboarding flow.
@MainActor
final class AppCoordinator: NSObject {
    let settings = AppSettings.shared
    private let selectionMonitor = SelectionMonitor()
    private let overlayViewModel: OverlayViewModel
    private let overlayController: OverlayController

    private var statusItem: NSStatusItem?
    private let settingsNavigation = SettingsNavigation()
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?

    override init() {
        self.overlayViewModel = OverlayViewModel(settings: AppSettings.shared)
        self.overlayController = OverlayController(viewModel: overlayViewModel)
        super.init()

        wireCallbacks()
    }

    func start() {
        setupStatusItem()
        syncMonitoringState()

        if !settings.hasCompletedOnboarding || (settings.shouldMonitorSelection && !AccessibilityPermission.isTrusted) {
            openOnboarding()
        }
    }

    func stop() {
        selectionMonitor.stop()
        overlayViewModel.close()
    }

    // MARK: - Wiring

    private func wireCallbacks() {
        selectionMonitor.isPointInsideOverlay = { [weak self] point in
            self?.overlayController.isPointInsidePanel(point) ?? false
        }

        selectionMonitor.isPasteboardFallbackEnabled = { [weak self] in
            self?.settings.enablePasteboardFallback ?? true
        }

        selectionMonitor.isBundleExcluded = { [weak self] bundleID in
            guard let self else { return true }
            return self.overlayViewModel.isPinned || self.settings.isExcluded(bundleIdentifier: bundleID)
        }

        selectionMonitor.onSelectionDetected = { [weak self] context in
            guard let self, self.settings.shouldMonitorSelection else { return }
            self.overlayController.showActionBar(for: context)
        }

        selectionMonitor.onDismissRequested = { [weak self] reason in
            self?.overlayController.handleDismiss(reason)
        }

        overlayViewModel.onOpenSettings = { [weak self] in
            self?.settingsNavigation.page = .model
            self?.openSettings()
        }

        settings.onActionsChanged = { [weak self] in
            self?.overlayViewModel.close()
            self?.syncMonitoringState()
        }

        settings.onEnabledChanged = { [weak self] _ in
            self?.syncMonitoringState()
        }
    }

    func syncMonitoringState() {
        if settings.shouldMonitorSelection {
            selectionMonitor.start()
        } else {
            selectionMonitor.stop()
            overlayViewModel.close()
        }
        updateStatusItemIcon()
    }

    // MARK: - Menu Bar Status Item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        updateStatusItemIcon()

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        populateMenu(menu)
        item.menu = menu
    }

    private func updateStatusItemIcon() {
        guard let button = statusItem?.button else { return }
        button.image = settings.shouldMonitorSelection
            ? NSImage(named: "MenuBarIcon")
            : NSImage(systemSymbolName: "pause.circle", accessibilityDescription: "Ben")
        button.setAccessibilityLabel(settings.shouldMonitorSelection ? "Ben" : "Ben，划词已暂停")
        button.appearsDisabled = !settings.shouldMonitorSelection
    }

    private func populateMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let toggleItem = NSMenuItem(
            title: settings.isEnabled ? "暂停划词弹出" : "启用划词弹出",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        toggleItem.target = self
        if !settings.enabledActions.isEmpty { menu.addItem(toggleItem) }
        let actions = NSMenuItem(
            title: settings.enabledActions.isEmpty ? "启用划词功能…" : "管理划词功能…",
            action: #selector(openActions), keyEquivalent: ""
        )
        actions.target = self
        menu.addItem(actions)

        let trusted = AccessibilityPermission.isTrusted
        let permItem = NSMenuItem(
            title: trusted ? "✓ 辅助功能权限已开启" : "⚠ 需要开启辅助功能权限…",
            action: trusted ? nil : #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        permItem.target = trusted ? nil : self
        permItem.isEnabled = !trusted
        menu.addItem(permItem)

        menu.addItem(.separator())

        let previewItem = NSMenuItem(
            title: "测试悬浮动作条",
            action: #selector(previewOverlayAtCursor),
            keyEquivalent: ""
        )
        previewItem.isEnabled = !settings.enabledActions.isEmpty
        previewItem.target = self
        menu.addItem(previewItem)

        let settingsItem = NSMenuItem(
            title: "偏好设置…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let onboardingItem = NSMenuItem(
            title: "新手引导…",
            action: #selector(openOnboarding),
            keyEquivalent: ""
        )
        onboardingItem.target = self
        menu.addItem(onboardingItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出 Ben",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Menu Actions

    @objc private func toggleEnabled() {
        settings.isEnabled.toggle()
    }

    @objc private func openActions() {
        settingsNavigation.page = .actions
        openSettings()
    }

    @objc private func openAccessibilitySettings() {
        AccessibilityPermission.requestPermissionPrompt()
        AccessibilityPermission.openSystemSettings()
    }

    @objc func previewOverlayAtCursor() {
        let sample = SelectionContext(
            text: "图书馆每天早上九点开门。歡迎來到圖書館。",
            selectionBounds: nil,
            anchorPoint: NSEvent.mouseLocation,
            sourceBundleIdentifier: nil,
            sourceAppName: "Preview",
            extractionMethod: .accessibility
        )
        overlayController.showActionBar(for: sample)
    }

    @objc func openSettings() {
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = SettingsView(settings: settings, navigation: settingsNavigation, overlay: overlayViewModel) { [weak self] in
            self?.previewOverlayAtCursor()
        }
        let window = view.makeWindow { [weak self] in
            guard let self, self.overlayViewModel.context?.sourceAppName == "Preview",
                  self.overlayViewModel.context?.sourceBundleIdentifier == nil else { return }
            self.overlayController.handleDismiss(.outsideClick)
        }
        settingsWindow = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func openOnboarding() {
        if let existing = onboardingWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = OnboardingView(
            settings: settings,
            onFinish: { [weak self] in
                self?.onboardingWindow?.close()
                self?.syncMonitoringState()
            },
            onPreviewOverlay: { [weak self] in
                self?.previewOverlayAtCursor()
            }
        )
        SettingsWindow.installEditingMenuIfNeeded()
        let window = OnboardingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 480),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "开始使用 Ben"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        onboardingWindow = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quitApp() {
        stop()
        NSApp.terminate(nil)
    }
}

extension AppCoordinator: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        syncMonitoringState()
        populateMenu(menu)
    }
}
