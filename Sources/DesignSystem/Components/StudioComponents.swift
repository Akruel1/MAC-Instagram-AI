import SwiftUI

public struct StudioSidebarItem: View {
    public let title: String
    public let systemImage: String
    public let isSelected: Bool
    public let isEnabled: Bool
    public let disabledBadge: String
    public let action: () -> Void

    @Environment(\.studioPalette) private var palette
    @FocusState private var focused: Bool

    public init(
        title: String,
        systemImage: String,
        isSelected: Bool,
        isEnabled: Bool = true,
        disabledBadge: String = "Coming soon",
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.isEnabled = isEnabled
        self.disabledBadge = disabledBadge
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: StudioSpace.iconGap) {
                Image(systemName: systemImage)
                    .font(StudioType.callout)
                    .foregroundStyle(isSelected ? palette.accent : palette.textSecondary)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                Text(title)
                    .font(isSelected ? StudioType.body.weight(.semibold) : StudioType.body)
                    .layoutPriority(1)
                    .foregroundStyle(isSelected ? palette.accent : palette.textSecondary)
                Spacer(minLength: 0)
                if !isEnabled {
                    Text(disabledBadge)
                        .font(StudioType.captionEmphasis)
                        .foregroundStyle(palette.textTertiary)
                        .fixedSize()
                        .padding(.horizontal, StudioSpace.xxs)
                        .padding(.vertical, StudioSpace.xxs)
                        .background(palette.fillSubtle, in: Capsule())
                }
            }
            .padding(.leading, StudioSpace.sm)
            .padding(.trailing, isEnabled ? StudioSpace.sm : StudioSpace.xxs)
            .padding(.vertical, StudioSpace.xxs)
            .frame(minHeight: StudioSpace.navigationRowMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(StudioSidebarButtonStyle(isSelected: isSelected))
        .focused($focused)
        .overlay {
            if focused {
                let lineWidth = palette.focusOutlineWidth
                let outset = StudioSpace.focusGap + lineWidth
                RoundedRectangle(cornerRadius: StudioRadius.control + outset)
                    .strokeBorder(palette.focusOutline, lineWidth: lineWidth)
                    .padding(-outset)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .zIndex(focused ? 1 : 0)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel(title)
        .accessibilityValue(isEnabled ? "" : disabledBadge)
        // Coming soon opens a notice through the same action as the other items.
        .accessibilityHint(isEnabled ? "" : "Opens a short notice about availability")
    }
}

private struct StudioSidebarButtonStyle: ButtonStyle {
    let isSelected: Bool

    @Environment(\.studioPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                let shape = RoundedRectangle(cornerRadius: StudioRadius.control)
                shape
                    .fill(background(isPressed: configuration.isPressed))
                    .overlay {
                        shape.strokeBorder(isSelected ? palette.border : Color.clear, lineWidth: StudioSpace.borderWidth)
                    }
                    .animation(StudioMotion.reduced(reduceMotion, StudioMotion.press), value: configuration.isPressed)
                    .animation(StudioMotion.reduced(reduceMotion, StudioMotion.hover), value: hovering)
                    .animation(StudioMotion.reduced(reduceMotion, StudioMotion.selection), value: isSelected)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule()
                        .fill(palette.accent)
                        .frame(width: StudioSpace.selectionMarkerWidth, height: 14)
                        .padding(.leading, StudioSpace.xxs)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onHover { hovering = $0 }
    }

    private func background(isPressed: Bool) -> Color {
        if isPressed { return palette.fillPressed }
        if hovering { return palette.fillHover }
        if isSelected { return palette.fillSelected }
        return .clear
    }
}

public struct StudioStatusPill: View {
    public enum Kind { case neutral, success, warning, danger, accent }

    public let text: String
    public let kind: Kind

    @Environment(\.studioPalette) private var palette

    public init(_ text: String, kind: Kind = .neutral) {
        self.text = text
        self.kind = kind
    }

    public var body: some View {
        StudioStatusLabel(text: text, kind: kind)
            .padding(.horizontal, StudioSpace.xs)
            .padding(.vertical, StudioSpace.xxs)
            .background(kind == .accent ? palette.accentMuted : palette.fillSubtle, in: Capsule())
    }
}

public struct StudioInlineStatus: View {
    public let label: String
    public let ok: Bool

    private let text: String
    private let kind: StudioStatusPill.Kind

    public init(_ label: String, ok: Bool) {
        self.label = label
        self.ok = ok
        self.text = "\(label) \(ok ? "available" : "unavailable")"
        self.kind = ok ? .success : .neutral
    }

    public init(_ label: String, kind: StudioStatusPill.Kind) {
        self.label = label
        self.ok = kind == .success
        self.text = label
        self.kind = kind
    }

    public var body: some View {
        StudioStatusLabel(text: text, kind: kind)
    }
}

private struct StudioStatusLabel: View {
    let text: String
    let kind: StudioStatusPill.Kind

    @Environment(\.studioPalette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: StudioSpace.xxs) {
            Image(systemName: symbol)
                .accessibilityHidden(true)
            Text(text)
        }
        .font(StudioType.captionEmphasis)
        .foregroundStyle(foreground)
    }

    private var symbol: String {
        switch kind {
        case .neutral: return "info.circle"
        case .accent: return "sparkles"
        case .success: return "checkmark.circle"
        case .warning: return "exclamationmark.triangle"
        case .danger: return "xmark.octagon"
        }
    }

    private var foreground: Color {
        switch kind {
        case .neutral: return palette.textSecondary
        case .accent: return palette.accent
        case .success: return palette.success
        case .warning: return palette.warning
        case .danger: return palette.danger
        }
    }
}

public struct StudioProgressBar: View {
    public let progress: Double

