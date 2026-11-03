import Foundation

/// Your own texts for the SDK's screens (CONTRACT §18.6), for example from your app's
/// localization, or for a language the SDK does not have.
///
/// Every field is optional and replaces one built-in text in every language. Together the fields
/// cover every text of the card form, the payment view and the 3-D Secure sheet. Set them on
/// ``PayriffConfig/strings`` for every screen, including the 3-D Secure sheet that
/// ``Payriff/confirmCardPayment(_:orderId:clientSecret:from:)`` opens, or on
/// ``PayriffPaymentView/strings`` for one view and the sheets it opens:
///
/// ```swift
/// var strings = PayriffStrings()
/// strings.pay = "Öde"                                    // "Öde 1.02 AZN"
/// strings.numberInvalid = "Kart numarası geçersiz"
/// strings.errorMessages[.networkError] = "İnternet bağlantısı yok"
/// Payriff.configure(PayriffConfig(publishableKey: key, strings: strings))
/// ```
///
/// For each text the view's value wins, then the configuration's, then the built-in text in the
/// effective language. Values are used exactly as you give them; only a value that is blank after
/// trimming counts as not set. The style's texts still win: ``PayriffPaymentViewStyle/payButtonTitle``
/// and ``PayriffPaymentViewStyle/payButtonLabel`` over ``pay``,
/// ``PayriffPaymentViewStyle/secureNoteText`` over ``secureNote``,
/// ``PayriffPaymentViewStyle/walletDividerText`` over ``orPayByCard``, and
/// ``PayriffCardFormStyle/holderLabel`` and ``PayriffCardFormStyle/cardLabel`` over ``holderLabel``
/// and ``cardInformationLabel``.
public struct PayriffStrings: Sendable, Hashable {
    // MARK: Card form

    /// The title above the cardholder name: "Card holder".
    public var holderLabel: String?
    /// The title above the card box: "Card information".
    public var cardInformationLabel: String?
    /// The VoiceOver label of the card number, and its title in the stacked layout: "Card number".
    public var numberAccessibilityLabel: String?
    /// The VoiceOver label of the expiry date, and its title in the stacked layout: "Expiry date".
    public var expiryAccessibilityLabel: String?
    /// The VoiceOver label of the CVC, and its title in the stacked layout: "Security code".
    public var cvcAccessibilityLabel: String?
    /// The placeholder of the cardholder name: "Card holder".
    public var holderPlaceholder: String?
    /// The placeholder of the card number: "1234 1234 1234 1234". It is always shown left to right.
    public var numberPlaceholder: String?
    /// The placeholder of the expiry date: "MM / YY". It is always shown left to right.
    public var expiryPlaceholder: String?
    /// The placeholder of the CVC: "CVC". It is always shown left to right.
    public var cvcPlaceholder: String?
    /// "Enter your card number".
    public var numberRequired: String?
    /// "Card number is incomplete".
    public var numberIncomplete: String?
    /// "Card number is invalid"; also the text of a number error without its own text.
    public var numberInvalid: String?
    /// "This card type is not supported".
    public var numberUnsupported: String?
    /// "Enter the expiry date".
    public var expiryRequired: String?
    /// "Expiry date is incomplete".
    public var expiryIncomplete: String?
    /// "Expiry date is invalid"; also the text of an expiry error without its own text.
    public var expiryInvalid: String?
    /// "This card has expired".
    public var expiryExpired: String?
    /// "Enter the CVV".
    public var cvcRequired: String?
    /// "CVV is incomplete".
    public var cvcIncomplete: String?
    /// "CVV is invalid"; also the text of a CVC error without its own text.
    public var cvcInvalid: String?
    /// "Enter the cardholder name".
    public var holderRequired: String?
    /// "Cardholder name is invalid"; also the text of a holder error without its own text.
    public var holderInvalid: String?

    // MARK: Payment view

