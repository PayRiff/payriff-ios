import Foundation

/// The language of the card form, the payment view and the 3-D Secure sheet.
///
/// The effective language is `form.language ?? config.language ?? device language`
/// (CONTRACT §3.1). With ``ar`` the SDK's views are right to left (CONTRACT §19.3).
public enum PayriffLanguage: String, Sendable, Hashable, Codable, CaseIterable {
    /// Azerbaijani.
    case az = "AZ"
    /// English.
    case en = "EN"
    /// Russian.
    case ru = "RU"
    /// Arabic. The SDK's views are right to left in Arabic; the card number, the expiry and the CVC
    /// stay left to right.
    case ar = "AR"

    /// Maps a locale identifier such as `az-AZ`, `ru_KZ`, `ar-SA` or `en-US` to a supported
    /// language.
    ///
    /// Only the primary language subtag (the text before the first `-` or `_`) is compared,
    /// case-insensitively: `az` gives ``az``, `ru` gives ``ru``, `ar` gives ``ar`` and anything else
    /// gives ``en``. ``init(localeIdentifier:region:)`` falls back to Arabic in region
    /// ``PayriffRegion/ksa``.
    ///
    /// - Parameter localeIdentifier: A BCP 47 or POSIX-style locale identifier.
    public init(localeIdentifier: String) {
        self.init(localeIdentifier: localeIdentifier, region: .az)
    }

    /// Maps a locale identifier to a supported language, with the fallback of `region`
    /// (CONTRACT §19.3, `language.json`): a locale of no supported language gives ``en`` in region
    /// ``PayriffRegion/az`` and ``ar`` in region ``PayriffRegion/ksa``, as Payriff.js does.
    ///
    /// - Parameters:
    ///   - localeIdentifier: A BCP 47 or POSIX-style locale identifier.
    ///   - region: The region whose fallback applies.
    public init(localeIdentifier: String, region: PayriffRegion) {
        let primary = localeIdentifier
            .split(maxSplits: 1, whereSeparator: { $0 == "-" || $0 == "_" })
            .first
            .map { $0.lowercased() } ?? ""
        switch primary {
        case "az": self = .az
        case "ru": self = .ru
        case "ar": self = .ar
        case "en": self = .en
        default: self = region == .ksa ? .ar : .en
        }
    }

    /// The language derived from the user's preferred device language, with the fallback of
    /// region ``PayriffRegion/az`` (``en``).
    public static var device: PayriffLanguage {
        device(region: .az)
    }

    /// The language derived from the user's preferred device language, with the fallback of
    /// `region`: ``en`` in ``PayriffRegion/az``, ``ar`` in ``PayriffRegion/ksa`` (CONTRACT §19.3).
    public static func device(region: PayriffRegion) -> PayriffLanguage {
        PayriffLanguage(localeIdentifier: Locale.preferredLanguages.first ?? Locale.current.identifier, region: region)
    }

    /// Whether the language is written right to left: the SDK's views are then right to left
    /// whatever the host's layout direction (CONTRACT §19.3).
    var isRightToLeft: Bool { self == .ar }
}
