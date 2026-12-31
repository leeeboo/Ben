import AppKit
import Foundation

enum DismissReason: Sendable {
    case outsideClick
    case scrollWheel
    case keyPress(isEscape: Bool)
    case appSwitched
}

/// Global mouse/keyboard selection gesture state machine.
/// Detects genuine text selections (drag, double-click, triple-click) while filtering out
/// window moves/resizes, menu bar clicks, modifier drags, and blacklisted apps.
@MainActor
final class SelectionMonitor {
    var onSelectionDetected: ((SelectionContext) -> Void)?
    var onDismissRequested: ((DismissReason) -> Void)?

    /// Provides the frame of Ben's own floating panel so clicks inside it are never treated as outside clicks.
    var isPointInsideOverlay: ((CGPoint) -> Bool)?

    /// Returns whether clipboard fallback is enabled in user preferences.
    var isPasteboardFallbackEnabled: (() -> Bool)?

    /// Returns whether the given bundle ID is excluded by user preferences.
    var isBundleExcluded: ((String?) -> Bool)?

    private let axExtractor = AXTextExtractor()
    private let pasteboardFallback = PasteboardFallback()

    private var globalMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var workspaceObserver: NSObjectProtocol?

    private var isMonitoring = false
    private var mouseDownPoint: CGPoint?
    private var mouseDownTime: TimeInterval = 0
    private var mouseDownFrontPID: pid_t?
    private var mouseDownWindowFrame: Task<CGRect?, Never>?
    private var mouseDownInsideOverlay = false
    private var maxDragDistance: CGFloat = 0

    private var pendingExtractionTask: Task<Void, Never>?

    private let minDragDistance: CGFloat = 8.0
    private let maxDragDuration: TimeInterval = 12.0

