import Foundation
import os

/// Why a `/pay` attempt carries `X-Integrity-Error` instead of an assertion (CONTRACT §21.5,
/// `attestation.json` → `iosErrors`).
enum AttestationFailure: Error, Equatable, Sendable {
    /// `DCAppAttestService.isSupported` is `false`, as on the simulator.
    case unsupported
    /// `generateKey`, `attestKey` or `generateAssertion` failed with a `DCError` of this raw code.
    case deviceCheck(Int)
    /// The key registration answered HTTP 403.
    case registrationRejected
    /// The key registration failed otherwise: another status, no response or a failed envelope.
    case registrationFailed
    /// The attempt's 10 s ran out.
    case timeout
    /// Anything else.
    case unknown

    /// The `X-Integrity-Error` value.
    var headerValue: String {
        switch self {
        case .unsupported: return "APP_ATTEST_UNSUPPORTED"
        case .deviceCheck(let code): return "APP_ATTEST_ERROR:\(code)"
        case .registrationRejected: return "APP_ATTEST_ERROR:REGISTRATION_REJECTED"
        case .registrationFailed: return "APP_ATTEST_ERROR:REGISTRATION_FAILED"
        case .timeout: return "APP_ATTEST_ERROR:TIMEOUT"
        case .unknown: return "APP_ATTEST_ERROR:UNKNOWN"
        }
    }

    /// The reason for an error of the App Attest service: a `DCError` keeps its code.
    init(_ error: any Error) {
        if case .deviceCheck(let code)? = error as? AppAttestServiceError {
            self = .deviceCheck(code)
        } else {
            self = .unknown
        }
    }
}

/// The device attestation headers of `/pay` (CONTRACT §21.4, §21.5). The values of the token,
/// the key id, the assertion and `clientData` never reach the logs (``HTTPLog``).
enum AttestationHeader {
    static let platform = "X-Integrity-Platform"
    static let error = "X-Integrity-Error"
    static let keyId = "X-App-Attest-Key-Id"
    static let assertion = "X-App-Attest-Assertion"
    static let clientData = "X-App-Attest-Client-Data"
    /// Android's Play Integrity token; never sent by this SDK, but redacted all the same.
    static let token = "X-Integrity-Token"
    /// The `X-Integrity-Platform` value of this SDK.
    static let iosPlatform = "ios"
}

/// The attestation of one `/pay` attempt (CONTRACT §21.5): an assertion, or why there is none.
/// The textual representations never show the key id, the assertion or `clientData`.
enum AttestationOutcome: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// An assertion of the key `keyId` over SHA-256 of `clientData` (CONTRACT §21.3).
    case assertion(keyId: String, assertion: Data, clientData: Data)
    /// No assertion; `X-Integrity-Error` says why.
    case failed(AttestationFailure)

    /// The headers of the attempt (`attestation.json` → `headers`): `X-Integrity-Platform: ios`
    /// with the key id, the assertion and `clientData` in standard base64, or with
    /// `X-Integrity-Error`.
    var headers: [(name: String, value: String)] {
        switch self {
        case .assertion(let keyId, let assertion, let clientData):
            return [
                (AttestationHeader.platform, AttestationHeader.iosPlatform),
                (AttestationHeader.keyId, keyId),
                (AttestationHeader.assertion, assertion.base64EncodedString()),
                (AttestationHeader.clientData, clientData.base64EncodedString()),
            ]
        case .failed(let failure):
            return [
                (AttestationHeader.platform, AttestationHeader.iosPlatform),
                (AttestationHeader.error, failure.headerValue),
            ]
        }
    }

    /// The key id the attempt sends, if any.
    var keyId: String? {
        if case .assertion(let keyId, _, _) = self { return keyId }
        return nil
    }

    var description: String {
        switch self {
        case .assertion: return "AttestationOutcome.assertion(<redacted>)"
        case .failed(let failure): return "AttestationOutcome.failed(\(failure.headerValue))"
        }
    }

    var debugDescription: String { description }
    /// No children, so `dump` never shows the key id, the assertion or `clientData`.
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .enum) }
}

