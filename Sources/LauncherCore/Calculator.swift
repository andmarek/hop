import Foundation

/// Evaluates typed arithmetic. Returns nil for anything that isn't a complete calculation,
/// so ordinary searches (and bare numbers) never show a result.
public enum Calculator {
    public static func evaluate(_ input: String) -> Double? {
        guard input.count <= 200 else { return nil }
        var p = Parser(input)
        guard let v = p.parse(), p.operations > 0, v.isFinite else { return nil }
        return v
    }

    /// `grouped` adds thousands separators, for display.
    public static func format(_ v: Double, grouped: Bool) -> String {
        if v != 0, abs(v) >= 1e15 || abs(v) < 1e-9 { return String(format: "%.10g", v) }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = grouped
        f.groupingSeparator = ","
        f.groupingSize = 3
        f.maximumFractionDigits = 10
        let s = f.string(from: NSNumber(value: v)) ?? String(v)
        return s == "-0" ? "0" : s
    }

    private struct Parser {
        private let chars: [Character]
        private var pos = 0
        var operations = 0

        private static let functions: [String: (Double) -> Double] = [
            "sqrt": { $0.squareRoot() }, "abs": { abs($0) }, "round": { $0.rounded() },
            "floor": { $0.rounded(.down) }, "ceil": { $0.rounded(.up) },
            "sin": { sin($0) }, "cos": { cos($0) }, "tan": { tan($0) },
            "ln": { Foundation.log($0) }, "log": { log10($0) },
        ]

        init(_ s: String) {
            chars = Array(s.lowercased()
                .replacingOccurrences(of: "×", with: "*")
                .replacingOccurrences(of: "÷", with: "/")
                .replacingOccurrences(of: "−", with: "-")
                .replacingOccurrences(of: "**", with: "^"))
        }

        mutating func parse() -> Double? {
            guard let v = sum() else { return nil }
            skipSpaces()
            return pos == chars.count ? v : nil
        }

        private mutating func skipSpaces() {
            while pos < chars.count, chars[pos].isWhitespace { pos += 1 }
        }

        private mutating func take(_ c: Character) -> Bool {
            skipSpaces()
            guard pos < chars.count, chars[pos] == c else { return false }
            pos += 1
            return true
        }

        private mutating func word() -> String {
            skipSpaces()
            let start = pos
            while pos < chars.count, chars[pos].isLetter { pos += 1 }
            return String(chars[start..<pos])
        }

        private mutating func sum() -> Double? {
            guard var left = product()?.value else { return nil }
            while true {
                let sign: Double
                if take("+") { sign = 1 } else if take("-") { sign = -1 } else { return left }
                guard let r = product() else { return nil }
                operations += 1
                // "200 + 10%" means 10% of 200, as on a pocket calculator.
                left += sign * (r.isPercent ? left * r.value : r.value)
            }
        }

        private mutating func product() -> (value: Double, isPercent: Bool)? {
            guard var left = unary() else { return nil }
            while true {
                if take("*") {
                    guard let r = unary() else { return nil }
                    left = (left.value * r.value, false)
                } else if take("/") {
                    guard let r = unary() else { return nil }
                    left = (left.value / r.value, false)
                } else {
                    let mark = pos
                    guard left.isPercent, word() == "of" else { pos = mark; return left }
                    guard let r = unary() else { return nil }
                    left = (left.value * r.value, false)
                }
                operations += 1
            }
        }

        private mutating func unary() -> (value: Double, isPercent: Bool)? {
            if take("-") { return unary().map { (-$0.value, $0.isPercent) } }
            if take("+") { return unary() }
            return power()
        }

        private mutating func power() -> (value: Double, isPercent: Bool)? {
            guard var base = atom() else { return nil }
            var percent = false
            if take("%") { base /= 100; percent = true }
            if take("^") {
                guard let e = unary() else { return nil } // right-associative
                operations += 1
                return (pow(base, e.value), false)
            }
            return (base, percent)
        }

        private mutating func atom() -> Double? {
            if take("(") {
                guard let v = sum(), take(")") else { return nil }
                return v
            }
            skipSpaces()
            guard pos < chars.count else { return nil }
            if chars[pos].isLetter {
                let name = word()
                if name == "pi" { return .pi }
                if name == "e" { return M_E }
                guard let f = Self.functions[name], take("("), let v = sum(), take(")") else { return nil }
                operations += 1
                return f(v)
            }
            let start = pos
            while pos < chars.count, "0123456789.,".contains(chars[pos]) { pos += 1 }
            return Double(String(chars[start..<pos]).replacingOccurrences(of: ",", with: ""))
        }
    }
}
