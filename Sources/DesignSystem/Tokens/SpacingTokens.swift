import CoreGraphics

public enum StudioSpace {
    public static let xxs: CGFloat = 4
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 24
    public static let xl: CGFloat = 32
    public static let sidebarWidth: CGFloat = 208
    public static let windowMinWidth: CGFloat = 1100
    public static let windowMinHeight: CGFloat = 700

    public static let iconGap = xs
    public static let navigationRowMinHeight: CGFloat = 32
    public static let iconButtonMinSize: CGFloat = 28
    public static let selectionMarkerWidth: CGFloat = 2
    public static let borderWidth: CGFloat = 1
    public static let focusGap: CGFloat = 2
    public static let overviewMaxWidth: CGFloat = 820
    public static let analyticsMaxWidth: CGFloat = 920
    public static let integrationsMaxWidth: CGFloat = 860

    /// Takes the width offered by the parent, before applying column insets.
    public static func columnHorizontalPadding(for availableWidth: CGFloat) -> CGFloat {
        availableWidth < 640 ? md : xl
    }

    /// Takes the width inside the column, after applying its horizontal insets.
    public static func analyticsColumnCount(for contentWidth: CGFloat) -> Int {
        let minimumCardWidth: CGFloat = 220
        if contentWidth >= 3 * minimumCardWidth + 2 * sm { return 3 }
        if contentWidth >= 2 * minimumCardWidth + sm { return 2 }
        return 1
    }

    /// Takes the width inside the column, after applying its horizontal insets.
    public static func integrationsColumnCount(for contentWidth: CGFloat) -> Int {
        let minimumCardWidth: CGFloat = 280
        return contentWidth >= 2 * minimumCardWidth + md ? 2 : 1
    }
}

public enum StudioRadius {
    public static let control: CGFloat = 6
    public static let panel: CGFloat = 10
}

public enum StudioElevation {
    public static let overlayShadowRadius: CGFloat = 12
    public static let overlayShadowOffsetY: CGFloat = 4
    public static let overlayShadowOpacity = 0.16
}
