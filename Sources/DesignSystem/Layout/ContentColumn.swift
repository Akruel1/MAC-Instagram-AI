import SwiftUI

/// Keeps primary content readable on large displays without stretching full-bleed.
public struct ContentColumn<Content: View>: View {
    public let maxWidth: CGFloat
    public let horizontalPadding: CGFloat
    @ViewBuilder public let content: () -> Content

    public init(
        maxWidth: CGFloat = 860,
        horizontalPadding: CGFloat = StudioSpace.xl,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.maxWidth = maxWidth
        self.horizontalPadding = horizontalPadding
        self.content = content
    }

    public var body: some View {
        GeometryReader { geometry in
            ScrollView {
                content()
                    .frame(maxWidth: maxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal, min(horizontalPadding, StudioSpace.columnHorizontalPadding(for: geometry.size.width)))
                    .padding(.top, StudioSpace.lg)
                    .padding(.bottom, StudioSpace.xl)
            }
        }
    }
}

public struct WorkspaceHeader: View {
    public let title: String
    public let status: String?
    public let statusColor: Color?

    @Environment(\.studioPalette) private var palette
    private let trailing: AnyView

    public init(
        title: String,
        status: String? = nil,
        statusColor: Color? = nil
    ) {
        self.title = title
        self.status = status
        self.statusColor = statusColor
        self.trailing = AnyView(EmptyView())
    }

    public init<Trailing: View>(
        title: String,
        status: String? = nil,
        statusColor: Color? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.status = status
        self.statusColor = statusColor
        self.trailing = AnyView(trailing())
    }

    public var body: some View {
        HeaderLayout {
            VStack(alignment: .leading) { heading }
            VStack(alignment: .leading) { trailing }
        }
        .padding(.bottom, StudioSpace.lg)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xxs) {
            Text(title)
                .font(StudioType.workspaceTitle)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let status {
                HStack(spacing: StudioSpace.xs) {
                    if let statusColor {
                        Circle().fill(statusColor).frame(width: 7, height: 7)
                            .accessibilityHidden(true)
                    }
                    Text(status)
                        .font(StudioType.callout)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
    }
}

/// Measure the same two children in either arrangement so controls keep their focus.
private struct HeaderLayout: Layout {
    private func fits(_ children: Subviews, width: CGFloat) -> Bool {
        children[0].sizeThatFits(.unspecified).width + StudioSpace.md
            + children[1].sizeThatFits(.unspecified).width <= width
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let title = subviews[0].sizeThatFits(.unspecified)
        let actions = subviews[1].sizeThatFits(.unspecified)
        let width = proposal.width ?? (title.width + StudioSpace.md + actions.width)
        if fits(subviews, width: width) {
            return CGSize(width: width, height: max(title.height, actions.height))
        }
        let constrained = ProposedViewSize(width: width, height: nil)
        return CGSize(width: width, height: subviews[0].sizeThatFits(constrained).height
            + StudioSpace.sm + subviews[1].sizeThatFits(constrained).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        if fits(subviews, width: bounds.width) {
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
        } else {
            let constrained = ProposedViewSize(width: bounds.width, height: nil)
            subviews[0].place(at: bounds.origin, proposal: constrained)
            let y = bounds.minY + subviews[0].sizeThatFits(constrained).height + StudioSpace.sm
            subviews[1].place(at: CGPoint(x: bounds.minX, y: y), proposal: constrained)
        }
    }
}
