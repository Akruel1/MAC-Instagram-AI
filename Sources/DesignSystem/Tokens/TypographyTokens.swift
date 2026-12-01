import SwiftUI

public enum StudioType {
    public static let display = Font.system(size: 28, weight: .semibold, design: .default)
    public static let workspaceTitle = Font.system(size: 29, weight: .semibold, design: .default)
    public static let title = Font.system(size: 20, weight: .semibold, design: .default)
    public static let headline = Font.system(size: 15, weight: .semibold, design: .default)
    public static let body = Font.system(size: 13, weight: .regular, design: .default)
    public static let callout = Font.system(size: 12, weight: .medium, design: .default)
    public static let caption = Font.system(size: 11, weight: .regular, design: .default)
    public static let captionEmphasis = Font.system(size: 11, weight: .medium, design: .default)
    public static let metric = Font.system(size: 22, weight: .semibold).monospacedDigit()
    public static let kpi = Font.system(size: 31, weight: .semibold, design: .default).monospacedDigit()
    public static let sectionLabel = Font.system(size: 11, weight: .semibold)
    public static let timecode = Font.system(size: 12, weight: .medium, design: .monospaced).monospacedDigit()
    public static let mono = Font.system(size: 11, weight: .regular, design: .monospaced)

    public static let cardTitle = headline
    public static let secondaryBody = body
    public static let metricLabel = callout
}
