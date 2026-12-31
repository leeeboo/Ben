import CoreGraphics
import ApplicationServices
import Foundation

struct AXExtractionResult: Sendable {
    let text: String
    /// Selection bounding box in AppKit screen coordinates (bottom-left origin).
    let bounds: CGRect?
}

/// Reads selected text and bounding rectangles via macOS Accessibility API (`AXUIElement`).
/// Handles Chromium/Electron `AXManualAccessibility` wake-up and Quartz <-> AppKit coordinate conversion.
actor AXTextExtractor {
    private var wokenElectronPIDs: Set<pid_t> = []

    /// Known Chromium / Electron bundle identifier prefixes or exact IDs that often keep their AX tree lazy.
    private static let manualAccessibilityBundleHints: [String] = [
        "com.google.Chrome",
        "com.microsoft.edgemac",
        "company.thebrowser.Browser", // Arc
        "com.brave.Browser",
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        "com.microsoft.VSCode",
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.tinyspeck.slackmacgap",
        "notion.id",
        "md.obsidian",
        "com.hnc.Discord",
        "com.electron.",
        "com.linear",
        "com.figma.Desktop"
    ]

    // Start Chromium's AX tree while the mouse is still down, without blocking AppKit.
    func prepare(pid: pid_t, bundleID: String) -> CGRect? {
        guard !Task.isCancelled, AXIsProcessTrusted() else { return nil }
        if shouldEnableManualAccessibility(bundleID: bundleID), wokenElectronPIDs.insert(pid).inserted {
            enableManualAccessibility(for: pid)
        }
        return frontmostWindowFrame(for: pid)
    }

    func extractSelection(pid: pid_t, mouseLocationAppKit: CGPoint) async -> AXExtractionResult? {
        guard !Task.isCancelled, AXIsProcessTrusted() else { return nil }
        if let result = readFocusedSelection(pid: pid, mouseLocationAppKit: mouseLocationAppKit) {
            return result
        }
        if wokenElectronPIDs.insert(pid).inserted {
            enableManualAccessibility(for: pid)
        }
        // Only a miss pays for a retry while the host publishes its selection.
        for delay in [6, 12] {
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return nil }
            if let result = readFocusedSelection(pid: pid, mouseLocationAppKit: mouseLocationAppKit) {
                return result
            }
        }
        return nil
    }

    private func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        return app
    }

    /// Returns the frontmost window frame (Quartz coordinates) for drag-window/resize false-positive detection.
    func frontmostWindowFrame(for pid: pid_t) -> CGRect? {
        guard AXIsProcessTrusted() else { return nil }
        let appElement = application(pid)

        var windowRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowRef)
        guard status == .success, let windowElement = windowRef else { return nil }
        let axWindow = windowElement as! AXUIElement

        guard
            let origin = copyCGPointAttribute(axWindow, attribute: kAXPositionAttribute as CFString),
            let size = copyCGSizeAttribute(axWindow, attribute: kAXSizeAttribute as CFString)
        else {
            return nil
        }

        return CGRect(origin: origin, size: size)
    }

    /// Language-independent check for whether the app's `⌘C` (Copy) menu item is currently enabled.
    /// Returns `true` if enabled, `false` if explicitly disabled (nothing selected), or `nil` if indeterminate.
    func isCopyMenuItemEnabled(for pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let appElement = application(pid)

        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBarRaw = menuBarRef else {
            return nil
        }
        let menuBar = menuBarRaw as! AXUIElement

        var menuBarItemsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &menuBarItemsRef) == .success,
              let menuBarItems = menuBarItemsRef as? [AXUIElement] else {
            return nil
        }

        // Inspect top-level menus (usually Edit is index 2, but scan first 5 menus safely).
        for menuBarItem in menuBarItems.prefix(6) {
            var submenusRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(menuBarItem, kAXChildrenAttribute as CFString, &submenusRef) == .success,
                  let submenus = submenusRef as? [AXUIElement],
                  let menu = submenus.first else {
                continue
            }

            var itemsRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &itemsRef) == .success,
                  let items = itemsRef as? [AXUIElement] else {
                continue
            }

            for item in items {
                guard !Task.isCancelled else { return nil }
                var cmdCharRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(item, kAXMenuItemCmdCharAttribute as CFString, &cmdCharRef) == .success,
                      let cmdChar = cmdCharRef as? String,
                      cmdChar.uppercased() == "C" else {
                    continue
                }

                // Modifiers bitmask: 0 means plain Command (⌘C), without Shift/Option/Control.
                var modifiersRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(item, kAXMenuItemCmdModifiersAttribute as CFString, &modifiersRef) == .success,
                   let modifiers = modifiersRef as? Int,
                   modifiers != 0 {
                    continue
                }

                var enabledRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabledRef) == .success,
                   let enabled = enabledRef as? Bool {
                    return enabled
                }
            }
        }

        return nil
    }

    // MARK: - Private Helpers

    private func readFocusedSelection(pid: pid_t, mouseLocationAppKit: CGPoint) -> AXExtractionResult? {
        if let focused = copyFocusedElement(from: application(pid)),
           let result = extractFromElement(focused, mouseLocationAppKit: mouseLocationAppKit) {
            return result
        }
        guard !Task.isCancelled else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.12)
        let quartzPoint = Self.appKitToQuartzPoint(mouseLocationAppKit)
        var hitElement: AXUIElement?
        var hitPID: pid_t = 0
        guard AXUIElementCopyElementAtPosition(systemWide, Float(quartzPoint.x), Float(quartzPoint.y), &hitElement) == .success,
              let element = hitElement, AXUIElementGetPid(element, &hitPID) == .success, hitPID == pid else { return nil }
        return extractFromElement(element, mouseLocationAppKit: mouseLocationAppKit)
    }

    private func copyFocusedElement(from root: AXUIElement) -> AXUIElement? {
        var focusedRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(root, kAXFocusedUIElementAttribute as CFString, &focusedRef)
        guard status == .success, let focusedRaw = focusedRef else { return nil }
        return (focusedRaw as! AXUIElement)
    }

    private func extractFromElement(_ element: AXUIElement, mouseLocationAppKit: CGPoint) -> AXExtractionResult? {
        guard let text = readSelectedText(from: element),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let bounds = readSelectionBoundsAppKit(from: element, mouseLocationAppKit: mouseLocationAppKit)
        return AXExtractionResult(text: text, bounds: bounds)
    }

    private func readSelectedText(from element: AXUIElement) -> String? {
        // Strategy 1: Direct AXSelectedText attribute.
        var selectedTextRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selectedTextRef) == .success,
           let text = selectedTextRef as? String,
           !text.isEmpty {
            return text
        }

        // WebKit exposes opaque text markers instead of integer ranges for web content.
        for (attribute, parameter) in [
            (kAXSelectedTextRangeAttribute, kAXStringForRangeParameterizedAttribute),
            ("AXSelectedTextMarkerRange", "AXStringForTextMarkerRange")
        ] {
            var range: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &range) == .success,
                  let range else { continue }
            var result: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(element, parameter as CFString, range, &result) == .success,
               let text = result as? String, !text.isEmpty {
                return text
            }
        }

        return nil
    }

    private func readSelectionBoundsAppKit(from element: AXUIElement, mouseLocationAppKit: CGPoint) -> CGRect? {
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let rangeValue = rangeRef else {
            return nil
        }

        var boundsRef: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsRef
        )
        guard status == .success, let boundsRaw = boundsRef else {
            return nil
        }

        let axVal = boundsRaw as! AXValue
        var quartzRect = CGRect.zero
        guard AXValueGetType(axVal) == .cgRect,
              AXValueGetValue(axVal, .cgRect, &quartzRect) else {
            return nil
        }

        guard quartzRect.width > 0.5, quartzRect.height > 0.5,
              quartzRect.origin.x.isFinite, quartzRect.origin.y.isFinite else {
            return nil
        }

        let cocoaRect = Self.quartzToAppKitRect(quartzRect)

        let dx = max(cocoaRect.minX - mouseLocationAppKit.x, 0, mouseLocationAppKit.x - cocoaRect.maxX)
        let dy = max(cocoaRect.minY - mouseLocationAppKit.y, 0, mouseLocationAppKit.y - cocoaRect.maxY)
        if hypot(dx, dy) > 650 {
            return nil
        }

        return cocoaRect
    }

    private func shouldEnableManualAccessibility(bundleID: String) -> Bool {
        guard !bundleID.isEmpty else { return false }
        return Self.manualAccessibilityBundleHints.contains { hint in
            bundleID == hint || bundleID.hasPrefix(hint)
        }
    }

    private func enableManualAccessibility(for pid: pid_t) {
        let appElement = application(pid)
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    private func copyCGPointAttribute(_ element: AXUIElement, attribute: CFString) -> CGPoint? {
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &valueRef) == .success,
              let raw = valueRef else {
            return nil
        }
        let axValue = raw as! AXValue
        var point = CGPoint.zero
        guard AXValueGetType(axValue) == .cgPoint,
              AXValueGetValue(axValue, .cgPoint, &point) else {
            return nil
        }
        return point
    }

    private func copyCGSizeAttribute(_ element: AXUIElement, attribute: CFString) -> CGSize? {
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &valueRef) == .success,
              let raw = valueRef else {
            return nil
        }
        let axValue = raw as! AXValue
        var size = CGSize.zero
        guard AXValueGetType(axValue) == .cgSize,
              AXValueGetValue(axValue, .cgSize, &size) else {
            return nil
        }
        return size
    }

    // MARK: - Coordinate Conversion

    /// Converts Quartz screen rect (origin top-left of primary screen) to AppKit screen rect (origin bottom-left of primary screen).
    static func quartzToAppKitRect(_ quartzRect: CGRect, primaryScreenHeight: CGFloat? = nil) -> CGRect {
        let height = primaryScreenHeight ?? CGDisplayBounds(CGMainDisplayID()).height
        let cocoaY = height - quartzRect.origin.y - quartzRect.size.height
        return CGRect(x: quartzRect.origin.x, y: cocoaY, width: quartzRect.width, height: quartzRect.height)
    }

    /// Converts AppKit screen point (bottom-left origin) to Quartz screen point (top-left origin).
    static func appKitToQuartzPoint(_ appKitPoint: CGPoint, primaryScreenHeight: CGFloat? = nil) -> CGPoint {
        let height = primaryScreenHeight ?? CGDisplayBounds(CGMainDisplayID()).height
        return CGPoint(x: appKitPoint.x, y: height - appKitPoint.y)
    }
}
