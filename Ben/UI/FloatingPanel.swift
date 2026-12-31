import AppKit
import SwiftUI

/// Non-activating floating NSPanel that appears over all Spaces and full-screen apps
/// without stealing focus or deactivating the user's current application.
final class FloatingPanel: NSPanel {
    var allowsKeyWindow: Bool = false

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool {
        allowsKeyWindow
    }

    override var canBecomeMain: Bool {
        false
    }
}

/// Native macOS translucent material backdrop for floating popovers and action bars.
struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    let cornerRadius: CGFloat

    init(
        material: NSVisualEffectView.Material = .popover,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        cornerRadius: CGFloat = 12
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.cornerRadius = cornerRadius
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
        nsView.layer?.cornerRadius = cornerRadius
    }
}

/// AppKit tracks the pointer in screen coordinates, even as the panel moves.
struct CardDragArea: NSViewRepresentable {
    let onDrag: (Bool) -> Void

    final class DragView: NSView {
        var onDrag: ((Bool) -> Void)?
        private var offset: CGPoint?
        private var dragging = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            let point = NSEvent.mouseLocation
            offset = CGPoint(x: point.x - window.frame.minX, y: point.y - window.frame.minY)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let offset, let window else { return }
            if !dragging {
                dragging = true
                onDrag?(true)
            }
            let point = NSEvent.mouseLocation
            window.setFrameOrigin(CGPoint(x: point.x - offset.x, y: point.y - offset.y))
        }

        override func mouseUp(with event: NSEvent) {
            offset = nil
            if dragging { onDrag?(false) }
            dragging = false
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) { view.onDrag = onDrag }
}

/// Use one chevron on macOS versions that supply their own menu indicator.
@MainActor
final class LanguageMenu: NSObject {
    private let model: OverlayViewModel
    private init(model: OverlayViewModel) { self.model = model }

    static func present(for model: OverlayViewModel) {
        let owner = LanguageMenu(model: model)
        let menu = NSMenu()
        for language in TranslationLanguage.allCases {
            let item = menu.addItem(withTitle: language.displayName, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            item.target = owner
            item.representedObject = language.rawValue
            item.state = language == model.targetLanguage ? .on : .off
        }
        _ = withExtendedLifetime(owner) {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let language = TranslationLanguage(rawValue: raw) else { return }
        model.switchTargetLanguage(language)
    }
}
