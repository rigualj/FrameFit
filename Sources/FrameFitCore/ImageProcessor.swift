import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct ImageMetadataSummary: Sendable {
    public let width: Int
    public let height: Int
    public let orientation: UInt32
    public let colorProfileName: String?
    public let fileSize: Int64
    public let shotInfo: ExifShotInfo
}

public final class ImageProcessor: Sendable {
    public init() {}

    /// Reads oriented pixel dimensions and basic metadata without decoding the entire pixel buffer.
    public func inspectImage(at url: URL) throws -> ImageMetadataSummary {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw FrameFitError.unreadableImage(url)
        }
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            throw FrameFitError.unreadableImage(url)
        }

        let rawW = (props[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let rawH = (props[kCGImagePropertyPixelHeight] as? Int) ?? 0
        guard rawW > 0, rawH > 0 else {
            throw FrameFitError.unreadableImage(url)
        }

        let orientation = extractOrientation(from: props)
        let swapsAxes = (orientation >= 5 && orientation <= 8)
        let orientedW = swapsAxes ? rawH : rawW
        let orientedH = swapsAxes ? rawW : rawH
        let profileName = props[kCGImagePropertyProfileName] as? String
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0

        return ImageMetadataSummary(
            width: orientedW,
            height: orientedH,
            orientation: orientation,
            colorProfileName: profileName,
            fileSize: fileSize,
            shotInfo: ExifExtractor.extract(from: props)
        )
    }

    /// Resolves the output slide URLs for a single file (1 URL normally, or `_01`, `_02`, `_03` when split).
    public static func slideOutputURLs(for baseDestinationURL: URL, slideCount: Int) -> [URL] {
        guard slideCount > 1 else { return [baseDestinationURL] }
        let dir = baseDestinationURL.deletingLastPathComponent()
        let ext = baseDestinationURL.pathExtension
        let stem = baseDestinationURL.deletingPathExtension().lastPathComponent
        return (1...slideCount).map { idx in
            let suffix = String(format: "_%02d", idx)
            return dir.appendingPathComponent("\(stem)\(suffix).\(ext)", isDirectory: false)
        }
    }

    /// Processes a single image file and writes the resulting output(s) to `destinationURL`
    /// (or `<stem>_01.<ext>`, `<stem>_02.<ext>`, ... when Seamless Carousel Split is enabled).
    public func processFile(
        at sourceURL: URL,
        to destinationURL: URL,
        config: ExportConfig
    ) throws -> ImageProcessResult {
        let startTime = CFAbsoluteTimeGetCurrent()
        let sourceSize = (try? FileManager.default.attributesOfItem(atPath: sourceURL.path)[.size] as? Int64) ?? 0
        let slideCount = config.carouselSplit.isEnabled ? config.carouselSplit.slideCount.rawValue : 1
        let targetURLs = Self.slideOutputURLs(for: destinationURL, slideCount: slideCount)

        if config.skipExisting,
           targetURLs.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) {
            let meta = try inspectImage(at: sourceURL)
            let layout = try LayoutCalculator.calculate(
                sourceWidth: meta.width,
                sourceHeight: meta.height,
                config: config
            )
            let existingSize = targetURLs.reduce(Int64(0)) { acc, url in
                acc + ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0)
            }
            return ImageProcessResult(
                sourceURL: sourceURL,
                outputURL: targetURLs[0],
                outputURLs: targetURLs,
                layout: layout,
                sourceFileSize: sourceSize,
                outputFileSize: existingSize,
                durationSeconds: CFAbsoluteTimeGetCurrent() - startTime,
                skipped: true
            )
        }

        let rendered = try renderImage(from: sourceURL, config: config)

        if slideCount > 1 {
            let slideW = rendered.layout.slideWidth
            let slideH = rendered.layout.canvasHeight
            let perSlideLayout = LayoutPlan(
                sourceWidth: rendered.layout.sourceWidth,
                sourceHeight: rendered.layout.sourceHeight,
                canvasWidth: slideW,
                canvasHeight: slideH,
                imageWidth: slideW,
                imageHeight: slideH,
                offsetX: 0,
                offsetY: 0,
                paddedForAspectRatio: rendered.layout.paddedForAspectRatio,
                footerHeight: rendered.layout.footerHeight,
                slideCount: 1
            )

            for idx in 0..<slideCount {
                let sliceRect = CGRect(x: idx * slideW, y: 0, width: slideW, height: slideH)
                guard let slice = rendered.cgImage.cropping(to: sliceRect) else {
                    throw FrameFitError.bufferAllocationFailed
                }
                try writeOutput(
                    cgImage: slice,
                    sourceProperties: rendered.sourceProperties,
                    layout: perSlideLayout,
                    to: targetURLs[idx],
                    config: config
                )
            }
        } else {
            try writeOutput(
                cgImage: rendered.cgImage,
                sourceProperties: rendered.sourceProperties,
                layout: rendered.layout,
                to: targetURLs[0],
                config: config
            )
        }

        let totalOutputSize = targetURLs.reduce(Int64(0)) { acc, url in
            acc + ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0)
        }
        return ImageProcessResult(
            sourceURL: sourceURL,
            outputURL: targetURLs[0],
            outputURLs: targetURLs,
            layout: rendered.layout,
            sourceFileSize: sourceSize,
            outputFileSize: totalOutputSize,
            durationSeconds: CFAbsoluteTimeGetCurrent() - startTime,
            skipped: false
        )
    }

    /// Renders an in-memory CGImage preview using the exact same color-managed pipeline as export.
    public func renderPreview(
        from sourceURL: URL,
        config: ExportConfig,
        maxCanvasDimension: Int = 1400
    ) throws -> (image: CGImage, layout: LayoutPlan) {
        let rendered = try renderImage(
            from: sourceURL,
            config: config,
            previewScaleCap: maxCanvasDimension
        )
        return (rendered.cgImage, rendered.layout)
    }

    // MARK: - Core Pipeline

    private struct RenderedOutput {
        let cgImage: CGImage
        let layout: LayoutPlan
        let sourceProperties: [CFString: Any]
    }

    private func renderImage(
        from sourceURL: URL,
        config: ExportConfig,
        previewScaleCap: Int? = nil
    ) throws -> RenderedOutput {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else {
            throw FrameFitError.unreadableImage(sourceURL)
        }
        let sourceProperties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let orientation = extractOrientation(from: sourceProperties)

        let decodeOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: false
        ]
        guard let decodedCGImage = CGImageSourceCreateImageAtIndex(source, 0, decodeOptions as CFDictionary) else {
            throw FrameFitError.unreadableImage(sourceURL)
        }

        guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let linearSRGBSpace = CGColorSpace(name: CGColorSpace.linearSRGB),
              let extendedLinearSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else {
            throw FrameFitError.colorSpaceUnavailable
        }

        let targetOutputSpace: CGColorSpace
        let workingLinearSpace: CGColorSpace
        if config.convertToSRGB {
            targetOutputSpace = srgbSpace
            workingLinearSpace = linearSRGBSpace
        } else if let originalSpace = decodedCGImage.colorSpace, originalSpace.model == .rgb {
            targetOutputSpace = originalSpace
            workingLinearSpace = extendedLinearSpace
        } else {
            targetOutputSpace = srgbSpace
            workingLinearSpace = linearSRGBSpace
        }

        // 1. Decode into 32-bit float linear-light RGBA buffer (ColorSync managed)
        var linearBuffer = try makeLinearFloatBuffer(from: decodedCGImage, linearSpace: workingLinearSpace)
        var linearBufferOwned = true
        defer {
            if linearBufferOwned {
                free(linearBuffer.data)
            }
        }

        // 2. Apply lossless EXIF orientation so pixels are strictly upright
        if orientation != 1 {
            let oriented = try applyExifOrientation(orientation, to: linearBuffer)
            free(linearBuffer.data)
            linearBuffer = oriented
        }

        let orientedW = Int(linearBuffer.width)
        let orientedH = Int(linearBuffer.height)

        // 3. Calculate exact layout geometry
        let fullLayout = try LayoutCalculator.calculate(
            sourceWidth: orientedW,
            sourceHeight: orientedH,
            config: config
        )

        // Optionally cap working dimensions for fast interactive preview while keeping exact layout proportions
        let renderLayout: LayoutPlan
        if let cap = previewScaleCap, max(fullLayout.canvasWidth, fullLayout.canvasHeight) > cap {
            let factor = Double(cap) / Double(max(fullLayout.canvasWidth, fullLayout.canvasHeight))
            let slides = fullLayout.slideCount
            let rawCW = max(slides, Int(round(Double(fullLayout.canvasWidth) * factor)))
            let cw = max(slides, (rawCW / slides) * slides)
            let ch = max(1, Int(round(Double(fullLayout.canvasHeight) * factor)))
            let iw = max(1, min(cw, Int(round(Double(fullLayout.imageWidth) * factor))))
            let ih = max(1, min(ch, Int(round(Double(fullLayout.imageHeight) * factor))))
            let ox = min(cw - iw, max(0, Int(round(Double(fullLayout.offsetX) * factor))))
            let oy = min(ch - ih, max(0, Int(round(Double(fullLayout.offsetY) * factor))))
            let fh = max(0, Int(round(Double(fullLayout.footerHeight) * factor)))
            renderLayout = LayoutPlan(
                sourceWidth: fullLayout.sourceWidth,
                sourceHeight: fullLayout.sourceHeight,
                canvasWidth: cw,
                canvasHeight: ch,
                imageWidth: iw,
                imageHeight: ih,
                offsetX: ox,
                offsetY: oy,
                paddedForAspectRatio: fullLayout.paddedForAspectRatio,
                footerHeight: fh,
                slideCount: slides
            )
        } else {
            renderLayout = fullLayout
        }

        // 3b. For Full-Bleed Carousel Split, crop linear float buffer to exact strip aspect with pan offset before Lanczos5
        var scaleSourceBuffer = linearBuffer
        if config.carouselSplit.isEnabled && config.carouselSplit.fit == .fillEdgeToEdge {
            scaleSourceBuffer = croppedSubBuffer(
                of: linearBuffer,
                targetAspect: Double(renderLayout.imageWidth) / Double(max(1, renderLayout.imageHeight)),
                pan: config.carouselSplit.cropPan
            )
        }

        // 4. Linear-light Lanczos5 resampling (kvImageHighQualityResampling)
        var resizedLinear: vImage_Buffer
        if renderLayout.imageWidth != Int(scaleSourceBuffer.width) || renderLayout.imageHeight != Int(scaleSourceBuffer.height) {
            resizedLinear = try allocateFloatBuffer(width: renderLayout.imageWidth, height: renderLayout.imageHeight)
            let err = vImageScale_ARGBFFFF(
                &scaleSourceBuffer,
                &resizedLinear,
                nil,
                vImage_Flags(kvImageHighQualityResampling)
            )
            if err != kvImageNoError {
                free(resizedLinear.data)
                throw FrameFitError.vImageError(Int(err), "Lanczos5 linear resampling")
            }
            free(linearBuffer.data)
            linearBufferOwned = false
        } else if scaleSourceBuffer.data != linearBuffer.data || scaleSourceBuffer.width != linearBuffer.width || scaleSourceBuffer.height != linearBuffer.height {
            // Copy cropped sub-region into owned buffer
            resizedLinear = try copyFloatSubBuffer(scaleSourceBuffer)
            free(linearBuffer.data)
            linearBufferOwned = false
        } else {
            resizedLinear = linearBuffer
            linearBufferOwned = false
        }
        defer {
            free(resizedLinear.data)
        }

        // Clamp linear values when targeting standard sRGB to remove tiny Lanczos ringing undershoot/overshoot
        if config.convertToSRGB {
            clampFloatBuffer(&resizedLinear, minVal: 0.0, maxVal: 1.0)
        }

        // 5. Convert from linear light to gamma-encoded target RGB float32
        var perceptualFloat = try convertFloatBufferColorSpace(
            source: resizedLinear,
            from: workingLinearSpace,
            to: targetOutputSpace
        )
        defer {
            free(perceptualFloat.data)
        }
        clampFloatBuffer(&perceptualFloat, minVal: 0.0, maxVal: 1.0)

        // 6. Subtle luminance-only output sharpening in perceptual space (zero color fringing)
        if let sharpParams = config.sharpening.parameters {
            applyLuminanceUnsharpMask(to: &perceptualFloat, params: sharpParams)
        }

        // 7. Quantize to 8-bit sRGB with subtle TPDF dithering + composite on solid border or EXIF frame
        let compositedCGImage: CGImage
        if config.exifFrame.isEnabled {
            let foregroundOnlyLayout = LayoutPlan(
                sourceWidth: renderLayout.sourceWidth,
                sourceHeight: renderLayout.sourceHeight,
                canvasWidth: renderLayout.imageWidth,
                canvasHeight: renderLayout.imageHeight,
                imageWidth: renderLayout.imageWidth,
                imageHeight: renderLayout.imageHeight,
                offsetX: 0,
                offsetY: 0,
                paddedForAspectRatio: false,
                footerHeight: 0,
                slideCount: 1
            )
            let sharpForeground = try buildFinalCGImage(
                from: perceptualFloat,
                layout: foregroundOnlyLayout,
                borderColor: config.borderColor,
                colorSpace: targetOutputSpace
            )
            let shotInfo = ExifExtractor.extract(from: sourceProperties)
            compositedCGImage = try ExifFrameRenderer.render(
                foregroundImage: sharpForeground,
                layout: renderLayout,
                shotInfo: shotInfo,
                style: config.exifFrame,
                borderColor: config.borderColor,
                colorSpace: targetOutputSpace
            )
        } else {
            compositedCGImage = try buildFinalCGImage(
                from: perceptualFloat,
                layout: renderLayout,
                borderColor: config.borderColor,
                colorSpace: targetOutputSpace
            )
        }

        // 8. Optional composition grid overlay (clipped cleanly to photo area & rounded corners)
        let finalCGImage: CGImage
        if config.compositionGrid.isEnabled {
            finalCGImage = try CompositionGridRenderer.render(
                onto: compositedCGImage,
                layout: renderLayout,
                style: config.compositionGrid,
                exifFrame: config.exifFrame,
                colorSpace: targetOutputSpace
            )
        } else {
            finalCGImage = compositedCGImage
        }

        return RenderedOutput(
            cgImage: finalCGImage,
            layout: fullLayout,
            sourceProperties: sourceProperties
        )
    }

    // MARK: - Buffer Helpers

    /// Returns a zero-copy vImage_Buffer view inside `source` matching `targetAspect`,
    /// positioned by `pan` (`-1.0` = top/left edge, `0.0` = center, `+1.0` = bottom/right edge).
    private func croppedSubBuffer(
        of source: vImage_Buffer,
        targetAspect: Double,
        pan: CropPanOffset
    ) -> vImage_Buffer {
        let srcW = Int(source.width)
        let srcH = Int(source.height)
        let srcAspect = Double(srcW) / Double(max(1, srcH))

        let cropW: Int
        let cropH: Int
        if srcAspect > targetAspect {
            // Source is wider than target strip -> horizontal crop slack
            cropH = srcH
            cropW = max(1, min(srcW, Int(round(Double(srcH) * targetAspect))))
        } else {
            // Source is taller than target strip -> vertical crop slack
            cropW = srcW
            cropH = max(1, min(srcH, Int(round(Double(srcW) / targetAspect))))
        }

        let maxStartX = max(0, srcW - cropW)
        let maxStartY = max(0, srcH - cropH)
        let normX = (min(max(pan.x, -1.0), 1.0) + 1.0) * 0.5
        let normY = (min(max(pan.y, -1.0), 1.0) + 1.0) * 0.5
        let startX = min(maxStartX, max(0, Int(round(Double(maxStartX) * normX))))
        let startY = min(maxStartY, max(0, Int(round(Double(maxStartY) * normY))))

        let byteOffset = startY * source.rowBytes + startX * 16 // 4 floats * 4 bytes per pixel
        return vImage_Buffer(
            data: source.data.advanced(by: byteOffset),
            height: vImagePixelCount(cropH),
            width: vImagePixelCount(cropW),
            rowBytes: source.rowBytes
        )
    }

    private func copyFloatSubBuffer(_ source: vImage_Buffer) throws -> vImage_Buffer {
        let w = Int(source.width)
        let h = Int(source.height)
        let dst = try allocateFloatBuffer(width: w, height: h)
        let copyBytesPerRow = w * 16
        for y in 0..<h {
            memcpy(
                dst.data.advanced(by: y * dst.rowBytes),
                source.data.advanced(by: y * source.rowBytes),
                copyBytesPerRow
            )
        }
        return dst
    }

    private func floatBitmapInfo() -> CGBitmapInfo {
        CGBitmapInfo(
            rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
                | CGBitmapInfo.floatComponents.rawValue
                | CGBitmapInfo.byteOrder32Little.rawValue
        )
    }

    private func allocateFloatBuffer(width: Int, height: Int) throws -> vImage_Buffer {
        var buffer = vImage_Buffer()
        let err = vImageBuffer_Init(
            &buffer,
            vImagePixelCount(height),
            vImagePixelCount(width),
            128,
            vImage_Flags(kvImageNoFlags)
        )
        guard err == kvImageNoError, buffer.data != nil else {
            throw FrameFitError.bufferAllocationFailed
        }
        return buffer
    }

    private func makeLinearFloatBuffer(
        from cgImage: CGImage,
        linearSpace: CGColorSpace
    ) throws -> vImage_Buffer {
        var format = vImage_CGImageFormat(
            bitsPerComponent: 32,
            bitsPerPixel: 128,
            colorSpace: Unmanaged.passUnretained(linearSpace),
            bitmapInfo: floatBitmapInfo(),
            version: 0,
            decode: nil,
            renderingIntent: .relativeColorimetric
        )

        var buffer = vImage_Buffer()
        let err = vImageBuffer_InitWithCGImage(
            &buffer,
            &format,
            nil,
            cgImage,
            vImage_Flags(kvImageNoFlags)
        )
        guard err == kvImageNoError, buffer.data != nil else {
            throw FrameFitError.vImageError(Int(err), "decode to linear float32")
        }
        return buffer
    }

    private func convertFloatBufferColorSpace(
        source: vImage_Buffer,
        from sourceSpace: CGColorSpace,
        to destSpace: CGColorSpace
    ) throws -> vImage_Buffer {
        var srcFormat = vImage_CGImageFormat(
            bitsPerComponent: 32,
            bitsPerPixel: 128,
            colorSpace: Unmanaged.passUnretained(sourceSpace),
            bitmapInfo: floatBitmapInfo(),
            version: 0,
            decode: nil,
            renderingIntent: .relativeColorimetric
        )
        var dstFormat = vImage_CGImageFormat(
            bitsPerComponent: 32,
            bitsPerPixel: 128,
            colorSpace: Unmanaged.passUnretained(destSpace),
            bitmapInfo: floatBitmapInfo(),
            version: 0,
            decode: nil,
            renderingIntent: .relativeColorimetric
        )

        var converterErr = kvImageNoError
        guard let converter = vImageConverter_CreateWithCGImageFormat(
            &srcFormat,
            &dstFormat,
            nil,
            vImage_Flags(kvImageNoFlags),
            &converterErr
        )?.takeRetainedValue(), converterErr == kvImageNoError else {
            throw FrameFitError.vImageError(Int(converterErr), "create linear-to-sRGB converter")
        }

        var dst = try allocateFloatBuffer(width: Int(source.width), height: Int(source.height))
        var srcCopy = source
        let convertErr = vImageConvert_AnyToAny(
            converter,
            &srcCopy,
            &dst,
            nil,
            vImage_Flags(kvImageNoFlags)
        )
        guard convertErr == kvImageNoError else {
            free(dst.data)
            throw FrameFitError.vImageError(Int(convertErr), "convert linear to sRGB")
        }
        return dst
    }

    private func clampFloatBuffer(_ buffer: inout vImage_Buffer, minVal: Float, maxVal: Float) {
        let width = Int(buffer.width)
        let height = Int(buffer.height)
        let floatsPerRow = buffer.rowBytes / MemoryLayout<Float>.stride
        let activeFloatsPerRow = width * 4
        let basePtr = buffer.data.assumingMemoryBound(to: Float.self)

        var low = minVal
        var high = maxVal
        for y in 0..<height {
            let rowPtr = basePtr.advanced(by: y * floatsPerRow)
            vDSP_vclip(rowPtr, 1, &low, &high, rowPtr, 1, vDSP_Length(activeFloatsPerRow))
        }
    }

    // MARK: - Lossless EXIF Orientation (1...8)

    private func extractOrientation(from properties: [CFString: Any]) -> UInt32 {
        if let raw = properties[kCGImagePropertyOrientation] as? UInt32, (1...8).contains(raw) {
            return raw
        }
        if let num = properties[kCGImagePropertyOrientation] as? NSNumber {
            let val = num.uint32Value
            if (1...8).contains(val) { return val }
        }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           let num = tiff[kCGImagePropertyTIFFOrientation] as? NSNumber {
            let val = num.uint32Value
            if (1...8).contains(val) { return val }
        }
        return 1
    }

    private func applyExifOrientation(_ orientation: UInt32, to source: vImage_Buffer) throws -> vImage_Buffer {
        var src = source
        let w = Int(source.width)
        let h = Int(source.height)
        var backColor: [Float] = [0, 0, 0, 1]

        func rotate90(_ rotationConstant: Int) throws -> vImage_Buffer {
            let swaps = (rotationConstant == kRotate90DegreesClockwise || rotationConstant == kRotate90DegreesCounterClockwise)
            var out = try allocateFloatBuffer(width: swaps ? h : w, height: swaps ? w : h)
            let err = vImageRotate90_ARGBFFFF(&src, &out, UInt8(rotationConstant), &backColor, vImage_Flags(kvImageNoFlags))
            if err != kvImageNoError {
                free(out.data)
                throw FrameFitError.vImageError(Int(err), "EXIF rotate")
            }
            return out
        }

        func reflectHorizontal(_ input: vImage_Buffer) throws -> vImage_Buffer {
            var inp = input
            var out = try allocateFloatBuffer(width: Int(input.width), height: Int(input.height))
            let err = vImageHorizontalReflect_ARGBFFFF(&inp, &out, vImage_Flags(kvImageNoFlags))
            if err != kvImageNoError {
                free(out.data)
                throw FrameFitError.vImageError(Int(err), "EXIF horizontal flip")
            }
            return out
        }

        func reflectVertical(_ input: vImage_Buffer) throws -> vImage_Buffer {
            var inp = input
            var out = try allocateFloatBuffer(width: Int(input.width), height: Int(input.height))
            let err = vImageVerticalReflect_ARGBFFFF(&inp, &out, vImage_Flags(kvImageNoFlags))
            if err != kvImageNoError {
                free(out.data)
                throw FrameFitError.vImageError(Int(err), "EXIF vertical flip")
            }
            return out
        }

        switch orientation {
        case 2: // .upMirrored
            return try reflectHorizontal(src)
        case 3: // .down
            return try rotate90(kRotate180DegreesClockwise)
        case 4: // .downMirrored
            return try reflectVertical(src)
        case 5: // .leftMirrored -> Rotate 90 CW then Horizontal Flip
            let rotated = try rotate90(kRotate90DegreesClockwise)
            defer { free(rotated.data) }
            return try reflectHorizontal(rotated)
        case 6: // .right -> Rotate 90 CW
            return try rotate90(kRotate90DegreesClockwise)
        case 7: // .rightMirrored -> Rotate 90 CCW then Horizontal Flip
            let rotated = try rotate90(kRotate90DegreesCounterClockwise)
            defer { free(rotated.data) }
            return try reflectHorizontal(rotated)
        case 8: // .left -> Rotate 90 CCW
            return try rotate90(kRotate90DegreesCounterClockwise)
        default:
            return src
        }
    }

    // MARK: - Luminance-Only Dual-Frequency Screen Sharpening

    /// Applies photographer-grade dual-frequency luminance sharpening in perceptual sRGB space:
    /// 1. Tight fine-radius acutance (`params.radius`, ~0.5px) restores crisp pixel-level micro-detail.
    /// 2. Subtle secondary local-clarity pass (`2.1 * radius`) adds micro-contrast depth.
    /// 3. Smoothstep noise mask leaves flat skies and bokeh untouched while giving real edges 100% boost.
    /// 4. Asymmetric halo suppression + soft overshoot clamp prevents bright white ringing outlines.
    /// 5. Highlight/shadow roll-off prevents highlight clipping and shadow noise amplification.
    private func applyLuminanceUnsharpMask(
        to buffer: inout vImage_Buffer,
        params: SharpeningLevel.Parameters
    ) {
        let width = Int(buffer.width)
        let height = Int(buffer.height)
        guard width >= 3, height >= 3 else { return }

        let count = width * height
        let floatsPerRow = buffer.rowBytes / MemoryLayout<Float>.stride
        let basePtr = buffer.data.assumingMemoryBound(to: Float.self)

        // 1. Extract Rec.709 luminance plane
        var lum = [Float](repeating: 0, count: count)
        lum.withUnsafeMutableBufferPointer { lumBuf in
            for y in 0..<height {
                let row = basePtr.advanced(by: y * floatsPerRow)
                let lumRowOffset = y * width
                for x in 0..<width {
                    let px = x * 4
                    lumBuf[lumRowOffset + x] = 0.2126 * row[px] + 0.7152 * row[px + 1] + 0.0722 * row[px + 2]
                }
            }
        }

        var temp = [Float](repeating: 0, count: count)
        var fineBlurred = [Float](repeating: 0, count: count)

        // 2. Fine-radius Gaussian blur (micro-acutance)
        gaussianBlurPlanar(
            source: lum,
            temp: &temp,
            destination: &fineBlurred,
            width: width,
            height: height,
            sigma: Float(params.radius)
        )

        // 3. Optional secondary wider blur (subtle local clarity)
        let useClarity = params.clarityRatio > 0.001
        var clarityBlurred = [Float]()
        if useClarity {
            clarityBlurred = [Float](repeating: 0, count: count)
            gaussianBlurPlanar(
                source: lum,
                temp: &temp,
                destination: &clarityBlurred,
                width: width,
                height: height,
                sigma: Float(params.radius * 2.1)
            )
        }

        // 4. Combine detail passes with smoothstep noise mask, asymmetric halo suppression, and tone roll-off
        let amount = Float(params.amount)
        let clarityAmount = Float(params.amount * params.clarityRatio)
        let threshold = Float(params.threshold)
        let fineEdge0 = threshold * 0.5
        let fineEdge1 = max(fineEdge0 + 0.0005, threshold * 2.5)
        let clarityEdge0 = threshold * 1.4
        let clarityEdge1 = max(clarityEdge0 + 0.001, threshold * 4.5)
        let posHaloFactor = Float(params.positiveHaloFactor)

        lum.withUnsafeBufferPointer { lumBuf in
            fineBlurred.withUnsafeBufferPointer { fineBuf in
                clarityBlurred.withUnsafeBufferPointer { clarityBuf in
                    for y in 0..<height {
                        let row = basePtr.advanced(by: y * floatsPerRow)
                        let rowStart = y * width
                        for x in 0..<width {
                            let idx = rowStart + x
                            let yVal = lumBuf[idx]

                            // Fine acutance detail
                            let fineDiff = yVal - fineBuf[idx]
                            let fineMask = smoothstep(edge0: fineEdge0, edge1: fineEdge1, x: abs(fineDiff))
                            var delta = fineDiff * fineMask * amount

                            // Subtle local clarity detail
                            if useClarity {
                                let clarityDiff = yVal - clarityBuf[idx]
                                let clarityMask = smoothstep(edge0: clarityEdge0, edge1: clarityEdge1, x: abs(clarityDiff))
                                delta += clarityDiff * clarityMask * clarityAmount
                            }

                            guard abs(delta) > 1e-6 else { continue }

                            // Asymmetric halo control + smooth hyperbolic overshoot limit
                            if delta > 0 {
                                let scaled = delta * posHaloFactor
                                let limit: Float = 0.20
                                delta = (scaled * limit) / (scaled + limit)
                            } else {
                                let mag = -delta
                                let limit: Float = 0.26
                                delta = -((mag * limit) / (mag + limit))
                            }

                            // Gentle highlight & deep-shadow roll-off
                            let highlightGuard = 1.0 - smoothstep(edge0: 0.93, edge1: 1.0, x: yVal)
                            let shadowGuard = smoothstep(edge0: 0.0, edge1: 0.05, x: yVal)
                            delta *= (0.25 + 0.75 * highlightGuard * shadowGuard)

                            let px = x * 4
                            row[px] = min(max(row[px] + delta, 0.0), 1.0)
                            row[px + 1] = min(max(row[px + 1] + delta, 0.0), 1.0)
                            row[px + 2] = min(max(row[px + 2] + delta, 0.0), 1.0)
                        }
                    }
                }
            }
        }
    }

    @inline(__always)
    private func smoothstep(edge0: Float, edge1: Float, x: Float) -> Float {
        if x <= edge0 { return 0.0 }
        if x >= edge1 { return 1.0 }
        let t = (x - edge0) / (edge1 - edge0)
        return t * t * (3.0 - 2.0 * t)
    }

    private func gaussianBlurPlanar(
        source: [Float],
        temp: inout [Float],
        destination: inout [Float],
        width: Int,
        height: Int,
        sigma: Float
    ) {
        let radius = max(1, Int(ceil(sigma * 3.0)))
        var kernel = [Float](repeating: 0, count: radius * 2 + 1)
        var sum: Float = 0
        let invTwoSigmaSq = 1.0 / (2.0 * sigma * sigma)
        for i in -radius...radius {
            let weight = exp(-Float(i * i) * invTwoSigmaSq)
            kernel[i + radius] = weight
            sum += weight
        }
        for i in 0..<kernel.count {
            kernel[i] /= sum
        }

        source.withUnsafeBufferPointer { srcBuf in
            temp.withUnsafeMutableBufferPointer { dstBuf in
                kernel.withUnsafeBufferPointer { kBuf in
                    for y in 0..<height {
                        let rowStart = y * width
                        for x in 0..<width {
                            var acc: Float = 0
                            for k in -radius...radius {
                                let sx = min(max(x + k, 0), width - 1)
                                acc += srcBuf[rowStart + sx] * kBuf[k + radius]
                            }
                            dstBuf[rowStart + x] = acc
                        }
                    }
                }
            }
        }

        temp.withUnsafeBufferPointer { srcBuf in
            destination.withUnsafeMutableBufferPointer { dstBuf in
                kernel.withUnsafeBufferPointer { kBuf in
                    for y in 0..<height {
                        let rowStart = y * width
                        for x in 0..<width {
                            var acc: Float = 0
                            for k in -radius...radius {
                                let sy = min(max(y + k, 0), height - 1)
                                acc += srcBuf[sy * width + x] * kBuf[k + radius]
                            }
                            dstBuf[rowStart + x] = acc
                        }
                    }
                }
            }
        }
    }

    // MARK: - 8-Bit TPDF Dithering & Border Compositing

    private func buildFinalCGImage(
        from perceptualFloat: vImage_Buffer,
        layout: LayoutPlan,
        borderColor: BorderColor,
        colorSpace: CGColorSpace
    ) throws -> CGImage {
        let canvasW = layout.canvasWidth
        let canvasH = layout.canvasHeight
        let imgW = layout.imageWidth
        let imgH = layout.imageHeight
        let bytesPerRow = canvasW * 4
        let totalBytes = bytesPerRow * canvasH

        var canvasBytes = Data(count: totalBytes)
        let floatsPerRow = perceptualFloat.rowBytes / MemoryLayout<Float>.stride
        let srcPtr = perceptualFloat.data.assumingMemoryBound(to: Float.self)

        canvasBytes.withUnsafeMutableBytes { rawBuffer in
            let dst = rawBuffer.bindMemory(to: UInt8.self).baseAddress!

            // Fill canvas with border color if borders exist
            if layout.hasBorders {
                let r = borderColor.red
                let g = borderColor.green
                let b = borderColor.blue
                let pixelCount = canvasW * canvasH
                for i in 0..<pixelCount {
                    let p = i * 4
                    dst[p] = r
                    dst[p + 1] = g
                    dst[p + 2] = b
                    dst[p + 3] = 255
                }
            }

            // Quantize float32 [0, 1] -> UInt8 [0, 255] with deterministic TPDF dither
            // to eliminate subtle 8-bit banding in smooth sky/backdrop gradients.
            let offsetX = layout.offsetX
            let offsetY = layout.offsetY

            for y in 0..<imgH {
                let srcRow = srcPtr.advanced(by: y * floatsPerRow)
                let dstRow = dst.advanced(by: (y + offsetY) * bytesPerRow + offsetX * 4)

                for x in 0..<imgW {
                    // Deterministic triangular PDF noise in [-0.5, +0.5] LSB
                    let dither = deterministicTPDF(x: x, y: y)
                    let sp = x * 4
                    let dp = x * 4

                    let r = srcRow[sp] * 255.0 + dither
                    let g = srcRow[sp + 1] * 255.0 + dither
                    let b = srcRow[sp + 2] * 255.0 + dither

                    dstRow[dp] = UInt8(min(max(Int(r.rounded()), 0), 255))
                    dstRow[dp + 1] = UInt8(min(max(Int(g.rounded()), 0), 255))
                    dstRow[dp + 2] = UInt8(min(max(Int(b.rounded()), 0), 255))
                    dstRow[dp + 3] = 255
                }
            }
        }

        guard let provider = CGDataProvider(data: canvasBytes as CFData) else {
            throw FrameFitError.bufferAllocationFailed
        }

        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
        guard let cgImage = CGImage(
            width: canvasW,
            height: canvasH,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .relativeColorimetric
        ) else {
            throw FrameFitError.bufferAllocationFailed
        }

        return cgImage
    }

    /// Fast, deterministic triangular-PDF noise in [-0.5, 0.5] per pixel coordinate.
    @inline(__always)
    private func deterministicTPDF(x: Int, y: Int) -> Float {
        var h1 = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263)
        h1 = (h1 ^ (h1 >> 13)) &* 1274126177
        h1 ^= (h1 >> 16)

        var h2 = UInt32(truncatingIfNeeded: (x ^ 0x5bd1e995) &* 668265263 &+ (y ^ 0x1b873593) &* 374761393)
        h2 = (h2 ^ (h2 >> 13)) &* 1274126177
        h2 ^= (h2 >> 16)

        let u1 = Float(h1 & 0xFFFF) / 65535.0
        let u2 = Float(h2 & 0xFFFF) / 65535.0
        return (u1 - u2) * 0.5
    }

    // MARK: - Metadata Filtering & Output Encoding

    private func writeOutput(
        cgImage: CGImage,
        sourceProperties: [CFString: Any],
        layout: LayoutPlan,
        to destinationURL: URL,
        config: ExportConfig
    ) throws {
        let parentDir = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)

        let uti: CFString = switch config.outputFormat {
        case .jpegFullChroma, .jpegBalanced:
            UTType.jpeg.identifier as CFString
        case .pngLossless:
            UTType.png.identifier as CFString
        }

        guard let destination = CGImageDestinationCreateWithURL(
            destinationURL as CFURL,
            uti,
            1,
            nil
        ) else {
            throw FrameFitError.destinationCreationFailed(destinationURL)
        }

        let properties = buildDestinationProperties(
            sourceProperties: sourceProperties,
            layout: layout,
            config: config
        )

        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw FrameFitError.imageEncodeFailed(destinationURL)
        }
    }

    private func effectiveJPEGQuality(for config: ExportConfig) -> Double? {
        switch config.outputFormat {
        case .jpegFullChroma:
            // macOS ImageIO enables 4:4:4 (1x1,1x1,1x1) chroma subsampling at >= 0.995
            return 1.0
        case .jpegBalanced:
            return min(max(config.jpegQuality, 0.50), 0.99)
        case .pngLossless:
            return nil
        }
    }

    private func buildDestinationProperties(
        sourceProperties: [CFString: Any],
        layout: LayoutPlan,
        config: ExportConfig
    ) -> [CFString: Any] {
        var out: [CFString: Any] = [
            kCGImagePropertyOrientation: 1
        ]
        if let q = effectiveJPEGQuality(for: config) {
            out[kCGImageDestinationLossyCompressionQuality] = q
        }

        switch config.metadataPolicy {
        case .stripAll:
            return out

        case .stripPrivateKeepCopyright:
            var tiffOut: [CFString: Any] = [
                kCGImagePropertyTIFFOrientation: 1
            ]
            var iptcOut: [CFString: Any] = [:]

            if let tiffIn = sourceProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                if let copyright = tiffIn[kCGImagePropertyTIFFCopyright] {
                    tiffOut[kCGImagePropertyTIFFCopyright] = copyright
                }
                if let artist = tiffIn[kCGImagePropertyTIFFArtist] {
                    tiffOut[kCGImagePropertyTIFFArtist] = artist
                }
            }
            if let iptcIn = sourceProperties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
                if let notice = iptcIn[kCGImagePropertyIPTCCopyrightNotice] {
                    iptcOut[kCGImagePropertyIPTCCopyrightNotice] = notice
                }
                if let byline = iptcIn[kCGImagePropertyIPTCByline] {
                    iptcOut[kCGImagePropertyIPTCByline] = byline
                }
                if let credit = iptcIn[kCGImagePropertyIPTCCredit] {
                    iptcOut[kCGImagePropertyIPTCCredit] = credit
                }
            }

            if let override = config.copyrightOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
               !override.isEmpty {
                tiffOut[kCGImagePropertyTIFFCopyright] = override
                iptcOut[kCGImagePropertyIPTCCopyrightNotice] = override
            }

            out[kCGImagePropertyTIFFDictionary] = tiffOut
            if !iptcOut.isEmpty {
                out[kCGImagePropertyIPTCDictionary] = iptcOut
            }
            return out

        case .preserveAll:
            var merged = sourceProperties
            if let q = effectiveJPEGQuality(for: config) {
                merged[kCGImageDestinationLossyCompressionQuality] = q
            } else {
                merged.removeValue(forKey: kCGImageDestinationLossyCompressionQuality)
            }
            merged[kCGImagePropertyOrientation] = 1
            merged[kCGImagePropertyPixelWidth] = layout.canvasWidth
            merged[kCGImagePropertyPixelHeight] = layout.canvasHeight

            if var tiff = merged[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = 1
                if let override = config.copyrightOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !override.isEmpty {
                    tiff[kCGImagePropertyTIFFCopyright] = override
                }
                merged[kCGImagePropertyTIFFDictionary] = tiff
            }
            if var exif = merged[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                exif[kCGImagePropertyExifPixelXDimension] = layout.canvasWidth
                exif[kCGImagePropertyExifPixelYDimension] = layout.canvasHeight
                merged[kCGImagePropertyExifDictionary] = exif
            }
            return merged
        }
    }
}
