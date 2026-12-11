import Foundation
import Testing
@testable import Payriff

/// Device attestation tests that touch process-wide state (`PayriffLogger`, `Payriff.services`);
/// they run in the serialized "Global state" suite.
extension GlobalStateTests {
    @Test("Device attestation logs (CONTRACT §21.8): only the allowed lines; the challenge, the key id, the attestation, the assertions and clientData never appear, and the four headers show as <redacted>")
    func attestationLogs() async throws {
        typealias Bodies = CardBodies
        let recorder = LogRecorder()
        recorder.install()
        PayriffLogger.isEnabled = true
        defer {
            PayriffLogger.onLog = nil
            PayriffLogger.isEnabled = false
        }
        // A challenge of this test only, so that no other suite's entries can match it.
        let challenge = "LogTestChallenge_q7Zx-0123456789abcdefABCDE"
        let field = #"{"mode":"enforce","challenge":"\#(challenge)","androidCloudProjectNumber":"123456789012"}"#

        // A key registration, an assertion, a 429 and a fresh assertion, with the HTTP details.
        let registering = CardFlowHarness(
            [
                .order: [Bodies.attestedOrder(field: field)], .appAttestKey: [AttestationFixtures.registered],
                .pay: [Bodies.error(429, code: "01000"), Bodies.checkStatus], .status: [Bodies.status("APPROVED")],
            ],
            logsHTTPDetails: true
        )
        #expect(try await registering.run().type == "success")
        // Not requested, and 14032.
        let required = CardFlowHarness([.order: [Bodies.order()], .pay: [Bodies.error(403, code: "14032", message: "Device attestation required")]], logsHTTPDetails: true)
        #expect(try await required.run().error?.code == .paymentFailed)
        // App Attest unsupported.
        let unsupported = CardFlowHarness(
            [.order: [Bodies.attestedOrder(field: field)], .pay: [Bodies.checkStatus], .status: [Bodies.status("APPROVED")]],
            attestation: AttestationFixture(supported: false),
            logsHTTPDetails: true
        )
        #expect(try await unsupported.run().type == "success")

        let entries = recorder.all
        let messages = entries.map(\.message)
        let keyId = FakeAppAttestService.keyId(1)
        let clientData = AttestationBinding.clientData(challenge: challenge, orderId: "o1")
        let secrets = [
            challenge,
            keyId, "App-Attest-Key-1",
            FakeAppAttestService.attestation(keyId).base64EncodedString(), "ATTESTATION-OF",
            FakeAppAttestService.assertion(1).base64EncodedString(), FakeAppAttestService.assertion(2).base64EncodedString(), "ASSERTION-NUMBER",
            clientData.base64EncodedString(), String(decoding: clientData, as: UTF8.self),
            AttestationBinding.sha256(clientData).base64EncodedString(),
            AttestationBinding.attestationClientDataHash(challenge: challenge).base64EncodedString(),
        ]
        for message in messages {
            for secret in secrets {
                #expect(!message.contains(secret), "a log entry shows \(secret)")
            }
        }

        // The debug HTTP lines: the four headers as <redacted>; the platform and the error as they are.
        let attestedPays = messages.filter { $0.hasPrefix("HTTP request") && $0.contains(#""X-App-Attest-Assertion": "<redacted>""#) }
        #expect(attestedPays.count == 2, "both attempts")
        for entry in attestedPays {
            #expect(entry.contains(#""X-App-Attest-Key-Id": "<redacted>""#))
            #expect(entry.contains(#""X-App-Attest-Client-Data": "<redacted>""#))
            #expect(entry.contains(#""X-Integrity-Platform": "ios""#))
        }
        #expect(messages.contains { $0.hasPrefix("HTTP request") && $0.contains(#""X-Integrity-Error": "APP_ATTEST_UNSUPPORTED""#) })
        // GET order's challenge, and the registration's key id and attestation, as ***(<length>).
        #expect(messages.contains { $0.hasPrefix("HTTP response") && $0.contains(#""challenge": "***(\#(challenge.utf16.count))""#) && $0.contains(#""mode": "enforce""#) })
        #expect(messages.contains {
            $0.hasPrefix("HTTP request") && $0.contains("/app-attest-key")
                && $0.contains(#""keyId": "***(\#(keyId.utf16.count))""#)
                && $0.contains(#""attestation": "***(\#(FakeAppAttestService.attestation(keyId).base64EncodedString().utf16.count))""#)
        })

        // The allowed lines, at their levels.
        func logged(_ level: PayriffLogLevel, _ message: String) -> Bool {
            entries.contains { $0.level == level && $0.message == message }
        }
        #expect(logged(.info, "Device attestation: not requested"))
        #expect(logged(.info, "Device attestation: App Attest key registered"))
        #expect(logged(.info, "Device attestation: App Attest assertion ready"))
        #expect(logged(.warning, "Device attestation failed: APP_ATTEST_UNSUPPORTED"))
        #expect(logged(.warning, "Payriff requires device attestation for this payment (14032)."))
        for message in messages where message.hasPrefix("Device attestation") {
            let allowed = [
                "Device attestation: not requested", "Device attestation: App Attest key registered",
                "Device attestation: App Attest assertion ready",
            ].contains(message) || message.hasPrefix("Device attestation failed: APP_ATTEST_")
            #expect(allowed, "\(message)")
        }
    }

    @Test("readOrder with preparingAttestation warms App Attest up in the background: once per host and publishable key, only for an open order; retrieveOrder never does")
    func attestationWarmUp() async throws {
        typealias Bodies = CardBodies
        // The configured publishable key's account on api.payriff.com (CONTRACT §21.5).
        let account = AppAttestKeyAccount.account(host: AttestationFixtures.host, publishableKey: Self.publishableKey)
        let attestation = AttestationFixture()
        let api = RoutedClientAPI([.order: [Bodies.attestedOrder()], .appAttestKey: [AttestationFixtures.registered]])
        Payriff.services.transport = api.transport
        Payriff.services.appAttestor = attestation.attestor
        Payriff.configure(PayriffConfig(publishableKey: Self.publishableKey, environment: .production))
        defer { Payriff.reset() }

        let order = try await Payriff.retrieveOrder(orderId: "o1", clientSecret: Self.clientSecret)
        #expect(order.orderId == "o1")
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(api.requests(.appAttestKey).isEmpty, "retrieveOrder never warms up")

        let read = try await Payriff.readOrder(orderId: " o1 ", clientSecret: Self.clientSecret, preparingAttestation: true)
        #expect(read.attestation?.challenge == AttestationFixtures.challenge)
        #expect(read.order == order)
        try await waitUntil(timeout: 10, "the warm-up") { attestation.keys.all[account] != nil }
        #expect(attestation.keys.all.keys.sorted() == [account])
        #expect(api.requests(.appAttestKey).count == 1)
        #expect(api.requests(.appAttestKey).first?.value(forHTTPHeaderField: "X-Payriff-Sdk") == "s." + Payriff.version)
        #expect(api.requests(.appAttestKey).first?.url?.path == "/api/v3/client/orders/o1/app-attest-key", "the trimmed order id")
        #expect(attestation.service.count(.generateAssertion) == 0, "a warm-up never asserts")
        _ = try await Payriff.readOrder(orderId: "o1", clientSecret: Self.clientSecret, preparingAttestation: true)
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(api.requests(.appAttestKey).count == 1, "a stored key is not registered again")

        // An order that cannot be paid any more does not warm up.
        let paid = AttestationFixture()
        let paidAPI = RoutedClientAPI([.order: [Bodies.attestedOrder(status: "APPROVED")], .appAttestKey: [AttestationFixtures.registered]])
        Payriff.services.transport = paidAPI.transport
        Payriff.services.appAttestor = paid.attestor
        _ = try await Payriff.readOrder(orderId: "o1", clientSecret: Self.clientSecret, preparingAttestation: true)
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(paidAPI.requests(.appAttestKey).isEmpty && paid.service.calls.isEmpty)
    }
}