    private let label: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.studioPalette) private var palette

    public init(progress: Double) {
        self.init(progress: progress, label: "Progress")
    }

    public init(progress: Double, label: String) {
        self.progress = progress
        self.label = label
    }

    public var body: some View {
        let value = progress.isNaN ? 0 : min(1, max(0, progress))
        ProgressView(value: value)
            .progressViewStyle(.linear)
            .tint(palette.accent)
            .animation(StudioMotion.reduced(reduceMotion, StudioMotion.loading), value: value)
            .accessibilityLabel(label)
            .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
    }
}

public struct StudioSectionLabel: View {
    public let title: String

    @Environment(\.studioPalette) private var palette

    public init(_ title: String) {
        self.title = title
    }

    public var body: some View {
        Text(title)
            .font(StudioType.sectionLabel)
            .tracking(0.8)
            .textCase(.uppercase)
            .foregroundStyle(palette.textTertiary)
            .accessibilityAddTraits(.isHeader)
    }
}

public struct StudioToolbarButton: View {
    public let title: String
    public let systemImage: String?
    public let isPrimary: Bool
    public let isEnabled: Bool
    public let action: () -> Void

    @Environment(\.studioPalette) private var palette
    @FocusState private var focused: Bool

    public init(
        _ title: String,
        systemImage: String? = nil,
        isPrimary: Bool = false,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isPrimary = isPrimary
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        Group {
            if isPrimary {
                button
                    .buttonStyle(StudioPrimaryButtonStyle())
                    .focused($focused)
                    .overlay {
                        if focused {
                            RoundedRectangle(cornerRadius: StudioRadius.control + StudioSpace.focusGap)
                                .strokeBorder(palette.focusOutline, lineWidth: palette.focusOutlineWidth)
                                .padding(-StudioSpace.focusGap - palette.focusOutlineWidth)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
            } else {
                button.buttonStyle(.bordered)
            }
        }
        .disabled(!isEnabled)
    }

    private var button: some View {
        Button(action: action) {
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
    }
}

private struct StudioPrimaryButtonStyle: ButtonStyle {
    @Environment(\.studioPalette) private var palette
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(StudioType.callout)
            .foregroundStyle(enabled ? palette.onAccentAction : palette.textTertiary)
            .padding(.horizontal, StudioSpace.sm)
            .padding(.vertical, StudioSpace.xxs)
            .frame(minHeight: StudioSpace.iconButtonMinSize)
            .background(enabled ? palette.accentAction : palette.fillSubtle, in: RoundedRectangle(cornerRadius: StudioRadius.control))
            .opacity(configuration.isPressed ? 0.78 : hovering && enabled ? 0.92 : 1)
            .animation(StudioMotion.reduced(reduceMotion, StudioMotion.press), value: configuration.isPressed)
            .animation(StudioMotion.reduced(reduceMotion, StudioMotion.hover), value: hovering)
            .onHover { hovering = $0 }
    }
}
