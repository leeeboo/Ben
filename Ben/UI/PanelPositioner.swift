import AppKit
import CoreGraphics

/// PopClip-style coordinate calculator: anchors directly to the mouse cursor (`NSEvent.mouseLocation`)
/// with a 15.5pt pointer offset, respects above/below drag-direction preference, flips automatically
/// at screen top/bottom boundaries, and clamps within the active display's visible frame.
public enum PanelPositioner {
    /// Matches PopClip's default medium `pointerDistance` (15.5pt).
    public static let defaultPointerDistance: CGFloat = 15.5

    public static func computeOrigin(
        anchorPoint: CGPoint,
        preferredSide: PreferredPopupSide = .above,
        panelSize: CGSize,
        visibleFrame: CGRect,
        pointerDistance: CGFloat = defaultPointerDistance,
        edgePadding: CGFloat = 12
    ) -> CGPoint {
        // Center horizontally directly on the mouse pointer X.
        var x = anchorPoint.x - panelSize.width / 2.0

        let aboveY = anchorPoint.y + pointerDistance
        let belowY = anchorPoint.y - pointerDistance - panelSize.height

        let minY = visibleFrame.minY + edgePadding
        let maxY = max(minY, visibleFrame.maxY - edgePadding - panelSize.height)

        var y: CGFloat
        switch preferredSide {
        case .above:
            if aboveY <= maxY {
                y = aboveY
            } else if belowY >= minY {
                y = belowY
            } else {
                y = maxY
            }
        case .below:
            if belowY >= minY {
                y = belowY
            } else if aboveY <= maxY {
                y = aboveY
            } else {
                y = minY
            }
        }

        // Clamp horizontally within the active screen's safe area.
        let minX = visibleFrame.minX + edgePadding
        let maxX = max(minX, visibleFrame.maxX - edgePadding - panelSize.width)
        x = min(max(x, minX), maxX)
        y = min(max(y, minY), maxY)

        return CGPoint(x: round(x), y: round(y))
    }

    /// Both utilities use the same pointer gap. Prefer the other side while PopClip runs.
    /// Near an edge, leave room for both bars on the side that fits.
    static func popupOrigin(for context: SelectionContext, panelSize: CGSize,
                            visibleFrame: CGRect, sharingPointer: Bool) -> CGPoint {
        let side = context.preferredSide
        let anchor = context.anchorPoint
        let preferred = computeOrigin(anchorPoint: anchor, preferredSide: side,
                                      panelSize: panelSize, visibleFrame: visibleFrame)
        guard sharingPointer else { return preferred }
        let other = computeOrigin(anchorPoint: anchor, preferredSide: side == .above ? .below : .above,
                                  panelSize: panelSize, visibleFrame: visibleFrame)
        if preferred.y != other.y { return other }
        return computeOrigin(anchorPoint: anchor, preferredSide: side, panelSize: panelSize,
                             visibleFrame: visibleFrame, pointerDistance: 60)
    }

    // Keep the edge nearest the selection steady. Once moved, keep the header stationary.
    static func resizedCardOrigin(previous: CGRect, newSize: CGSize, anchor: CGPoint,
                                  visible: CGRect, moved: Bool) -> CGPoint {
        let safe = visible.insetBy(dx: 12, dy: 12)
        let growsUp = !moved && previous.minY > anchor.y
        let y = growsUp ? previous.minY : previous.maxY - newSize.height
        return CGPoint(x: max(safe.minX, min(previous.minX, safe.maxX - newSize.width)),
                       y: max(safe.minY, min(y, safe.maxY - newSize.height)))
    }

    @MainActor
    public static func screenVisibleFrame(for anchorPoint: CGPoint) -> CGRect {
        if let matched = NSScreen.screens.first(where: { $0.frame.contains(anchorPoint) }) {
            return matched.visibleFrame
        }
        return NSScreen.main?.visibleFrame ?? NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }
}
