import SwiftUI

/// Every size and spacing the panel and the Saved Servers window use. Other colors and fonts are the system's.
enum Theme {
    /// #30D158 in light and dark, where the system's green changes.
    static let green = Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
    /// For ports and commands, at the size of the text around it.
    static func mono(_ style: NSFont.TextStyle = .body) -> Font {
        .custom("JetBrains Mono", size: NSFont.preferredFont(forTextStyle: style).pointSize)
    }

    static let panelWidth: CGFloat = 320
    static let panelPadding: CGFloat = 6

    static let headerHeight: CGFloat = 30
    static let headerInset: CGFloat = 10
    static let buttonSize: CGFloat = 26
    static let buttonRadius: CGFloat = 6
    static let buttonGap: CGFloat = 2
    static let menuGap: CGFloat = 4
    /// The dot on ••• when there's an update.
    static let badge: CGFloat = 6
    static let badgeInset: CGFloat = 4

    static let rowHeight: CGFloat = 46
    static let otherRowHeight: CGFloat = 40
    static let savedRowHeight: CGFloat = 32
    static let rowRadius: CGFloat = 8
    static let rowSpacing: CGFloat = 8
    static let rowLeading: CGFloat = 8
    /// The trailing inset with text showing, with icon buttons, and with a labelled one.
    static let rowTrailing: CGFloat = 10
    static let rowTrailingButtons: CGFloat = 4
    static let rowTrailingLabel: CGFloat = 6
    static let statusWidth: CGFloat = 12
    static let dot: CGFloat = 8
    static let textSpacing: CGFloat = 1
    static let labelPadding: CGFloat = 10
    /// Past this the list scrolls.
    static let listHeight: CGFloat = 480

    static let sectionHeight: CGFloat = 28
    static let dividerSpacing: CGFloat = 5
    static let toggleHeight: CGFloat = 32

    static let emptyHeight: CGFloat = 176
    static let emptyGlyph: CGFloat = 28
    static let emptySpacing: CGFloat = 6

    /// How strongly a tinted button (Stop, Force Stop, a copied check) fills behind its glyph.
    static let tint: Double = 0.2

    static let windowWidth: CGFloat = 660
    static let windowHeight: CGFloat = 280
    static let windowListWidth: CGFloat = 200
}
