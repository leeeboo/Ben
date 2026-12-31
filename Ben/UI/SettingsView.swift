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
    case general = "通用"
    case translation = "翻译偏好"
    case model = "模型服务"
    case exclusions = "排除应用"

    var icon: String {
        switch self {
        case .general: "gearshape"
        case .translation: "character.bubble"
        case .model: "cpu"
        case .exclusions: "rectangle.slash"
        }
    }
}

@MainActor @Observable
final class SettingsNavigation {
    var page = SettingsPage.general
}

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let navigation: SettingsNavigation
    let overlay: OverlayViewModel
    let onTestSelectionOverlay: () -> Void

    private var page: SettingsPage { navigation.page }
    @State private var trusted = AccessibilityPermission.isTrusted
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { Palette.accent(scheme) }

    func makeWindow(onDismissPreview: @escaping () -> Void = {}) -> NSWindow {
        SettingsWindow.installEditingMenuIfNeeded()
        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: 746, height: 490),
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
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch page {
                    case .general:
                        GeneralSettings(settings: settings, trusted: $trusted, pinned: overlay.isPinned, preview: onTestSelectionOverlay)
                    case .translation:
                        TranslationSettings(settings: settings)
                    case .model:
                        ModelSettings(settings: settings)
                    case .exclusions:
                        ExclusionSettings(settings: settings)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.top, 36)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(page)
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
                Image(systemName: TranslateAction().systemImage)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Palette.mint)
                    .frame(width: 36, height: 36)
                    .background(Palette.ink, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.12)))
                Text("Ben").font(.system(size: 21, weight: .bold, design: .rounded))
            }
            .padding(.leading, 9)
            .padding(.bottom, 19)

            ForEach(Array(SettingsPage.allCases.enumerated()), id: \.element) { index, item in
                Button {
                    navigation.page = item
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
            HStack(spacing: 8) {
                Circle().fill(!settings.isEnabled ? Color.secondary : trusted ? accent : .orange)
                    .frame(width: 7, height: 7)
                Text(!settings.isEnabled ? "划词已暂停" : trusted ? "划词已开启" : "等待辅助功能授权")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 16)
        }
        .padding(.horizontal, 12)
        .padding(.top, 41)
        .padding(.bottom, 24)
        .frame(width: 170)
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
    let pinned: Bool
    let preview: () -> Void
    @State private var loginEnabled = false
    @State private var loginFailed = false
    @State private var showClipboardInfo = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SettingsHeading(title: "通用") {
            Button(action: preview) {
                Label("预览浮窗", systemImage: "eye")
            }
            .buttonStyle(SettingsButtonStyle())
            .disabled(pinned)
            .help(pinned ? "请先取消固定翻译卡片" : "用示例文本在鼠标旁显示翻译按钮")
        }

        SettingsCard {
            SettingRow(title: "划词翻译", detail: "在其他应用中选中文字后，显示翻译按钮。") {
                Toggle("划词翻译", isOn: $settings.isEnabled).labelsHidden()
            }
            Divider()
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
            Text("取词设置").font(.system(size: 14, weight: .semibold)).padding(.leading, 2)
            SettingsCard {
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
                Divider()
                SettingRow(title: "单次翻译上限") {
                    Text("\(settings.maxInputCharacters.formatted()) 个字符").monospacedDigit()
                    Stepper("单次翻译上限", value: $settings.maxInputCharacters, in: 1000...20000, step: 1000)
                        .labelsHidden()
                }
            }
        }
    }
}
