import Foundation
import Testing
@testable import Payriff

/// The Apple Pay payment (CONTRACT §17.6–§17.8) end to end: a fake Apple Pay sheet, the real
/// ``ApplePayPayment`` and ``CardPaymentFlow``, a fake Client API, a manual clock and a fake 3DS UI.
@MainActor
@Suite("Apple Pay payment")
struct ApplePayFlowTests {
    typealias Bodies = CardBodies

    private static func paid(_ status: PayriffPaymentStatus) -> PayriffPayment {
        PayriffPayment(orderId: "o1", status: status, rawStatus: status.rawValue, amount: Decimal(string: "10.5", locale: Locale(identifier: "en_US_POSIX")), currency: "AZN")
    }

    @Test("The sheet shows the request; closing it without authorizing ends with closed, sends nothing and the SDK dismisses it")
    func closedWithoutPaying() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.checkStatus]])
        harness.start()
        try await waitUntil(timeout: 20, "the sheet") { harness.sheet.isShown }
        #expect(harness.sheet.request == WalletFixtures.request)
        harness.sheet.close()
        #expect(try await harness.finish() == .closed)
        #expect(harness.sheet.events == [.present, .finish, .dismiss])
        #expect(harness.api.requests.isEmpty)
        #expect(harness.clock.pendingSleepers == 0, "no budget without an authorization")
        #expect(harness.payment.flow == nil)
    }

    @Test("The sheet counts as up from presenting until it is gone, so the card form stays uncovered behind it (§16.0 item 4)")
    func presenceWhileTheSheetIsUp() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.checkStatus]])
        #expect(!harness.presence.isUp)
        harness.start()
        try await waitUntil(timeout: 20, "the sheet") { harness.sheet.isShown }
        #expect(harness.presence.isUp)
        harness.sheet.close()
        #expect(try await harness.finish() == .closed)
        #expect(!harness.presence.isUp)
        #expect(harness.presence.count == 0)
    }

    @Test("A sheet that cannot be shown does not stay counted as up")
    func presenceWhenTheSheetFails() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.checkStatus]])
        harness.sheet.presentSucceeds = false
        harness.start()
        _ = try await harness.result()
        #expect(!harness.presence.isUp)
        #expect(harness.presence.count == 0)
    }

    @Test("A sheet that cannot be shown is WALLET_FAILED with Apple Pay's message; nothing is sent")
    func presentationFails() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.checkStatus]])
        harness.sheet.presentSucceeds = false
        harness.start()
        let result = try await harness.result()
        #expect(result == .failed(PayriffError(code: .walletFailed, message: "Apple Pay could not be shown. Check the merchant identifier and the Apple Pay capability.")))
        #expect(result.error?.isRetryable == false && result.error?.isFatal == false)
        #expect(harness.sheet.events == [.present])
        #expect(harness.api.requests.isEmpty)
    }

    @Test("Empty paymentData, as on the simulator, is WALLET_FAILED: the sheet fails and goes away, nothing is sent")
    func missingPaymentData() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.checkStatus]])
        try await harness.authorize(Data())
        #expect(try await harness.result() == .failed(PayriffError(code: .walletFailed, message: "Apple Pay returned no payment data.")))
        #expect(harness.sheet.events == [.present, .authorize, .complete(.failure), .dismiss])
        #expect(harness.api.requests.isEmpty)
        #expect(harness.payment.flow == nil)
    }

    @Test("The handler is called exactly once per authorization; a second authorization is refused at once and never sent")
    func secondAuthorization() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.checkStatus], .status: [Bodies.status("APPROVED")]])
        try await harness.authorize()
        harness.sheet.authorize()
        #expect(harness.sheet.completions.first == .failure, "the second one, at once")
        #expect(try await harness.result() == .success(Self.paid(.approved)))
        #expect(harness.sheet.completions == [.failure, .success])
        #expect(harness.sheet.completionCount == 2, "once for each authorization")
        #expect(harness.api.requests(.pay).count == 1)
    }

    @Test("After a failure the SDK dismisses the sheet itself; a didFinish that follows changes nothing")
    func failureDismissesOnce() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.checkStatus], .status: [Bodies.status("DECLINED")]])
        harness.sheet.finishesAfterDismiss = true
        try await harness.authorize()
        #expect(try await harness.result() == .declined(Self.paid(.declined)))
        #expect(harness.sheet.events == [.present, .authorize, .complete(.failure), .dismiss, .finish])
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(harness.sheet.events.filter { $0 == .dismiss }.count == 1)
    }

    @Test("POST /pay: 429 and a network error are retried with the same token and idempotency key; another token gets a new key")
    func payRetries() async throws {
        let harness = ApplePayHarness([
            .pay: [Bodies.error(429, code: "01000"), .network, Bodies.checkStatus],
            .status: [Bodies.status("APPROVED")],
        ])
        try await harness.authorize()
        // The 429 backoff of 1 s and the network retry after 1 s, with the 20 s budget asleep too.
        for retry in 1...2 {
            try await waitUntil(timeout: 20, "retry \(retry)") { harness.clock.pendingSleepers == 2 }
            harness.clock.advance(by: 1)
        }
        #expect(try await harness.result() == .success(Self.paid(.approved)))
        let pays = harness.api.requests(.pay)
        #expect(pays.count == 3)
        #expect(Set(pays.map(\.httpBody)).count == 1, "the same bytes")
        let keys = Set(pays.compactMap { $0.value(forHTTPHeaderField: "X-Idempotency-Key") })
        #expect(keys.count == 1, "the same idempotency key for the retries")
        #expect(pays.allSatisfy { $0.value(forHTTPHeaderField: "x-secret-key") == nil })
        #expect(harness.sheet.completions == [.success])

        let another = ApplePayHarness([.pay: [Bodies.checkStatus], .status: [Bodies.status("APPROVED")]])
        try await another.authorize()
        _ = try await another.result()
        let anotherKey = try #require(another.api.requests(.pay).first?.value(forHTTPHeaderField: "X-Idempotency-Key"))
        #expect(!keys.contains(anotherKey), "a new UUID per wallet token")
    }

    @Test("The 3DS method and /three-ds run while the sheet is up; the challenge that follows opens after the Apple Pay sheet")
    func methodThenChallenge() async throws {
        let harness = ApplePayHarness([
            .pay: [Bodies.method],
            .threeDS: [Bodies.wait, Bodies.challenge],
            .status: [Bodies.status("APPROVED")],
        ])
        try await harness.authorize()
        // CONTRACT §19.1: one /three-ds once the method's pages loaded; its `wait` asks again in 2 s.
        try await waitUntil(timeout: 20, "the wait") { harness.clock.pendingSleepers == 2 }
        #expect(harness.sheet.isShown, "the Apple Pay sheet stays up during the 3DS method")
        harness.clock.advance(by: CardPaymentFlow.threeDSWaitInterval)
        try await harness.waitFor3DSSheet()
        #expect(harness.payment.isSheetGone)
        guard case .startMethod(let frames)? = harness.ui.events.first else {
            Issue.record("the hidden 3DS method web views first: \(harness.ui.events)")
            return
        }
        #expect(frames.count == 2)
        #expect(Array(harness.ui.events.dropFirst().prefix(2)) == [.stopMethod, .present])
        #expect(harness.sheet.completions == [.success])
        let flow = try #require(harness.payment.flow)
        _ = flow.decideNavigation(to: Bodies.callback, isMainFrame: true, inPopup: false)
        _ = flow.decideNavigation(to: Bodies.merchantReturn, isMainFrame: true, inPopup: false)
        #expect(try await harness.result() == .success(Self.paid(.approved)))
        #expect(harness.api.requests(.threeDS).count == 2)
    }

    @Test("Closing the 3DS sheet after Apple Pay checks the status once: pending(notFinal), never cancelled(userClosed)")
    func threeDSClosed() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.challenge], .status: [Bodies.status("PENDING")]])
        try await harness.authorize()
        try await harness.waitFor3DSSheet()
        try #require(harness.payment.flow).requestClose()
        #expect(try await harness.result() == .pending(Self.paid(.pending), reason: .notFinal))
        #expect(harness.sheet.completions == [.success])
        #expect(Array(harness.ui.events.suffix(4)) == [.confirmClose, .stopLoading, .verifying, .dismiss])
    }

    @Test("A 3DS sheet that cannot be shown after Apple Pay: one status check, pending(notFinal) unless final")
    func threeDSSheetNotShown() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.redirect], .status: [Bodies.status("PENDING")]])
        harness.ui.presentSucceeds = false
        try await harness.authorize()
        #expect(try await harness.result() == .pending(Self.paid(.pending), reason: .notFinal))
        #expect(harness.sheet.completions == [.success])
        #expect(harness.payment.isSheetGone)
    }

    @Test("Within the budget, status polling that stops on an error is pending(verificationFailed); the sheet is not told the payment failed")
    func verificationFailedWithinBudget() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.checkStatus], .status: [Bodies.error(404, code: "01000")]])
        try await harness.authorize()
        #expect(try await harness.result() == .pending(PayriffPayment(orderId: "o1", status: .unknown), reason: .verificationFailed))
        #expect(harness.sheet.completions == [.success])
    }

    @Test("An unknown nextAction: one status check; not final is UNEXPECTED_RESPONSE and the sheet fails")
    func invalidNextAction() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.invalid], .status: [Bodies.status("PENDING")]])
        try await harness.authorize()
        #expect(try await harness.result().error?.code == .unexpectedResponse)
        #expect(harness.sheet.events == [.present, .authorize, .complete(.failure), .dismiss])
    }

    @Test("The sheet goes away before the outcome: a result after the budget waits for the sheet's dismissal")
    func outcomeAfterDismissal() async throws {
        let harness = ApplePayHarness([.pay: [Bodies.checkStatus], .status: [Bodies.status("APPROVED")]])
        harness.sheet.finishesAfterSuccess = false
        try await harness.authorize()
        try await waitUntil(timeout: 20, "the sheet's status") { !harness.sheet.completions.isEmpty }
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(harness.outcome == nil, "PassKit has not finished the sheet yet")
        harness.sheet.close()
        #expect(try await harness.result() == .success(Self.paid(.approved)))
        #expect(harness.sheet.events == [.present, .authorize, .complete(.success), .finish, .dismiss])
    }
}
