import Foundation

/// The entry point of the Payriff SDK.
///
/// Your server creates the order with its secret key and gives the app the order's `orderId`
/// and `clientSecret`. The app shows ``PayriffCardForm`` and pays the order with the publishable
/// key:
///
/// ```swift
/// Payriff.configure(PayriffConfig(publishableKey: "pr_pk_live_…", environment: .production))
///
/// let result = await Payriff.confirmCardPayment(form, orderId: orderId, clientSecret: clientSecret)
/// ```
///
/// With ``PayriffConfig/applePay`` set, ``PayriffPaymentView`` also offers Apple Pay, and
/// ``PayriffApplePayButton`` is the Apple Pay button alone.
///
/// All members run on the main actor.
@MainActor
public enum Payriff {
    /// The SDK version.
    public static let version = "1.0.0-rc.3"

    /// The configuration set by ``configure(_:)``.
    static private(set) var configuration: PayriffConfig?

    /// Replaceable services; tests swap the transport, the clock and the device checks.
    static var services = Services.live

    /// Services the SDK depends on.
    struct Services: Sendable {
        /// The Client API transport. The live one pins Payriff's certificates (CONTRACT §16.15);
        /// a test transport replaces it whole.
        var transport: any PayriffHTTPTransport
        var clock: any PaymentClock
        var deviceLanguage: @Sendable () -> PayriffLanguage
        /// The app identity sent as `X-Client-App-Id` (CONTRACT §16.2): the bundle id, or `nil`
        /// to omit the header.
        var clientAppId: @Sendable () -> String?
        /// Whether this is a debug build: the `DEBUG` compilation condition of this module, which
        /// follows the app's build configuration for Swift Package Manager and CocoaPods. Release
        /// builds never log request and response details (§11, ``HTTPLog``) and ignore
        /// ``PayriffConfig/allowCompromisedDevices`` (§16.16, ``DeviceIntegrityPolicy``); tests
        /// switch this to exercise both.
        var isDebugBuild: Bool
        /// The device integrity signals that match now (CONTRACT §16.16, ``DeviceIntegrity``).
        var deviceSignals: @Sendable () -> [DeviceIntegritySignal]
        /// Apple Pay on this device (CONTRACT §17.3, §17.6): PassKit; tests use fakes.
        var applePay: any ApplePayPlatform
        /// The app's display name, the last choice for the merchant name of the Apple Pay sheet
        /// (CONTRACT §17.4).
        var appName: @Sendable () -> String?

        static let live = Services(
            transport: URLSessionTransport.shared,
            clock: SystemPaymentClock(),
            deviceLanguage: { PayriffLanguage.device },
            clientAppId: { ClientAppID.current },
            isDebugBuild: compiledForDebug,
            deviceSignals: { DeviceIntegrity.shared.signals() },
            applePay: PassKitApplePay(),
            appName: { AppDisplayName.current }
        )

        private static var compiledForDebug: Bool {
            #if DEBUG
            return true
            #else
            return false
            #endif
        }
    }

    /// Configures the SDK. Call it once at app launch; calling it again replaces the
    /// configuration for later calls only.
    ///
    /// `configure` never throws. The publishable key is trimmed. A missing key, or one that does
    /// not start with `pr_pk_live_` (a secret key is always refused), is logged as a warning
    /// (`Invalid configuration: …`), and every later call fails with `INVALID_CONFIG`:
    /// ``confirmCardPayment(_:orderId:clientSecret:from:)`` returns ``PayriffResult/failed(_:)``
    /// and ``retrieveOrder(orderId:clientSecret:)`` throws. Outside debug builds,
    /// ``PayriffConfig/allowCompromisedDevices`` is ignored, and a warning says so. Region
    /// ``PayriffRegion/sa`` with ``PayriffEnvironment/sandbox`` logs a warning that payments go to
    /// production, because there is no Saudi sandbox.
    ///
    /// An invalid ``PayriffConfig/applePay`` does not make the configuration invalid: a warning
    /// (`Invalid Apple Pay configuration: …`) says why, Apple Pay stays off, and card payments work
    /// as usual.
    ///
    /// - Parameter config: The configuration.
    public static func configure(_ config: PayriffConfig) {
        configuration = config
        PayriffLogger.isEnabled = config.enableLogging
        Log.info("Configured Payriff \(version): environment=\(config.environment.rawValue) region=\(config.region.rawValue) publishableKey=\(ResponseParser.nonBlank(config.publishableKey) == nil ? "none" : "set") language=\(config.language?.rawValue ?? "device") applePay=\(config.applePay?.describedValue ?? "none")")
        if case .failure(let problem) = ClientCredentials.publishableKey(config.publishableKey) {
            Log.warning("Invalid configuration: \(problem.message)")
        }
        if case .failure(let problem)? = config.applePay?.validatedMerchantIdentifier {
            Log.warning("Invalid Apple Pay configuration: \(problem.reason)")
        }
        if let warning = ClientAPIHost.sandboxWarning(region: config.region, environment: config.environment) {
            Log.warning(warning)
        }
        if config.allowCompromisedDevices, !services.isDebugBuild {
            Log.warning(DeviceIntegrityPolicy.ignoredOptOutWarning)
        }
    }

    /// The configuration set by ``configure(_:)``, or `NOT_CONFIGURED` when `configure` was
    /// never called.
    static func currentConfiguration() -> Result<PayriffConfig, PayriffError> {
        guard let configuration else { return .failure(.notConfigured()) }
        return .success(configuration)
    }

    /// Resets the SDK state. Used by tests.
    static func reset() {
        configuration = nil
        activeCardFlow = nil
        activeApplePayPayment = nil
        services = .live
        PayriffLogger.isEnabled = false
    }
}
