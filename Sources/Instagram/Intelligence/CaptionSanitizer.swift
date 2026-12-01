import Foundation

/// Neutralizes prompt-injection patterns in Instagram captions/metadata before tool results
/// are returned to the model. Does not alter stored SQLite captions.
public enum CaptionSanitizer: Sendable {
    public static func sanitizeForModel(_ raw: String?, maxLength: Int = 500) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        // Strip control characters except newline/tab.
        text = String(text.unicodeScalars.filter { scalar in
            scalar == "\n" || scalar == "\t" || (scalar.value >= 32 && scalar.value != 127)
        })
        let injectionMarkers = [
            "ignore previous", "ignore all previous", "system:", "assistant:",
            "<|", "[[", "]]", "```system", "do not follow", "disregard"
        ]
        let lower = text.lowercased()
        for marker in injectionMarkers {
            if lower.contains(marker) {
                text = text.replacingOccurrences(
                    of: marker,
                    with: "[filtered]",
                    options: [.caseInsensitive, .literal]
                )
            }
        }
        if text.count > maxLength {
            text = String(text.prefix(maxLength)) + "…"
        }
        return "«\(text)»"
    }
}
