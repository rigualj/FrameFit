import Foundation

/// sRGB 8-bit color used for borders and gallery mats.
public struct BorderColor: Sendable, Codable, Equatable, Hashable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let pureWhite = BorderColor(red: 255, green: 255, blue: 255)
    public static let galleryWhite = BorderColor(red: 248, green: 247, blue: 244)
    public static let pureBlack = BorderColor(red: 0, green: 0, blue: 0)
    public static let darkCharcoal = BorderColor(red: 18, green: 18, blue: 20)

    public var hexString: String {
        String(format: "#%02X%02X%02X", red, green, blue)
    }

    /// Parses named presets ("white", "black", "cream", "charcoal") or hex strings ("#FFFFFF", "FFF", "1A1A1A").
    public init?(parsing string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch trimmed {
        case "white":
            self = .pureWhite
            return
        case "cream", "gallery", "offwhite", "off-white":
            self = .galleryWhite
            return
        case "black":
            self = .pureBlack
            return
        case "charcoal", "dark":
            self = .darkCharcoal
            return
        default:
            break
        }

        let hex = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        if hex.count == 3 {
            let chars = Array(hex)
            let expanded = "\(chars[0])\(chars[0])\(chars[1])\(chars[1])\(chars[2])\(chars[2])"
            guard let value = UInt32(expanded, radix: 16) else { return nil }
            self.red = UInt8((value >> 16) & 0xFF)
            self.green = UInt8((value >> 8) & 0xFF)
            self.blue = UInt8(value & 0xFF)
            return
        }

        guard hex.count == 6, let value = UInt32(hex, radix: 16) else {
            return nil
        }
        self.red = UInt8((value >> 16) & 0xFF)
        self.green = UInt8((value >> 8) & 0xFF)
        self.blue = UInt8(value & 0xFF)
    }
}

/// Defines how source images are fitted and bordered onto the target canvas.
public enum FitMode: Sendable, Codable, Equatable, Hashable {
    /// Resizes to `targetWidth` and preserves the original aspect ratio when inside `[minAspect, maxAspect]`.
    /// Only adds aspect-ratio padding when an image is taller than `minAspect` or wider than `maxAspect`.
    case smartFit(targetWidth: Int, minAspect: Double, maxAspect: Double)

    /// Fits every image uncropped inside a uniform `width x height` canvas with borders where needed.
    /// Ideal for carousels, grids, and 9:16 Stories / TikTok.
    case uniformCanvas(width: Int, height: Int)

    /// Resizes the longest edge to `pixels` without forcing an aspect ratio.
    /// Ideal for Reddit and general high-res web sharing.
    case maxLongEdge(pixels: Int)
}

/// Output encoding format and chroma subsampling mode.
public enum OutputFormat: String, Sendable, Codable, CaseIterable, Identifiable, Hashable {
    /// JPEG with 4:4:4 full chroma resolution (zero chroma subsampling blur, matching Lightroom's 4:4:4 export).
    case jpegFullChroma = "jpeg-444"
    /// Standard 4:2:0 JPEG using the configured quality slider for smaller file sizes.
    case jpegBalanced = "jpeg"
    /// Lossless sRGB PNG for zero extra generation loss before platform upload.
    case pngLossless = "png"

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .jpegFullChroma, .jpegBalanced: return "jpg"
        case .pngLossless: return "png"
        }
    }

    public var displayName: String {
        switch self {
        case .jpegFullChroma: return "JPEG · 4:4:4 Full Chroma (Sharpest)"
        case .jpegBalanced: return "JPEG · Custom Quality (Smaller)"
        case .pngLossless: return "PNG · Lossless"
        }
    }

    public var shortLabel: String {
        switch self {
        case .jpegFullChroma: return "JPEG 4:4:4"
        case .jpegBalanced: return "JPEG 4:2:0"
        case .pngLossless: return "PNG Lossless"
        }
    }

    public static func parse(_ string: String) -> OutputFormat? {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "jpeg-444", "jpg-444", "444", "full-chroma", "max":
            return .jpegFullChroma
        case "jpeg", "jpg", "jpeg-420", "420", "balanced":
            return .jpegBalanced
        case "png", "lossless":
            return .pngLossless
        default:
            return nil
        }
    }
}

