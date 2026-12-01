import Foundation
import os
import Testing
@testable import Payriff

// Typed models of `spec/vectors/wallet.json` (CONTRACT §17), and fakes for Apple Pay.

struct WalletVectors: Decodable, Sendable {
    struct MerchantIdentifierCase: Decodable, Sendable, CustomStringConvertible {
        let value: String
        let valid: Bool
        let normalized: String?
        var description: String { value.debugDescription }
    }

    struct GooglePayMerchantIdCase: Decodable, Sendable {
        let value: String?
        let normalized: String?
    }

    struct AvailabilityCase: Decodable, Sendable, CustomStringConvertible {
        struct Expect: Decodable, Sendable {
            let applePay: Bool
            let googlePay: Bool
        }

        let name: String
        /// The GET order payload (CONTRACT §16.3).
        let order: JSONAny
        let expect: Expect
        var description: String { name }
    }

    struct Availability: Decodable, Sendable {
        let description: String
        let cases: [AvailabilityCase]
    }

    /// `platformGuard` (CONTRACT revision 10): a wallet only on its own platform.
    struct PlatformGuard: Decodable, Sendable {
        struct Case: Decodable, Sendable, CustomStringConvertible {
            let platform: String
            let applePayConfigured: Bool
            let googlePayConfigured: Bool
            let expect: AvailabilityCase.Expect
            var description: String { "\(platform) applePay=\(applePayConfigured) googlePay=\(googlePayConfigured)" }
        }

        let description: String
        let cases: [Case]
    }

    struct AmountCase: Decodable, Sendable, CustomStringConvertible {
        let amount: JSONAny
        let formatted: String
        var description: String { formatted }
    }

    struct GooglePayEnvironmentCase: Decodable, Sendable {
        let region: String
        let environment: String
        let expect: String
    }

    struct ApplePayRequestCase: Decodable, Sendable, CustomStringConvertible {
        struct Config: Decodable, Sendable {
            let merchantIdentifier: String
            let merchantName: String?
        }

        struct Expect: Decodable, Sendable {
            struct SummaryItem: Decodable, Sendable {
                let label: String
                let amount: String
                let type: String
            }

            let merchantIdentifier: String
            let countryCode: String
            let currencyCode: String
            let supportedNetworks: [String]
            let merchantCapabilities: [String]
            let summaryItems: [SummaryItem]
        }

        let name: String
        let region: String
        let config: Config
        let appName: String
        let order: JSONAny
        let expect: Expect
        var description: String { name }
    }

