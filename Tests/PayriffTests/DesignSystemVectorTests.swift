import CoreGraphics
import Foundation
import Testing
@testable import Payriff

/// `corner_smoothing.json` and `strings_override.json` (CONTRACT §18.2, §18.6), and the rules of
/// revision 8 that need no UIKit: the Pay button's text, the footer split, the error lines,
/// ``Payriff/isSupported`` and ``PayriffPaymentMethod``.
@Suite("Design-system options")
struct DesignSystemVectorTests {
    // MARK: - Vector models

    struct CornerSmoothingFile: Decodable, Sendable {
        struct Case: Decodable, Sendable, CustomStringConvertible {
            struct Expect: Decodable, Sendable {
                struct TopRight: Decodable, Sendable {
                    struct Arc: Decodable, Sendable {
                        let center: [Double]
                        let radius: Double
                        let startAngle: Double
                        let endAngle: Double
                    }

                    let start: [Double]
                    let cubic1: [[Double]]
                    let arc: Arc
                    let cubic2: [[Double]]
                }

                let radius: Double
                let smoothing: Double
                let p: Double
                let a: Double
                let b: Double
                let c: Double
                let d: Double
                let arcSectionLength: Double
                let arcMeasure: Double
                let topRight: TopRight
            }

            let name: String
            let width: Double
            let height: Double
            let radius: Double
            let smoothing: Double
            let expect: Expect
            var description: String { name }
        }

        let algorithm: [String]
        let cases: [Case]
    }

    struct StringsOverrideFile: Decodable, Sendable {
        struct FieldEntry: Decodable, Sendable {
            let field: String
            let source: String
            let key: String
        }

        struct ResolutionCase: Decodable, Sendable, CustomStringConvertible {
            let name: String
            let view: [String: String]
            let config: [String: String]
            let language: String
            let field: String
            let expect: String
            var description: String { name }
        }

        struct PayButtonCase: Decodable, Sendable, CustomStringConvertible {
            let name: String
            let style: [String: String]
            let strings: [String: String]
            let language: String?
            let amount: Decimal?
            let currency: String?
            let expect: String
            var description: String { name }
        }

        struct PoweredByCase: Decodable, Sendable, CustomStringConvertible {
            struct Parts: Decodable, Sendable {
                let before: String
                let after: String
            }

            let text: String
            let expect: Parts
            var description: String { text }
        }

        let fields: [FieldEntry]
        let resolution: [ResolutionCase]
        let payButton: [PayButtonCase]
        let poweredBy: [PoweredByCase]
    }

    static let corners = try? JSONDecoder().decode(CornerSmoothingFile.self, from: Vectors.data("corner_smoothing"))
    static let overrides = try? JSONDecoder().decode(StringsOverrideFile.self, from: Vectors.data("strings_override"))
    static var cornerCases: [CornerSmoothingFile.Case] { corners?.cases ?? [] }
    static var resolutionCases: [StringsOverrideFile.ResolutionCase] { overrides?.resolution ?? [] }
    static var payButtonCases: [StringsOverrideFile.PayButtonCase] { overrides?.payButton ?? [] }
    static var poweredByCases: [StringsOverrideFile.PoweredByCase] { overrides?.poweredBy ?? [] }

    @Test("Both vector files decode completely")
    func filesDecode() throws {
        let corners = try #require(Self.corners)
        #expect(!corners.algorithm.isEmpty)
        let rawCases = try Vectors.rawCount("corner_smoothing", key: "cases")
        #expect(corners.cases.count == rawCases)
        let overrides = try #require(Self.overrides)
        for (key, count) in [
            ("fields", overrides.fields.count), ("resolution", overrides.resolution.count),
            ("payButton", overrides.payButton.count), ("poweredBy", overrides.poweredBy.count),
        ] {
            let raw = try Vectors.rawCount("strings_override", key: key)
            #expect(count > 0 && count == raw, "strings_override.json \(key)")
        }
    }

    // MARK: - corner_smoothing.json (CONTRACT §18.2)

    private static func isClose(_ value: CGFloat, _ expected: Double, _ what: String, _ name: String) -> Bool {
        let close = abs(Double(value) - expected) <= 0.001
        if !close { Issue.record("\(name): \(what) is \(value), expected \(expected)") }
        return close
    }

