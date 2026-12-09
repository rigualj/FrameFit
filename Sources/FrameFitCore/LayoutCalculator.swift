import Foundation

public enum LayoutCalculator {
    /// Computes exact target canvas and image placement geometry for an already-oriented source image.
    public static func calculate(
        sourceWidth: Int,
        sourceHeight: Int,
        config: ExportConfig
    ) throws -> LayoutPlan {
        guard sourceWidth > 0, sourceHeight > 0 else {
            throw FrameFitError.invalidDimensions(sourceWidth, sourceHeight)
        }

        let srcAspect = Double(sourceWidth) / Double(sourceHeight)
        let marginFraction = min(max(config.galleryMarginPercent, 0.0), 0.25)

        if config.carouselSplit.isEnabled {
            return calculateCarouselSplit(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                srcAspect: srcAspect,
                fitMode: config.fitMode,
                split: config.carouselSplit,
                marginFraction: marginFraction,
                exifFrame: config.exifFrame,
                allowUpscaling: config.allowUpscaling
            )
        }

        if config.exifFrame.isEnabled {
            return calculateExifFrame(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                srcAspect: srcAspect,
                fitMode: config.fitMode,
                marginFraction: marginFraction,
                exifFrame: config.exifFrame,
                allowUpscaling: config.allowUpscaling
            )
        }

        switch config.fitMode {
        case let .smartFit(targetWidth, minAspect, maxAspect):
            return calculateSmartFit(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                srcAspect: srcAspect,
                targetWidth: max(1, targetWidth),
                minAspect: min(minAspect, maxAspect),
                maxAspect: max(minAspect, maxAspect),
                marginFraction: marginFraction,
                allowUpscaling: config.allowUpscaling
            )

        case let .uniformCanvas(width, height):
            let canvasW = max(1, width)
            let canvasH = max(1, height)
            let marginPx = marginFraction > 0
                ? max(1, Int(round(Double(min(canvasW, canvasH)) * marginFraction)))
                : 0
            let availW = max(1, canvasW - 2 * marginPx)
            let availH = max(1, canvasH - 2 * marginPx)
            let fitted = fitSize(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                maxWidth: availW,
                maxHeight: availH,
                allowUpscaling: config.allowUpscaling
            )
            let canvasAspect = Double(canvasW) / Double(canvasH)
            let paddedForAspect = abs(srcAspect - canvasAspect) > 1e-3

            return LayoutPlan(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                canvasWidth: canvasW,
                canvasHeight: canvasH,
                imageWidth: fitted.width,
                imageHeight: fitted.height,
                offsetX: (canvasW - fitted.width) / 2,
                offsetY: (canvasH - fitted.height) / 2,
                paddedForAspectRatio: paddedForAspect
            )

        case let .maxLongEdge(pixels):
            let maxEdge = max(1, pixels)
            if marginFraction <= 0 {
                let fitted = fitSize(
                    sourceWidth: sourceWidth,
                    sourceHeight: sourceHeight,
                    maxWidth: maxEdge,
                    maxHeight: maxEdge,
                    allowUpscaling: config.allowUpscaling
                )
                return LayoutPlan(
                    sourceWidth: sourceWidth,
                    sourceHeight: sourceHeight,
                    canvasWidth: fitted.width,
                    canvasHeight: fitted.height,
                    imageWidth: fitted.width,
                    imageHeight: fitted.height,
                    offsetX: 0,
                    offsetY: 0,
                    paddedForAspectRatio: false
                )
            } else {
                let marginPx = max(1, Int(round(Double(maxEdge) * marginFraction)))
                let availEdge = max(1, maxEdge - 2 * marginPx)
                let fitted = fitSize(
                    sourceWidth: sourceWidth,
                    sourceHeight: sourceHeight,
                    maxWidth: availEdge,
                    maxHeight: availEdge,
                    allowUpscaling: config.allowUpscaling
                )
                let canvasW = fitted.width + 2 * marginPx
                let canvasH = fitted.height + 2 * marginPx
                return LayoutPlan(
                    sourceWidth: sourceWidth,
                    sourceHeight: sourceHeight,
                    canvasWidth: canvasW,
                    canvasHeight: canvasH,
                    imageWidth: fitted.width,
                    imageHeight: fitted.height,
                    offsetX: marginPx,
                    offsetY: marginPx,
                    paddedForAspectRatio: false
                )
            }
        }
    }

