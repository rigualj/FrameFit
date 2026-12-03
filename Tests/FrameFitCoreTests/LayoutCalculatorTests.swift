import Testing
@testable import FrameFitCore

@Suite("Layout Calculator")
struct LayoutCalculatorTests {
    @Test("Instagram High-Res Smart Fit (1440px): 3:2 landscape within native range has no borders")
    func instagramSmartFitLandscapeWithinRangeHasNoBorders() throws {
        let config = ExportConfig.from(preset: .instagramSmart)
        let plan = try LayoutCalculator.calculate(sourceWidth: 6000, sourceHeight: 4000, config: config)

        #expect(plan.canvasWidth == 1440)
        #expect(plan.canvasHeight == 960)
        #expect(plan.imageWidth == 1440)
        #expect(plan.imageHeight == 960)
        #expect(!plan.hasBorders)
        #expect(!plan.paddedForAspectRatio)
    }

    @Test("Instagram High-Res Smart Fit (1440px): 2:3 vertical portrait pads to 1440x1800 with clean side borders")
    func instagramSmartFitTallPortraitAddsSideBorders() throws {
        let config = ExportConfig.from(preset: .instagramSmart)
        let plan = try LayoutCalculator.calculate(sourceWidth: 4000, sourceHeight: 6000, config: config)

        #expect(plan.canvasWidth == 1440)
        #expect(plan.canvasHeight == 1800)
        #expect(plan.imageWidth == 1200)
        #expect(plan.imageHeight == 1800)
        #expect(plan.leftBorder == 120)
        #expect(plan.rightBorder == 120)
        #expect(plan.topBorder == 0)
        #expect(plan.bottomBorder == 0)
        #expect(plan.hasBorders)
        #expect(plan.paddedForAspectRatio)
    }

    @Test("Instagram Classic Smart Fit (1080px): 2:3 vertical portrait pads to 1080x1350")
    func instagramClassicSmartFitTallPortraitAddsSideBorders() throws {
        let config = ExportConfig.from(preset: .instagramClassicSmart)
        let plan = try LayoutCalculator.calculate(sourceWidth: 4000, sourceHeight: 6000, config: config)

        #expect(plan.canvasWidth == 1080)
        #expect(plan.canvasHeight == 1350)
        #expect(plan.imageWidth == 900)
        #expect(plan.imageHeight == 1350)
        #expect(plan.leftBorder == 90)
        #expect(plan.rightBorder == 90)
        #expect(plan.hasBorders)
    }

    @Test("Instagram Smart Fit (1440px): 21:9 ultrawide adds top/bottom borders")
    func instagramSmartFitUltrawideAddsTopBottomBorders() throws {
        let config = ExportConfig.from(preset: .instagramSmart)
        let plan = try LayoutCalculator.calculate(sourceWidth: 6300, sourceHeight: 2700, config: config)

        #expect(plan.canvasWidth == 1440)
        #expect(plan.canvasHeight == 754)
        #expect(plan.imageWidth == 1440)
        #expect(plan.imageHeight == 617)
        #expect(plan.topBorder > 0)
        #expect(plan.bottomBorder > 0)
        #expect(plan.paddedForAspectRatio)
    }

    @Test("Instagram Smart Fit (1440px): gallery margin applies equal borders on all four sides")
    func instagramSmartFitWithGalleryMarginHasEqualBorders() throws {
        var config = ExportConfig.from(preset: .instagramSmart)
        config.galleryMarginPercent = 0.05 // 5% of 1440 = 72px
        let plan = try LayoutCalculator.calculate(sourceWidth: 6000, sourceHeight: 4000, config: config)

        #expect(plan.canvasWidth == 1440)
        #expect(plan.imageWidth == 1296)
        #expect(plan.imageHeight == 864)
        #expect(plan.canvasHeight == 1008)
        #expect(plan.leftBorder == 72)
        #expect(plan.rightBorder == 72)
        #expect(plan.topBorder == 72)
        #expect(plan.bottomBorder == 72)
    }

    @Test("Uniform 4:5 Carousel (1440x1800) pads mixed orientations to identical canvas")
    func uniformCarousel4x5PadsMixedOrientationsToSameCanvas() throws {
        let config = ExportConfig.from(preset: .instagramCarousel4x5)

        let landscape = try LayoutCalculator.calculate(sourceWidth: 6000, sourceHeight: 4000, config: config)
        #expect(landscape.canvasWidth == 1440)
        #expect(landscape.canvasHeight == 1800)
        #expect(landscape.imageWidth == 1440)
        #expect(landscape.imageHeight == 960)
        #expect(landscape.hasBorders)

        let exactPortrait = try LayoutCalculator.calculate(sourceWidth: 4000, sourceHeight: 5000, config: config)
        #expect(exactPortrait.canvasWidth == 1440)
        #expect(exactPortrait.canvasHeight == 1800)
        #expect(exactPortrait.imageWidth == 1440)
        #expect(exactPortrait.imageHeight == 1800)
        #expect(!exactPortrait.hasBorders)
    }

    @Test("Reddit max long edge scales down cleanly and respects no-upscaling")
    func redditMaxLongEdgeRespectsNoUpscaling() throws {
        let config = ExportConfig.from(preset: .reddit2048)

        let large = try LayoutCalculator.calculate(sourceWidth: 6000, sourceHeight: 4000, config: config)
        #expect(large.canvasWidth == 2048)
        #expect(large.canvasHeight == 1365)
        #expect(!large.hasBorders)

        let small = try LayoutCalculator.calculate(sourceWidth: 1200, sourceHeight: 800, config: config)
        #expect(small.canvasWidth == 1200)
        #expect(small.canvasHeight == 800)
    }

    @Test("BorderColor parsing handles names, 3-digit hex, and 6-digit hex")
    func borderColorParsing() {
        #expect(BorderColor(parsing: "white") == .pureWhite)
        #expect(BorderColor(parsing: "#000000") == .pureBlack)
        #expect(BorderColor(parsing: "F0A") == BorderColor(red: 255, green: 0, blue: 170))
        #expect(BorderColor(parsing: "#123456") == BorderColor(red: 0x12, green: 0x34, blue: 0x56))
        #expect(BorderColor(parsing: "not-a-color") == nil)
    }
}
