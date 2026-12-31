import AppKit
import SwiftUI

// Accessory apps have no Edit menu by default. Route standard shortcuts
// through the responder chain, including the secure field in the key sheet.
final class SettingsWindow: NSWindow {
    var dismissPreview: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || (event.type == .keyDown && event.keyCode == 53) {
            dismissPreview?()
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) { dismissPreview?() }
        return super.performKeyEquivalent(with: event)
    }

    override func close() {
        dismissPreview?()
        super.close()
    }

    static func installEditingMenuIfNeeded() {
        guard NSApp.mainMenu == nil else { return }
        let menu = NSMenu()
        let app = NSMenu()
        menu.addItem(withTitle: "Ben", action: nil, keyEquivalent: "").submenu = app
        app.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = NSMenu(title: "编辑")
        menu.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = menu
    }
}

enum SettingsPage: String, CaseIterable {
    case actions = "划词功能"
    case exclusions = "排除应用"
    case model = "模型服务"
    case general = "通用"

    var icon: String {
        switch self {
        case .actions: "square.grid.2x2"
        case .exclusions: "rectangle.slash"
        case .model: "cpu"
        case .general: "gearshape"
        }
    }
}

enum SettingsScreen: Hashable {
    case page(SettingsPage)
    case detail(ActionCatalog.Configuration)

    var title: String {
        switch self {
        case .page(let page): page.rawValue
        case .detail(let configuration): configuration.rawValue
        }
    }

    var sidebar: SettingsPage {
        switch self {
        case .page(let page): page
        case .detail: .actions
        }
    }
}

@MainActor @Observable
final class SettingsNavigation {
    private(set) var screen = SettingsScreen.page(.actions)
    private var history: [SettingsScreen] = []
    var previousTitle: String? { history.last?.title }
    var sample = SelectionSample.chinese
    var topActionID: String?
    var promptExpanded = false

    func select(_ page: SettingsPage) {
        history.removeAll()
        screen = .page(page)
    }

    func open(_ destination: SettingsScreen) {
        guard screen != destination else { return }
        history.append(screen)
        screen = destination
    }

    func back() {
        if let previous = history.popLast() { screen = previous }
    }
}

enum SelectionStatus: String {
    case empty = "未启用功能"
    case paused = "划词已暂停"
    case needsPermission = "等待授权"
    case active = "划词已开启"

    @MainActor init(settings: AppSettings, trusted: Bool) {
        if settings.enabledActions.isEmpty { self = .empty }
        else if !settings.isEnabled { self = .paused }
        else { self = trusted ? .active : .needsPermission }
    }

    var hint: String {
        switch self {
        case .empty: "选择划词功能"
        case .paused: "恢复划词"
        case .needsPermission: "前往通用设置"
        case .active: "暂停划词"
        }
    }

    var icon: String {
        switch self {
        case .empty, .needsPermission: "chevron.right"
        case .paused: "play.fill"
        case .active: "pause.fill"
        }
    }
}

struct SettingsView: View {
    let settings: AppSettings
    let navigation: SettingsNavigation

    private var page: SettingsPage { navigation.screen.sidebar }
    @State private var trusted = AccessibilityPermission.isTrusted
    private var status: SelectionStatus { SelectionStatus(settings: settings, trusted: trusted) }
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { Palette.accent(scheme) }

    func makeWindow(onDismissPreview: @escaping () -> Void = {}) -> NSWindow {
        SettingsWindow.installEditingMenuIfNeeded()
        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 538),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.dismissPreview = onDismissPreview
        window.title = "Ben 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: self)
        host.sizingOptions = []
        window.contentView = host
        window.minSize = NSSize(width: 700, height: 450)
        window.maxSize = NSSize(width: 1000, height: 900)
        window.center()
        window.setFrameAutosaveName("BenSettings")
        return window
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                if let title = navigation.previousTitle {
                    Button(action: navigation.back) {
                        Label(title, systemImage: "chevron.left")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 4).frame(height: 23)
                    }
                    .buttonStyle(OverlayButtonStyle(tint: accent))
                    .foregroundStyle(accent)
                    .keyboardShortcut("[", modifiers: .command)
                    .accessibilityLabel("返回" + title)
                    .padding(.leading, 22)
                }
                if navigation.screen == .page(.actions) {
                    ActionSettings(settings: settings, navigation: navigation, status: status)
                        .padding(.horizontal, 26).padding(.bottom, 20)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 15) {
                            switch navigation.screen {
                            case .page(.general):
                                GeneralSettings(settings: settings, trusted: $trusted)
                            case .page(.model):
                                ModelSettings(settings: settings)
                            case .page(.exclusions):
                                ExclusionSettings(settings: settings)
                            case .detail(.translation):
                                TranslationSettings(settings: settings, navigation: navigation)
                            case .page(.actions):
                                EmptyView()
                            }
                        }
                        .padding(.horizontal, 26).padding(.bottom, 24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .id(navigation.screen)
                }
            }
            .padding(.top, navigation.previousTitle == nil ? 32 : 17)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Palette.canvas(scheme))
        .ignoresSafeArea()
        .font(.system(size: 13))
        .tint(accent)
        .toggleStyle(.switch)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            trusted = AccessibilityPermission.isTrusted
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                BenAppIcon()
                Text("Ben").font(.system(size: 21, weight: .bold, design: .rounded))
            }
            .padding(.leading, 9)
            .padding(.bottom, 19)

            ForEach(Array(SettingsPage.allCases.enumerated()), id: \.element) { index, item in
                Button {
                    navigation.select(item)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.icon).frame(width: 19)
                        Text(item.rawValue)
                    }
                    .font(.system(size: 14, weight: page == item ? .semibold : .medium))
                    .foregroundStyle(page == item ? accent : Color.primary.opacity(0.8))
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 37)
                }
                .buttonStyle(OverlayButtonStyle(tint: page == item ? accent : .primary,
                                                fill: page == item ? 0.13 : 0, radius: 10))
                .accessibilityAddTraits(page == item ? .isSelected : [])
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }

            Spacer()
            Divider().padding(.horizontal, 5)
            Button {
                switch status {
                case .empty: navigation.select(.actions)
                case .needsPermission: navigation.select(.general)
                case .paused, .active: settings.isEnabled.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Circle().fill(status == .active ? accent : status == .needsPermission ? Color.orange : Color.secondary)
                        .frame(width: 7, height: 7)
                    Text(status.rawValue)
                    Spacer()
                    Image(systemName: status.icon).font(.system(size: 11, weight: .medium))
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(height: 34).padding(.horizontal, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(OverlayButtonStyle())
            .accessibilityLabel(status.rawValue + "，" + status.hint)
            .help(status.hint)
        }
        .padding(.horizontal, 12)
        .padding(.top, 41)
        .padding(.bottom, 14)
        .frame(width: 182)
        .background(Palette.surface(scheme).opacity(0.62))
    }
}

