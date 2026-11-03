/// The card form's copy: labels, placeholders, the "Card information" title and field errors in
/// az/en/ru/ar (CONTRACT §16.4, §19.3), and the texts of the payment view (`view.*`, CONTRACT
/// §16.14, §17.9).
///
/// The table must equal `vectors/card_strings.json` exactly; a unit test enforces this. The texts
/// are kept in code, not in a resource bundle, so SPM and CocoaPods builds behave the same. Your
/// texts (``PayriffStrings``, CONTRACT §18.6) replace them through ``overrides``.
struct CardStrings: Sendable, Equatable {
    /// The language the texts are shown in.
    let language: PayriffLanguage
    /// Your texts in place of the built-in ones: the payment view's over the configuration's,
    /// blank ones dropped (``PayriffStrings/merged(over:)``).
    let overrides: PayriffStrings

    init(language: PayriffLanguage, overrides: PayriffStrings = PayriffStrings()) {
        self.language = language
        self.overrides = overrides
    }

    /// Your text of `field`, when you set one.
    private func override(_ field: PayriffStrings.Field) -> String? {
        PayriffStrings.nonBlank(overrides[keyPath: field.keyPath])
    }

    /// The field's label: the title above it, and its VoiceOver label.
    func label(_ field: PayriffCardField) -> String {
        override(.label(field)) ?? Self.labels[language]?[field] ?? Self.labels[.en]?[field] ?? field.rawValue
    }

    /// The title of the card box of the grouped layout (`group.cardInformation`).
    var cardInformation: String {
        override(.cardInformationLabel) ?? Self.cardInformationTitles[language] ?? Self.cardInformationTitles[.en] ?? "Card information"
    }

    /// The field's placeholder.
    func placeholder(_ field: PayriffCardField) -> String {
        override(.placeholder(field)) ?? Self.placeholders[language]?[field] ?? Self.placeholders[.en]?[field] ?? ""
    }

    /// A text of the payment view (`view.*` of `card_strings.json`).
    func view(_ text: ViewText) -> String {
        override(.view(text)) ?? builtIn(text)
    }

    /// The text of an error line that has a text of its own (CONTRACT §18.6): your text for it,
    /// else your ``PayriffStrings/errorMessages`` text for `code`, else the built-in text.
    func errorLine(_ text: ViewText, code: PayriffError.Code) -> String {
        override(.view(text)) ?? overrides.errorMessage(for: code) ?? builtIn(text)
    }

    private func builtIn(_ text: ViewText) -> String {
        Self.viewTexts[language]?[text] ?? Self.viewTexts[.en]?[text] ?? ""
    }

    /// `view.poweredBy` split at the first "Payriff" (CONTRACT §16.14): the text before and after
    /// the word, spaces included, where the payment view puts the logo. "Powered by Payriff" gives
    /// ("Powered by ", ""), "Payriff tərəfindən hazırlanıb" gives ("", " tərəfindən hazırlanıb").
    /// `nil` when the text has no "Payriff" (``footerParts``).
    var poweredByParts: (before: String, after: String)? {
        let text = view(.poweredBy)
        guard let range = text.range(of: Self.logoWord) else { return nil }
        return (String(text[..<range.lowerBound]), String(text[range.upperBound...]))
    }

    /// What the footer shows before and after the logo (CONTRACT §18.6, `strings_override.json` →
    /// `poweredBy`): ``poweredByParts``, or, for a text without "Payriff", the text and a space
    /// before the logo.
    var footerParts: (before: String, after: String) {
        poweredByParts ?? (view(.poweredBy) + " ", "")
    }

    /// The word of `view.poweredBy` that the logo replaces.
    static let logoWord = "Payriff"