    private static func calculateSmartFit(
        sourceWidth: Int,
        sourceHeight: Int,
        srcAspect: Double,
        targetWidth: Int,
        minAspect: Double,
        maxAspect: Double,
        marginFraction: Double,
        allowUpscaling: Bool
    ) -> LayoutPlan {
        let clampedAspect = min(max(srcAspect, minAspect), maxAspect)
        let paddedForAspect = (srcAspect < minAspect - 1e-4) || (srcAspect > maxAspect + 1e-4)

        // When a gallery margin is requested and the image naturally fits inside platform limits,
        // prefer equal-pixel gallery borders on all four sides unless that exceeds platform aspect limits.
        if marginFraction > 0 && !paddedForAspect {
            let marginPx = max(1, Int(round(Double(targetWidth) * marginFraction)))
            let maxImgW = max(1, targetWidth - 2 * marginPx)
            let imgW = allowUpscaling ? maxImgW : min(sourceWidth, maxImgW)
            let imgH = max(1, Int(round(Double(imgW) / srcAspect)))
            let canvasW = imgW + 2 * marginPx
            let canvasH = imgH + 2 * marginPx
            let resultingAspect = Double(canvasW) / Double(canvasH)

            if resultingAspect >= minAspect - 1e-4 && resultingAspect <= maxAspect + 1e-4 {
                return LayoutPlan(
                    sourceWidth: sourceWidth,
                    sourceHeight: sourceHeight,
                    canvasWidth: canvasW,
                    canvasHeight: canvasH,
                    imageWidth: imgW,
                    imageHeight: imgH,
                    offsetX: marginPx,
                    offsetY: marginPx,
                    paddedForAspectRatio: false
                )
            }
        }

        // Standard smart fit (either no margin, or outside platform aspect bounds)
        var canvasW = targetWidth
        var canvasH = max(1, Int(round(Double(canvasW) / clampedAspect)))
        let marginPx = marginFraction > 0
            ? max(1, Int(round(Double(min(canvasW, canvasH)) * marginFraction)))
            : 0
        var availW = max(1, canvasW - 2 * marginPx)
        var availH = max(1, canvasH - 2 * marginPx)

        // If upscaling is disabled and the source image is smaller than the available area,
        // shrink the canvas proportionally while maintaining the platform-valid aspect ratio.
        if !allowUpscaling {
            let scaleX = Double(availW) / Double(sourceWidth)
            let scaleY = Double(availH) / Double(sourceHeight)
            let fitScale = min(scaleX, scaleY)
            if fitScale > 1.0 {
                let downFactor = 1.0 / fitScale
                canvasW = max(sourceWidth + 2 * marginPx, Int(round(Double(canvasW) * downFactor)))
                canvasH = max(sourceHeight + 2 * marginPx, Int(round(Double(canvasH) * downFactor)))
                availW = max(1, canvasW - 2 * marginPx)
                availH = max(1, canvasH - 2 * marginPx)
            }
        }

        let fitted = fitSize(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            maxWidth: availW,
            maxHeight: availH,
            allowUpscaling: allowUpscaling
        )

        return LayoutPlan(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            canvasWidth: canvasW,
            canvasHeight: canvasH,
            imageWidth: fitted.width,
            imageHeight: fitted.height,
            offsetX: (canvasW - fitted.width) / 2,
            offsetY: (canvasH - fitted.height) / 2,
            paddedForAspectRatio: paddedForAspect
        )
    }

    private static func exifFooterFraction(for exifFrame: ExifFrameStyle) -> Double {
        let hasCaption = !(exifFrame.customCaption?.isEmpty ?? true)
        if exifFrame.showLens && hasCaption {
            return 0.185
        } else if exifFrame.showLens || hasCaption {
            return 0.165
        } else {
            return 0.145
        }
    }

