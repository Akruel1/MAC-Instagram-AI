import SwiftUI

public enum StudioGlassRole: Sendable {
    case panel
    case emphasized
    case sidebar

    fileprivate var tint: StudioColor.Semantic {
        switch self {
        case .panel: .bgElevated
        case .emphasized: .glassEmphasis
        case .sidebar: .bgSidebar
        }
    }

    fileprivate var material: Material {
        switch self {
        case .panel, .sidebar: .thin
        case .emphasized: .regular
        }
    }
}

public extension View {
    func studioGlassSurface(
        _ role: StudioGlassRole = .panel,
        cornerRadius: CGFloat = StudioRadius.panel
    ) -> some View {
        background {
            StudioGlassBackground(role: role, cornerRadius: cornerRadius)
        }
    }

    func studioWorkspaceBackground() -> some View {
        background {
            StudioWorkspaceBackground()
        }
    }
}

private struct StudioGlassBackground: View {
    let role: StudioGlassRole
    let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        let palette = StudioPalette(scheme: scheme, contrast: contrast)
        let tint = StudioColor.resolved(role.tint, scheme: scheme, contrast: contrast)
        let opaque = reduceTransparency || contrast == .increased
        ZStack {
            if opaque {
                shape.fill(tint)
            } else {
                shape.fill(role.material)
                shape.fill(
                    LinearGradient(
                        colors: [tint.opacity(0.82), tint.opacity(0.55)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            if cornerRadius > 0 {
                shape.strokeBorder(
                    opaque ? AnyShapeStyle(palette.border) : AnyShapeStyle(
                        LinearGradient(
                            colors: [palette.glassHighlight, palette.border],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    ),
                    lineWidth: StudioSpace.borderWidth
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct StudioWorkspaceBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let palette = StudioPalette(scheme: scheme, contrast: contrast)
        ZStack {
            palette.bgBase
            if !reduceTransparency && contrast != .increased {
                RadialGradient(
                    colors: [palette.workspaceGlow, palette.bgBase],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: 680
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
