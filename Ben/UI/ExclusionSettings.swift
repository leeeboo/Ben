import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ExclusionSettings: View {
    @Bindable var settings: AppSettings
    @State private var manualID = ""
    @State private var notice: String?
    @State private var removed: (id: String, index: Int)?

    var body: some View {
        SettingsHeading(title: "排除应用") {
            Button { pickApplication() } label: {
                Label("选择应用…", systemImage: "plus")
            }.buttonStyle(SettingsButtonStyle())
        }
        Text("在这些应用中选中文字时，Ben 会跳过所有划词功能。").settingNote()

        SettingsCard {
            HStack(spacing: 10) {
                TextField("输入 Bundle ID，如 com.figma.Desktop", text: $manualID)
                    .settingField()
                    .onSubmit { add(manualID, manual: true) }
                    .onChange(of: manualID) { notice = nil }
                Button("添加") { add(manualID, manual: true) }
                    .buttonStyle(SettingsButtonStyle())
                    .disabled(manualID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.vertical, 13)
            if let notice {
                Text(notice).font(.callout).foregroundStyle(.orange).padding(.bottom, 12)
            }
            if let removed {
                HStack {
                    Text("已移除 \(removed.id)").lineLimit(1).truncationMode(.middle).settingNote()
                    Spacer()
                    Button("撤销") {
                        if !settings.isExcluded(bundleIdentifier: removed.id) {
                            settings.excludedBundleIDs.insert(removed.id, at: min(removed.index, settings.excludedBundleIDs.count))
                        }
                        self.removed = nil
                    }.buttonStyle(SettingsButtonStyle())
                }.padding(.bottom, 10)
            }
            Divider()
            if settings.excludedBundleIDs.isEmpty {
                Text("暂无排除应用").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 40)
            }
            ForEach(settings.excludedBundleIDs, id: \.self) { id in
                ExcludedApplicationRow(id: id) {
                    guard let index = settings.excludedBundleIDs.firstIndex(of: id) else { return }
                    removed = (id, index)
                    notice = nil
                    settings.removeExcludedBundleID(id)
                }
                if id != settings.excludedBundleIDs.last { Divider().padding(.leading, 42) }
            }
        }
    }

    private func add(_ value: String, manual: Bool = false) {
        let id = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        guard !id.contains(where: { $0.isWhitespace || $0 == "/" }) else {
            notice = "请填写应用的 Bundle ID，或点击「选择应用」直接添加。"
            return
        }
        guard !settings.isExcluded(bundleIdentifier: id) else {
            notice = "该应用已在排除列表中。"
            return
        }
        notice = nil
        removed = nil
        settings.addExcludedBundleID(id)
        if manual { manualID = "" }
    }

    private func pickApplication() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "添加"
        guard panel.runModal() == .OK else { return }
        guard let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else {
            notice = "无法读取应用标识，请手动输入 Bundle ID。"
            return
        }
        add(id)
    }
}

private struct ExcludedApplicationRow: View {
    let id: String
    let remove: () -> Void
    @State private var url: URL?

    var body: some View {
        HStack(spacing: 12) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 30, height: 30)
            } else {
                Image(systemName: "app.dashed").font(.system(size: 20))
                    .foregroundStyle(.secondary).frame(width: 30, height: 30)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let url {
                    Text(FileManager.default.displayName(atPath: url.path)).fontWeight(.medium).lineLimit(1)
                }
                Text(id).font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(url == nil ? .primary : .secondary)
                    .lineLimit(1).truncationMode(.middle).help(id).textSelection(.enabled)
            }
            Spacer()
            Button(action: remove) {
                Image(systemName: "minus.circle").frame(width: 28, height: 28)
            }
            .buttonStyle(OverlayButtonStyle(tint: .red))
            .foregroundStyle(.secondary)
            .help("从排除列表移除")
            .accessibilityLabel("从排除列表移除 \(id)")
        }
        .padding(.vertical, 10)
        .task(id: id) { url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
    }
}
