#if canImport(UIKit) && canImport(WebKit)
import Foundation
import Testing
import UIKit
import WebKit
@testable import Payriff

/// The design-system options of CONTRACT §18 and the Arabic and mada parts of §19 in the UIKit
/// views: corner smoothing, the disabled Pay button, the badges, the brand mark, the texts and the
/// layout direction. The defaults keep the earlier look.
@MainActor
@Suite("Design-system options (UIKit)", .serialized)
struct DesignSystemUITests {
    // MARK: - Helpers

    /// `color` as `0xRRGGBB` in the light or dark appearance.
    private func rgb(_ color: UIColor?, _ appearance: UIUserInterfaceStyle = .light) -> UInt32? {
        guard let color else { return nil }
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard color.resolvedColor(with: UITraitCollection(userInterfaceStyle: appearance)).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return UInt32((red * 255).rounded()) << 16 | UInt32((green * 255).rounded()) << 8 | UInt32((blue * 255).rounded())
    }

    private func rgb(_ color: CGColor?) -> UInt32? {
        color.flatMap { rgb(UIColor(cgColor: $0)) }
    }

    /// Lays `view` out at `width` with its own height.
    private func layOut(_ view: UIView, width: CGFloat = 390) {
        let height = view.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        view.frame = CGRect(x: 0, y: 0, width: width, height: max(height, 1))
        view.layoutIfNeeded()
    }