    /// The keys of `view.*`.
    enum ViewText: String, CaseIterable, Sendable {
        /// The Pay button; the amount and the currency follow it.
        case pay
        /// The line next to the lock.
        case secure
        /// The footer; "Payriff" is replaced by the logo.
        case poweredBy
        /// The error line of an order that loaded but cannot be paid by card.
        case notPayable
        /// The error line on a compromised device (CONTRACT §16.16).
        case deviceNotSupported
        /// The divider between the wallet button and the card form (CONTRACT §17.9).
        case orPayByCard
    }

    /// The error text for `error` in `field`. An error without a specific text falls back to the
    /// field's `invalid` text, yours when you set one.
    func message(_ field: PayriffCardField, _ error: PayriffCardFieldError) -> String {
        let table = Self.messages[language] ?? Self.messages[.en] ?? [:]
        let shown = PayriffStrings.Field.message(field, error) == nil ? .invalid : error
        return PayriffStrings.Field.message(field, shown).flatMap(override) ?? table[field]?[shown] ?? table[field]?[.invalid] ?? error.rawValue
    }

    static let messages: [PayriffLanguage: [PayriffCardField: [PayriffCardFieldError: String]]] = [
        .az: [
            .number: [
                .required: "Kart nömrəsini daxil edin",
                .incomplete: "Kart nömrəsi tam deyil",
                .invalid: "Kart nömrəsi yanlışdır",
                .unsupported: "Bu kart növü dəstəklənmir",
            ],
            .expiry: [
                .required: "Bitmə tarixini daxil edin",
                .incomplete: "Bitmə tarixi tam deyil",
                .invalid: "Bitmə tarixi yanlışdır",
                .expired: "Kartın müddəti bitib",
            ],
            .cvv: [
                .required: "CVV daxil edin",
                .incomplete: "CVV tam deyil",
                .invalid: "CVV yanlışdır",
            ],
            .holder: [
                .required: "Kart sahibinin adını daxil edin",
                .invalid: "Kart sahibinin adı yanlışdır",
            ],
        ],
        .en: [
            .number: [
                .required: "Enter your card number",
                .incomplete: "Card number is incomplete",
                .invalid: "Card number is invalid",
                .unsupported: "This card type is not supported",
            ],
            .expiry: [
                .required: "Enter the expiry date",
                .incomplete: "Expiry date is incomplete",
                .invalid: "Expiry date is invalid",
                .expired: "This card has expired",
            ],
            .cvv: [
                .required: "Enter the CVV",
                .incomplete: "CVV is incomplete",
                .invalid: "CVV is invalid",
            ],
            .holder: [
                .required: "Enter the cardholder name",
                .invalid: "Cardholder name is invalid",
            ],
        ],
        .ru: [
            .number: [
                .required: "Введите номер карты",
                .incomplete: "Номер карты введён не полностью",
                .invalid: "Неверный номер карты",
                .unsupported: "Этот тип карты не поддерживается",
            ],
            .expiry: [
                .required: "Введите срок действия",
                .incomplete: "Срок действия введён не полностью",
                .invalid: "Неверный срок действия",
                .expired: "Срок действия карты истёк",
            ],
            .cvv: [
                .required: "Введите CVV",
                .incomplete: "CVV введён не полностью",
                .invalid: "Неверный CVV",
            ],
            .holder: [
                .required: "Введите имя владельца карты",
                .invalid: "Неверное имя владельца карты",
            ],
        ],
        .ar: [
            .number: [
                .required: "أدخل رقم البطاقة",
                .incomplete: "رقم البطاقة غير مكتمل",
                .invalid: "رقم البطاقة غير صحيح",
                .unsupported: "نوع البطاقة هذا غير مدعوم",
            ],
            .expiry: [
                .required: "أدخل تاريخ الانتهاء",
                .incomplete: "تاريخ الانتهاء غير مكتمل",
                .invalid: "تاريخ الانتهاء غير صحيح",
                .expired: "انتهت صلاحية هذه البطاقة",
            ],
            .cvv: [
                .required: "أدخل رمز التحقق (CVV)",
                .incomplete: "رمز التحقق غير مكتمل",
                .invalid: "رمز التحقق غير صحيح",
            ],
            .holder: [
                .required: "أدخل اسم حامل البطاقة",
                .invalid: "اسم حامل البطاقة غير صحيح",
            ],
        ],
    ]

