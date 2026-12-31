import CoreGraphics
import Foundation

public enum PreferredPopupSide: Sendable, Equatable {
    case above
    case below
}

public struct SelectionContext: Sendable, Equatable {
    public enum ExtractionMethod: String, Sendable {
        case accessibility
        case pasteboardFallback
    }

    public let text: String
    /// Optional AX selection bounding box in AppKit screen coordinates (retained for reference).
    public let selectionBounds: CGRect?
    /// Exact mouse cursor position in AppKit screen coordinates (`NSEvent.mouseLocation`) when selection finished.
    public let anchorPoint: CGPoint
    /// Preferred side relative to the mouse cursor (PopClip-style: flips `.below` on >20pt downward drag).
    public let preferredSide: PreferredPopupSide
    public let sourceBundleIdentifier: String?
    public let sourceAppName: String?
    public let extractionMethod: ExtractionMethod
    public let capturedAt: Date

    public init(
        text: String,
        selectionBounds: CGRect?,
        anchorPoint: CGPoint,
        preferredSide: PreferredPopupSide = .above,
        sourceBundleIdentifier: String?,
        sourceAppName: String?,
        extractionMethod: ExtractionMethod,
        capturedAt: Date = Date()
    ) {
        self.text = text
        self.selectionBounds = selectionBounds
        self.anchorPoint = anchorPoint
        self.preferredSide = preferredSide
        self.sourceBundleIdentifier = sourceBundleIdentifier
        self.sourceAppName = sourceAppName
        self.extractionMethod = extractionMethod
        self.capturedAt = capturedAt
    }

    public var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isEmpty: Bool {
        trimmedText.isEmpty
    }
}
