import Foundation
#if canImport(DeviceCheck)
import DeviceCheck
#endif

/// App Attest on the device (CONTRACT §21.5): `DCAppAttestService.shared` in the app
/// (``DeviceCheckAppAttestService``), fakes in tests. Errors are ``AppAttestServiceError``s.
protocol AppAttestService: Sendable {
    /// Whether App Attest works here; `false` on the simulator.
    var isSupported: Bool { get }
    /// A new key in the Secure Enclave; its key id.
    func generateKey() async throws -> String
    /// Apple's attestation object of the key, over `clientDataHash`.
    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data
    /// An assertion of the key over `clientDataHash`.
    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data
}

/// An error of the App Attest service as the SDK sees it (CONTRACT §21.5, `attestation.json` →
/// `iosErrors`).
enum AppAttestServiceError: Error, Equatable, Sendable {
    /// A `DCError`, with its code's raw value: `APP_ATTEST_ERROR:<n>`.
    case deviceCheck(code: Int)
    /// Anything else: `APP_ATTEST_ERROR:UNKNOWN`.
    case other

    /// The raw value of `DCError.Code.invalidKey`: the key is gone, for example after a restore.
    static let invalidKeyCode = 3

    /// Whether this is `DCError.Code.invalidKey`.
    var isInvalidKey: Bool { self == .deviceCheck(code: Self.invalidKeyCode) }
}

#if canImport(DeviceCheck)
/// App Attest through `DCAppAttestService.shared` (CONTRACT §21.5). Its errors become
/// ``AppAttestServiceError``s: a `DCError` keeps its code's raw value.
///
/// App Store and TestFlight builds attest in Apple's production environment and builds run from
/// Xcode in the development one; `isSupported` is `false` on the simulator.
struct DeviceCheckAppAttestService: AppAttestService {
    var isSupported: Bool { DCAppAttestService.shared.isSupported }

    func generateKey() async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, any Error>) in
            DCAppAttestService.shared.generateKey { keyId, error in
                if let keyId, error == nil {
                    continuation.resume(returning: keyId)
                } else {
                    continuation.resume(throwing: Self.mapped(error))
                }
            }
        }
    }

    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
            DCAppAttestService.shared.attestKey(keyId, clientDataHash: clientDataHash) { attestation, error in
                if let attestation, error == nil {
                    continuation.resume(returning: attestation)
                } else {
                    continuation.resume(throwing: Self.mapped(error))
                }
            }
        }
    }

    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
            DCAppAttestService.shared.generateAssertion(keyId, clientDataHash: clientDataHash) { assertion, error in
                if let assertion, error == nil {
                    continuation.resume(returning: assertion)
                } else {
                    continuation.resume(throwing: Self.mapped(error))
                }
            }
        }
    }

    /// A `DCError` (or an error of its domain) with its code's raw value; anything else, also no
    /// error and no value, as ``AppAttestServiceError/other``.
    static func mapped(_ error: (any Error)?) -> AppAttestServiceError {
        guard let error else { return .other }
        if let deviceCheck = error as? DCError { return .deviceCheck(code: deviceCheck.code.rawValue) }
        let nsError = error as NSError
        return nsError.domain == DCErrorDomain ? .deviceCheck(code: nsError.code) : .other
    }
}
#endif

/// App Attest where DeviceCheck does not exist: never supported, so every attempt sends
/// `APP_ATTEST_UNSUPPORTED`.
struct UnsupportedAppAttestService: AppAttestService {
    var isSupported: Bool { false }
    func generateKey() async throws -> String { throw AppAttestServiceError.other }
    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data { throw AppAttestServiceError.other }
    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data { throw AppAttestServiceError.other }
}