/// Output sharpening profile applied to luminance after downscaling.
/// Uses dual-frequency micro-acutance with smooth noise masking and asymmetric bright-halo suppression.
public enum SharpeningLevel: Sendable, Codable, Equatable, Hashable {
    case off
    case subtle
    case medium
    case crisp
    case custom(amount: Double, radius: Double, threshold: Double)

    public struct Parameters: Sendable, Equatable {
        public let amount: Double
        public let radius: Double
        public let threshold: Double
        /// Subtle secondary clarity weight (fraction of `amount`) for micro-contrast depth.
        public let clarityRatio: Double
        /// Bright-halo suppression multiplier (< 1.0 prevents white ringing outlines while keeping crisp dark edges).
        public let positiveHaloFactor: Double

        public init(
            amount: Double,
            radius: Double,
            threshold: Double,
            clarityRatio: Double = 0.16,
            positiveHaloFactor: Double = 0.78
        ) {
            self.amount = amount
            self.radius = radius
            self.threshold = threshold
            self.clarityRatio = clarityRatio
            self.positiveHaloFactor = positiveHaloFactor
        }
    }

    public var parameters: Parameters? {
        switch self {
        case .off:
            return nil
        case .subtle:
            // Light screen sharpening (gentle micro-acutance)
            return Parameters(amount: 0.45, radius: 0.48, threshold: 0.008, clarityRatio: 0.12, positiveHaloFactor: 0.80)
        case .medium:
            // Standard screen sharpening (calibrated to match Lightroom "Sharpen for Screen: Standard")
            return Parameters(amount: 0.85, radius: 0.52, threshold: 0.006, clarityRatio: 0.16, positiveHaloFactor: 0.78)
        case .crisp:
            // High screen sharpening (matches Lightroom "Sharpen for Screen: High" with halo control)
            return Parameters(amount: 1.25, radius: 0.58, threshold: 0.005, clarityRatio: 0.18, positiveHaloFactor: 0.75)
        case let .custom(amount, radius, threshold):
            guard amount > 0.001, radius > 0.05 else { return nil }
            return Parameters(
                amount: min(max(amount, 0.0), 2.5),
                radius: min(max(radius, 0.25), 3.0),
                threshold: min(max(threshold, 0.0), 0.1),
                clarityRatio: 0.15,
                positiveHaloFactor: 0.78
            )
        }
    }

    public var displayName: String {
        switch self {
        case .off: return "Off"
        case .subtle: return "Low"
        case .medium: return "Standard"
        case .crisp: return "High"
        case .custom: return "Custom"
        }
    }

    public static func parse(_ string: String) -> SharpeningLevel? {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "off", "none", "0":
            return .off
        case "subtle", "low":
            return .subtle
        case "medium", "med", "standard", "std":
            return .medium
        case "crisp", "high", "strong":
            return .crisp
        default:
            if let amount = Double(string) {
                return amount <= 0 ? .off : .custom(amount: amount, radius: 0.52, threshold: 0.006)
            }
            return nil
        }
    }
}

/// Controls which EXIF/IPTC/GPS metadata is preserved on exported files.
public enum MetadataPolicy: String, Sendable, Codable, CaseIterable, Identifiable {
    case stripPrivateKeepCopyright = "keep-copyright"
    case stripAll = "strip-all"
    case preserveAll = "preserve-all"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .stripPrivateKeepCopyright:
            return "Strip GPS & Camera EXIF (Keep Copyright)"
        case .stripAll:
            return "Strip All Metadata"
        case .preserveAll:
            return "Preserve All EXIF/IPTC"
        }
    }
}

/// Backdrop surface behind the foreground photo when EXIF / Caption Frame is enabled.
public enum ExifFrameBackdrop: String, Sendable, Codable, CaseIterable, Identifiable, Hashable {
    case blurredPhoto = "blur"
    case solidBorderColor = "solid"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .blurredPhoto: return "Blurred Photo"
        case .solidBorderColor: return "Solid Gallery Mat"
        }
    }

    public static func parse(_ string: String) -> ExifFrameBackdrop? {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "blur", "blurred", "photo", "ambient": return .blurredPhoto
        case "solid", "mat", "border", "gallery", "polaroid", "leica": return .solidBorderColor
        default: return nil
        }
    }
}

