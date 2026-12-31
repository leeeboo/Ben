import AppKit
import SwiftUI

/// Reuse the installed application icon, including the system's icon treatment.
struct BenAppIcon: View {
    var body: some View {
        Image(nsImage: NSApplication.shared.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: 44, height: 44)
            .frame(width: 36, height: 36)
            .accessibilityHidden(true)
    }
}

enum Palette {
    static let mint = Color(red: 0.45, green: 0.93, blue: 0.81)
    static let ink = Color(red: 0.085, green: 0.115, blue: 0.15)
    static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.072, green: 0.089, blue: 0.11) : Color(red: 0.95, green: 0.965, blue: 0.977)
    }

    static func surface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.105, green: 0.13, blue: 0.16) : Color(red: 0.99, green: 0.995, blue: 1)
    }

    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? mint : Color(red: 0.0, green: 0.39, blue: 0.34)
    }
}

struct OverlayButtonStyle: ButtonStyle {
    var tint: Color = .primary
    var fill: Double = 0
    var radius: CGFloat = 7
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .background(tint.opacity(fill + (configuration.isPressed ? 0.21 : hovered ? 0.11 : 0)), in: shape)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: hovered)
    }
}