    /// The word of the Pay button, "Pay"; the amount and the currency follow it ("Pay 1.02 AZN").
    public var pay: String?
    /// The line next to the lock: "Proceed securely by PCI DSS".
    public var secureNote: String?
    /// The footer: "Powered by Payriff". The Payriff logo replaces the first "Payriff" in it; a
    /// text without "Payriff" is followed by a space and the logo.
    public var poweredBy: String?
    /// The divider between the Apple Pay button and the card form: "Or pay by card".
    public var orPayByCard: String?
    /// The line under Pay for an order that cannot be paid by card: "This order cannot be paid by
    /// card".
    public var notPayable: String?
    /// The line under Pay on a compromised device: "Card payments aren't available on this device
    /// for security reasons".
    public var deviceNotSupported: String?

    // MARK: 3-D Secure sheet

    /// The sheet's title: "Payment".
    public var sheetTitle: String?
    /// The overlay while the status is checked: "Checking payment…".
    public var verifying: String?
    /// The close button's VoiceOver label and the error screen's second button: "Close".
    public var close: String?
    /// The error screen's first button: "Try again".
    public var retry: String?
    /// The title of the close confirmation: "Close this window?".
    public var closeConfirmTitle: String?
    /// The message of the close confirmation: "The payment isn't finished yet. If you close this
    /// window, we'll check its status."
    public var closeConfirmMessage: String?
    /// The close confirmation's button that closes: "Close".
    public var closeConfirmClose: String?
    /// The close confirmation's button that stays: "Continue payment".
    public var closeConfirmContinue: String?
    /// The error screen of a page that did not load: "The page couldn't be loaded. Check your
    /// internet connection."
    public var pageLoadError: String?
    /// The OK button of a JavaScript dialog where the SDK draws one itself. The iOS SDK never
    /// does; the field is shared with the Flutter SDK.
    public var dialogOk: String?
    /// The Cancel button of a JavaScript dialog where the SDK draws one itself. The iOS SDK never
    /// does; the field is shared with the Flutter SDK.
    public var dialogCancel: String?

    // MARK: Errors

    /// Your texts for the error lines the SDK shows, by error code: the payment view's line under
    /// the Pay button and the error screen of the 3-D Secure sheet (CONTRACT §18.6). A line with a
    /// text of its own takes that text first, then the entry of its code, then the built-in text:
    /// ``deviceNotSupported`` and `DEVICE_COMPROMISED`, ``notPayable`` and `ORDER_NOT_PAYABLE`,
    /// ``pageLoadError`` and `NETWORK_ERROR` (the page that did not load). Any other error's line
    /// takes the entry of its code, else the error's message. ``PayriffError/message`` in results
    /// never changes: it stays English text for developers.
    public var errorMessages: [PayriffError.Code: String]

