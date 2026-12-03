import Foundation

public enum PlatformCategory: String, Sendable, Codable, CaseIterable, Identifiable {
    case instagramHD = "Instagram · High-Res (1440px)"
    case instagramClassic = "Instagram · Classic (1080px)"
    case tiktok = "TikTok & Stories"
    case reddit = "Reddit"

    public var id: String { rawValue }
}

public struct PlatformPreset: Sendable, Codable, Identifiable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let category: PlatformCategory
    public let subtitle: String
    public let defaultSubfolder: String
    public let fitMode: FitMode
    public let recommendedQuality: Double
    public let defaultMarginPercent: Double

    public init(
        id: String,
        name: String,
        category: PlatformCategory,
        subtitle: String,
        defaultSubfolder: String,
        fitMode: FitMode,
        recommendedQuality: Double = 0.92,
        defaultMarginPercent: Double = 0.0
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.subtitle = subtitle
        self.defaultSubfolder = defaultSubfolder
        self.fitMode = fitMode
        self.recommendedQuality = recommendedQuality
        self.defaultMarginPercent = defaultMarginPercent
    }

    public var dimensionsSummary: String {
        switch fitMode {
        case let .smartFit(targetWidth, minAspect, maxAspect):
            let maxH = Int(round(Double(targetWidth) / minAspect))
            let minH = Int(round(Double(targetWidth) / maxAspect))
            return "\(targetWidth)px wide (\(minH)–\(maxH)px tall)"
        case let .uniformCanvas(width, height):
            return "\(width) × \(height)px"
        case let .maxLongEdge(pixels):
            return "Max \(pixels)px long edge"
        }
    }

    // MARK: - Instagram High-Res (1440px)

    public static let instagramSmart = PlatformPreset(
        id: "instagram-smart",
        name: "Instagram Feed · Smart Fit (1440px)",
        category: .instagramHD,
        subtitle: "1440px wide · Pads only if outside 4:5 – 1.91:1 (up to 1440×1800)",
        defaultSubfolder: "instagram",
        fitMode: .smartFit(targetWidth: 1440, minAspect: 4.0 / 5.0, maxAspect: 1.91),
        recommendedQuality: 0.93
    )

    public static let instagramCarousel4x5 = PlatformPreset(
        id: "instagram-4x5",
        name: "Instagram Carousel · 4:5 (1440×1800)",
        category: .instagramHD,
        subtitle: "Uniform 1440×1800 · High-res 4:5 portrait & carousels",
        defaultSubfolder: "instagram-4x5",
        fitMode: .uniformCanvas(width: 1440, height: 1800),
        recommendedQuality: 0.93
    )

    public static let instagramGrid3x4 = PlatformPreset(
        id: "instagram-3x4",
        name: "Instagram Grid / Feed · 3:4 (1440×1920)",
        category: .instagramHD,
        subtitle: "Uniform 1440×1920 · Matches 3:4 profile grid ratio",
        defaultSubfolder: "instagram-3x4",
        fitMode: .uniformCanvas(width: 1440, height: 1920),
        recommendedQuality: 0.93
    )

    public static let instagramSquare1x1 = PlatformPreset(
        id: "instagram-1x1",
        name: "Instagram Square · 1:1 (1440×1440)",
        category: .instagramHD,
        subtitle: "Uniform 1440×1440 · High-res gallery square framing",
        defaultSubfolder: "instagram-1x1",
        fitMode: .uniformCanvas(width: 1440, height: 1440),
        recommendedQuality: 0.93
    )

    // MARK: - Instagram Classic (1080px)

    public static let instagramClassicSmart = PlatformPreset(
        id: "instagram-1080-smart",
        name: "Instagram Feed · Smart Fit (1080px)",
        category: .instagramClassic,
        subtitle: "1080px wide · Pads only if outside 4:5 – 1.91:1 (up to 1080×1350)",
        defaultSubfolder: "instagram-1080",
        fitMode: .smartFit(targetWidth: 1080, minAspect: 4.0 / 5.0, maxAspect: 1.91),
        recommendedQuality: 0.92
    )

    public static let instagramClassic4x5 = PlatformPreset(
        id: "instagram-1080-4x5",
        name: "Instagram Carousel · 4:5 (1080×1350)",
        category: .instagramClassic,
        subtitle: "Uniform 1080×1350 · Classic Instagram 4:5 baseline",
        defaultSubfolder: "instagram-1080-4x5",
        fitMode: .uniformCanvas(width: 1080, height: 1350),
        recommendedQuality: 0.92
    )

    public static let instagramClassic3x4 = PlatformPreset(
        id: "instagram-1080-3x4",
        name: "Instagram Grid / Feed · 3:4 (1080×1440)",
        category: .instagramClassic,
        subtitle: "Uniform 1080×1440 · Classic 3:4 grid baseline",
        defaultSubfolder: "instagram-1080-3x4",
        fitMode: .uniformCanvas(width: 1080, height: 1440),
        recommendedQuality: 0.92
    )

    public static let instagramClassic1x1 = PlatformPreset(
        id: "instagram-1080-1x1",
        name: "Instagram Square · 1:1 (1080×1080)",
        category: .instagramClassic,
        subtitle: "Uniform 1080×1080 · Classic square baseline",
        defaultSubfolder: "instagram-1080-1x1",
        fitMode: .uniformCanvas(width: 1080, height: 1080),
        recommendedQuality: 0.92
    )

    // MARK: - TikTok & Stories

    public static let storiesTikTok = PlatformPreset(
        id: "stories-tiktok",
        name: "Stories & TikTok · 9:16 (1080×1920)",
        category: .tiktok,
        subtitle: "Uniform 1080×1920 · Standard full-screen vertical framing",
        defaultSubfolder: "stories-tiktok",
        fitMode: .uniformCanvas(width: 1080, height: 1920),
        recommendedQuality: 0.92
    )

    public static let storiesTikTokHD = PlatformPreset(
        id: "stories-tiktok-hd",
        name: "Stories & TikTok HD · 9:16 (1440×2560)",
        category: .tiktok,
        subtitle: "Uniform 1440×2560 · High-res vertical master for Stories & TikTok",
        defaultSubfolder: "stories-tiktok-hd",
        fitMode: .uniformCanvas(width: 1440, height: 2560),
        recommendedQuality: 0.93
    )

    // MARK: - Reddit

    public static let reddit2048 = PlatformPreset(
        id: "reddit-2048",
        name: "Reddit Standard (2048px)",
        category: .reddit,
        subtitle: "Max 2048px long edge · Original aspect ratio",
        defaultSubfolder: "reddit-2048",
        fitMode: .maxLongEdge(pixels: 2048),
        recommendedQuality: 0.93
    )

    public static let reddit4096 = PlatformPreset(
        id: "reddit-4096",
        name: "Reddit High-Res (4096px)",
        category: .reddit,
        subtitle: "Max 4096px long edge · Maximum detail for photography subs",
        defaultSubfolder: "reddit-4096",
        fitMode: .maxLongEdge(pixels: 4096),
        recommendedQuality: 0.94
    )

    public static let builtIn: [PlatformPreset] = [
        .instagramSmart,
        .instagramCarousel4x5,
        .instagramGrid3x4,
        .instagramSquare1x1,
        .instagramClassicSmart,
        .instagramClassic4x5,
        .instagramClassic3x4,
        .instagramClassic1x1,
        .storiesTikTok,
        .storiesTikTokHD,
        .reddit2048,
        .reddit4096
    ]

    public static func find(id: String) -> PlatformPreset? {
        let key = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = builtIn.first(where: { $0.id == key }) {
            return exact
        }
        switch key {
        case "ig", "instagram", "ig-smart", "feed", "1440", "ig-hd":
            return .instagramSmart
        case "ig-4x5", "4x5", "4:5", "carousel", "portrait", "1440x1800":
            return .instagramCarousel4x5
        case "ig-3x4", "3x4", "3:4", "grid", "1440x1920":
            return .instagramGrid3x4
        case "ig-1x1", "1x1", "1:1", "square", "1440x1440":
            return .instagramSquare1x1
        case "1080", "ig-1080", "1080-smart":
            return .instagramClassicSmart
        case "1080-4x5", "1080x1350":
            return .instagramClassic4x5
        case "1080-3x4", "1080x1440":
            return .instagramClassic3x4
        case "1080-1x1", "1080x1080":
            return .instagramClassic1x1
        case "tiktok", "story", "stories", "reels", "9x16", "9:16":
            return .storiesTikTok
        case "tiktok-hd", "stories-hd", "1440x2560":
            return .storiesTikTokHD
        case "reddit", "reddit-2k", "2048":
            return .reddit2048
        case "reddit-4k", "reddit-hd", "4096":
            return .reddit4096
        default:
            return nil
        }
    }
}
