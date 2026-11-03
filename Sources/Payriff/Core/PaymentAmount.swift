import Foundation

/// Amounts as Payriff's screens and the wallets show them (CONTRACT §16.14, §17.4,
/// `wallet.json` → `amounts`).
enum PaymentAmount {
    /// `amount` with exactly two decimals and `.` as the separator, without grouping (`1.02`,
    /// `10.50`, `1234.00`), rounded half up to the cent. Decimal arithmetic only: the text never
    /// comes from a binary floating-point value, so `10.5` is `10.50`, never `10.499999`.
    static func text(_ amount: Decimal) -> String {
        var value = amount
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        // `Decimal`'s description is locale-independent: digits, `-` and `.`, never an exponent.
        let plain = rounded.description
        guard plain.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-") }) else { return plain }
        let parts = plain.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        var integer = String(parts[0])
        if integer.isEmpty || integer == "-" { integer += "0" }
        let fraction = parts.count > 1 ? String(parts[1].prefix(2)) : ""
        return integer + "." + fraction.padding(toLength: 2, withPad: "0", startingAt: 0)
    }
}
