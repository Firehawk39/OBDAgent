import Foundation

/// Evaluates OBD-II custom PID formulas (`A..Z`, `AA..FZ`, arithmetic, comparisons,
/// `if(cond;t;f)`, `And`, `Or`, `Xor`, `Shr`, `Shl`, `GetBit`, `ShortSigned`, `Signed`).
public enum FormulaEvaluator {
    public static func evaluate(_ formula: String, bytes: [UInt8]) -> Double? {
        let trimmed = formula.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let tokens = tokenize(trimmed)
        var parser = Parser(tokens: tokens, bytes: bytes)
        guard let value = parser.parseExpression(), parser.isAtEnd, value.isFinite else {
            return nil
        }
        return value
    }

    /// Maps 182 byte-variable tokens: `A..Z` -> `0..25`, `AA..FZ` -> `26..181`.
    public static func byteIndex(for symbol: String) -> Int? {
        let chars = Array(symbol.uppercased().utf8)
        if chars.count == 1 {
            let c0 = chars[0]
            guard c0 >= 65 && c0 <= 90 else { return nil }
            return Int(c0 - 65)
        }
        if chars.count == 2 {
            let c0 = chars[0], c1 = chars[1]
            // AA..FZ (6 groups of 26 -> 26..181)
            guard c0 >= 65 && c0 <= 70 && c1 >= 65 && c1 <= 90 else { return nil }
            return 26 + Int(c0 - 65) * 26 + Int(c1 - 65)
        }
        return nil
    }

    private enum Token {
        case number(Double)
        case ident(String)
        case op(String)
        case lparen
        case rparen
        case sep // ',' or ';'
    }

