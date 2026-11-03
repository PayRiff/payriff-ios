import Foundation
import Testing
@testable import Payriff

/// Apple Pay tests that touch process-wide state (`Payriff.configure`, `PayriffLogger`); they run
/// in the serialized "Global state" suite.
extension GlobalStateTests {
    @Test("configure: an invalid Apple Pay configuration logs one warning and keeps Apple Pay off; the configuration stays valid for cards")
    func invalidApplePayConfiguration() async throws {
        Payriff.reset()
        let recorder = LogRecorder()
        recorder.install()
        defer { PayriffLogger.onLog = nil }
        let transport = FakeTransport(status: 200, body: #"{"code":"00000","payload":{"orderId":"o1","status":"CREATED","paymentMethods":["CARD","APPLE_PAY"]}}"#)
        Payriff.services.transport = transport

        for identifier in ["", "  ", "com.example.shop", "merchant.", "Merchant.com.example", "merchant.com.exa mple"] {
            recorder.clear()
            let config = PayriffConfig(
                publishableKey: Self.publishableKey,
                environment: .sandbox,
                enableLogging: true,
                applePay: PayriffApplePayConfig(merchantIdentifier: identifier)
            )
            Payriff.configure(config)
            // Other suites may log while logging is on; only configure's own warnings count.
            let warnings = recorder.all.filter { $0.level == .warning && $0.message.hasPrefix("Invalid") }.map(\.message)
            #expect(warnings.count == 1, "one warning for \(identifier.debugDescription)")
            #expect(warnings.first?.hasPrefix("Invalid Apple Pay configuration: merchantIdentifier must") == true)
            #expect(!warnings.contains { $0.hasPrefix("Invalid configuration:") }, "the configuration itself is valid")
            #expect(recorder.contains("applePay=invalid"))
            #expect(config.description.hasSuffix("applePay: invalid)"))
            // Card calls are unaffected.
            _ = try await Payriff.retrieveOrder(orderId: "o1", clientSecret: Self.clientSecret)
        }
        #expect(transport.requests.count == 6)

        recorder.clear()
        let valid = PayriffConfig(
            publishableKey: Self.publishableKey,
            environment: .sandbox,
            enableLogging: true,
            applePay: PayriffApplePayConfig(merchantIdentifier: " merchant.com.example.shop ", merchantName: "Shop")
        )
        Payriff.configure(valid)
        #expect(!recorder.all.contains { $0.level == .warning && $0.message.hasPrefix("Invalid") })
        #expect(recorder.contains("Configured Payriff \(Payriff.version): environment=sandbox region=az publishableKey=set language=device applePay=merchant.com.example.shop"))
        #expect(valid.description.hasSuffix("allowCompromisedDevices: false, applePay: merchant.com.example.shop)"), "merchant identifiers are not secret")
        #expect(!valid.description.contains("GLOBALTEST123"))

        recorder.clear()
        Payriff.configure(PayriffConfig(publishableKey: Self.publishableKey, applePay: PayriffApplePayConfig(merchantIdentifier: "x")))
        #expect(!recorder.all.contains { $0.message.hasPrefix("Invalid Apple Pay configuration") || $0.message.hasPrefix("Configured Payriff") }, "no entry without enableLogging")
        Payriff.configure(PayriffConfig(publishableKey: Self.publishableKey, enableLogging: true))
        #expect(recorder.contains("applePay=none"))
    }

    @Test(
        "Apple Pay logs never contain the token, the client secret or the publishable key; the HTTP details redact encryptedMessage",
        arguments: [false, true]
    )
    func applePayLogsAreRedacted(httpDetails: Bool) async throws {
        Payriff.reset()
        let recorder = LogRecorder()
        recorder.install()
        PayriffLogger.isEnabled = true
        defer {
            PayriffLogger.isEnabled = false
            PayriffLogger.onLog = nil
        }
        let harness = ApplePayHarness(
            [.pay: [CardBodies.challenge], .status: [CardBodies.status("APPROVED")]],
            logsHTTPDetails: httpDetails
        )
        try await harness.authorize()
        try await harness.waitFor3DSSheet()
        let flow = try #require(harness.payment.flow)
        _ = flow.decideNavigation(to: CardBodies.callback, isMainFrame: true, inPopup: false)
        _ = flow.decideNavigation(to: CardBodies.merchantReturn, isMainFrame: true, inPopup: false)
        #expect(try await harness.result().isSuccess)

        let entries = recorder.all
        #expect(entries.contains { $0.message == "Apple Pay sheet: success" })
        let secrets = [
            WalletFixtures.applePayToken, "EC_v1", "3+f4oOTwPa6f1UZ6tG", "MIAGCSqGSIb3DQEHAqCAMIACAQEx",
            "MFkwEwYHKoZIzj0CAQ", "LbsUwAT6w1JV9tFXocU813TCHks", "pr_cs_TEST", "pr_pk_live_TEST", CardBodies.creq,
        ]
        for entry in entries {
            for secret in secrets {
                #expect(!entry.message.contains(secret), "log line contains a secret: \(entry.level.label)")
            }
        }
        let payEntry = entries.first { $0.message.hasPrefix("HTTP request\n") && $0.message.contains("/o1/pay") }
        #expect((payEntry != nil) == httpDetails)
        if let payEntry {
            #expect(payEntry.message.contains(#""method": "APPLE_PAY""#))
            #expect(payEntry.message.contains(#""encryptedMessage": "***(\#(WalletFixtures.applePayToken.utf16.count))""#))
            #expect(!payEntry.message.contains("x-secret-key"), "no x-secret-key for wallets")
        }
    }

    @Test("A running Apple Pay payment counts as a payment in progress; reset clears it")
    func applePayInProgress() {
        Payriff.reset()
        #expect(!Payriff.isPaymentInProgress)
        Payriff.activeApplePayPayment = ApplePayPayment(
            orderId: "o1",
            request: WalletFixtures.request,
            sheet: FakeApplePaySheet(),
            clock: FakeClock(autoAdvance: false),
            makeFlow: { _ in fatalError("not authorized in this test") }
        )
        #expect(Payriff.isPaymentInProgress)
        Payriff.reset()
        #expect(!Payriff.isPaymentInProgress)
        #expect(Payriff.services.applePay is PassKitApplePay, "reset restores PassKit")
    }
}