    struct PayRequestCase: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let method: String
        let path: String
        let headers: [String: String]
        let requiredHeaders: [String]
        let absentHeaders: [String]
        let walletToken: String
        let body: JSONAny
        var description: String { name }
    }

    struct ApplePaySheet: Decodable, Sendable {
        struct Case: Decodable, Sendable, CustomStringConvertible {
            let situation: String
            let outcome: String
            let sheet: String
            let then: String
            var description: String { outcome }
        }

        let description: String
        let budgetSeconds: Int
        let cases: [Case]
    }

    struct ButtonStyles: Decodable, Sendable {
        struct ApplePay: Decodable, Sendable {
            struct Defaults: Decodable, Sendable {
                let type: String
                let theme: String
            }

            let defaults: Defaults
            let types: [String: String]
            let themes: [String: String]
            /// Flutter only: how its widget resolves `automatic` from the theme brightness.
            let flutterAutomatic: [String: String]
            let description: String
        }

        let defaultHeight: Double
        let defaultCornerRadius: Double
        let minHeight: Double
        let applePay: ApplePay
        /// Android and Flutter only.
        let googlePay: JSONAny
    }

    /// `viewPlacement` (CONTRACT §20.1, revision 11): the payment view's parts and their gaps.
    struct ViewPlacement: Decodable, Sendable {
        struct Case: Decodable, Sendable, CustomStringConvertible {
            struct Style: Decodable, Sendable {
                let walletPlacement: String
                let showWalletDivider: Bool
                let showBadges: Bool
                let showSecureNote: Bool
            }

            struct Part: Decodable, Sendable {
                let part: String
                let gapAbove: Double
            }

            let name: String
            let style: Style
            let walletShown: Bool
            let errorShown: Bool
            let expect: [Part]
            var description: String { name }
        }

        let description: String
        let cases: [Case]
    }

    /// `viewWalletHeight` (CONTRACT §20.2, revision 11).
    struct ViewWalletHeight: Decodable, Sendable {
        struct Case: Decodable, Sendable, CustomStringConvertible {
            let name: String
            let styleHeight: Double?
            let payButtonHeight: Double
            let expect: Double
            var description: String { name }
        }

        let description: String
        let minHeight: Double
        let cases: [Case]
    }

    /// `viewReveal` (CONTRACT §20.3, revision 12). Times are in ms from the order's arrival;
    /// negative is before it, `nil` never.
    struct ViewReveal: Decodable, Sendable {
        struct Case: Decodable, Sendable, CustomStringConvertible {
            struct Expect: Decodable, Sendable {
                let deviceCheckStarted: Bool
                let orderAppliedAfterMs: Double
                let walletShownAtMs: Double?
                let walletEnabledAtMs: Double?
                let walletHiddenAtMs: Double?
            }

            let name: String
            let walletConfigured: Bool
            let orderOffered: Bool
            let loadFails: Bool
            let deviceAnswerMs: Double?
            let deviceAnswer: Bool?
            let expect: Expect
            var description: String { name }

            /// Whether the case can happen on native iOS: `canMakePayments` answers synchronously
            /// when the view appears, so a device check always answers before the order. Without a
            /// configuration there is no check.
            var canHappenOnIOS: Bool {
                guard walletConfigured else { return true }
                guard let answer = deviceAnswerMs else { return false }
                return answer < 0
            }
        }

        let description: String
        let waitMs: Double
        let cases: [Case]
    }

    let description: String
    let applePayMerchantIdentifiers: [MerchantIdentifierCase]
    let googlePayMerchantIds: [GooglePayMerchantIdCase]
    let availability: Availability
    let amounts: [AmountCase]
    let googlePayEnvironments: [GooglePayEnvironmentCase]
    let googlePayRequests: [JSONAny]
    let applePayRequests: [ApplePayRequestCase]
    let payRequests: [PayRequestCase]
    let applePaySheet: ApplePaySheet
    let buttonStyles: ButtonStyles
    let platformGuard: PlatformGuard
    let viewPlacement: ViewPlacement
    let viewWalletHeight: ViewWalletHeight
    let viewReveal: ViewReveal

    static let file: WalletVectors? = try? JSONDecoder().decode(WalletVectors.self, from: Vectors.data("wallet"))

    // Parameterized test arguments (empty when the file does not decode; the coverage test then fails).
    static var merchantIdentifierCases: [MerchantIdentifierCase] { file?.applePayMerchantIdentifiers ?? [] }
    static var availabilityCases: [AvailabilityCase] { file?.availability.cases ?? [] }
    /// The `ios` rows of `platformGuard`; the `android` rows are for the Android and Flutter SDKs.
    static var iosPlatformGuardCases: [PlatformGuard.Case] { file?.platformGuard.cases.filter { $0.platform == "ios" } ?? [] }
    static var amountCases: [AmountCase] { file?.amounts ?? [] }
    static var applePayRequestCases: [ApplePayRequestCase] { file?.applePayRequests ?? [] }
    static var applePayPayRequestCases: [PayRequestCase] { (file?.payRequests ?? []).filter { $0.body.objectValue?["method"] == .string("APPLE_PAY") } }
    static var sheetCases: [ApplePaySheet.Case] { file?.applePaySheet.cases ?? [] }
    static var viewPlacementCases: [ViewPlacement.Case] { file?.viewPlacement.cases ?? [] }
    static var viewWalletHeightCases: [ViewWalletHeight.Case] { file?.viewWalletHeight.cases ?? [] }

    /// The `viewReveal` cases that apply on iOS. CONTRACT §20.3, Start: "On native iOS,
    /// `canMakePayments` answers synchronously at that moment", when the view appears, so its
    /// answer is always before the order. The cases whose device check answers after the order
    /// (`deviceAnswerMs` 0 or more), or never, cannot happen on iOS and are skipped; the late-answer
    /// rule never applies there.
    static var iosViewRevealCases: [ViewReveal.Case] {
        (file?.viewReveal.cases ?? []).filter(\.canHappenOnIOS)
    }
}

