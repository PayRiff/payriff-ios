import CoreGraphics
import Foundation
import Testing
@testable import Payriff

/// CONTRACT revision 9 (§19, Payriff.js 1.3.1) without UIKit: the 3-D Secure Method steps and
/// timing, mada, Arabic and the Apple Pay networks of region `ksa`. The method flow itself is in
/// ``CardFlowTests``.
@Suite("Payriff.js 1.3.1 alignment")
struct PayriffJSAlignmentTests {
    // MARK: - 3-D Secure Method (CONTRACT §19.1)

    @Test("card_next_action.json methodSteps: the issuer's web view needs its URL and its data; the server's its URL", arguments: CardVectors.methodStepCases)
    func methodSteps(_ vector: CardNextActionVectors.MethodStepCase) throws {
        let entries: [Any] = vector.clientRequest.keys.sorted().map { key in
            let value: Any = vector.clientRequest[key].flatMap { $0 }.map { $0 as Any } ?? NSNull()
            return ["key": key, "value": value] as [String: Any]
        }
        let action = CardNextAction(payload: ["nextAction": "THREE_DS", "clientRequest": entries])
        let steps = try #require(action.methodSteps, "\(action)")
        #expect(steps.issuer == vector.expect.issuer)
        #expect(steps.server == vector.expect.server)
    }

    @Test("card_next_action.json threeDsTiming: 10 s for the pages, 60 s for /three-ds with one retry, wait every 2 s for 30 s")
    @MainActor
    func threeDsTiming() throws {
        let timing = try #require(CardVectors.nextActionSteps?.threeDsTiming)
        #expect(CardPaymentFlow.methodLoadTimeout == timing.methodLoadTimeoutSeconds)
        #expect(ClientAPIClient.threeDSTimeout == timing.threeDsRequestTimeoutSeconds)
        #expect(CardPaymentFlow.threeDSRetries == timing.threeDsRetries)
        #expect(CardPaymentFlow.threeDSRetryDelay == 1, "CONTRACT §19.1: the retry after 1 s")
        #expect(CardPaymentFlow.threeDSWaitInterval == timing.waitIntervalSeconds)
        #expect(CardPaymentFlow.threeDSWaitLimit == timing.waitLimitSeconds)
        let afterMethod = try Vectors.rawCount("card_next_action", key: "afterMethod")
        let methodSteps = try Vectors.rawCount("card_next_action", key: "methodSteps")
        #expect(CardVectors.afterMethodCases.count == afterMethod && afterMethod > 0)
        #expect(CardVectors.methodStepCases.count == methodSteps && methodSteps > 0)
    }

    // MARK: - mada (CONTRACT §19.2)

    @Test("card_validation.json madaBins: Payriff.js's 113 BINs, exact ranges of 6 or 8 digits, checked first, 16 digits")
    func madaBins() throws {
        let vectors = try #require(CardVectors.validation)
        #expect(CardValidation.madaBins == vectors.madaBins)
        #expect(CardValidation.madaBins.count == 113)
        #expect(CardValidation.madaBins.allSatisfy { ($0.count == 6 || $0.count == 8) && $0.allSatisfy(\.isNumber) })
        #expect(Set(CardValidation.madaBins).count == 113, "no duplicates")
        let rule = try #require(CardValidation.brands.first)
        #expect(rule.brand == .mada, "mada is checked first")
        #expect(rule.ranges.map(\.0) == CardValidation.madaBins && rule.ranges.allSatisfy { $0.0 == $0.1 })
        #expect(rule.lengths == [16])
        #expect(PayriffCardBrand.mada.rawValue == "mada")
    }

    @Test("A co-badged card shows Visa or Mastercard until its whole mada BIN is typed")
    func coBadged() {
        for digits in ["4", "40", "403", "4030", "40302"] {
            #expect(CardValidation.detectBrand(digits) == .visa, "\(digits)")
        }
        #expect(CardValidation.detectBrand("403024") == .mada)
        #expect(CardValidation.detectBrand("4030240000000008") == .mada)
        #expect(CardValidation.detectBrand("4545") == .visa)
        #expect(CardValidation.detectBrand("4548870") == .visa, "an 8-digit BIN needs all 8")
        #expect(CardValidation.detectBrand("45488707") == .mada)
        #expect(CardValidation.detectBrand("223379") == .mastercard)
        #expect(CardValidation.detectBrand("22337902") == .mada)
        #expect(CardValidation.validateNumber("4030240000000008").valid)
        #expect(CardFormatting.formatNumber("40302400000000089999") == "4030 2400 0000 0008", "the 16-digit cap stays")
    }

