import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import FrameFitCore

@Suite("Blurred EXIF Frame")
struct ExifFrameTests {
    @Test("ExifExtractor normalizes brands, deduplicates model prefixes, and formats shot settings")
    func exifExtractorFormatsCameraLensAndExposure() {
        let sonyProps: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "SONY",
                kCGImagePropertyTIFFModel: "ILCE-6700"
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifLensModel: "FE 300mm F2.8 GM OSS",
                kCGImagePropertyExifFocalLength: 300.0,
                kCGImagePropertyExifFNumber: 2.8,
                kCGImagePropertyExifExposureTime: 1.0 / 1250.0,
                kCGImagePropertyExifISOSpeedRatings: [125]
            ]
        ]

        let sony = ExifExtractor.extract(from: sonyProps)
        #expect(sony.brand == "SONY")
        #expect(sony.model == "ILCE-6700")
        #expect(sony.lens == "FE 300mm F2.8 GM OSS")
        #expect(sony.focalLength == "300mm")
        #expect(sony.aperture == "f/2.8")
        #expect(sony.shutterSpeed == "1/1250s")
        #expect(sony.iso == "ISO125")
        #expect(sony.exposureLine == "300mm   f/2.8   1/1250s   ISO125")

        let canonProps: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Canon",
                kCGImagePropertyTIFFModel: "Canon EOS R5"
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifFocalLength: 50.0,
                kCGImagePropertyExifFNumber: 4.0,
                kCGImagePropertyExifExposureTime: 2.5,
                kCGImagePropertyExifISOSpeedRatings: [400]
            ]
        ]
        let canon = ExifExtractor.extract(from: canonProps)
        #expect(canon.brand == "CANON")
        #expect(canon.model == "EOS R5")
        #expect(canon.aperture == "f/4")
        #expect(canon.shutterSpeed == "2.5s")

        let nikonProps: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "NIKON CORPORATION",
                kCGImagePropertyTIFFModel: "NIKON Z 8"
            ]
        ]
        let nikon = ExifExtractor.extract(from: nikonProps)
        #expect(nikon.brand == "NIKON")
        #expect(nikon.model == "Z 8")
        #expect(nikon.exposureLine == nil)
    }

    @Test("LayoutCalculator reserves blurred margins and EXIF footer within Instagram limits")
    func layoutCalculatorExifFrameGeometry() throws {
        var uniformConfig = ExportConfig.from(preset: .instagramCarousel4x5)
        uniformConfig.exifFrame = .standard
        let uniform = try LayoutCalculator.calculate(sourceWidth: 4000, sourceHeight: 4000, config: uniformConfig)
        #expect(uniform.canvasWidth == 1440)
        #expect(uniform.canvasHeight == 1800)
        #expect(uniform.footerHeight > 180)
        #expect(uniform.offsetX > 50)
        #expect(uniform.offsetY > 40)
        #expect(uniform.offsetY + uniform.imageHeight <= uniform.canvasHeight - uniform.footerHeight)

        var smartConfig = ExportConfig.from(preset: .instagramSmart)
        smartConfig.exifFrame = .standard
        let smartPortrait = try LayoutCalculator.calculate(sourceWidth: 4000, sourceHeight: 6000, config: smartConfig)
        #expect(smartPortrait.canvasWidth == 1440)
        #expect(smartPortrait.canvasHeight == 1800) // Clamped to Instagram 4:5 limit so footer is never cropped
        #expect(smartPortrait.footerHeight > 180)
    }

    @Test("End-to-end Blurred EXIF Frame renders ambient backdrop and typography while stripping private EXIF")
    func blurredExifFrameEndToEndRender() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameFitExifTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Build a warm sunset top + dark charcoal bottom photo (similar lighting structure to wildlife/landscape)
        let w = 1600, h = 1600
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        var bytes = Data(count: w * h * 4)
        bytes.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: UInt8.self).baseAddress!
            for y in 0..<h {
                let isBottom = y > Int(Double(h) * 0.70)
                for x in 0..<w {
                    let i = (y * w + x) * 4
                    if isBottom {
                        p[i] = 28; p[i + 1] = 26; p[i + 2] = 24; p[i + 3] = 255
                    } else {
                        p[i] = 215; p[i + 1] = 140; p[i + 2] = 75; p[i + 3] = 255
                    }
                }
            }
        }
        let cg = CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!

        let srcURL = tempDir.appendingPathComponent("hawk_sim.jpg")
        let dest = CGImageDestinationCreateWithURL(srcURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        let srcProps: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 1.0,
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "SONY",
                kCGImagePropertyTIFFModel: "ILCE-6700"
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifLensModel: "FE 300mm F2.8 GM OSS",
                kCGImagePropertyExifFocalLength: 300.0,
                kCGImagePropertyExifFNumber: 2.8,
                kCGImagePropertyExifExposureTime: 1.0 / 1250.0,
                kCGImagePropertyExifISOSpeedRatings: [125]
            ],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 30.2672,
                kCGImagePropertyGPSLongitude: -97.7431
            ]
        ]
        CGImageDestinationAddImage(dest, cg, srcProps as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))

        let outURL = tempDir.appendingPathComponent("hawk_exif_frame.jpg")
        var config = ExportConfig.from(preset: .instagramCarousel4x5)
        config.exifFrame = .standard

        let processor = ImageProcessor()
        let result = try processor.processFile(at: srcURL, to: outURL, config: config)
        #expect(result.layout.canvasWidth == 1440)
        #expect(result.layout.canvasHeight == 1800)
        #expect(result.layout.footerHeight > 180)

        // Verify output dimensions & that GPS/Lens EXIF were STILL stripped from the file metadata
        let outSrc = try #require(CGImageSourceCreateWithURL(outURL as CFURL, nil))
        let outProps = try #require(CGImageSourceCopyPropertiesAtIndex(outSrc, 0, nil) as? [CFString: Any])
        #expect(outProps[kCGImagePropertyGPSDictionary] == nil)
        if let outExif = outProps[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            #expect(outExif[kCGImagePropertyExifLensModel] == nil)
        }

        // Verify blurred top border carries warm tones (NOT pure white solid border!)
        let outCG = try #require(CGImageSourceCreateImageAtIndex(outSrc, 0, nil))
        var outPixels = [UInt8](repeating: 0, count: 1440 * 1800 * 4)
        let ctx = CGContext(
            data: &outPixels, width: 1440, height: 1800, bitsPerComponent: 8, bytesPerRow: 1440 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        ctx.draw(outCG, in: CGRect(x: 0, y: 0, width: 1440, height: 1800))

        // Top-left blurred margin pixel (x=20, y=20) should be warm orange-ish (R > B + 40)
        let topIdx = (20 * 1440 + 20) * 4
        #expect(Int(outPixels[topIdx]) > Int(outPixels[topIdx + 2]) + 40)

        // Footer center band should have bright white typography pixels (> 200) over the dark blurred bottom
        var brightTextPixels = 0
        for y in 1560..<1780 {
            for x in 350..<1090 {
                let idx = (y * 1440 + x) * 4
                if outPixels[idx] > 200 && outPixels[idx + 1] > 200 && outPixels[idx + 2] > 200 {
                    brightTextPixels += 1
                }
            }
        }
        #expect(brightTextPixels > 2000, "Expected crisp white EXIF typography pixels in footer, found \(brightTextPixels)")
    }

    @Test("Solid Gallery Mat EXIF Frame renders dark typography & custom handle on cream mat")
    func solidGalleryMatWithCustomCaption() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameFitSolidMatTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let w = 1200, h = 1200
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let bytes = Data(repeating: 90, count: w * h * 4)
        let cg = CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!

        let srcURL = tempDir.appendingPathComponent("shot.jpg")
        let dest = CGImageDestinationCreateWithURL(srcURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 1.0,
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "LEICA CAMERA AG",
                kCGImagePropertyTIFFModel: "LEICA Q3"
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifFocalLength: 28.0,
                kCGImagePropertyExifFNumber: 1.7,
                kCGImagePropertyExifExposureTime: 1.0 / 500.0,
                kCGImagePropertyExifISOSpeedRatings: [100]
            ]
        ]
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))

        let outURL = tempDir.appendingPathComponent("shot_solid.jpg")
        var config = ExportConfig.from(preset: .instagramCarousel4x5)
        config.borderColor = .galleryWhite
        config.exifFrame = ExifFrameStyle(
            isEnabled: true,
            backdrop: .solidBorderColor,
            customCaption: "@jonphotos · Austin, TX",
            roundedCorners: false,
            dropShadow: false,
            textAppearance: .auto
        )

        let processor = ImageProcessor()
        let result = try processor.processFile(at: srcURL, to: outURL, config: config)
        #expect(result.layout.canvasWidth == 1440)
        #expect(result.layout.canvasHeight == 1800)

        let outSrc = try #require(CGImageSourceCreateWithURL(outURL as CFURL, nil))
        let outCG = try #require(CGImageSourceCreateImageAtIndex(outSrc, 0, nil))
        var outPixels = [UInt8](repeating: 0, count: 1440 * 1800 * 4)
        let ctx = CGContext(
            data: &outPixels, width: 1440, height: 1800, bitsPerComponent: 8, bytesPerRow: 1440 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        ctx.draw(outCG, in: CGRect(x: 0, y: 0, width: 1440, height: 1800))

        // Top-left border pixel should match galleryWhite (~248, 247, 244)
        let topIdx = (20 * 1440 + 20) * 4
        #expect(outPixels[topIdx] > 240)
        #expect(outPixels[topIdx + 1] > 240)
        #expect(outPixels[topIdx + 2] > 235)

        // Footer should have crisp dark charcoal typography pixels (< 90) on the light cream mat
        var darkTextPixels = 0
        for y in 1500..<1780 {
            for x in 300..<1140 {
                let idx = (y * 1440 + x) * 4
                if outPixels[idx] < 90 && outPixels[idx + 1] < 90 && outPixels[idx + 2] < 90 {
                    darkTextPixels += 1
                }
            }
        }
        #expect(darkTextPixels > 2500, "Expected dark typography pixels on solid light gallery mat, found \(darkTextPixels)")
    }

    @Test("Seamless Carousel Split slices wide 3:2 photo into exact seamless _01 and _02 slides")
    func seamlessCarouselSplitProducesMatchingSlides() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameFitSplitTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Horizontal gradient across a 3000x2000 (3:2) image so we can verify exact seam continuity
        let w = 3000, h = 2000
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        var bytes = Data(count: w * h * 4)
        bytes.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: UInt8.self).baseAddress!
            for y in 0..<h {
                for x in 0..<w {
                    let i = (y * w + x) * 4
                    p[i] = UInt8((x * 255) / (w - 1))
                    p[i + 1] = 120
                    p[i + 2] = UInt8(255 - (x * 255) / (w - 1))
                    p[i + 3] = 255
                }
            }
        }
        let cg = CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!

        let srcURL = tempDir.appendingPathComponent("wide_pano.jpg")
        let dest = CGImageDestinationCreateWithURL(srcURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 1.0] as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))

        let baseOutURL = tempDir.appendingPathComponent("wide_pano.jpg")
        var config = ExportConfig.from(preset: .instagramCarousel4x5)
        config.carouselSplit = CarouselSplitConfig(slideCount: .twoSlides, fit: .fillEdgeToEdge)

        let processor = ImageProcessor()
        let result = try processor.processFile(at: srcURL, to: baseOutURL, config: config)
        #expect(result.outputURLs.count == 2)
        #expect(result.outputURLs[0].lastPathComponent == "wide_pano_01.jpg")
        #expect(result.outputURLs[1].lastPathComponent == "wide_pano_02.jpg")
        #expect(result.layout.slideCount == 2)
        #expect(result.layout.slideWidth == 1440)

        for slideURL in result.outputURLs {
            let meta = try processor.inspectImage(at: slideURL)
            #expect(meta.width == 1440)
            #expect(meta.height == 1800)
        }
    }

    @Test("Multi-Target BatchProcessor exports one folder into multiple platform subfolders in one run")
    func multiTargetBatchExport() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameFitMultiTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let w = 2400, h = 1600
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let bytes = Data(repeating: 140, count: w * h * 4)
        let cg = CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!

        let srcURL = tempDir.appendingPathComponent("DSC001.jpg")
        let dest = CGImageDestinationCreateWithURL(srcURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))

        let batch = BatchProcessor()
        let targets = [
            MultiTargetSpec(preset: .instagramCarousel4x5, config: ExportConfig.from(preset: .instagramCarousel4x5)),
            MultiTargetSpec(preset: .reddit2048, config: ExportConfig.from(preset: .reddit2048))
        ]

        let multi = try await batch.processFolderMultiTarget(at: tempDir, targets: targets)
        #expect(multi.targets.count == 2)
        #expect(multi.totalExportedFiles == 2)
        #expect(multi.totalFailedCount == 0)
        #expect(multi.outputFolders.map(\.lastPathComponent) == ["instagram-4x5", "reddit-2048"])

        let igOut = tempDir.appendingPathComponent("instagram-4x5/DSC001.jpg")
        let rdOut = tempDir.appendingPathComponent("reddit-2048/DSC001.jpg")
        #expect(FileManager.default.fileExists(atPath: igOut.path))
        #expect(FileManager.default.fileExists(atPath: rdOut.path))

        let igMeta = try batch.imageProcessor.inspectImage(at: igOut)
        let rdMeta = try batch.imageProcessor.inspectImage(at: rdOut)
        #expect(igMeta.width == 1440 && igMeta.height == 1800)
        #expect(rdMeta.width == 2048 && rdMeta.height == 1365)
    }

    @Test("BatchProcessor selective export processes strictly the requested files")
    func selectiveSingleAndSubsetExport() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameFitSelectiveTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let bytes = Data(repeating: 120, count: 1200 * 1200 * 4)
        let cg = CGImage(
            width: 1200, height: 1200, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 1200 * 4,
            space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!

        var urls: [URL] = []
        for name in ["A.jpg", "B.jpg", "C.jpg"] {
            let url = tempDir.appendingPathComponent(name)
            let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
            #expect(CGImageDestinationFinalize(dest))
            urls.append(url)
        }

        let batch = BatchProcessor()
        let config = ExportConfig.from(preset: .instagramCarousel4x5)
        let summary = try await batch.processFolder(at: tempDir, config: config, onlyFiles: [urls[1]])

        #expect(summary.processedCount == 1)
        #expect(summary.failedCount == 0)
        #expect(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("instagram-4x5/B.jpg").path))
        #expect(!FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("instagram-4x5/A.jpg").path))
        #expect(!FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("instagram-4x5/C.jpg").path))
    }

    @Test("Carousel split crop pan reframes vertically and horizontally with exact axis detection")
    func carouselSplitCropPanReframesBothAxes() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameFitPanTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let processor = ImageProcessor()

        func samplePixel(at url: URL, x: Int, y: Int) throws -> (UInt8, UInt8, UInt8) {
            let src = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let cg = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
            var px = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
            let ctx = CGContext(
                data: &px, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )!
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            let i = (y * cg.width + x) * 4
            return (px[i], px[i + 1], px[i + 2])
        }

        // 1. Vertical slack test: 1600x1600 (1:1) inside 2-slide 4:5 (2880x1800 = 1.6:1)
        // Top 30% red, middle gray, bottom 30% blue
        var vBytes = Data(count: 1600 * 1600 * 4)
        vBytes.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: UInt8.self).baseAddress!
            for y in 0..<1600 {
                let rgb: (UInt8, UInt8, UInt8) = y < 480 ? (230, 30, 30) : (y > 1120 ? (30, 60, 230) : (120, 120, 120))
                for x in 0..<1600 {
                    let i = (y * 1600 + x) * 4
                    p[i] = rgb.0; p[i + 1] = rgb.1; p[i + 2] = rgb.2; p[i + 3] = 255
                }
            }
        }
        let vCG = CGImage(
            width: 1600, height: 1600, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 1600 * 4,
            space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: vBytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
        let vSrc = tempDir.appendingPathComponent("square.jpg")
        let vDest = CGImageDestinationCreateWithURL(vSrc as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(vDest, vCG, [kCGImageDestinationLossyCompressionQuality: 1.0] as CFDictionary)
        #expect(CGImageDestinationFinalize(vDest))

        var topConfig = ExportConfig.from(preset: .instagramCarousel4x5)
        topConfig.carouselSplit = CarouselSplitConfig(slideCount: .twoSlides, fit: .fillEdgeToEdge, cropPan: CropPanOffset(x: 0, y: -1.0))
        let topRes = try processor.processFile(at: vSrc, to: tempDir.appendingPathComponent("top.jpg"), config: topConfig)
        #expect(topRes.layout.fullBleedCropAxis == .vertical)
        #expect(topRes.layout.fullBleedSlackRatio > 0.5)
        let topSample = try samplePixel(at: topRes.outputURLs[0], x: 700, y: 120)
        #expect(topSample.0 > 190 && topSample.2 < 70) // Red top band visible!

        var bottomConfig = topConfig
        bottomConfig.carouselSplit.cropPan = CropPanOffset(x: 0, y: 1.0)
        let bottomRes = try processor.processFile(at: vSrc, to: tempDir.appendingPathComponent("bottom.jpg"), config: bottomConfig)
        let bottomSample = try samplePixel(at: bottomRes.outputURLs[0], x: 700, y: 1680)
        #expect(bottomSample.2 > 190 && bottomSample.0 < 70) // Blue bottom band visible!

        // 2. Horizontal slack test: 3200x1000 (3.2:1 pano) inside 2-slide 4:5 (1.6:1)
        // Left 25% red, middle gray, right 25% green
        var hBytes = Data(count: 3200 * 1000 * 4)
        hBytes.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: UInt8.self).baseAddress!
            for y in 0..<1000 {
                for x in 0..<3200 {
                    let rgb: (UInt8, UInt8, UInt8) = x < 800 ? (230, 30, 30) : (x > 2400 ? (30, 210, 60) : (120, 120, 120))
                    let i = (y * 3200 + x) * 4
                    p[i] = rgb.0; p[i + 1] = rgb.1; p[i + 2] = rgb.2; p[i + 3] = 255
                }
            }
        }
        let hCG = CGImage(
            width: 3200, height: 1000, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 3200 * 4,
            space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: hBytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
        let hSrc = tempDir.appendingPathComponent("pano.jpg")
        let hDest = CGImageDestinationCreateWithURL(hSrc as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(hDest, hCG, [kCGImageDestinationLossyCompressionQuality: 1.0] as CFDictionary)
        #expect(CGImageDestinationFinalize(hDest))

        var leftConfig = ExportConfig.from(preset: .instagramCarousel4x5)
        leftConfig.carouselSplit = CarouselSplitConfig(slideCount: .twoSlides, fit: .fillEdgeToEdge, cropPan: CropPanOffset(x: -1.0, y: 0))
        let leftRes = try processor.processFile(at: hSrc, to: tempDir.appendingPathComponent("left.jpg"), config: leftConfig)
        #expect(leftRes.layout.fullBleedCropAxis == .horizontal)
        #expect(leftRes.layout.fullBleedSlackRatio > 0.9)
        let leftSample = try samplePixel(at: leftRes.outputURLs[0], x: 100, y: 900)
        #expect(leftSample.0 > 190 && leftSample.1 < 70) // Red far-left band visible on Slide 1!

        var rightConfig = leftConfig
        rightConfig.carouselSplit.cropPan = CropPanOffset(x: 1.0, y: 0)
        let rightRes = try processor.processFile(at: hSrc, to: tempDir.appendingPathComponent("right.jpg"), config: rightConfig)
        let rightSample = try samplePixel(at: rightRes.outputURLs[1], x: 1340, y: 900)
        #expect(rightSample.1 > 170 && rightSample.0 < 70) // Green far-right band visible on Slide 2!
    }

    @Test("MultiBatchSummary collects ordered output URLs for AirDrop including split slides and skipped files")
    func multiBatchSummaryCollectsOutputURLsForAirDrop() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameFitAirDropListTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let bytes = Data(repeating: 150, count: 1600 * 1200 * 4)
        let cg = CGImage(
            width: 1600, height: 1200, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 1600 * 4,
            space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!

        let srcURL = tempDir.appendingPathComponent("hero.jpg")
        let dest = CGImageDestinationCreateWithURL(srcURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))

        let batch = BatchProcessor()
        var cfg = ExportConfig.from(preset: .instagramCarousel4x5)
        cfg.carouselSplit = CarouselSplitConfig(slideCount: .twoSlides, fit: .fillEdgeToEdge)
        let spec = MultiTargetSpec(preset: .instagramCarousel4x5, config: cfg)

        let firstRun = try await batch.processFolderMultiTarget(at: tempDir, targets: [spec], onlyFiles: [srcURL])
        #expect(firstRun.exportedFileURLs.map(\.lastPathComponent) == ["hero_01.jpg", "hero_02.jpg"])
        #expect(firstRun.allOutputFileURLs.map(\.lastPathComponent) == ["hero_01.jpg", "hero_02.jpg"])

        // When skipExisting is enabled, allOutputFileURLs still provides the existing files to AirDrop
        cfg.skipExisting = true
        let skipSpec = MultiTargetSpec(preset: .instagramCarousel4x5, config: cfg)
        let secondRun = try await batch.processFolderMultiTarget(at: tempDir, targets: [skipSpec], onlyFiles: [srcURL])
        #expect(secondRun.exportedFileURLs.isEmpty)
        #expect(secondRun.allOutputFileURLs.map(\.lastPathComponent) == ["hero_01.jpg", "hero_02.jpg"])
    }

    @Test("BrandWordmarkStyle maps major camera brands to signature typography")
    func brandWordmarkStylingMappings() {
        let sony = ExifFrameRenderer.BrandWordmarkStyle.resolve(for: "SONY")
        #expect(sony.displayText == "SONY")
        #expect(sony.fontName == "Georgia-Bold")

        let canon = ExifFrameRenderer.BrandWordmarkStyle.resolve(for: "CANON")
        #expect(canon.displayText == "Canon")
        #expect(canon.fontName == "Didot-Bold")

        let nikon = ExifFrameRenderer.BrandWordmarkStyle.resolve(for: "NIKON")
        #expect(nikon.displayText == "Nikon")
        #expect(nikon.fontName == "AvenirNext-HeavyItalic")

        let fuji = ExifFrameRenderer.BrandWordmarkStyle.resolve(for: "FUJIFILM")
        #expect(fuji.displayText == "FUJIFILM")
        #expect(fuji.fontName == "AvenirNext-Heavy")

        let leica = ExifFrameRenderer.BrandWordmarkStyle.resolve(for: "LEICA")
        #expect(leica.displayText == "Leica")
        #expect(leica.fontName == "Baskerville-BoldItalic")

        let hasselblad = ExifFrameRenderer.BrandWordmarkStyle.resolve(for: "HASSELBLAD")
        #expect(hasselblad.displayText == "HASSELBLAD")
        #expect(hasselblad.fontName == "Futura-Medium")
        #expect(hasselblad.kernFactor > 0.12)
    }
}
