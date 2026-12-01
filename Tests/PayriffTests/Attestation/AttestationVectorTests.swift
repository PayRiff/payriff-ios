import Foundation
import Security
import Testing
@testable import Payriff
#if canImport(DeviceCheck)
import DeviceCheck
#endif

/// Typed `spec/vectors/attestation.json` (CONTRACT §21).
struct AttestationVectors: Decodable, Sendable {
    struct Binding: Decodable, Sendable, CustomStringConvertible {
        let challenge: String
        let orderId: String
        let requestHash: String
        let attestationClientDataHashBase64: String
        let clientData: String
        let clientDataBase64: String
        let clientDataHashBase64: String
        var description: String { orderId }
    }

    struct OrderField: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let attest: Bool
        let challenge: String?
        let androidCloudProjectNumber: Int64?
        var description: String { name }
    }

    struct HeaderCase: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let platform: String
        let outcome: JSONAny
        let headers: [String: String]
        var description: String { name }
    }

    struct IOSError: Decodable, Sendable, CustomStringConvertible {
        let `case`: String
        let header: String
        var description: String { self.case }
    }

    struct AndroidError: Decodable, Sendable {
        let errorCode: String
        let header: String
    }

    struct PayError: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let status: Int
        let body: JSONAny
        let ios: JSONAny?
        let android: JSONAny?
        var description: String { name }
    }

    struct Registration: Decodable, Sendable {
        let method: String
        let path: String
        let headers: [String]
        let notSent: [String]
        let body: [String: String]
        let success: String
        let keychain: [String: JSONAny]
    }

    let description: String
    let timeLimitMs: Int
    let timeLimit: String
    let binding: [Binding]
    let orderField: [OrderField]
    let headers: [HeaderCase]
    let androidErrors: [AndroidError]
    let iosErrors: [IOSError]
    let payErrors: [PayError]
    let registration: Registration

    static let file: AttestationVectors? = try? JSONDecoder().decode(AttestationVectors.self, from: Vectors.data("attestation"))

    // Parameterized test arguments (empty when the file does not decode; the coverage test then fails).
    static var bindingCases: [Binding] { file?.binding ?? [] }
    static var orderFieldCases: [OrderField] { file?.orderField ?? [] }
    static var iosHeaderCases: [HeaderCase] { (file?.headers ?? []).filter { $0.platform == "ios" } }
    static var iosErrorCases: [IOSError] { file?.iosErrors ?? [] }
    static var payErrorCases: [PayError] { file?.payErrors ?? [] }

    /// The `orderField` payload named `name` as `JSONSerialization` reads it, as the Client API
    /// does: a JSON float stays a float.
    static func rawOrderPayload(_ name: String) throws -> [String: Any] {
        let object = try #require(try JSONSerialization.jsonObject(with: Vectors.data("attestation")) as? [String: Any])
        let cases = try #require(object["orderField"] as? [[String: Any]])
        let match = try #require(cases.first { $0["name"] as? String == name })
        return try #require(match["payload"] as? [String: Any])
    }
}

/// `attestation.json` (CONTRACT §21) on iOS: App Attest and the Keychain are fakes, the Client API
/// a fake transport. Android's rows (Play Integrity) are pinned here and asserted by the Android
/// and Flutter SDKs.
@MainActor
@Suite("Device attestation vectors")
struct AttestationVectorTests {
    typealias Bodies = CardBodies

    @Test("Every section decodes, with every case; the time limit is 10 s; Android's rows are pinned")
    func coverage() throws {
        let file = try #require(AttestationVectors.file)
        let raw = try #require(try JSONSerialization.jsonObject(with: Vectors.data("attestation")) as? [String: Any])
        for (name, count) in [
            ("binding", file.binding.count), ("orderField", file.orderField.count), ("headers", file.headers.count),
            ("androidErrors", file.androidErrors.count), ("iosErrors", file.iosErrors.count), ("payErrors", file.payErrors.count),
        ] {
            #expect(count > 0 && count == (raw[name] as? [Any])?.count, "\(name)")
        }
        #expect(TimeInterval(file.timeLimitMs) / 1000 == AppAttestor.timeLimit)
        #expect(file.timeLimit.contains("per HTTP attempt"), "documentation of CONTRACT §21.4 and §21.5")
        #expect(!file.androidErrors.contains { $0.errorCode.isEmpty || $0.header.isEmpty })
        #expect(file.headers.filter { $0.platform == "android" }.allSatisfy { $0.headers["X-Integrity-Platform"] == "android" })
        #expect(file.payErrors.allSatisfy { $0.status == 403 && $0.ios != nil })
    }