    private static func isClose(_ point: CGPoint, _ expected: [Double], _ what: String, _ name: String) -> Bool {
        guard expected.count == 2 else {
            Issue.record("\(name): \(what) is not a point")
            return false
        }
        return isClose(point.x, expected[0], "\(what).x", name) && isClose(point.y, expected[1], "\(what).y", name)
    }

    @Test("corner_smoothing.json: the corner parameters and the top-right corner's points, within 0.001", arguments: cornerCases)
    func cornerSmoothing(_ vector: CornerSmoothingFile.Case) {
        let size = CGSize(width: vector.width, height: vector.height)
        let corner = CornerSmoothing.Corner(size: size, radius: vector.radius, smoothing: vector.smoothing)
        let expect = vector.expect
        let name = vector.name
        for (value, expected, what) in [
            (corner.radius, expect.radius, "radius"), (corner.smoothing, expect.smoothing, "smoothing"),
            (corner.p, expect.p, "p"), (corner.a, expect.a, "a"), (corner.b, expect.b, "b"), (corner.c, expect.c, "c"),
            (corner.d, expect.d, "d"), (corner.arcSectionLength, expect.arcSectionLength, "arcSectionLength"),
            (corner.arcMeasure, expect.arcMeasure, "arcMeasure"),
        ] {
            _ = Self.isClose(value, expected, what, name)
        }

        // The top-right corner as it is drawn: from (width - p, 0), clockwise on screen.
        let outline = corner.outline(at: CGPoint(x: vector.width, y: 0), along: CGVector(dx: 1, dy: 0), across: CGVector(dx: 0, dy: 1))
        let topRight = expect.topRight
        _ = Self.isClose(outline.start, topRight.start, "start", name)
        #expect(outline.firstCurve.count == 3 && topRight.cubic1.count == 3)
        for (index, point) in zip(topRight.cubic1.indices, topRight.cubic1) where index < outline.firstCurve.count {
            _ = Self.isClose(outline.firstCurve[index], point, "cubic1[\(index)]", name)
        }
        _ = Self.isClose(outline.arcCenter, topRight.arc.center, "arc.center", name)
        _ = Self.isClose(outline.arcRadius, topRight.arc.radius, "arc.radius", name)
        _ = Self.isClose(outline.arcStartAngle * 180 / .pi, topRight.arc.startAngle, "arc.startAngle", name)
        _ = Self.isClose(outline.arcEndAngle * 180 / .pi, topRight.arc.endAngle, "arc.endAngle", name)
        #expect(outline.secondCurve.count == 3 && topRight.cubic2.count == 3)
        for (index, point) in zip(topRight.cubic2.indices, topRight.cubic2) where index < outline.secondCurve.count {
            _ = Self.isClose(outline.secondCurve[index], point, "cubic2[\(index)]", name)
        }

        // The path starts with exactly these points, and fills the rectangle.
        let rect = CGRect(origin: .zero, size: size)
        let path = CornerSmoothing.path(in: rect, radius: vector.radius, smoothing: vector.smoothing)
        let box = path.boundingBoxOfPath
        #expect(abs(box.minX) < 0.001 && abs(box.minY) < 0.001 && abs(box.maxX - rect.maxX) < 0.001 && abs(box.maxY - rect.maxY) < 0.001, "\(name): \(box)")
        #expect(path.contains(CGPoint(x: rect.midX, y: rect.midY)))
        if corner.smoothing > 0, corner.radius > 0 {
            let elements = Self.elements(of: path)
            #expect(elements.first?.type == .moveToPoint)
            if let move = elements.first { _ = Self.isClose(move.points[0], topRight.start, "path move", name) }
            if elements.count > 1 {
                #expect(elements[1].type == .addCurveToPoint)
                for (index, point) in topRight.cubic1.enumerated() where index < elements[1].points.count {
                    _ = Self.isClose(elements[1].points[index], point, "path cubic1[\(index)]", name)
                }
            }
        }
    }

