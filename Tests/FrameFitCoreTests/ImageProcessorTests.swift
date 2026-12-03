import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import FrameFitCore

@Suite("Image Processing Pipeline")
struct ImageProcessorTests {
    private func withTempDir<T>(_ body: (URL) async throws -> T) async throws -> T {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameFitTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        return try await body(dir)
    }

    private func writeTestImage(
        in dir: URL,
        name: String,
        width: Int,
        height: Int,
        colorSpaceName: CFString = CGColorSpace.sRGB,
        orientation: UInt32 = 1,
        extraMetadata: [CFString: Any] = [:],
        pixelGenerator: (_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8)
    ) throws -> URL {
        let colorSpace = CGColorSpace(name: colorSpaceName)!
        var bytes = Data(count: width * height * 4)
        bytes.withUnsafeMutableBytes { raw in
            let ptr = raw.bindMemory(to: UInt8.self).baseAddress!
            for y in 0..<height {
                for x in 0..<width {
                    let (r, g, b) = pixelGenerator(x, y)
                    let idx = (y * width + x) * 4
                    ptr[idx] = r
                    ptr[idx + 1] = g
                    ptr[idx + 2] = b
                    ptr[idx + 3] = 255
                }
            }
        }

        let provider = CGDataProvider(data: bytes as CFData)!
        let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!

        let url = dir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        var props = extraMetadata
        props[kCGImageDestinationLossyCompressionQuality] = 1.0
        props[kCGImagePropertyOrientation] = orientation
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))
        return url
    }

    private func readPixelRGB(at url: URL, x: Int, y: Int) throws -> (UInt8, UInt8, UInt8) {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let cgImage = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = cgImage.width
        let height = cgImage.height
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let ctx = CGContext(
            data: &data,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        let idx = (y * width + x) * 4
        return (data[idx], data[idx + 1], data[idx + 2])
    }

    /// Parses the JPEG SOF0/SOF2 marker to inspect component sampling factors (e.g. ["1x1","1x1","1x1"] for 4:4:4).
    private func readJPEGChromaSampling(at url: URL) throws -> [String] {
        let bytes = [UInt8](try Data(contentsOf: url))
        var i = 2
        while i + 10 < bytes.count {
            if bytes[i] == 0xFF && (bytes[i + 1] == 0xC0 || bytes[i + 1] == 0xC2) {
                let nComp = Int(bytes[i + 9])
                var result: [String] = []
                for c in 0..<nComp {
                    let s = bytes[i + 10 + c * 3 + 1]
                    result.append("\(s >> 4)x\(s & 0xF)")
                }
                return result
            }
            if bytes[i] == 0xFF && bytes[i + 1] != 0x00 && bytes[i + 1] != 0xFF {
                let len = (Int(bytes[i + 2]) << 8) | Int(bytes[i + 3])
                i += 2 + len
            } else {
                i += 1
            }
        }
        return []
    }

    @Test("Linear-light Lanczos5 resampling preserves physical brightness (no gamma darkening)")
    func linearLightResamplingPreservesPhysicalBrightness() async throws {
        try await withTempDir { tempDir in
            let srcURL = try writeTestImage(in: tempDir, name: "checker.jpg", width: 800, height: 800) { x, y in
                let isWhite = ((x + y) % 2) == 0
                return isWhite ? (255, 255, 255) : (0, 0, 0)
            }

            let dstURL = tempDir.appendingPathComponent("checker_out.jpg")
            let config = ExportConfig(
                fitMode: .uniformCanvas(width: 400, height: 400),
                outputFormat: .jpegFullChroma,
                sharpening: .off
            )

            let processor = ImageProcessor()
            let result = try processor.processFile(at: srcURL, to: dstURL, config: config)
            #expect(result.layout.canvasWidth == 400)
            #expect(result.layout.canvasHeight == 400)

            let center = try readPixelRGB(at: dstURL, x: 200, y: 200)
            // Linear 0.5 -> sRGB ~188 (gamma-space averaging would collapse to ~128)
            #expect(Int(center.0) > 170)
            #expect(Int(center.0) < 205)
        }
    }

    @Test("JPEG Full Chroma mode writes true 4:4:4 (1x1, 1x1, 1x1) subsampling")
    func fullChromaJPEGWrites444Subsampling() async throws {
        try await withTempDir { tempDir in
            let srcURL = try writeTestImage(in: tempDir, name: "vivid.jpg", width: 1200, height: 1200) { x, _ in
                return (x % 4 < 2) ? (220, 30, 30) : (20, 180, 90)
            }

            let dstURL = tempDir.appendingPathComponent("vivid_444.jpg")
            let config = ExportConfig(
                fitMode: .uniformCanvas(width: 600, height: 600),
                outputFormat: .jpegFullChroma,
                sharpening: .medium
            )

            let processor = ImageProcessor()
            _ = try processor.processFile(at: srcURL, to: dstURL, config: config)

            let sampling = try readJPEGChromaSampling(at: dstURL)
            #expect(sampling == ["1x1", "1x1", "1x1"])
        }
    }

    @Test("EXIF orientation 6 rotates portrait upright into 1440x1800 with crisp side borders")
    func exifOrientation6RotatesPortraitUprightWithBorders() async throws {
        try await withTempDir { tempDir in
            let srcURL = try writeTestImage(
                in: tempDir,
                name: "portrait_rot6.jpg",
                width: 1800,
                height: 1200,
                orientation: 6
            ) { x, _ in
                return x < 240 ? (230, 30, 30) : (30, 90, 210)
            }

            let dstURL = tempDir.appendingPathComponent("portrait_out.jpg")
            var config = ExportConfig.from(preset: .instagramSmart)
            config.borderColor = .pureWhite
            config.allowUpscaling = true

            let processor = ImageProcessor()
            let result = try processor.processFile(at: srcURL, to: dstURL, config: config)

            #expect(result.layout.sourceWidth == 1200)
            #expect(result.layout.sourceHeight == 1800)
            #expect(result.layout.canvasWidth == 1440)
            #expect(result.layout.canvasHeight == 1800)
            #expect(result.layout.imageWidth == 1200)
            #expect(result.layout.hasBorders)

            let outMeta = try processor.inspectImage(at: dstURL)
            #expect(outMeta.width == 1440)
            #expect(outMeta.height == 1800)
            #expect(outMeta.orientation == 1)

            // Left border pixel should be pure white
            let borderPx = try readPixelRGB(at: dstURL, x: 20, y: 700)
            #expect(borderPx.0 > 250)
            #expect(borderPx.1 > 250)
            #expect(borderPx.2 > 250)

            // Top-center inside photo should be red (rotated 90° CW from stored left edge)
            let topPx = try readPixelRGB(at: dstURL, x: 720, y: 40)
            #expect(topPx.0 > 180)
            #expect(topPx.2 < 80)
        }
    }

    @Test("Display P3 converts cleanly to sRGB and strips GPS/EXIF while keeping copyright")
    func displayP3ConvertsToSRGBAndStripsGPSKeepingCopyright() async throws {
        try await withTempDir { tempDir in
            let metadata: [CFString: Any] = [
                kCGImagePropertyGPSDictionary: [
                    kCGImagePropertyGPSLatitude: 35.6762,
                    kCGImagePropertyGPSLongitude: 139.6503
                ],
                kCGImagePropertyExifDictionary: [
                    kCGImagePropertyExifLensModel: "RF 50mm F1.2 L USM"
                ],
                kCGImagePropertyTIFFDictionary: [
                    kCGImagePropertyTIFFMake: "Canon",
                    kCGImagePropertyTIFFCopyright: "© 2026 Studio Test",
                    kCGImagePropertyTIFFArtist: "Alex Photographer"
                ]
            ]

            let srcURL = try writeTestImage(
                in: tempDir,
                name: "p3_photo.jpg",
                width: 2400,
                height: 1600,
                colorSpaceName: CGColorSpace.displayP3,
                extraMetadata: metadata
            ) { _, _ in (210, 95, 60) }

            let dstURL = tempDir.appendingPathComponent("p3_out.jpg")
            let config = ExportConfig.from(preset: .instagramSmart)

            let processor = ImageProcessor()
            _ = try processor.processFile(at: srcURL, to: dstURL, config: config)

            let outSource = try #require(CGImageSourceCreateWithURL(dstURL as CFURL, nil))
            let outProps = try #require(CGImageSourceCopyPropertiesAtIndex(outSource, 0, nil) as? [CFString: Any])

            #expect(outProps[kCGImagePropertyGPSDictionary] == nil)
            if let outExif = outProps[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                #expect(outExif[kCGImagePropertyExifLensModel] == nil)
            }

            let tiff = try #require(outProps[kCGImagePropertyTIFFDictionary] as? [CFString: Any])
            #expect(tiff[kCGImagePropertyTIFFCopyright] as? String == "© 2026 Studio Test")
            #expect(tiff[kCGImagePropertyTIFFArtist] as? String == "Alex Photographer")
            #expect(tiff[kCGImagePropertyTIFFMake] == nil)

            let outImage = try #require(CGImageSourceCreateImageAtIndex(outSource, 0, nil))
            let profileName = (outProps[kCGImagePropertyProfileName] as? String) ?? (outImage.colorSpace?.name as String?) ?? ""
            #expect(profileName.localizedCaseInsensitiveContains("sRGB"))
        }
    }

    @Test("BatchProcessor exports folder into 1440x1800 subfolder and supports lossless PNG")
    func batchProcessorExportsFolderIntoSubfolder() async throws {
        try await withTempDir { tempDir in
            _ = try writeTestImage(in: tempDir, name: "IMG_001.jpg", width: 2400, height: 1600) { _, _ in (120, 140, 160) }
            _ = try writeTestImage(in: tempDir, name: "IMG_002.jpg", width: 1600, height: 2400) { _, _ in (180, 120, 90) }

            let batch = BatchProcessor()
            let config = ExportConfig.from(preset: .instagramCarousel4x5)
            let summary = try await batch.processFolder(at: tempDir, config: config)

            #expect(summary.processedCount == 2)
            #expect(summary.failedCount == 0)
            #expect(summary.borderedCount == 2)
            #expect(summary.outputFolder.lastPathComponent == "instagram-4x5")

            for result in summary.results {
                #expect(FileManager.default.fileExists(atPath: result.outputURL.path))
                #expect(result.outputURL.pathExtension == "jpg")
                #expect(result.layout.canvasWidth == 1440)
                #expect(result.layout.canvasHeight == 1800)
            }

            // Verify lossless PNG export mode as well
            var pngConfig = ExportConfig.from(preset: .instagramClassic1x1)
            pngConfig.outputFormat = .pngLossless
            pngConfig.subfolderName = "png-test"
            let pngSummary = try await batch.processFolder(at: tempDir, config: pngConfig)
            #expect(pngSummary.processedCount == 2)
            #expect(pngSummary.results.allSatisfy { $0.outputURL.pathExtension == "png" })
        }
    }
}
