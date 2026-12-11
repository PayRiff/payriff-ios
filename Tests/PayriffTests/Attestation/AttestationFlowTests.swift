import Foundation
import Testing
@testable import Payriff

/// Device attestation in the card and Apple Pay flows (CONTRACT §21), end to end with fakes for
/// App Attest, the Keychain and the Client API.
@MainActor
@Suite("Device attestation flows")
struct AttestationFlowTests {
    typealias Bodies = CardBodies

    private static let account = AttestationFixtures.account
    private static func keyId(_ n: Int) -> String { FakeAppAttestService.keyId(n) }

    /// A card payment of an order that asks for attestation, paid at once.
    private func cardHarness(
        pay: [RoutedClientAPI.Reply] = [Bodies.checkStatus],
        registration: [RoutedClientAPI.Reply] = [AttestationFixtures.registered],
        attestation: AttestationFixture = AttestationFixture()
    ) -> CardFlowHarness {
        CardFlowHarness(
            [.order: [Bodies.attestedOrder()], .appAttestKey: registration, .pay: pay, .status: [Bodies.status("APPROVED")]],
            attestation: attestation
        )
    }

    /// A client on the harness's fake Client API.
    private func client(_ api: RoutedClientAPI) -> ClientAPIClient {
        ClientAPIClient(
            baseURL: "https://api.payriff.com",
            credentials: ClientCredentials(publishableKey: "pr_pk_live_TEST", clientSecret: "pr_cs_TEST"),
            appId: "com.payriff.example.ios",
            transport: api.transport,
            clock: FakeClock()
        )
    }

    // MARK: The key

