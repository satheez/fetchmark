import Foundation

/// Looks up UI text in shared/strings/<lang>.json and fills in {placeholders}.
public struct Strings: Sendable {
    public let table: [String: [String: String]]
    public var language: String

    public init(table: [String: [String: String]], language: String) {
        self.table = table
        self.language = table[language] == nil ? "en" : language
    }

    public func t(_ key: String, _ values: [String: String] = [:]) -> String {
        var s = table[language]?[key] ?? table["en"]?[key] ?? key
        for (name, value) in values { s = s.replacingOccurrences(of: "{\(name)}", with: value) }
        return s
    }
}
