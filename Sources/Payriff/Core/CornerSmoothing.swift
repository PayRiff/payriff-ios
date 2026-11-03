import CoreGraphics
import Foundation

/// Corner smoothing (CONTRACT §18.2, `corner_smoothing.json`): the rounded rectangle with Figma's
/// corner smoothing, as in the MIT `figma-squircle` algorithm with `preserveSmoothing` false.
///
/// Each corner leaves the side before it `p` from the corner with a cubic Bézier curve, follows a
/// circular arc of radius `R` and joins the side after it with a second cubic. Smoothing 0 is the
/// plain circular rounded rectangle; smoothing 1 has no arc left. All four corners share one
/// radius and are the same shape, mirrored.
///
/// The geometry is free of UIKit, so `swift test` checks it on a Mac. ``SmoothedShape`` draws it
/// with shape layers, and the brand mark of the number field in `draw(_:)`.
enum CornerSmoothing {
    /// `smoothing` clamped to 0…1; a value that is not a number counts as 0.
    static func clamped(_ smoothing: CGFloat) -> CGFloat {
        guard smoothing.isFinite else { return 0 }
        return min(max(smoothing, 0), 1)
    }

    /// The shape of the corners of one rectangle (`corner_smoothing.json` → `algorithm`).
    struct Corner: Equatable, Sendable {
        /// The arc's radius `R`: the requested radius, at most half the shorter side. 0 makes the
        /// corners square.
        let radius: CGFloat
        /// The smoothing the corners get: the requested one clamped to 0…1, then lowered when the
        /// sides leave too little room for it.
        let smoothing: CGFloat
        /// How far from the corner, along each side, the corner starts.
        let p: CGFloat
        /// The first cubic runs `a`, then `b` along the side and ends `c` further along and `d`
        /// across it; the second cubic is its mirror image.
        let a: CGFloat
        let b: CGFloat
        let c: CGFloat
        let d: CGFloat
        /// How far the arc's end is from its start, along and across the side.
        let arcSectionLength: CGFloat
        /// The angle the arc spans, in degrees: 90 at smoothing 0, 0 at smoothing 1.
        let arcMeasure: CGFloat

        /// The corners of a rectangle of `size` with `radius` and `smoothing`.
        init(size: CGSize, radius: CGFloat, smoothing: CGFloat) {
            let budget = max(0, min(size.width, size.height) / 2)
            let radius = min(max(0, radius.isFinite ? radius : 0), budget.isFinite ? budget : 0)
            var smoothing = CornerSmoothing.clamped(smoothing)
            guard radius > 0 else {
                // A square corner.
                self.radius = 0
                self.smoothing = smoothing
                p = 0
                a = 0
                b = 0
                c = 0
                d = 0
                arcSectionLength = 0
                arcMeasure = 90
                return
            }
            var p = (1 + smoothing) * radius
            smoothing = min(smoothing, budget / radius - 1)
            p = min(p, budget)
            let arcMeasure = 90 * (1 - smoothing)
            let arcSectionLength = Self.sine(arcMeasure / 2) * radius * 2.squareRoot()
            let alpha = (90 - arcMeasure) / 2
            let p3ToP4 = radius * Self.tangent(alpha / 2)
            let beta = 45 * smoothing
            let c = p3ToP4 * Self.cosine(beta)
            let d = c * Self.tangent(beta)
            let b = (p - arcSectionLength - c - d) / 3
            self.radius = radius
            self.smoothing = smoothing
            self.p = p
            self.a = 2 * b
            self.b = b
            self.c = c
            self.d = d
            self.arcSectionLength = arcSectionLength
            self.arcMeasure = arcMeasure
        }

        private static func sine(_ degrees: CGFloat) -> CGFloat { sin(degrees * .pi / 180) }
        private static func cosine(_ degrees: CGFloat) -> CGFloat { cos(degrees * .pi / 180) }
        private static func tangent(_ degrees: CGFloat) -> CGFloat { tan(degrees * .pi / 180) }