    /// Creates a set of texts; every text you leave out keeps the built-in one.
    public init(
        holderLabel: String? = nil,
        cardInformationLabel: String? = nil,
        numberAccessibilityLabel: String? = nil,
        expiryAccessibilityLabel: String? = nil,
        cvcAccessibilityLabel: String? = nil,
        holderPlaceholder: String? = nil,
        numberPlaceholder: String? = nil,
        expiryPlaceholder: String? = nil,
        cvcPlaceholder: String? = nil,
        numberRequired: String? = nil,
        numberIncomplete: String? = nil,
        numberInvalid: String? = nil,
        numberUnsupported: String? = nil,
        expiryRequired: String? = nil,
        expiryIncomplete: String? = nil,
        expiryInvalid: String? = nil,
        expiryExpired: String? = nil,
        cvcRequired: String? = nil,
        cvcIncomplete: String? = nil,
        cvcInvalid: String? = nil,
        holderRequired: String? = nil,
        holderInvalid: String? = nil,
        pay: String? = nil,
        secureNote: String? = nil,
        poweredBy: String? = nil,
        orPayByCard: String? = nil,
        notPayable: String? = nil,
        deviceNotSupported: String? = nil,
        sheetTitle: String? = nil,
        verifying: String? = nil,
        close: String? = nil,
        retry: String? = nil,
        closeConfirmTitle: String? = nil,
        closeConfirmMessage: String? = nil,
        closeConfirmClose: String? = nil,
        closeConfirmContinue: String? = nil,
        pageLoadError: String? = nil,
        dialogOk: String? = nil,
        dialogCancel: String? = nil,
        errorMessages: [PayriffError.Code: String] = [:]
    ) {
        self.holderLabel = holderLabel
        self.cardInformationLabel = cardInformationLabel
        self.numberAccessibilityLabel = numberAccessibilityLabel
        self.expiryAccessibilityLabel = expiryAccessibilityLabel
        self.cvcAccessibilityLabel = cvcAccessibilityLabel
        self.holderPlaceholder = holderPlaceholder
        self.numberPlaceholder = numberPlaceholder
        self.expiryPlaceholder = expiryPlaceholder
        self.cvcPlaceholder = cvcPlaceholder
        self.numberRequired = numberRequired
        self.numberIncomplete = numberIncomplete
        self.numberInvalid = numberInvalid
        self.numberUnsupported = numberUnsupported
        self.expiryRequired = expiryRequired
        self.expiryIncomplete = expiryIncomplete
        self.expiryInvalid = expiryInvalid
        self.expiryExpired = expiryExpired
        self.cvcRequired = cvcRequired
        self.cvcIncomplete = cvcIncomplete
        self.cvcInvalid = cvcInvalid
        self.holderRequired = holderRequired
        self.holderInvalid = holderInvalid
        self.pay = pay
        self.secureNote = secureNote
        self.poweredBy = poweredBy
        self.orPayByCard = orPayByCard
        self.notPayable = notPayable
        self.deviceNotSupported = deviceNotSupported
        self.sheetTitle = sheetTitle
        self.verifying = verifying
        self.close = close
        self.retry = retry
        self.closeConfirmTitle = closeConfirmTitle
        self.closeConfirmMessage = closeConfirmMessage
        self.closeConfirmClose = closeConfirmClose
        self.closeConfirmContinue = closeConfirmContinue
        self.pageLoadError = pageLoadError
        self.dialogOk = dialogOk
        self.dialogCancel = dialogCancel
        self.errorMessages = errorMessages
    }
}

// MARK: - Fields and resolution (CONTRACT §18.6, `strings_override.json`)

extension PayriffStrings {
    /// A text of ``PayriffStrings`` and the built-in key it replaces (`strings_override.json` →
    /// `fields`).
    enum Field: String, CaseIterable, Sendable {
        case holderLabel, cardInformationLabel, numberAccessibilityLabel, expiryAccessibilityLabel, cvcAccessibilityLabel
        case holderPlaceholder, numberPlaceholder, expiryPlaceholder, cvcPlaceholder
        case numberRequired, numberIncomplete, numberInvalid, numberUnsupported
        case expiryRequired, expiryIncomplete, expiryInvalid, expiryExpired
        case cvcRequired, cvcIncomplete, cvcInvalid
        case holderRequired, holderInvalid
        case pay, secureNote, poweredBy, orPayByCard, notPayable, deviceNotSupported
        case sheetTitle, verifying, close, retry
        case closeConfirmTitle, closeConfirmMessage, closeConfirmClose, closeConfirmContinue
        case pageLoadError, dialogOk, dialogCancel

        /// The vector file of the built-in text.
        enum Source: String, Sendable {
            case cardStrings = "card_strings"
            case strings
        }

        var source: Source {
            switch self {
            case .sheetTitle, .verifying, .close, .retry, .closeConfirmTitle, .closeConfirmMessage, .closeConfirmClose,
                 .closeConfirmContinue, .pageLoadError, .dialogOk, .dialogCancel:
                return .strings
            default:
                return .cardStrings
            }
        }

