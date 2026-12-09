import Accelerate
import CoreGraphics
import CoreText
import Foundation

enum ExifFrameRenderer {
    /// Composites the sharp foreground image over a creamy blurred backdrop with rounded corners,
    /// ambient shadow, and CoreText EXIF shot typography.
    static func render(
        foregroundImage: CGImage,
        layout: LayoutPlan,
        shotInfo: ExifShotInfo,
        style: ExifFrameStyle,
        colorSpace: CGColorSpace
    ) throws -> CGImage {
        let canvasW = layout.canvasWidth
        let canvasH = layout.canvasHeight
        let shortEdge = CGFloat(min(canvasW, canvasH))

        // 1. Render creamy aspect-fill blurred backdrop in target color space
        let blurredBackdrop = try renderBlurredBackdrop(
            from: foregroundImage,
            canvasWidth: canvasW,
            canvasHeight: canvasH,
            blurIntensity: style.blurIntensity,
            colorSpace: colorSpace
        )

        // 2. Create 8-bit sRGB canvas context
        let bytesPerRow = canvasW * 4
        var canvasData = Data(count: bytesPerRow * canvasH)

        let cgImage: CGImage? = canvasData.withUnsafeMutableBytes { rawBuffer -> CGImage? in
            guard let baseAddress = rawBuffer.baseAddress,
                  let ctx = CGContext(
                      data: baseAddress,
                      width: canvasW,
                      height: canvasH,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                  ) else {
                return nil
            }

            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            // Draw blurred ambient backdrop
            let fullRect = CGRect(x: 0, y: 0, width: canvasW, height: canvasH)
            ctx.draw(blurredBackdrop, in: fullRect)

            // Photo placement in CG bottom-left coordinates
            let cgPhotoY = CGFloat(canvasH - layout.offsetY - layout.imageHeight)
            let photoRect = CGRect(
                x: CGFloat(layout.offsetX),
                y: cgPhotoY,
                width: CGFloat(layout.imageWidth),
                height: CGFloat(layout.imageHeight)
            )
            let bottomSpace = max(CGFloat(layout.footerHeight), cgPhotoY)

            // Measure average luminance of blurred bottom band for adaptive typography contrast
            let footerLuminance = measureFooterLuminance(
                buffer: baseAddress.assumingMemoryBound(to: UInt8.self),
                canvasWidth: canvasW,
                canvasHeight: canvasH,
                footerHeight: max(1, Int(bottomSpace))
            )

            let useLightText: Bool = switch style.textAppearance {
            case .light: true
            case .dark: false
            case .auto: footerLuminance < 0.68
            }

            // 3. Subtle legibility scrim behind EXIF footer area
            drawFooterScrim(
                in: ctx,
                canvasWidth: CGFloat(canvasW),
                scrimHeight: min(CGFloat(canvasH), bottomSpace * 1.45),
                useLightText: useLightText,
                footerLuminance: footerLuminance,
                colorSpace: colorSpace
            )

            // 4. Foreground photo card with optional rounded corners & ambient drop shadow
            let cornerRadius: CGFloat = style.roundedCorners
                ? max(4.0, CGFloat(min(layout.imageWidth, layout.imageHeight)) * 0.017)
                : 0.0
            let cardPath = CGPath(
                roundedRect: photoRect,
                cornerWidth: cornerRadius,
                cornerHeight: cornerRadius,
                transform: nil
            )

            if style.dropShadow {
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -shortEdge * 0.008),
                    blur: shortEdge * 0.030,
                    color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.44])
                )
                ctx.addPath(cardPath)
                ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 0, 0, 1])!)
                ctx.fillPath()
                ctx.restoreGState()
            }

            ctx.saveGState()
            ctx.addPath(cardPath)
            ctx.clip()
            // Exact 1:1 draw with zero extra resampling of our Linear-Lanczos5 + sharpened foreground
            ctx.interpolationQuality = .none
            ctx.draw(foregroundImage, in: photoRect)
            ctx.restoreGState()

            // Subtle hairline edge separation
            ctx.saveGState()
            ctx.addPath(cardPath)
            ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.10])!)
            ctx.setLineWidth(max(1.0, shortEdge * 0.0009))
            ctx.strokePath()
            ctx.restoreGState()

            // 5. Render EXIF typography block centered in the bottom band
            drawExifTypography(
                in: ctx,
                shotInfo: shotInfo,
                style: style,
                canvasWidth: CGFloat(canvasW),
                bottomSpace: bottomSpace,
                shortEdge: shortEdge,
                useLightText: useLightText,
                colorSpace: colorSpace
            )

            return ctx.makeImage()
        }

        guard let finalImage = cgImage else {
            throw FrameFitError.bufferAllocationFailed
        }
        return finalImage
    }

    // MARK: - Blurred Backdrop (Pure Accelerate / vImage — Fast, Creamy, Zero GPU/Sandbox Dependencies)

    private static func renderBlurredBackdrop(
        from cgImage: CGImage,
        canvasWidth: Int,
        canvasHeight: Int,
        blurIntensity: Double,
        colorSpace: CGColorSpace
    ) throws -> CGImage {
        // Work at ~240px long edge for ultra-creamy large-radius Gaussian blur in ~2ms,
        // then upscale smoothly with high-quality interpolation.
        let maxWorkDim = 240.0
        let scaleDown = min(1.0, maxWorkDim / Double(max(canvasWidth, canvasHeight)))
        let workW = max(32, Int(round(Double(canvasWidth) * scaleDown)))
        let workH = max(32, Int(round(Double(canvasHeight) * scaleDown)))
        let workRowBytes = workW * 4

        var srcBytes = [UInt8](repeating: 0, count: workRowBytes * workH)
        let drew = srcBytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(
                data: raw.baseAddress,
                width: workW,
                height: workH,
                bitsPerComponent: 8,
                bytesPerRow: workRowBytes,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else {
                return false
            }

            // Aspect-fill ("cover") with 8% bleed so blurred edges inherit natural tones
            let srcW = CGFloat(cgImage.width)
            let srcH = CGFloat(cgImage.height)
            let dstW = CGFloat(workW)
            let dstH = CGFloat(workH)
            let coverScale = max(dstW / srcW, dstH / srcH) * 1.08
            let drawW = srcW * coverScale
            let drawH = srcH * coverScale
            let drawRect = CGRect(
                x: (dstW - drawW) / 2.0,
                y: (dstH - drawH) / 2.0,
                width: drawW,
                height: drawH
            )
            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: drawRect)
            return true
        }
        guard drew else {
            throw FrameFitError.bufferAllocationFailed
        }

        // Three-pass box/tent convolution converges to a true smooth Gaussian kernel
        let clampedIntensity = min(max(blurIntensity, 0.20), 1.0)
        var kernelDim = Int(round(9.0 + 34.0 * clampedIntensity))
        if kernelDim % 2 == 0 { kernelDim += 1 }
        kernelDim = max(5, min(kernelDim, min(workW, workH) | 1))
        let kSize = UInt32(kernelDim)

        var scratchBytes = [UInt8](repeating: 0, count: workRowBytes * workH)
        let flags = vImage_Flags(kvImageEdgeExtend)

        let blurErr: vImage_Error = srcBytes.withUnsafeMutableBytes { srcRaw in
            scratchBytes.withUnsafeMutableBytes { dstRaw in
                var bufA = vImage_Buffer(
                    data: srcRaw.baseAddress!,
                    height: vImagePixelCount(workH),
                    width: vImagePixelCount(workW),
                    rowBytes: workRowBytes
                )
                var bufB = vImage_Buffer(
                    data: dstRaw.baseAddress!,
                    height: vImagePixelCount(workH),
                    width: vImagePixelCount(workW),
                    rowBytes: workRowBytes
                )

                var err = vImageBoxConvolve_ARGB8888(&bufA, &bufB, nil, 0, 0, kSize, kSize, nil, flags)
                if err != kvImageNoError { return err }
                err = vImageBoxConvolve_ARGB8888(&bufB, &bufA, nil, 0, 0, kSize, kSize, nil, flags)
                if err != kvImageNoError { return err }
                err = vImageBoxConvolve_ARGB8888(&bufA, &bufB, nil, 0, 0, kSize, kSize, nil, flags)
                return err
            }
        }
        guard blurErr == kvImageNoError else {
            throw FrameFitError.vImageError(Int(blurErr), "EXIF frame backdrop blur")
        }

        // Subtle richness retention (+8% saturation, -3% brightness) so foreground pops cleanly
        let pixelCount = workW * workH
        scratchBytes.withUnsafeMutableBufferPointer { buf in
            for i in 0..<pixelCount {
                let p = i * 4
                let r = Float(buf[p]) / 255.0
                let g = Float(buf[p + 1]) / 255.0
                let b = Float(buf[p + 2]) / 255.0
                let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let sat: Float = 1.08
                let dim: Float = 0.96
                let nr = min(max((luma + (r - luma) * sat) * dim, 0.0), 1.0)
                let ng = min(max((luma + (g - luma) * sat) * dim, 0.0), 1.0)
                let nb = min(max((luma + (b - luma) * sat) * dim, 0.0), 1.0)
                buf[p] = UInt8((nr * 255.0).rounded())
                buf[p + 1] = UInt8((ng * 255.0).rounded())
                buf[p + 2] = UInt8((nb * 255.0).rounded())
                buf[p + 3] = 255
            }
        }

        // Upscale smoothly to full canvas dimensions via vImage high-quality resampling
        let fullRowBytes = canvasWidth * 4
        var fullData = Data(count: fullRowBytes * canvasHeight)
        let scaleErr: vImage_Error = scratchBytes.withUnsafeMutableBytes { srcRaw in
            fullData.withUnsafeMutableBytes { dstRaw in
                var srcBuf = vImage_Buffer(
                    data: srcRaw.baseAddress!,
                    height: vImagePixelCount(workH),
                    width: vImagePixelCount(workW),
                    rowBytes: workRowBytes
                )
                var dstBuf = vImage_Buffer(
                    data: dstRaw.baseAddress!,
                    height: vImagePixelCount(canvasHeight),
                    width: vImagePixelCount(canvasWidth),
                    rowBytes: fullRowBytes
                )
                return vImageScale_ARGB8888(&srcBuf, &dstBuf, nil, vImage_Flags(kvImageHighQualityResampling))
            }
        }
        guard scaleErr == kvImageNoError else {
            throw FrameFitError.vImageError(Int(scaleErr), "EXIF frame backdrop scale")
        }

        guard let provider = CGDataProvider(data: fullData as CFData),
              let backdropImage = CGImage(
                  width: canvasWidth,
                  height: canvasHeight,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: fullRowBytes,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .relativeColorimetric
              ) else {
            throw FrameFitError.bufferAllocationFailed
        }
        return backdropImage
    }

    // MARK: - Adaptive Contrast & Scrim

    private static func measureFooterLuminance(
        buffer: UnsafePointer<UInt8>,
        canvasWidth: Int,
        canvasHeight: Int,
        footerHeight: Int
    ) -> Double {
        // In memory, CGContext row 0 is top of image; footer sits in the bottom `footerHeight` rows.
        let startRow = max(0, canvasHeight - footerHeight)
        let endRow = canvasHeight
        let stepX = max(1, canvasWidth / 24)
        let stepY = max(1, (endRow - startRow) / 10)

        var lumSum: Double = 0
        var sampleCount = 0

        var y = startRow
        while y < endRow {
            var x = 0
            while x < canvasWidth {
                let idx = (y * canvasWidth + x) * 4
                let r = Double(buffer[idx]) / 255.0
                let g = Double(buffer[idx + 1]) / 255.0
                let b = Double(buffer[idx + 2]) / 255.0
                lumSum += 0.2126 * r + 0.7152 * g + 0.0722 * b
                sampleCount += 1
                x += stepX
            }
            y += stepY
        }

        return sampleCount > 0 ? lumSum / Double(sampleCount) : 0.25
    }

    private static func drawFooterScrim(
        in ctx: CGContext,
        canvasWidth: CGFloat,
        scrimHeight: CGFloat,
        useLightText: Bool,
        footerLuminance: Double,
        colorSpace: CGColorSpace
    ) {
        let bottomAlpha: CGFloat
        let rgb: CGFloat
        if useLightText {
            rgb = 0.0
            bottomAlpha = footerLuminance > 0.38 ? 0.42 : 0.20
        } else {
            rgb = 1.0
            bottomAlpha = 0.18
        }

        let colors = [
            CGColor(colorSpace: colorSpace, components: [rgb, rgb, rgb, bottomAlpha])!,
            CGColor(colorSpace: colorSpace, components: [rgb, rgb, rgb, bottomAlpha * 0.45])!,
            CGColor(colorSpace: colorSpace, components: [rgb, rgb, rgb, 0.0])!
        ] as CFArray

        guard let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: colors,
            locations: [0.0, 0.55, 1.0]
        ) else { return }

        ctx.saveGState()
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: canvasWidth / 2, y: 0),
            end: CGPoint(x: canvasWidth / 2, y: scrimHeight),
            options: []
        )
        ctx.restoreGState()
    }

    // MARK: - CoreText EXIF Typography

    private static func drawExifTypography(
        in ctx: CGContext,
        shotInfo: ExifShotInfo,
        style: ExifFrameStyle,
        canvasWidth: CGFloat,
        bottomSpace: CGFloat,
        shortEdge: CGFloat,
        useLightText: Bool,
        colorSpace: CGColorSpace
    ) {
        let fg: CGFloat = useLightText ? 1.0 : 0.09
        let primaryColor = CGColor(colorSpace: colorSpace, components: [fg, fg, fg, 0.96])!
        let secondaryColor = CGColor(colorSpace: colorSpace, components: [fg, fg, fg, 0.86])!
        let mutedColor = CGColor(colorSpace: colorSpace, components: [fg, fg, fg, 0.72])!
        let dividerColor = CGColor(colorSpace: colorSpace, components: [fg, fg, fg, 0.48])!

        let baseSize = max(14.0, min(shortEdge * 0.0255, bottomSpace * 0.21))
        let maxTextWidth = canvasWidth * 0.88

        var renderedLines: [(line: CTLine, height: CGFloat, ascent: CGFloat, descent: CGFloat)] = []

        // Row 1: BRAND | MODEL
        if style.showCameraModel, shotInfo.hasCameraLine {
            let attr = buildCameraLine(
                brand: shotInfo.brand,
                model: shotInfo.model,
                fontSize: baseSize,
                primaryColor: primaryColor,
                dividerColor: dividerColor
            )
            let fitted = fitAttributedLine(attr, maxWidth: maxTextWidth)
            renderedLines.append(measureLine(fitted))
        }

        // Row 2: Lens Model (optional)
        if style.showLens, let lens = shotInfo.lens, !lens.isEmpty {
            let lensSize = baseSize * 0.63
            let font = makeFont(name: "HelveticaNeue-Medium", size: lensSize)
            let attr = NSAttributedString(string: lens, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): mutedColor,
                NSAttributedString.Key(kCTKernAttributeName as String): NSNumber(value: Double(lensSize * 0.015))
            ])
            let fitted = fitAttributedLine(attr, maxWidth: maxTextWidth)
            renderedLines.append(measureLine(fitted))
        }

        // Row 3: Exposure EXIF (300mm   f/2.8   1/1250s   ISO125)
        if style.showExposureSettings, let exposure = shotInfo.exposureLine {
            let expSize = baseSize * 0.72
            let font = makeFont(name: "HelveticaNeue-Medium", size: expSize)
            let attr = NSAttributedString(string: exposure, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): secondaryColor,
                NSAttributedString.Key(kCTKernAttributeName as String): NSNumber(value: Double(expSize * 0.022))
            ])
            let fitted = fitAttributedLine(attr, maxWidth: maxTextWidth)
            renderedLines.append(measureLine(fitted))
        }

        guard !renderedLines.isEmpty else { return }

        let lineGap = baseSize * (renderedLines.count == 3 ? 0.34 : 0.44)
        let totalHeight = renderedLines.reduce(CGFloat(0)) { $0 + $1.height }
            + lineGap * CGFloat(max(0, renderedLines.count - 1))

        // Center text stack inside the bottom band (slightly lifted above bottom edge for optical balance)
        let centerY = bottomSpace * 0.51
        var currentTopY = centerY + totalHeight / 2.0

        ctx.saveGState()
        ctx.textMatrix = .identity
        if useLightText {
            ctx.setShadow(
                offset: CGSize(width: 0, height: -max(1.0, shortEdge * 0.0012)),
                blur: max(2.0, shortEdge * 0.0045),
                color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.40])
            )
        }

        for item in renderedLines {
            let lineWidth = CGFloat(CTLineGetTypographicBounds(item.line, nil, nil, nil))
            let drawX = (canvasWidth - lineWidth) / 2.0
            let baselineY = currentTopY - item.ascent
            ctx.textPosition = CGPoint(x: drawX, y: baselineY)
            CTLineDraw(item.line, ctx)
            currentTopY -= (item.height + lineGap)
        }

        ctx.restoreGState()
    }

    private static func buildCameraLine(
        brand: String?,
        model: String?,
        fontSize: CGFloat,
        primaryColor: CGColor,
        dividerColor: CGColor
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()

        let brandFont = makeFont(name: "Georgia-Bold", size: fontSize * 1.03)
        let modelFont = makeFont(name: "HelveticaNeue-Bold", size: fontSize)
        let dividerFont = makeFont(name: "HelveticaNeue-Light", size: fontSize * 0.92)

        if let brand, !brand.isEmpty {
            result.append(NSAttributedString(string: brand, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): brandFont,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): primaryColor,
                NSAttributedString.Key(kCTKernAttributeName as String): NSNumber(value: Double(fontSize * 0.09))
            ]))
        }

        if let brand, !brand.isEmpty, let model, !model.isEmpty {
            result.append(NSAttributedString(string: "   |   ", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): dividerFont,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): dividerColor
            ]))
        }

        if let model, !model.isEmpty {
            result.append(NSAttributedString(string: model, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): modelFont,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): primaryColor,
                NSAttributedString.Key(kCTKernAttributeName as String): NSNumber(value: Double(fontSize * 0.02))
            ]))
        }

        return result
    }

    private static func fitAttributedLine(_ attributed: NSAttributedString, maxWidth: CGFloat) -> CTLine {
        let initialLine = CTLineCreateWithAttributedString(attributed)
        let width = CGFloat(CTLineGetTypographicBounds(initialLine, nil, nil, nil))
        guard width > maxWidth, width > 1 else {
            return initialLine
        }

        let scale = max(0.55, maxWidth / width)
        let scaled = NSMutableAttributedString(attributedString: attributed)
        let fullRange = NSRange(location: 0, length: scaled.length)
        scaled.enumerateAttribute(
            NSAttributedString.Key(kCTFontAttributeName as String),
            in: fullRange,
            options: []
        ) { value, range, _ in
            guard let font = value else { return }
            let ctFont = font as! CTFont
            let newSize = CTFontGetSize(ctFont) * scale
            let resized = CTFontCreateCopyWithAttributes(ctFont, newSize, nil, nil)
            scaled.addAttribute(NSAttributedString.Key(kCTFontAttributeName as String), value: resized, range: range)
        }
        return CTLineCreateWithAttributedString(scaled)
    }

    private static func measureLine(_ line: CTLine) -> (line: CTLine, height: CGFloat, ascent: CGFloat, descent: CGFloat) {
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        _ = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        return (line, ascent + descent, ascent, descent)
    }

    private static func makeFont(name: String, size: CGFloat) -> CTFont {
        CTFontCreateWithName(name as CFString, size, nil)
    }
}