    private static func tokenize(_ s: String) -> [Token] {
        var result: [Token] = []
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace {
                i += 1
                continue
            }
            if c.isNumber || (c == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                var numStr = ""
                var hasDot = false
                if c == "0", i + 1 < chars.count, (chars[i + 1] == "x" || chars[i + 1] == "X") {
                    i += 2
                    var hexStr = ""
                    while i < chars.count, chars[i].isHexDigit {
                        hexStr.append(chars[i])
                        i += 1
                    }
                    result.append(.number(Double(UInt64(hexStr, radix: 16) ?? 0)))
                    continue
                }
                while i < chars.count {
                    let ch = chars[i]
                    if ch.isNumber {
                        numStr.append(ch)
                    } else if ch == "." && !hasDot {
                        hasDot = true
                        numStr.append(ch)
                    } else {
                        break
                    }
                    i += 1
                }
                if let val = Double(numStr) {
                    result.append(.number(val))
                }
                continue
            }
            if c.isLetter || c == "_" {
                var word = ""
                while i < chars.count, (chars[i].isLetter || chars[i].isNumber || chars[i] == "_") {
                    word.append(chars[i])
                    i += 1
                }
                result.append(.ident(word))
                continue
            }
            if c == "(" { result.append(.lparen); i += 1; continue }
            if c == ")" { result.append(.rparen); i += 1; continue }
            if c == "," || c == ";" { result.append(.sep); i += 1; continue }

            // Two-character operators
            if i + 1 < chars.count {
                let two = String([c, chars[i + 1]])
                if ["==", "!=", "<>", "<=", ">=", "&&", "||", "<<", ">>"].contains(two) {
                    result.append(.op(two))
                    i += 2
                    continue
                }
            }
            let one = String(c)
            if ["+", "-", "*", "/", "%", "^", "=", "<", ">", "!", "&", "|"].contains(one) {
                result.append(.op(one))
            }
            i += 1
        }
        return result
    }

    private struct Parser {
        let tokens: [Token]
        let bytes: [UInt8]
        var idx = 0

        var isAtEnd: Bool { idx >= tokens.count }

        mutating func parseExpression() -> Double? {
            parseLogicalOr()
        }

        private mutating func parseLogicalOr() -> Double? {
            guard var left = parseLogicalAnd() else { return nil }
            while case .op(let op) = peek(), (op == "||" || op == "|") {
                idx += 1
                guard let right = parseLogicalAnd() else { return nil }
                if op == "|" {
                    left = Double(Int32(truncatingIfNeeded: Int(left)) | Int32(truncatingIfNeeded: Int(right)))
                } else {
                    left = (left != 0 || right != 0) ? 1.0 : 0.0
                }
            }
            return left
        }

        private mutating func parseLogicalAnd() -> Double? {
            guard var left = parseComparison() else { return nil }
            while case .op(let op) = peek(), (op == "&&" || op == "&") {
                idx += 1
                guard let right = parseComparison() else { return nil }
                if op == "&" {
                    left = Double(Int32(truncatingIfNeeded: Int(left)) & Int32(truncatingIfNeeded: Int(right)))
                } else {
                    left = (left != 0 && right != 0) ? 1.0 : 0.0
                }
            }
            return left
        }

        private mutating func parseComparison() -> Double? {
            guard var left = parseShift() else { return nil }
            while case .op(let op) = peek(), ["=", "==", "!=", "<>", "<", "<=", ">", ">="].contains(op) {
                idx += 1
                guard let right = parseShift() else { return nil }
                let passed: Bool
                switch op {
                case "=", "==": passed = abs(left - right) < 1e-9
                case "!=", "<>": passed = abs(left - right) >= 1e-9
                case "<": passed = left < right
                case "<=": passed = left <= right
                case ">": passed = left > right
                case ">=": passed = left >= right
                default: passed = false
                }
                left = passed ? 1.0 : 0.0
            }
            return left
        }

        private mutating func parseShift() -> Double? {
            guard var left = parseAddSub() else { return nil }
            while case .op(let op) = peek(), (op == "<<" || op == ">>") {
                idx += 1
                guard let right = parseAddSub() else { return nil }
                let lhs = Int32(truncatingIfNeeded: Int(left))
                let shift = Int32(truncatingIfNeeded: Int(right)) & 0x1F
                left = op == "<<" ? Double(lhs << shift) : Double(lhs >> shift)
            }
            return left
        }

        private mutating func parseAddSub() -> Double? {
            guard var left = parseMulDiv() else { return nil }
            while case .op(let op) = peek(), (op == "+" || op == "-") {
                idx += 1
                guard let right = parseMulDiv() else { return nil }
                left = op == "+" ? left + right : left - right
            }
            return left
        }

        private mutating func parseMulDiv() -> Double? {
            guard var left = parsePower() else { return nil }
            while case .op(let op) = peek(), (op == "*" || op == "/" || op == "%") {
                idx += 1
                guard let right = parsePower() else { return nil }
                if op == "*" {
                    left *= right
                } else if op == "/" {
                    if right == 0 { return nil }
                    left /= right
                } else {
                    if right == 0 { return nil }
                    left = left.truncatingRemainder(dividingBy: right)
                }
            }
            return left
        }

        private mutating func parsePower() -> Double? {
            guard let base = parseUnary() else { return nil }
            if case .op("^") = peek() {
                idx += 1
                guard let exp = parsePower() else { return nil }
                return pow(base, exp)
            }
            return base
        }

        private mutating func parseUnary() -> Double? {
            if case .op(let op) = peek(), (op == "+" || op == "-" || op == "!") {
                idx += 1
                guard let v = parseUnary() else { return nil }
                if op == "-" { return -v }
                if op == "!" { return v == 0 ? 1.0 : 0.0 }
                return v
            }
            return parsePrimary()
        }

        private mutating func parsePrimary() -> Double? {
            guard let t = peek() else { return nil }
            switch t {
            case .number(let n):
                idx += 1
                return n
            case .lparen:
                idx += 1
                guard let v = parseExpression() else { return nil }
                guard case .rparen = peek() else { return nil }
                idx += 1
                return v
            case .ident(let name):
                idx += 1
                if case .lparen = peek() {
                    return parseFunctionCall(name: name)
                }
                if let byteIdx = FormulaEvaluator.byteIndex(for: name), byteIdx < bytes.count {
                    return Double(bytes[byteIdx])
                }
                return nil
            default:
                return nil
            }
        }

        private mutating func parseFunctionCall(name: String) -> Double? {
            idx += 1 // consume '('
            var args: [Double] = []
            if case .rparen = peek() {
                idx += 1
            } else {
                while true {
                    guard let arg = parseExpression() else { return nil }
                    args.append(arg)
                    if case .sep = peek() {
                        idx += 1
                    } else if case .rparen = peek() {
                        idx += 1
                        break
                    } else {
                        return nil
                    }
                }
            }
            return evalFunction(name.lowercased(), args: args)
        }

        private func evalFunction(_ fn: String, args: [Double]) -> Double? {
            switch fn {
            case "if":
                guard args.count >= 3 else { return nil }
                return args[0] != 0 ? args[1] : args[2]
            case "and":
                guard args.count >= 2 else { return nil }
                return Double(Int32(truncatingIfNeeded: Int(args[0])) & Int32(truncatingIfNeeded: Int(args[1])))
            case "or":
                guard args.count >= 2 else { return nil }
                return Double(Int32(truncatingIfNeeded: Int(args[0])) | Int32(truncatingIfNeeded: Int(args[1])))
            case "xor":
                guard args.count >= 2 else { return nil }
                return Double(Int32(truncatingIfNeeded: Int(args[0])) ^ Int32(truncatingIfNeeded: Int(args[1])))
            case "shr":
                guard args.count >= 2 else { return nil }
                let a = Int32(truncatingIfNeeded: Int(args[0]))
                let b = Int32(truncatingIfNeeded: Int(args[1])) & 0x1F
                return Double(a >> b)
            case "shl":
                guard args.count >= 2 else { return nil }
                let a = Int32(truncatingIfNeeded: Int(args[0]))
                let b = Int32(truncatingIfNeeded: Int(args[1])) & 0x1F
                return Double(a << b)
            case "getbit":
                guard args.count >= 2 else { return nil }
                let val = Int(args[0]) & 0xFF
                let bitOneBased = Int(args[1])
                let shift = (bitOneBased - 1) & 0x1F
                return ((val >> shift) & 1) != 0 ? 1.0 : 0.0
            case "shortsigned":
                guard args.count >= 2 else { return nil }
                let hi = Int(args[0]) & 0xFF
                let lo = Int(args[1]) & 0xFF
                return Double(Int16(bitPattern: UInt16((hi << 8) | lo)))
            case "signed":
                guard args.count >= 1 else { return nil }
                return Double(Int8(bitPattern: UInt8(Int(args[0]) & 0xFF)))
            case "int16":
                guard args.count >= 2 else { return nil }
                let hi = Int(args[0]) & 0xFF
                let lo = Int(args[1]) & 0xFF
                return Double(Int16(bitPattern: UInt16((hi << 8) | lo)))
            case "int24":
                guard args.count >= 3 else { return nil }
                let b0 = UInt32(Int(args[0]) & 0xFF)
                let b1 = UInt32(Int(args[1]) & 0xFF)
                let b2 = UInt32(Int(args[2]) & 0xFF)
                let raw = (b0 << 16) | (b1 << 8) | b2
                return (raw & 0x0080_0000) != 0 ? Double(Int32(bitPattern: raw | 0xFF00_0000)) : Double(raw)
            case "int32":
                guard args.count >= 4 else { return nil }
                let b0 = UInt32(Int(args[0]) & 0xFF)
                let b1 = UInt32(Int(args[1]) & 0xFF)
                let b2 = UInt32(Int(args[2]) & 0xFF)
                let b3 = UInt32(Int(args[3]) & 0xFF)
                return Double(Int32(bitPattern: (b0 << 24) | (b1 << 16) | (b2 << 8) | b3))
            case "float32":
                guard args.count >= 4 else { return nil }
                let b0 = UInt32(Int(args[0]) & 0xFF)
                let b1 = UInt32(Int(args[1]) & 0xFF)
                let b2 = UInt32(Int(args[2]) & 0xFF)
                let b3 = UInt32(Int(args[3]) & 0xFF)
                return Double(Float32(bitPattern: (b0 << 24) | (b1 << 16) | (b2 << 8) | b3))
            case "abs":
                guard let a = args.first else { return nil }
                return abs(a)
            case "min":
                return args.min()
            case "max":
                return args.max()
            case "round":
                guard let a = args.first else { return nil }
                return a.rounded()
            case "floor":
                guard let a = args.first else { return nil }
                return floor(a)
            case "ceil":
                guard let a = args.first else { return nil }
                return ceil(a)
            default:
                return nil
            }
        }

        private func peek() -> Token? {
            guard idx < tokens.count else { return nil }
            return tokens[idx]
        }
    }
}