    private static func calculateCarouselSplit(
        sourceWidth: Int,
        sourceHeight: Int,
        srcAspect: Double,
        fitMode: FitMode,
        split: CarouselSplitConfig,
        marginFraction: Double,
        exifFrame: ExifFrameStyle,
        allowUpscaling: Bool
    ) -> LayoutPlan {
        let slides = max(2, split.slideCount.rawValue)

        let (slideW, slideH): (Int, Int) = switch fitMode {
        case let .uniformCanvas(width, height):
            (max(1, width), max(1, height))
        case let .smartFit(targetWidth, minAspect, _):
            (max(1, targetWidth), max(1, Int(round(Double(targetWidth) / max(0.5, minAspect)))))
        case let .maxLongEdge(pixels):
            (max(1, Int(round(Double(min(pixels, 1800)) * 0.8))), max(1, min(pixels, 1800)))
        }

        let stripW = slideW * slides
        let stripH = slideH
        let slideShort = Double(min(slideW, slideH))

        let sidePad: Int
        let topPad: Int
        let bottomPad: Int
        let footerH: Int

        if exifFrame.isEnabled {
            let sideFrac = max(0.052, marginFraction)
            let topFrac = max(0.044, marginFraction)
            sidePad = max(1, Int(round(Double(slideW) * sideFrac)))
            topPad = max(1, Int(round(slideShort * topFrac)))
            footerH = max(1, Int(round(slideShort * exifFooterFraction(for: exifFrame))))
            bottomPad = footerH
        } else if marginFraction > 0 {
            let pad = max(1, Int(round(slideShort * marginFraction)))
            sidePad = pad
            topPad = pad
            bottomPad = pad
            footerH = 0
        } else {
            sidePad = 0
            topPad = 0
            bottomPad = 0
            footerH = 0
        }

        let availW = max(1, stripW - 2 * sidePad)
        let availH = max(1, stripH - topPad - bottomPad)

        switch split.fit {
        case .fillEdgeToEdge:
            // Full-bleed across the continuous inner strip box (center-cropped to exact aspect)
            return LayoutPlan(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                canvasWidth: stripW,
                canvasHeight: stripH,
                imageWidth: availW,
                imageHeight: availH,
                offsetX: sidePad,
                offsetY: topPad,
                paddedForAspectRatio: false,
                footerHeight: footerH,
                slideCount: slides
            )

        case .fitUncropped:
            let fitted = fitSize(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                maxWidth: availW,
                maxHeight: availH,
                allowUpscaling: allowUpscaling
            )
            let offsetX = (stripW - fitted.width) / 2
            let offsetY = topPad + (availH - fitted.height) / 2
            return LayoutPlan(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                canvasWidth: stripW,
                canvasHeight: stripH,
                imageWidth: fitted.width,
                imageHeight: fitted.height,
                offsetX: offsetX,
                offsetY: offsetY,
                paddedForAspectRatio: abs(srcAspect - Double(stripW) / Double(stripH)) > 1e-3,
                footerHeight: footerH,
                slideCount: slides
            )
        }
    }