        /// The key of the built-in text in its vector file.
        var key: String {
            switch self {
            case .holderLabel: return "label.holder"
            case .cardInformationLabel: return "group.cardInformation"
            case .numberAccessibilityLabel: return "label.number"
            case .expiryAccessibilityLabel: return "label.expiry"
            case .cvcAccessibilityLabel: return "label.cvv"
            case .holderPlaceholder: return "placeholder.holder"
            case .numberPlaceholder: return "placeholder.number"
            case .expiryPlaceholder: return "placeholder.expiry"
            case .cvcPlaceholder: return "placeholder.cvv"
            case .numberRequired: return "number.required"
            case .numberIncomplete: return "number.incomplete"
            case .numberInvalid: return "number.invalid"
            case .numberUnsupported: return "number.unsupported"
            case .expiryRequired: return "expiry.required"
            case .expiryIncomplete: return "expiry.incomplete"
            case .expiryInvalid: return "expiry.invalid"
            case .expiryExpired: return "expiry.expired"
            case .cvcRequired: return "cvv.required"
            case .cvcIncomplete: return "cvv.incomplete"
            case .cvcInvalid: return "cvv.invalid"
            case .holderRequired: return "holder.required"
            case .holderInvalid: return "holder.invalid"
            case .pay: return "view.pay"
            case .secureNote: return "view.secure"
            case .poweredBy: return "view.poweredBy"
            case .orPayByCard: return "view.orPayByCard"
            case .notPayable: return "view.notPayable"
            case .deviceNotSupported: return "view.deviceNotSupported"
            case .sheetTitle: return Key.title.rawValue
            case .verifying: return Key.verifying.rawValue
            case .close: return Key.close.rawValue
            case .retry: return Key.retry.rawValue
            case .closeConfirmTitle: return Key.cancelConfirmTitle.rawValue
            case .closeConfirmMessage: return Key.cancelConfirmMessage.rawValue
            case .closeConfirmClose: return Key.cancelConfirmYes.rawValue
            case .closeConfirmContinue: return Key.cancelConfirmNo.rawValue
            case .pageLoadError: return Key.pageLoadError.rawValue
            case .dialogOk: return "dialog_ok"
            case .dialogCancel: return "dialog_cancel"
            }
        }

        var keyPath: WritableKeyPath<PayriffStrings, String?> {
            switch self {
            case .holderLabel: return \.holderLabel
            case .cardInformationLabel: return \.cardInformationLabel
            case .numberAccessibilityLabel: return \.numberAccessibilityLabel
            case .expiryAccessibilityLabel: return \.expiryAccessibilityLabel
            case .cvcAccessibilityLabel: return \.cvcAccessibilityLabel
            case .holderPlaceholder: return \.holderPlaceholder
            case .numberPlaceholder: return \.numberPlaceholder
            case .expiryPlaceholder: return \.expiryPlaceholder
            case .cvcPlaceholder: return \.cvcPlaceholder
            case .numberRequired: return \.numberRequired
            case .numberIncomplete: return \.numberIncomplete
            case .numberInvalid: return \.numberInvalid
            case .numberUnsupported: return \.numberUnsupported
            case .expiryRequired: return \.expiryRequired
            case .expiryIncomplete: return \.expiryIncomplete
            case .expiryInvalid: return \.expiryInvalid
            case .expiryExpired: return \.expiryExpired
            case .cvcRequired: return \.cvcRequired
            case .cvcIncomplete: return \.cvcIncomplete
            case .cvcInvalid: return \.cvcInvalid
            case .holderRequired: return \.holderRequired
            case .holderInvalid: return \.holderInvalid
            case .pay: return \.pay
            case .secureNote: return \.secureNote
            case .poweredBy: return \.poweredBy
            case .orPayByCard: return \.orPayByCard
            case .notPayable: return \.notPayable
            case .deviceNotSupported: return \.deviceNotSupported
            case .sheetTitle: return \.sheetTitle
            case .verifying: return \.verifying
            case .close: return \.close
            case .retry: return \.retry
            case .closeConfirmTitle: return \.closeConfirmTitle
            case .closeConfirmMessage: return \.closeConfirmMessage
            case .closeConfirmClose: return \.closeConfirmClose
            case .closeConfirmContinue: return \.closeConfirmContinue
            case .pageLoadError: return \.pageLoadError
            case .dialogOk: return \.dialogOk
            case .dialogCancel: return \.dialogCancel
            }
        }

        /// The field of a field's label (`label.<field>`).
        static func label(_ field: PayriffCardField) -> Field {
            switch field {
            case .number: return .numberAccessibilityLabel
            case .expiry: return .expiryAccessibilityLabel
            case .cvv: return .cvcAccessibilityLabel
            case .holder: return .holderLabel
            }
        }

        /// The field of a field's placeholder (`placeholder.<field>`).
        static func placeholder(_ field: PayriffCardField) -> Field {
            switch field {
            case .number: return .numberPlaceholder
            case .expiry: return .expiryPlaceholder
            case .cvv: return .cvcPlaceholder
            case .holder: return .holderPlaceholder
            }
        }