    private func paymentView(style: PayriffPaymentViewStyle = PayriffPaymentViewStyle(), language: PayriffLanguage = .en) -> PayriffPaymentView {
        let view = PayriffPaymentView(orderId: "o1", clientSecret: "pr_cs_test", language: language, style: style)
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 900)
        view.layoutIfNeeded()
        return view
    }

    private func frame(_ view: UIView, in container: UIView) -> CGRect {
        view.convert(view.bounds, to: container)
    }

    /// The RGBA bytes of `image`'s pixel at `point` (in pixels), drawn at its own size.
    private func pixel(_ image: UIImage, at point: CGPoint) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8)? {
        guard let cgImage = image.cgImage else { return nil }
        var data = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = data.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(
                data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(cgImage, in: CGRect(x: -point.x, y: point.y - CGFloat(cgImage.height) + 1, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height)))
            return true
        }
        return drawn ? (data[0], data[1], data[2], data[3]) : nil
    }

    // MARK: - Corner smoothing (CONTRACT §18.2)

    @Test("Smoothing 0, the default: rc.3's look, the layers' own corners and borders, continuous for the boxes and the Pay button, no masks")
    func defaultCorners() throws {
        let view = paymentView()
        let card = try #require(view.form.sectionView(containing: .number))
        let holder = try #require(view.form.sectionView(containing: .holder))
        for box in [card.box, holder.box] {
            #expect(box.layer.cornerRadius == 12)
            #expect(box.layer.cornerCurve == .continuous, "as in rc.3")
            #expect(box.layer.borderWidth == 1)
            #expect(box.layer.mask == nil)
            #expect(box.shape.borderLayer == nil)
        }
        #expect(view.payButton.layer.cornerRadius == 16)
        #expect(view.payButton.layer.cornerCurve == .continuous, "as in rc.3")
        #expect(view.payButton.layer.mask == nil)
        #expect(PayriffCardForm(language: .en).sectionViews.allSatisfy { $0.box.layer.cornerCurve == .continuous }, "a form of its own too")
        for badge in view.badgeViews {
            #expect(badge.layer.cornerRadius == 4 && badge.layer.borderWidth == 1)
            #expect(badge.layer.cornerCurve == .circular)
            #expect(badge.layer.mask == nil)
        }
        #expect(view.form.brandMarkView?.cornerSmoothing == 0)
        #expect(PayriffPaymentViewStyle().cornerSmoothing == 0 && PayriffCardFormStyle().cornerSmoothing == nil)
    }

    @Test("Smoothing above 0: every rounded rectangle is the smoothed path, as a mask and an inset border; the form inherits the view's value")
    func smoothedCorners() throws {
        var style = PayriffPaymentViewStyle()
        style.cornerSmoothing = 0.6
        let view = paymentView(style: style)
        let card = try #require(view.form.sectionView(containing: .number))
        let holder = try #require(view.form.sectionView(containing: .holder))
        for box in [card.box, holder.box] {
            let size = box.bounds.size
            #expect(size.width > 0 && size.height > 0)
            #expect(box.layer.cornerRadius == 0 && box.layer.borderWidth == 0)
            let mask = try #require(box.layer.mask as? CAShapeLayer)
            #expect(mask === box.shape.maskLayer)
            #expect(mask.path == CornerSmoothing.path(in: CGRect(origin: .zero, size: size), radius: 12, smoothing: 0.6))
            let border = try #require(box.shape.borderLayer)
            #expect(border.path == CornerSmoothing.borderPath(in: CGRect(origin: .zero, size: size), radius: 12, smoothing: 0.6, lineWidth: 1))
            #expect(border.lineWidth == 1 && border.fillColor == nil)
            #expect(rgb(border.strokeColor) == 0xECEEF0)
            #expect(border.superlayer === box.layer && border.zPosition > 0, "above the rows")
        }
        let button = view.payButton
        let buttonMask = try #require(button.layer.mask as? CAShapeLayer)
        #expect(buttonMask.path == CornerSmoothing.path(in: CGRect(origin: .zero, size: button.bounds.size), radius: 16, smoothing: 0.6))
        #expect(button.shape.borderLayer == nil, "the Pay button has no border")
        for badge in view.badgeViews {
            let mask = try #require(badge.layer.mask as? CAShapeLayer)
            #expect(mask.path == CornerSmoothing.path(in: CGRect(origin: .zero, size: badge.asset.size), radius: 4, smoothing: 0.6))
            let border = try #require(badge.shape.borderLayer)
            #expect(border.path == CornerSmoothing.borderPath(in: CGRect(origin: .zero, size: badge.asset.size), radius: 4, smoothing: 0.6, lineWidth: 1))
        }
        #expect(view.form.brandMarkView?.cornerSmoothing == 0.6)

        // A new size follows: the outline is drawn for the box's new bounds.
        let card2 = card.box
        card2.frame.size.width -= 40
        card2.layoutIfNeeded()
        #expect((card2.layer.mask as? CAShapeLayer)?.path == CornerSmoothing.path(in: CGRect(origin: .zero, size: card2.bounds.size), radius: 12, smoothing: 0.6))

        // The form's own value wins; back to 0 the layers draw the corners again.
        view.style.formStyle.cornerSmoothing = 0
        view.layoutIfNeeded()
        #expect(card.box.layer.mask == nil && card.box.layer.cornerRadius == 12 && card.box.layer.borderWidth == 1)
        #expect(card.box.layer.cornerCurve == .continuous)
        #expect(card.box.shape.borderLayer == nil)
        #expect(view.payButton.layer.mask != nil, "the view keeps its smoothing")
        view.style = PayriffPaymentViewStyle()
        view.layoutIfNeeded()
        #expect(view.payButton.layer.mask == nil && view.payButton.layer.cornerRadius == 16)
        #expect(view.payButton.layer.cornerCurve == .continuous)
        #expect(view.badgeViews.allSatisfy { $0.layer.mask == nil && $0.shape.borderLayer == nil })
    }

    @Test("A card form of its own: its style's smoothing, else 0; values outside 0…1 are clamped")
    func standaloneFormSmoothing() throws {
        let plain = PayriffCardForm(language: .en)
        layOut(plain)
        #expect(plain.effectiveCornerSmoothing == 0)
        #expect(plain.sectionViews.allSatisfy { $0.box.layer.mask == nil })
        let smooth = PayriffCardForm(language: .en, style: PayriffCardFormStyle(cornerSmoothing: 1.5))
        layOut(smooth)
        #expect(smooth.effectiveCornerSmoothing == 1)
        for section in smooth.sectionViews {
            let mask = try #require(section.box.layer.mask as? CAShapeLayer)
            #expect(mask.path == CornerSmoothing.path(in: CGRect(origin: .zero, size: section.box.bounds.size), radius: 12, smoothing: 1))
        }
        #expect(smooth.brandMarkView?.cornerSmoothing == 1)
    }

    // MARK: - Disabled Pay button (CONTRACT §18.3)

    @Test("Without disabled colours the disabled Pay button is the enabled one at 50%; with either, it is drawn at full opacity")
    func disabledColors() {
        let button = PaymentViewPayButton()
        let white = PayriffPaymentViewStyle.Defaults.buttonText
        button.apply(PayriffPaymentViewStyle())
        button.isEnabled = false
        #expect(button.alpha == 0.5 && !button.showsDisabledColors)
        #expect(rgb(button.backgroundColor) == 0x4DBDC6)
        button.isEnabled = true
        #expect(button.alpha == 1)
        button.isHighlighted = true
        #expect(abs(button.alpha - 0.8) < 0.001, "the layer keeps it as a Float")
        button.isHighlighted = false

        let grey = UIColor(red: 0.85, green: 0.86, blue: 0.88, alpha: 1)
        let ink = UIColor(red: 0.4, green: 0.4, blue: 0.45, alpha: 1)
        var fillOnly = PayriffPaymentViewStyle()
        fillOnly.buttonDisabledColor = grey
        button.apply(fillOnly)
        #expect(button.alpha == 1 && button.backgroundColor == PayriffPaymentViewStyle.Defaults.button, "enabled: the usual colours")
        button.isEnabled = false
        #expect(button.showsDisabledColors && button.alpha == 1)
        #expect(button.backgroundColor == grey)
        #expect(button.titleLabel.textColor == white, "the enabled text colour")

        var textOnly = PayriffPaymentViewStyle()
        textOnly.buttonDisabledTextColor = ink
        button.apply(textOnly)
        #expect(button.alpha == 1)
        #expect(button.backgroundColor == PayriffPaymentViewStyle.Defaults.button, "buttonColor stands in for the fill")
        #expect(button.titleLabel.textColor == ink)

        var both = PayriffPaymentViewStyle()
        both.buttonDisabledColor = grey
        both.buttonDisabledTextColor = ink
        both.buttonTextStyle.color = .black
        button.apply(both)
        button.isBusy = true
        #expect(button.alpha == 1 && button.backgroundColor == grey)
        #expect(button.spinner.color == ink, "the spinner while paying takes the disabled text colour")
        button.isBusy = false
        button.isEnabled = true
        #expect(button.backgroundColor == PayriffPaymentViewStyle.Defaults.button && button.titleLabel.textColor == .black)

        // The view's Pay button while the order loads.
        let view = paymentView(style: both)
        #expect(!view.payButton.isEnabled)
        #expect(view.payButton.alpha == 1 && view.payButton.backgroundColor == grey)
        #expect(paymentView().payButton.alpha == 0.5, "the default look")
    }

    // MARK: - Badges and the brand mark (CONTRACT §18.4)

    @Test("The badge row: the frameless marks inside frames drawn in code, 1 point, radius 4, #ECEEF0, transparent")
    func badges() throws {
        let view = paymentView()
        #expect(view.badgeViews.map(\.asset) == [.mastercard, .visa])
        #expect(view.badgesRow.arrangedSubviews == view.badgeViews)
        for badge in view.badgeViews {
            #expect(badge.bounds.size == badge.asset.size)
            #expect(badge.imageView.frame == badge.bounds)
            #expect(badge.imageView.image?.pngData() == badge.asset.image?.pngData())
            #expect(rgb(badge.layer.borderColor) == 0xECEEF0)
            #expect(badge.backgroundColor == .clear)
            #expect(badge.isAccessibilityElement && badge.accessibilityLabel == badge.asset.accessibilityLabel)
        }
        #expect(view.badgeViews.map(\.accessibilityLabel) == ["Mastercard", "Visa"])
        #expect(PaymentViewAsset.mastercard.name == "mastercard-mark" && PaymentViewAsset.visa.name == "visa-mark")
        // The marks have no frame of their own: the frame's pixels are transparent in the image.
        for asset in [PaymentViewAsset.visa, .mastercard] {
            let image = try #require(asset.image)
            let scale = image.scale
            let top = try #require(pixel(image, at: CGPoint(x: (asset.size.width / 2).rounded() * scale, y: 0)))
            #expect(top.a == 0, "\(asset): no frame in the image")
        }
        // Drawn by the layer: the top edge in the frame colour, the corner outside the rounding.
        let visa = try #require(view.badgeViews.last)
        let renderer = UIGraphicsImageRenderer(size: visa.bounds.size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
        let drawn = renderer.image { context in visa.layer.render(in: context.cgContext) }
        let edge = try #require(pixel(drawn, at: CGPoint(x: 21, y: 0)))
        #expect(edge.a == 255 && abs(Int(edge.r) - 0xEC) <= 2 && abs(Int(edge.g) - 0xEE) <= 2 && abs(Int(edge.b) - 0xF0) <= 2, "\(edge)")
        let corner = try #require(pixel(drawn, at: .zero))
        #expect(corner.a < 128, "the corner is rounded")
    }

    @Test("badgeBorderColor colours the badges and, in the view, the brand mark; brandMarkBorderColor wins for the brand mark")
    func borderColors() {
        let teal = UIColor(red: 0.1, green: 0.5, blue: 0.5, alpha: 1)
        let plum = UIColor(red: 0.5, green: 0.1, blue: 0.4, alpha: 1)
        let plain = paymentView()
        #expect(rgb(plain.form.brandMarkView?.borderColor) == 0xD1D1D6, "#D1D1D6 by default")
        var style = PayriffPaymentViewStyle()
        style.badgeBorderColor = teal
        let view = paymentView(style: style)
        #expect(view.badgeViews.allSatisfy { $0.layer.borderColor == teal.cgColor })
        #expect(view.form.brandMarkView?.borderColor == teal, "the brand mark inside the view")
        view.style.formStyle.brandMarkBorderColor = plum
        #expect(view.form.brandMarkView?.borderColor == plum)
        #expect(view.badgeViews.allSatisfy { $0.layer.borderColor == teal.cgColor })

        let form = PayriffCardForm(language: .en, style: PayriffCardFormStyle(brandMarkBorderColor: plum))
        #expect(form.brandMarkView?.borderColor == plum)
        #expect(rgb(PayriffCardForm(language: .en).brandMarkView?.borderColor) == 0xD1D1D6)
        #expect(PayriffPaymentViewStyle().badgeBorderColor == nil && PayriffCardFormStyle().brandMarkBorderColor == nil)
    }

    @Test("mada: its mark after the whole BIN, in the usual badge, read as 'mada'; drawn in light and dark mode")
    func madaMark() throws {
        let form = PayriffCardForm(language: .en)
        let number = try #require(form.textField(for: .number))
        let mark = try #require(form.brandMarkView)
        for digit in "40302" {
            let length = (number.text ?? "").utf16.count
            _ = form.textField(number, shouldChangeCharactersIn: NSRange(location: length, length: 0), replacementString: String(digit))
        }
        #expect(mark.visibleMark == .visa, "Visa until the BIN is whole")
        _ = form.textField(number, shouldChangeCharactersIn: NSRange(location: (number.text ?? "").utf16.count, length: 0), replacementString: "4")
        #expect(mark.visibleMark == .mada)
        #expect(form.brand == .mada)
        #expect(mark.accessibilityLabel == "mada" && mark.isAccessibilityElement)

        let standalone = CardBrandMarkView(frame: CGRect(origin: .zero, size: CardBrandMark.badgeSize))
        standalone.layoutIfNeeded()
        standalone.brand = .mada
        standalone.cornerSmoothing = 0.6
        standalone.borderColor = .systemTeal
        for style in [UIUserInterfaceStyle.light, .dark] {
            standalone.overrideUserInterfaceStyle = style
            for layer in standalone.layer.sublayers ?? [] {
                #expect(layer.bounds.size == CardBrandMark.badgeSize)
                layer.setNeedsDisplay()
                layer.displayIfNeeded()
            }
        }
        #expect(standalone.visibleMark == .mada)
    }

    // MARK: - Texts (CONTRACT §18.1, §18.6)

    @Test("The view's strings: every text of the view and its form; the style's texts still win; a footer without Payriff gets the logo after it")
    func viewStrings() throws {
        let view = paymentView()
        view.strings = PayriffStrings(
            holderLabel: "Kart sahibi",
            cardInformationLabel: "Kart bilgileri",
            numberAccessibilityLabel: "Kart numarası",
            holderPlaceholder: "Ad Soyad",
            numberPlaceholder: "0000 0000 0000 0000",
            pay: "Öde",
            secureNote: "Güvenli ödeme",
            poweredBy: "Güvenli altyapı"
        )
        #expect(view.form.sectionViews.map(\.titleLabel.text) == ["Kart sahibi", "Kart bilgileri"])
        #expect(view.form.textField(for: .number)?.accessibilityLabel == "Kart numarası")
        #expect(view.form.textField(for: .holder)?.placeholder == "Ad Soyad")
        #expect(view.form.textField(for: .number)?.placeholder == "0000 0000 0000 0000")
        #expect(view.payButton.title == "Öde")
        #expect(view.secureLabel.text == "Güvenli ödeme")
        let footer = try #require(view.poweredByLabel.attributedText)
        #expect(footer.string.hasPrefix("Güvenli altyapı "), "the text, a space, then the logo")
        var hasLogo = false
        footer.enumerateAttribute(.attachment, in: NSRange(location: 0, length: footer.length)) { value, range, _ in
            if value is NSTextAttachment {
                hasLogo = true
                #expect(range.location == ("Güvenli altyapı " as NSString).length)
            }
        }
        #expect(hasLogo)

        // The style's texts win.
        view.style.payButtonLabel = "Satın al"
        #expect(view.payButton.title == "Satın al")
        view.style.payButtonTitle = "Ödə €12"
        #expect(view.payButton.title == "Ödə €12" && view.payButton.accessibilityLabel == "Ödə €12")
        view.style.secureNoteText = "Şifreli"
        #expect(view.secureLabel.text == "Şifreli")
        view.language = .ru
        #expect(view.payButton.title == "Ödə €12", "in every language")

        // The form style's titles win too.
        view.style.formStyle.holderLabel = "İsim"
        #expect(view.form.sectionViews.first?.titleLabel.text == "İsim")
        view.strings = PayriffStrings()
        view.style = PayriffPaymentViewStyle()
        #expect(view.payButton.title == "Оплатить")
        #expect(view.form.sectionViews.map(\.titleLabel.text) == ["Владелец карты", "Информация о карте"])
    }

    @Test("The 3-D Secure sheet takes your texts; its page-load error takes pageLoadError, else errorMessages[NETWORK_ERROR]")
    func sheetStrings() throws {
        let strings = PayriffStrings(
            sheetTitle: "Ödeme",
            verifying: "Kontrol ediliyor…",
            close: "Kapat",
            retry: "Tekrar dene",
            pageLoadError: "Sayfa yüklenemedi"
        )
        let sheet = PaymentSheet(language: .en, strings: strings, websiteDataStore: .nonPersistent())
        let page = sheet.rootPage
        page.loadViewIfNeeded()
        #expect(page.titleView.title == "Ödeme")
        #expect(page.closeButton.accessibilityLabel == "Kapat")
        sheet.showVerifying()
        #expect((page.overlay as? ProgressOverlayView)?.message == "Kontrol ediliyor…")
        sheet.showPageLoadError()
        let error = try #require(page.overlay as? ErrorOverlayView)
        let labels = error.stack.arrangedSubviews.compactMap { ($0 as? UILabel)?.text }
        #expect(labels == ["Sayfa yüklenemedi"])
        let buttons = error.stack.arrangedSubviews.compactMap { ($0 as? UIButton)?.configuration?.title }
        #expect(buttons == ["Tekrar dene", "Kapat"])
        #expect(strings.closeConfirmContinue == nil && sheet.strings[.cancelConfirmNo] == "Continue payment", "the rest stays built in")

        /// The text of `sheet`'s page-load error.
        func pageLoadError(_ strings: PayriffStrings) throws -> [String] {
            let sheet = PaymentSheet(language: .en, strings: strings, websiteDataStore: .nonPersistent())
            sheet.rootPage.loadViewIfNeeded()
            sheet.showPageLoadError()
            let overlay = try #require(sheet.rootPage.overlay as? ErrorOverlayView)
            return overlay.stack.arrangedSubviews.compactMap { ($0 as? UILabel)?.text }
        }
        var both = strings
        both.errorMessages[.networkError] = "İnternet yok"
        #expect(try pageLoadError(both) == ["Sayfa yüklenemedi"], "the line's own text first")
        #expect(try pageLoadError(PayriffStrings(errorMessages: [.networkError: "İnternet yok"])) == ["İnternet yok"], "then NETWORK_ERROR's")
        #expect(try pageLoadError(PayriffStrings(pageLoadError: " ", errorMessages: [.networkError: "İnternet yok"])) == ["İnternet yok"], "a blank text counts as none")
        #expect(try pageLoadError(PayriffStrings()) == ["The page couldn't be loaded. Check your internet connection."], "then the built-in text")

        // The presenter hands its texts to the sheet it makes.
        let presenter = CardFlowPresenter(anchor: nil, presenter: nil, language: .az, strings: PayriffStrings(sheetTitle: "Ödeme"), opener: NoOpener())
        #expect(presenter.makeThreeDSSheet().strings[.title] == "Ödeme")
        #expect(CardFlowPresenter(anchor: nil, presenter: nil, language: .az, opener: NoOpener()).makeThreeDSSheet().strings[.title] == "Ödəniş")
    }

    // MARK: - Layout direction (CONTRACT §18.7, §19.3)

    /// The form in a container whose layout is right to left, as in a right-to-left app, laid out.
    @available(iOS 17.0, *)
    private func rightToLeftForm(_ form: PayriffCardForm) -> UIView {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        container.traitOverrides.layoutDirection = .rightToLeft
        container.addSubview(form)
        container.updateTraitsIfNeeded()
        form.updateTraitsIfNeeded()
        #expect(form.traitCollection.layoutDirection == .rightToLeft, "the host's direction reaches the form")
        let height = form.systemLayoutSizeFitting(
            CGSize(width: 390, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        form.frame = CGRect(x: 0, y: 0, width: 390, height: height)
        container.layoutIfNeeded()
        return container
    }

    /// Checks the mirrored form: the brand mark on the left, the expiry right of the CVC, titles
    /// and errors leading, the number, expiry and CVC left to right.
    private func expectMirrored(_ form: PayriffCardForm, in container: UIView, _ comment: Comment) throws {
        let card = try #require(form.sectionView(containing: .number))
        let box = frame(card.box, in: container)
        let number = try #require(form.textField(for: .number) as? CardTextField)
        let expiry = try #require(form.textField(for: .expiry) as? CardTextField)
        let cvv = try #require(form.textField(for: .cvv) as? CardTextField)
        let holder = try #require(form.textField(for: .holder) as? CardTextField)
        let mark = try #require(form.brandMarkView)
        let markFrame = frame(mark, in: container)
        let numberFrame = frame(number, in: container)
        #expect(abs(markFrame.minX - box.minX - 14) < 0.5, "the brand mark on the trailing (left) side: \(comment)")
        #expect(markFrame.maxX <= numberFrame.minX, "\(comment)")
        #expect(abs(box.maxX - numberFrame.maxX - 14) < 0.5, "the number starts on the right: \(comment)")
        #expect(frame(card.cells[1], in: container).minX >= frame(card.cells[2], in: container).maxX - 0.5, "the expiry right of the CVC: \(comment)")
        for field in [number, expiry, cvv] {
            #expect(field.effectiveUserInterfaceLayoutDirection == .leftToRight, "\(field.field) stays left to right: \(comment)")
            #expect(field.textAlignment == .left)
            #expect((field.defaultTextAttributes[.paragraphStyle] as? NSParagraphStyle)?.baseWritingDirection == .leftToRight)
            #expect((field.attributedPlaceholder?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.baseWritingDirection == .leftToRight)
        }
        #expect(holder.effectiveUserInterfaceLayoutDirection == .rightToLeft, "the holder follows the layout: \(comment)")
        #expect(holder.textAlignment == .natural)
        for section in form.sectionViews {
            #expect(section.titleLabel.effectiveUserInterfaceLayoutDirection == .rightToLeft && section.titleLabel.textAlignment == .natural)
            #expect(section.errorLabel.effectiveUserInterfaceLayoutDirection == .rightToLeft && section.errorLabel.textAlignment == .natural)
        }
    }

    @Test("A right-to-left host: rows mirror, titles and errors lead; the number, expiry and CVC stay left to right, aligned left")
    func hostRightToLeft() throws {
        guard #available(iOS 17.0, *) else { return }
        let form = PayriffCardForm(language: .en)
        let container = rightToLeftForm(form)
        #expect(form.semanticContentAttribute == .unspecified, "the host decides")
        try expectMirrored(form, in: container, "host")

        // The default left-to-right layout: the mark on the right.
        let ltr = PayriffCardForm(language: .en)
        layOut(ltr)
        let card = try #require(ltr.sectionView(containing: .number))
        let mark = try #require(ltr.brandMarkView)
        #expect(abs(frame(card.box, in: ltr).maxX - frame(mark, in: ltr).maxX - 14) < 0.5)
        #expect(ltr.textField(for: .holder)?.effectiveUserInterfaceLayoutDirection == .leftToRight)
    }

    @Test("Arabic makes the form, the payment view and the 3-D Secure sheet right to left, whatever the host")
    func arabicRightToLeft() throws {
        let form = PayriffCardForm(language: .ar)
        layOut(form)
        #expect(form.semanticContentAttribute == .forceRightToLeft)
        try expectMirrored(form, in: form, "Arabic")
        #expect(form.sectionViews.map(\.titleLabel.text) == ["اسم حامل البطاقة", "معلومات البطاقة"])
        form.language = .en
        #expect(form.semanticContentAttribute == .unspecified, "English follows the host again")

        let view = paymentView(language: .ar)
        #expect(view.semanticContentAttribute == .forceRightToLeft)
        #expect(view.payButton.title == "ادفع")
        #expect(view.contentStack.effectiveUserInterfaceLayoutDirection == .rightToLeft)
        #expect(view.badgesRow.effectiveUserInterfaceLayoutDirection == .rightToLeft, "the badge row mirrors")
        let badges = view.badgeViews.map { frame($0, in: view) }
        #expect(badges[0].minX > badges[1].maxX, "Mastercard, the first badge, on the right")
        view.language = .ru
        #expect(view.semanticContentAttribute == .unspecified)

        let sheet = PaymentSheet(language: .ar, websiteDataStore: .nonPersistent())
        #expect(sheet.navigationController.view.semanticContentAttribute == .forceRightToLeft)
        #expect(sheet.navigationController.navigationBar.semanticContentAttribute == .forceRightToLeft)
        sheet.rootPage.loadViewIfNeeded()
        #expect(sheet.rootPage.titleView.title == "الدفع")
        let english = PaymentSheet(language: .en, websiteDataStore: .nonPersistent())
        #expect(english.navigationController.navigationBar.semanticContentAttribute == .unspecified)
    }

    @Test("The payment view keeps its padding on its sides in a right-to-left layout")
    func absolutePadding() {
        var style = PayriffPaymentViewStyle()
        style.padding = UIEdgeInsets(top: 20, left: 40, bottom: 20, right: 10)
        let view = PayriffPaymentView(orderId: "o1", clientSecret: "pr_cs_test", language: .ar, style: style)
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 900)
        view.layoutIfNeeded()
        let stack = frame(view.contentStack, in: view)
        #expect(abs(stack.minX - 40) < 0.5 && abs(view.bounds.maxX - stack.maxX - 10) < 0.5, "\(stack)")
    }
}

/// Opens nothing: the tests never hand a URL to the system.
@MainActor
private struct NoOpener: ExternalURLOpening {
    func open(_ url: URL) {}
}

extension GlobalStateTests {
    /// The payment view's callbacks (CONTRACT §18.5) and the configuration's texts and language
    /// (CONTRACT §18.6, §19.3), with a fake Client API. Nested here because they configure the SDK.
    @MainActor
    @Suite("Design-system options with the SDK configured")
    struct DesignSystemConfigured {
        typealias Bodies = CardBodies

        @discardableResult
        private func configure(
            order: [RoutedClientAPI.Reply] = [Bodies.order(methods: ["CARD"])],
            strings: PayriffStrings = PayriffStrings(),
            region: PayriffRegion = .az,
            signals: [DeviceIntegritySignal] = []
        ) -> RoutedClientAPI {
            Payriff.reset()
            let api = RoutedClientAPI([.order: order, .pay: [Bodies.checkStatus], .status: [Bodies.status("APPROVED")]])
            Payriff.services.transport = api.transport
            Payriff.services.clock = FakeClock()
            Payriff.services.deviceSignals = { signals }
            Payriff.configure(PayriffConfig(publishableKey: GlobalStateTests.publishableKey, environment: .sandbox, region: region, strings: strings))
            return api
        }

        /// Records the view's callbacks in order.
        @MainActor
        private final class Calls {
            var events: [String] = []
        }

        private func watch(_ view: PayriffPaymentView, _ calls: Calls) {
            view.onPaymentStarted = { method in
                #expect(Thread.isMainThread)
                calls.events.append("started \(method.rawValue)")
            }
            view.onOrderLoaded = { order in calls.events.append("loaded \(order.orderId)") }
            view.onLoadFailed = { error in calls.events.append("failed \(error.code.rawValue)") }
            view.onResult = { result in calls.events.append("result \(result.type)") }
        }

        /// Fills the view's card form with a valid card.
        private func fill(_ form: PayriffCardForm) throws {
            for (field, text) in [(PayriffCardField.number, "4242424242424242"), (.expiry, "1230"), (.cvv, "123")] {
                let textField = try #require(form.textField(for: field))
                _ = form.textField(textField, shouldChangeCharactersIn: NSRange(location: (textField.text ?? "").utf16.count, length: 0), replacementString: text)
            }
            let holder = try #require(form.textField(for: .holder))
            holder.text = "JANE DOE"
            holder.sendActions(for: .editingChanged)
            #expect(form.isComplete)
        }

        @Test("onOrderLoaded after every successful read, also when the order cannot be paid by card; onPaymentStarted once per attempt, before /pay")
        func loadedAndStarted() async throws {
            let api = configure(order: [Bodies.order(methods: ["CARD"])])
            defer { Payriff.reset() }
            let view = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en)
            let calls = Calls()
            watch(view, calls)
            var paysWhenStarted: Int?
            view.onPaymentStarted = { method in
                paysWhenStarted = api.requests(.pay).count
                calls.events.append("started \(method.rawValue)")
            }
            view.appear()
            try await waitUntil(timeout: 10, "the order") { calls.events == ["loaded o1"] }
            view.appear()
            #expect(calls.events == ["loaded o1"], "a loaded order is not read again")

            view.pay()
            #expect(calls.events == ["loaded o1"], "an incomplete form does not start")
            try fill(view.form)
            view.pay()
            view.pay()
            #expect(calls.events == ["loaded o1", "started CARD"], "once per attempt")
            #expect(paysWhenStarted == 0, "before anything is sent")
            try await waitUntil(timeout: 10, "the result") { calls.events.last == "result success" }
            #expect(calls.events == ["loaded o1", "started CARD", "result success"])

            let notPayable = configure(order: [Bodies.order(status: "APPROVED", methods: ["CARD"])])
            let other = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en)
            let otherCalls = Calls()
            watch(other, otherCalls)
            other.appear()
            try await waitUntil(timeout: 10, "the order") { !otherCalls.events.isEmpty }
            #expect(otherCalls.events == ["loaded o1"], "also when the order cannot be paid by card")
            #expect(notPayable.requests(.order).count == 1)
        }

        @Test("onLoadFailed for every failed read and for DEVICE_COMPROMISED, once; a fatal error then goes to onResult once")
        func loadFailed() async throws {
            configure(order: [.network, Bodies.order(methods: ["CARD"])])
            defer { Payriff.reset() }
            let view = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en)
            let calls = Calls()
            watch(view, calls)
            view.appear()
            try await waitUntil(timeout: 10, "the failure") { calls.events == ["failed NETWORK_ERROR"] }
            view.appear()
            try await waitUntil(timeout: 10, "the order") { calls.events.count == 2 }
            #expect(calls.events == ["failed NETWORK_ERROR", "loaded o1"], "read again when the view appears again")

            configure(order: [Bodies.error(404, code: "01000", message: "Order not found")])
            let expired = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en)
            let expiredCalls = Calls()
            watch(expired, expiredCalls)
            expired.appear()
            try await waitUntil(timeout: 10, "the failure") { expiredCalls.events.count == 2 }
            #expect(expiredCalls.events == ["failed SESSION_EXPIRED", "result failed"], "onLoadFailed, then the fatal error once")
            expired.appear()
            try await Task.sleep(nanoseconds: 50_000_000)
            #expect(expiredCalls.events.count == 2, "a fatal error is not read again")

            let refused = configure(signals: [.frida])
            let device = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en)
            let deviceCalls = Calls()
            watch(device, deviceCalls)
            device.appear()
            device.appear()
            #expect(deviceCalls.events == ["failed DEVICE_COMPROMISED", "result failed"], "once, and the order is not read")
            #expect(refused.requests.isEmpty)
        }

        @Test("PayriffPaymentScreen hands its texts and callbacks to the view")
        func screenParameters() {
            configure()
            defer { Payriff.reset() }
            var started: [PayriffPaymentMethod] = []
            let screen = PayriffPaymentScreen(
                orderId: "o1",
                clientSecret: GlobalStateTests.clientSecret,
                strings: PayriffStrings(pay: "Öde"),
                onPaymentStarted: { started.append($0) },
                onOrderLoaded: { _ in },
                onLoadFailed: { _ in }
            ) { _ in }
            let view = screen.makeView()
            #expect(view.strings.pay == "Öde")
            #expect(view.onPaymentStarted != nil && view.onOrderLoaded != nil && view.onLoadFailed != nil)
            view.onPaymentStarted?(.card)
            #expect(started == [.card])
            let other = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret)
            screen.configure(other)
            #expect(other.strings.pay == "Öde" && other.onOrderLoaded != nil && other.onLoadFailed != nil && other.onPaymentStarted != nil)
            // The trailing closure is still the result handler.
            _ = PayriffPaymentScreen(orderId: "o1", clientSecret: GlobalStateTests.clientSecret) { _ in }
        }

        @Test("PayriffConfig.strings for every screen; the view's strings win; the form's sheet gets them")
        func configStrings() throws {
            configure(strings: PayriffStrings(
                holderLabel: "Ad",
                numberPlaceholder: "0000 0000 0000 0000",
                numberRequired: "Numara gerekli",
                pay: "Pay now",
                sheetTitle: "Ödeme"
            ))
            defer { Payriff.reset() }
            let form = PayriffCardForm(language: .en)
            #expect(form.sectionViews.first?.titleLabel.text == "Ad")
            #expect(form.textField(for: .number)?.placeholder == "0000 0000 0000 0000")
            let failure = try #require(form.collectForPayment().failureValue)
            #expect(failure.issues.first?.message == "Numara gerekli", "the shown text, also in VALIDATION_FAILED's fields")
            #expect(form.sectionView(containing: .number)?.errorLabel.text == "Numara gerekli")
            #expect(form.effectiveStrings.sheetTitle == "Ödeme")

            // Synchronous on purpose: other suites must never see these texts in the configuration.
            let view = PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en, strings: PayriffStrings(pay: "Öde"))
            #expect(view.payButton.title == "Öde", "the view's text wins")
            #expect(PayriffPaymentView(orderId: "o1", clientSecret: GlobalStateTests.clientSecret, language: .en).payButton.title == "Pay now")
            #expect(view.form.effectiveStrings.pay == "Öde" && view.form.effectiveStrings.sheetTitle == "Ödeme")
            #expect(view.form.sectionViews.first?.titleLabel.text == "Ad", "the configuration's, where the view has none")
        }

        @Test("Region ksa: the device language falls back to Arabic, and Arabic is right to left")
        func regionFallback() {
            configure(region: .ksa)
            defer { Payriff.reset() }
            Payriff.services.deviceLanguage = { region in region == .ksa ? .ar : .en }
            let form = PayriffCardForm()
            #expect(form.effectiveLanguage == .ar)
            #expect(form.semanticContentAttribute == .forceRightToLeft)
            configure(region: .az)
            Payriff.services.deviceLanguage = { region in region == .ksa ? .ar : .en }
            #expect(PayriffCardForm().effectiveLanguage == .en)
            #expect(Payriff.defaultLanguage == .en)
        }
    }
}
#endif