/// App Attest for the SDK's `/pay` requests (CONTRACT §21.5): the key of each API host and
/// publishable key, its registration, and an assertion for every HTTP attempt. One per process
/// (``live``), so that an account never registers two keys at once.
///
/// - The key id is kept per API host and publishable key, under the account
///   ``ClientAPIClient/appAttestKeyAccount`` (``AppAttestKeyStore``). Without one, a key is
///   generated, attested over SHA-256 of the challenge and registered with Payriff
///   (`POST …/app-attest-key`); only a registration Payriff accepted (2xx, `00000`) is stored.
/// - SDK 1.1 kept the key id per API host alone. Before the first look-up of a key for a host,
///   that item is deleted, once per attestor and host (``live`` is one per process); it is never
///   read or reused, because its key may belong to another publishable key. So every install
///   registers one new key after the update.
/// - One registration runs per account at a time: an attempt or a warm-up that finds one running
///   joins it. Two publishable keys on one host register their keys independently. An attempt
///   that stops waiting at its deadline does not stop the registration, and a late success is
///   still stored for the next attempt.
/// - Each attempt gets 10 s from the start of its step (``timeLimit``): registration if needed,
///   plus the assertion. After that it sends `APP_ATTEST_ERROR:TIMEOUT`; the payment goes on.
/// - An assertion that fails with `DCError.invalidKey` deletes the key id, registers a new key
///   once and asserts again.
///
/// Logs (CONTRACT §21.8) say only `Device attestation: App Attest key registered`,
/// `Device attestation: App Attest assertion ready` or `Device attestation failed: <reason>`;
/// never the challenge, the key id, the attestation, the assertion or `clientData`.
final class AppAttestor: Sendable {
    /// The time limit of one attempt's step (`attestation.json` → `timeLimitMs`).
    static let timeLimit: TimeInterval = 10

    /// App Attest through `DCAppAttestService`, the key ids in the Keychain.
    static let live = AppAttestor(service: liveService, keyStore: KeychainAppAttestKeyStore(), clock: SystemPaymentClock())

    private static var liveService: any AppAttestService {
        #if canImport(DeviceCheck)
        return DeviceCheckAppAttestService()
        #else
        return UnsupportedAppAttestService()
        #endif
    }

    let service: any AppAttestService
    let keyStore: any AppAttestKeyStore
    /// The clock of the time limit.
    let clock: any PaymentClock
    private let registrations = AppAttestRegistrations()
    /// The API hosts whose SDK 1.1 item is deleted already.
    private let retiredLegacyHosts = OSAllocatedUnfairLock<Set<String>>(initialState: [])

    init(service: any AppAttestService, keyStore: any AppAttestKeyStore, clock: any PaymentClock) {
        self.service = service
        self.keyStore = keyStore
        self.clock = clock
    }

    // MARK: - One attempt

    /// The attestation of one `/pay` attempt of `client`, within 10 s from now: an assertion over
    /// the `clientData` of `challenge` and `orderId` (the trimmed id of the path), after
    /// registering a key when `client`'s account has none; otherwise why not. The outcome is
    /// logged.
    func attest(challenge: String, orderId: String, client: ClientAPIClient) async -> AttestationOutcome {
        let outcome = await attestWithinLimit(challenge: challenge, orderId: orderId, client: client)
        switch outcome {
        case .assertion: Log.info("Device attestation: App Attest assertion ready")
        case .failed(let failure): Log.warning("Device attestation failed: \(failure.headerValue)")
        }
        return outcome
    }

    private func attestWithinLimit(challenge: String, orderId: String, client: ClientAPIClient) async -> AttestationOutcome {
        guard service.isSupported else { return .failed(.unsupported) }
        let outcome = await Self.first(within: Self.timeLimit, clock: clock) { [self] in
            await self.assertion(challenge: challenge, orderId: orderId, client: client)
        }
        return outcome ?? .failed(.timeout)
    }

    /// The assertion, with a key registered first when `client`'s account has none, and one new
    /// key after `DCError.invalidKey`.
    private func assertion(challenge: String, orderId: String, client: ClientAPIClient) async -> AttestationOutcome {
        var keyId: String
        if let stored = storedKeyId(client: client) {
            keyId = stored
        } else {
            switch await registeredKey(challenge: challenge, orderId: orderId, client: client) {
            case .success(let registered): keyId = registered
            case .failure(let failure): return .failed(failure)
            }
        }
        let clientData = AttestationBinding.clientData(challenge: challenge, orderId: orderId)
        let clientDataHash = AttestationBinding.sha256(clientData)
        var registeredAgain = false
        while true {
            // The attempt's time ran out while the key was registered: no assertion is wasted.
            if Task.isCancelled { return .failed(.timeout) }
            do {
                let assertion = try await service.generateAssertion(keyId, clientDataHash: clientDataHash)
                guard !assertion.isEmpty else { return .failed(.unknown) }
                return .assertion(keyId: keyId, assertion: assertion, clientData: clientData)
            } catch let error as AppAttestServiceError where error.isInvalidKey && !registeredAgain {
                // The key is gone, for example after a restore: a new one, once (CONTRACT §21.5).
                registeredAgain = true
                discardKey(keyId, client: client)
                switch await registeredKey(challenge: challenge, orderId: orderId, client: client) {
                case .success(let registered): keyId = registered
                case .failure(let failure): return .failed(failure)
                }
            } catch {
                return .failed(AttestationFailure(error))
            }
        }
    }

