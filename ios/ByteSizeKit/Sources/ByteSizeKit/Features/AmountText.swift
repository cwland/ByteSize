import Foundation

/// How amounts are set on this phone (Profile › Amount entry): spin the wheels, or type the number.
public enum AmountEntry: String, CaseIterable, Sendable {
    case wheels, typed

    public var title: String {
        switch self {
        case .wheels: "Wheels"
        case .typed: "Type it"
        }
    }
}

/// The typed amount box: what it reads ("1.5", "1,5", ".5") and how it shows an amount ("2.375", "100").
public enum AmountText {
    /// A number of 0 or more; a comma counts as the decimal mark. nil for anything else (blank, "1.2.3", "-1").
    public static func parse(_ text: String) -> Double? {
        let s = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), s.filter({ $0 == "." }).count <= 1, s != "." else { return nil }
        return Double(s.hasPrefix(".") ? "0" + s : s)
    }

    /// Up to three decimal places, no trailing zeros: 100 → "100", 2.37500001 → "2.375".
    public static func format(_ value: Double) -> String {
        let rounded = (value * 1000).rounded() / 1000
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        var s = String(format: "%.3f", rounded)
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }
}