/// Controls text contrast mode for the EXIF / Caption Frame overlay.
public enum ExifFrameTextAppearance: String, Sendable, Codable, CaseIterable, Identifiable, Hashable {
    case auto = "auto"
    case light = "light"
    case dark = "dark"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Auto Contrast"
        case .light: return "Light Text"
        case .dark: return "Dark Text"
        }
    }

    public static func parse(_ string: String) -> ExifFrameTextAppearance? {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "auto": return .auto
        case "light", "white": return .light
        case "dark", "black": return .dark
        default: return nil
        }
    }
}

/// Toggleable blurred or solid gallery frame with camera, lens, EXIF shot typography, and optional custom caption.
public struct ExifFrameStyle: Sendable, Codable, Equatable, Hashable {
    public var isEnabled: Bool
    public var backdrop: ExifFrameBackdrop
    public var showCameraModel: Bool
    public var showLens: Bool
    public var showExposureSettings: Bool
    /// Optional custom handle, title, or location line rendered cleanly in the footer (e.g. "@yourhandle").
    public var customCaption: String?
    /// Normalized blur strength (0.20 to 1.00). Default 0.72 produces a creamy, photographic backdrop.
    public var blurIntensity: Double
    public var roundedCorners: Bool
    public var dropShadow: Bool
    public var textAppearance: ExifFrameTextAppearance

    public init(
        isEnabled: Bool = false,
        backdrop: ExifFrameBackdrop = .blurredPhoto,
        showCameraModel: Bool = true,
        showLens: Bool = true,
        showExposureSettings: Bool = true,
        customCaption: String? = nil,
        blurIntensity: Double = 0.72,
        roundedCorners: Bool = true,
        dropShadow: Bool = true,
        textAppearance: ExifFrameTextAppearance = .auto
    ) {
        self.isEnabled = isEnabled
        self.backdrop = backdrop
        self.showCameraModel = showCameraModel
        self.showLens = showLens
        self.showExposureSettings = showExposureSettings
        let trimmedCaption = customCaption?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customCaption = (trimmedCaption?.isEmpty == false) ? trimmedCaption : nil
        self.blurIntensity = min(max(blurIntensity, 0.20), 1.0)
        self.roundedCorners = roundedCorners
        self.dropShadow = dropShadow
        self.textAppearance = textAppearance
    }

    public static let disabled = ExifFrameStyle(isEnabled: false)
    public static let standard = ExifFrameStyle(isEnabled: true)
    public static let solidGallery = ExifFrameStyle(
        isEnabled: true,
        backdrop: .solidBorderColor,
        roundedCorners: false,
        dropShadow: false
    )
}

/// Number of seamless Instagram carousel slides to slice a wide/panoramic photo into.
public enum CarouselSplitCount: Int, Sendable, Codable, CaseIterable, Identifiable, Hashable {
    case off = 1
    case twoSlides = 2
    case threeSlides = 3

    public var id: Int { rawValue }
    public var isEnabled: Bool { rawValue > 1 }

    public var displayName: String {
        switch self {
        case .off: return "Off"
        case .twoSlides: return "2 Slides"
        case .threeSlides: return "3 Slides"
        }
    }

    public static func parse(_ string: String) -> CarouselSplitCount? {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "0", "1", "off", "none": return .off
        case "2", "2x", "two": return .twoSlides
        case "3", "3x", "three": return .threeSlides
        default: return nil
        }
    }
}

/// How the source photo fills the combined multi-slide panoramic strip before slicing.
public enum CarouselSplitFit: String, Sendable, Codable, CaseIterable, Identifiable, Hashable {
    /// Aspect-fills the combined multi-slide strip edge-to-edge (zero top/bottom gaps; ideal for 3:2 in 2x 4:5).
    case fillEdgeToEdge = "fill"
    /// Aspect-fits the entire uncropped photo inside the strip with seamless matching top/bottom borders.
    case fitUncropped = "fit"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fillEdgeToEdge: return "Full Bleed (Fill)"
        case .fitUncropped: return "Uncropped (Fit)"
        }
    }

    public static func parse(_ string: String) -> CarouselSplitFit? {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "fill", "bleed", "cover", "edge": return .fillEdgeToEdge
        case "fit", "uncropped", "contain": return .fitUncropped
        default: return nil
        }
    }
}

