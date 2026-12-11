import Foundation
import os
import Testing
@testable import Payriff

// Fakes for device attestation (CONTRACT §21): App Attest, the key store, and order bodies that
// ask for it. No device calls and no Keychain.

/// A fake App Attest service: numbered keys, attestations and assertions, every call recorded,
/// scripted failures, and steps a test can hold until it releases them.
final class FakeAppAttestService: AppAttestService {
    enum Step: Sendable, Hashable {
        case generateKey, attestKey, generateAssertion
    }

    enum Call: Equatable, Sendable {
        case generateKey
        case attestKey(keyId: String, clientDataHash: Data)
        case generateAssertion(keyId: String, clientDataHash: Data)
    }

    /// What a failing call throws.
    enum Failure: Sendable {
        case service(AppAttestServiceError)
        /// An error that is not the service's.
        case other
    }

    struct OtherError: Error {}

    private struct State: Sendable {
        var supported: Bool
        var calls: [Call] = []
        var keys = 0
        var assertions = 0
        var failures: [Step: [Failure]] = [:]
        var held: Set<Step> = []
        var waiters: [Step: [CheckedContinuation<Void, Never>]] = [:]
    }

    private let state: OSAllocatedUnfairLock<State>

    init(supported: Bool = true) {
        state = OSAllocatedUnfairLock(initialState: State(supported: supported))
    }

    /// The key id of the `n`th generated key: base64, as Apple's are.
    static func keyId(_ n: Int) -> String { Data("App-Attest-Key-\(n)".utf8).base64EncodedString() }
    /// The attestation object of `keyId`.
    static func attestation(_ keyId: String) -> Data { Data("ATTESTATION-OF-\(keyId)".utf8) }
    /// The `n`th assertion.
    static func assertion(_ n: Int) -> Data { Data("ASSERTION-NUMBER-\(n)".utf8) }

    var isSupported: Bool { state.withLock { $0.supported } }
    var calls: [Call] { state.withLock { $0.calls } }
    var generatedKeys: Int { state.withLock { $0.keys } }
    var assertions: Int { state.withLock { $0.assertions } }

    func count(_ step: Step) -> Int {
        calls.filter {
            switch ($0, step) {
            case (.generateKey, .generateKey), (.attestKey, .attestKey), (.generateAssertion, .generateAssertion): return true
            default: return false
            }
        }.count
    }

    /// The next calls of `step` fail with `failures`, in order.
    func fail(_ step: Step, _ failures: Failure...) {
        state.withLock { $0.failures[step, default: []] += failures }
    }

    /// Calls of `step` wait until ``release(_:)``.
    func hold(_ step: Step) {
        state.withLock { _ = $0.held.insert(step) }
    }

    func release(_ step: Step) {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.held.remove(step)
            defer { state.waiters[step] = [] }
            return state.waiters[step] ?? []
        }
        waiters.forEach { $0.resume() }
    }

    /// How many calls of `step` wait.
    func waiting(_ step: Step) -> Int {
        state.withLock { $0.waiters[step]?.count ?? 0 }
    }

    func generateKey() async throws -> String {
        try await enter(.generateKey, .generateKey)
        return state.withLock { state in
            state.keys += 1
            return Self.keyId(state.keys)
        }
    }

    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try await enter(.attestKey, .attestKey(keyId: keyId, clientDataHash: clientDataHash))
        return Self.attestation(keyId)
    }

    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try await enter(.generateAssertion, .generateAssertion(keyId: keyId, clientDataHash: clientDataHash))
        return state.withLock { state in
            state.assertions += 1
            return Self.assertion(state.assertions)
        }
    }

    private func enter(_ step: Step, _ call: Call) async throws {
        let failure = state.withLock { state -> Failure? in
            state.calls.append(call)
            guard var queue = state.failures[step], !queue.isEmpty else { return nil }
            let failure = queue.removeFirst()
            state.failures[step] = queue
            return failure
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let waits = state.withLock { state -> Bool in
                guard state.held.contains(step) else { return false }
                state.waiters[step, default: []].append(continuation)
                return true
            }
            if !waits { continuation.resume() }
        }
        switch failure {
        case .service(let error)?: throw error
        case .other?: throw OtherError()
        case nil: return
        }
    }
}

/// Key ids in memory, per Keychain account, like the Keychain; every operation is recorded in
/// order.
final class MemoryAppAttestKeyStore: AppAttestKeyStore {
    enum Operation: Equatable, Sendable {
        case read(String), write(String), delete(String)
    }

    private let keys: OSAllocatedUnfairLock<[String: String]>
    private let writes = OSAllocatedUnfairLock(initialState: 0)
    private let log = OSAllocatedUnfairLock(initialState: [Operation]())

    init(_ keys: [String: String] = [:]) {
        self.keys = OSAllocatedUnfairLock(initialState: keys)
    }

    var all: [String: String] { keys.withLock { $0 } }
    var writeCount: Int { writes.withLock { $0 } }
    /// Every read, write and delete so far, by account, in order.
    var operations: [Operation] { log.withLock { $0 } }

