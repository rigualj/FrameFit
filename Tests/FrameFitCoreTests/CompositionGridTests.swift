import CoreGraphics
import Foundation
import FrameFitCore
import ImageIO
import Testing
import UniformTypeIdentifiers

@Suite("Composition Grid Overlay")
struct CompositionGridTests {
    @Test("CompositionGridPattern parses CLI names and returns expected normalized divisions")
    func patternParsingAndDivisions() {
        #expect(CompositionGridPattern.parse("thirds") == .ruleOfThirds)
        #expect(CompositionGridPattern.parse("3x3") == .ruleOfThirds)
        #expect(CompositionGridPattern.parse("golden") == .goldenRatio)
        #expect(CompositionGridPattern.parse("phi") == .goldenRatio)
        #expect(CompositionGridPattern.parse("center") == .centerCross)
        #expect(CompositionGridPattern.parse("2x2") == .centerCross)
        #expect(CompositionGridPattern.parse("4x4") == .grid4x4)
        #expect(CompositionGridPattern.parse("unknown") == nil)

        #expect(CompositionGridPattern.ruleOfThirds.normalizedDivisions.count == 2)
        #expect(CompositionGridPattern.goldenRatio.normalizedDivisions.count == 2)
        #expect(CompositionGridPattern.centerCross.normalizedDivisions == [0.5])
        #expect(CompositionGridPattern.grid4x4.normalizedDivisions == [0.25, 0.5, 0.75])
    }

    @Test("Rule of Thirds grid draws crisp white lines strictly inside photo bounds and keeps borders untouched")
    func ruleOfThirdsClippedToPhotoBounds() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameFitGridTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Solid dark charcoal 1200x1200 test image so white grid lines are unmistakably visible
        let w = 1200, h = 1200
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        var bytes = Data(count: w * h * 4)
        bytes.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: UInt8.self).baseAddress!
            for idx in 0..<(w * h) {
                p[idx * 4] = 24
                p[idx * 4 + 1] = 24
                p[idx * 4 + 2] = 28
                p[idx * 4 + 3] = 255
            }
        }
        let cg = CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!

        let srcURL = tempDir.appendingPathComponent("dark_square.png")
        let dest = CGImageDestinationCreateWithURL(srcURL as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cg, nil)
        #expect(CGImageDestinationFinalize(dest))

        // Uniform 1080x1350 with pure black top/bottom borders so we can verify clipping strictly inside photo
        var config = ExportConfig(fitMode: .uniformCanvas(width: 1080, height: 1350))
        config.borderColor = .pureBlack
        config.outputFormat = .pngLossless
        config.sharpening = .off
        config.compositionGrid = CompositionGridStyle(
            isEnabled: true,
            pattern: .ruleOfThirds,
            thickness: .medium,
            color: .white,
            opacity: 0.90,
            subtleShadow: false,
            showViewfinderAccents: true,
            slicePlacement: .perSlide
        )

        let outURL = tempDir.appendingPathComponent("out.png")
        let processor = ImageProcessor()
        let result = try processor.processFile(at: srcURL, to: outURL, config: config)
        #expect(result.layout.canvasWidth == 1080)
        #expect(result.layout.canvasHeight == 1350)
        #expect(result.layout.offsetY == 135) // 1080x1080 centered vertically in 1080x1350

        let outSrc = try #require(CGImageSourceCreateWithURL(outURL as CFURL, nil))
        let outCG = try #require(CGImageSourceCreateImageAtIndex(outSrc, 0, nil))
        var outPixels = [UInt8](repeating: 0, count: 1080 * 1350 * 4)
        let ctx = CGContext(
            data: &outPixels, width: 1080, height: 1350, bitsPerComponent: 8, bytesPerRow: 1080 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        ctx.draw(outCG, in: CGRect(x: 0, y: 0, width: 1080, height: 1350))

        // 1. Inside the photo at x = 360 (1/3 of 1080), y = 675 (middle): must be bright white grid line
        let gridIdx = (675 * 1080 + 360) * 4
        #expect(outPixels[gridIdx] > 180, "Expected bright white vertical grid line at x=360, got R=\(outPixels[gridIdx])")
        #expect(outPixels[gridIdx + 1] > 180)
        #expect(outPixels[gridIdx + 2] > 180)

        // 2. Inside the photo at x = 540, y = 135 + 360 = 495 (1/3 down photo): bright white horizontal line
        let horizIdx = (495 * 1080 + 540) * 4
        #expect(outPixels[horizIdx] > 180, "Expected bright white horizontal grid line at y=495, got R=\(outPixels[horizIdx])")

        // 3. Inside the top black border right above the vertical grid line (x = 360, y = 40): MUST stay pure black (clipped!)
        let topBorderIdx = (40 * 1080 + 360) * 4
        #expect(outPixels[topBorderIdx] < 10, "Grid line leaked into top border! R=\(outPixels[topBorderIdx])")
        #expect(outPixels[topBorderIdx + 1] < 10)
        #expect(outPixels[topBorderIdx + 2] < 10)

        // 4. Inside the bottom black border below the vertical grid line (x = 360, y = 1310): MUST stay pure black
        let bottomBorderIdx = (1310 * 1080 + 360) * 4
        #expect(outPixels[bottomBorderIdx] < 10, "Grid line leaked into bottom border! R=\(outPixels[bottomBorderIdx])")
    }

    @Test("Carousel grid placement splits grid rectangles per-slide vs full-panorama")
    func carouselSlicePlacementGeometry() {
        let layout = LayoutPlan(
            sourceWidth: 3000,
            sourceHeight: 2000,
            canvasWidth: 2880,
            canvasHeight: 1800,
            imageWidth: 2880,
            imageHeight: 1800,
            offsetX: 0,
            offsetY: 0,
            paddedForAspectRatio: false,
            footerHeight: 0,
            slideCount: 2
        )
        let photoRect = CGRect(x: 0, y: 0, width: 2880, height: 1800)

        let perSlideStyle = CompositionGridStyle(isEnabled: true, slicePlacement: .perSlide)
        let perSlideRects = CompositionGridRenderer.gridRects(
            for: photoRect,
            layout: layout,
            canvasHeight: 1800,
            style: perSlideStyle
        )
        #expect(perSlideRects.count == 2)
        #expect(perSlideRects[0] == CGRect(x: 0, y: 0, width: 1440, height: 1800))
        #expect(perSlideRects[1] == CGRect(x: 1440, y: 0, width: 1440, height: 1800))

        let panoStyle = CompositionGridStyle(isEnabled: true, slicePlacement: .fullPanorama)
        let panoRects = CompositionGridRenderer.gridRects(
            for: photoRect,
            layout: layout,
            canvasHeight: 1800,
            style: panoStyle
        )
        #expect(panoRects.count == 1)
        #expect(panoRects[0] == photoRect)
    }
}