/// Normalized pan offset (`-1.0 ... 1.0`) for reframing cropped Full-Bleed carousel splits.
/// - `x = -1.0`: far left edge of source photo, `0.0`: centered, `+1.0`: far right edge.
/// - `y = -1.0`: top edge of source photo, `0.0`: centered, `+1.0`: bottom edge.
public struct CropPanOffset: Sendable, Codable, Equatable, Hashable {
    public var x: Double
    public var y: Double

    public init(x: Double = 0.0, y: Double = 0.0) {
        self.x = min(max(x, -1.0), 1.0)
        self.y = min(max(y, -1.0), 1.0)
    }

    public static let zero = CropPanOffset(x: 0.0, y: 0.0)

    public var isCentered: Bool {
        abs(x) < 1e-4 && abs(y) < 1e-4
    }
}

/// Which axis has crop slack when a photo is full-bleed cropped into a multi-slide strip.
public enum SplitCropAxis: Sendable, Equatable {
    case none
    case horizontal
    case vertical
}

/// Configuration for slicing a wide photo cleanly across 2 or 3 seamless carousel slides.
public struct CarouselSplitConfig: Sendable, Codable, Equatable, Hashable {
    public var slideCount: CarouselSplitCount
    public var fit: CarouselSplitFit
    public var cropPan: CropPanOffset

    public init(
        slideCount: CarouselSplitCount = .off,
        fit: CarouselSplitFit = .fillEdgeToEdge,
        cropPan: CropPanOffset = .zero
    ) {
        self.slideCount = slideCount
        self.fit = fit
        self.cropPan = cropPan
    }

    public var isEnabled: Bool { slideCount.isEnabled }
    public static let off = CarouselSplitConfig(slideCount: .off)
}

/// Composition grid line pattern overlaid directly onto the photo area.
public enum CompositionGridPattern: String, Sendable, Codable, CaseIterable, Identifiable, Hashable {
    case ruleOfThirds = "thirds"
    case goldenRatio = "golden"
    case centerCross = "center"
    case grid4x4 = "4x4"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ruleOfThirds: return "3×3 Thirds"
        case .goldenRatio: return "Golden (Phi)"
        case .centerCross: return "2×2 Center"
        case .grid4x4: return "4×4 Grid"
        }
    }

    /// Normalized fractional positions (`0 < p < 1`) along each axis where grid lines are drawn.
    public var normalizedDivisions: [Double] {
        switch self {
        case .ruleOfThirds:
            return [1.0 / 3.0, 2.0 / 3.0]
        case .goldenRatio:
            return [0.381966, 0.618034]
        case .centerCross:
            return [0.5]
        case .grid4x4:
            return [0.25, 0.5, 0.75]
        }
    }

    public static func parse(_ string: String) -> CompositionGridPattern? {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "thirds", "3x3", "rule-of-thirds", "ruleofthirds", "ig", "social":
            return .ruleOfThirds
        case "golden", "phi", "golden-ratio", "goldenratio":
            return .goldenRatio
        case "center", "2x2", "cross", "crosshair":
            return .centerCross
        case "4x4", "fine", "quad":
            return .grid4x4
        default:
            return nil
        }
    }
}

/// Relative stroke weight for composition grid lines, scaled proportionally to output resolution.
public enum CompositionGridThickness: String, Sendable, Codable, CaseIterable, Identifiable, Hashable {
    case hairline = "hairline"
    case fine = "fine"
    case medium = "medium"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .hairline: return "Hairline"
        case .fine: return "Fine"
        case .medium: return "Medium"
        }
    }

    /// Stroke width factor relative to the reference short edge.
    public var widthFactor: Double {
        switch self {
        case .hairline: return 0.00085
        case .fine: return 0.00145
        case .medium: return 0.00235
        }
    }

    public static func parse(_ string: String) -> CompositionGridThickness? {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "hairline", "thin", "ultra-thin": return .hairline
        case "fine", "normal", "default", "regular": return .fine
        case "medium", "bold", "thick": return .medium
        default: return nil
        }
    }
}

