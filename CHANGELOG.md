## [1.2.0] - 2026-12-11

The SDK version header and the App Attest key per publishable key (CONTRACT revision 17), and the region `ksa` (revision 16). Device attestation is now set up in Payriff's dashboard.

### Added

- Every Client API request sends `X-Payriff-Sdk: s.<version>`, for example `s.1.2.0`: the order, `/pay` by card and with Apple Pay, the 3-D Secure step, the status and the App Attest key registration. It carries only the SDK's platform and version, so Payriff can see which SDK versions an application's users run before it turns on `ENFORCE`; the debug HTTP lines show it as is. Nothing else gets it: not the 3-D Secure pages, not Apple.

### Changed

- The App Attest key is kept per Payriff host **and publishable key**: its Keychain account is `<API host>/<SHA-256 of the publishable key>`. Payriff binds a key to the application of the publishable key that registered it, so an app that uses two publishable keys gets a key for each. The 1.1 item, kept per host alone, is deleted and never reused, so every install registers one new key after the update.
- Device attestation is set up in Payriff's dashboard, no longer through Payriff: add your bundle id, without the Team ID, to the publishable key's **Allowed app IDs**, and pick the mode (`OFF`, `MONITOR` or `ENFORCE`) under the application's **Device attestation**. The README's [Device attestation](README.md#device-attestation) says how, and in which order.
- The Saudi region is now `PayriffRegion.ksa` (raw value `"ksa"`), matching Payriff.js's KSA (CONTRACT revision 16). Its host is still `https://api.gccpay.sa` and its Apple Pay country code is still `SA`.
- `.sa` keeps working as a deprecated alias of `.ksa` until 2.0, and `PayriffRegion(rawValue: "sa")` still gives `.ksa`, so `Codable` data and settings written with 1.1 still read. Encoding writes `"ksa"`.
- Logs, `PayriffConfig`'s description and the no-sandbox warning say `ksa`: `Region ksa has no sandbox: card payments go to production (https://api.gccpay.sa) and charge real cards.`
- `Payriff.version` is `nonisolated`, so it can be read off the main actor.

## [1.1.1] - 2026-12-01

### Fixed

- The page behind the Apple Pay sheet stays visible. Showing the sheet makes the scene resign active, and the card form's privacy cover then hid the form behind Apple's sheet. While the SDK's Apple Pay sheet is up, resigning active no longer covers the form; entering the background still does, so app-switcher snapshots still show no card data.

## [1.1.0] - 2026-12-01

Device attestation with Apple's App Attest (CONTRACT revision 14, §21), a pentest requirement. Nothing changes until Payriff's backend asks for it: without that request in the order, the SDK sends exactly the requests of 1.0.0. There is no new API and nothing to code.

### Added

- When the order asks for attestation, every `POST /pay`, by card or with Apple Pay and on every attempt including the retries, carries a fresh App Attest assertion (`X-Integrity-Platform: ios`, `X-App-Attest-Key-Id`, `X-App-Attest-Assertion`, `X-App-Attest-Client-Data`). Payriff's backend checks it and decides.
- The App Attest key is created once per install and Payriff host, registered with Payriff (`POST /api/v3/client/orders/{orderId}/app-attest-key`), and its key id is kept in the Keychain: this device only, after the first unlock, never synchronized. The payment view and the Apple Pay button register it in the background when they read such an order.
- A payment is never blocked on the device because attestation failed: after at most 10 s per attempt it goes on, and `X-Integrity-Error` tells Payriff why, for example `APP_ATTEST_UNSUPPORTED` on the simulator.
- `/pay` answering HTTP 403 with code `14030` ends the payment with `DEVICE_COMPROMISED` (`payriffCode` `14030`), and the payment view behaves as on a jailbroken device. With code `14031` (Payriff does not know the key) the SDK registers a new key and sends `/pay` once more; a second `14031` is `DEVICE_COMPROMISED` too. Code `14032` stays `PAYMENT_FAILED`, with a warning in the log.
- The privacy manifest also declares Device ID (linked, not tracking, app functionality): the App Attest key id identifies the app's install on this device and is sent to Payriff. Add Device ID to your app's App Store privacy details.
- Logs say only `Device attestation: …`; the challenge, the key id, the attestation, the assertion and the client data never reach them, and the debug HTTP lines show the attestation headers as `<redacted>`.

### Changed

- The pod links Apple's DeviceCheck framework.

## [1.0.0] - 2026-12-01

The first stable release, with the same behaviour as 1.0.0-rc.9. From here on the public API follows Semantic Versioning: 1.x releases add features and fixes, and only 2.0.0 may break your code.

- `PayriffPaymentView` (UIKit) and `PayriffPaymentScreen` (SwiftUI), a ready-made payment screen, and the card form (`PayriffCardForm`, `PayriffCardFormView`) with `Payriff.confirmCardPayment` for a screen of your own.
- Apple Pay with your own merchant ID, in the payment screen or as `PayriffApplePayButton`.
- The card is encrypted on the device; the app holds only the publishable key and the order's `clientSecret`.
- 3-D Secure in a native sheet, and a typed `PayriffResult` read from Payriff.
- Pinned connections, and card payments refused on jailbroken or hooked devices.
- Azerbaijani, English, Russian and Arabic (right to left), light and dark mode.

### Changed

- Swift Package Manager: `from: "1.0.0"` (Xcode's **Up to Next Major Version** rule) instead of an exact release candidate.
- CocoaPods installs the `Payriff` pod from this repository's tag (`:git`, `:tag`). It is not published to CocoaPods trunk, which becomes read-only on 2 December 2026.

## [1.0.0-rc.9] - 2026-12-01

The 3-D Secure sheet after the bank step (CONTRACT revision 13, §16.8).

### Changed

- After the bank step the 3-D Secure sheet shows only the loader until it closes. As soon as the bank's page sends the customer to Payriff's callback, the sheet shows "Checking payment…" over the page and starts checking the status; the callback still loads underneath, and the page it leads to (your return page or Payriff's result page) never appears. As before, the next page ends the step and a final status closes the sheet. The close button is disabled under the loader; should no page follow and the status not become final within the 120 s of checking, the sheet closes with `pending(notFinal)`.

## [1.0.0-rc.8] - 2026-12-01

The Apple Pay button no longer waits for the order (CONTRACT revision 12, §20.3). Placement and height stay as in rc.7.

### Changed

- The Apple Pay button shows as soon as the device can pay, disabled until the order arrives, so it no longer appears late. The payment view asks `canMakePayments`, with the region's networks, when it appears: right after the device integrity check, as it starts reading the order. On a yes the button, and with `.top` the divider, are in their place at once, without animation, disabled at 50% opacity and as tall as Pay. The order then enables the button, or hides both when Apple Pay cannot pay it or the order cannot be read. `onOrderLoaded` and `onLoadFailed` fire as before.

## [1.0.0-rc.7] - 2026-11-05

Wallet placement, height and reveal (CONTRACT revision 11, §20). Without the new option the payment view is laid out as before; the Apple Pay button now keeps Pay's height at large text sizes. As before, it appears together with the loaded order, in its place and without animation.

### Added

- `PayriffPaymentViewStyle.walletPlacement` (`PayriffWalletPlacement`): `.top`, the default, keeps the Apple Pay button above the card form with "Or pay by card" under it; `.belowPayButton` shows the card form and Pay first, the Apple Pay button 12 pt under Pay, then the error line, the badges and the secure line. There is no divider under Pay, so `showWalletDivider` and `walletDividerText` have no effect there. Without Apple Pay both placements look exactly like the card screen. A new style applies at once.

### Changed

- The Apple Pay button in the payment view follows Pay's height at every text size: without a `PayriffApplePayButtonStyle.height` it is exactly as tall as the Pay button as laid out, in the same layout pass, also when Pay grows with Dynamic Type or shows its spinner, and at least 40 pt. A style height still sets it (at least 40). Pay's title stays one line, and the standalone `PayriffApplePayButton` is unchanged.
- With `.belowPayButton` the Apple Pay button is laid out under Pay instead of above the card form.

## [1.0.0-rc.6] - 2026-11-04

Wallets follow the merchant's configuration only (CONTRACT revision 10).

### Changed

- Apple Pay is offered without checking the order's payment methods: `PayriffConfig.applePay` alone decides. The order must still be `CREATED` or `PENDING` with an amount and a currency, the configuration valid, the device not compromised and able to pay. Production orders that list only `CARD` now show the Apple Pay button. Whether Payriff accepts the Apple Pay token at `/pay` is a matter for Payriff's backend: if it does not, the payment fails there with Payriff's error.

## [1.0.0-rc.4] - 2026-11-04

Design-system options (CONTRACT revision 8, §18) and the Payriff.js 1.3.1 alignment (revision 9, §19). Every new option is optional; without them the screens look and behave as before.

### Added

- `PayriffPaymentViewStyle.payButtonTitle`: the Pay button's whole text in every state and language, with no amount or currency added; trimmed, blank counts as `nil`. It wins over `payButtonLabel` and `PayriffStrings.pay`. The Apple Pay sheet and the bank's 3-D Secure page still show the order's real amount: show the customer the amount they will be charged yourself.
- Corner smoothing: `PayriffPaymentViewStyle.cornerSmoothing` (0…1, default 0) and `PayriffCardFormStyle.cornerSmoothing` (default `nil`: the payment view's, else 0), as Figma's corner smoothing (the `figma-squircle` algorithm). It applies to the fields, the card box, the brand mark's badge, the Pay button and the badges. 0 keeps the corners of rc.3; above 0 the SDK draws the path itself with shape layers, and a border is stroked inside the bounds. Apple's Apple Pay button and the 3-D Secure sheet keep their own corners.
- `PayriffPaymentViewStyle.buttonDisabledColor` and `buttonDisabledTextColor`: with either set, a disabled Pay button is drawn at full opacity in them instead of at 50%.
- `PayriffPaymentViewStyle.badgeBorderColor` (default `#ECEEF0`) for the badges' frames, which the SDK now draws in code around frameless Visa and Mastercard marks; in the payment view it also colours the brand mark's border. `PayriffCardFormStyle.brandMarkBorderColor` (default `#D1D1D6`) sets the brand mark's border on its own.
- `PayriffStrings`: your text for any text of the card form, the payment view and the 3-D Secure sheet, on `PayriffConfig.strings` for every screen or `PayriffPaymentView.strings` (`PayriffPaymentScreen(strings:)`) for one view and the sheets it opens. The view's text wins, then the configuration's, then the built-in one; blank counts as not set. `errorMessages` gives the on-screen error lines by error code (the line under Pay and the 3-D Secure sheet's error screen): a line with a text of its own takes it first (`deviceNotSupported`, `notPayable`, `pageLoadError`), then the entry of its code (`DEVICE_COMPROMISED`, `ORDER_NOT_PAYABLE`, `NETWORK_ERROR`), then the built-in text; any other error's line takes its code's entry, else the error's message. `PayriffError.message` in results stays English. The texts of the 3-D Secure sheet follow the new type; `PayriffConfig`'s description leaves `strings` out.
- `PayriffPaymentView.onPaymentStarted(PayriffPaymentMethod)`, `onOrderLoaded(PayriffClientOrder)` and `onLoadFailed(PayriffError)`, and the same parameters on `PayriffPaymentScreen`. `PayriffPaymentMethod`: `card`, `applePay`, `googlePay` (never reported on iOS).
- Right to left: the views follow the app's layout direction, and Arabic always makes them right to left, the 3-D Secure sheet's chrome too. Rows mirror and the brand mark moves to the left; the card number, the expiry and the CVC and their placeholders stay left to right and aligned left.
- `PayriffLanguage.ar` (Arabic) with the texts of Payriff.js 1.3.1; the number, expiry and CVC placeholders stay Latin. An `ar*` device language gives Arabic; a device language the SDK does not have gives English in region `az` and Arabic in region `sa`. `PayriffLanguage(localeIdentifier:region:)` and `PayriffLanguage.device(region:)`.
- mada cards (`PayriffCardBrand.mada`): the 113 mada BINs of Payriff.js 1.3.1, checked first and only once the whole 6- or 8-digit BIN is typed, so a co-badged card shows Visa or Mastercard until then; mada-only BINs are accepted and are "incomplete" while their BIN is typed. The number field shows Payriff.js's mada mark in the usual badge, read as "mada". The badge row stays Visa and Mastercard.
- `Payriff.isSupported`: always `true` on iOS, because the package requires iOS 16.

### Changed

- The 3-D Secure Method (`THREE_DS` without `accessUrl`) runs as in Payriff.js 1.3.1: the issuer's hidden web view only with both `threeDSMethodUrl` and `threeDSMethodData`, the 3DS Server's with its URL; the SDK waits up to 10 s for their first pages, then calls `GET /three-ds` once with a 60 s timeout (one retry after 1 s on a network error or HTTP 5xx); a `wait` asks again every 2 s for up to 30 s, each time the same way. A challenge or a redirect then opens in the 3-D Secure sheet; anything else, an error included, goes to status polling. The hidden web views stay until then. A `wait` from `/pay` is handled the same way. The loop of 30 `/three-ds` calls a second apart is gone.
- Apple Pay in region `sa` offers mada, Visa and Mastercard (`PKPaymentNetwork.mada` first), in `canMakePayments` and in the request; region `az` keeps Visa and Mastercard.
- The payment view's padding stays on its left and right in a right-to-left layout, as `UIEdgeInsets` and the safe area are.

### Removed

- The framed `visa` and `mastercard` images: the SDK ships `visa-mark` and `mastercard-mark` and draws the frames.

## [1.0.0-rc.3] - 2026-11-03

In-app Apple Pay (CONTRACT revision 7, §17).

### Added

- Apple Pay with your own merchant ID: `PayriffConfig.applePay` takes a `PayriffApplePayConfig(merchantIdentifier:merchantName:)`. The merchant identifier is trimmed and must start with `merchant.`; an invalid one keeps Apple Pay off and `configure` logs `Invalid Apple Pay configuration: …`, while cards work as usual. `PayriffConfig`'s description and the `Configured Payriff` log line show the merchant identifier, which is not secret.
- `PayriffPaymentView` and `PayriffPaymentScreen` show Apple's Apple Pay button (`PKPaymentButton`) above the card form, then "Or pay by card" (`view.orPayByCard`, in Azerbaijani, English and Russian), once the order is read and Apple Pay is offered: the configuration is valid, the device is not compromised, the order is `CREATED` or `PENDING` and lists `APPLE_PAY`, and the device can pay with Visa or Mastercard through Apple Pay. Without Apple Pay the layout is unchanged. While any payment runs the form is locked, Pay shows its spinner and the Apple Pay button is dimmed; closing the Apple Pay sheet reports nothing.
- `PayriffPaymentViewStyle.applePayButton` (`PayriffApplePayButtonStyle`: `type` `PayriffApplePayButtonType`, `theme` `PayriffApplePayButtonTheme`, `cornerRadius`, `height`; at least 40 high, never a negative radius), `walletDividerText` and `showWalletDivider`.
- `PayriffApplePayButton` (UIKit) and `PayriffApplePayButtonView` (SwiftUI): the Apple Pay button alone, for screens of your own, with `orderId`, `clientSecret`, `style`, `onAvailabilityChange` and `onResult`. It reads the order when it appears, has no size until Apple Pay is offered, and reports a closed sheet as `cancelled(userClosed)` with the order id and status `UNKNOWN`.
- The Apple Pay sheet (`PKPaymentAuthorizationController`) shows the order's amount with two decimals, in decimal arithmetic, and the merchant name: `merchantName`, else the order's, else the app's display name. The token (`paymentData` as UTF-8 text, unchanged) goes to `POST /pay` with `method` `APPLE_PAY`, a new idempotency key and no `x-secret-key`, over the pinned Client API with the same retries; then `nextAction` and status polling run as for cards. The sheet is completed exactly once: success for a final success, failure (and the SDK closes it) for a decline, a cancelled or unexpected status or an error; when 3-D Secure follows, or when no status is final 20 s after the authorization, the sheet shows success, closes, and the payment goes on.
- `PayriffClientOrder.applePay` (`PayriffClientOrder.ApplePay`: `merchantIdentifier`) and `googlePay` (`PayriffClientOrder.GooglePay`: `gateway`, `gatewayMerchantId`), parsed as the web SDK does.
- The error code `WALLET_FAILED`: the Apple Pay sheet could not be shown, or it returned no payment data. Not retryable, not fatal.
- Example app: `PAYRIFF_APPLE_PAY_MERCHANT_ID` in the xcconfig files and Info.plist, passed to `PayriffConfig.applePay`. The example target has no Apple Pay capability; the README says how to add it.

### Changed

- `Payriff.isPaymentInProgress` and `PAYMENT_IN_PROGRESS` cover Apple Pay payments too: one payment at a time, by card or with Apple Pay. The message is now "Another Payriff payment is already running."
- The Pay button's amount is formatted in decimal arithmetic only, as the Apple Pay sheet's.

### Security

- The device integrity checks run for Apple Pay when the view or the button appears, on the tap and right before the token is sent; a compromised device is not offered Apple Pay and gets `DEVICE_COMPROMISED`.
- The Apple Pay token is never logged and never part of an error or a description; the HTTP details show `encryptedMessage` only as `***(<length>)`. No contact fields are requested, and none reach the SDK.
- The pod links PassKit.

## [1.0.0-rc.2] - 2026-10-27

Second release candidate of 1.0.0 (CONTRACT revision 6). The API can still change before 1.0.0.

### Added

- Regions: `PayriffRegion` (`.az`, the default, and `.sa`) and `PayriffConfig.region`, next to `environment`. Region `sa` (Saudi Arabia, GCC Pay) calls `https://api.gccpay.sa`. It has no sandbox: with `environment: .sandbox` card payments go to production and charge real cards, and `configure` logs a warning (with `enableLogging`). Every Client API call and the 3-D Secure callback check use the region's host; nothing else changes between regions.
- `PayriffConfig.apiBaseURL`: the API base URL of the configuration's region and environment. `PayriffConfig`'s `description`, `debugDescription` and mirror include the region, and so does the `Configured Payriff` log line.
- Example app: `PAYRIFF_REGION` (`az` or `sa`) next to `PAYRIFF_ENVIRONMENT` in `Example/Config/Example.xcconfig` and the `Secrets.example.xcconfig` template, passed to `PayriffConfig.region`.

### Removed

- `PayriffEnvironment.apiBaseURL`: the host now depends on the region too. Use `PayriffConfig.apiBaseURL`.

### Security

- Certificate pinning covers `api.gccpay.sa`, which serves a Google Trust Services chain (GTS Root R1, already pinned). GTS Root R4 is pinned as a backup for Google's ECDSA chains.
- Logs keep the path of `api.gccpay.sa` URLs, shortened like those of `api.payriff.com`; look-alike hosts still log as `scheme://host` only.

## [1.0.0-rc.1] - 2026-10-24

Release candidate of 1.0.0 for the security review. The API can still change before 1.0.0.


- First release.

### Added

- Card-only SDK (CONTRACT revision 5): your server creates the order with its secret key and hands the app `orderId` and `clientSecret`; the app pays it with the publishable key. The SDK never creates orders and never uses a secret key.
- `PayriffPaymentView` (UIKit) and `PayriffPaymentScreen` (SwiftUI): the ready-made card payment screen, like the card part of Payriff's hosted payment page (pay.payriff.com). It reads the order with `retrieveOrder` when it appears and shows the card form, a Pay button with the amount ("Pay 1.02 AZN"), the Mastercard and Visa badges, the secure line with a lock drawn in code, and a "Powered by Payriff" footer whose logo has a light wordmark in dark mode. Pay stays disabled while the order loads, while the form is incomplete and while paying, and when the order cannot be paid by card or did not load (a line under the button says why). Pay runs `confirmCardPayment` and passes the result of each attempt to `onResult`, which also gets a fatal error once; a failure that is not fatal keeps the order payable. The view pads the safe area, makes room for the keyboard and works as a page, in a bottom sheet and in a popup. A bottom sheet can be as tall as the view: `fittingHeight(forWidth:)` gives the height the view needs at a width, without the safe area, for a custom sheet detent; `onFittingHeightChange` (UIKit) and `PayriffPaymentScreen.onFittingHeightChange(_:)` (SwiftUI, for `.presentationDetents([.height(_:)])`) report it whenever it changes. The view still scrolls with the keyboard up.
- The payment view's line for an order that loaded but cannot be paid by card is localized (`view.notPayable`): "This order cannot be paid by card" in Azerbaijani, English and Russian.
- `PayriffPaymentViewStyle`: the background, the padding, the Pay button's colour, text style, height and corner radius, the secondary text colour, `showBadges`, `showSecureNote`, `showPoweredBy` and the card form's `formStyle`, and two texts: `payButtonLabel` replaces the word "Pay" (the amount and the currency still follow it) and `secureNoteText` replaces "Proceed securely by PCI DSS". The defaults reproduce the hosted payment page in light and dark mode.
- `Payriff.configure(_:)` with `PayriffConfig`: `publishableKey`, `environment` (production or sandbox), `language`, `enableLogging` and `allowCompromisedDevices`. `configure` never throws; a missing or invalid publishable key is logged as a warning and makes every later call fail with `INVALID_CONFIG`. Every call before `configure` fails with `NOT_CONFIGURED`.
- Native card form: `PayriffCardForm` (UIKit) and `PayriffCardFormView` (SwiftUI) with number, expiry, CVV and the cardholder name (shown by default, as on Payriff's hosted payment page; `showsHolder: false` hides it and the name is sent as `Unknown`); Visa and Mastercard with at most 16 digits; the brand's mark on a 36×24 white badge (a neutral outline before the brand is known, a 150 ms cross-fade, VoiceOver labels); validation and formatting exactly as Payriff.js; an upper-case cardholder name with the locale-independent mapping; light and dark mode, Dynamic Type and VoiceOver; Azerbaijani, English and Russian texts.
- `PayriffCardFormStyle` and `PayriffCardFormLayout`: by default the card form looks like the card form of Payriff's hosted payment page (`grouped`: "Card holder", then one "Card information" box with the number and the brand mark on top and expiry | CVC below, one error line per section, red outline on errors and Payriff's brand colour on focus, the hosted page's placeholders); every font, colour, size, spacing, title and the layout (`grouped` or `stacked`) can be changed with `PayriffCardForm(style:)`, `form.style` or `PayriffCardFormView(_:style:)`.
- Input security: numeric keyboards, no autocorrection or suggestions, AutoFill for number, expiry and name only, a masked CVV, no copy, cut or drag of the number and CVV, and values cleared after every result except a non-fatal failure.
- `Payriff.confirmCardPayment(_:orderId:clientSecret:from:)` (`async` and completion handler): loads the order (it must be payable by card), encrypts the card on the device (AES-256-GCM with fresh key material per attempt, the key wrapped with Payriff's pinned RSA-OAEP-SHA256 key), sends it once with an idempotency key, runs the next action (3-D Secure challenge or redirect in a sheet, the 3DS method in hidden web views, waits) and polls the status every 2.5 s for up to 120 s.
- `Payriff.retrieveOrder(orderId:clientSecret:)` returns a `PayriffClientOrder` (amount, currency, description, merchant name, status, language, payment methods, `isPayableByCard`).
- The Client API client: `X-Public-Key`, `X-Client-Secret` and `X-Client-App-Id` (the bundle id) on every request, never `Authorization`; redirects are never followed; 429 is retried after 1, 2 and 4 s and a network error on `/pay` once, with the same idempotency key and bytes; order ids are sent as one percent-encoded path segment; response bodies larger than 1 MB are never buffered.
- Certificate pinning (CONTRACT §16.15): every Client API call (order, pay, 3-D Secure step, status) to `api.payriff.com` and `sb-api.payriff.com` keeps iOS's TLS validation (chain, expiry, host name) and also requires a pinned Payriff CA key in the validated chain: the SubjectPublicKeyInfo SHA-256 of the current Sectigo intermediate and roots, or of a backup root of another major CA. A refused certificate is a `NETWORK_ERROR` that is not retryable ("Payriff's server certificate could not be verified."): nothing is sent and `/pay` is not retried. No setting turns pinning off. The 3-D Secure pages are not pinned.
- Device integrity (CONTRACT §16.16): card payments are refused on a jailbroken device (jailbreak files, a write outside the sandbox), when a hooking library such as Substrate, libhooker, ElleKit or Frida is loaded or a frida-server listens, and, in App Store and TestFlight builds, when a debugger is attached or `DYLD_INSERT_LIBRARIES` is set. The device is checked when the payment view appears, when `confirmCardPayment` starts and right before the card is encrypted; a refused payment fails with the new error code `DEVICE_COMPROMISED` and nothing is sent. The payment view then says "Card payments aren't available on this device for security reasons" (`view.deviceNotSupported`, in Azerbaijani, English and Russian), keeps Pay disabled, does not read the order and passes `DEVICE_COMPROMISED` to `onResult` once. `retrieveOrder` is never blocked, `Payriff.isDeviceCompromised` lets the app decide early, and nothing is checked on the simulator or on a Mac. `PayriffConfig.allowCompromisedDevices` (default `false`) lets payments run on jailbroken test devices during development and only logs a warning that names the signals. It works only in debug builds (the `DEBUG` condition the SDK is compiled with): any other build ignores it, refuses a compromised device as with `false` and logs a warning that the setting is ignored outside debug builds, so it can never reach production.
- The 3-D Secure sheet reads as part of the app: a page sheet with a grabber, the localized title only, a close button (Liquid Glass on iOS 26 and later, disabled while the status is checked), a native loader instead of a progress bar, bank pages inset 16 pt from the sides and 12 pt from the top and bottom on a white backdrop, no zoom, rubber-band scrolling, link previews or swipe navigation, and no injected JavaScript. Closing it asks for confirmation and checks the status once: a final status maps as usual, anything else is `pending(notFinal)`. The result is delivered exactly once, also when the host app dismisses the sheet or its scene is disconnected.
- The 3-D Secure close confirmation asks "Close this window?", says that the payment isn't finished and that its status will be checked, and offers "Close" and "Continue payment". Closing never cancels the order; the SDK checks its status once.
- Screen protection: opaque covers hide the card form and the 3-D Secure sheet while the app is inactive.
- 3-D Secure website data stays with the payment: the 3-D Secure sheet and the hidden 3-D Secure Method web views of one payment share one `WKWebsiteDataStore.nonPersistent()`, and every payment gets a new one. Nothing reaches the app's default website data store or the disk.
- `PayriffResult` (`success`, `declined`, `cancelled`, `pending`, `failed`) with `PayriffPayment` and `PayriffError` (stable codes, including `DEVICE_COMPROMISED`, `isFatal`, the invalid `fields` of `VALIDATION_FAILED`); results serialize to the JSON shared by every Payriff SDK (`Encodable` and `result.jsonObject`).
- `PayriffLogger.onLog` with `PayriffLogEntry.formatted`; no card data, keys, client secret, ciphertext or 3-D Secure values are ever logged, and unified-log lines are private in release builds. URLs, in every entry and in the bodies of the request and response details, never show their user info, query or fragment; only Payriff's API hosts show the path, with every segment of 16 or more characters shortened to its first and last 4 (`/api/v3/client/orders/7c9e…0ae7/pay`), any other host (bank and 3-D Secure pages) shows as `scheme://host[:port]`, and other schemes as `<scheme>:…`. Debug builds also log every API request and response as redacted, pretty-printed JSON; release builds never do.
- A README section "Fulfil on your server", a privacy manifest, Swift Package Manager support and a podspec (the pod is not on CocoaPods trunk yet).
- Example app: one screen with an "Order from your backend" section (orderId and clientSecret fields, and Paste for the `{"orderId", "clientSecret"}` JSON your server returns or the two values separated by white space), and Pay in page, Pay in bottom sheet and Pay in popup, which show `PayriffPaymentScreen` in each container (the bottom sheet is as tall as the view); the outcome opens in a result sheet. Debug builds write the SDK log to `Documents/payriff-sdk.log`. The example holds no secret key and never creates orders.
