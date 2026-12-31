import Foundation
import COpenCC

/// Serialize access to OpenCC's converters and process-wide C error state.
/// Opening the dictionary and converting long selections never block AppKit.
actor ChineseConverter {
    static let shared = ChineseConverter()
    private var converters: [ChineseScript: Converter] = [:]

    enum Failure: LocalizedError {
        case resources, conversion

        var errorDescription: String? {
            switch self {
            case .resources: "未能加载 OpenCC 词典，请检查 Ben 的应用包。"
            case .conversion: "简繁转换失败，请重试。"
            }
        }
    }

    private final class Converter {
        let handle: opencc_t

        init(_ direction: ChineseScript) throws {
            guard let path = Bundle.main.path(forResource: direction.rawValue, ofType: "json", inDirectory: "OpenCC"),
                  let pointer = opencc_open(path), Int(bitPattern: pointer) != -1 else {
                throw Failure.resources
            }
            handle = pointer
        }

        deinit { opencc_close(handle) }

        func convert(_ input: String) throws -> String {
            guard !input.isEmpty else { return "" }
            guard let output = opencc_convert_utf8(handle, input, input.utf8.count) else {
                throw Failure.conversion
            }
            defer { opencc_convert_utf8_free(output) }
            guard let result = String(validatingCString: output) else { throw Failure.conversion }
            return result
        }
    }

    func convert(_ text: String, to direction: ChineseScript) throws -> String {
        try Task.checkCancellation()
        let converter = try converters[direction] ?? Converter(direction)
        converters[direction] = converter
        // The C API returns a null-terminated string. Preserve any embedded nulls.
        return try text.components(separatedBy: "\0").map(converter.convert).joined(separator: "\0")
    }
}