    func keyId(forAccount account: String) -> String? {
        log.withLock { $0.append(.read(account)) }
        return keys.withLock { $0[account] }
    }

    @discardableResult
    func setKeyId(_ keyId: String, forAccount account: String) -> Bool {
        log.withLock { $0.append(.write(account)) }
        writes.withLock { $0 += 1 }
        keys.withLock { $0[account] = keyId }
        return true
    }

    func deleteKeyId(forAccount account: String) {
        log.withLock { $0.append(.delete(account)) }
        keys.withLock { $0[account] = nil }
    }
}

/// An attestor of fakes, with a manual clock: its 10 s run only when a test moves time.
struct AttestationFixture {
    let service: FakeAppAttestService
    let keys: MemoryAppAttestKeyStore
    let clock: FakeClock
    let attestor: AppAttestor

    init(supported: Bool = true, keys: [String: String] = [:]) {
        service = FakeAppAttestService(supported: supported)
        self.keys = MemoryAppAttestKeyStore(keys)
        clock = FakeClock(autoAdvance: false)
        attestor = AppAttestor(service: service, keyStore: self.keys, clock: clock)
    }
}

/// Values of device attestation tests.
enum AttestationFixtures {
    static let challenge = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
    static let host = "api.payriff.com"
    /// The publishable key of the harnesses' clients.
    static let publishableKey = "pr_pk_live_TEST"
    /// The Keychain account of `publishableKey` on `host`, as `attestation.json` →
    /// `registration.keychain.accountExamples` gives it (CONTRACT §21.5).
    static let account = "api.payriff.com/5983ada8884f36888a27970103c33c25cc38335fab2ee71cec27ce35d49c6826"

    /// The `mobileAttestation` of an order that asks for it.
    static let field = #"{"mode":"enforce","challenge":"\#(challenge)","androidCloudProjectNumber":"123456789012"}"#

    /// `clientData` of the harness order `o1` (CONTRACT §21.3).
    static var clientData: Data { AttestationBinding.clientData(challenge: challenge, orderId: "o1") }

    /// A registration answer.
    static let registered = CardBodies.envelope("{}")

    /// A Client API client whose key registration answers `registration` (the last answer
    /// repeats), with the API on `baseURL` and `publishableKey`.
    static func client(
        registration: [RoutedClientAPI.Reply] = [registered],
        baseURL: String = "https://api.payriff.com",
        publishableKey: String = publishableKey,
        logsHTTPDetails: Bool = false
    ) -> (client: ClientAPIClient, api: RoutedClientAPI) {
        let api = RoutedClientAPI([.appAttestKey: registration])
        let client = ClientAPIClient(
            baseURL: baseURL,
            credentials: ClientCredentials(publishableKey: publishableKey, clientSecret: "pr_cs_TEST"),
            appId: "com.payriff.example.ios",
            transport: api.transport,
            clock: FakeClock(),
            logsHTTPDetails: logsHTTPDetails
        )
        return (client, api)
    }

    /// The attestation headers of a request, by lower-cased name.
    static func attestationHeaders(_ request: URLRequest) -> [String: String] {
        let names: Set<String> = [
            AttestationHeader.platform, AttestationHeader.error, AttestationHeader.keyId,
            AttestationHeader.assertion, AttestationHeader.clientData, AttestationHeader.token,
        ].reduce(into: []) { $0.insert($1.lowercased()) }
        var headers: [String: String] = [:]
        for (name, value) in request.allHTTPHeaderFields ?? [:] where names.contains(name.lowercased()) {
            headers[name.lowercased()] = value
        }
        return headers
    }

    /// The headers of an attempt that sent the `n`th assertion of `keyId`.
    static func assertionHeaders(keyId: String, assertion n: Int, orderId: String = "o1") -> [String: String] {
        [
            "x-integrity-platform": "ios",
            "x-app-attest-key-id": keyId,
            "x-app-attest-assertion": FakeAppAttestService.assertion(n).base64EncodedString(),
            "x-app-attest-client-data": AttestationBinding.clientData(challenge: challenge, orderId: orderId).base64EncodedString(),
        ]
    }

    /// The headers of an attempt that sent `X-Integrity-Error`.
    static func errorHeaders(_ reason: String) -> [String: String] {
        ["x-integrity-platform": "ios", "x-integrity-error": reason]
    }
}

extension CardBodies {
    /// An order that asks for device attestation with `field` as its `mobileAttestation`.
    static func attestedOrder(status: String = "CREATED", methods: [String] = ["CARD"], field: String = AttestationFixtures.field) -> RoutedClientAPI.Reply {
        let list = methods.map { "\"\($0)\"" }.joined(separator: ",")
        return envelope(#"{"orderId":"o1","amount":10.5,"currency":"AZN","description":"Order #42","merchantName":"Test Merchant","status":"\#(status)","language":"AZ","paymentMethods":[\#(list)],"mobileAttestation":\#(field)}"#)
    }
}
