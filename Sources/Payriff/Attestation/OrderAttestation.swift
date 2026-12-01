import Foundation

/// What an order's `mobileAttestation` asks for (CONTRACT §21.2, `attestation.json` → `orderField`).
///
/// `GET /api/v3/client/orders/{orderId}` may carry, inside `payload`,
/// `"mobileAttestation": {"mode": "enforce", "challenge": "<base64url>", "androidCloudProjectNumber": "123456789012"}`.
/// The SDK attests when the value is an object, `challenge` is a non-blank string and `mode` is
/// not `off` (in any case); a missing or unknown `mode` attests. Anything else means no
/// attestation, and the `/pay` requests stay exactly as in revision 13.
///
/// Not public: ``PayriffClientOrder`` does not expose it. The challenge is never logged, and the
/// textual representations never show it.
struct OrderAttestation: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The order's challenge, exactly as Payriff sent it.
    let challenge: String
    /// The Google Cloud project number of Play Integrity, or `nil` when it is missing or invalid.
    /// Only Android uses it; it is parsed here so that the shared vectors are asserted on every
    /// platform.
    let androidCloudProjectNumber: Int64?

    /// What `payload` (a `GET order` payload, as `JSONSerialization` reads it) asks for, or `nil`
    /// when it asks for no attestation.
    static func parse(_ payload: [String: Any]) -> OrderAttestation? {
        guard let object = payload["mobileAttestation"] as? [String: Any],
              let challenge = object["challenge"] as? String,
              ResponseParser.nonBlank(challenge) != nil else { return nil }
        // A missing mode, or one that is not a string or not `off`, attests.
        if let mode = object["mode"] as? String, mode.lowercased() == "off" { return nil }
        return OrderAttestation(challenge: challenge, androidCloudProjectNumber: projectNumber(object["androidCloudProjectNumber"]))
    }

    /// A positive whole number sent as a string of digits or as a JSON integer; anything else is
    /// `nil` (CONTRACT §21.2). A JSON number written with a fraction or an exponent, such as
    /// `123456789012.0` or `1e3`, counts as missing: `JSONSerialization` reads those as floating
    /// point. Values beyond `Int64`, Android's `Long`, count as missing too.
    static func projectNumber(_ value: Any?) -> Int64? {
        let number: Int64?
        switch value {
        case let text as String:
            guard !text.isEmpty, text.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) else { return nil }
            number = Int64(text)
        case let json as NSNumber where CFGetTypeID(json) != CFBooleanGetTypeID() && !CFNumberIsFloatType(json):
            number = Int64(exactly: json)
        default:
            return nil
        }
        return number.flatMap { $0 > 0 ? $0 : nil }
    }

    var description: String { "OrderAttestation(<redacted>)" }
    var debugDescription: String { description }
    /// No children, so `dump` never shows the challenge.
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
