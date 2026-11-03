#if canImport(UIKit)
import UIKit

/// The rounded rectangle of one of the SDK's views, with corner smoothing (CONTRACT §18.2): the
/// fill (the view's background colour), the clipping of its content and an optional border inside
/// its bounds.
///
/// - With smoothing 0, the default, the view keeps its rc.3 look: the layer's own corner radius and
///   border, with the view's ``defaultCornerCurve`` (`.continuous` for the card form's boxes and
///   the Pay button, `.circular` for the badges). The border lies inside the bounds.
/// - With smoothing above 0 a shape layer masks the view to ``CornerSmoothing/path(in:radius:smoothing:)``,
///   so the fill and the content take that outline, and a second shape layer strokes the border
///   along the same shape inset by half the border width
///   (``CornerSmoothing/borderPath(in:radius:smoothing:lineWidth:)``). The layer's fixed
///   `.continuous` curve is not used then.
///
/// The view calls ``layout()`` from `layoutSubviews`, so the shape follows its size.
@MainActor
final class SmoothedShape {
    private unowned let view: UIView
    /// The layer's corner curve with smoothing 0: the view's look in rc.3.
    let defaultCornerCurve: CALayerCornerCurve
    /// The corner radius, before the view's size limits it.
    private(set) var cornerRadius: CGFloat = 0
    /// The corner smoothing, 0…1.
    private(set) var smoothing: CGFloat = 0
    private(set) var borderWidth: CGFloat = 0
    /// The border's colour; a dynamic colour follows the view's appearance.
    var borderColor: UIColor = .clear {
        didSet { resolveColors() }
    }

    /// The mask while the smoothing is above 0 (internal for tests).
    private(set) var maskLayer: CAShapeLayer?
    /// The border while the smoothing is above 0 and the border is wider than 0 (tests).
    private(set) var borderLayer: CAShapeLayer?

    init(view: UIView, defaultCornerCurve: CALayerCornerCurve = .circular) {
        self.view = view
        self.defaultCornerCurve = defaultCornerCurve
    }

    /// Sets the shape and draws it at the view's size.
    func update(cornerRadius: CGFloat, smoothing: CGFloat, borderWidth: CGFloat = 0) {
        self.cornerRadius = cornerRadius.isFinite ? max(0, cornerRadius) : 0
        self.smoothing = CornerSmoothing.clamped(smoothing)
        self.borderWidth = borderWidth.isFinite ? max(0, borderWidth) : 0
        layout()
    }

    /// Draws the shape at the view's size. Paths change without an implicit animation.
    func layout() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let layer = view.layer
        guard smoothing > 0 else {
            if let maskLayer, layer.mask === maskLayer { layer.mask = nil }
            maskLayer = nil
            borderLayer?.removeFromSuperlayer()
            borderLayer = nil
            layer.cornerCurve = defaultCornerCurve
            layer.cornerRadius = cornerRadius
            layer.borderWidth = borderWidth
            resolveColors()
            return
        }
        layer.cornerRadius = 0
        layer.borderWidth = 0
        let bounds = layer.bounds
        let mask = maskLayer ?? CAShapeLayer()
        mask.frame = bounds
        mask.path = CornerSmoothing.path(in: CGRect(origin: .zero, size: bounds.size), radius: cornerRadius, smoothing: smoothing)
        if layer.mask !== mask { layer.mask = mask }
        maskLayer = mask
        guard borderWidth > 0 else {
            borderLayer?.removeFromSuperlayer()
            borderLayer = nil
            return
        }
        let border = borderLayer ?? Self.makeBorderLayer()
        if border.superlayer !== layer { layer.addSublayer(border) }
        border.frame = bounds
        border.path = CornerSmoothing.borderPath(
            in: CGRect(origin: .zero, size: bounds.size),
            radius: cornerRadius,
            smoothing: smoothing,
            lineWidth: borderWidth
        )
        border.lineWidth = borderWidth
        borderLayer = border
        resolveColors()
    }

    /// A layer's colours are `CGColor`s: resolves the border colour for the view's current traits.
    /// The view calls it again when its appearance changes.
    func resolveColors() {
        let color = borderColor.resolvedColor(with: view.traitCollection).cgColor
        if let borderLayer {
            borderLayer.strokeColor = color
        } else {
            view.layer.borderColor = color
        }
    }

    private static func makeBorderLayer() -> CAShapeLayer {
        let border = CAShapeLayer()
        border.fillColor = nil
        // Above the view's content, as a layer's own border is.
        border.zPosition = 1
        return border
    }
}
#endif