        /// One corner as it is drawn, clockwise on screen. `corner` is the rectangle's corner,
        /// `along` the unit direction of the side that leads to it and `across` that of the side
        /// after it. The top-right corner of a rectangle at the origin is `outline(at: (width, 0),
        /// along: (1, 0), across: (0, 1))`; the other corners are the same shape, turned.
        func outline(at corner: CGPoint, along: CGVector, across: CGVector) -> Outline {
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: corner.x + x * along.dx + y * across.dx, y: corner.y + x * along.dy + y * across.dy)
            }
            let firstEnd = (x: -p + a + b + c, y: d)
            let arcEnd = (x: firstEnd.x + arcSectionLength, y: firstEnd.y + arcSectionLength)
            // The arc starts on the side of the side before the corner (opposite `across`), turned
            // by half of what the cubics take from its 90 degrees.
            let startAngle = atan2(-across.dy, -across.dx) + (90 - arcMeasure) / 2 * .pi / 180
            return Outline(
                start: point(-p, 0),
                firstCurve: [point(-p + a, 0), point(-p + a + b, 0), point(firstEnd.x, firstEnd.y)],
                arcCenter: point(-radius, radius),
                arcRadius: radius,
                arcStartAngle: startAngle,
                arcEndAngle: startAngle + arcMeasure * .pi / 180,
                secondCurve: [
                    point(arcEnd.x + d, arcEnd.y + c),
                    point(arcEnd.x + d, arcEnd.y + b + c),
                    point(arcEnd.x + d, arcEnd.y + a + b + c),
                ]
            )
        }
    }

    /// One corner of the outline, in drawing order, in screen coordinates (y down).
    struct Outline: Sendable {
        /// Where the corner leaves the side before it.
        let start: CGPoint
        /// The first cubic: two control points, then its end, where the arc starts.
        let firstCurve: [CGPoint]
        let arcCenter: CGPoint
        let arcRadius: CGFloat
        /// In radians from +x; angles grow clockwise on screen.
        let arcStartAngle: CGFloat
        let arcEndAngle: CGFloat
        /// The second cubic: two control points, then its end on the side after the corner.
        let secondCurve: [CGPoint]
    }

    /// The outline of `rect` with corners of `radius` and `smoothing`, for the fill and for
    /// clipping. With no smoothing left it is exactly the circular rounded rectangle,
    /// `CGPath(roundedRect:cornerWidth:cornerHeight:transform:)`.
    static func path(in rect: CGRect, radius: CGFloat, smoothing: CGFloat) -> CGPath {
        guard !rect.isNull, !rect.isInfinite else { return CGMutablePath() }
        let rect = rect.standardized
        let shape = Corner(size: rect.size, radius: radius, smoothing: smoothing)
        guard shape.radius > 0 else { return CGPath(rect: rect, transform: nil) }
        guard shape.smoothing > 0 else {
            return CGPath(roundedRect: rect, cornerWidth: shape.radius, cornerHeight: shape.radius, transform: nil)
        }
        let path = CGMutablePath()
        let corners: [(CGPoint, CGVector, CGVector)] = [
            (CGPoint(x: rect.maxX, y: rect.minY), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1)),
            (CGPoint(x: rect.maxX, y: rect.maxY), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0)),
            (CGPoint(x: rect.minX, y: rect.maxY), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1)),
            (CGPoint(x: rect.minX, y: rect.minY), CGVector(dx: 0, dy: -1), CGVector(dx: 1, dy: 0)),
        ]
        for (corner, along, across) in corners {
            let outline = shape.outline(at: corner, along: along, across: across)
            if path.isEmpty {
                path.move(to: outline.start)
            } else {
                path.addLine(to: outline.start)
            }
            path.addCurve(to: outline.firstCurve[2], control1: outline.firstCurve[0], control2: outline.firstCurve[1])
            if shape.arcMeasure > 0 {
                // Angles grow from +x towards +y; `clockwise: false` goes the way they grow.
                path.addArc(
                    center: outline.arcCenter,
                    radius: outline.arcRadius,
                    startAngle: outline.arcStartAngle,
                    endAngle: outline.arcEndAngle,
                    clockwise: false
                )
            }
            path.addCurve(to: outline.secondCurve[2], control1: outline.secondCurve[0], control2: outline.secondCurve[1])
        }
        path.closeSubpath()
        return path
    }

    /// The line a border of `lineWidth` is stroked along (CONTRACT §18.2): the same shape inset by
    /// half the width, with the radius `max(0, R − lineWidth / 2)`, so that the stroke stays inside
    /// `rect` and its outer edge is the outline.
    static func borderPath(in rect: CGRect, radius: CGFloat, smoothing: CGFloat, lineWidth: CGFloat) -> CGPath {
        let inset = max(0, lineWidth.isFinite ? lineWidth : 0) / 2
        let insetRect = rect.standardized.insetBy(dx: inset, dy: inset)
        guard !insetRect.isNull else { return CGMutablePath() }
        return path(in: insetRect, radius: max(0, radius - inset), smoothing: smoothing)
    }
}
