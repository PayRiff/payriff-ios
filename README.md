# Payriff iOS SDK

Accept card payments with [Payriff](https://payriff.com) in your iOS app. Your server creates the order; the app shows `PayriffPaymentView` (UIKit) or `PayriffPaymentScreen` (SwiftUI), a ready-made payment screen that pays the order with your **publishable key** and the order's **`clientSecret`**. The SDK encrypts the card on the device, runs 3-D Secure in a native sheet, checks the order status and gives you a typed `PayriffResult`. For a screen of your own, use the card form (`PayriffCardForm`, `PayriffCardFormView`) and `Payriff.confirmCardPayment` that the payment view is built on.

- A ready-made payment screen that looks like the card part of Payriff's hosted payment page (pay.payriff.com) by default and can be restyled: the card form with Visa, Mastercard and mada marks, a Pay button with the amount, labels and errors in Azerbaijani, English, Russian and Arabic (right to left), or your own texts.
- Apple Pay with your own merchant ID: Apple's button above the card form, or on its own ([Apple Pay](#apple-pay)).
- The card never reaches your code or logs; it leaves the device only encrypted (AES-256-GCM, the key wrapped with Payriff's pinned RSA key).
- Pinned connections to Payriff's API, card payments refused on jailbroken or hooked devices ([Security](#security)), and Apple's App Attest when Payriff asks for it ([Device attestation](#device-attestation)).
- 3-D Secure in a sheet that reads as part of your app; web views appear only for 3-D Secure.
- The merchant secret key never ships in the app: it stays on your server.
- iOS 16+, Swift 6, no third-party dependencies, Swift Package Manager or CocoaPods.

## Contents

- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Installation](#installation)
- [Quick start](#quick-start)
- [The payment view](#the-payment-view)
  - [Page, bottom sheet or popup](#page-bottom-sheet-or-popup)
  - [Customise the payment view](#customise-the-payment-view)
  - [Match your design system](#match-your-design-system)
- [Build your own screen](#build-your-own-screen)
  - [Card form](#card-form)
  - [Customise the card form](#customise-the-card-form)
- [Apple Pay](#apple-pay)
- [Configuration](#configuration)
  - [Regions](#regions)
- [Handling `PayriffResult`](#handling-payriffresult)
- [Fulfil on your server](#fulfil-on-your-server)
- [Errors](#errors)
- [Logging](#logging)
- [Security](#security)
- [Device attestation](#device-attestation)
- [Privacy and screen protection](#privacy-and-screen-protection)
- [Platform notes](#platform-notes)
- [Known limitations](#known-limitations)
- [Example app](#example-app)
- [Troubleshooting](#troubleshooting)
- [Support](#support)
- [License](#license)

## How it works

1. **Your server creates the order** with its secret key (`POST /api/v3/orders` on Payriff's API) and returns the order's `orderId` and `clientSecret` (`pr_cs_…`) to the app. Payriff returns the client secret when your application has an active publishable key.
2. **The app shows `PayriffPaymentView`** (`PayriffPaymentScreen` in SwiftUI) for the order. The view reads the order and shows the amount on its Pay button. When the customer taps Pay, it calls `Payriff.confirmCardPayment`.
3. The SDK checks the device, loads the order, encrypts the card, sends it to Payriff's Client API over a pinned connection and runs 3-D Secure in a sheet when the bank asks for it.
4. The SDK polls the order status and returns a `PayriffResult`. The result drives your UI; your server confirms the order with Payriff before it fulfils ([Fulfil on your server](#fulfil-on-your-server)).

The SDK never creates orders and never uses the secret key. It is the same split as on the web with Payriff.js.

## Requirements

- iOS 16 or later.
- Xcode 16 or later, Swift 6 toolchain.
- A Payriff merchant account with an application that has an active **publishable key** (`pr_pk_live_…`).
- **macOS: core only, no payment UI.** `Package.swift` also declares macOS 13, only so that the UI-free core (validation, encryption, the Client API and the card payment flow) builds and runs under `swift test`. The payment view, the card form and `confirmCardPayment` exist on iOS only. The CocoaPods pod is iOS-only.

## Installation

### Swift Package Manager

In Xcode choose **File ▸ Add Package Dependencies…** and enter the repository URL:

```
https://github.com/PayRiff/payriff-ios
```

Or add it to `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/PayRiff/payriff-ios", from: "1.0.0"),
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "Payriff", package: "payriff-ios"),
    ]),
]
```

Xcode's default rule, **Up to Next Major Version** from `1.0.0`, takes every 1.x release: features and fixes, never a breaking change.

### CocoaPods

Swift Package Manager is the recommended way. An app that uses CocoaPods installs the `Payriff` pod straight from this repository; the pod is not on CocoaPods trunk, which becomes read-only on 2 December 2026.

```ruby
platform :ios, '16.0'

target 'MyApp' do
  use_frameworks!
  pod 'Payriff', :git => 'https://github.com/PayRiff/payriff-ios.git', :tag => '1.2.0'
end
```

To update, change the tag to the new version.

Then `import Payriff` wherever you use the SDK.

## Quick start

**On your server**, create the order with your secret key and return `orderId` and `clientSecret` to the app (never the secret key). In region `ksa` the host is `api.gccpay.sa` ([Regions](#regions)):

```http
POST https://api.payriff.com/api/v3/orders
Authorization: <your secret key>
Content-Type: application/json

{"amount": 10.5, "currency": "AZN", "language": "AZ", "description": "Order #42", "operation": "PURCHASE", "cardSave": false}
```

The response's `payload` carries `orderId` and `clientSecret`.

**In the app**, configure the SDK once at launch:

```swift
import Payriff

Payriff.configure(PayriffConfig(publishableKey: "pr_pk_live_…", environment: .production))
```

Then show the payment view for the order. **SwiftUI:**

```swift
struct CheckoutView: View {
    let order: Order    // orderId and clientSecret from your server
    @State private var showsPayment = false

    var body: some View {
        NavigationStack {
            Button("Checkout") { showsPayment = true }
                .navigationDestination(isPresented: $showsPayment) {
                    PayriffPaymentScreen(orderId: order.orderId, clientSecret: order.clientSecret) { result in
                        showsPayment = false
                        handle(result)
                    }
                    .navigationBarTitleDisplayMode(.inline)
                }
        }
    }
}
```

**UIKit:**

```swift
func pay(_ order: Order) {
    let payment = UIViewController()
    payment.view = PayriffPaymentView(orderId: order.orderId, clientSecret: order.clientSecret) { [weak self] result in
        guard let self else { return }
        navigationController?.popToViewController(self, animated: true)
        handle(result)
    }
    navigationController?.pushViewController(payment, animated: true)
}
```

Then handle the result ([Handling `PayriffResult`](#handling-payriffresult)):

```swift
func handle(_ result: PayriffResult) {
    switch result {
    case .success(let payment): showReceipt(payment)                // still confirm on your server
    case .failed(let error) where error.isFatal: startNewOrder()    // 401, 404 (expired secret), 429
    case .failed(let error): showError(error.message)               // isRetryable: pay again; see Errors
    case .declined, .cancelled, .pending: reconcileOnServer()
    }
}
```

## The payment view

`PayriffPaymentView` (UIKit) and `PayriffPaymentScreen` (SwiftUI) are Payriff's ready-made card payment screen, like the card part of Payriff's hosted payment page (pay.payriff.com).

```swift
PayriffPaymentView(
    orderId: order.orderId,             // from your server
    clientSecret: order.clientSecret,   // from your server (pr_cs_…)
    language: nil,                      // nil: PayriffConfig.language, then the device language
    style: PayriffPaymentViewStyle(),   // see Customise the payment view
    onResult: { result in }             // every payment's result, and a fatal error once
)
// SwiftUI: PayriffPaymentScreen(orderId:clientSecret:language:style:onResult:) takes the same values.
```

- It shows the card form, a Pay button with the order's amount ("Pay 1.02 AZN"), the Mastercard and Visa badges, a "Proceed securely by PCI DSS" line and a "Powered by Payriff" footer. In dark mode the footer's logo has a light wordmark.
- It reads the order with `Payriff.retrieveOrder` when it appears. The Pay button stays disabled while the order loads, while the form is incomplete and while a payment runs. It also stays disabled when the order cannot be paid by card or did not load: a line under the button then says why ("This order cannot be paid by card" in the view's language, or the error's message), and VoiceOver reads it out. If the order did not load for a reason that is not fatal, such as no network, the view reads it again the next time it appears.
- On a jailbroken or hooked device ([Security](#security)) the view does not read the order. It says "Card payments aren't available on this device for security reasons" under the button (in the view's language), keeps Pay disabled and passes `DEVICE_COMPROMISED` to `onResult` once.
- Pay runs `Payriff.confirmCardPayment` with the view's card form. While it runs, a spinner replaces the button's title and the form is locked. 3-D Secure opens in Payriff's sheet.
- `onResult` is called on the main actor with the result of each payment attempt. It is also called once with a fatal error that ends the order (`error.isFatal`, for example `SESSION_EXPIRED` for an expired client secret), even when the error comes from reading the order. After a result with a status (success, declined, cancelled or pending), the view does not pay the order again.
- A failure that is not fatal keeps the order payable, for example `NETWORK_ERROR` (`error.isRetryable`) or `PAYMENT_FAILED`. Pay stays enabled, so the customer can try again in the same view, and you can also show the view again with the same `orderId` and `clientSecret`. The view does not show the message of such a failure: show `error.message` yourself. `ORDER_NOT_PAYABLE` and fatal errors disable Pay and show their message under the button.
- The result drives your UI only: fulfil the order after your server confirms it ([Fulfil on your server](#fulfil-on-your-server)).
- Call `Payriff.configure` before you show the view. A new `style` or `language` applies at once and keeps what the customer typed. In SwiftUI, a new `orderId` or `clientSecret` makes the screen read the new order.
- The 3-D Secure sheet is presented from `presenter` (UIKit only) or, by default, from the top-most view controller of the view's window.
- With `PayriffConfig.applePay` set, the view also shows Apple's Apple Pay button above the card form for any order that can still be paid: your configuration alone decides ([Apple Pay](#apple-pay)).

### Page, bottom sheet or popup

The view fills the space you give it. It adds the safe area to its padding, scrolls when the keyboard is up, keeps the field being edited above the keyboard, and keeps the footer at the bottom when there is room. The [quick start](#quick-start) shows it as a page.

A bottom sheet can be as tall as the view. The view's fitting height is the height it needs at its width to show everything without scrolling, without the safe area. A sheet's detent is a height within the sheet's safe area, so it takes the fitting height as it is. The height changes with the content, for example when an error line appears under a field or the text size changes, and the view reports each change so that the sheet follows. With the keyboard up, the view still scrolls.

**SwiftUI:** `onFittingHeightChange` reports the fitting height; `.presentationDetents([.height(h)])` sizes the sheet.

```swift
@State private var sheetHeight: CGFloat?

// A bottom sheet as tall as the view.
.sheet(isPresented: $showsSheet) {
    PayriffPaymentScreen(orderId: order.orderId, clientSecret: order.clientSecret) { result in
        showsSheet = false
        handle(result)
    }
    .onFittingHeightChange { sheetHeight = $0 }
    // Full height until the view reports its height.
    .presentationDetents([sheetHeight.map { .height($0) } ?? .large])
    .presentationDragIndicator(.visible)
}

// A popup: a card in the middle of the dimmed screen.
.overlay {
    if showsPopup {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture { showsPopup = false }
            PayriffPaymentScreen(orderId: order.orderId, clientSecret: order.clientSecret) { result in
                showsPopup = false
                handle(result)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .frame(maxWidth: 440, maxHeight: 640)
            .padding(16)
        }
    }
}
```

**UIKit:** `fittingHeight(forWidth:)` gives a custom detent its height, and `onFittingHeightChange` says when to resolve the detents again.

```swift
// A bottom sheet as tall as the view.
func payInSheet(_ order: Order) {
    let paymentView = PayriffPaymentView(orderId: order.orderId, clientSecret: order.clientSecret) { [weak self] result in
        self?.dismiss(animated: true)
        self?.handle(result)
    }
    let payment = UIViewController()
    payment.view = paymentView
    if let sheet = payment.sheetPresentationController {
        sheet.detents = [.custom { [weak self, weak paymentView] context in
            // On iPhone the sheet is as wide as the screen.
            guard let width = self?.view.bounds.width, let paymentView else { return nil }
            return min(paymentView.fittingHeight(forWidth: width), context.maximumDetentValue)
        }]
        sheet.prefersGrabberVisible = true
        paymentView.onFittingHeightChange = { [weak sheet] _ in
            sheet?.animateChanges { sheet?.invalidateDetents() }
        }
    }
    present(payment, animated: true)
}

// A popup: the view as a card in the middle of the dimmed screen.
func payInPopup(_ order: Order) {
    let popup = UIViewController()
    popup.modalPresentationStyle = .overFullScreen
    popup.modalTransitionStyle = .crossDissolve
    popup.view.backgroundColor = UIColor.black.withAlphaComponent(0.4)
    let paymentView = PayriffPaymentView(orderId: order.orderId, clientSecret: order.clientSecret) { [weak self] result in
        self?.dismiss(animated: true)
        self?.handle(result)
    }
    paymentView.layer.cornerRadius = 16
    paymentView.clipsToBounds = true
    paymentView.translatesAutoresizingMaskIntoConstraints = false
    popup.view.addSubview(paymentView)
    let safeArea = popup.view.safeAreaLayoutGuide
    let width = paymentView.widthAnchor.constraint(equalToConstant: 440)
    let height = paymentView.heightAnchor.constraint(equalToConstant: 640)
    width.priority = .defaultHigh
    height.priority = .defaultHigh
    NSLayoutConstraint.activate([
        paymentView.centerXAnchor.constraint(equalTo: safeArea.centerXAnchor),
        paymentView.centerYAnchor.constraint(equalTo: safeArea.centerYAnchor),
        paymentView.leadingAnchor.constraint(greaterThanOrEqualTo: safeArea.leadingAnchor, constant: 16),
        paymentView.topAnchor.constraint(greaterThanOrEqualTo: safeArea.topAnchor, constant: 16),
        width,
        height,
    ])
    present(popup, animated: true)
}
```

The view paints its own background (`#FCFCFD`, `#222224` in dark mode), so the sheet and the popup show its colour. If the customer closes the page, the sheet or the popup before tapping Pay, nothing is paid and `onResult` may not be called. A payment that has started still ends with one `onResult` call. The example app (`Example/PayriffExample/Sources/ContentView.swift`) shows all three.

### Customise the payment view

Pass a `PayriffPaymentViewStyle`. Every property has a default, and the defaults reproduce the card part of Payriff's hosted payment page, in light and dark mode. Change only what you need. The card form inside the view takes `formStyle`, a `PayriffCardFormStyle` ([Customise the card form](#customise-the-card-form)).

```swift
var style = PayriffPaymentViewStyle()
style.buttonColor = .systemIndigo
style.buttonCornerRadius = 12
style.buttonHeight = 52
style.payButtonLabel = "Pay now"                // "Pay now 1.02 AZN"
style.showPoweredBy = false
style.formStyle.layout = .stacked
style.formStyle.focusedBorderColor = .systemIndigo
style.formStyle.cornerRadius = 12

PayriffPaymentScreen(orderId: order.orderId, clientSecret: order.clientSecret, style: style) { handle($0) }   // SwiftUI
let paymentView = PayriffPaymentView(orderId: order.orderId, clientSecret: order.clientSecret, style: style)  // UIKit; paymentView.style = style also works
```

| Property | Default |
|---|---|
| `backgroundColor` | `#FCFCFD`; `#222224` in dark mode |
| `padding` | 20 pt on every side. The view adds the safe area to it, and the part of the keyboard that covers the view. |
| `buttonColor` | Payriff's brand colour `#4DBDC6` |
| `buttonTextStyle` | 16 pt semibold; a `nil` colour is white. The spinner shown while paying takes the same colour. |
| `buttonHeight`, `buttonCornerRadius` | 44, 16 pt. The button grows with large Dynamic Type sizes. |
| `payButtonLabel` | `nil`: "Pay" in the view's language. A text you set replaces that word in every language; the amount and the currency still follow it ("Pay now 1.02 AZN"), and it shows alone while the amount is unknown. |
| `payButtonTitle` | `nil`. The whole text of the Pay button in every state and language; no amount or currency is added ([Match your design system](#match-your-design-system)). |
| `buttonDisabledColor`, `buttonDisabledTextColor` | `nil`: a disabled Pay button is the enabled one at 50% opacity. With either set, it is drawn at full opacity in these colours. |
| `cornerSmoothing` | `0`: the default corners. 0…1, as Figma's corner smoothing, for every rounded rectangle of the view and its form. |
| `secondaryTextColor` | `#76787F`, in light and dark mode: the secure line and the footer |
| `showBadges` | `true`: the Mastercard and Visa badges under the button |
| `badgeBorderColor` | `nil`: `#ECEEF0`. The badges' frames, and the border of the brand mark in the number field unless `formStyle.brandMarkBorderColor` is set. |
| `showSecureNote` | `true`: the lock and "Proceed securely by PCI DSS" |
| `secureNoteText` | `nil`: "Proceed securely by PCI DSS" in the view's language. A text you set replaces it in every language. |
| `showPoweredBy` | `true`: "Powered by" and the Payriff logo at the bottom; in dark mode the logo's wordmark is light (`#E1E4E8`) |
| `formStyle` | `PayriffCardFormStyle()`. Its `errorColor` and `errorTextStyle` also style the line under the Pay button; `showLabels = false` hides "Card holder" and "Card information". |
| `applePayButton` | `PayriffApplePayButtonStyle()`: the Apple Pay button's type, theme, corner radius and height. A `nil` height makes it exactly as tall as the Pay button, also when Pay grows with Dynamic Type (at least 40); a `nil` corner radius takes `buttonCornerRadius` ([Apple Pay](#apple-pay)). |
| `walletPlacement` | `.top`: the Apple Pay button above the card form, with the divider under it. `.belowPayButton` puts it 12 pt under the Pay button, without the divider. |
| `walletDividerText` | `nil`: "Or pay by card" in the view's language, between the Apple Pay button and the card form. A text you set replaces it in every language. |
| `showWalletDivider` | `true`: the divider under the Apple Pay button. It shows only with the button, and never with `.belowPayButton`. |

The spacing is fixed: 24 pt between the parts, 8 pt above the error line, 20 pt between the badges and the secure line, and at least 24 pt above the footer; with Apple Pay above the form, 16 pt below its button and below the divider; with Apple Pay under Pay, 12 pt between them. The secure line and the footer are 12 pt. Every font of the view scales with Dynamic Type. Colours you set are used as they are, so pass dynamic colours (system colours or `UIColor(dynamicProvider:)`) to follow dark mode. For a layout the style cannot give, [build your own screen](#build-your-own-screen).

### Match your design system

These options are all optional; without them the view looks and behaves as above.

```swift
var style = PayriffPaymentViewStyle()
style.payButtonTitle = "Pay with card"          // the whole text, no amount added
style.cornerSmoothing = 0.6                     // iOS-like smoothed corners everywhere
style.buttonDisabledColor = .systemGray5        // a disabled Pay button at full opacity
style.buttonDisabledTextColor = .systemGray
style.badgeBorderColor = .separator             // the badge frames and the brand mark's border

let paymentView = PayriffPaymentView(orderId: order.orderId, clientSecret: order.clientSecret, style: style)
paymentView.strings.pay = "Öde"                 // your texts (see below)
paymentView.onPaymentStarted = { method in analytics.track("pay_tapped", method.rawValue) }
paymentView.onOrderLoaded = { order in showSummary(order) }
paymentView.onLoadFailed = { error in showRetry(error) }
```

- **`payButtonTitle`** replaces the button's whole text, also while the amount is unknown; the spinner still replaces it while paying. **The button then shows no amount, so show the customer the amount they will be charged yourself.** The Apple Pay sheet and the bank's 3-D Secure page still show the order's real amount and currency. It wins over `payButtonLabel` and `PayriffStrings.pay`.
- **`cornerSmoothing`** (0…1) smooths the corners of the fields, the card box, the brand mark, the Pay button and the badges, as Figma's corner smoothing; `formStyle.cornerSmoothing` sets the form's own. 0, the default, keeps the corners as they are. Above 0 the SDK draws the shape itself, so any value works with any radius; Apple's Apple Pay button and the 3-D Secure sheet keep their own corners.
- **Disabled colours:** with `buttonDisabledColor` or `buttonDisabledTextColor`, a disabled Pay button (order loading or not payable, form incomplete, paying) is drawn at full opacity in them; `buttonColor` and the title's colour stand in for the one you leave out.
- **Borders:** the badge row draws its frames in code, 1 pt with 4 pt corners, in `badgeBorderColor`. `formStyle.brandMarkBorderColor` sets the border of the brand mark in the number field.
- **Texts:** `PayriffStrings` replaces any text of the card form, the payment view and the 3-D Secure sheet. Set it on `PayriffConfig.strings` for every screen, or on `PayriffPaymentView.strings` (`PayriffPaymentScreen(strings:)`) for one view and the sheets it opens. The view's text wins, then the configuration's, then the built-in text in the view's language; a blank text counts as not set, any other is used as you give it. The style's texts (`payButtonTitle`, `payButtonLabel`, `secureNoteText`, `walletDividerText`, `holderLabel`, `cardLabel`) still win. `errorMessages` gives the text of the error lines by error code: the line under Pay and the 3-D Secure sheet's error screen. A line with a text of its own takes that text first, then the code's entry, then the built-in text: `deviceNotSupported` and `DEVICE_COMPROMISED`, `notPayable` and `ORDER_NOT_PAYABLE`, `pageLoadError` and `NETWORK_ERROR`. Any other error's line takes its code's entry, else the error's message. `PayriffError.message` in results stays English. Use it for languages the SDK does not have.
- **Right to left:** the views follow your app's layout direction, and Arabic (`PayriffLanguage.ar`) always makes them right to left, the 3-D Secure sheet too. Rows mirror and the brand mark moves to the left; the card number, the expiry and the CVC always stay left to right.
- **Events:** `onPaymentStarted(PayriffPaymentMethod)` once per attempt, when Pay is tapped with a complete form or the Apple Pay button is tapped, before anything is sent; `onOrderLoaded(PayriffClientOrder)` after every read of the order, also when it cannot be paid by card; `onLoadFailed(PayriffError)` when the view gets no order (a failed read, or `DEVICE_COMPROMISED`). They run on the main actor; results still go to `onResult`. In SwiftUI pass them to `PayriffPaymentScreen(…, onPaymentStarted:onOrderLoaded:onLoadFailed:)`.
- **`Payriff.isSupported`** tells whether the device can run the SDK's payments. It is always `true` on iOS, because the package requires iOS 16; the other Payriff SDKs can return `false`.

## Build your own screen

`PayriffPaymentView` is built from two public parts that you can use on a screen of your own: the card form (`PayriffCardForm` for UIKit, `PayriffCardFormView` for SwiftUI) and `Payriff.confirmCardPayment`.

**SwiftUI:**

```swift
struct CheckoutView: View {
    let orderId: String         // from your server
    let clientSecret: String    // from your server
    @State private var form = PayriffCardForm()
    @State private var isComplete = false
    @State private var result: PayriffResult?

    var body: some View {
        VStack {
            PayriffCardFormView(form) { change in isComplete = change.isComplete }
            Button("Pay") {
                Task { result = await Payriff.confirmCardPayment(form, orderId: orderId, clientSecret: clientSecret) }
            }
            .disabled(!isComplete)
        }
    }
}
```

**UIKit:**

```swift
let form = PayriffCardForm()
form.onChange = { change in payButton.isEnabled = change.isComplete }
view.addSubview(form)

// When the customer taps Pay:
let result = await Payriff.confirmCardPayment(form, orderId: orderId, clientSecret: clientSecret, from: self)
switch result {
case .success(let payment): showReceipt(payment)                    // still confirm on your server
case .failed(let error) where error.code == .validationFailed: break // the form shows the errors
case .failed(let error) where error.isFatal: await createNewOrder()  // 401, 404 (expired secret), 429
case .failed(let error): showError(error.message)                    // the customer may try again
case .declined, .cancelled, .pending: await backend.reconcile(orderId)
}
```

A completion-handler variant, `confirmCardPayment(_:orderId:clientSecret:from:completion:)`, is available too. `Payriff.retrieveOrder(orderId:clientSecret:)` returns the order's amount, currency, description, merchant name, status and `isPayableByCard`, for example to show the amount before the customer pays.

`confirmCardPayment` checks the device before anything is sent, and again right before the card is encrypted: on a jailbroken or hooked device it returns `.failed` with `DEVICE_COMPROMISED` ([Security](#security)).

### Card form

- **Fields:** card number, expiry, CVV and the cardholder name. The holder is shown by default, as on Payriff's hosted payment page; `PayriffCardForm(showsHolder: false)` hides it, and the name is then sent as `Unknown`.
- **Brands:** Visa, Mastercard and mada, with at most 16 digits: typing, pasting and AutoFill stop there. The number field shows the brand's mark as soon as the first digits identify it (Visa after `4`, Mastercard after `51`–`55` or `2221`–`2720`, mada once the whole 6- or 8-digit mada BIN is typed, so a co-badged card shows Visa or Mastercard until then), and a neutral card outline before.
- **Validation:** Luhn check, an expiry that is not in the past and at most 20 years ahead, a 3-digit CVV, a holder of at most 50 characters. Definite errors show at once, incomplete fields after leaving them or tapping Pay, empty fields only after Pay.
- **Holder:** always upper case (shown, validated and sent), like the name printed on the card, with the locale-independent mapping (`i` → `I`, also on an Azerbaijani or Turkish device).
- **Behaviour:** focus moves number → expiry → CVV when a field becomes valid (`autoAdvance`). `onChange` reports validity, errors, the brand and `isComplete`, never the values. `clear()` and `focus(_:)` are available.
- **Appearance:** by default the card form of Payriff's hosted payment page: **Card holder**, then one **Card information** box with the number on top and expiry | CVC below, one error line per section. Change it with `PayriffCardFormStyle` ([Customise the card form](#customise-the-card-form)). It follows light and dark mode, Dynamic Type and VoiceOver. Labels, placeholders and errors are in Azerbaijani, English, Russian or Arabic (`form.language`, else `PayriffConfig.language`, else the device language), or your own texts (`PayriffConfig.strings`). In Arabic and in a right-to-left app the form is mirrored; the number, the expiry and the CVC stay left to right.
- **Input security:** numeric keyboards; no autocorrection, suggestions or inline predictions; AutoFill for number, expiry and name only; a masked CVV; the number and CVV cannot be copied, cut or dragged; an opaque cover hides the form while the app is inactive. Values are cleared after every result except a non-fatal failure.

While a payment runs, the form is locked and shows progress. 3-D Secure opens in Payriff's sheet. The 3-D Secure Method runs in hidden web views first: the SDK waits up to 10 s for their pages, then asks Payriff once for the next step (up to 60 s, one retry after 1 s), and again every 2 s for up to 30 s while the bank is not ready. The status is polled every 2.5 s for up to 120 s. Closing the sheet asks for confirmation, then checks the status once: a final status maps as usual, anything else is `.pending(reason: .notFinal)`, because the card was already submitted.

### Customise the card form

By default `PayriffCardForm` looks like the card form of Payriff's hosted payment page (pay.payriff.com): the **Card holder** field (`showsHolder: false` hides it), then one **Card information** box with the card number and the brand's mark on top and the expiry and CVC side by side. Each section has one error line, and the box shows the first error of number → expiry → CVC. A section's outline turns red while it shows an error, or Payriff's brand colour (`focusedBorderColor`) while the customer types in it.

Change any part of it with `PayriffCardFormStyle`; in the payment view, set it as `PayriffPaymentViewStyle.formStyle`. Every property is optional and defaults to Payriff's look:

```swift
var style = PayriffCardFormStyle()
style.cornerRadius = 16
style.borderColor = .systemGray4
style.focusedBorderColor = .systemIndigo                    // default: Payriff's #4DBDC6; nil: the form's tintColor
style.labelTextStyle = .init(size: 13, weight: .bold, color: .secondaryLabel)
style.cardLabel = "Card details"                            // default: "Card information", localized
// style.layout = .stacked                                  // every field in its own box

let form = PayriffCardForm(style: style)                    // UIKit; form.style = style also works
PayriffCardFormView(form, style: style)                     // SwiftUI
```

| Property | Default |
|---|---|
| `labelTextStyle` | 14 pt semibold; a `nil` colour is `#34363A` (`#E1E4E8` in dark mode) |
| `inputTextStyle` | 14 pt regular; a `nil` colour is `#4D4F54` (`#8E8E93` in dark mode). The placeholders use its font. |
| `placeholderColor` | `#76787F` (`#5F6167` in dark mode) |
| `errorTextStyle` | 13 pt regular; a `nil` colour is `errorColor` |
| `showLabels`, `holderLabel`, `cardLabel` | `true`, `nil`, `nil` (`nil`: "Card holder" and "Card information" in the form's language) |
| `fieldBackgroundColor` | transparent: the fields show the background behind the form |
| `borderColor` | `#ECEEF0` (`#3F4145` in dark mode). Also the 1-point lines inside the card box. |
| `focusedBorderColor` | Payriff's brand colour `#4DBDC6`, also the caret's colour. `nil` uses the form's `tintColor`, your app's accent colour. |
| `errorColor` | `#EC4D3D` (`#EC5545` in dark mode) |
| `borderWidth`, `cornerRadius` | 1, 12 pt |
| `cornerSmoothing` | `nil`: the payment view's `cornerSmoothing` inside it, otherwise 0 (the default corners). 0…1, as Figma's corner smoothing. |
| `brandMarkBorderColor` | `nil`: `#D1D1D6`, or the payment view's `badgeBorderColor`. The border of the brand mark's white badge. |
| `holderHeight`, `rowHeight` | 46, 40 pt, outlines included; the card box is 2 × 40 − 1 = 79 pt tall. Both grow with large Dynamic Type sizes. |
| `horizontalPadding`, `labelSpacing`, `sectionSpacing` | 14, 10, 16 pt |
| `layout` | `.grouped`; `.stacked` gives every field its own box, label and error line |

Fonts scale with Dynamic Type and rows grow with them. Colours you set are used as they are, so pass dynamic colours (system colours or `UIColor(dynamicProvider:)`) to follow dark mode. A new style applies at once and keeps what the customer typed. The fields' VoiceOver labels stay "Card number", "Expiry date" and "Security code" even without titles.

## Apple Pay

Apple Pay pays the same order, with your own Apple Pay merchant ID. The customer's token goes to Payriff's Client API over the same pinned connection as cards (`POST /pay` with `method` `APPLE_PAY`), and 3-D Secure and the status check run as for cards. The result is a `PayriffResult` as usual.

**Set up** (once, by you as the merchant):

1. Create a merchant ID (`merchant.…`) in your Apple Developer account (Certificates, Identifiers & Profiles ▸ Identifiers ▸ Merchant IDs).
2. Ask Payriff for a certificate signing request (CSR) for your merchant ID. Upload it to the merchant ID's **Apple Pay Payment Processing Certificate**, and send the certificate Apple issues back to Payriff. Payriff keeps the private key and decrypts your tokens with it.
3. In Xcode, add the **Apple Pay** capability to your app target (Signing & Capabilities ▸ + Capability ▸ Apple Pay) and tick the merchant ID.
4. Ask Payriff to accept Apple Pay payments for your account. The SDK shows Apple Pay by your configuration alone and does not look at the order's payment methods. Whether Payriff accepts the Apple Pay token at `/pay` is a matter for Payriff's backend: if it does not, the payment fails there and `onResult` gets Payriff's error.

Payriff's sandbox has no wallets: try Apple Pay in production, with real cards and real orders. On the simulator Apple Pay returns no payment data, so a payment fails with `WALLET_FAILED`.

**Configure** the SDK with the merchant ID:

```swift
Payriff.configure(PayriffConfig(
    publishableKey: "pr_pk_live_…",
    applePay: PayriffApplePayConfig(
        merchantIdentifier: "merchant.com.example.shop",
        merchantName: "Example Shop"   // optional: the sheet's "Pay Example Shop" line
    )
))
```

The merchant name defaults to the order's merchant name, then your app's display name. An invalid merchant identifier (it must start with `merchant.`) does not break the configuration: `configure` logs `Invalid Apple Pay configuration: …`, Apple Pay stays off and cards work as usual.

**In the payment view** the Apple Pay button appears above the card form, with "Or pay by card" under it, as soon as the view appears, when `applePay` is set and valid, the device is not compromised and it can pay with Apple Pay (Visa or Mastercard, and mada in region `ksa`). It is in its place at once, without animation, and disabled at 50% opacity until the view has read the order, which it does at the same time. The order then enables it when it is `CREATED` or `PENDING` with an amount and a currency (its payment methods are not checked). Otherwise, or when the order cannot be read, the button and the divider hide, and the view looks exactly as without Apple Pay. The sheet shows the order's amount in its currency (`10.50 AZN`), and the country of your region (`AZ` or `SA`). While a payment runs, by card or with Apple Pay, the form is locked, Pay shows its spinner and the Apple Pay button is dimmed. The result goes to `onResult`. A customer who closes the Apple Pay sheet without paying gets the view back, and nothing is reported. If the order does not accept cards, the line under Pay says so while the Apple Pay button stays usable.

To show the Apple Pay button under Pay instead, set `walletPlacement`: the card form and Pay come first, the Apple Pay button sits 12 pt under Pay, and the error line, the badges and the secure line follow. There is no divider there.

```swift
var style = PayriffPaymentViewStyle()
style.walletPlacement = .belowPayButton
```

Without a `height` in its style the Apple Pay button is exactly as tall as the Pay button as laid out, in both placements and at every text size: Pay is at least `buttonHeight` and grows with its one-line title at large Dynamic Type sizes, and the Apple Pay button follows it, at least 40 pt. A `height` you set keeps the button at that height (at least 40).

**The button** is Apple's own `PKPaymentButton`; only Apple may draw the Apple Pay mark, so these are the options (`PayriffPaymentViewStyle.applePayButton`, or `style:` of the standalone button):

```swift
var style = PayriffPaymentViewStyle()
style.applePayButton = PayriffApplePayButtonStyle(type: .buy, theme: .black, cornerRadius: 12, height: 48)
style.walletDividerText = "Or pay with a card"
```

| `PayriffApplePayButtonStyle` property | Default |
|---|---|
| `type` | `.plain` (the mark alone); `.buy`, `.checkout`, `.book`, `.donate`, `.order`, `.subscribe` |
| `theme` | `.automatic` (black in light mode, white in dark mode); `.black`, `.white`, `.whiteOutline` |
| `cornerRadius` | `nil`: the view's `buttonCornerRadius` (16), 16 for the standalone button. Negative counts as 0. |
| `height` | `nil`: exactly as tall as the view's Pay button (`buttonHeight`, 44, taller at large Dynamic Type sizes), 44 for the standalone button. At least 40. |

**On a screen of your own**, use the button alone: `PayriffApplePayButton` (UIKit) or `PayriffApplePayButtonView` (SwiftUI), next to `PayriffCardForm`. It reads the order when it appears, has no size until Apple Pay is offered, and tells you when it shows:

```swift
// SwiftUI
PayriffApplePayButtonView(
    orderId: order.orderId,
    clientSecret: order.clientSecret,
    style: PayriffApplePayButtonStyle(type: .buy),
    onAvailabilityChange: { offersApplePay = $0 }
) { result in
    handle(result)
}

// UIKit
let applePay = PayriffApplePayButton(orderId: order.orderId, clientSecret: order.clientSecret)
applePay.onAvailabilityChange = { [weak self] available in self?.orLabel.isHidden = !available }
applePay.onResult = { [weak self] result in self?.handle(result) }
stackView.addArrangedSubview(applePay)
```

The standalone button reports a closed sheet as `.cancelled(payment, reason: .userClosed)`, with the order id and status `UNKNOWN`. After a result with a status it does not pay the order again.

**How the sheet ends.** Once the customer authorizes, the sheet waits while the SDK pays the token. A final success shows success; a decline, a cancelled or unexpected status, or an error shows failure, and the SDK closes the sheet. When the bank asks for 3-D Secure, the sheet shows success and closes, then the 3-D Secure sheet opens. If no status is final 20 s after the authorization, the sheet shows success and closes, and the SDK keeps checking the status (up to 120 s); its result is what you get. As always, only `.success` means paid, and your server confirms the order ([Fulfil on your server](#fulfil-on-your-server)).

## Configuration

`Payriff.configure(_:)` can be called again; the new configuration applies to later calls only. It never throws. A call made before `configure` fails with `NOT_CONFIGURED`. A missing or invalid publishable key is logged as a warning (`Invalid configuration: …`), and every call then fails with `INVALID_CONFIG`.

| `PayriffConfig` property | Type | Default | Description |
|---|---|---|---|
| `publishableKey` | `String?` | `nil` | Your publishable key, `pr_pk_live_…`. Trimmed. A key with another prefix (a secret key is always refused) is `INVALID_CONFIG`. |
| `environment` | `PayriffEnvironment` | `.production` | `.production` or `.sandbox`. In region `az`: `https://api.payriff.com` or `https://sb-api.payriff.com` (provisional until Payriff confirms the sandbox host). Region `ksa` has no sandbox ([Regions](#regions)). |
| `region` | `PayriffRegion` | `.az` | `.az` (Azerbaijan, `api.payriff.com`) or `.ksa` (Saudi Arabia, GCC Pay, `api.gccpay.sa`). See [Regions](#regions). |
| `language` | `PayriffLanguage?` | `nil` | `.az`, `.en`, `.ru` or `.ar` for the payment view, the card form and the 3-D Secure sheet; Arabic is right to left. `nil` uses the device language (`az*` → AZ, `ru*` → RU, `ar*` → AR, `en*` → EN; any other language EN in region `az`, AR in region `ksa`). |
| `enableLogging` | `Bool` | `false` | Emit log entries (see [Logging](#logging)). |
| `allowCompromisedDevices` | `Bool` | `false` | `true` lets card payments run on a jailbroken or hooked test device, and the SDK only logs a warning that names what it found. **Debug builds only:** in any other build, such as one for the App Store or TestFlight, the SDK ignores it and logs a warning, and a compromised device is refused as with `false` ([Security](#security)). |
| `applePay` | `PayriffApplePayConfig?` | `nil` | Apple Pay with your merchant ID (`merchant.…`) and an optional merchant name; `nil` never offers Apple Pay ([Apple Pay](#apple-pay)). |
| `strings` | `PayriffStrings` | none | Your texts for every screen of the SDK ([Match your design system](#match-your-design-system)). |

The look is set on the view itself: `PayriffPaymentViewStyle` for the payment view, `PayriffCardFormStyle` for the card form. `print(config)`, `debugPrint(config)` and `dump(config)` show the publishable key only as `pr_pk_live_***(<length>)`, and Apple Pay as its merchant identifier, which is not secret. `config.apiBaseURL` (read-only) is the API base URL of the configuration's region and environment.

### Regions

`.sa` still works as a deprecated alias of `.ksa` until 2.0. `region` and `environment` pick the host of Payriff's API. The SDK calls only that host: every card call, the 3-D Secure callback check, [certificate pinning](#security) and the paths kept in [logs](#logging) follow it.

| `region` | `environment` | API base URL (`config.apiBaseURL`) |
|---|---|---|
| `.az` (default) | `.production` | `https://api.payriff.com` |
| `.az` | `.sandbox` | `https://sb-api.payriff.com` (provisional) |
| `.ksa` | `.production` | `https://api.gccpay.sa` |
| `.ksa` | `.sandbox` | `https://api.gccpay.sa`: **no sandbox** |

> **Warning: region `ksa` has no sandbox.** With `region: .ksa` and `environment: .sandbox`, card payments go to production (`https://api.gccpay.sa`) and **charge real cards**. `configure` then logs the warning `Region ksa has no sandbox: card payments go to production (https://api.gccpay.sa) and charge real cards.` (turn on `enableLogging` to see it). Test region `ksa` only with real orders you mean to pay.

For Saudi Arabia, configure `PayriffConfig(publishableKey: "pr_pk_live_…", region: .ksa)`. Your server creates the orders on the same host, `https://api.gccpay.sa` (`POST /api/v3/orders`), because the SDK looks the order up there. The publishable key rule, the client secret, the endpoints, 3-D Secure and the results are the same in both regions.

## Handling `PayriffResult`

Payment outcomes are returned, never thrown, and every call completes with exactly one result. **Only `.success` means paid**, and even `.success` only drives your UI: your server decides what to fulfil ([Fulfil on your server](#fulfil-on-your-server)).

| Result | When | What to do |
|---|---|---|
| `.success(payment)` | Status `APPROVED` or `PREAUTH_APPROVED`. | Show success; fulfil once your server has confirmed the order. |
| `.declined(payment)` | Status `DECLINED`. | Let the customer try another card. |
| `.cancelled(payment, reason:)` | `.canceled` / `.expired`: the order was cancelled or expired. | Create a new order if the customer wants to pay again. |
| `.pending(payment, reason:)` | `.notFinal`: still processing after 120 s, or the customer closed the 3-D Secure sheet before a final status. `.verificationFailed`: status polling stopped on an error. `.unexpectedStatus`: a final status such as `REFUNDED`. | Verify on your server before fulfilling. |
| `.failed(error)` | The payment could not start or run: configuration, an invalid card form, an order that cannot be paid, a compromised device, or an error from Payriff. | Show `error.message`. `error.isFatal` means "create a new order"; otherwise the customer may try again. |

`PayriffPayment` carries `orderId`, `status` (`PayriffPaymentStatus`), `rawStatus`, and the `amount` and `currency` from the order's status. `transactionId` and `originalOrderId` are part of the result shape shared by every Payriff SDK and are `nil` in the card flow; so is the `.pending` reason `.unverified`, which the SDK never returns. The `.cancelled` reason `.userClosed` comes only from the standalone Apple Pay button, when the customer closes the Apple Pay sheet without paying ([Apple Pay](#apple-pay)).

Helpers: `result.isSuccess`, `result.payment`, `result.error` and `result.type`; `PayriffPaymentStatus(rawStatus:)` parses a raw status; `Payriff.version`, `Payriff.isPaymentInProgress` and `Payriff.isDeviceCompromised` ([Security](#security)).

### Result JSON

Results serialize to the same JSON on every Payriff SDK, handy for logs and cross-platform bridges. Every key is present and unknown values are `null`:

```json
{"type":"success","payment":{"orderId":"o1","status":"APPROVED","rawStatus":"APPROVED","amount":10.5,"currency":"AZN","transactionId":null,"originalOrderId":null}}
{"type":"failed","error":{"code":"NETWORK_ERROR","message":"…","isRetryable":true,"httpStatus":null,"payriffCode":null,"supportTicket":null}}
```

`PayriffResult` is `Encodable` (use `JSONEncoder`), and `result.jsonObject` gives the same shape as a `[String: Any]` (with `NSNull` for `null`).

## Fulfil on your server

The SDK's result is for your UI only. Anyone who controls the device can change what the app sees. Fulfil an order (ship goods, credit a balance, unlock content) only after **your server** has confirmed it with Payriff:

1. **Ask Payriff, not the app.** Your server looks the order up on Payriff's API with your secret key (`GET /api/v3/orders/{orderId}`), or handles Payriff's server-to-server callback. Never fulfil because the app reported `.success`.
2. **Check that it is your order.** The `orderId` must be an order your server created for this cart.
3. **Check what was paid.** The order's amount and currency must match the cart, and its status must be `APPROVED` (or `PREAUTH_APPROVED` for a pre-authorization you will capture).
4. **Fulfil once.** Record the order as fulfilled so a repeated callback or a second confirmation from the app does nothing.

A pending result is not proof that nothing was paid. Before you let the customer pay the same cart again, reconcile the order on your server.

## Errors

`PayriffError` has a stable `code`, a readable `message`, `isRetryable`, `isFatal` (create a new order), `fields` (for `VALIDATION_FAILED`) and, when Payriff answered, `httpStatus`, `payriffCode` and `supportTicket`.

| `code` | When |
|---|---|
| `NOT_CONFIGURED` | `configure` was not called. |
| `INVALID_CONFIG` | `publishableKey` is missing or is not `pr_pk_live_…`. |
| `INVALID_ORDER` | The order id is blank, or the client secret is not `pr_cs_…`. |
| `PAYMENT_IN_PROGRESS` | Another payment of the SDK, by card or with Apple Pay, is still running. |
| `DEVICE_COMPROMISED` | The device is jailbroken, or a hooking tool such as Frida or, in an App Store or TestFlight build, a debugger was found, and `allowCompromisedDevices` is off or, outside debug builds, ignored ([Security](#security)); nothing was sent. Also when Payriff refused the device's attestation: HTTP 403 with `payriffCode` `14030`, or `14031` twice ([Device attestation](#device-attestation)). Not retryable and not fatal: the order can still be paid on another device. |
| `VALIDATION_FAILED` | The card form is not valid; nothing was sent. `fields` lists the fields, and the form shows the errors. |
| `ORDER_NOT_PAYABLE` | The order is not `CREATED` or `PENDING`, `CARD` is not one of its payment methods, or HTTP 400. |
| `UNAUTHORIZED` | HTTP 401: the publishable key or this app was rejected. Fatal. |
| `SESSION_EXPIRED` | HTTP 404: the order was not found or its client secret expired. Fatal. |
| `RATE_LIMITED` | HTTP 429 after three retries (1 s, 2 s, 4 s). Fatal. |
| `INVALID_REQUEST` | HTTP 400 with code `15400`: an integration problem. |
| `PAYMENT_FAILED` | Payriff refused the payment; `message` carries its reason. The customer may try again. |
| `UNEXPECTED_RESPONSE` | Payriff answered with a next step the SDK cannot run safely, and the status was not final. |
| `NETWORK_ERROR` | Offline, DNS, TLS or timeout. Retryable, except when Payriff's server certificate fails the SDK's certificate pinning: then `isRetryable` is `false`, the message is "Payriff's server certificate could not be verified." and nothing was sent ([Security](#security)). |
| `WALLET_FAILED` | Apple Pay failed: its sheet could not be shown ("Apple Pay could not be shown. Check the merchant identifier and the Apple Pay capability."), or it returned no payment data, as on the simulator. Nothing was sent. Not retryable and not fatal: the order can still be paid by card. |
| `UNKNOWN` | Anything else, for example the card could not be encrypted. Never retryable. |

## Logging

```swift
Payriff.configure(PayriffConfig(publishableKey: "pr_pk_live_…", environment: .sandbox, enableLogging: true))

PayriffLogger.onLog = { entry in
    print(entry.formatted) // "[Payriff] [INFO] …"
}
```

Each `PayriffLogEntry` has a `level` (`debug`, `info`, `warning`, `error`), a `message`, a `timestamp` and `formatted`, the `[Payriff] [LEVEL] message` line. Entries also go to the unified log (subsystem `com.payriff.sdk`): readable in debug builds, marked private in release builds. The handler can be called on any thread.

- Logs never contain card data, the client secret, the publishable key, the encrypted card, `x-secret-key`, 3-D Secure form values, the Apple Pay token, or the App Attest challenge, key id, attestation, assertion and client data. Device attestation adds only `Device attestation: …` lines, such as `Device attestation: App Attest assertion ready` or `Device attestation failed: APP_ATTEST_UNSUPPORTED`. Apple Pay adds `Apple Pay offered: true|false (<reason>)` (`debug`, once per order) and `Apple Pay sheet: success|failure|closed`.
- They do contain order ids, statuses, amounts and the paths of Payriff's API URLs. Keep them in your own diagnostics and do not forward `onLog` to third-party analytics or crash reporters.
- URLs never show a user name, password, query or fragment. Only URLs of Payriff's API hosts (`api.payriff.com`, `sb-api.payriff.com` and `api.gccpay.sa`) show their path, and a path segment of 16 or more characters only as its first and last 4 characters (`https://api.payriff.com/api/v3/client/orders/7c9e…0ae7/pay`). Any other host, such as a bank's 3-D Secure page, shows as `https://host[:port]` only, and other schemes only as `<scheme>:…`. The same rule applies to the request and response details below and to the URLs in their bodies.
- Debug builds also log every API request and response at `debug` level as pretty-printed JSON (`HTTP request` / `HTTP response`: method, URL, headers and body), with every secret shown only as `***(<length>)` and the App Attest headers as `<redacted>`. Release builds never log them.
- Every Client API request carries `X-Payriff-Sdk` (`s.<version>`, for example `s.1.2.0`): the SDK's platform and version, nothing else.

## Security

- **Certificate pinning.** Every Client API call of the SDK (the order, pay, the 3-D Secure step, the status and the App Attest key registration) to `api.payriff.com`, `sb-api.payriff.com` and `api.gccpay.sa` is pinned. The connection is accepted only when iOS trusts the certificate chain for the host (chain, expiry, host name) and a key of that chain is one of Payriff's pinned CA keys: the current Sectigo intermediate and roots of `*.payriff.com`, Google Trust Services' GTS Root R1 and R4 for `*.gccpay.sa`, and backup roots of other major CAs. They are CA keys, not the server's own key, so certificate renewals keep working. A certificate that fails, for example from a proxy such as Charles or Proxyman, fails the call with `NETWORK_ERROR` (`isRetryable` is `false`, "Payriff's server certificate could not be verified."), and nothing is sent. No setting turns pinning off, in any build. Debug builds log every request and response ([Logging](#logging)), so you do not need a proxy to see the traffic.
- **Not pinned: the 3-D Secure pages.** They are the banks' own pages, so they load in the SDK's sheet with iOS's usual certificate checks.
- **Device integrity.** Card payments are refused on a jailbroken device and when a hooking tool is loaded or running (Substrate, libhooker, ElleKit, Frida and the like). In App Store and TestFlight builds an attached debugger and `DYLD_INSERT_LIBRARIES` count too; Xcode uses both when it runs your app, so development is not blocked. The SDK checks when the payment view appears, when `confirmCardPayment` starts and right before the card is encrypted; for Apple Pay, when the view or the button appears, on the tap and right before the token is sent. A compromised device is not offered Apple Pay. `confirmCardPayment` then returns `.failed` with `DEVICE_COMPROMISED` and nothing is sent; the payment view says "Card payments aren't available on this device for security reasons", keeps Pay disabled, does not read the order and passes `DEVICE_COMPROMISED` to `onResult` once. `Payriff.retrieveOrder` is never blocked. `Payriff.isDeviceCompromised` lets you decide early, for example to offer another payment method. Nothing is checked on the simulator or on a Mac. The checks run on the device and stop the common tools; a determined attacker can get past them.
- **Opting out for development.** On a jailbroken test device, set `allowCompromisedDevices`. The SDK then only logs a warning that names what it found, such as `jailbreak files` or `Frida` (turn on `enableLogging` to see it). It works only in debug builds, when the SDK is compiled with the `DEBUG` condition, which follows your app's build configuration with Swift Package Manager and CocoaPods. In any other build, such as a Release build for the App Store or TestFlight, the SDK ignores it: a compromised device is refused as with `false`, and a warning says `allowCompromisedDevices is ignored outside debug builds`. So a setting left on can never reach your customers. Still keep it behind `#if DEBUG`:

  ```swift
  var config = PayriffConfig(publishableKey: "pr_pk_live_…")
  #if DEBUG
  config.allowCompromisedDevices = true   // a jailbroken test device; ignored outside debug builds
  #endif
  Payriff.configure(config)
  ```

## Device attestation

When Payriff asks for it, every payment proves to Payriff's server that it comes from your genuine app on a real Apple device, with Apple's [App Attest](https://developer.apple.com/documentation/devicecheck/establishing-your-app-s-integrity). There is nothing to code: no new API and no option. You set it up yourself in Payriff's dashboard. While your application's mode is `OFF`, the SDK sends no attestation.

- **What the SDK does.** The order read tells the SDK whether Payriff wants attestation. Then the SDK creates an App Attest key once per install, Payriff host and publishable key, registers it with Payriff, and keeps its key id in the Keychain: on this device only, never synchronized. An install that updates from 1.1 registers one new key. Every `POST /pay`, by card or with Apple Pay and on every retry, carries a fresh assertion signed by that key, and Payriff checks it before it processes the card or the token. The payment view and the Apple Pay button register the key in the background while the customer fills in the form, so the tap on Pay waits less.
- **Set up** (once, by you in Payriff's dashboard):
  1. **Publishable key ▸ Allowed app IDs:** add your app's bundle id without the Team ID, for example `com.example.shop`. Payriff reads the Team ID from Apple's attestation itself. Without the bundle id Payriff cannot recognise your app, and `ENFORCE` cannot be turned on. While the list is not empty, an app that is not on it cannot use the key: HTTP 401, `UNAUTHORIZED`.
  2. **Application ▸ Device attestation:** the mode, `OFF`, `MONITOR` or `ENFORCE`. `MONITOR` never blocks a payment; it only records the results. The page shows the statistics of the last 7 days: the passes and the reasons of the failures.
- **Turn it on in this order:**
  1. `MONITOR` for 1–2 weeks, and watch the statistics.
  2. Make sure all your active users run an SDK version with attestation, 1.1.0 or later: `ENFORCE` blocks the payments of older versions (code `14032`). Force an update if needed.
  3. Then `ENFORCE`. It can be turned on only after a pass in the last 7 days.
- **Websites.** In `ENFORCE`, web payments of the same Payriff application (Payriff.js in a browser) are blocked. Do not turn on `ENFORCE` for an application that a website also uses.
- **Environments.** No entitlement is needed. Production accepts only Apple's production App Attest environment: App Store and TestFlight builds. Builds run from Xcode attest in the development environment, which only Payriff's sandbox (`environment: .sandbox`) accepts; on iOS 27 an Xcode build fails in production too. Test production with a TestFlight build. The simulator has no App Attest.
- **Payriff's backend decides; the device never blocks a payment.** If attestation fails, for example on the simulator or without a connection to Apple, or takes more than 10 s, the payment still goes to Payriff with the reason (`X-Integrity-Error`). When Payriff refuses the device, the payment ends with `.failed` and `DEVICE_COMPROMISED` (`payriffCode` `14030`), and the payment view behaves as on a jailbroken device. If Payriff does not know the key (`14031`, for example after a restore), the SDK registers a new one and sends the payment once more.

## Privacy and screen protection

- **App switcher and screenshots.** While the app is inactive (the app switcher, Control Center, a call or another app in Split View), opaque covers hide the card form and the 3-D Secure sheet, so snapshots never show what the customer typed. The SDK's own Apple Pay sheet is the exception: it makes the app inactive too, and the page then stays visible behind Apple's sheet; the cover appears only if the app goes to the background.
- **Session replay and screen recording.** Tools that record your app's screen would capture the form and the bank's pages. Exclude or mask them in such tools.
- **Privacy manifest.** The SDK ships `PrivacyInfo.xcprivacy`: no tracking; Payment Info, Purchase History and Device ID (the App Attest key id, [Device attestation](#device-attestation)) collected for App Functionality, linked to the user. Reflect this in your App Store privacy details.
- **3-D Secure website data.** The 3-D Secure sheet and the hidden 3-D Secure Method web views of a payment share one non-persistent website data store (`WKWebsiteDataStore.nonPersistent()`), and every payment gets a new one. Their cookies and other website data never reach your app's default website data store or the disk, and they go away with the payment.

## Platform notes

- **No Info.plist entries are needed.** Bank-app links from 3-D Secure pages are handed to iOS with `UIApplication.open`. Apple Pay needs the Apple Pay capability (an entitlement), not an Info.plist entry.
- **Presenter.** Without `from:`, the 3-D Secure sheet is presented from the top-most view controller of the form's window. `PayriffPaymentView.presenter` does the same for the payment view.
- **One payment at a time.** A second call while a payment runs returns `.failed` with `PAYMENT_IN_PROGRESS`.
- **The 3-D Secure sheet** has a grabber, the localized title and a close button (a Liquid Glass button on iOS 26 and later), a native loader instead of a progress bar, and no address bar. Bank pages sit 16 pt from the sides and 12 pt from the top and bottom on a white backdrop. There is no zoom, rubber-band scrolling or link preview. JavaScript `alert`, `confirm` and `prompt` of bank pages are answered at once with their default. A swipe down never dismisses the sheet by itself: it runs the close path. While the status is checked, the close button is disabled.
- **No JavaScript is injected** into the bank's pages, and the user agent is unchanged.
- **App extensions.** The payment APIs are unavailable in app extensions.
- **Type names.** The facade type and the module are both called `Payriff`; refer to SDK types by their own names, such as `PayriffError`.

## Known limitations

- **No payment UI on macOS.** The macOS target exists only for `swift test` of the UI-free core.
- **Sandbox host.** `https://sb-api.payriff.com` is provisional until Payriff confirms the sandbox host.
- **No Saudi sandbox.** Region `ksa` has no sandbox: `environment: .sandbox` pays on `https://api.gccpay.sa`, in production, and charges real cards ([Regions](#regions)).
- **Process death.** If iOS terminates the app during a payment, the pending `confirmCardPayment` call is gone; reconcile the order on your server.
- **Apple Pay testing.** Payriff's sandbox has no wallets, and the simulator's Apple Pay returns no payment data (`WALLET_FAILED`): test Apple Pay on a device, in production.

## Example app

`Example/PayriffExample` is a SwiftUI app (bundle id `com.payriff.example.ios`) with one screen. It holds no secret key and never creates orders: as in a real app, your server creates the order with its secret key (`POST /api/v3/orders`) and returns `{"orderId", "clientSecret"}`.

1. Copy the configuration template and add your **publishable key**:

   ```bash
   cp Example/Config/Secrets.example.xcconfig Example/Config/Secrets.xcconfig
   ```

   `Secrets.xcconfig` is git-ignored and only **Debug** builds read it. Its values reach the app through Info.plist. Besides `PAYRIFF_PUBLISHABLE_KEY` it may set `PAYRIFF_ENVIRONMENT` (`sandbox` or `production`), `PAYRIFF_REGION` (`az` or `ksa`; the old `sa` still reads as `ksa`) and `PAYRIFF_APPLE_PAY_MERCHANT_ID`; without them the app uses `sandbox`, `az` and no Apple Pay from `Example/Config/Example.xcconfig`. Region `ksa` has no sandbox: its payments go to production and charge real cards. In Payriff's dashboard, add the bundle id `com.payriff.example.ios` to your publishable key's Allowed app IDs ([Device attestation](#device-attestation)).

   **Apple Pay** (optional): set `PAYRIFF_APPLE_PAY_MERCHANT_ID = merchant.…` to your merchant ID; the app passes it to `PayriffConfig.applePay`. The example target has no Apple Pay capability, because signing fails for a team without such a merchant ID. To try Apple Pay, select your own team, then in Xcode open the `PayriffExample` target ▸ Signing & Capabilities ▸ **+ Capability** ▸ **Apple Pay**, and tick the same merchant ID (Xcode adds `com.apple.developer.in-app-payments` to an entitlements file). Do not commit that change. Without the capability, a tap on the Apple Pay button ends with `WALLET_FAILED` ("Apple Pay could not be shown…"). Apple Pay runs only in production, on a device, with real cards ([Apple Pay](#apple-pay)).

2. Create an order on your server ([Quick start](#quick-start)) and copy its `orderId` and `clientSecret`.

3. Open `Example/PayriffExample/PayriffExample.xcodeproj` and run the `PayriffExample` scheme (generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen)).

4. Under **Order from your backend**, type the `orderId` and the `clientSecret`, or tap **Paste**. Paste reads the JSON `{"orderId", "clientSecret"}` from the clipboard, or the two values separated by white space.

5. **Pay in page**, **Pay in bottom sheet** and **Pay in popup** show `PayriffPaymentScreen` pushed as a page, in a sheet as tall as the view (full height until the view reports its height) or as a card in the middle of the dimmed screen (`ContentView.swift`). The buttons are enabled once the publishable key and both values are there; without a publishable key, the screen says so. 3-D Secure opens in the SDK's sheet.

6. The result closes the payment view and opens in a result sheet: the result's type, the order id, the status, the amount, the error and the result's JSON. After a failure the order stays in the fields, so you can pay it again; after any other result the fields are cleared.

Debug builds also write the SDK log to `Documents/payriff-sdk.log` in the app's container.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `.failed` with `NOT_CONFIGURED` | Call `Payriff.configure` first. |
| `INVALID_CONFIG` | Set `publishableKey` to your `pr_pk_live_…` key; a secret key is never accepted. |
| `INVALID_ORDER` | Pass the order id and the `pr_cs_…` client secret your server received. |
| `UNAUTHORIZED` | The publishable key is wrong or revoked, or it belongs to the other environment or region, or your bundle id is not in the key's Allowed app IDs in Payriff's dashboard ([Device attestation](#device-attestation)). |
| `SESSION_EXPIRED` | The order does not exist in this environment or region, or its client secret expired: create a new order. |
| `ORDER_NOT_PAYABLE` | The order was already paid, cancelled or expired, or does not accept cards. |
| `NETWORK_ERROR`: "Payriff's server certificate could not be verified." | A proxy (Charles, Proxyman, mitmproxy) or a network that intercepts TLS sits between the app and Payriff, or the device's date is wrong. The SDK's connections are pinned: turn the proxy off. Debug builds log the traffic ([Logging](#logging)). |
| `DEVICE_COMPROMISED` on a test device | The device is jailbroken, a hooking tool such as Frida runs, or a debugger is attached to an App Store or TestFlight build. Turn on `enableLogging` to see which signal matched. For development, set `allowCompromisedDevices` and run a debug build ([Security](#security)). |
| `DEVICE_COMPROMISED` although `allowCompromisedDevices` is on | The setting works only in debug builds. A Release build (App Store, TestFlight, ad hoc) ignores it and logs `allowCompromisedDevices is ignored outside debug builds`. Run the Debug configuration on the test device. |
| The payment view's Pay button stays disabled | The order is still loading, cannot be paid by card or did not load (the line under the button says why), the form is not complete, or card payments are refused on this device ([Security](#security)). |
| No Apple Pay button | `PayriffConfig.applePay` is not set or not valid (see the `Invalid Apple Pay configuration` warning), the order is not `CREATED`/`PENDING` or has no amount or currency, the device is compromised, or it has no Visa or Mastercard (or, in region `ksa`, mada) in Wallet. The order's payment methods do not matter. With `enableLogging`, the `Apple Pay offered: false (…)` line names the reason. |
| Apple Pay fails at `/pay` | The button shows by your configuration only; whether Payriff accepts the Apple Pay token for your account is a matter for Payriff's backend. `onResult` gets Payriff's error; ask Payriff to enable Apple Pay. |
| `WALLET_FAILED`: "Apple Pay could not be shown…" | The app has no Apple Pay capability, or it has another merchant ID than `PayriffConfig.applePay`. |
| Need more detail | Set `enableLogging: true` and read `PayriffLogger.onLog` or the Xcode console. |

## Support

- Documentation: [docs.payriff.com](https://docs.payriff.com)
- Issues: [github.com/PayRiff/payriff-ios/issues](https://github.com/PayRiff/payriff-ios/issues)
- Security: see [SECURITY.md](SECURITY.md). Do not report vulnerabilities in public issues.

## License

The Payriff SDK License, the same terms as Payriff.js: you may include the SDK
unmodified in your app to accept payments through Payriff. See
[LICENSE](LICENSE) for the full text.