    // MARK: binding (CONTRACT §21.3)

    @Test("attestation.json binding: the clientData bytes, both App Attest hashes, and Android's requestHash", arguments: AttestationVectors.bindingCases)
    func binding(_ vector: AttestationVectors.Binding) {
        let clientData = AttestationBinding.clientData(challenge: vector.challenge, orderId: vector.orderId)
        #expect(clientData == Data(vector.clientData.utf8), "exactly these bytes")
        #expect(clientData.base64EncodedString() == vector.clientDataBase64)
        #expect(AttestationBinding.sha256(clientData).base64EncodedString() == vector.clientDataHashBase64)
        #expect(AttestationBinding.attestationClientDataHash(challenge: vector.challenge).base64EncodedString() == vector.attestationClientDataHashBase64)
        // Android's requestHash, from the same SHA-256: base64url without padding, 43 characters.
        let requestHash = AttestationBinding.sha256(Data("\(vector.challenge).\(vector.orderId)".utf8)).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        #expect(requestHash == vector.requestHash && requestHash.count == 43)
    }

    @Test("clientData writes \" and \\ with a backslash and control characters as lower-case \\u00xx; everything else stays as it is")
    func clientDataEscaping() {
        let cases: [(challenge: String, orderId: String, json: String)] = [
            (#"a"b"#, #"c\d"#, #"{"challenge":"a\"b","orderId":"c\\d"}"#),
            ("\u{0}\u{1F}\n\t\r", "x", #"{"challenge":"\u0000\u001f\u000a\u0009\u000d","orderId":"x"}"#),
            ("ə/ü\u{7F}\u{2028}😀<>", "Ə-1", "{\"challenge\":\"ə/ü\u{7F}\u{2028}😀<>\",\"orderId\":\"Ə-1\"}"),
        ]
        for (challenge, orderId, json) in cases {
            #expect(AttestationBinding.clientData(challenge: challenge, orderId: orderId) == Data(json.utf8), "\(json)")
        }
    }

    // MARK: orderField (CONTRACT §21.2)

    @Test("attestation.json orderField: attest or not, the challenge and the project number", arguments: AttestationVectors.orderFieldCases)
    func orderField(_ vector: AttestationVectors.OrderField) throws {
        let parsed = OrderAttestation.parse(try AttestationVectors.rawOrderPayload(vector.name))
        #expect((parsed != nil) == vector.attest)
        if vector.attest {
            #expect(parsed?.challenge == vector.challenge)
            #expect(parsed?.androidCloudProjectNumber == vector.androidCloudProjectNumber)
        }
    }

    @Test("The order read keeps mobileAttestation to itself: PayriffClientOrder is unchanged, and the challenge never shows in descriptions")
    func orderRead() async throws {
        let transport = FakeTransport(status: 200, body: #"{"code":"00000","payload":{"orderId":"o1","status":"CREATED","paymentMethods":["CARD"],"mobileAttestation":{"mode":"Monitor","challenge":"\#(AttestationFixtures.challenge)","androidCloudProjectNumber":123456789012.0}}}"#)
        let client = CardVectorTests.client(transport)
        let read = try await client.readOrder("o1").get()
        #expect(read.attestation?.challenge == AttestationFixtures.challenge)
        #expect(read.attestation?.androidCloudProjectNumber == nil, "a JSON float counts as missing")
        #expect(read.order == PayriffClientOrder(orderId: "o1", status: .created, rawStatus: "CREATED", paymentMethods: ["CARD"]))
        #expect(try await client.order("o1").get() == read.order)
        let attestation = try #require(read.attestation)
        var dumped = ""
        dump(attestation, to: &dumped)
        dump(read, to: &dumped)
        for text in ["\(attestation)", String(reflecting: attestation), "\(read)", dumped] {
            #expect(!text.contains(AttestationFixtures.challenge), "\(text)")
        }
        #expect(OrderAttestation.projectNumber("9223372036854775808") == nil, "beyond Int64")
        #expect(OrderAttestation.projectNumber("+12") == nil && OrderAttestation.projectNumber(" 12") == nil && OrderAttestation.projectNumber("") == nil)
        #expect(OrderAttestation.projectNumber(true) == nil)
        #expect(OrderAttestation.projectNumber("0012") == 12)
    }

    // MARK: headers (CONTRACT §21.5)

    /// Every failure, each once.
    static let failures: [AttestationFailure] = [.unsupported, .deviceCheck(1), .registrationRejected, .registrationFailed, .timeout, .unknown]

    @Test("attestation.json headers, iOS rows: the exact attestation headers of each outcome", arguments: AttestationVectors.iosHeaderCases)
    func headers(_ vector: AttestationVectors.HeaderCase) throws {
        let fields = try #require(vector.outcome.objectValue)
        let outcome: AttestationOutcome
        if let error = fields["error"]?.stringValue {
            outcome = .failed(try #require(Self.failures.first { $0.headerValue == error }))
        } else {
            let keyId = try #require(fields["keyId"]?.stringValue)
            let assertionBase64 = try #require(fields["assertionBase64"]?.stringValue)
            let clientDataBase64 = try #require(fields["clientDataBase64"]?.stringValue)
            outcome = .assertion(
                keyId: keyId,
                assertion: try #require(Data(base64Encoded: assertionBase64)),
                clientData: try #require(Data(base64Encoded: clientDataBase64))
            )
        }
        let headers = Dictionary(uniqueKeysWithValues: outcome.headers.map { ($0.name, $0.value) })
        #expect(headers == vector.headers)
        // The textual representations never show the key id or the assertion.
        var dumped = ""
        dump(outcome, to: &dumped)
        for text in ["\(outcome)", String(reflecting: outcome), dumped] {
            for value in vector.headers.values where value != "ios" && !value.hasPrefix("APP_ATTEST") {
                #expect(!text.contains(value), "\(text)")
            }
        }
    }

    @Test("attestation.json headers, not requested: without the order field the card and wallet /pay requests are exactly those of revision 13")
    func notRequested() async throws {
        let vector = try #require(AttestationVectors.file?.headers.first { $0.outcome == .string("notRequested") })
        #expect(vector.headers.isEmpty)

        let card = CardFlowHarness([.order: [Bodies.order()], .pay: [Bodies.checkStatus], .status: [Bodies.status("APPROVED")]])
        #expect(try await card.run().type == "success")
        #expect(card.api.routes == [.order, .pay, .status])
        let cardPay = try #require(card.api.requests(.pay).first)
        #expect(cardPay.allHTTPHeaderFields == [
            "Accept": "application/json",
            "Content-Type": "application/json",
            "X-Client-App-Id": "com.payriff.example.ios",
            "X-Client-Secret": "pr_cs_TEST",
            "X-Idempotency-Key": CardFlowHarness.idempotencyKey,
            "X-Public-Key": "pr_pk_live_TEST",
            "x-secret-key": CardFlowHarness.encrypted.wrappedKey,
        ])
        #expect(cardPay.httpBody == Data(#"{"method":"CARD","encryptedMessage":"RU5DUllQVEVELU1FU1NBR0U="}"#.utf8))
        #expect(cardPay.url?.absoluteString == "https://api.payriff.com/api/v3/client/orders/o1/pay")
        #expect(cardPay.httpMethod == "POST" && cardPay.timeoutInterval == 30)
        #expect(card.attestation.service.calls.isEmpty && card.attestation.keys.all.isEmpty)

        let wallet = ApplePayHarness([.pay: [Bodies.checkStatus], .status: [Bodies.status("APPROVED")]])
        try await wallet.authorize()
        #expect(try await wallet.result().type == "success")
        let walletPay = try #require(wallet.api.requests(.pay).first)
        var headers = try #require(walletPay.allHTTPHeaderFields)
        let idempotencyKey = headers.removeValue(forKey: "X-Idempotency-Key")
        #expect(UUID(uuidString: idempotencyKey ?? "") != nil, "a new UUID")
        #expect(headers == [
            "Accept": "application/json",
            "Content-Type": "application/json",
            "X-Client-App-Id": "com.payriff.example.ios",
            "X-Client-Secret": "pr_cs_TEST",
            "X-Public-Key": "pr_pk_live_TEST",
        ])
        #expect(walletPay.httpBody == ClientAPIClient.payBody(WalletToken(method: .applePay, text: WalletFixtures.applePayToken)))
        #expect(wallet.api.routes == [.pay, .status])
        #expect(wallet.attestation.service.calls.isEmpty)
    }