    @Test("Card: the first payment registers a key (generateKey, attestKey, POST app-attest-key), stores it for the host, then asserts; /pay carries the three headers")
    func registersThenAsserts() async throws {
        let harness = cardHarness()
        #expect(try await harness.run().type == "success")
        #expect(harness.api.routes == [.order, .appAttestKey, .pay, .status])
        let pay = try #require(harness.api.requests(.pay).first)
        #expect(AttestationFixtures.attestationHeaders(pay) == AttestationFixtures.assertionHeaders(keyId: Self.keyId(1), assertion: 1))
        #expect(harness.attestation.keys.all == [Self.account: Self.keyId(1)])
        #expect(harness.attestation.service.calls == [
            .generateKey,
            .attestKey(keyId: Self.keyId(1), clientDataHash: AttestationBinding.attestationClientDataHash(challenge: AttestationFixtures.challenge)),
            .generateAssertion(keyId: Self.keyId(1), clientDataHash: AttestationBinding.sha256(AttestationFixtures.clientData)),
        ])
        // The rest of the request is as without attestation.
        #expect(pay.httpBody == Data(#"{"method":"CARD","encryptedMessage":"RU5DUllQVEVELU1FU1NBR0U="}"#.utf8))
        #expect(pay.value(forHTTPHeaderField: "x-secret-key") == CardFlowHarness.encrypted.wrappedKey)
        #expect(pay.value(forHTTPHeaderField: "X-Idempotency-Key") == CardFlowHarness.idempotencyKey)
    }

    @Test("A stored key is used without registering; the next payment asserts again with it, a fresh assertion each time")
    func storedKey() async throws {
        let attestation = AttestationFixture(keys: [Self.account: "U3RvcmVkS2V5"])
        let first = cardHarness(attestation: attestation)
        #expect(try await first.run().type == "success")
        #expect(first.api.routes == [.order, .pay, .status])
        #expect(AttestationFixtures.attestationHeaders(try #require(first.api.requests(.pay).first)) == AttestationFixtures.assertionHeaders(keyId: "U3RvcmVkS2V5", assertion: 1))
        let second = cardHarness(attestation: attestation)
        #expect(try await second.run().type == "success")
        #expect(AttestationFixtures.attestationHeaders(try #require(second.api.requests(.pay).first)) == AttestationFixtures.assertionHeaders(keyId: "U3RvcmVkS2V5", assertion: 2))
        #expect(attestation.service.count(.generateKey) == 0)
        #expect(attestation.keys.writeCount == 0)
    }

    @Test("A failed registration stores nothing, and the payment goes on with X-Integrity-Error; the next attempt registers again")
    func failedRegistration() async throws {
        let rejected = cardHarness(registration: [Bodies.error(403, code: "14030", message: "Device integrity check failed")])
        #expect(try await rejected.run().type == "success", "the backend decides; the SDK never blocks the payment")
        #expect(AttestationFixtures.attestationHeaders(try #require(rejected.api.requests(.pay).first)) == AttestationFixtures.errorHeaders("APP_ATTEST_ERROR:REGISTRATION_REJECTED"))
        #expect(rejected.attestation.keys.all.isEmpty)

        let failing = cardHarness(pay: [Bodies.error(429, code: "01000"), Bodies.checkStatus], registration: [.network, AttestationFixtures.registered])
        #expect(try await failing.run().type == "success")
        let pays = failing.api.requests(.pay)
        #expect(pays.map(AttestationFixtures.attestationHeaders) == [
            AttestationFixtures.errorHeaders("APP_ATTEST_ERROR:REGISTRATION_FAILED"),
            AttestationFixtures.assertionHeaders(keyId: Self.keyId(2), assertion: 1),
        ])
        #expect(failing.api.routes == [.order, .appAttestKey, .pay, .appAttestKey, .pay, .status])
        #expect(failing.attestation.keys.all == [Self.account: Self.keyId(2)])
    }

    @Test("App Attest unsupported (the simulator): X-Integrity-Error APP_ATTEST_UNSUPPORTED, nothing is called, the payment goes on")
    func unsupported() async throws {
        let harness = cardHarness(attestation: AttestationFixture(supported: false))
        #expect(try await harness.run().type == "success")
        #expect(AttestationFixtures.attestationHeaders(try #require(harness.api.requests(.pay).first)) == AttestationFixtures.errorHeaders("APP_ATTEST_UNSUPPORTED"))
        #expect(harness.api.routes == [.order, .pay, .status])
        #expect(harness.attestation.service.calls.isEmpty)
    }

    @Test("DCError.invalidKey on the assertion: the stored key id is deleted, one new key is registered, and the assertion is made again")
    func invalidKeyOnce() async throws {
        let attestation = AttestationFixture(keys: [Self.account: "R29uZUtleQ=="])
        attestation.service.fail(.generateAssertion, .service(.deviceCheck(code: AppAttestServiceError.invalidKeyCode)))
        let harness = cardHarness(attestation: attestation)
        #expect(try await harness.run().type == "success")
        let clientDataHash = AttestationBinding.sha256(AttestationFixtures.clientData)
        #expect(attestation.service.calls == [
            .generateAssertion(keyId: "R29uZUtleQ==", clientDataHash: clientDataHash),
            .generateKey,
            .attestKey(keyId: Self.keyId(1), clientDataHash: AttestationBinding.attestationClientDataHash(challenge: AttestationFixtures.challenge)),
            .generateAssertion(keyId: Self.keyId(1), clientDataHash: clientDataHash),
        ])
        #expect(harness.api.routes == [.order, .appAttestKey, .pay, .status])
        #expect(AttestationFixtures.attestationHeaders(try #require(harness.api.requests(.pay).first)) == AttestationFixtures.assertionHeaders(keyId: Self.keyId(1), assertion: 1))
        #expect(attestation.keys.all == [Self.account: Self.keyId(1)])
    }

    @Test("DCError.invalidKey again after the new key: only one re-registration; the attempt sends APP_ATTEST_ERROR:3")
    func invalidKeyTwice() async throws {
        let invalidKey = FakeAppAttestService.Failure.service(.deviceCheck(code: AppAttestServiceError.invalidKeyCode))
        let attestation = AttestationFixture(keys: [Self.account: "R29uZUtleQ=="])
        attestation.service.fail(.generateAssertion, invalidKey, invalidKey)
        let harness = cardHarness(attestation: attestation)
        #expect(try await harness.run().type == "success")
        #expect(attestation.service.count(.generateKey) == 1, "one new key")
        #expect(attestation.service.count(.generateAssertion) == 2)
        #expect(AttestationFixtures.attestationHeaders(try #require(harness.api.requests(.pay).first)) == AttestationFixtures.errorHeaders("APP_ATTEST_ERROR:3"))
        #expect(harness.api.requests(.appAttestKey).count == 1)
    }

    // MARK: The 10 s of each attempt (CONTRACT §21.5)

    @Test("The 10 s count from the start of the attempt's step: a slow GET order does not count, and a held assertion gives TIMEOUT after 10 s; the payment goes on")
    func timeLimitFromStepStart() async throws {
        let attestation = AttestationFixture(keys: [Self.account: "U3RvcmVkS2V5"])
        attestation.service.hold(.generateAssertion)
        let api = RoutedClientAPI([.order: [Bodies.attestedOrder()], .pay: [Bodies.checkStatus], .status: [Bodies.status("APPROVED")]])
        let clock = attestation.clock
        // GET order takes a minute on the attestation clock: it must not count.
        let transport = FakeTransport { request in
            if RoutedClientAPI.route(of: request) == .order { clock.advance(by: 60) }
            let (data, response) = try await api.transport.send(request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 500, data)
        }
        let flowClock = FakeClock()
        let flow = CardPaymentFlow(
            orderId: "o1",
            card: CardFlowHarness.card,
            apiHost: "api.payriff.com",
            dependencies: CardPaymentFlow.Dependencies(
                client: ClientAPIClient(
                    baseURL: "https://api.payriff.com",
                    credentials: ClientCredentials(publishableKey: "pr_pk_live_TEST", clientSecret: "pr_cs_TEST"),
                    appId: nil,
                    transport: transport,
                    clock: flowClock
                ),
                clock: flowClock,
                encrypt: { _ in CardFlowHarness.encrypted },
                checkDevice: { nil },
                appAttestor: attestation.attestor
            ),
            ui: FakeCardFlowUI()
        )
        let box = ResultBox()
        Task { @MainActor in box.result = await flow.run() }
        try await waitUntil(timeout: 10, "the held assertion and the step's timer") {
            attestation.service.waiting(.generateAssertion) == 1 && attestation.clock.pendingSleepers == 1
        }
        #expect(attestation.clock.now == 60)
        #expect(attestation.clock.sleeps == [10], "a full 10 s from the start of the step")
        attestation.clock.advance(by: 9.5)
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(api.requests(.pay).isEmpty, "not before 10 s")
        attestation.clock.advance(by: 0.5)
        try await waitUntil(timeout: 10, "the result") { box.result != nil }
        #expect(box.result?.type == "success")
        #expect(AttestationFixtures.attestationHeaders(try #require(api.requests(.pay).first)) == AttestationFixtures.errorHeaders("APP_ATTEST_ERROR:TIMEOUT"))
        attestation.service.release(.generateAssertion)
    }

    @MainActor
    final class ResultBox {
        var result: PayriffResult?
    }

    // MARK: Retries (CONTRACT §21.1)

    @Test("Every 429 retry and the network retry get a fresh assertion and a fresh 10 s, with the same bytes and idempotency key")
    func freshAssertionPerAttempt() async throws {
        let attestation = AttestationFixture()
        let clock = attestation.clock
        let api = RoutedClientAPI([
            .order: [Bodies.attestedOrder()], .appAttestKey: [AttestationFixtures.registered],
            .pay: [Bodies.error(429, code: "01000"), .json(429, ""), .network, Bodies.checkStatus], .status: [Bodies.status("APPROVED")],
        ])
        // Each /pay takes 9.9 s on the attestation clock: a budget shared by the attempts would run
        // out by the third one, so every assertion below shows each attempt has its own 10 s.
        let transport = FakeTransport { request in
            if RoutedClientAPI.route(of: request) == .pay { clock.advance(by: 9.9) }
            let (data, response) = try await api.transport.send(request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 500, data)
        }
        let flowClock = FakeClock()
        let flow = CardPaymentFlow(
            orderId: "o1",
            card: CardFlowHarness.card,
            apiHost: "api.payriff.com",
            dependencies: CardPaymentFlow.Dependencies(
                client: ClientAPIClient(
                    baseURL: "https://api.payriff.com",
                    credentials: ClientCredentials(publishableKey: "pr_pk_live_TEST", clientSecret: "pr_cs_TEST"),
                    appId: nil,
                    transport: transport,
                    clock: flowClock
                ),
                clock: flowClock,
                encrypt: { _ in CardFlowHarness.encrypted },
                makeIdempotencyKey: { CardFlowHarness.idempotencyKey },
                checkDevice: { nil },
                appAttestor: attestation.attestor
            ),
            ui: FakeCardFlowUI()
        )
        #expect(await flow.run().type == "success")
        let pays = api.requests(.pay)
        #expect(pays.count == 4, "429, 429, network error, then the answer")
        #expect(pays.map(AttestationFixtures.attestationHeaders) == (1...4).map { AttestationFixtures.assertionHeaders(keyId: Self.keyId(1), assertion: $0) })
        #expect(Set(pays.map(\.httpBody)).count == 1, "the same ciphertext")
        #expect(Set(pays.map { $0.value(forHTTPHeaderField: "X-Idempotency-Key") }) == [CardFlowHarness.idempotencyKey])
        #expect(api.requests(.appAttestKey).count == 1, "the key is registered once")
        #expect(attestation.clock.now > 3 * AppAttestor.timeLimit - 1, "about 30 s passed over the attempts")
        #expect(flowClock.sleeps.prefix(3) == [1, 2, 1], "the §16.3 retry delays are unchanged")
    }

    // MARK: /pay answers (CONTRACT §21.6)

    @Test("14031: the 14031 delete keeps a key stored meanwhile; the retry asserts with it and registers nothing")
    func keyUnknownKeepsNewerKey() async throws {
        let account = Self.account
        let attestation = AttestationFixture(keys: [account: "T2xkS2V5"])
        let keys = attestation.keys
        let api = RoutedClientAPI([
            .order: [Bodies.attestedOrder()],
            .pay: [Bodies.error(403, code: "14031", message: "App Attest key unknown"), Bodies.checkStatus],
            .status: [Bodies.status("APPROVED")],
        ])
        // A warm-up stored a newer key while the first /pay was on its way.
        let transport = FakeTransport { request in
            if RoutedClientAPI.route(of: request) == .pay, keys.keyId(forAccount: account) == "T2xkS2V5" {
                keys.setKeyId("TmV3ZXJLZXk=", forAccount: account)
            }
            let (data, response) = try await api.transport.send(request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 500, data)
        }
        let flowClock = FakeClock()
        let flow = CardPaymentFlow(
            orderId: "o1",
            card: CardFlowHarness.card,
            apiHost: "api.payriff.com",
            dependencies: CardPaymentFlow.Dependencies(
                client: ClientAPIClient(baseURL: "https://api.payriff.com", credentials: ClientCredentials(publishableKey: "pr_pk_live_TEST", clientSecret: "pr_cs_TEST"), appId: nil, transport: transport, clock: flowClock),
                clock: flowClock,
                encrypt: { _ in CardFlowHarness.encrypted },
                checkDevice: { nil },
                appAttestor: attestation.attestor
            ),
            ui: FakeCardFlowUI()
        )
        #expect(await flow.run().type == "success")
        #expect(api.routes == [.order, .pay, .pay, .status])
        #expect(api.requests(.pay).map { $0.value(forHTTPHeaderField: "X-App-Attest-Key-Id") } == ["T2xkS2V5", "TmV3ZXJLZXk="])
        #expect(keys.all == [Self.account: "TmV3ZXJLZXk="])
    }

    @Test("14030 is DEVICE_COMPROMISED with or without attestation; 14031 without attestation is the §16.3 mapping, without a retry")
    func payAnswersWithoutAttestation() async throws {
        let rejected = CardFlowHarness([.order: [Bodies.order()], .pay: [Bodies.error(403, code: "14030", message: "Device integrity check failed")]])
        #expect(try await rejected.run() == .failed(.deviceRefusedByPayriff(payriffCode: "14030")))
        #expect(rejected.api.routes == [.order, .pay])

        let unknown = CardFlowHarness([.order: [Bodies.order()], .pay: [Bodies.error(403, code: "14031", message: "App Attest key unknown")]])
        let error = try #require(try await unknown.run().error)
        #expect(error.code == .paymentFailed && error.message == "App Attest key unknown" && error.payriffCode == "14031")
        #expect(unknown.api.routes == [.order, .pay], "no new key and no retry without attestation")
        #expect(unknown.attestation.service.calls.isEmpty)
    }

    // MARK: Apple Pay (CONTRACT §17.7, §21.1)

    @Test("Apple Pay: the token's /pay carries the attestation the view's read asked for; 14031 sends the same token again with a fresh assertion of a new key")
    func applePay() async throws {
        let order = OrderAttestation(challenge: AttestationFixtures.challenge, androidCloudProjectNumber: nil)
        let harness = ApplePayHarness(
            [
                .appAttestKey: [AttestationFixtures.registered],
                .pay: [Bodies.error(403, code: "14031", message: "App Attest key unknown"), Bodies.checkStatus],
                .status: [Bodies.status("APPROVED")],
            ],
            orderAttestation: order
        )
        try await harness.authorize()
        #expect(try await harness.result().type == "success")
        #expect(harness.api.routes == [.appAttestKey, .pay, .appAttestKey, .pay, .status], "the order is not read again")
        let pays = harness.api.requests(.pay)
        #expect(pays.map(AttestationFixtures.attestationHeaders) == [
            AttestationFixtures.assertionHeaders(keyId: Self.keyId(1), assertion: 1),
            AttestationFixtures.assertionHeaders(keyId: Self.keyId(2), assertion: 2),
        ])
        #expect(pays[0].httpBody == pays[1].httpBody, "the same wallet token")
        #expect(pays[0].value(forHTTPHeaderField: "X-Idempotency-Key") == pays[1].value(forHTTPHeaderField: "X-Idempotency-Key"))
        #expect(pays.allSatisfy { $0.value(forHTTPHeaderField: "x-secret-key") == nil })
        #expect(harness.sheet.completions == [.success])
    }

    @Test("Apple Pay: 14030 fails the sheet with DEVICE_COMPROMISED; without the order field nothing is attested")
    func applePayRejected() async throws {
        let order = OrderAttestation(challenge: AttestationFixtures.challenge, androidCloudProjectNumber: nil)
        let harness = ApplePayHarness(
            [.appAttestKey: [AttestationFixtures.registered], .pay: [Bodies.error(403, code: "14030", message: "Device integrity check failed")]],
            orderAttestation: order
        )
        try await harness.authorize()
        #expect(try await harness.result() == .failed(.deviceRefusedByPayriff(payriffCode: "14030")))
        #expect(harness.sheet.completions == [.failure])
        #expect(harness.api.requests(.pay).count == 1)
    }

    // MARK: One registration per host, and the warm-up (CONTRACT §21.2)

    @Test("A tap that finds a registration running joins it: one key, one POST app-attest-key")
    func tapJoinsWarmUp() async throws {
        let harness = cardHarness()
        let attestation = harness.attestation
        attestation.service.hold(.attestKey)
        let warmUp = attestation.attestor.prepare(challenge: AttestationFixtures.challenge, orderId: "o1", client: client(harness.api))
        try await waitUntil(timeout: 10, "the warm-up's registration") { attestation.service.waiting(.attestKey) == 1 }
        harness.start()
        try await waitUntil(timeout: 10, "the tap's step") { attestation.clock.pendingSleepers == 1 }
        #expect(attestation.service.count(.generateKey) == 1, "the tap joined the running registration")
        attestation.service.release(.attestKey)
        #expect(try await harness.finish().type == "success")
        await warmUp.value
        #expect(harness.api.requests(.appAttestKey).count == 1)
        #expect(attestation.service.count(.generateKey) == 1)
        #expect(AttestationFixtures.attestationHeaders(try #require(harness.api.requests(.pay).first)) == AttestationFixtures.assertionHeaders(keyId: Self.keyId(1), assertion: 1))
    }

    @Test("The warm-up registers only without a stored key and where App Attest works, and never asserts")
    func warmUp() async throws {
        let fresh = AttestationFixture()
        let freshAPI = RoutedClientAPI([.appAttestKey: [AttestationFixtures.registered]])
        await fresh.attestor.prepare(challenge: AttestationFixtures.challenge, orderId: "o1", client: client(freshAPI)).value
        #expect(fresh.keys.all == [Self.account: Self.keyId(1)])
        #expect(fresh.service.count(.generateAssertion) == 0)
        // Again: the key is stored.
        await fresh.attestor.prepare(challenge: AttestationFixtures.challenge, orderId: "o1", client: client(freshAPI)).value
        #expect(freshAPI.requests.count == 1)

        let unsupported = AttestationFixture(supported: false)
        let unsupportedAPI = RoutedClientAPI([.appAttestKey: [AttestationFixtures.registered]])
        await unsupported.attestor.prepare(challenge: AttestationFixtures.challenge, orderId: "o1", client: client(unsupportedAPI)).value
        #expect(unsupported.service.calls.isEmpty && unsupportedAPI.requests.isEmpty)

        // A failed warm-up stores nothing and reports nothing; the tap registers again.
        let failing = AttestationFixture()
        let failingAPI = RoutedClientAPI([.appAttestKey: [Bodies.error(500, code: "01000")]])
        await failing.attestor.prepare(challenge: AttestationFixtures.challenge, orderId: "o1", client: client(failingAPI)).value
        #expect(failing.keys.all.isEmpty)
    }

    @Test("The attestation of a payment never shows the challenge or a key id in its description")
    func descriptions() {
        let attestation = PayAttestation(challenge: AttestationFixtures.challenge, attestor: AttestationFixture().attestor)
        var dumped = ""
        dump(attestation, to: &dumped)
        for text in ["\(attestation)", dumped] {
            #expect(!text.contains(AttestationFixtures.challenge), "\(text)")
        }
    }
}
