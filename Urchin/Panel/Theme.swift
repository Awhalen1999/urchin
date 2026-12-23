import CoreGraphics

/// Every size and spacing the panel uses. Colors and fonts are the system's.
enum Theme {
    static let panelWidth: CGFloat = 320
    static let panelPadding: CGFloat = 6

    static let headerHeight: CGFloat = 30
    static let headerInset: CGFloat = 10
    static let buttonSize: CGFloat = 26
    static let buttonRadius: CGFloat = 6
    static let buttonGap: CGFloat = 2

    static let rowHeight: CGFloat = 46
    static let otherRowHeight: CGFloat = 40
    static let rowRadius: CGFloat = 8
    static let rowSpacing: CGFloat = 8
    static let rowLeading: CGFloat = 8
    /// The trailing inset with the port showing, with Copy URL and Stop, and with Force Stop.
    static let rowTrailing: CGFloat = 10
    static let rowTrailingButtons: CGFloat = 4
    static let rowTrailingForceStop: CGFloat = 6
    static let statusWidth: CGFloat = 12
    static let dot: CGFloat = 8
    static let textSpacing: CGFloat = 1
    static let forceStopPadding: CGFloat = 10
    /// Up to 8 rows fit; past that the list scrolls, with half a row showing.
    static let visibleRows: CGFloat = 8.5

    static let sectionHeight: CGFloat = 28
    static let sectionTop: CGFloat = 4
    static let dividerSpacing: CGFloat = 5
    static let toggleHeight: CGFloat = 32

    static let emptyHeight: CGFloat = 132
    static let emptyGlyph: CGFloat = 28
    static let emptySpacing: CGFloat = 6

    /// How strongly a tinted button (Stop, Force Stop, a copied check) fills behind its glyph.
    static let tint: Double = 0.2
}
