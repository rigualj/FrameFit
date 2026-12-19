import CoreGraphics
import Foundation

/// Pure CoreGraphics renderer that draws crisp, pixel-snapped composition grid lines
/// directly clipped to the photo bounds (respecting gallery borders, EXIF footers, rounded corners,
/// and per-slide vs full-panorama carousel slicing).
public enum CompositionGridRenderer {
    public static func render(
        onto baseImage: CGImage,
        layout: LayoutPlan,
        style: CompositionGridStyle,
        exifFrame: ExifFrameStyle,
        colorSpace: CGColorSpace
    ) throws -> CGImage {
        guard style.isEnabled else { return baseImage }

        let canvasW = baseImage.width
        let canvasH = baseImage.height
        guard canvasW > 0, canvasH > 0 else { return baseImage }

        let bytesPerRow = canvasW * 4
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: canvasW,
            height: canvasH,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw FrameFitError.bufferAllocationFailed
        }

        // Draw base image 1:1 with zero resampling
        ctx.interpolationQuality = .none
        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: canvasW, height: canvasH))

        // Photo bounds in CoreGraphics bottom-left coordinate space
        let photoRect = CGRect(
            x: CGFloat(layout.offsetX),
            y: CGFloat(canvasH - layout.offsetY - layout.imageHeight),
            width: CGFloat(layout.imageWidth),
            height: CGFloat(layout.imageHeight)
        )
        guard photoRect.width >= 4, photoRect.height >= 4 else {
            return baseImage
        }

        // Clip cleanly to the photo area (and exact EXIF frame rounded corners if active)
        ctx.saveGState()
        if exifFrame.isEnabled && exifFrame.roundedCorners {
            let cornerRadius = max(4.0, CGFloat(min(layout.imageWidth, layout.imageHeight)) * 0.017)
            let clipPath = CGPath(
                roundedRect: photoRect,
                cornerWidth: cornerRadius,
                cornerHeight: cornerRadius,
                transform: nil
            )
            ctx.addPath(clipPath)
            ctx.clip()
        } else {
            ctx.clip(to: photoRect)
        }

        let targetRects = gridRects(for: photoRect, layout: layout, canvasHeight: canvasH, style: style)
        let refShortEdge = max(
            1.0,
            min(
                CGFloat(min(layout.slideWidth, layout.imageWidth)),
                CGFloat(layout.imageHeight)
            )
        )

        let rawStrokeWidth = max(1.0, refShortEdge * CGFloat(style.thickness.widthFactor))
        let lineWidth = max(1.0, rawStrokeWidth.rounded())
        let isOddStroke = Int(lineWidth) % 2 == 1

        func snap(_ coord: CGFloat) -> CGFloat {
            let rounded = coord.rounded()
            return isOddStroke ? rounded + 0.5 : rounded
        }

        let alpha = CGFloat(min(max(style.opacity, 0.15), 1.0))
        let strokeColor: CGColor
        let shadowColor: CGColor?
        switch style.color {
        case .white:
            strokeColor = CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, alpha])!
            shadowColor = style.subtleShadow
                ? CGColor(colorSpace: colorSpace, components: [0.0, 0.0, 0.0, min(0.55, alpha * 0.45)])
                : nil
        case .black:
            strokeColor = CGColor(colorSpace: colorSpace, components: [0.0, 0.0, 0.0, alpha])!
            shadowColor = style.subtleShadow
                ? CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, min(0.50, alpha * 0.40)])
                : nil
        }

        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.butt)
        ctx.setLineJoin(.miter)

        if let shadowColor {
            ctx.setShadow(
                offset: .zero,
                blur: max(1.5, lineWidth * 1.4),
                color: shadowColor
            )
        }

        let divisions = style.pattern.normalizedDivisions

        for rect in targetRects {
            // Vertical & horizontal composition grid lines
            ctx.beginPath()
            for fraction in divisions {
                let x = snap(rect.minX + rect.width * CGFloat(fraction))
                ctx.move(to: CGPoint(x: x, y: rect.minY))
                ctx.addLine(to: CGPoint(x: x, y: rect.maxY))

                let y = snap(rect.minY + rect.height * CGFloat(fraction))
                ctx.move(to: CGPoint(x: rect.minX, y: y))
                ctx.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
            ctx.strokePath()

            // Optional subtle camera viewfinder corner brackets + focus ring
            if style.showViewfinderAccents {
                drawViewfinderAccents(
                    in: ctx,
                    rect: rect,
                    pattern: style.pattern,
                    lineWidth: lineWidth,
                    snap: snap
                )
            }
        }

        ctx.restoreGState()

        guard let result = ctx.makeImage() else {
            throw FrameFitError.bufferAllocationFailed
        }
        return result
    }

    /// Computes the exact photo sub-rectangles that should each receive a grid.
    public static func gridRects(
        for photoRect: CGRect,
        layout: LayoutPlan,
        canvasHeight: Int,
        style: CompositionGridStyle
    ) -> [CGRect] {
        guard layout.slideCount > 1 && style.slicePlacement == .perSlide else {
            return [photoRect]
        }

        let slideW = CGFloat(layout.slideWidth)
        let canvasH = CGFloat(canvasHeight)
        var rects: [CGRect] = []
        rects.reserveCapacity(layout.slideCount)

        for slideIdx in 0..<layout.slideCount {
            let slideBounds = CGRect(
                x: CGFloat(slideIdx) * slideW,
                y: 0,
                width: slideW,
                height: canvasH
            )
            let clipped = photoRect.intersection(slideBounds)
            if !clipped.isNull && clipped.width >= 8 && clipped.height >= 8 {
                rects.append(clipped)
            }
        }
        return rects.isEmpty ? [photoRect] : rects
    }

    private static func drawViewfinderAccents(
        in ctx: CGContext,
        rect: CGRect,
        pattern: CompositionGridPattern,
        lineWidth: CGFloat,
        snap: (CGFloat) -> CGFloat
    ) {
        let shortEdge = min(rect.width, rect.height)
        guard shortEdge >= 64 else { return }

        let inset = max(8.0, (shortEdge * 0.042).rounded())
        let arm = max(10.0, (shortEdge * 0.042).rounded())

        let left = snap(rect.minX + inset)
        let right = snap(rect.maxX - inset)
        let bottom = snap(rect.minY + inset)
        let top = snap(rect.maxY - inset)

        // Four subtle corner viewfinder brackets
        ctx.beginPath()
        // Top-left
        ctx.move(to: CGPoint(x: left, y: top - arm))
        ctx.addLine(to: CGPoint(x: left, y: top))
        ctx.addLine(to: CGPoint(x: left + arm, y: top))
        // Top-right
        ctx.move(to: CGPoint(x: right - arm, y: top))
        ctx.addLine(to: CGPoint(x: right, y: top))
        ctx.addLine(to: CGPoint(x: right, y: top - arm))
        // Bottom-left
        ctx.move(to: CGPoint(x: left, y: bottom + arm))
        ctx.addLine(to: CGPoint(x: left, y: bottom))
        ctx.addLine(to: CGPoint(x: left + arm, y: bottom))
        // Bottom-right
        ctx.move(to: CGPoint(x: right - arm, y: bottom))
        ctx.addLine(to: CGPoint(x: right, y: bottom))
        ctx.addLine(to: CGPoint(x: right, y: bottom + arm))
        ctx.strokePath()

        // Delicate focus ring at the upper-right power-point intersection (or center for 2x2)
        let focusFractionX: CGFloat
        let focusFractionY: CGFloat
        switch pattern {
        case .ruleOfThirds:
            focusFractionX = 2.0 / 3.0
            focusFractionY = 2.0 / 3.0 // Top-right in CG bottom-left coordinates
        case .goldenRatio:
            focusFractionX = 0.618034
            focusFractionY = 0.618034
        case .centerCross:
            focusFractionX = 0.5
            focusFractionY = 0.5
        case .grid4x4:
            focusFractionX = 0.75
            focusFractionY = 0.75
        }

        let centerX = snap(rect.minX + rect.width * focusFractionX)
        let centerY = snap(rect.minY + rect.height * focusFractionY)
        let radius = max(6.0, (shortEdge * 0.020).rounded())
        let circleRect = CGRect(
            x: centerX - radius,
            y: centerY - radius,
            width: radius * 2.0,
            height: radius * 2.0
        )

        ctx.saveGState()
        ctx.setLineWidth(max(1.0, lineWidth))
        ctx.strokeEllipse(in: circleRect)
        ctx.restoreGState()
    }
}