/// Stroke color for the composition grid overlay.
public enum CompositionGridColor: String, Sendable, Codable, CaseIterable, Identifiable, Hashable {
    case white = "white"
    case black = "black"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .white: return "White"
        case .black: return "Black"
        }
    }

    public static func parse(_ string: String) -> CompositionGridColor? {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "white", "light": return .white
        case "black", "dark": return .black
        default: return nil
        }
    }
}

/// Controls whether composition grid lines span the entire multi-slide strip (before slicing)
/// or repeat cleanly inside each individual slide (after slicing).
public enum CompositionGridSlicePlacement: String, Sendable, Codable, CaseIterable, Identifiable, Hashable {
    case perSlide = "per-slide"
    case fullPanorama = "panorama"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .perSlide: return "Each Slide (After Slice)"
        case .fullPanorama: return "Full Panorama (Before Slice)"
        }
    }

    public static func parse(_ string: String) -> CompositionGridSlicePlacement? {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "per-slide", "slide", "after", "each": return .perSlide
        case "panorama", "pano", "full", "before", "whole": return .fullPanorama
        default: return nil
        }
    }
}

/// Toggleable social/editorial composition grid overlay baked into the exported photo area.
public struct CompositionGridStyle: Sendable, Codable, Equatable, Hashable {
    public var isEnabled: Bool
    public var pattern: CompositionGridPattern
    public var thickness: CompositionGridThickness
    public var color: CompositionGridColor
    /// Line opacity (`0.15 ... 1.00`). Default `0.72` gives a clean editorial sheen.
    public var opacity: Double
    /// Draws a subtle contrasting hairline drop shadow behind grid lines for bright-sky legibility.
    public var subtleShadow: Bool
    /// Optional subtle camera viewfinder corner brackets and focus reticle.
    public var showViewfinderAccents: Bool
    /// Placement relative to Seamless Carousel Split (ignored on single-photo exports).
    public var slicePlacement: CompositionGridSlicePlacement

    public init(
        isEnabled: Bool = false,
        pattern: CompositionGridPattern = .ruleOfThirds,
        thickness: CompositionGridThickness = .fine,
        color: CompositionGridColor = .white,
        opacity: Double = 0.72,
        subtleShadow: Bool = true,
        showViewfinderAccents: Bool = false,
        slicePlacement: CompositionGridSlicePlacement = .perSlide
    ) {
        self.isEnabled = isEnabled
        self.pattern = pattern
        self.thickness = thickness
        self.color = color
        self.opacity = min(max(opacity, 0.15), 1.0)
        self.subtleShadow = subtleShadow
        self.showViewfinderAccents = showViewfinderAccents
        self.slicePlacement = slicePlacement
    }

    public static let disabled = CompositionGridStyle(isEnabled: false)
    public static let ruleOfThirds = CompositionGridStyle(isEnabled: true, pattern: .ruleOfThirds)
}

/// Normalized camera, lens, and exposure data extracted from source EXIF/TIFF metadata.
public struct ExifShotInfo: Sendable, Equatable {
    public let brand: String?
    public let model: String?
    public let lens: String?
    public let focalLength: String?
    public let aperture: String?
    public let shutterSpeed: String?
    public let iso: String?

    public init(
        brand: String? = nil,
        model: String? = nil,
        lens: String? = nil,
        focalLength: String? = nil,
        aperture: String? = nil,
        shutterSpeed: String? = nil,
        iso: String? = nil
    ) {
        self.brand = brand
        self.model = model
        self.lens = lens
        self.focalLength = focalLength
        self.aperture = aperture
        self.shutterSpeed = shutterSpeed
        self.iso = iso
    }

    public var exposureItems: [String] {
        [focalLength, aperture, shutterSpeed, iso].compactMap { $0 }.filter { !$0.isEmpty }
    }

    public var exposureLine: String? {
        let items = exposureItems
        return items.isEmpty ? nil : items.joined(separator: "   ")
    }

    public var hasCameraLine: Bool {
        (brand != nil && !(brand?.isEmpty ?? true)) || (model != nil && !(model?.isEmpty ?? true))
    }

    public var hasAnyInfo: Bool {
        hasCameraLine || (lens != nil && !(lens?.isEmpty ?? true)) || exposureLine != nil
    }
}