    // MARK: - The key

    /// The Keychain account of `client`'s key (``ClientAPIClient/appAttestKeyAccount``). Every
    /// use of the key store goes through here, so SDK 1.1's item of the host is gone before the
    /// first look-up (``retireLegacyKey(host:)``).
    private func account(of client: ClientAPIClient) -> String {
        retireLegacyKey(host: client.apiHost)
        return client.appAttestKeyAccount
    }

    /// Deletes SDK 1.1's item of `host`, whose account is the bare host (CONTRACT §21.5,
    /// `attestation.json` → `registration.keychain.legacyAccount`), the first time this attestor
    /// meets `host`. It is never read: its key may belong to another publishable key, and nothing
    /// would tell the SDK. The deletion runs under the lock, so a look-up of another thread for
    /// the same host waits until the item is gone.
    private func retireLegacyKey(host: String) {
        let keyStore = keyStore
        retiredLegacyHosts.withLock { retired in
            guard retired.insert(host).inserted else { return }
            keyStore.deleteKeyId(forAccount: AppAttestKeyAccount.legacyAccount(host: host))
        }
    }

    /// The key id stored for `client`'s account, if it can be sent as a header; one that cannot is
    /// deleted.
    private func storedKeyId(client: ClientAPIClient) -> String? {
        let account = account(of: client)
        guard let keyId = keyStore.keyId(forAccount: account) else { return nil }
        guard Self.isHeaderSafe(keyId) else {
            keyStore.deleteKeyId(forAccount: account)
            return nil
        }
        return keyId
    }

    /// Deletes the key id stored for `client`'s account when it is still `keyId`, so that a key
    /// registered meanwhile stays; any stored key id when `keyId` is `nil`.
    func discardKey(_ keyId: String?, client: ClientAPIClient) {
        let account = account(of: client)
        if let keyId, keyStore.keyId(forAccount: account) != keyId { return }
        keyStore.deleteKeyId(forAccount: account)
    }

    /// The key of a registration for `client`'s account: the one that runs, or a new one.
    private func registeredKey(challenge: String, orderId: String, client: ClientAPIClient) async -> Result<String, AttestationFailure> {
        let account = account(of: client)
        let registration = await registrations.registration(account: account) { [self] in
            await self.registerKey(challenge: challenge, orderId: orderId, client: client, account: account)
        }
        return await registration.value
    }

    /// Generates a key, attests it over SHA-256 of `challenge` and registers it with Payriff; the
    /// key id is stored for `account` once Payriff accepted it (CONTRACT §21.5). A failed
    /// registration stores nothing.
    private func registerKey(challenge: String, orderId: String, client: ClientAPIClient, account: String) async -> Result<String, AttestationFailure> {
        do {
            let keyId = try await service.generateKey()
            guard Self.isHeaderSafe(keyId) else { return .failure(.unknown) }
            let clientDataHash = AttestationBinding.attestationClientDataHash(challenge: challenge)
            let attestation = try await service.attestKey(keyId, clientDataHash: clientDataHash)
            guard !attestation.isEmpty else { return .failure(.unknown) }
            switch await client.registerAppAttestKey(orderId, keyId: keyId, attestation: attestation) {
            case .success:
                keyStore.setKeyId(keyId, forAccount: account)
                Log.info("Device attestation: App Attest key registered")
                return .success(keyId)
            case .failure(let error):
                return .failure(error.httpStatus == 403 ? .registrationRejected : .registrationFailed)
            }
        } catch {
            return .failure(AttestationFailure(error))
        }
    }

    // MARK: - Warm-up (CONTRACT §21.2)

    /// Prepares App Attest in the background for an order that asks for it, so that the tap on
    /// Pay waits less: a key is registered when `client`'s account has none and none is being
    /// registered. It never blocks and never reports an error; the attempt on the tap retries a
    /// failed registration.
    @discardableResult
    func prepare(challenge: String, orderId: String, client: ClientAPIClient) -> Task<Void, Never> {
        Task.detached { [self] in
            guard self.service.isSupported, self.storedKeyId(client: client) == nil else { return }
            _ = await self.registeredKey(challenge: challenge, orderId: orderId, client: client)
        }
    }

    // MARK: - Helpers