        /// The field of an error text (`<field>.<error>`), or `nil` when the error has no text of
        /// its own for that field.
        static func message(_ field: PayriffCardField, _ error: PayriffCardFieldError) -> Field? {
            switch (field, error) {
            case (.number, .required): return .numberRequired
            case (.number, .incomplete): return .numberIncomplete
            case (.number, .invalid): return .numberInvalid
            case (.number, .unsupported): return .numberUnsupported
            case (.expiry, .required): return .expiryRequired
            case (.expiry, .incomplete): return .expiryIncomplete
            case (.expiry, .invalid): return .expiryInvalid
            case (.expiry, .expired): return .expiryExpired
            case (.cvv, .required): return .cvcRequired
            case (.cvv, .incomplete): return .cvcIncomplete
            case (.cvv, .invalid): return .cvcInvalid
            case (.holder, .required): return .holderRequired
            case (.holder, .invalid): return .holderInvalid
            default: return nil
            }
        }

        /// The field of a payment view text (`view.*`).
        static func view(_ text: CardStrings.ViewText) -> Field {
            switch text {
            case .pay: return .pay
            case .secure: return .secureNote
            case .poweredBy: return .poweredBy
            case .notPayable: return .notPayable
            case .deviceNotSupported: return .deviceNotSupported
            case .orPayByCard: return .orPayByCard
            }
        }

        /// The field of a 3-D Secure sheet text.
        static func sheet(_ key: Key) -> Field {
            switch key {
            case .title: return .sheetTitle
            case .verifying: return .verifying
            case .close: return .close
            case .retry: return .retry
            case .cancelConfirmTitle: return .closeConfirmTitle
            case .cancelConfirmMessage: return .closeConfirmMessage
            case .cancelConfirmYes: return .closeConfirmClose
            case .cancelConfirmNo: return .closeConfirmContinue
            case .pageLoadError: return .pageLoadError
            }
        }
    }

    /// `text` exactly as given, or `nil` when it is `nil` or blank after trimming (CONTRACT §18.6).
    static func nonBlank(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    /// These texts over `base`'s (CONTRACT §18.6): each text and each error message is this set's
    /// when it is not blank, else `base`'s when that is not blank. Blank texts are dropped; the
    /// others are kept exactly as given.
    func merged(over base: PayriffStrings) -> PayriffStrings {
        var merged = PayriffStrings()
        for field in Field.allCases {
            merged[keyPath: field.keyPath] = Self.nonBlank(self[keyPath: field.keyPath]) ?? Self.nonBlank(base[keyPath: field.keyPath])
        }
        merged.errorMessages = base.errorMessages.filter { Self.nonBlank($0.value) != nil }
            .merging(errorMessages.filter { Self.nonBlank($0.value) != nil }) { _, own in own }
        return merged
    }

    /// The text of the error line for `code` (``errorMessages``), or `nil` when there is none.
    func errorMessage(for code: PayriffError.Code) -> String? {
        Self.nonBlank(errorMessages[code])
    }

    /// The built-in text of `field` in `language`, or `nil` when this SDK has none: ``dialogOk``
    /// and ``dialogCancel``, because the iOS SDK never draws JavaScript dialogs.
    static func builtIn(_ field: Field, _ language: PayriffLanguage) -> String? {
        let card = CardStrings(language: language)
        switch field {
        case .holderLabel: return card.label(.holder)
        case .numberAccessibilityLabel: return card.label(.number)
        case .expiryAccessibilityLabel: return card.label(.expiry)
        case .cvcAccessibilityLabel: return card.label(.cvv)
        case .cardInformationLabel: return card.cardInformation
        case .holderPlaceholder: return card.placeholder(.holder)
        case .numberPlaceholder: return card.placeholder(.number)
        case .expiryPlaceholder: return card.placeholder(.expiry)
        case .cvcPlaceholder: return card.placeholder(.cvv)
        case .pay: return card.view(.pay)
        case .secureNote: return card.view(.secure)
        case .poweredBy: return card.view(.poweredBy)
        case .orPayByCard: return card.view(.orPayByCard)
        case .notPayable: return card.view(.notPayable)
        case .deviceNotSupported: return card.view(.deviceNotSupported)
        case .dialogOk, .dialogCancel: return nil
        default:
            if let key = Key.allCases.first(where: { Field.sheet($0) == field }) {
                return table[key]?[language] ?? table[key]?[.en]
            }
            for cardField in PayriffCardField.allCases {
                for error in PayriffCardFieldError.allCases where Field.message(cardField, error) == field {
                    return card.message(cardField, error)
                }
            }
            return nil
        }
    }
}

// MARK: - The 3-D Secure sheet's texts (CONTRACT §10)

extension PayriffStrings {
    /// The keys of `vectors/strings.json` that the 3-D Secure sheet uses.
    enum Key: String, CaseIterable, Sendable {
        case title
        case verifying
        case close
        case retry
        case cancelConfirmTitle = "cancel_confirm_title"
        case cancelConfirmMessage = "cancel_confirm_message"
        case cancelConfirmYes = "cancel_confirm_yes"
        case cancelConfirmNo = "cancel_confirm_no"
        case pageLoadError = "page_load_error"
    }

