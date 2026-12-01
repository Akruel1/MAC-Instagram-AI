import SwiftUI

public enum StudioColor {
    public enum Semantic: Sendable {
        case bgBase, bgContent, bgElevated, bgSidebar
        case fillHover, fillPressed, fillSelected, fillSubtle
        case textPrimary, textSecondary, textTertiary
        case border, divider, borderControl, focusOutline
        case accent, accentMuted, accentAction, onAccentAction, information, success, warning, danger
        case chartPrimary, chartSecondary, chartGrid, chartAxis
        case glassEmphasis, glassHighlight, workspaceGlow
    }

    public static func resolved(_ name: Semantic, scheme: ColorScheme) -> Color {
        resolved(name, scheme: scheme, contrast: .standard)
    }

    public static func resolved(
        _ name: Semantic,
        scheme: ColorScheme,
        contrast: ColorSchemeContrast
    ) -> Color {
        let increased = contrast == .increased
        let values: (light: UInt32, dark: UInt32)
        switch name {
        case .bgBase: values = (0xF0F1F7, 0x13141C)
        case .bgContent: values = (0xF6F7FC, 0x191B25)
        case .bgElevated: values = (0xFFFFFF, 0x222431)
        case .bgSidebar: values = (0xEFF1F9, 0x151720)
        case .fillHover: values = (0xE7EAF6, 0x2B2D40)
        case .fillPressed: values = (0xD7DDF7, 0x373953)
        case .fillSelected, .accentMuted: values = (0xE5E8FC, 0x303350)
        case .fillSubtle: values = (0xEEF0F7, 0x2A2D3B)
        case .textPrimary: values = (0x1E2339, 0xF2F3FA)
        case .textSecondary: values = (0x46506D, 0xBDC2D8)
        case .textTertiary, .chartAxis:
            values = increased ? (0x3B4561, 0xD1D5E9) : (0x59637E, 0xA6AEC8)
        case .border, .divider:
            values = increased ? (0x737B96, 0x8B92AD) : (0xD9DEEE, 0x3B4056)
        case .chartGrid:
            values = increased ? (0x737B96, 0x8B92AD) : (0xE3E6F0, 0x363A4C)
        case .glassEmphasis: values = (0xEEF0FF, 0x282B46)
        case .glassHighlight: values = (0xFFFFFF, 0x555B79)
        case .workspaceGlow: values = (0xE3E8FF, 0x262845)
        case .borderControl:
            values = increased ? (0x474F6F, 0xBEC4DE) : (0x717B9B, 0x8993B3)
        case .focusOutline: values = (0x4944B4, 0xB4B9FF)
        case .accent, .chartPrimary:
            values = increased ? (0x353197, 0xC6C7FF) : (0x4D46BC, 0xA6ABFF)
        case .accentAction:
            values = increased ? (0x353197, 0xC6C7FF) : (0x514AC7, 0x9DA5FF)
        case .onAccentAction: values = (0xFFFFFF, 0x171932)
        case .information, .chartSecondary: values = (0x296981, 0x82C9DF)
        case .success: values = (0x166335, 0x82D7A2)
        case .warning: values = (0x795000, 0xF5C16B)
        case .danger: values = (0x9B2C28, 0xFFA49F)
        }
        let hex = scheme == .dark ? values.dark : values.light
        return Color(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

public struct StudioPalette {
    public let scheme: ColorScheme
    public let contrast: ColorSchemeContrast

    public init(scheme: ColorScheme) {
        self.init(scheme: scheme, contrast: .standard)
    }

    public init(scheme: ColorScheme, contrast: ColorSchemeContrast) {
        self.scheme = scheme
        self.contrast = contrast
    }

    public var bgBase: Color { color(.bgBase) }
    public var bgContent: Color { color(.bgContent) }
    public var bgElevated: Color { color(.bgElevated) }
    public var bgSidebar: Color { color(.bgSidebar) }
    public var fillHover: Color { color(.fillHover) }
    public var fillPressed: Color { color(.fillPressed) }
    public var fillSelected: Color { color(.fillSelected) }
    public var fillSubtle: Color { color(.fillSubtle) }
    public var textPrimary: Color { color(.textPrimary) }
    public var textSecondary: Color { color(.textSecondary) }
    public var textTertiary: Color { color(.textTertiary) }
    public var border: Color { color(.border) }
    public var divider: Color { color(.divider) }
    public var borderControl: Color { color(.borderControl) }
    public var focusOutline: Color { color(.focusOutline) }
    public var focusOutlineWidth: CGFloat { contrast == .increased ? 3 : 2 }
    public var accent: Color { color(.accent) }
    public var accentMuted: Color { color(.accentMuted) }
    public var accentAction: Color { color(.accentAction) }
    public var onAccentAction: Color { color(.onAccentAction) }
    public var information: Color { color(.information) }
    public var success: Color { color(.success) }
    public var warning: Color { color(.warning) }
    public var danger: Color { color(.danger) }
    public var chartPrimary: Color { color(.chartPrimary) }
    public var chartSecondary: Color { color(.chartSecondary) }
    public var chartGrid: Color { color(.chartGrid) }
    public var chartAxis: Color { color(.chartAxis) }
    var glassHighlight: Color { color(.glassHighlight) }
    var workspaceGlow: Color { color(.workspaceGlow) }

    private func color(_ semantic: StudioColor.Semantic) -> Color {
        StudioColor.resolved(semantic, scheme: scheme, contrast: contrast)
    }
}

private struct StudioPaletteKey: EnvironmentKey {
    static let defaultValue = StudioPalette(scheme: .dark)
}

public extension EnvironmentValues {
    var studioPalette: StudioPalette {
        get { self[StudioPaletteKey.self] }
        set { self[StudioPaletteKey.self] = newValue }
    }
}

public struct StudioPaletteInjector: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    public func body(content: Content) -> some View {
        content.environment(\.studioPalette, StudioPalette(scheme: colorScheme, contrast: colorSchemeContrast))
    }
}

public extension View {
    func studioPaletteEnvironment() -> some View {
        modifier(StudioPaletteInjector())
    }
}
