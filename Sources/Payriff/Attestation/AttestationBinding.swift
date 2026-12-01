import CryptoKit
import Foundation

/// The exact bytes that bind App Attest to an order (CONTRACT §21.3, `attestation.json` →
/// `binding`). Payriff's backend hashes the same bytes, so they must match to the byte.
enum AttestationBinding {
    /// SHA-256 of `data`.
    static func sha256(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    /// The `clientDataHash` of the key registration (`attestKey`): SHA-256 over the UTF-8 bytes of
    /// the challenge.
    static func attestationClientDataHash(challenge: String) -> Data {
        sha256(Data(challenge.utf8))
    }

    /// The `clientData` of an assertion: the UTF-8 bytes of `{"challenge":"…","orderId":"…"}`,
    /// exactly this text, without white space, in this key order. The values are written as JSON
    /// strings: `"` and `\` get a backslash, the control characters U+0000–U+001F become `\u00xx`
    /// (lower-case hex) and everything else stays as it is. `orderId` is the trimmed id of the path.
    /// The assertion signs SHA-256 over these bytes, and `X-App-Attest-Client-Data` carries them.
    static func clientData(challenge: String, orderId: String) -> Data {
        var text = #"{"challenge":"#
        appendJSONString(challenge, to: &text)
        text += #","orderId":"#
        appendJSONString(orderId, to: &text)
        text += "}"
        return Data(text.utf8)
    }

    private static let hexDigits = Array("0123456789abcdef".unicodeScalars)

    private static func appendJSONString(_ value: String, to text: inout String) {
        text += "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: text += "\\\""
            case 0x5C: text += "\\\\"
            case 0x00..<0x20:
                text += "\\u00"
                text.unicodeScalars.append(hexDigits[Int(scalar.value >> 4)])
                text.unicodeScalars.append(hexDigits[Int(scalar.value & 0x0F)])
            default:
                text.unicodeScalars.append(scalar)
            }
        }
        text += "\""
    }
}