extension JSONAny {
    /// A vector's GET order payload as the Client API parses it (CONTRACT §16.3).
    func parsedOrder() throws -> PayriffClientOrder {
        let payload = try (foundationObject as? [String: Any]).orThrow("order object")
        return ClientAPIClient.parseOrder(payload, requestedOrderId: "o1")
    }
}

/// Apple Pay test values.
enum WalletFixtures {
    /// `wallet.json`'s Apple Pay `paymentData`: what `PKPaymentToken.paymentData` holds, as UTF-8.
    static let applePayToken = #"{"version":"EC_v1","data":"3+f4oOTwPa6f1UZ6tG","signature":"MIAGCSqGSIb3DQEHAqCAMIACAQEx","header":{"ephemeralPublicKey":"MFkwEwYHKoZIzj0CAQ","publicKeyHash":"LbsUwAT6w1JV9tFXocU813TCHks+LSuFF0R/eBkrWnQ=","transactionId":"aaf5b7"}}"#
    static let applePayData = Data(applePayToken.utf8)

    static let request = ApplePayRequest(
        merchantIdentifier: "merchant.com.example.shop",
        countryCode: "AZ",
        currencyCode: "AZN",
        label: "Test Merchant",
        amount: "10.50"
    )

    static let config = PayriffApplePayConfig(merchantIdentifier: "merchant.com.example.shop")
}

/// A fake Apple Pay sheet: it records what the SDK does with it, and lets a test authorize or
/// close it like the customer. After a `.success` it finishes by itself, as PassKit does once it
/// has shown the result.
@MainActor
final class FakeApplePaySheet: ApplePaySheet {
    enum Event: Equatable, CustomStringConvertible {
        case present
        case authorize
        case complete(ApplePaySheetStatus)
        case finish
        case dismiss

        var description: String {
            switch self {
            case .present: return "present"
            case .authorize: return "authorize"
            case .complete(let status): return "complete(\(status.rawValue))"
            case .finish: return "finish"
            case .dismiss: return "dismiss"
            }
        }
    }

    var presentSucceeds = true
    /// Whether the sheet reports `didFinish` after a `.success`, as PassKit does.
    var finishesAfterSuccess = true
    /// Whether the sheet also reports `didFinish` after the SDK dismissed it.
    var finishesAfterDismiss = false
    /// Called when the SDK dismisses the sheet, before its completion runs.
    var onDismiss: (@MainActor () -> Void)?

    private(set) var events: [Event] = []
    private(set) var request: ApplePayRequest?
    private(set) var isShown = false
    /// How often an authorization's completion was called.
    private(set) var completionCount = 0
    private weak var delegate: (any ApplePaySheetEvents)?

    func present(_ request: ApplePayRequest, events: any ApplePaySheetEvents, completion: @escaping @MainActor (Bool) -> Void) {
        self.request = request
        delegate = events
        self.events.append(.present)
        isShown = presentSucceeds
        completion(presentSucceeds)
    }

    func dismiss(_ completion: @escaping @MainActor () -> Void) {
        events.append(.dismiss)
        isShown = false
        onDismiss?()
        completion()
        if finishesAfterDismiss {
            events.append(.finish)
            delegate?.sheetDidFinish()
        }
    }

    /// The customer authorizes the payment with `paymentData`.
    func authorize(_ paymentData: Data = WalletFixtures.applePayData) {
        events.append(.authorize)
        delegate?.sheetDidAuthorize(paymentData: paymentData) { [weak self] status in
            guard let self else { return }
            self.completionCount += 1
            self.events.append(.complete(status))
            guard status == .success, self.finishesAfterSuccess else { return }
            // PassKit shows the result, then finishes.
            Task { @MainActor in
                guard self.isShown else { return }
                self.events.append(.finish)
                self.delegate?.sheetDidFinish()
            }
        }
    }

    /// The customer closes the sheet.
    func close() {
        events.append(.finish)
        delegate?.sheetDidFinish()
    }

    /// The statuses the SDK completed the sheet with.
    var completions: [ApplePaySheetStatus] {
        events.compactMap { if case .complete(let status) = $0 { return status } else { return nil } }
    }
}

/// Apple Pay on a fake device.
struct FakeApplePayPlatform: ApplePayPlatform {
    let canPay: Bool
    let sheet: FakeApplePaySheet
    /// Records the device checks (`canMakePayments`), when set.
    var checks: DeviceCheckCounter?