    /// A key id that can be sent as a header: printable ASCII, as base64 is.
    static func isHeaderSafe(_ keyId: String) -> Bool {
        !keyId.isEmpty && keyId.utf8.count <= 256 && keyId.unicodeScalars.allSatisfy { $0.value > 0x20 && $0.value < 0x7F }
    }

    /// The value of `work`, or `nil` when `seconds` pass first on `clock`. The caller never waits
    /// longer: `work` is then cancelled, and whatever it still finishes is dropped.
    static func first<T: Sendable>(within seconds: TimeInterval, clock: any PaymentClock, _ work: @escaping @Sendable () async -> T) async -> T? {
        let race = DeadlineRace<T>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
                race.start(continuation, seconds: seconds, clock: clock, work: work)
            }
        } onCancel: {
            race.finish(nil)
        }
    }
}

/// The key registrations in flight, one per account, that is per API host and publishable key
/// (CONTRACT §21.5): whoever finds one running joins it, so that an account never registers two
/// keys at once. Another publishable key on the same host gets a registration of its own.
actor AppAttestRegistrations {
    typealias Outcome = Result<String, AttestationFailure>

    private var running: [String: (id: UUID, task: Task<Outcome, Never>)] = [:]

    /// The registration of `account` that runs, or a new one made by `register`.
    func registration(account: String, _ register: @escaping @Sendable () async -> Outcome) -> Task<Outcome, Never> {
        if let entry = running[account] { return entry.task }
        let id = UUID()
        let task = Task {
            let outcome = await register()
            self.finished(account: account, id: id)
            return outcome
        }
        running[account] = (id, task)
        return task
    }

    private func finished(account: String, id: UUID) {
        if running[account]?.id == id { running[account] = nil }
    }
}

/// One race of ``AppAttestor/first(within:clock:_:)``: the first of the work and the timer
/// resumes the caller, then both are cancelled.
private final class DeadlineRace<T: Sendable>: Sendable {
    private struct State: Sendable {
        var continuation: CheckedContinuation<T?, Never>?
        var isFinished = false
        var tasks: [Task<Void, Never>] = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func start(_ continuation: CheckedContinuation<T?, Never>, seconds: TimeInterval, clock: any PaymentClock, work: @escaping @Sendable () async -> T) {
        let finishedEarly = state.withLock { state -> Bool in
            guard !state.isFinished else { return true }
            state.continuation = continuation
            return false
        }
        if finishedEarly {
            continuation.resume(returning: nil)
            return
        }
        let workTask = Task { self.finish(await work()) }
        let timer = Task {
            do {
                try await clock.sleep(for: seconds)
            } catch {
                return
            }
            self.finish(nil)
        }
        let cancelNow = state.withLock { state -> Bool in
            state.tasks = [workTask, timer]
            return state.isFinished
        }
        if cancelNow {
            workTask.cancel()
            timer.cancel()
        }
    }

    func finish(_ value: T?) {
        let (continuation, tasks) = state.withLock { state -> (CheckedContinuation<T?, Never>?, [Task<Void, Never>]) in
            guard !state.isFinished else { return (nil, []) }
            state.isFinished = true
            let continuation = state.continuation
            state.continuation = nil
            return (continuation, state.tasks)
        }
        continuation?.resume(returning: value)
        tasks.forEach { $0.cancel() }
    }
}

/// The device attestation of one payment's `/pay` requests (CONTRACT §21.1): the order's
/// challenge and the device's App Attest. Each HTTP attempt gets a fresh assertion; it remembers
/// the key id the last attempt sent, for `14031` (CONTRACT §21.6).
final class PayAttestation: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let challenge: String
    let attestor: AppAttestor
    private let sentKeyId = OSAllocatedUnfairLock<String?>(initialState: nil)

    init(challenge: String, attestor: AppAttestor) {
        self.challenge = challenge
        self.attestor = attestor
    }

    /// The attestation headers of one HTTP attempt to `client`, for the trimmed `orderId` of its
    /// path.
    func headers(orderId: String, client: ClientAPIClient) async -> [(name: String, value: String)] {
        let outcome = await attestor.attest(challenge: challenge, orderId: orderId, client: client)
        sentKeyId.withLock { $0 = outcome.keyId }
        return outcome.headers
    }

    /// Payriff did not know the key the last attempt of `client` sent (`14031`): its key id is
    /// deleted when it is still the one stored for `client`'s account, so that the next attempt
    /// registers a new key.
    func keyWasUnknown(client: ClientAPIClient) {
        attestor.discardKey(sentKeyId.withLock { $0 }, client: client)
    }

    var description: String { "PayAttestation(<redacted>)" }
    var debugDescription: String { description }
    /// No children, so `dump` never shows the challenge or the key id.
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .class) }
}
