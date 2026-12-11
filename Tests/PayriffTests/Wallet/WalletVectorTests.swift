import Foundation
import Testing
@testable import Payriff
#if canImport(PassKit)
import PassKit
#endif

/// Every iOS case of `spec/vectors/wallet.json` (CONTRACT §17.12): Apple Pay's merchant
/// identifiers, availability, amounts, request values, pay requests, the sheet table and the button
/// styles. Native iOS has no Google Pay (CONTRACT §17.2): the Google Pay sections are pinned only.
@MainActor
@Suite("Wallet vectors")
struct WalletVectorTests {
    typealias Bodies = CardBodies

    @Test("Every wallet vector section decodes completely")
    func everySectionDecodes() throws {
        let file = try #require(WalletVectors.file)
        let counts: [(String, Int)] = [
            ("applePayMerchantIdentifiers", file.applePayMerchantIdentifiers.count),
            ("googlePayMerchantIds", file.googlePayMerchantIds.count),
            ("amounts", file.amounts.count),
            ("googlePayEnvironments", file.googlePayEnvironments.count),
            ("googlePayRequests", file.googlePayRequests.count),
            ("applePayRequests", file.applePayRequests.count),
            ("payRequests", file.payRequests.count),
        ]
        for (key, count) in counts {
            let raw = try Vectors.rawCount("wallet", key: key)
            #expect(count > 0 && count == raw, "wallet.json \(key)")
        }
        let raw = try #require(try JSONSerialization.jsonObject(with: Vectors.data("wallet")) as? [String: Any])
        #expect(((raw["availability"] as? [String: Any])?["cases"] as? [Any])?.count == file.availability.cases.count)
        #expect(((raw["applePaySheet"] as? [String: Any])?["cases"] as? [Any])?.count == file.applePaySheet.cases.count)
        #expect(!file.availability.cases.isEmpty && !file.applePaySheet.cases.isEmpty)
        #expect(WalletVectors.applePayPayRequestCases.count == 1, "the Apple Pay case of payRequests")
        // Revision 11 (CONTRACT §20).
        let viewSections: [(String, Int)] = [
            ("viewPlacement", file.viewPlacement.cases.count),
            ("viewWalletHeight", file.viewWalletHeight.cases.count),
            ("viewReveal", file.viewReveal.cases.count),
        ]
        for (section, count) in viewSections {
            let raw = try Vectors.rawCaseCount("wallet", section: section)
            #expect(count > 0 && count == raw, "wallet.json \(section)")
        }
    }

    // MARK: applePayMerchantIdentifiers

    @Test("wallet.json applePayMerchantIdentifiers: trimmed; merchant. in lower case, more after it, no white space or control character", arguments: WalletVectors.merchantIdentifierCases)
    func merchantIdentifiers(_ vector: WalletVectors.MerchantIdentifierCase) {
        let config = PayriffApplePayConfig(merchantIdentifier: vector.value)
        switch config.validatedMerchantIdentifier {
        case .success(let identifier):
            #expect(vector.valid)
            #expect(identifier == vector.normalized)
            #expect(config.describedValue == vector.normalized)
        case .failure(let problem):
            #expect(!vector.valid)
            #expect(config.describedValue == "invalid")
            // The reason names the prefix, never the identifier.
            let trimmed = vector.value.trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(trimmed.count <= PayriffApplePayConfig.merchantIdentifierPrefix.count || !problem.reason.contains(trimmed), "the reason never shows the identifier")
        }
    }

    // MARK: availability (the applePay column)