    func canMakePayments() -> Bool {
        canMakePayments(region: .az)
    }

    func canMakePayments(region: PayriffRegion) -> Bool {
        checks?.record(region)
        return canPay
    }

    @MainActor func makeSheet() -> any ApplePaySheet { sheet }
}

/// The device checks a fake device answered (CONTRACT §17.3 point 4), each with the region whose
/// networks it asked for (§19.4).
final class DeviceCheckCounter: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: [PayriffRegion]())

    var count: Int { state.withLock { $0.count } }
    var regions: [PayriffRegion] { state.withLock { $0 } }

    func record(_ region: PayriffRegion) {
        state.withLock { $0.append(region) }
    }
}

/// An Apple Pay payment under test: the fake sheet, a fake Client API, a manual clock and a fake
/// 3DS UI around the real ``ApplePayPayment`` and ``CardPaymentFlow``.
@MainActor
final class ApplePayHarness {
    let api: RoutedClientAPI
    let clock: FakeClock
    let ui: FakeCardFlowUI
    let sheet: FakeApplePaySheet
    let payment: ApplePayPayment
    /// This harness's own Apple Pay sheet presence (CONTRACT §16.0 item 4).
    let presence = ApplePaySheetPresence()
    /// App Attest of fakes, with a manual clock of its own (CONTRACT §21).
    let attestation: AttestationFixture
    private(set) var outcome: ApplePayPayment.Outcome?

    /// - Parameters:
    ///   - clock: Manual by default, so the 20 s budget runs only when a test moves time.
    ///   - logsHTTPDetails: Whether the Client API logs its requests and responses (debug builds).
    ///   - checkDevice: The device integrity check before `/pay`; a clean device by default.
    ///   - orderAttestation: What the order read before the tap asks for (CONTRACT §21.2).
    ///   - attestation: App Attest for it; fakes by default.
    init(
        _ scripts: [RoutedClientAPI.Route: [RoutedClientAPI.Reply]],
        clock: FakeClock = FakeClock(autoAdvance: false),
        logsHTTPDetails: Bool = false,
        checkDevice: @escaping @MainActor @Sendable () -> PayriffError? = { nil },
        orderAttestation: OrderAttestation? = nil,
        attestation: AttestationFixture = AttestationFixture()
    ) {
        let api = RoutedClientAPI(scripts)
        let ui = FakeCardFlowUI()
        let sheet = FakeApplePaySheet()
        self.api = api
        self.clock = clock
        self.ui = ui
        self.sheet = sheet
        self.attestation = attestation
        let client = ClientAPIClient(
            baseURL: "https://api.payriff.com",
            credentials: ClientCredentials(publishableKey: "pr_pk_live_TEST", clientSecret: "pr_cs_TEST"),
            appId: "com.payriff.example.ios",
            transport: api.transport,
            clock: clock,
            logsHTTPDetails: logsHTTPDetails
        )
        payment = ApplePayPayment(
            orderId: "o1",
            request: WalletFixtures.request,
            sheet: sheet,
            clock: clock,
            presence: presence,
            makeFlow: { token in
                CardPaymentFlow(
                    orderId: "o1",
                    wallet: token,
                    attestation: orderAttestation,
                    apiHost: "api.payriff.com",
                    dependencies: CardPaymentFlow.Dependencies(client: client, clock: clock, checkDevice: checkDevice, appAttestor: attestation.attestor),
                    ui: ui
                )
            }
        )
    }

    func start() {
        Task { @MainActor in
            self.outcome = await self.payment.run()
        }
    }

    /// Starts, waits for the sheet and authorizes with `paymentData`.
    func authorize(_ paymentData: Data = WalletFixtures.applePayData) async throws {
        start()
        try await waitUntil(timeout: 20, "Apple Pay sheet") { self.sheet.events.contains(.present) }
        sheet.authorize(paymentData)
    }

    func finish() async throws -> ApplePayPayment.Outcome {
        try await waitUntil(timeout: 20, "Apple Pay outcome") { self.outcome != nil }
        return try #require(outcome)
    }

    /// The result of a payment that ran.
    func result() async throws -> PayriffResult {
        guard case .finished(let result) = try await finish() else {
            throw VectorError.missing("a finished payment")
        }
        return result
    }
}