    // MARK: iosErrors (CONTRACT §21.5)

    /// Runs one attempt of `fixture` against a Client API whose registration answers `registration`.
    private func attest(_ fixture: AttestationFixture, registration: [RoutedClientAPI.Reply] = [AttestationFixtures.registered]) async -> (outcome: AttestationOutcome, api: RoutedClientAPI) {
        let (client, api) = AttestationFixtures.client(registration: registration)
        let outcome = await fixture.attestor.attest(challenge: AttestationFixtures.challenge, orderId: "o1", client: client)
        return (outcome, api)
    }

    private func errorHeader(_ outcome: AttestationOutcome) -> String? {
        outcome.headers.first { $0.name == AttestationHeader.error }?.value
    }

    @Test("attestation.json iosErrors: the X-Integrity-Error of each failure", arguments: AttestationVectors.iosErrorCases)
    func iosErrors(_ vector: AttestationVectors.IOSError) async throws {
        switch vector.case {
        case "DCAppAttestService.isSupported is false":
            let fixture = AttestationFixture(supported: false)
            let (outcome, api) = await attest(fixture)
            #expect(errorHeader(outcome) == vector.header)
            #expect(fixture.service.calls.isEmpty && api.requests.isEmpty, "nothing is tried")

        case "generateKey, attestKey or generateAssertion throws DCError":
            let steps: [(FakeAppAttestService.Step, Int)] = [(.generateKey, 0), (.attestKey, 4), (.generateAssertion, 1), (.generateAssertion, 2)]
            for (step, code) in steps {
                // An assertion needs a stored key; the others register one.
                let fixture = AttestationFixture(keys: step == .generateAssertion ? [AttestationFixtures.host: "S2V5"] : [:])
                fixture.service.fail(step, .service(.deviceCheck(code: code)))
                let (outcome, api) = await attest(fixture)
                #expect(errorHeader(outcome) == vector.header.replacingOccurrences(of: "{DCError.Code rawValue}", with: "\(code)"), "\(step)")
                #expect(api.requests(.appAttestKey).isEmpty, "\(step): nothing is registered")
                if step != .generateAssertion { #expect(fixture.keys.all.isEmpty) }
            }

        case "key registration answered 403":
            let fixture = AttestationFixture()
            let (outcome, api) = await attest(fixture, registration: [Bodies.error(403, code: "14030", message: "Device integrity check failed")])
            #expect(errorHeader(outcome) == vector.header)
            #expect(api.requests(.appAttestKey).count == 1)
            #expect(fixture.keys.all.isEmpty, "nothing is stored after a failed registration")
            #expect(fixture.service.count(.generateAssertion) == 0)

        case "key registration failed otherwise (other status, no response, bad envelope)":
            let replies: [RoutedClientAPI.Reply] = [
                Bodies.error(500, code: "01000"), .network, Bodies.error(200, code: "01000"), .json(200, "not json"),
                Bodies.error(404, code: "01000"), Bodies.error(401, code: "14010"), Bodies.error(429, code: "01000"), Bodies.error(400, code: "15400"),
            ]
            for reply in replies {
                let fixture = AttestationFixture()
                let (outcome, api) = await attest(fixture, registration: [reply])
                #expect(errorHeader(outcome) == vector.header, "\(reply)")
                #expect(api.requests(.appAttestKey).count == 1, "one request: neither 429 nor a network error is retried")
                #expect(fixture.keys.all.isEmpty, "nothing is stored after a failed registration")
            }

        case "the 10 s limit passed":
            let fixture = AttestationFixture()
            fixture.service.hold(.attestKey)
            let (client, api) = AttestationFixtures.client()
            let box = OutcomeBox()
            Task { @MainActor in box.outcome = await fixture.attestor.attest(challenge: AttestationFixtures.challenge, orderId: "o1", client: client) }
            try await waitUntil(timeout: 10, "the held attestKey and the 10 s timer") { fixture.service.waiting(.attestKey) == 1 && fixture.clock.pendingSleepers == 1 }
            #expect(fixture.clock.sleeps == [10])
            fixture.clock.advance(by: 9.5)
            try await Task.sleep(nanoseconds: 30_000_000)
            #expect(box.outcome == nil, "not before 10 s")
            fixture.clock.advance(by: 0.5)
            try await waitUntil(timeout: 10, "the timeout") { box.outcome != nil }
            #expect(errorHeader(try #require(box.outcome)) == vector.header)
            // The registration was not stopped: it finishes and stores the key for the next attempt.
            fixture.service.release(.attestKey)
            try await waitUntil(timeout: 10, "the late registration") { fixture.keys.all[AttestationFixtures.host] != nil }
            #expect(api.requests(.appAttestKey).count == 1)
            #expect(fixture.service.count(.generateAssertion) == 0, "no assertion is made for an attempt that gave up")

        case "any other error":
            for (step, failure) in [(FakeAppAttestService.Step.generateKey, FakeAppAttestService.Failure.other), (.generateAssertion, .service(.other))] {
                let fixture = AttestationFixture(keys: step == .generateAssertion ? [AttestationFixtures.host: "S2V5"] : [:])
                fixture.service.fail(step, failure)
                let (outcome, _) = await attest(fixture)
                #expect(errorHeader(outcome) == vector.header, "\(step)")
            }

        default:
            Issue.record("No scenario for iosErrors case \(vector.case)")
        }
    }

    @MainActor
    final class OutcomeBox {
        var outcome: AttestationOutcome?
    }

    #if canImport(DeviceCheck)
    @Test("DeviceCheck: a DCError keeps its code's raw value; invalidKey is 3; anything else is UNKNOWN")
    func deviceCheckErrors() {
        #expect(AppAttestServiceError.invalidKeyCode == DeviceCheckErrorCodes.invalidKey)
        #expect(DeviceCheckAppAttestService.mapped(DeviceCheckErrorCodes.error(DeviceCheckErrorCodes.invalidKey)) == .deviceCheck(code: 3))
        #expect(DeviceCheckAppAttestService.mapped(DeviceCheckErrorCodes.error(DeviceCheckErrorCodes.serverUnavailable)) == .deviceCheck(code: 4))
        #expect(DeviceCheckAppAttestService.mapped(NSError(domain: DeviceCheckErrorCodes.domain, code: 1)) == .deviceCheck(code: 1))
        #expect(DeviceCheckAppAttestService.mapped(URLError(.timedOut)) == .other)
        #expect(DeviceCheckAppAttestService.mapped(nil) == .other)
        #expect(AttestationFailure(AppAttestServiceError.deviceCheck(code: 4)).headerValue == "APP_ATTEST_ERROR:4")
        #expect(AttestationFailure(URLError(.timedOut)) == .unknown)
    }
    #endif

    // MARK: payErrors (CONTRACT §21.6)

    @Test("attestation.json payErrors, iOS: a card payment's result for each /pay answer", arguments: AttestationVectors.payErrorCases)
    func payErrors(_ vector: AttestationVectors.PayError) async throws {
        let reply = RoutedClientAPI.Reply.json(vector.status, String(decoding: try vector.body.jsonData(), as: UTF8.self))
        let ios = try #require(vector.ios?.objectValue)
        let message = try #require(vector.body.objectValue?["message"]?.stringValue)
        switch vector.name {
        case "14031 once":
            let harness = CardFlowHarness([
                .order: [Bodies.attestedOrder()], .appAttestKey: [AttestationFixtures.registered],
                .pay: [reply, Bodies.checkStatus], .status: [Bodies.status("APPROVED")],
            ])
            #expect(try await harness.run().type == "success")
            #expect(ios["action"]?.stringValue?.contains("retry /pay once") == true)
            #expect(harness.api.routes == [.order, .appAttestKey, .pay, .appAttestKey, .pay, .status])
            let pays = harness.api.requests(.pay)
            #expect(pays[0].httpBody == pays[1].httpBody, "the same ciphertext")
            #expect(pays.map { $0.value(forHTTPHeaderField: "X-Idempotency-Key") } == [CardFlowHarness.idempotencyKey, CardFlowHarness.idempotencyKey])
            #expect(pays.map { $0.value(forHTTPHeaderField: "x-secret-key") } == [CardFlowHarness.encrypted.wrappedKey, CardFlowHarness.encrypted.wrappedKey])
            #expect(AttestationFixtures.attestationHeaders(pays[0]) == AttestationFixtures.assertionHeaders(keyId: FakeAppAttestService.keyId(1), assertion: 1))
            #expect(AttestationFixtures.attestationHeaders(pays[1]) == AttestationFixtures.assertionHeaders(keyId: FakeAppAttestService.keyId(2), assertion: 2), "a new key and a fresh assertion")
            #expect(harness.attestation.keys.all == [AttestationFixtures.host: FakeAppAttestService.keyId(2)], "the unknown key was deleted")

        case "14031 again after the retry":
            let harness = CardFlowHarness([.order: [Bodies.attestedOrder()], .appAttestKey: [AttestationFixtures.registered], .pay: [reply]])
            let result = try await harness.run()
            let error = try #require(result.error)
            #expect(error.code.rawValue == ios["error"]?.stringValue)
            #expect(error == .deviceRefusedByPayriff(payriffCode: "14031"))
            #expect(error.message == "Card payments are not available on this device." && !error.isFatal && !error.isRetryable)
            #expect(harness.api.routes == [.order, .appAttestKey, .pay, .appAttestKey, .pay], "/pay once more, not twice")

        default:
            let harness = CardFlowHarness([.order: [Bodies.attestedOrder()], .appAttestKey: [AttestationFixtures.registered], .pay: [reply]])
            let error = try #require(try await harness.run().error)
            #expect(error.code.rawValue == ios["error"]?.stringValue)
            #expect(error.httpStatus == 403 && error.payriffCode == vector.body.objectValue?["code"]?.stringValue)
            #expect(!error.isFatal)
            #expect(harness.api.requests(.pay).count == 1, "no retry")
            #expect(!harness.api.routes.contains(.status))
            if error.code == .deviceCompromised {
                #expect(error.message == "Card payments are not available on this device.", "the message of CONTRACT §16.16")
                #expect(!error.isRetryable)
            } else {
                #expect(error.code == .paymentFailed)
                #expect(error.message == message, "the server's message")
            }
        }
    }

    // MARK: registration (CONTRACT §21.5)

    @Test("attestation.json registration: method, path, headers, the headers never sent, and the body; the key id is stored for the host")
    func registration() async throws {
        let vector = try #require(AttestationVectors.file?.registration)
        let fixture = AttestationFixture()
        let (client, api) = AttestationFixtures.client()
        let outcome = await fixture.attestor.attest(challenge: AttestationFixtures.challenge, orderId: "o1", client: client)
        let keyId = FakeAppAttestService.keyId(1)
        #expect(outcome == .assertion(keyId: keyId, assertion: FakeAppAttestService.assertion(1), clientData: AttestationFixtures.clientData))

        let request = try #require(api.requests(.appAttestKey).first)
        #expect(api.requests.count == 1)
        #expect(request.httpMethod == vector.method)
        let url = try #require(request.url)
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath == vector.path.replacingOccurrences(of: "{orderId}", with: "o1"))
        #expect(url.host == "api.payriff.com" && url.scheme == "https")
        for header in vector.headers {
            let parts = header.components(separatedBy: ": ")
            #expect(request.value(forHTTPHeaderField: parts[0])?.isEmpty == false, "\(parts[0])")
            if parts.count == 2 { #expect(request.value(forHTTPHeaderField: parts[0]) == parts[1]) }
        }
        let sent = Set((request.allHTTPHeaderFields ?? [:]).keys.map { $0.lowercased() })
        for name in vector.notSent + ["Origin", "Authorization"] {
            #expect(!sent.contains(name.lowercased()), "\(name) must not be sent")
        }
        #expect(sent == Set(vector.headers.map { $0.components(separatedBy: ": ")[0].lowercased() }), "exactly these headers")

        let body = try #require(request.httpBody)
        #expect(String(decoding: body, as: UTF8.self) == #"{"keyId":"\#(keyId)","attestation":"\#(FakeAppAttestService.attestation(keyId).base64EncodedString())"}"#)
        let fields = try #require(try JSONSerialization.jsonObject(with: body) as? [String: String])
        #expect(Set(fields.keys) == Set(vector.body.keys))
        let attestationBase64 = try #require(fields["attestation"])
        #expect(Data(base64Encoded: attestationBase64) == FakeAppAttestService.attestation(keyId), "standard base64")

        // The key was attested over SHA-256 of the challenge, the assertion over SHA-256 of clientData.
        #expect(fixture.service.calls == [
            .generateKey,
            .attestKey(keyId: keyId, clientDataHash: AttestationBinding.attestationClientDataHash(challenge: AttestationFixtures.challenge)),
            .generateAssertion(keyId: keyId, clientDataHash: AttestationBinding.sha256(AttestationFixtures.clientData)),
        ])
        #expect(vector.success.contains("00000"))
        #expect(fixture.keys.all == [AttestationFixtures.host: keyId])

