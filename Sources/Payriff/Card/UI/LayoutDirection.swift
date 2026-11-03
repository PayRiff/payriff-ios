#if canImport(UIKit)
import UIKit

extension UIView {
    /// Lays this view and the SDK's views in it out right to left (`.forceRightToLeft`), whatever
    /// the host's direction, or lets them follow the host again (`.unspecified`), as Arabic needs
    /// (CONTRACT §19.3). A view's direction does not pass to its subviews by itself.
    ///
    /// The card number, the expiry and the CVC keep their left-to-right direction (CONTRACT §18.7).
    /// Controls get the direction but are not entered, so their own parts stay as UIKit lays them
    /// out, and Apple's Apple Pay button is left alone.
    func applyLayoutDirection(_ attribute: UISemanticContentAttribute) {
        if let field = self as? CardTextField, field.isAlwaysLeftToRight { return }
        #if canImport(PassKit)
        if self is ApplePayButtonHost { return }
        #endif
        semanticContentAttribute = attribute
        guard !(self is UIControl) else { return }
        for subview in subviews { subview.applyLayoutDirection(attribute) }
    }
}
#endif