    @Test("mada-only BINs are accepted; while their BIN is typed the number is incomplete, not unsupported")
    func madaOnly() {
        for prefix in ["5043", "50430", "5888", "58884", "5890", "5892", "6049", "60490", "6051", "6361", "9682", "96820"] {
            let result = CardValidation.validateNumber(prefix)
            #expect(result.errorCode == .incomplete, "\(prefix)")
            #expect(result.brand == nil, "\(prefix): unknown until the whole BIN")
        }
        for bin in ["504300", "588845", "589206", "604906", "605141", "636120", "968201", "968211"] {
            #expect(CardValidation.detectBrand(bin) == .mada, "\(bin)")
            #expect(CardValidation.validateNumber(bin).errorCode == .incomplete, "\(bin)")
        }
        // Outside every BIN and brand, still unsupported.
        for digits in ["5044", "6050", "9683", "62", "6011111111111117"] {
            #expect(CardValidation.validateNumber(digits).errorCode == .unsupported, "\(digits)")
        }
    }

    @Test("The mada mark: Payriff.js's drawing at 1:1, centred in the 36×24 badge, in its colours")
    func madaMark() {
        #expect(CardBrandMark.madaOrigin(in: CardBrandMark.badgeSize) == CGPoint(x: 2, y: 2))
        #expect(CardBrandMark.madaBox == CGSize(width: 32, height: 20))
        #expect(CardBrandMark.madaBlueBar == CGRect(x: 3, y: 7, width: 5, height: 2.5))
        #expect(CardBrandMark.madaGreenBar == CGRect(x: 3, y: 10.5, width: 5, height: 2.5))
        #expect(CardBrandMark.Color.madaBlue == 0x259BD6 && CardBrandMark.Color.madaGreen == 0x84B740 && CardBrandMark.Color.madaText == 0x1F2A44)
        #expect(CardBrandMark.madaText == "mada" && CardBrandMark.madaFontSize == 8.5)
        #expect(CardBrandMark.madaTextCenterX == 19.5 && CardBrandMark.madaTextBaseline == 13.5)
        // Inside the box and the badge.
        let box = CGRect(origin: .zero, size: CardBrandMark.madaBox)
        #expect(box.contains(CardBrandMark.madaBlueBar) && box.contains(CardBrandMark.madaGreenBar))
    }

    // MARK: - Arabic (CONTRACT §19.3)

    @Test("Arabic: AR, right to left, its texts in card_strings.json and strings.json; the number, expiry and CVC placeholders stay Latin")
    func arabic() {
        #expect(PayriffLanguage.ar.rawValue == "AR")
        #expect(PayriffLanguage.allCases.filter(\.isRightToLeft) == [.ar])
        let card = CardStrings(language: .ar)
        #expect(card.view(.pay) == "ادفع")
        #expect(card.label(.holder) == "اسم حامل البطاقة")
        #expect(card.placeholder(.number) == "1234 1234 1234 1234")
        #expect(card.placeholder(.expiry) == "MM / YY")
        #expect(card.placeholder(.cvv) == "CVC")
        #expect(card.poweredByParts?.before == "مدعوم من ")
        #expect(PayriffStrings(language: .ar)[.title] == "الدفع")
        #expect(PayriffStrings(language: .ar)[.cancelConfirmNo] == "متابعة الدفع")
        // An order language of AR is read.
        let order = ClientAPIClient.parseOrder(["orderId": "o1", "language": "ar", "status": "CREATED"], requestedOrderId: "o1")
        #expect(order.language == .ar)
    }

    @Test("Device language: ar gives AR; a locale of no supported language gives EN in region az and AR in region ksa")
    func deviceLanguage() {
        #expect(PayriffLanguage(localeIdentifier: "ar-SA", region: .az) == .ar)
        #expect(PayriffLanguage(localeIdentifier: "tr-TR", region: .az) == .en)
        #expect(PayriffLanguage(localeIdentifier: "tr-TR", region: .ksa) == .ar)
        #expect(PayriffLanguage(localeIdentifier: "en-SA", region: .ksa) == .en, "a supported language stays")
        #expect(PayriffLanguage(localeIdentifier: "ru", region: .ksa) == .ru)
        #expect(PayriffLanguage(localeIdentifier: "tr-TR") == .en, "region az by default")
        #expect(PayriffLanguage.allCases.contains(PayriffLanguage.device(region: .ksa)))
        #expect(PayriffLanguage.device == PayriffLanguage.device(region: .az))
    }

    // MARK: - Apple Pay networks (CONTRACT §19.4)

    @Test("wallet.json applePayNetworks: [visa, masterCard] in region az; mada first in region ksa")
    func applePayNetworks() throws {
        let raw = try #require(try JSONSerialization.jsonObject(with: Vectors.data("wallet")) as? [String: Any])
        let networks = try #require(raw["applePayNetworks"] as? [String: Any])
        for region in PayriffRegion.allCases {
            #expect(region.applePayNetworkNames == networks[region.rawValue] as? [String], "\(region)")
        }
        let request = ApplePayRequest(merchantIdentifier: "merchant.x", countryCode: "SA", currencyCode: "SAR", label: "Shop", amount: "1.00")
        #expect(request.region == .ksa)
        #expect(request.networkNames == ["mada", "visa", "masterCard"])
        #expect(ApplePayRequest(merchantIdentifier: "merchant.x", countryCode: "AZ", currencyCode: "AZN", label: "Shop", amount: "1.00").networkNames == ["visa", "masterCard"])
    }
}