        // Any 2xx with 00000 is a success.
        let created = AttestationFixture()
        _ = await created.attestor.attest(challenge: AttestationFixtures.challenge, orderId: "o1", client: AttestationFixtures.client(registration: [.json(201, #"{"code":"00000"}"#)]).client)
        #expect(created.keys.all == [AttestationFixtures.host: keyId])
    }

    @Test("The key id is kept per API host: a key of the sandbox host is not used for production, and each host registers its own")
    func keyPerHost() async throws {
        let fixture = AttestationFixture(keys: ["sb-api.payriff.com": "U2FuZGJveA=="])
        let production = AttestationFixtures.client()
        let outcome = await fixture.attestor.attest(challenge: AttestationFixtures.challenge, orderId: "o1", client: production.client)
        #expect(outcome.keyId == FakeAppAttestService.keyId(1))
        #expect(production.api.requests(.appAttestKey).count == 1)
        let sandbox = AttestationFixtures.client(baseURL: "https://sb-api.payriff.com")
        #expect(await fixture.attestor.attest(challenge: AttestationFixtures.challenge, orderId: "o1", client: sandbox.client).keyId == "U2FuZGJveA==")
        #expect(sandbox.api.requests.isEmpty, "the sandbox host has its key")
        let saudi = AttestationFixtures.client(baseURL: "https://api.gccpay.sa")
        #expect(await fixture.attestor.attest(challenge: AttestationFixtures.challenge, orderId: "o1", client: saudi.client).keyId == FakeAppAttestService.keyId(2))
        #expect(fixture.keys.all == [
            "sb-api.payriff.com": "U2FuZGJveA==",
            "api.payriff.com": FakeAppAttestService.keyId(1),
            "api.gccpay.sa": FakeAppAttestService.keyId(2),
        ])
        #expect(saudi.api.requests.first?.url?.host == "api.gccpay.sa")
    }

    @Test("attestation.json registration.keychain: the Keychain item of each API host")
    func keychainItem() throws {
        let keychain = try #require(AttestationVectors.file?.registration.keychain)
        #expect(keychain["class"] == .string("kSecClassGenericPassword"))
        #expect(keychain["service"] == .string(KeychainAppAttestKeyStore.service))
        #expect(keychain["accessible"] == .string("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly"))
        #expect(keychain["synchronizable"] == .bool(false))
        #expect(ClientAPIHost.allHosts == ["api.payriff.com", "sb-api.payriff.com", "api.gccpay.sa"])
        for host in ClientAPIHost.allHosts {
            let item = KeychainAppAttestKeyStore.itemQuery(host: host)
            let add = KeychainAppAttestKeyStore.addQuery(keyId: "S2V5", host: host)
            for query in [item, add] {
                #expect(query[kSecClass as String] as? String == kSecClassGenericPassword as String)
                #expect(query[kSecAttrService as String] as? String == "com.payriff.sdk.app-attest")
                #expect(query[kSecAttrAccount as String] as? String == host)
                #expect(query[kSecAttrSynchronizable as String] as? Bool == false)
                #expect(query[kSecUseDataProtectionKeychain as String] as? Bool == true)
            }
            #expect(add[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
            #expect(add[kSecValueData as String] as? Data == Data("S2V5".utf8), "the key id is the value")
            #expect(Set(add.keys) == Set(item.keys).union([kSecAttrAccessible as String, kSecValueData as String]))
        }
    }
}

#if canImport(DeviceCheck)
/// DeviceCheck's error codes, for the mapping test.
enum DeviceCheckErrorCodes {
    static let invalidKey = DCError.Code.invalidKey.rawValue
    static let serverUnavailable = DCError.Code.serverUnavailable.rawValue
    static let domain = DCErrorDomain

    static func error(_ code: Int) -> any Error {
        DCError(DCError.Code(rawValue: code) ?? .unknownSystemFailure)
    }
}
#endif