/// Complete configuration for an export run.
public struct ExportConfig: Sendable, Codable, Equatable {
    public var fitMode: FitMode
    public var subfolderName: String
    public var borderColor: BorderColor
    /// Optional aesthetic gallery border around the photo, expressed as a fraction of the short edge (0.0 to 0.25).
    public var galleryMarginPercent: Double
    /// Toggleable blurred or solid gallery frame with camera, lens, EXIF, and custom caption overlay.
    public var exifFrame: ExifFrameStyle
    /// Optional social/editorial composition grid overlay drawn cleanly inside the photo bounds.
    public var compositionGrid: CompositionGridStyle
    /// Optional seamless multi-slide carousel slicer (2 or 3 slides).
    public var carouselSplit: CarouselSplitConfig
    /// Output encoding format & chroma subsampling mode. Default is 4:4:4 full-chroma JPEG.
    public var outputFormat: OutputFormat
    /// JPEG compression quality (0.50 to 1.00) used when `outputFormat == .jpegBalanced`.
    public var jpegQuality: Double
    public var sharpening: SharpeningLevel
    public var metadataPolicy: MetadataPolicy
    /// Optional copyright text written to TIFF/IPTC when metadata policy keeps copyright.
    public var copyrightOverride: String?
    public var allowUpscaling: Bool
    public var skipExisting: Bool
    /// When false (default), processes JPEG files (.jpg, .jpeg). When true, also accepts PNG, TIFF, and HEIC.
    public var includeAllImageFormats: Bool
    /// Convert output to sRGB IEC61966-2.1 ICC color space (strongly recommended for social platforms).
    public var convertToSRGB: Bool

    public init(
        fitMode: FitMode,
        subfolderName: String = "instagram",
        borderColor: BorderColor = .pureWhite,
        galleryMarginPercent: Double = 0.0,
        exifFrame: ExifFrameStyle = .disabled,
        compositionGrid: CompositionGridStyle = .disabled,
        carouselSplit: CarouselSplitConfig = .off,
        outputFormat: OutputFormat = .jpegFullChroma,
        jpegQuality: Double = 0.92,
        sharpening: SharpeningLevel = .medium,
        metadataPolicy: MetadataPolicy = .stripPrivateKeepCopyright,
        copyrightOverride: String? = nil,
        allowUpscaling: Bool = false,
        skipExisting: Bool = false,
        includeAllImageFormats: Bool = false,
        convertToSRGB: Bool = true
    ) {
        self.fitMode = fitMode
        self.subfolderName = subfolderName
        self.borderColor = borderColor
        self.galleryMarginPercent = min(max(galleryMarginPercent, 0.0), 0.25)
        self.exifFrame = exifFrame
        self.compositionGrid = compositionGrid
        self.carouselSplit = carouselSplit
        self.outputFormat = outputFormat
        self.jpegQuality = min(max(jpegQuality, 0.50), 1.0)
        self.sharpening = sharpening
        self.metadataPolicy = metadataPolicy
        self.copyrightOverride = copyrightOverride
        self.allowUpscaling = allowUpscaling
        self.skipExisting = skipExisting
        self.includeAllImageFormats = includeAllImageFormats
        self.convertToSRGB = convertToSRGB
    }

    public static func from(preset: PlatformPreset) -> ExportConfig {
        ExportConfig(
            fitMode: preset.fitMode,
            subfolderName: preset.defaultSubfolder,
            borderColor: .pureWhite,
            galleryMarginPercent: preset.defaultMarginPercent,
            exifFrame: .disabled,
            carouselSplit: .off,
            outputFormat: .jpegFullChroma,
            jpegQuality: preset.recommendedQuality,
            sharpening: .medium,
            metadataPolicy: .stripPrivateKeepCopyright,
            copyrightOverride: nil,
            allowUpscaling: false,
            skipExisting: false,
            includeAllImageFormats: false,
            convertToSRGB: true
        )
    }
}

/// Computed pixel geometry for resizing and compositing a single image.
public struct LayoutPlan: Sendable, Equatable {
    public let sourceWidth: Int
    public let sourceHeight: Int
    public let canvasWidth: Int
    public let canvasHeight: Int
    public let imageWidth: Int
    public let imageHeight: Int
    public let offsetX: Int
    public let offsetY: Int
    public let paddedForAspectRatio: Bool
    /// Height in pixels reserved at the bottom of the canvas for the EXIF frame footer (0 when disabled).
    public let footerHeight: Int
    /// Number of horizontal slides this canvas represents (1 normally, 2 or 3 for seamless carousel split).
    public let slideCount: Int