struct SettingsHeading<Accessory: View>: View {
    let title: String
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack {
            Text(title).font(.system(size: 23, weight: .bold))
            Spacer()
            accessory()
        }
        .frame(height: 36)
    }
}

private struct GeneralSettings: View {
    @Bindable var settings: AppSettings
    @Binding var trusted: Bool
    @State private var loginEnabled = false
    @State private var loginFailed = false
    @State private var showClipboardInfo = false
    @State private var license: License?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SettingsHeading(title: "通用") { EmptyView() }
        SettingsCard {
            SettingRow(title: "登录时启动 Ben") {
                Toggle("登录时启动 Ben", isOn: Binding(get: { loginEnabled }, set: { newValue in
                    settings.launchAtLogin = newValue
                    loginEnabled = settings.launchAtLogin
                    loginFailed = loginEnabled != newValue
                })).labelsHidden()
            }
            if loginFailed {
                Text("更改未生效，请在系统设置的「登录项与扩展」中检查 Ben。")
                    .font(.callout).foregroundStyle(.orange).padding(.bottom, 12)
            }
        }
        .onAppear { loginEnabled = settings.launchAtLogin }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginEnabled = settings.launchAtLogin
            loginFailed = false
        }

        VStack(alignment: .leading, spacing: 9) {
            Text("取词与权限").font(.system(size: 14, weight: .semibold))
            SettingsCard {
                SettingRow(title: "辅助功能权限", detail: trusted ? "允许 Ben 读取选中的文字。" : "请在系统设置中允许 Ben 读取选区。") {
                    if trusted {
                        Label("已授权", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.accent(scheme))
                    } else {
                        Button("前往授权") {
                            AccessibilityPermission.requestPermissionPrompt()
                            AccessibilityPermission.openSystemSettings()
                        }
                        .buttonStyle(SettingsButtonStyle())
                    }
                    Button { trusted = AccessibilityPermission.isTrusted } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 24, height: 26)
                    }
                    .foregroundStyle(.secondary)
                    .buttonStyle(OverlayButtonStyle())
                    .accessibilityLabel("刷新授权状态")
                    .help("刷新授权状态")
                }
                Divider()
                SettingRow(title: "剪贴板兼容模式", detail: "无法读取选区时，模拟 ⌘C 并尝试恢复剪贴板。") {
                    Button { showClipboardInfo.toggle() } label: {
                        Image(systemName: "info.circle").frame(width: 24, height: 26)
                    }
                    .foregroundStyle(.secondary)
                    .buttonStyle(OverlayButtonStyle())
                    .accessibilityLabel("了解剪贴板兼容模式")
                    .popover(isPresented: $showClipboardInfo) {
                        Text("适用于部分 PDF 阅读器和聊天应用。如果期间有其他复制操作，Ben 会放弃恢复，保留新内容。终端与密码管理器默认不使用此模式。")
                            .frame(width: 250).fixedSize(horizontal: false, vertical: true).padding(16)
                    }
                    Toggle("剪贴板兼容模式", isOn: $settings.enablePasteboardFallback).labelsHidden()
                }
            }
        }

        VStack(alignment: .leading, spacing: 9) {
            Text("关于 Ben").font(.system(size: 14, weight: .semibold))
            SettingsCard {
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
                SettingRow(title: "Ben " + version, detail: "MITNC-1.1 · OpenCC 及相关组件") {
                    Button("软件许可") { license = .ben }
                        .buttonStyle(SettingsButtonStyle(subdued: true))
                    Button("第三方许可与署名") { license = .thirdParty }
                        .buttonStyle(SettingsButtonStyle())
                }
            }
        }
        .sheet(item: $license) { document in
            VStack(alignment: .leading, spacing: 14) {
                Text(document.rawValue).font(.title2.bold())
                ScrollView {
                    Text(document.contents).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Spacer()
                    Button("完成") { license = nil }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(20).frame(width: 580, height: 385)
        }
    }

    private enum License: String, Identifiable {
        case ben = "软件许可"
        case thirdParty = "第三方许可与署名"
        var id: String { rawValue }
        var contents: String {
            let file = self == .ben ? "LICENSE" : "THIRD_PARTY_NOTICES.txt"
            guard let url = Bundle.main.url(forResource: file, withExtension: nil),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return "无法读取 " + file }
            return text
        }
    }
}
