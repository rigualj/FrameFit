import Foundation
import ImageIO

public enum ExifExtractor {
    /// Extracts clean, display-ready camera, lens, and exposure strings from an ImageIO properties dictionary.
    public static func extract(from properties: [CFString: Any]) -> ExifShotInfo {
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let exifAux = properties[kCGImagePropertyExifAuxDictionary] as? [CFString: Any]

        let rawMake = (tiff?[kCGImagePropertyTIFFMake] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawModel = (tiff?[kCGImagePropertyTIFFModel] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let brand = normalizeBrand(rawMake)
        let model = cleanModel(rawModel, brand: brand, rawMake: rawMake)

        let rawLens = (exif?[kCGImagePropertyExifLensModel] as? String)
            ?? (exifAux?[kCGImagePropertyExifAuxLensModel] as? String)
        let lens = rawLens?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty

        let focalLength = extractFocalLength(from: exif)
        let aperture = extractAperture(from: exif)
        let shutterSpeed = extractShutterSpeed(from: exif)
        let iso = extractISO(from: exif)

        return ExifShotInfo(
            brand: brand,
            model: model,
            lens: lens,
            focalLength: focalLength,
            aperture: aperture,
            shutterSpeed: shutterSpeed,
            iso: iso
        )
    }

    // MARK: - Normalization Helpers

    static func normalizeBrand(_ rawMake: String?) -> String? {
        guard let trimmed = rawMake?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }

        let upper = trimmed.uppercased()
        if upper.contains("SONY") { return "SONY" }
        if upper.contains("CANON") { return "CANON" }
        if upper.contains("NIKON") { return "NIKON" }
        if upper.contains("FUJI") { return "FUJIFILM" }
        if upper.contains("LEICA") { return "LEICA" }
        if upper.contains("HASSELBLAD") { return "HASSELBLAD" }
        if upper.contains("RICOH") { return "RICOH" }
        if upper.contains("PENTAX") { return "PENTAX" }
        if upper.contains("OM DIGITAL") || upper.contains("OM SYSTEM") { return "OM SYSTEM" }
        if upper.contains("OLYMPUS") { return "OLYMPUS" }
        if upper.contains("PANASONIC") || upper.contains("LUMIX") { return "LUMIX" }
        if upper.contains("SIGMA") { return "SIGMA" }
        if upper.contains("APPLE") { return "APPLE" }
        if upper.contains("DJI") { return "DJI" }
        if upper.contains("PHASE ONE") { return "PHASE ONE" }
        if upper.contains("MAMIYA") { return "MAMIYA" }
        return upper
    }

    static func cleanModel(_ rawModel: String?, brand: String?, rawMake: String?) -> String? {
        guard let trimmed = rawModel?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }

        // Remove redundant leading brand name when already displayed on the left of the divider
        // e.g. Make "Canon" + Model "Canon EOS R5" -> Brand "CANON" | Model "EOS R5"
        var cleaned = trimmed
        let prefixesToStrip = [brand, rawMake]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for prefix in prefixesToStrip {
            if cleaned.lowercased().hasPrefix(prefix.lowercased() + " ") {
                let dropped = cleaned.dropFirst(prefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
                if !dropped.isEmpty {
                    cleaned = dropped
                    break
                }
            }
        }

        return cleaned.nilIfEmpty
    }

    // MARK: - Exposure Formatters

    static func extractFocalLength(from exif: [CFString: Any]?) -> String? {
        guard let exif else { return nil }
        if let fl = numericDouble(exif[kCGImagePropertyExifFocalLength]), fl > 0 {
            return "\(formatCleanNumber(fl, maxDecimals: 1))mm"
        }
        if let fl35 = numericDouble(exif[kCGImagePropertyExifFocalLenIn35mmFilm]), fl35 > 0 {
            return "\(formatCleanNumber(fl35, maxDecimals: 0))mm"
        }
        return nil
    }

    static func extractAperture(from exif: [CFString: Any]?) -> String? {
        guard let exif, let fNum = numericDouble(exif[kCGImagePropertyExifFNumber]), fNum > 0 else {
            return nil
        }
        return "f/\(formatCleanNumber(fNum, maxDecimals: 1))"
    }

    static func extractShutterSpeed(from exif: [CFString: Any]?) -> String? {
        guard let exif, let exposure = numericDouble(exif[kCGImagePropertyExifExposureTime]), exposure > 0 else {
            return nil
        }
        return formatShutterSpeed(exposure)
    }

    static func formatShutterSpeed(_ seconds: Double) -> String {
        if seconds >= 0.5 {
            return "\(formatCleanNumber(seconds, maxDecimals: 1))s"
        }
        let denominator = max(1, Int(round(1.0 / seconds)))
        return "1/\(denominator)s"
    }

    static func extractISO(from exif: [CFString: Any]?) -> String? {
        guard let exif else { return nil }
        if let ratings = exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber],
           let first = ratings.first, first.intValue > 0 {
            return "ISO\(first.intValue)"
        }
        if let ratings = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int],
           let first = ratings.first, first > 0 {
            return "ISO\(first)"
        }
        if let single = numericDouble(exif[kCGImagePropertyExifISOSpeedRatings]), single > 0 {
            return "ISO\(Int(round(single)))"
        }
        return nil
    }

    private static func numericDouble(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let n = value as? NSNumber { return n.doubleValue }
        if let i = value as? Int { return Double(i) }
        if let s = value as? String { return Double(s) }
        return nil
    }

    private static func formatCleanNumber(_ value: Double, maxDecimals: Int) -> String {
        let roundedInt = value.rounded()
        if abs(value - roundedInt) < 0.04 {
            return "\(Int(roundedInt))"
        }
        let formatted = String(format: "%.\(maxDecimals)f", value)
        if formatted.contains(".") {
            return formatted
                .replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
        }
        return formatted
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