    @Test("wallet.json availability: a CREATED or PENDING order with an amount and a currency; its paymentMethods and its applePay object are not checked (revision 10)", arguments: WalletVectors.availabilityCases)
    func availability(_ vector: WalletVectors.AvailabilityCase) throws {
        let order = try vector.order.parsedOrder()
        let offer = ApplePayOffer.decide(
            config: WalletFixtures.config,
            region: .az,
            isDeviceTrusted: true,
            order: order,
            canMakePayments: { true },
            appName: { "Example Shop" }
        )
        #expect((offer.request != nil) == vector.expect.applePay, "\(offer.logLine)")
        #expect(offer.logLine.hasPrefix("Apple Pay offered: \(vector.expect.applePay)"))

        // The wallet objects are parsed as the web SDK does: kept when they are objects.
        let fields = try #require(vector.order.objectValue)
        if case .object(let applePay)? = fields["applePay"] {
            #expect(order.applePay == PayriffClientOrder.ApplePay(merchantIdentifier: applePay["merchantIdentifier"]?.stringValue))
        } else {
            #expect(order.applePay == nil)
        }
        if case .object(let googlePay)? = fields["googlePay"] {
            #expect(order.googlePay == PayriffClientOrder.GooglePay(
                gateway: googlePay["gateway"]?.stringValue,
                gatewayMerchantId: googlePay["gatewayMerchantId"]?.stringValue
            ))
        } else {
            #expect(order.googlePay == nil)
        }
    }

    @Test("Availability: no configuration, an invalid one, a compromised device or a device that cannot pay turns Apple Pay off, in this order, and logs the first reason")
    func availabilityConditions() throws {
        let order = PayriffClientOrder(orderId: "o1", amount: 1, currency: "AZN", status: .created, paymentMethods: ["APPLE_PAY"])
        var asked = 0
        func decide(_ config: PayriffApplePayConfig?, trusted: Bool = true, canPay: Bool = true) -> ApplePayOffer {
            ApplePayOffer.decide(config: config, region: .az, isDeviceTrusted: trusted, order: order, canMakePayments: {
                asked += 1
                return canPay
            }, appName: { nil })
        }
        #expect(decide(nil).logLine == "Apple Pay offered: false (no Apple Pay configuration)")
        #expect(decide(PayriffApplePayConfig(merchantIdentifier: "com.example")).logLine == "Apple Pay offered: false (invalid Apple Pay configuration)")
        #expect(decide(nil, trusted: false).logLine == "Apple Pay offered: false (no Apple Pay configuration)", "the configuration comes first")
        #expect(decide(WalletFixtures.config, trusted: false).logLine == "Apple Pay offered: false (the device is compromised)")
        #expect(asked == 0, "PassKit is asked only when everything else holds")
        #expect(decide(WalletFixtures.config, canPay: false).logLine == "Apple Pay offered: false (this device cannot pay with Apple Pay (Visa or Mastercard, 3-D Secure))")
        #expect(asked == 1)
        #expect(decide(WalletFixtures.config).logLine == "Apple Pay offered: true")

        // The order: its status, and an amount and a currency for the sheet. Its payment methods
        // are not checked (CONTRACT revision 10).
        func decide(_ order: PayriffClientOrder) -> String {
            ApplePayOffer.decide(config: WalletFixtures.config, region: .az, isDeviceTrusted: true, order: order, canMakePayments: { true }, appName: { nil }).logLine
        }
        #expect(decide(PayriffClientOrder(orderId: "o1", amount: 1, currency: "AZN", status: .approved, paymentMethods: ["APPLE_PAY"])) == "Apple Pay offered: false (the order's status is APPROVED)")
        #expect(decide(PayriffClientOrder(orderId: "o1", amount: 1, currency: "AZN", status: .pending, paymentMethods: ["CARD"])) == "Apple Pay offered: true", "a card-only order")
        #expect(decide(PayriffClientOrder(orderId: "o1", amount: 1, currency: "AZN", status: .created, paymentMethods: [])) == "Apple Pay offered: true", "no payment methods")
        #expect(decide(PayriffClientOrder(orderId: "o1", currency: "AZN", status: .created, paymentMethods: ["APPLE_PAY"])) == "Apple Pay offered: false (the order has no amount or currency)")
        #expect(decide(PayriffClientOrder(orderId: "o1", amount: 1, currency: " ", status: .created, paymentMethods: ["APPLE_PAY"])) == "Apple Pay offered: false (the order has no amount or currency)")
        #expect(ApplePayOffer.unmetPrecondition(config: WalletFixtures.config, isDeviceTrusted: true) == nil)
    }

    // MARK: platformGuard (revision 10)

    @Test("wallet.json platformGuard, ios rows: Apple Pay when it is configured; never Google Pay, which native iOS does not have", arguments: WalletVectors.iosPlatformGuardCases)
    func platformGuard(_ vector: WalletVectors.PlatformGuard.Case) throws {
        let order = PayriffClientOrder(orderId: "o1", amount: 10.5, currency: "AZN", status: .created, paymentMethods: ["CARD"])
        let offer = ApplePayOffer.decide(
            config: vector.applePayConfigured ? WalletFixtures.config : nil,
            region: .az,
            isDeviceTrusted: true,
            order: order,
            canMakePayments: { true },
            appName: { nil }
        )
        #expect((offer.request != nil) == vector.expect.applePay, "\(offer.logLine)")
        #expect(!vector.expect.googlePay, "native iOS has no Google Pay, whatever is configured")
        let labels = Mirror(reflecting: PayriffConfig()).children.compactMap(\.label)
        #expect(!labels.contains("googlePay"), "nothing to configure")
    }

    @Test("wallet.json platformGuard has ios rows")
    func platformGuardRows() throws {
        let file = try #require(WalletVectors.file)
        #expect(!WalletVectors.iosPlatformGuardCases.isEmpty)
        let rows = try Vectors.rawCaseCount("wallet", section: "platformGuard")
        #expect(file.platformGuard.cases.count == rows, "every row decodes")
    }

    // MARK: amounts

    @Test("wallet.json amounts: exactly two decimals and '.', in decimal arithmetic, as on the Pay button", arguments: WalletVectors.amountCases)
    func amounts(_ vector: WalletVectors.AmountCase) throws {
        let amount = try #require(vector.amount.decimalValue)
        #expect(PaymentAmount.text(amount) == vector.formatted)
        #expect(PaymentViewState.amountText(amount) == vector.formatted, "the Pay button shows the same")
        // Through the Client API's parser, from the JSON number Payriff sends.
        let body = try vector.amount.jsonData()
        let parsed = try #require(ResponseParser.decimal(try JSONSerialization.jsonObject(with: body, options: .fragmentsAllowed)))
        #expect(PaymentAmount.text(parsed) == vector.formatted)
    }

    @Test("Amounts never go through binary floating point: large and long amounts stay exact")
    func exactAmounts() throws {
        let posix = Locale(identifier: "en_US_POSIX")
        for (input, expected) in [
            ("123456789012345.675", "123456789012345.68"), ("0.005", "0.01"), ("10.499999", "10.50"), ("10.494999", "10.49"),
            ("99999999999999999.99", "99999999999999999.99"), ("7", "7.00"), ("0", "0.00"),
        ] {
            #expect(PaymentAmount.text(try #require(Decimal(string: input, locale: posix))) == expected, "\(input)")
        }
    }

    // MARK: applePayRequests

    @Test("wallet.json applePayRequests: merchant identifier, country, currency, Visa and Mastercard (and mada in region ksa) with 3-D Secure, one final total line", arguments: WalletVectors.applePayRequestCases)
    func applePayRequests(_ vector: WalletVectors.ApplePayRequestCase) throws {
        let region = try #require(PayriffRegion(rawValue: vector.region))
        let config = PayriffApplePayConfig(merchantIdentifier: vector.config.merchantIdentifier, merchantName: vector.config.merchantName)
        let offer = ApplePayOffer.decide(
            config: config,
            region: region,
            isDeviceTrusted: true,
            order: try vector.order.parsedOrder(),
            canMakePayments: { true },
            appName: { vector.appName }
        )
        let request = try #require(offer.request, "\(offer.logLine)")
        let expect = vector.expect
        #expect(request.merchantIdentifier == expect.merchantIdentifier)
        #expect(request.countryCode == expect.countryCode)
        #expect(request.currencyCode == expect.currencyCode)
        let item = try #require(expect.summaryItems.first)
        #expect(expect.summaryItems.count == 1)
        #expect(request.label == item.label)
        #expect(request.amount == item.amount)
        #expect(item.type == "final")
        #expect(request.networkNames == expect.supportedNetworks)
        #expect(ApplePayRequest.capabilityNames == expect.merchantCapabilities)

        #if canImport(PassKit)
        // The PassKit request itself.
        let networks: [String: PKPaymentNetwork] = ["visa": .visa, "masterCard": .masterCard, "mada": .mada]
        let capabilities: [String: PKMerchantCapability] = ["threeDSecure": .threeDSecure]
        let payment = request.paymentRequest()
        #expect(payment.merchantIdentifier == expect.merchantIdentifier)
        #expect(payment.countryCode == expect.countryCode)
        #expect(payment.currencyCode == expect.currencyCode)
        #expect(payment.supportedNetworks == expect.supportedNetworks.compactMap { networks[$0] })
        #expect(payment.supportedNetworks.count == expect.supportedNetworks.count)
        #expect(payment.merchantCapabilities == PKMerchantCapability(expect.merchantCapabilities.compactMap { capabilities[$0] }))
        #expect(payment.paymentSummaryItems.count == 1)
        let summary = try #require(payment.paymentSummaryItems.first)
        #expect(summary.label == item.label)
        #expect(summary.amount == NSDecimalNumber(string: item.amount, locale: NSLocale(localeIdentifier: "en_US_POSIX")))
        #expect(summary.amount.stringValue == NSDecimalNumber(string: item.amount).stringValue)
        #expect(summary.type == .final)
        #expect(payment.requiredShippingContactFields.isEmpty)
        #expect(payment.requiredBillingContactFields.isEmpty)
        #expect(payment.shippingMethods?.isEmpty ?? true)
        #endif
    }

    @Test("The merchant name: the configuration's, else the order's, else the app's display name, then its bundle name; each trimmed, blank skipped")
    func merchantName() {
        let order = PayriffClientOrder(orderId: "o1", merchantName: " Order Shop ", status: .created)
        let blank = PayriffClientOrder(orderId: "o1", merchantName: "  ", status: .created)
        #expect(ApplePayRequest.merchantName(config: PayriffApplePayConfig(merchantIdentifier: "merchant.x", merchantName: " Config Shop "), order: order, appName: "App") == "Config Shop")
        #expect(ApplePayRequest.merchantName(config: PayriffApplePayConfig(merchantIdentifier: "merchant.x", merchantName: "\n"), order: order, appName: "App") == "Order Shop")
        #expect(ApplePayRequest.merchantName(config: WalletFixtures.config, order: blank, appName: " App ") == "App")
        #expect(ApplePayRequest.merchantName(config: WalletFixtures.config, order: blank, appName: nil) == "")
        #expect(AppDisplayName.resolve(displayName: " Payriff Example ", bundleName: "PayriffExample") == "Payriff Example")
        #expect(AppDisplayName.resolve(displayName: "  ", bundleName: " PayriffExample ") == "PayriffExample")
        #expect(AppDisplayName.resolve(displayName: nil, bundleName: nil) == nil)
        #expect(PayriffRegion.az.countryCode == "AZ" && PayriffRegion.ksa.countryCode == "SA")
    }

    // MARK: payRequests (Apple Pay)

    @Test("wallet.json payRequests: Apple Pay's paymentData as is, no x-secret-key, a new idempotency key", arguments: WalletVectors.applePayPayRequestCases)
    func payRequests(_ vector: WalletVectors.PayRequestCase) async throws {
        let transport = FakeTransport(status: 200, body: #"{"code":"00000","message":"OK","payload":{"orderId":"o1","nextAction":"CHECK_STATUS"}}"#)
        let client = CardVectorTests.client(transport)
        let token = try #require(WalletToken(applePayPaymentData: Data(vector.walletToken.utf8)))
        #expect(token.text == vector.walletToken, "paymentData read as UTF-8 text, unchanged")
        #expect(token.method.rawValue == vector.body.objectValue?["method"]?.stringValue)
        let action = try await client.pay("o1", wallet: token, idempotencyKey: UUID().uuidString.lowercased()).get()
        #expect(action == .checkStatus)

        let request = try #require(transport.requests.first)
        #expect(transport.requests.count == 1)
        #expect(request.httpMethod == vector.method)
        let url = try #require(request.url)
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath == vector.path)
        #expect(url.host == "api.payriff.com" && url.scheme == "https")
        for (name, value) in vector.headers {
            #expect(request.value(forHTTPHeaderField: name) == value, "\(name)")
        }
        for name in vector.requiredHeaders {
            #expect(request.value(forHTTPHeaderField: name)?.isEmpty == false, "\(name)")
        }
        // CONTRACT §16.3, §17.7 (revision 17): the wallet /pay sends X-Payriff-Sdk too.
        #expect(vector.requiredHeaders.contains("X-Payriff-Sdk"))
        #expect(request.value(forHTTPHeaderField: "X-Payriff-Sdk") == "s." + Payriff.version)
        let sent = Set((request.allHTTPHeaderFields ?? [:]).keys.map { $0.lowercased() })
        for name in vector.absentHeaders {
            #expect(!sent.contains(name.lowercased()), "\(name) must not be sent")
        }
        #expect(UUID(uuidString: request.value(forHTTPHeaderField: "X-Idempotency-Key") ?? "") != nil, "a UUID")
        #expect(request.timeoutInterval == 30)
        let body = try #require(request.httpBody)
        #expect(try JSONAny.parse(body) == vector.body, "compared as JSON values")
        let fields = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(fields["encryptedMessage"] as? String == vector.walletToken, "the token exactly as Apple Pay returned it, not re-encoded")
        #expect(Set(fields.keys) == ["method", "encryptedMessage"])
    }

    @Test("Apple Pay's paymentData: empty, blank or not UTF-8 is no token; the token never shows in descriptions")
    func walletToken() throws {
        #expect(WalletToken(applePayPaymentData: Data()) == nil, "the simulator's empty paymentData")
        #expect(WalletToken(applePayPaymentData: Data(" \n".utf8)) == nil)
        #expect(WalletToken(applePayPaymentData: Data([0xFF, 0xFE, 0x00])) == nil)
        let token = try #require(WalletToken(applePayPaymentData: WalletFixtures.applePayData))
        var dumped = ""
        dump(token, to: &dumped)
        for text in ["\(token)", String(reflecting: token), dumped] {
            #expect(!text.contains("EC_v1") && !text.contains("publicKeyHash"), "\(text)")
        }
        #expect("\(token)" == "WalletToken(APPLE_PAY, <redacted>)")
    }

    // MARK: applePaySheet

    @Test("wallet.json applePaySheet: the 20 s budget, and how each outcome maps to the sheet's status")
    func sheetStatusMapping() throws {
        let sheet = try #require(WalletVectors.file).applePaySheet
        #expect(TimeInterval(sheet.budgetSeconds) == ApplePayPayment.sheetBudget)
        let payment = PayriffPayment(orderId: "o1", status: .approved)
        let results: [String: PayriffResult] = [
            "finalSuccess": .success(payment),
            "finalDeclined": .declined(payment),
            "finalCancelled": .cancelled(payment, reason: .canceled),
            "finalUnexpected": .pending(payment, reason: .unexpectedStatus),
            "failed": .failed(PayriffError(code: .paymentFailed, message: "declined", isRetryable: true)),
            "deviceCompromised": .failed(.deviceCompromised),
        ]
        for vector in sheet.cases {
            guard let result = results[vector.outcome] else { continue }
            #expect(ApplePayPayment.sheetStatus(for: result).rawValue == vector.sheet, "\(vector.outcome)")
            #expect(vector.then == "returnResult")
        }
        #expect(Set(sheet.cases.map(\.outcome)) == Set(results.keys).union(["challenge", "redirect", "budgetExpired"]))
        // No final status yet (polling stopped or still going): the sheet is not told that the payment failed.
        #expect(ApplePayPayment.sheetStatus(for: .pending(payment, reason: .notFinal)) == .success)
        #expect(ApplePayPayment.sheetStatus(for: .pending(payment, reason: .verificationFailed)) == .success)
    }

    private static func paid(_ status: PayriffPaymentStatus) -> PayriffPayment {
        PayriffPayment(orderId: "o1", status: status, rawStatus: status.rawValue, amount: Decimal(string: "10.5", locale: Locale(identifier: "en_US_POSIX")), currency: "AZN")
    }

    @Test("wallet.json applePaySheet, end to end: authorize, the sheet's status, then the result or the 3DS sheet after the Apple Pay sheet", arguments: WalletVectors.sheetCases)
    func sheetEndToEnd(_ vector: WalletVectors.ApplePaySheet.Case) async throws {
        let harness: ApplePayHarness
        let expected: PayriffResult
        switch vector.outcome {
        case "finalSuccess":
            harness = ApplePayHarness([.pay: [Bodies.checkStatus], .status: [Bodies.status("APPROVED")]])
            expected = .success(Self.paid(.approved))
        case "finalDeclined":
            harness = ApplePayHarness([.pay: [Bodies.checkStatus], .status: [Bodies.status("DECLINED")]])
            expected = .declined(Self.paid(.declined))
        case "finalCancelled":
            harness = ApplePayHarness([.pay: [Bodies.checkStatus], .status: [Bodies.status("CANCELED")]])
            expected = .cancelled(Self.paid(.canceled), reason: .canceled)
        case "finalUnexpected":
            harness = ApplePayHarness([.pay: [Bodies.checkStatus], .status: [Bodies.status("REFUNDED")]])
            expected = .pending(Self.paid(.refunded), reason: .unexpectedStatus)
        case "failed":
            harness = ApplePayHarness([.pay: [Bodies.error(400, code: "01000", message: "Order is not payable")]])
            expected = .failed(PayriffError(code: .orderNotPayable, message: "Order is not payable", httpStatus: 400, payriffCode: "01000"))
        case "deviceCompromised":
            harness = ApplePayHarness([.pay: [Bodies.checkStatus]], checkDevice: { .deviceCompromised })
            expected = .failed(.deviceCompromised)
        case "challenge":
            harness = ApplePayHarness([.pay: [Bodies.challenge], .status: [Bodies.status("APPROVED")]])
            expected = .success(Self.paid(.approved))
        case "redirect":
            harness = ApplePayHarness([.pay: [Bodies.redirect], .status: [Bodies.status("APPROVED")]])
            expected = .success(Self.paid(.approved))
        case "budgetExpired":
            harness = ApplePayHarness([.pay: [Bodies.checkStatus], .status: [Bodies.status("PENDING"), Bodies.status("PENDING"), Bodies.status("APPROVED")]])
            expected = .success(Self.paid(.approved))
        default:
            Issue.record("unknown outcome \(vector.outcome)")
            return
        }
        var threeDSSheetWhenDismissed: Bool?
        harness.sheet.onDismiss = { threeDSSheetWhenDismissed = harness.ui.isSheetPresented }
        try await harness.authorize()

        switch vector.outcome {
        case "challenge", "redirect":
            try await harness.waitFor3DSSheet()
            #expect(harness.payment.isSheetGone, "the 3DS sheet opens after the Apple Pay sheet is gone")
            #expect(threeDSSheetWhenDismissed == false)
            #expect(harness.sheet.events == [.present, .authorize, .complete(.success), .finish, .dismiss])
            let flow = try #require(harness.payment.flow)
            #expect(flow.decideNavigation(to: Bodies.callback, isMainFrame: true, inPopup: false) == .allow)
            #expect(flow.decideNavigation(to: Bodies.merchantReturn, isMainFrame: true, inPopup: false) == .cancel)
        case "budgetExpired":
            // The first status is not final; 20 s after the authorization the sheet completes.
            try await waitUntil(timeout: 20, "status poll and budget asleep") { harness.clock.pendingSleepers == 2 }
            #expect(harness.sheet.completions.isEmpty)
            harness.clock.advance(by: TimeInterval(try #require(WalletVectors.file).applePaySheet.budgetSeconds) - 0.5)
            try await Task.sleep(nanoseconds: 20_000_000)
            #expect(harness.sheet.completions.isEmpty, "not before the budget")
            harness.clock.advance(by: 0.5)
            try await waitUntil(timeout: 20, "the budget") { harness.payment.isSheetGone }
            #expect(harness.sheet.events == [.present, .authorize, .complete(.success), .finish, .dismiss])
            #expect(harness.outcome == nil, "polling goes on")
            try await waitUntil(timeout: 20, "the next poll") { harness.clock.pendingSleepers == 1 }
            harness.clock.advance(by: CardPaymentFlow.statusPollInterval)
        default:
            break
        }

        let result = try await harness.result()
        #expect(result == expected)
        #expect(harness.sheet.completions == [try #require(ApplePaySheetStatus(rawValue: vector.sheet))], "the handler is called exactly once")
        #expect(harness.sheet.completionCount == 1)
        #expect(harness.payment.isSheetGone, "the result comes once the sheet is gone")
        #expect(harness.sheet.events.filter { $0 == .dismiss }.count == 1)
        if vector.sheet == "failure" {
            // The SDK dismisses the sheet itself, so the customer cannot authorize again in it.
            #expect(harness.sheet.events == [.present, .authorize, .complete(.failure), .dismiss])
        }
        if vector.outcome == "deviceCompromised" {
            #expect(harness.api.requests.isEmpty, "nothing is sent")
        } else {
            #expect(harness.api.requests(.pay).count == 1)
        }
        #expect(harness.api.requests(.order).isEmpty, "the order was read when Apple Pay was offered")
        #expect(harness.payment.flow?.holdsWalletToken == false, "the token is dropped")
    }

    // MARK: buttonStyles

    @Test("wallet.json buttonStyles: Apple Pay types and themes map to PKPaymentButtonType and PKPaymentButtonStyle; plain and automatic by default; 44 high, 16 corners, at least 40")
    func buttonStyles() throws {
        let styles = try #require(WalletVectors.file).buttonStyles
        let apple = styles.applePay
        let style = PayriffApplePayButtonStyle()
        #expect(style.type.rawValue == apple.defaults.type)
        #expect(style.theme.rawValue == apple.defaults.theme)
        #expect(style.cornerRadius == nil && style.height == nil)
        #expect(PayriffApplePayButtonType.allCases.map(\.rawValue).sorted() == apple.types.keys.sorted())
        #expect(PayriffApplePayButtonTheme.allCases.map(\.rawValue).sorted() == apple.themes.keys.sorted())
        #expect(Double(PayriffApplePayButtonStyle.defaultHeight) == styles.defaultHeight)
        #expect(Double(PayriffApplePayButtonStyle.defaultCornerRadius) == styles.defaultCornerRadius)
        #expect(Double(PayriffApplePayButtonStyle.minimumHeight) == styles.minHeight)
        #expect(style.resolvedHeight() == 44 && style.resolvedCornerRadius() == 16)
        #expect(PayriffApplePayButtonStyle(height: 39).resolvedHeight() == 40, "a height below 40 is raised to 40")
        #expect(PayriffApplePayButtonStyle(height: 52).resolvedHeight() == 52)
        #expect(style.resolvedHeight(default: 30) == 40, "also the payment view's button height")
        #expect(PayriffApplePayButtonStyle(cornerRadius: -4).resolvedCornerRadius() == 0, "a negative corner radius counts as 0")
        #expect(style.resolvedCornerRadius(default: -1) == 0)
        #expect(PayriffApplePayButtonStyle(cornerRadius: 0).resolvedCornerRadius() == 0)

        #if canImport(PassKit)
        let types: [String: PKPaymentButtonType] = [
            "plain": .plain, "buy": .buy, "checkout": .checkout, "book": .book, "donate": .donate, "order": .order, "subscribe": .subscribe,
        ]
        for (name, passKit) in apple.types {
            let type = try #require(PayriffApplePayButtonType(rawValue: name))
            #expect(type.paymentButtonType == types[passKit], "\(name)")
        }
        let themes: [String: PKPaymentButtonStyle] = ["automatic": .automatic, "black": .black, "white": .white, "whiteOutline": .whiteOutline]
        for (name, passKit) in apple.themes {
            let theme = try #require(PayriffApplePayButtonTheme(rawValue: name))
            #expect(theme.paymentButtonStyle == themes[passKit], "\(name)")
        }
        #endif
        // Flutter resolves automatic itself; native iOS passes .automatic, which follows the trait collection.
        #expect(apple.flutterAutomatic == ["light": "black", "dark": "white"])
    }

    // MARK: viewPlacement, viewWalletHeight, viewReveal (revision 11)

    @Test("wallet.json viewPlacement: the payment view's parts top to bottom and the space above each, in both placements; no divider under Pay", arguments: WalletVectors.viewPlacementCases)
    func viewPlacement(_ vector: WalletVectors.ViewPlacement.Case) throws {
        let placement = try #require(PayriffWalletPlacement(rawValue: vector.style.walletPlacement))
        let content = PaymentViewLayout.content(
            walletPlacement: placement,
            showWalletDivider: vector.style.showWalletDivider,
            showBadges: vector.style.showBadges,
            showSecureNote: vector.style.showSecureNote,
            showsWallet: vector.walletShown,
            showsError: vector.errorShown
        )
        #expect(content.map(\.part.rawValue) == vector.expect.map(\.part))
        #expect(content.map { Double($0.gapAbove) } == vector.expect.map(\.gapAbove))
        // The view arranges every part in the placement's order and shows these.
        let order = PaymentViewLayout.order(placement)
        #expect(order.count == PaymentViewLayout.Part.allCases.count && Set(order) == Set(PaymentViewLayout.Part.allCases))
        #expect(content.map(\.part) == order.filter { part in content.contains { $0.part == part } })
        let showsDivider = PaymentViewLayout.showsWalletDivider(walletPlacement: placement, showWalletDivider: vector.style.showWalletDivider, showsWallet: vector.walletShown)
        #expect(content.contains { $0.part == .walletDivider } == showsDivider)
    }

    @Test("PayriffWalletPlacement: top and belowPayButton, the names of CONTRACT §20.1; the vectors cover both and every part")
    func walletPlacements() {
        #expect(PayriffWalletPlacement.allCases.map(\.rawValue) == ["top", "belowPayButton"])
        #expect(Set(WalletVectors.viewPlacementCases.map(\.style.walletPlacement)) == Set(PayriffWalletPlacement.allCases.map(\.rawValue)))
        #expect(Set(WalletVectors.viewPlacementCases.flatMap { $0.expect.map(\.part) }) == Set(PaymentViewLayout.Part.allCases.map(\.rawValue)))
    }

    @Test("wallet.json viewWalletHeight: the wallet style's height, else Pay's as laid out; at least 40", arguments: WalletVectors.viewWalletHeightCases)
    func viewWalletHeight(_ vector: WalletVectors.ViewWalletHeight.Case) throws {
        let file = try #require(WalletVectors.file)
        let styleHeight = vector.styleHeight.map { CGFloat($0) }
        let payButtonHeight = CGFloat(vector.payButtonHeight)
        #expect(Double(PaymentViewLayout.walletHeight(styleHeight: styleHeight, payButtonHeight: payButtonHeight)) == vector.expect)
        #expect(Double(PayriffApplePayButtonStyle.minimumHeight) == file.viewWalletHeight.minHeight)
        // The style's rule (buttonStyles), with Pay's height as the default.
        #expect(PaymentViewLayout.walletHeight(styleHeight: styleHeight, payButtonHeight: payButtonHeight) == PayriffApplePayButtonStyle(height: styleHeight).resolvedHeight(default: payButtonHeight))
    }

    @Test("wallet.json viewReveal on iOS: the cases whose device check answers after the order, or never, are skipped (CONTRACT §20.3, Start); no case holds the order")
    func viewRevealIOSCases() throws {
        let reveal = try #require(WalletVectors.file).viewReveal
        // CONTRACT §20.3, Start: "On native iOS, canMakePayments answers synchronously at that
        // moment", when the view appears, so a check that answers after the order or never cannot
        // happen on iOS; those cases are for Android and Flutter.
        let skipped = reveal.cases.filter { !$0.canHappenOnIOS }
        #expect(!skipped.isEmpty && !WalletVectors.iosViewRevealCases.isEmpty)
        #expect(WalletVectors.iosViewRevealCases.count + skipped.count == reveal.cases.count)
        for vector in skipped {
            #expect(vector.walletConfigured && (vector.deviceAnswerMs ?? 0) >= 0, "\(vector.name)")
        }
        for vector in reveal.cases {
            #expect(vector.expect.orderAppliedAfterMs == 0, "the order is never held for the device check: \(vector.name)")
        }
        #expect(reveal.description.contains("Native iOS answers canMakePayments synchronously when the view appears"))
    }

    @Test("wallet.json viewReveal, iOS cases, in the view's state: a yes before the order shows the button disabled, and the order enables or hides it; no device check without a configuration", arguments: WalletVectors.iosViewRevealCases)
    func viewRevealState(_ vector: WalletVectors.ViewReveal.Case) {
        var state = PaymentViewState(strings: CardStrings(language: .en))
        // The view appears: the order load starts, and with a configuration the device is asked.
        state.orderWillLoad()
        state.deviceCanPayWithApplePay = vector.walletConfigured ? vector.deviceAnswer : nil
        #expect((state.deviceCanPayWithApplePay != nil) == vector.expect.deviceCheckStarted)
        #expect(state.isApplePayShown == (vector.expect.walletShownAtMs.map { $0 < 0 } ?? false), "before the order")
        #expect(!state.isApplePayEnabled, "disabled until the order is applied")

        // The order arrives and is applied at once.
        if vector.loadFails {
            _ = state.orderDidLoad(.failure(PayriffError(code: .networkError, message: "offline", isRetryable: true)))
        } else {
            let order = PayriffClientOrder(orderId: "o1", amount: 10.5, currency: "AZN", status: vector.orderOffered ? .created : .approved, paymentMethods: ["CARD"])
            _ = state.orderDidLoad(.success(order))
            let answer = state.deviceCanPayWithApplePay
            let offer = ApplePayOffer.decide(
                config: vector.walletConfigured ? WalletFixtures.config : nil,
                region: .az,
                isDeviceTrusted: true,
                order: order,
                canMakePayments: { answer ?? false },
                appName: { nil }
            )
            state.applePayRequest = offer.request
        }
        let shown = vector.expect.walletShownAtMs != nil && vector.expect.walletHiddenAtMs == nil
        #expect(state.isApplePayShown == shown, "after the order")
        #expect(state.isApplePayEnabled == (vector.expect.walletEnabledAtMs != nil), "after the order")
    }

    @Test("The payment view's Apple Pay state: a refused device or another order hides the button; the device is asked again for the next order")
    func applePayStateResets() {
        var state = PaymentViewState(strings: CardStrings(language: .en))
        state.orderWillLoad()
        state.deviceCanPayWithApplePay = true
        #expect(state.isApplePayShown && !state.isApplePayEnabled)
        #expect(state.deviceWasRefused(.deviceCompromised) != nil)
        #expect(!state.isApplePayShown, "a refused device never shows it")
        state.orderDidChange()
        #expect(state.deviceCanPayWithApplePay == nil && !state.isApplePayShown, "forgotten with the order")
        state.deviceCanPayWithApplePay = false
        #expect(!state.isApplePayShown, "a no never shows it")
    }

    // MARK: Google Pay (Android and Flutter)

    @Test("wallet.json's Google Pay sections are for Android and Flutter: native iOS has no Google Pay (CONTRACT §17.2)")
    func googlePaySectionsArePinned() throws {
        let file = try #require(WalletVectors.file)
        #expect(!file.googlePayMerchantIds.isEmpty && !file.googlePayEnvironments.isEmpty && !file.googlePayRequests.isEmpty)
        #expect(file.buttonStyles.googlePay.objectValue?["types"] != nil)
        // Revision 10's gateway parameters: Android and Flutter only.
        let gatewayCases = try Vectors.rawCaseCount("wallet", section: "googlePayGateway")
        #expect(gatewayCases > 0)
        let labels = Mirror(reflecting: PayriffConfig()).children.compactMap(\.label)
        #expect(labels.contains("applePay") && !labels.contains("googlePay"))
    }
}

extension ApplePayHarness {
    /// Waits until the 3DS sheet shows its first page.
    func waitFor3DSSheet() async throws {
        try await waitUntil(timeout: 20, "3DS sheet") { self.ui.isSheetPresented && !self.ui.loadedRequests.isEmpty }
    }
}
