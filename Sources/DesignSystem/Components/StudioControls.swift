import SwiftUI

public struct StudioIconButton: View {
    private let title: String
    private let systemImage: String
    private let isEnabled: Bool
    private let action: () -> Void

    public init(
        _ title: String,
        systemImage: String,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(minWidth: StudioSpace.iconButtonMinSize, minHeight: StudioSpace.iconButtonMinSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .disabled(!isEnabled)
        .accessibilityLabel(title)
        .help(title)
    }
}

public struct StudioSectionHeader: View {
    private let title: String
    private let subtitle: String?

    @Environment(\.studioPalette) private var palette

    public init(_ title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xxs) {
            Text(title)
                .font(StudioType.headline)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(StudioType.callout)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }
}

public struct StudioSettingsRow<Content: View>: View {
    private let title: String
    private let subtitle: String?
    private let content: Content

    public init(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    public var body: some View {
        StudioControlRow(title: title, subtitle: subtitle, systemImage: nil, content: content)
            .padding(.vertical, StudioSpace.xs)
    }
}

public struct StudioIntegrationRow<Content: View>: View {
    private let title: String
    private let subtitle: String?
    private let systemImage: String
    private let content: Content

    @Environment(\.studioPalette) private var palette

    public init(
        _ title: String,
        subtitle: String? = nil,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: StudioRadius.panel)
        StudioControlRow(title: title, subtitle: subtitle, systemImage: systemImage, content: content)
            .padding(StudioSpace.sm)
            .background(palette.bgElevated, in: shape)
            .overlay {
                shape.strokeBorder(palette.border, lineWidth: StudioSpace.borderWidth)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

private struct StudioControlRow<Content: View>: View {
    let title: String
    let subtitle: String?
    let systemImage: String?
    let content: Content

    @Environment(\.studioPalette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: StudioSpace.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(StudioType.body)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 16)
                    .accessibilityHidden(true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpace.sm) {
                    description.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    content.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: StudioSpace.xs) {
                    description
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var description: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xxs) {
            Text(title)
                .font(StudioType.body.weight(.medium))
                .foregroundStyle(palette.textPrimary)
            if let subtitle {
                Text(subtitle)
                    .font(StudioType.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }
}

public struct StudioSearchField: View {
    private let prompt: String
    @Binding private var text: String
    @Environment(\.studioPalette) private var palette

    public init(_ prompt: String = "Search", text: Binding<String>) {
        self.prompt = prompt
        self._text = text
    }

    public var body: some View {
        HStack(spacing: StudioSpace.xs) {
            Image(systemName: "magnifyingglass")
                .font(StudioType.callout)
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(prompt)
                .accessibilityAddTraits(.isSearchField)
        }
    }
}

public struct StudioDateRangePicker: View {
    @Binding private var selection: Int

    public init(selection: Binding<Int>) {
        self._selection = selection
    }

    public var body: some View {
        Picker("Date range", selection: $selection) {
            Text("7d").accessibilityLabel("7 days").tag(7)
            Text("14d").accessibilityLabel("14 days").tag(14)
            Text("30d").accessibilityLabel("30 days").tag(30)
        }
        .pickerStyle(.segmented)
    }
}
