import Foundation

public enum PaletteMeaning: CaseIterable, Sendable {
    case warning
    case negative
    case positive
    case news
    case merged

    public var ink: PaletteInk.Pair {
        switch self {
        case .warning: PaletteInk.warning
        case .negative: PaletteInk.negative
        case .positive: PaletteInk.positive
        case .news: PaletteInk.news
        case .merged: PaletteInk.merged
        }
    }
}