    public init(
        sourceWidth: Int,
        sourceHeight: Int,
        canvasWidth: Int,
        canvasHeight: Int,
        imageWidth: Int,
        imageHeight: Int,
        offsetX: Int,
        offsetY: Int,
        paddedForAspectRatio: Bool,
        footerHeight: Int = 0,
        slideCount: Int = 1
    ) {
        self.sourceWidth = sourceWidth
        self.sourceHeight = sourceHeight
        self.canvasWidth = canvasWidth
        self.canvasHeight = canvasHeight
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.paddedForAspectRatio = paddedForAspectRatio
        self.footerHeight = footerHeight
        self.slideCount = max(1, slideCount)
    }

    public var slideWidth: Int { canvasWidth / max(1, slideCount) }

    /// For a Full-Bleed carousel split, reports which axis has hidden crop slack (horizontal vs vertical).
    public var fullBleedCropAxis: SplitCropAxis {
        guard slideCount > 1, sourceWidth > 0, sourceHeight > 0, imageWidth > 0, imageHeight > 0 else {
            return .none
        }
        let srcAspect = Double(sourceWidth) / Double(sourceHeight)
        let dstAspect = Double(imageWidth) / Double(imageHeight)
        let relDiff = abs(srcAspect - dstAspect) / max(srcAspect, dstAspect)
        if relDiff < 0.004 {
            return .none
        }
        return srcAspect > dstAspect ? .horizontal : .vertical
    }

    /// Ratio of hidden cropped pixels to visible pixels along `fullBleedCropAxis` (for exact 1:1 UI drag tracking).
    public var fullBleedSlackRatio: Double {
        guard sourceWidth > 0, sourceHeight > 0, imageWidth > 0, imageHeight > 0 else { return 0.0 }
        let srcAspect = Double(sourceWidth) / Double(sourceHeight)
        let dstAspect = Double(imageWidth) / Double(imageHeight)
        switch fullBleedCropAxis {
        case .none:
            return 0.0
        case .horizontal:
            return max(0.0, (srcAspect / dstAspect) - 1.0)
        case .vertical:
            return max(0.0, (dstAspect / srcAspect) - 1.0)
        }
    }

    public var hasBorders: Bool {
        canvasWidth > imageWidth || canvasHeight > imageHeight
    }

    public var topBorder: Int { offsetY }
    public var bottomBorder: Int { max(0, canvasHeight - imageHeight - offsetY) }
    public var leftBorder: Int { offsetX }
    public var rightBorder: Int { max(0, canvasWidth - imageWidth - offsetX) }

    public var sourceAspectRatio: Double {
        Double(sourceWidth) / Double(max(1, sourceHeight))
    }

    public var canvasAspectRatio: Double {
        Double(canvasWidth) / Double(max(1, canvasHeight))
    }
}

/// Outcome of processing a single source image (producing 1 file, or 2–3 slide files when carousel split is enabled).
public struct ImageProcessResult: Sendable {
    public let sourceURL: URL
    public let outputURL: URL
    public let outputURLs: [URL]
    public let layout: LayoutPlan
    public let sourceFileSize: Int64
    public let outputFileSize: Int64
    public let durationSeconds: Double
    public let skipped: Bool

    public init(
        sourceURL: URL,
        outputURL: URL,
        outputURLs: [URL]? = nil,
        layout: LayoutPlan,
        sourceFileSize: Int64,
        outputFileSize: Int64,
        durationSeconds: Double,
        skipped: Bool
    ) {
        self.sourceURL = sourceURL
        self.outputURL = outputURL
        self.outputURLs = outputURLs ?? [outputURL]
        self.layout = layout
        self.sourceFileSize = sourceFileSize
        self.outputFileSize = outputFileSize
        self.durationSeconds = durationSeconds
        self.skipped = skipped
    }
}

/// Failure record for an individual file during batch processing.
public struct ImageProcessFailure: Sendable {
    public let sourceURL: URL
    public let errorDescription: String

