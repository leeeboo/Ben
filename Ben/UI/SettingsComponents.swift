import SwiftUI

struct SettingsCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface(scheme), in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.8).allowsHitTesting(false))
    }
}

struct SettingRow<Control: View>: View {
    let title: String
    var detail: String?
    var compact = false
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.medium)
                if let detail {
                    Text(detail).settingNote()
                }
            }
            .frame(minWidth: 75, alignment: .leading)
            Spacer(minLength: 0)
            control()
        }
        .padding(.vertical, compact ? 6 : 12)
        .frame(minHeight: compact ? 42 : 50)
    }
}

struct SettingsButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    var subdued = false

    func makeBody(configuration: Configuration) -> some View {
        let color = subdued ? Color.secondary : Palette.accent(scheme)
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .frame(height: 29)
            .background(color.opacity(configuration.isPressed ? 0.25 : hovered && enabled ? 0.18 : 0.11), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.48)
            .onHover { hovered = $0 }
    }
}

extension View {
    func settingNote() -> some View {
        font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    func settingField() -> some View {
        modifier(SettingsFieldStyle())
    }
}

private struct SettingsFieldStyle: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content.textFieldStyle(.plain)
            .focused($focused)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? Palette.accent(scheme) : .primary.opacity(0.10)).allowsHitTesting(false))
    }
}

struct SettingsLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 7).frame(height: 28)
        }
        .buttonStyle(OverlayButtonStyle())
        .foregroundStyle(.secondary)
        .fixedSize()
    }
}