    func start() {
        guard !isMonitoring else {
            refreshKeyMonitor()
            return
        }
        isMonitoring = true

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .scrollWheel]
        ) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleGlobalMouseEvent(event)
            }
        }

        refreshKeyMonitor()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor [weak self] in
                    self?.handleKeyDown(isEscape: true)
                }
            }
            return event
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            Task { @MainActor [weak self] in
                // Ignore activating ourselves (e.g. clicking Settings or Pin interaction).
                if bundleID == Bundle.main.bundleIdentifier { return }
                self?.refreshKeyMonitor()
                self?.pendingExtractionTask?.cancel()
                self?.onDismissRequested?(.appSwitched)
            }
        }
    }

    // AppKit can return a monitor token before permission is granted without
    // delivering any keys. Install only after consent, including mid-session grants.
    private func refreshKeyMonitor() {
        guard isMonitoring, globalKeyMonitor == nil, AccessibilityPermission.isTrusted else { return }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard !PasteboardFallback.isSyntheticCopy(event) else { return }
            let isEscape = event.keyCode == 53
            Task { @MainActor [weak self] in
                self?.handleKeyDown(isEscape: isEscape)
            }
        }
    }

    func stop() {
        guard isMonitoring else { return }
        isMonitoring = false
        pendingExtractionTask?.cancel()
        pendingExtractionTask = nil
        resetGestureState()

        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
            self.workspaceObserver = nil
        }
    }

    deinit {
        // Monitors are cleaned up explicitly via stop() on app termination.
    }

    // MARK: - Event Handling

    private func handleGlobalMouseEvent(_ event: NSEvent) {
        guard isMonitoring else { return }
        let location = event.cgEvent.map {
            AXTextExtractor.quartzToAppKitRect(CGRect(origin: $0.location, size: .zero)).origin
        } ?? NSEvent.mouseLocation

        switch event.type {
        case .leftMouseDown:
            pendingExtractionTask?.cancel()

            let insideOverlay = isPointInsideOverlay?(location) ?? false
            mouseDownInsideOverlay = insideOverlay
            if insideOverlay {
                resetGestureState()
                return
            }

            // Clicking outside our overlay dismisses any unpinned popup immediately.
            onDismissRequested?(.outsideClick)

            // Ignore menu bar clicks.
            if isInMenuBar(location) {
                resetGestureState()
                return
            }

            mouseDownPoint = location
            mouseDownTime = event.timestamp
            maxDragDistance = 0

            guard let frontApp = NSWorkspace.shared.frontmostApplication,
                  frontApp.bundleIdentifier != Bundle.main.bundleIdentifier,
                  isBundleExcluded?(frontApp.bundleIdentifier) != true else {
                resetGestureState()
                return
            }
            let pid = frontApp.processIdentifier
            let bundleID = frontApp.bundleIdentifier ?? ""
            mouseDownFrontPID = pid
            mouseDownWindowFrame = Task { [axExtractor] in
                await axExtractor.prepare(pid: pid, bundleID: bundleID)
            }

        case .leftMouseDragged:
            guard !mouseDownInsideOverlay, let start = mouseDownPoint else { return }
            let dist = hypot(location.x - start.x, location.y - start.y)
            if dist > maxDragDistance {
                maxDragDistance = dist
            }

        case .leftMouseUp:
            defer { resetGestureState() }

            if mouseDownInsideOverlay || (isPointInsideOverlay?(location) ?? false) {
                return
            }
            guard let start = mouseDownPoint else { return }

            // Ignore drags/clicks with Cmd / Ctrl / Option modifiers (multi-select, drag-copy, etc.).
            let disallowedModifiers: NSEvent.ModifierFlags = [.command, .control, .option]
            if !event.modifierFlags.intersection(disallowedModifiers).isEmpty {
                return
            }

            let clickCount = event.clickCount
            let isDoubleOrTripleClick = (clickCount == 2 || clickCount == 3)
            let dragDuration = event.timestamp - mouseDownTime
            let isDragSelection = maxDragDistance >= minDragDistance && dragDuration <= maxDragDuration

            guard isDragSelection || isDoubleOrTripleClick else {
                return
            }

            guard let frontApp = NSWorkspace.shared.frontmostApplication,
                  frontApp.processIdentifier == mouseDownFrontPID,
                  isBundleExcluded?(frontApp.bundleIdentifier) != true else { return }

            // PopClip-style mouse anchor & side heuristic:
            // Anchor to the release event even if the pointer moves during extraction.
            // Flip below the cursor when dragging downward by > 20pt (AppKit +Y is up).
            let preferredSide: PreferredPopupSide
            if isDragSelection && (location.y - start.y) < -20.0 {
                preferredSide = .below
            } else {
                preferredSide = .above
            }

            refreshKeyMonitor()
            let preparation = mouseDownWindowFrame
            mouseDownWindowFrame = nil
            scheduleExtraction(
                frontApp: frontApp,
                mouseUpLocation: location,
                preferredSide: preferredSide,
                preparation: preparation,
                checkWindowFrame: isDragSelection
            )

        case .rightMouseDown:
            pendingExtractionTask?.cancel()
            if !(isPointInsideOverlay?(location) ?? false) {
                onDismissRequested?(.outsideClick)
            }

        case .scrollWheel:
            if !(isPointInsideOverlay?(location) ?? false) {
                pendingExtractionTask?.cancel()
                onDismissRequested?(.scrollWheel)
            }

        default:
            break
        }
    }

    private func handleKeyDown(isEscape: Bool) {
        pendingExtractionTask?.cancel()
        onDismissRequested?(.keyPress(isEscape: isEscape))
    }

    private func scheduleExtraction(
        frontApp: NSRunningApplication,
        mouseUpLocation: CGPoint,
        preferredSide: PreferredPopupSide,
        preparation: Task<CGRect?, Never>?,
        checkWindowFrame: Bool
    ) {
        pendingExtractionTask?.cancel()
        pendingExtractionTask = Task { [weak self] in
            guard let self else { return }
            let pid = frontApp.processIdentifier
            @MainActor func stillCurrent() -> Bool {
                !Task.isCancelled && self.isMonitoring &&
                    NSWorkspace.shared.frontmostApplication?.processIdentifier == pid &&
                    self.isBundleExcluded?(frontApp.bundleIdentifier) != true
            }
            let initialFrame = await preparation?.value
            guard stillCurrent() else { return }
            if checkWindowFrame, let initialFrame,
               let current = await self.axExtractor.frontmostWindowFrame(for: pid),
               !self.framesApproximatelyEqual(initialFrame, current) { return }

            if let axResult = await self.axExtractor.extractSelection(pid: pid, mouseLocationAppKit: mouseUpLocation) {
                guard stillCurrent() else { return }
                let context = SelectionContext(
                    text: axResult.text,
                    selectionBounds: axResult.bounds,
                    anchorPoint: mouseUpLocation,
                    preferredSide: preferredSide,
                    sourceBundleIdentifier: frontApp.bundleIdentifier,
                    sourceAppName: frontApp.localizedName,
                    extractionMethod: .accessibility
                )
                if !context.isEmpty {
                    self.onSelectionDetected?(context)
                }
                return
            }

            // Layer 2: Controlled Cmd+C clipboard fallback (when enabled)
            guard self.isPasteboardFallbackEnabled?() ?? true else { return }
            guard stillCurrent() else { return }

            if let fallbackText = await self.pasteboardFallback.extractSelection(
                frontmostApp: frontApp,
                axExtractor: self.axExtractor
            ) {
                guard stillCurrent() else { return }
                let context = SelectionContext(
                    text: fallbackText,
                    selectionBounds: nil,
                    anchorPoint: mouseUpLocation,
                    preferredSide: preferredSide,
                    sourceBundleIdentifier: frontApp.bundleIdentifier,
                    sourceAppName: frontApp.localizedName,
                    extractionMethod: .pasteboardFallback
                )
                if !context.isEmpty {
                    self.onSelectionDetected?(context)
                }
            }
        }
    }

    private func resetGestureState() {
        mouseDownPoint = nil
        mouseDownTime = 0
        mouseDownFrontPID = nil
        mouseDownWindowFrame?.cancel()
        mouseDownWindowFrame = nil
        mouseDownInsideOverlay = false
        maxDragDistance = 0
    }

    private func isInMenuBar(_ point: CGPoint) -> Bool {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else {
            return false
        }
        return point.y > screen.visibleFrame.maxY
    }

    private func framesApproximatelyEqual(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) < 1.5 &&
        abs(lhs.origin.y - rhs.origin.y) < 1.5 &&
        abs(lhs.size.width - rhs.size.width) < 1.5 &&
        abs(lhs.size.height - rhs.size.height) < 1.5
    }
}
