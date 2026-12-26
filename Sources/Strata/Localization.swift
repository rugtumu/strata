import Foundation

enum Lang: String, CaseIterable {
    case tr, en
    static let key = "language"
    static var current: Lang { Lang(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .tr }
    var locale: Locale { Locale(identifier: self == .tr ? "tr_TR" : "en_US") }
}

/// Picks the string for the current language. Views are rebuilt on change via `.id(model.language)`.
func L(_ tr: String, _ en: String) -> String { Lang.current == .en ? en : tr }