    /// The SDK's own texts in `language`: every text this SDK has, from `card_strings.json` and
    /// `strings.json`, and no error messages. ``merged(over:)`` puts your texts over them.
    init(language: PayriffLanguage) {
        self.init()
        for field in Field.allCases {
            self[keyPath: field.keyPath] = Self.builtIn(field, language)
        }
    }

    /// The sheet's text for `key`: this set's, else the English built-in text.
    subscript(_ key: Key) -> String {
        self[keyPath: Field.sheet(key).keyPath] ?? Self.table[key]?[.en] ?? key.rawValue
    }

    /// The 3-D Secure sheet's UI copy (CONTRACT §10): exactly the `vectors/strings.json` texts of
    /// the keys the sheet uses; a unit test enforces this. Texts are kept in code, not in a
    /// resource bundle, so SPM and CocoaPods builds behave the same.
    static let table: [Key: [PayriffLanguage: String]] = [
        .title: [
            .az: "Ödəniş",
            .en: "Payment",
            .ru: "Оплата",
            .ar: "الدفع",
        ],
        .verifying: [
            .az: "Ödəniş yoxlanılır…",
            .en: "Checking payment…",
            .ru: "Проверяем платёж…",
            .ar: "جارٍ التحقق من الدفع…",
        ],
        .close: [
            .az: "Bağla",
            .en: "Close",
            .ru: "Закрыть",
            .ar: "إغلاق",
        ],
        .retry: [
            .az: "Yenidən cəhd et",
            .en: "Try again",
            .ru: "Повторить",
            .ar: "إعادة المحاولة",
        ],
        .cancelConfirmTitle: [
            .az: "Pəncərəni bağlayaq?",
            .en: "Close this window?",
            .ru: "Закрыть окно?",
            .ar: "إغلاق هذه النافذة؟",
        ],
        .cancelConfirmMessage: [
            .az: "Ödəniş hələ tamamlanmayıb. Pəncərəni bağlasanız, ödənişin statusunu yoxlayacağıq.",
            .en: "The payment isn't finished yet. If you close this window, we'll check its status.",
            .ru: "Оплата ещё не завершена. Если закрыть окно, мы проверим её статус.",
            .ar: "لم يكتمل الدفع بعد. إذا أغلقت هذه النافذة، فسنتحقق من حالته.",
        ],
        .cancelConfirmYes: [
            .az: "Bağla",
            .en: "Close",
            .ru: "Закрыть",
            .ar: "إغلاق",
        ],
        .cancelConfirmNo: [
            .az: "Ödənişə davam et",
            .en: "Continue payment",
            .ru: "Продолжить оплату",
            .ar: "متابعة الدفع",
        ],
        .pageLoadError: [
            .az: "Səhifə yüklənmədi. İnternet bağlantınızı yoxlayın.",
            .en: "The page couldn't be loaded. Check your internet connection.",
            .ru: "Не удалось загрузить страницу. Проверьте подключение к интернету.",
            .ar: "تعذّر تحميل الصفحة. تحقّق من اتصالك بالإنترنت.",
        ],
    ]
}