    /// The elements of `path`: their types and points.
    private static func elements(of path: CGPath) -> [(type: CGPathElementType, points: [CGPoint])] {
        var elements: [(type: CGPathElementType, points: [CGPoint])] = []
        path.applyWithBlock { element in
            let count: Int
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: count = 1
            case .addQuadCurveToPoint: count = 2
            case .addCurveToPoint: count = 3
            case .closeSubpath: count = 0
            @unknown default: count = 0
            }
            elements.append((element.pointee.type, (0..<count).map { element.pointee.points[$0] }))
        }
        return elements
    }

    @Test("Smoothing 0 is exactly the circular rounded rectangle; the radius is clamped to half the shorter side; radius 0 is square")
    func smoothingZero() {
        let rect = CGRect(x: 0, y: 0, width: 300, height: 48)
        #expect(CornerSmoothing.path(in: rect, radius: 12, smoothing: 0) == CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil))
        #expect(CornerSmoothing.path(in: rect, radius: 12, smoothing: -1) == CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil))
        #expect(CornerSmoothing.path(in: rect, radius: 12, smoothing: .nan) == CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil))
        #expect(CornerSmoothing.path(in: rect, radius: 99, smoothing: 0) == CGPath(roundedRect: rect, cornerWidth: 24, cornerHeight: 24, transform: nil))
        let pill = CGRect(x: 0, y: 0, width: 48, height: 48)
        #expect(CornerSmoothing.path(in: pill, radius: 24, smoothing: 0.6) == CGPath(roundedRect: pill, cornerWidth: 24, cornerHeight: 24, transform: nil), "no room for smoothing")
        #expect(CornerSmoothing.path(in: rect, radius: 0, smoothing: 0.6) == CGPath(rect: rect, transform: nil))
        #expect(CornerSmoothing.path(in: rect, radius: -3, smoothing: 0.6) == CGPath(rect: rect, transform: nil))
        #expect(CornerSmoothing.clamped(1.5) == 1 && CornerSmoothing.clamped(-0.2) == 0 && CornerSmoothing.clamped(.infinity) == 0)
    }

    @Test("A smoothed outline: the four corners are the same shape mirrored, inside the circular one, at any origin")
    func smoothedOutline() {
        let rect = CGRect(x: 10, y: 20, width: 300, height: 48)
        let path = CornerSmoothing.path(in: rect, radius: 12, smoothing: 0.6)
        let circular = CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil)
        // Sample the corner regions: mirrored points agree, and the smoothed shape never reaches
        // outside the circular one.
        for dx in stride(from: 0.25, through: 24, by: 0.75) {
            for dy in stride(from: 0.25, through: 24, by: 0.75) {
                let corners = [
                    CGPoint(x: rect.minX + dx, y: rect.minY + dy), CGPoint(x: rect.maxX - dx, y: rect.minY + dy),
                    CGPoint(x: rect.maxX - dx, y: rect.maxY - dy), CGPoint(x: rect.minX + dx, y: rect.maxY - dy),
                ]
                let inside = corners.map { path.contains($0) }
                #expect(Set(inside).count == 1, "mirrored at (\(dx), \(dy))")
                if inside[0] { #expect(circular.contains(corners[0]), "inside the circular corner at (\(dx), \(dy))") }
            }
        }
        // It leaves the sides 19.2 from the corner (p = 1.6 R) instead of 12: 12 from the corner the
        // circular shape is on its side, the smoothed one already about 0.11 below it.
        #expect(path.contains(CGPoint(x: rect.minX + 19.5, y: rect.minY + 0.05)))
        #expect(!path.contains(CGPoint(x: rect.minX + 12, y: rect.minY + 0.05)))
        #expect(circular.contains(CGPoint(x: rect.minX + 12, y: rect.minY + 0.05)))
    }

    @Test("A border is stroked along the same shape inset by half its width, with the radius R − bw/2, inside the bounds")
    func borderPath() {
        let rect = CGRect(x: 0, y: 0, width: 42, height: 28)
        for smoothing in [0, 0.6, 1] as [CGFloat] {
            for width in [1, 2, 10] as [CGFloat] {
                let border = CornerSmoothing.borderPath(in: rect, radius: 4, smoothing: smoothing, lineWidth: width)
                #expect(border == CornerSmoothing.path(in: rect.insetBy(dx: width / 2, dy: width / 2), radius: max(0, 4 - width / 2), smoothing: smoothing))
                let stroked = border.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .miter, miterLimit: 10)
                let box = stroked.boundingBoxOfPath
                #expect(box.minX >= -0.001 && box.minY >= -0.001 && box.maxX <= 42.001 && box.maxY <= 28.001, "\(smoothing) \(width): \(box)")
            }
        }
        // At smoothing 0 the border is the circular one a layer draws: radius 3.5 at 0.5.
        #expect(CornerSmoothing.borderPath(in: rect, radius: 4, smoothing: 0, lineWidth: 1) == CGPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
        #expect(CornerSmoothing.borderPath(in: rect, radius: 4, smoothing: 0.6, lineWidth: 100).isEmpty, "a border wider than the shape")
    }

    // MARK: - strings_override.json (CONTRACT §18.6)

    /// `values` as ``PayriffStrings``: the vector's field names are its properties.
    private static func strings(_ values: [String: String]) throws -> PayriffStrings {
        var strings = PayriffStrings()
        for (name, value) in values {
            let field = try #require(PayriffStrings.Field(rawValue: name), "\(name) is a field of PayriffStrings")
            strings[keyPath: field.keyPath] = value
        }
        return strings
    }

    private static func language(_ code: String) throws -> PayriffLanguage {
        try #require(PayriffLanguage(rawValue: code.uppercased()))
    }

    @Test("strings_override.json fields: every field of PayriffStrings and the key it replaces, in order")
    func fields() throws {
        let file = try #require(Self.overrides)
        #expect(PayriffStrings.Field.allCases.map(\.rawValue) == file.fields.map(\.field))
        for entry in file.fields {
            let field = try #require(PayriffStrings.Field(rawValue: entry.field))
            #expect(field.source.rawValue == entry.source, "\(entry.field)")
            #expect(field.key == entry.key, "\(entry.field)")
        }
        // Each field's built-in text is its key's text in card_strings.json or strings.json.
        let sheet = Vectors.strings
        for field in PayriffStrings.Field.allCases {
            for language in PayriffLanguage.allCases {
                let code = language.rawValue.lowercased()
                let expected: String?
                switch field.source {
                case .cardStrings:
                    let parts = field.key.split(separator: ".").map(String.init)
                    expected = CardVectors.strings[code]?[parts[0]]?[parts[1]]
                case .strings:
                    expected = sheet[field.key]?[code]
                }
                if field == .dialogOk || field == .dialogCancel {
                    #expect(PayriffStrings.builtIn(field, language) == nil, "the iOS SDK draws no JavaScript dialogs")
                    #expect(expected != nil)
                } else {
                    #expect(expected != nil, "\(field.key) \(code) is in the vectors")
                    #expect(PayriffStrings.builtIn(field, language) == expected, "\(field) \(code)")
                }
            }
        }
    }

    @Test("Every field replaces its text wherever the SDK shows it")
    func everyFieldIsUsed() throws {
        for field in PayriffStrings.Field.allCases where field != .dialogOk && field != .dialogCancel {
            var mine = PayriffStrings()
            mine[keyPath: field.keyPath] = "Mine \(field.rawValue)"
            let card = CardStrings(language: .ru, overrides: mine)
            let sheet = mine.merged(over: PayriffStrings(language: .ru))
            let shown: [String] = PayriffCardField.allCases.flatMap { cardField in
                [card.label(cardField), card.placeholder(cardField)] + PayriffCardFieldError.allCases.map { card.message(cardField, $0) }
            } + [card.cardInformation] + CardStrings.ViewText.allCases.map { card.view($0) } + PayriffStrings.Key.allCases.map { sheet[$0] }
            #expect(shown.contains("Mine \(field.rawValue)"), "\(field)")
        }
        // An error without a text of its own takes the field's "invalid" text, yours too.
        let card = CardStrings(language: .en, overrides: PayriffStrings(cvcInvalid: "CVC no", holderInvalid: "Name no"))
        #expect(card.message(.cvv, .unsupported) == "CVC no")
        #expect(card.message(.holder, .incomplete) == "Name no")
        #expect(card.message(.number, .unsupported) == "This card type is not supported", "a text of its own")
    }

    @Test("strings_override.json resolution: the view's text, else the configuration's, else the built-in one; blank is not set, values are kept as given", arguments: resolutionCases)
    func resolution(_ vector: StringsOverrideFile.ResolutionCase) throws {
        let language = try Self.language(vector.language)
        let merged = try Self.strings(vector.view).merged(over: Self.strings(vector.config))
        let field = try #require(PayriffStrings.Field(rawValue: vector.field))
        // The whole chain, as the SDK resolves every text.
        #expect(merged.merged(over: PayriffStrings(language: language))[keyPath: field.keyPath] == vector.expect)
        // The screens' own lookups.
        switch field.source {
        case .cardStrings:
            let card = CardStrings(language: language, overrides: merged)
            let shown = PayriffCardField.allCases.flatMap { cardField in
                [card.label(cardField), card.placeholder(cardField)] + PayriffCardFieldError.allCases.map { card.message(cardField, $0) }
            } + CardStrings.ViewText.allCases.map { card.view($0) }
            #expect(shown.contains(vector.expect))
        case .strings:
            let sheet = merged.merged(over: PayriffStrings(language: language))
            #expect(PayriffStrings.Key.allCases.map { sheet[$0] }.contains(vector.expect))
        }
    }

    @Test("strings_override.json payButton: payButtonTitle is the whole text, then payButtonLabel, then PayriffStrings.pay, then view.pay, with the amount", arguments: payButtonCases)
    func payButton(_ vector: StringsOverrideFile.PayButtonCase) throws {
        let languages = try vector.language.map { [try Self.language($0)] } ?? PayriffLanguage.allCases
        for language in languages {
            var state = PaymentViewState(strings: CardStrings(language: language, overrides: try Self.strings(vector.strings)))
            state.payButtonTitle = vector.style["payButtonTitle"]
            state.payButtonLabel = vector.style["payButtonLabel"]
            if let amount = vector.amount {
                _ = state.orderDidLoad(.success(PayriffClientOrder(orderId: "o1", amount: amount, currency: vector.currency, status: .created, paymentMethods: ["CARD"])))
            }
            #expect(state.payTitle == vector.expect, "\(vector.name) in \(language)")
        }
    }

    @Test("payButtonTitle: trimmed, blank counts as none, the same text in every state")
    func payButtonTitleStates() {
        var state = PaymentViewState(strings: CardStrings(language: .az))
        state.payButtonTitle = "  Ödə €12 \n"
        #expect(state.payTitle == "Ödə €12", "trimmed, while loading")
        _ = state.orderDidLoad(.success(PayriffClientOrder(orderId: "o1", amount: 1, currency: "AZN", status: .approved)))
        #expect(state.payTitle == "Ödə €12", "an order that cannot be paid")
        _ = state.orderDidLoad(.failure(PayriffError(code: .networkError, message: "offline")))
        #expect(state.payTitle == "Ödə €12", "a failed load")
        state.payButtonTitle = " "
        #expect(state.payTitle == "Ödə")
    }

    @Test("strings_override.json poweredBy: split at the first Payriff for the logo; without it the text, a space and the logo", arguments: poweredByCases)
    func poweredBy(_ vector: StringsOverrideFile.PoweredByCase) {
        let parts = CardStrings(language: .en, overrides: PayriffStrings(poweredBy: vector.text)).footerParts
        #expect(parts.before == vector.expect.before)
        #expect(parts.after == vector.expect.after)
    }

    @Test("The built-in footers keep their split in every language")
    func builtInFooters() {
        for language in PayriffLanguage.allCases {
            let strings = CardStrings(language: language)
            let parts = strings.footerParts
            #expect(parts.before + CardStrings.logoWord + parts.after == strings.view(.poweredBy), "\(language)")
        }
        let twice = CardStrings(language: .en, overrides: PayriffStrings(poweredBy: "Payriff and Payriff")).footerParts
        #expect(twice.before == "" && twice.after == " and Payriff", "the first one")
    }

    @Test("errorMessages: the line's own text first, then errorMessages, then the built-in text or the error's message; PayriffError.message in results stays English")
    func errorMessages() throws {
        let mine = PayriffStrings(errorMessages: [
            .sessionExpired: "Oturum doldu",
            .orderNotPayable: "Ödenemez",
            .deviceCompromised: "Cihaz desteklenmiyor",
            .networkError: "  ",
        ])
        var state = PaymentViewState(strings: CardStrings(language: .en, overrides: mine.merged(over: PayriffStrings())))
        let expired = PayriffError(code: .sessionExpired, message: "The order was not found or its client secret expired (HTTP 404). Create a new order.", isFatal: true)
        let report = state.orderDidLoad(.failure(expired))
        let fatal = try #require(report)
        #expect(fatal.error?.message == expired.message, "the result keeps the English message")
        #expect(state.errorMessage == "Oturum doldu")

        var offline = PaymentViewState(strings: CardStrings(language: .en, overrides: mine.merged(over: PayriffStrings())))
        _ = offline.orderDidLoad(.failure(PayriffError(code: .networkError, message: "Could not reach Payriff.")))
        #expect(offline.errorMessage == "Could not reach Payriff.", "a blank entry counts as none")

        var notPayable = PaymentViewState(strings: CardStrings(language: .en, overrides: mine))
        _ = notPayable.orderDidLoad(.success(PayriffClientOrder(orderId: "o1", status: .approved)))
        #expect(notPayable.errorMessage == "Ödenemez", "ORDER_NOT_PAYABLE's text over the built-in view.notPayable")
        var mineWithField = mine
        mineWithField.notPayable = "Kartla ödenemez"
        mineWithField.deviceNotSupported = "Bu cihazda olmaz"
        var field = PaymentViewState(strings: CardStrings(language: .en, overrides: mineWithField))
        _ = field.orderDidLoad(.success(PayriffClientOrder(orderId: "o1", status: .approved)))
        #expect(field.errorMessage == "Kartla ödenemez", "the line's own text wins over errorMessages")
        var builtIn = PaymentViewState(strings: CardStrings(language: .az))
        _ = builtIn.orderDidLoad(.success(PayriffClientOrder(orderId: "o1", status: .approved)))
        #expect(builtIn.errorMessage == "Bu sifarişi kartla ödəmək mümkün deyil", "then the built-in text")

        var device = PaymentViewState(strings: CardStrings(language: .ru, overrides: mine))
        let refusal = device.deviceWasRefused(.deviceCompromised)
        #expect(refusal == .failed(.deviceCompromised), "the result keeps its message")
        #expect(device.errorMessage == "Cihaz desteklenmiyor")
        var deviceField = PaymentViewState(strings: CardStrings(language: .ru, overrides: mineWithField))
        _ = deviceField.deviceWasRefused(.deviceCompromised)
        #expect(deviceField.errorMessage == "Bu cihazda olmaz", "the line's own text wins over errorMessages")

        var paid = PaymentViewState(strings: CardStrings(language: .en, overrides: mine))
        _ = paid.orderDidLoad(.success(PayriffClientOrder(orderId: "o1", amount: 1, currency: "AZN", status: .created, paymentMethods: ["CARD"])))
        paid.paymentWillStart()
        paid.paymentDidFinish(.failed(PayriffError(code: .orderNotPayable, message: "The order cannot be paid (HTTP 400).")))
        #expect(paid.errorMessage == "Ödenemez")
    }

    @Test("Merging: the view's texts and error messages win, blank ones are dropped, values are kept as given")
    func merging() {
        let view = PayriffStrings(pay: " Öde ", secureNote: "\n", errorMessages: [.networkError: "Bağlantı yok", .unauthorized: " "])
        let config = PayriffStrings(pay: "Pay now", secureNote: "Güvenli", errorMessages: [.unauthorized: "Yetkisiz", .rateLimited: "Çok fazla"])
        let merged = view.merged(over: config)
        #expect(merged.pay == " Öde ")
        #expect(merged.secureNote == "Güvenli")
        #expect(merged.errorMessages == [.networkError: "Bağlantı yok", .unauthorized: "Yetkisiz", .rateLimited: "Çok fazla"])
        #expect(PayriffStrings().merged(over: PayriffStrings()) == PayriffStrings())
        #expect(PayriffStrings() == PayriffStrings(), "all optional")
    }

    // MARK: - Payriff.isSupported, PayriffPaymentMethod (CONTRACT §18.5, §18.8)

    @Test("Payriff.isSupported is always true on iOS; PayriffPaymentMethod has the shared names")
    func supportAndMethods() {
        #expect(Payriff.isSupported)
        #expect(PayriffPaymentMethod.allCases == [.card, .applePay, .googlePay])
        #expect(PayriffPaymentMethod.allCases.map(\.rawValue) == ["CARD", "APPLE_PAY", "GOOGLE_PAY"])
    }

    @Test("PayriffConfig.strings defaults to no texts and stays out of the description")
    func configStrings() {
        var config = PayriffConfig()
        #expect(config.strings == PayriffStrings())
        config.strings.pay = "Öde"
        #expect(!config.description.contains("Öde"))
        #expect(config.description == PayriffConfig().description)
        #expect(PayriffConfig(strings: PayriffStrings(sheetTitle: "Ödeme")).strings.sheetTitle == "Ödeme")
    }
}
