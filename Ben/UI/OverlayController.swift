import AppKit
import SwiftUI

/// Manages the lifecycle, sizing, positioning, animation, and dragging of Ben's floating NSPanel.
@MainActor
final class OverlayController {
    let viewModel: OverlayViewModel
    private let panel: FloatingPanel
    private let host: NSHostingController<OverlayRootView>
    private var isDragging = false
    private var hasUserDraggedCurrentCard = false
    private var sharingPointer = false
    private var layoutTask: Task<Void, Never>?
    private var presentedMode: OverlayViewModel.Mode = .hidden
    var panelFrame: CGRect { panel.frame }

    init(viewModel: OverlayViewModel) {
        self.viewModel = viewModel
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 84, height: 34))
        var dragHandler: ((Bool) -> Void)?
        host = NSHostingController(rootView: OverlayRootView(viewModel: viewModel, actions: viewModel.actions) { dragHandler?($0) })
        host.sizingOptions = []
        panel.contentViewController = host
        panel.setContentSize(host.sizeThatFits(in: CGSize(width: 600, height: 44)))
        host.view.layoutSubtreeIfNeeded()

        dragHandler = { [weak self] dragging in
            guard let self else { return }
            self.isDragging = dragging
            self.hasUserDraggedCurrentCard = true
            if !dragging { self.scheduleLayout() }
        }
        viewModel.onShowActions = { [weak self] actions in
            guard let self else { return }
            self.layoutTask?.cancel()
            self.layoutTask = nil
            // Supply this selection's buttons before measuring, without waiting for SwiftUI observation.
            self.host.rootView.actions = actions
            self.updatePanelFrameAndPresent()
        }
        viewModel.onLayoutChangeRequested = { [weak self] in self?.scheduleLayout() }
        viewModel.onStreamLayoutRequested = { [weak self] in self?.scheduleLayout(streaming: true) }
        viewModel.onDismissPanel = { [weak self] in self?.hidePanel() }
    }

    // Coalesce tokens and let SwiftUI finish updating before measuring the new content.
    private func scheduleLayout(streaming: Bool = false) {
        if streaming, layoutTask != nil { return }
        layoutTask?.cancel()
        layoutTask = Task { @MainActor [weak self] in
            if streaming { try? await Task.sleep(for: .milliseconds(55)) }
            guard !Task.isCancelled, let self else { return }
            self.layoutTask = nil
            self.updatePanelFrameAndPresent()
        }
    }

    var isVisible: Bool {
        panel.isVisible && viewModel.mode != .hidden
    }

    func isPointInsidePanel(_ screenPoint: CGPoint) -> Bool {
        guard isVisible else { return false }
        return panel.frame.insetBy(dx: -4, dy: -4).contains(screenPoint)
    }

    func showActionBar(for context: SelectionContext) {
        guard !viewModel.isPinned else { return }
        hasUserDraggedCurrentCard = false
        isDragging = false
        sharingPointer = context.sourceBundleIdentifier != nil &&
            !NSRunningApplication.runningApplications(withBundleIdentifier: "com.pilotmoon.popclip").isEmpty
        viewModel.showActionBar(for: context)
    }

    func handleDismiss(_ reason: DismissReason) {
        guard viewModel.mode != .hidden else { return }

        switch viewModel.mode {
        case .hidden:
            return
        case .actionBar:
            viewModel.close()
        case .translation, .conversion:
            switch reason {
            case .outsideClick, .appSwitched:
                if !viewModel.isPinned { viewModel.close() }
            case .keyPress(let isEscape):
                if isEscape {
                    viewModel.close()
                }
            case .scrollWheel:
                // Don't dismiss translation card when user scrolls the page to compare text.
                break
            }
        }
    }

    private func updatePanelFrameAndPresent() {
        guard viewModel.mode != .hidden, let context = viewModel.context else {
            hidePanel()
            return
        }

        guard !isDragging else { return }
        let card = viewModel.mode.isCard
        let resizing = card && presentedMode.isCard && panel.isVisible
        panel.allowsKeyWindow = card
        let visible = hasUserDraggedCurrentCard ? (panel.screen?.visibleFrame ?? PanelPositioner.screenVisibleFrame(for: panel.frame.origin))
            : PanelPositioner.screenVisibleFrame(for: context.anchorPoint)
        let proposal = CGSize(width: card ? viewModel.cardWidth : visible.width - 24,
                              height: card ? min(520, visible.height - 24) : 44)
        let fitting = host.sizeThatFits(in: proposal)
        let size = CGSize(width: ceil(fitting.width), height: min(ceil(fitting.height), proposal.height))
        let origin: CGPoint
        if resizing {
            origin = PanelPositioner.resizedCardOrigin(previous: panel.frame, newSize: size,
                                                       anchor: context.anchorPoint, visible: visible,
                                                       moved: hasUserDraggedCurrentCard)
        } else {
            origin = PanelPositioner.popupOrigin(for: context, panelSize: size,
                                                 visibleFrame: visible, sharingPointer: sharingPointer)
        }
        let frame = CGRect(origin: origin, size: size)
        if frame != panel.frame {
            panel.setFrame(frame, display: true)
            panel.invalidateShadow()
        }
        if !resizing {
            if card && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                panel.alphaValue = 0.84
                NSAnimationContext.runAnimationGroup { animation in
                    animation.duration = 0.11
                    panel.animator().alphaValue = 1
                }
            } else {
                panel.alphaValue = 1
            }
            panel.orderFrontRegardless()
        }
        presentedMode = viewModel.mode
    }

    private func hidePanel() {
        layoutTask?.cancel()
        layoutTask = nil
        presentedMode = .hidden
        isDragging = false
        hasUserDraggedCurrentCard = false
        panel.orderOut(nil)
    }
}