    /// The placeholders of Payriff's hosted payment page; only the holder's is translated. The
    /// number, expiry and CVC placeholders stay Latin, also in Arabic: those fields are always
    /// left to right (CONTRACT §18.7, §19.3).
    static let placeholders: [PayriffLanguage: [PayriffCardField: String]] = [
        .az: [.number: "1234 1234 1234 1234", .expiry: "MM / YY", .cvv: "CVC", .holder: "Kart sahibinin adı"],
        .en: [.number: "1234 1234 1234 1234", .expiry: "MM / YY", .cvv: "CVC", .holder: "Card holder"],
        .ru: [.number: "1234 1234 1234 1234", .expiry: "MM / YY", .cvv: "CVC", .holder: "Владелец карты"],
        .ar: [.number: "1234 1234 1234 1234", .expiry: "MM / YY", .cvv: "CVC", .holder: "اسم حامل البطاقة"],
    ]

    static let labels: [PayriffLanguage: [PayriffCardField: String]] = [
        .az: [.number: "Kart nömrəsi", .expiry: "Bitmə tarixi", .cvv: "CVV kodu", .holder: "Kart sahibinin adı"],
        .en: [.number: "Card number", .expiry: "Expiry date", .cvv: "Security code", .holder: "Card holder"],
        .ru: [.number: "Номер карты", .expiry: "Срок действия", .cvv: "Код безопасности", .holder: "Владелец карты"],
        .ar: [.number: "رقم البطاقة", .expiry: "تاريخ الانتهاء", .cvv: "رمز التحقق", .holder: "اسم حامل البطاقة"],
    ]

    /// `group.cardInformation`.
    static let cardInformationTitles: [PayriffLanguage: String] = [
        .az: "Kart məlumatları",
        .en: "Card information",
        .ru: "Информация о карте",
        .ar: "معلومات البطاقة",
    ]

    /// `view.*`: the payment view's Pay button, secure line, footer, not-payable line, the line
    /// of a compromised device and the wallet divider.
    static let viewTexts: [PayriffLanguage: [ViewText: String]] = [
        .az: [
            .pay: "Ödə",
            .secure: "PCI DSS ilə təhlükəsiz ödəniş",
            .poweredBy: "Payriff tərəfindən hazırlanıb",
            .notPayable: "Bu sifarişi kartla ödəmək mümkün deyil",
            .deviceNotSupported: "Təhlükəsizlik səbəbilə bu cihazda kartla ödəniş mümkün deyil",
            .orPayByCard: "Və ya kartla ödəyin",
        ],
        .en: [
            .pay: "Pay",
            .secure: "Proceed securely by PCI DSS",
            .poweredBy: "Powered by Payriff",
            .notPayable: "This order cannot be paid by card",
            .deviceNotSupported: "Card payments aren't available on this device for security reasons",
            .orPayByCard: "Or pay by card",
        ],
        .ru: [
            .pay: "Оплатить",
            .secure: "Безопасная оплата по PCI DSS",
            .poweredBy: "При поддержке Payriff",
            .notPayable: "Этот заказ нельзя оплатить картой",
            .deviceNotSupported: "По соображениям безопасности оплата картой на этом устройстве недоступна",
            .orPayByCard: "Или оплатите картой",
        ],
        .ar: [
            .pay: "ادفع",
            .secure: "دفع آمن وفق PCI DSS",
            .poweredBy: "مدعوم من Payriff",
            .notPayable: "لا يمكن دفع هذا الطلب بالبطاقة",
            .deviceNotSupported: "الدفع بالبطاقة غير متاح على هذا الجهاز لأسباب أمنية",
            .orPayByCard: "أو ادفع بالبطاقة",
        ],
    ]
}