    private static func calculateExifFrame(
        sourceWidth: Int,
        sourceHeight: Int,
        srcAspect: Double,
        fitMode: FitMode,
        marginFraction: Double,
        exifFrame: ExifFrameStyle,
        allowUpscaling: Bool
    ) -> LayoutPlan {
        let sideFrac = max(0.052, marginFraction)
        let topFrac = max(0.044, marginFraction)
        let footerFrac = exifFooterFraction(for: exifFrame)

        switch fitMode {
        case let .uniformCanvas(width, height):
            let canvasW = max(1, width)
            let canvasH = max(1, height)
            let shortEdge = Double(min(canvasW, canvasH))
            let sidePad = max(1, Int(round(Double(canvasW) * sideFrac)))
            let topPad = max(1, Int(round(shortEdge * topFrac)))
            let footerH = max(1, Int(round(shortEdge * footerFrac)))

            let availW = max(1, canvasW - 2 * sidePad)
            let availH = max(1, canvasH - topPad - footerH)
            let fitted = fitSize(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                maxWidth: availW,
                maxHeight: availH,
                allowUpscaling: allowUpscaling
            )
            let offsetX = (canvasW - fitted.width) / 2
            let offsetY = topPad + (availH - fitted.height) / 2
            let canvasAspect = Double(canvasW) / Double(canvasH)
            let paddedForAspect = abs(srcAspect - canvasAspect) > 1e-3

            return LayoutPlan(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                canvasWidth: canvasW,
                canvasHeight: canvasH,
                imageWidth: fitted.width,
                imageHeight: fitted.height,
                offsetX: offsetX,
                offsetY: offsetY,
                paddedForAspectRatio: paddedForAspect,
                footerHeight: footerH
            )

        case let .smartFit(targetWidth, minAspect, maxAspect):
            let minA = min(minAspect, maxAspect)
            let maxA = max(minAspect, maxAspect)
            let canvasW = max(1, targetWidth)
            let sidePad = max(1, Int(round(Double(canvasW) * sideFrac)))
            let topPad = max(1, Int(round(Double(canvasW) * topFrac)))
            let footerH = max(1, Int(round(Double(canvasW) * footerFrac)))

            let maxCanvasH = max(1, Int(round(Double(canvasW) / minA)))
            let minCanvasH = max(1, Int(round(Double(canvasW) / maxA)))

            let availW = max(1, canvasW - 2 * sidePad)
            let tentativeImgW = allowUpscaling ? availW : min(sourceWidth, availW)
            let tentativeImgH = max(1, Int(round(Double(tentativeImgW) / srcAspect)))
            let idealCanvasH = topPad + tentativeImgH + footerH
            let canvasH = min(max(idealCanvasH, minCanvasH), maxCanvasH)

            let availH = max(1, canvasH - topPad - footerH)
            let fitted = fitSize(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                maxWidth: availW,
                maxHeight: availH,
                allowUpscaling: allowUpscaling
            )
            let offsetX = (canvasW - fitted.width) / 2
            let offsetY = topPad + (availH - fitted.height) / 2
            let paddedForAspect = idealCanvasH != canvasH

            return LayoutPlan(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                canvasWidth: canvasW,
                canvasHeight: canvasH,
                imageWidth: fitted.width,
                imageHeight: fitted.height,
                offsetX: offsetX,
                offsetY: offsetY,
                paddedForAspectRatio: paddedForAspect,
                footerHeight: footerH
            )

        case let .maxLongEdge(pixels):
            let maxEdge = max(1, pixels)
            // Solve cleanly so the final framed canvas long edge stays within `maxEdge`
            let sidePad = max(1, Int(round(Double(maxEdge) * sideFrac * 0.85)))
            let topPad = max(1, Int(round(Double(maxEdge) * topFrac * 0.85)))
            let footerH = max(1, Int(round(Double(maxEdge) * footerFrac * 0.85)))
            let availW = max(1, maxEdge - 2 * sidePad)
            let availH = max(1, maxEdge - topPad - footerH)
            let fitted = fitSize(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                maxWidth: availW,
                maxHeight: availH,
                allowUpscaling: allowUpscaling
            )
            let canvasW = fitted.width + 2 * sidePad
            let canvasH = topPad + fitted.height + footerH

            return LayoutPlan(
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                canvasWidth: canvasW,
                canvasHeight: canvasH,
                imageWidth: fitted.width,
                imageHeight: fitted.height,
                offsetX: sidePad,
                offsetY: topPad,
                paddedForAspectRatio: false,
                footerHeight: footerH
            )
        }
    }

    private static func fitSize(
        sourceWidth: Int,
        sourceHeight: Int,
        maxWidth: Int,
        maxHeight: Int,
        allowUpscaling: Bool
    ) -> (width: Int, height: Int) {
        let scaleX = Double(maxWidth) / Double(sourceWidth)
        let scaleY = Double(maxHeight) / Double(sourceHeight)
        let rawScale = min(scaleX, scaleY)
        let scale = allowUpscaling ? rawScale : min(rawScale, 1.0)

        if abs(scale - 1.0) < 1e-9 {
            return (sourceWidth, sourceHeight)
        }

        if scaleX <= scaleY && (allowUpscaling || scaleX <= 1.0) {
            let w = maxWidth
            let h = min(maxHeight, max(1, Int(round(Double(sourceHeight) * scale))))
            return (w, h)
        } else if scaleY < scaleX && (allowUpscaling || scaleY <= 1.0) {
            let h = maxHeight
            let w = min(maxWidth, max(1, Int(round(Double(sourceWidth) * scale))))
            return (w, h)
        } else {
            let w = min(maxWidth, max(1, Int(round(Double(sourceWidth) * scale))))
            let h = min(maxHeight, max(1, Int(round(Double(sourceHeight) * scale))))
            return (w, h)
        }
    }
}