    public init(sourceURL: URL, errorDescription: String) {
        self.sourceURL = sourceURL
        self.errorDescription = errorDescription
    }
}

/// Aggregate result for a folder batch export.
public struct BatchSummary: Sendable {
    public let inputFolder: URL
    public let outputFolder: URL
    public let results: [ImageProcessResult]
    public let failures: [ImageProcessFailure]
    public let totalDurationSeconds: Double

    public var processedCount: Int { results.filter { !$0.skipped }.count }
    public var exportedFileCount: Int { results.filter { !$0.skipped }.reduce(0) { $0 + $1.outputURLs.count } }
    public var skippedCount: Int { results.filter(\.skipped).count }
    public var failedCount: Int { failures.count }
    public var borderedCount: Int { results.filter { !$0.skipped && $0.layout.hasBorders }.count }
    /// Ordered URLs of all newly exported output files (including split slide files).
    public var exportedFileURLs: [URL] { results.filter { !$0.skipped }.flatMap(\.outputURLs) }
    /// Ordered URLs of all output files represented by this batch (including existing files when `skipExisting` is on).
    public var allOutputFileURLs: [URL] { results.flatMap(\.outputURLs) }
}

/// Progress update emitted as files complete during a batch run.
public struct BatchProgress: Sendable {
    public let completed: Int
    public let total: Int
    public let currentFileName: String
    public let latestResult: ImageProcessResult?
    public let latestFailure: ImageProcessFailure?
}

/// Named export target for multi-platform batch runs.
public struct MultiTargetSpec: Sendable {
    public let preset: PlatformPreset
    public let config: ExportConfig

    public init(preset: PlatformPreset, config: ExportConfig) {
        self.preset = preset
        self.config = config
    }
}

/// Progress emitted across a multi-target export run.
public struct MultiBatchProgress: Sendable {
    public let completed: Int
    public let total: Int
    public let currentTargetName: String
    public let currentFileName: String
}

/// Aggregate result across multiple platform export targets.
public struct MultiBatchSummary: Sendable {
    public struct TargetResult: Sendable {
        public let preset: PlatformPreset
        public let summary: BatchSummary
    }

    public let inputFolder: URL
    public let targets: [TargetResult]
    public let totalDurationSeconds: Double

    public var totalProcessedPhotos: Int { targets.reduce(0) { $0 + $1.summary.processedCount } }
    public var totalExportedFiles: Int { targets.reduce(0) { $0 + $1.summary.exportedFileCount } }
    public var totalFailedCount: Int { targets.reduce(0) { $0 + $1.summary.failedCount } }
    public var outputFolders: [URL] { targets.map(\.summary.outputFolder) }
    public var exportedFileURLs: [URL] { targets.flatMap { $0.summary.exportedFileURLs } }
    public var allOutputFileURLs: [URL] { targets.flatMap { $0.summary.allOutputFileURLs } }
}

public enum FrameFitError: Error, LocalizedError, Sendable {
    case unreadableImage(URL)
    case invalidDimensions(Int, Int)
    case colorSpaceUnavailable
    case bufferAllocationFailed
    case vImageError(Int, String)
    case destinationCreationFailed(URL)
    case imageEncodeFailed(URL)
    case inputFolderNotFound(URL)
    case noMatchingImagesFound(URL)

    public var errorDescription: String? {
        switch self {
        case .unreadableImage(let url):
            return "Could not decode image: \(url.lastPathComponent)"
        case let .invalidDimensions(w, h):
            return "Invalid image dimensions: \(w)x\(h)"
        case .colorSpaceUnavailable:
            return "Required sRGB / Linear sRGB color space is unavailable"
        case .bufferAllocationFailed:
            return "Failed to allocate image processing buffer"
        case let .vImageError(code, step):
            return "Accelerate vImage error (\(code)) during \(step)"
        case .destinationCreationFailed(let url):
            return "Failed to create output file at \(url.path)"
        case .imageEncodeFailed(let url):
            return "Failed to finalize encoding for \(url.lastPathComponent)"
        case .inputFolderNotFound(let url):
            return "Folder does not exist or is not a directory: \(url.path)"
        case .noMatchingImagesFound(let url):
            return "No matching JPEG images found in \(url.path)"
        }
    }
}
