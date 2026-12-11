#if canImport(UIKit) && canImport(WebKit) && canImport(PassKit)
import Foundation
import Testing
import UIKit
@testable import Payriff

extension GlobalStateTests {
    /// Device attestation (CONTRACT §21) in ``PayriffPaymentView`` and ``PayriffApplePayButton``,
    /// with fakes for App Attest, Apple Pay and the Client API. Nested here because they configure
    /// the SDK and replace its services.
    @MainActor
    @Suite("Device attestation (UIKit)")
    struct AttestationUI {
        typealias Bodies = CardBodies

        /// The configured publishable key's Keychain account on api.payriff.com (CONTRACT §21.5).
        private static let account = AppAttestKeyAccount.account(host: AttestationFixtures.host, publishableKey: GlobalStateTests.publishableKey)

        /// The SDK with Apple Pay on a fake device, App Attest of fakes and a fake Client API whose
        /// order asks for attestation.
        private func configure(pay: RoutedClientAPI.Reply = Bodies.checkStatus) -> (api: RoutedClientAPI, sheet: FakeApplePaySheet, attestation: AttestationFixture) {
            Payriff.reset()
            let api = RoutedClientAPI([
                .order: [Bodies.attestedOrder(methods: ["CARD", "APPLE_PAY"])],
                .appAttestKey: [AttestationFixtures.registered],
                .pay: [pay],
                .status: [Bodies.status("APPROVED")],
            ])
            let sheet = FakeApplePaySheet()
            let attestation = AttestationFixture()
            Payriff.services.transport = api.transport
            Payriff.services.clock = FakeClock(autoAdvance: false)
            Payriff.services.deviceSignals = { [] }
            Payriff.services.applePay = FakeApplePayPlatform(canPay: true, sheet: sheet)
            Payriff.services.appName = { "Example Shop" }
            Payriff.services.appAttestor = attestation.attestor
            Payriff.configure(PayriffConfig(publishableKey: GlobalStateTests.publishableKey, environment: .production, applePay: WalletFixtures.config))
            return (api, sheet, attestation)
        }

        @MainActor
        final class Results {
            var all: [PayriffResult] = []
        }

        /// A payment view that appeared, read its order and registered its App Attest key.
        private func loadedView(_ results: Results, attestation: AttestationFixture) async throws -> PayriffPaymentView {
            let view = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en) { results.all.append($0) }
            view.frame = CGRect(x: 0, y: 0, width: 390, height: 1000)
            view.appear()
            let account = Self.account
            try await waitUntil(timeout: 10, "the order and the warm-up") {
                view.state.loadedOrder != nil && attestation.keys.all[account] != nil
            }
            return view
        }

        /// Fills the view's card form with a valid card.
        private func fill(_ form: PayriffCardForm) throws {
            for (field, text) in [(PayriffCardField.number, "4242424242424242"), (.expiry, "1230"), (.cvv, "123")] {
                let textField = try #require(form.textField(for: field))
                _ = form.textField(textField, shouldChangeCharactersIn: NSRange(location: (textField.text ?? "").utf16.count, length: 0), replacementString: text)
            }
            let holder = try #require(form.textField(for: .holder))
            holder.text = "JANE DOE"
            holder.sendActions(for: .editingChanged)
            #expect(form.isComplete)
        }

        @Test("The payment view: an order that asks for attestation registers the key while the customer fills the form, and Apple Pay's /pay carries the assertion")
        func paymentViewApplePay() async throws {
            let (api, sheet, attestation) = configure()
            defer { Payriff.reset() }
            let results = Results()
            let view = try await loadedView(results, attestation: attestation)
            #expect(view.orderAttestation?.challenge == AttestationFixtures.challenge)
            #expect(api.requests(.appAttestKey).count == 1)
            #expect(results.all.isEmpty, "the warm-up reports nothing")

            view.applePayButton.tapped()
            try await waitUntil(timeout: 10, "the Apple Pay sheet") { sheet.isShown }
            sheet.authorize()
            try await waitUntil(timeout: 10, "the result") { !results.all.isEmpty }
            #expect(results.all.map(\.type) == ["success"])
            let pay = try #require(api.requests(.pay).first)
            #expect(AttestationFixtures.attestationHeaders(pay) == AttestationFixtures.assertionHeaders(keyId: FakeAppAttestService.keyId(1), assertion: 1))
            #expect(api.requests(.appAttestKey).count == 1, "the warm-up's key")
            #expect(api.requests(.order).count == 1, "the view's read is the payment's")
        }

        @Test("The payment view: /pay answering 14030 is DEVICE_COMPROMISED: the device line under Pay, Pay disabled, Apple Pay gone, reported once")
        func paymentViewDeviceRejected() async throws {
            let (api, _, attestation) = configure(pay: Bodies.error(403, code: "14030", message: "Device integrity check failed"))
            defer { Payriff.reset() }
            let results = Results()
            let view = try await loadedView(results, attestation: attestation)
            try fill(view.form)
            view.pay()
            try await waitUntil(timeout: 10, "the result") { !results.all.isEmpty }
            #expect(results.all == [.failed(.deviceRefusedByPayriff(payriffCode: "14030"))])
            #expect(view.errorLabel.text == "Card payments aren't available on this device for security reasons" && !view.errorLabel.isHidden)
            #expect(!view.payButton.isEnabled)
            #expect(view.applePayButton.isHidden)
            let pay = try #require(api.requests(.pay).first)
            #expect(AttestationFixtures.attestationHeaders(pay) == AttestationFixtures.assertionHeaders(keyId: FakeAppAttestService.keyId(1), assertion: 1), "the card's /pay, attested with the warm-up's key")
            #expect(api.requests(.order).count == 2, "the view's read and the card payment's own")
            view.appear()
            try await Task.sleep(nanoseconds: 50_000_000)
            #expect(results.all.count == 1, "reported once")
            #expect(api.requests(.order).count == 2, "the order is not read again")
        }

        @Test("PayriffApplePayButton: the order it read asks for attestation; the token's /pay carries the assertion")
        func standaloneButton() async throws {
            let (api, sheet, attestation) = configure()
            defer { Payriff.reset() }
            let results = Results()
            let button = PayriffApplePayButton(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, onResult: { results.all.append($0) })
            button.appear()
            let account = Self.account
            try await waitUntil(timeout: 10, "the decision and the warm-up") { button.isOffered && attestation.keys.all[account] != nil }
            #expect(button.orderAttestation?.challenge == AttestationFixtures.challenge)
            button.paymentButton.tapped()
            try await waitUntil(timeout: 10, "the Apple Pay sheet") { sheet.isShown }
            sheet.authorize()
            try await waitUntil(timeout: 10, "the result") { !results.all.isEmpty }
            #expect(results.all.map(\.type) == ["success"])
            let pay = try #require(api.requests(.pay).first)
            #expect(AttestationFixtures.attestationHeaders(pay) == AttestationFixtures.assertionHeaders(keyId: FakeAppAttestService.keyId(1), assertion: 1))
            #expect(api.requests(.appAttestKey).count == 1)
        }
    }
}
#endif
