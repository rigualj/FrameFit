import Foundation
import FrameFitCore

@main
struct FrameFitCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())

        if args.isEmpty || args.contains("-h") || args.contains("--help") {
            printHelp()
            return
        }

        if args.first == "presets" || args.contains("--list-presets") {
            printPresets()
            return
        }

        if args.first == "--version" || args.first == "-v" {
            print("framefit 1.0.0")
            return
        }

        do {
            let parsed = try parseArguments(args)
            try await runExport(parsed)
        } catch let error as CLIError {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            fputs("Run `framefit --help` for usage.\n", stderr)
            exit(2)
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    struct ParsedCommand {
        let inputFolder: URL
        let preset: PlatformPreset
        let config: ExportConfig
        let dryRun: Bool
        let quiet: Bool
    }

    enum CLIError: Error, LocalizedError {
        case missingFolder
        case unknownFlag(String)
        case missingValue(String)
        case invalidValue(String, String)

        var errorDescription: String? {
            switch self {
            case .missingFolder:
                return "Please specify an input folder path."
            case .unknownFlag(let flag):
                return "Unknown option: \(flag)"
            case .missingValue(let flag):
                return "Missing value for option: \(flag)"
            case let .invalidValue(flag, detail):
                return "Invalid value for \(flag): \(detail)"
            }
        }
    }

    static func parseArguments(_ args: [String]) throws -> ParsedCommand {
        var folderPath: String?
        var preset = PlatformPreset.instagramSmart
        var customSubfolder: String?
        var borderColor = BorderColor.pureWhite
        var marginPercent: Double?
        var exifFrame = ExifFrameStyle.disabled
        var outputFormat: OutputFormat?
        var qualityPercent: Double?
        var sharpening = SharpeningLevel.medium
        var metadataPolicy = MetadataPolicy.stripPrivateKeepCopyright
        var copyrightOverride: String?
        var allowUpscaling = false
        var skipExisting = false
        var includeAllFormats = false
        var convertToSRGB = true
        var dryRun = false
        var quiet = false

        var i = 0
        func nextValue(for flag: String) throws -> String {
            i += 1
            guard i < args.count else { throw CLIError.missingValue(flag) }
            return args[i]
        }

        while i < args.count {
            let arg = args[i]
            switch arg {
            case "-p", "--preset":
                let val = try nextValue(for: arg)
                guard let found = PlatformPreset.find(id: val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Run `framefit presets` to see available presets.")
                }
                preset = found

            case "-o", "--subfolder":
                customSubfolder = try nextValue(for: arg)

            case "-b", "--border", "--border-color":
                let val = try nextValue(for: arg)
                guard let color = BorderColor(parsing: val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Use white, black, cream, charcoal, or #RRGGBB.")
                }
                borderColor = color

            case "-m", "--margin":
                let val = try nextValue(for: arg)
                guard let num = Double(val), num >= 0, num <= 25 else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Expected percentage between 0 and 25 (e.g. 4 for 4%).")
                }
                marginPercent = num / 100.0

            case "-f", "--format":
                let val = try nextValue(for: arg)
                guard let fmt = OutputFormat.parse(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Use jpeg-444 (default), jpeg, or png.")
                }
                outputFormat = fmt

            case "-q", "--quality":
                let val = try nextValue(for: arg)
                guard let num = Double(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Expected 50–100 (e.g. 92).")
                }
                let normalized = num > 1.0 ? num / 100.0 : num
                guard normalized >= 0.5 && normalized <= 1.0 else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Expected 50–100.")
                }
                qualityPercent = normalized
                if outputFormat == nil {
                    outputFormat = normalized >= 0.995 ? .jpegFullChroma : .jpegBalanced
                }

            case "-s", "--sharpen":
                let val = try nextValue(for: arg)
                guard let level = SharpeningLevel.parse(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Use off, low, standard, high, or a numeric amount.")
                }
                sharpening = level

            case "--metadata":
                let val = try nextValue(for: arg).lowercased()
                switch val {
                case "keep-copyright", "copyright":
                    metadataPolicy = .stripPrivateKeepCopyright
                case "strip-all", "strip", "none":
                    metadataPolicy = .stripAll
                case "preserve-all", "preserve", "all":
                    metadataPolicy = .preserveAll
                default:
                    throw CLIError.invalidValue(arg, "'\(val)'. Use keep-copyright, strip-all, or preserve-all.")
                }

            case "--exif-frame", "--blur-frame":
                exifFrame.isEnabled = true

            case "--exif-no-lens":
                exifFrame.isEnabled = true
                exifFrame.showLens = false

            case "--exif-no-camera":
                exifFrame.isEnabled = true
                exifFrame.showCameraModel = false

            case "--exif-no-exposure":
                exifFrame.isEnabled = true
                exifFrame.showExposureSettings = false

            case "--exif-blur":
                let val = try nextValue(for: arg)
                guard let num = Double(val), num >= 0.2, num <= 1.0 else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Expected blur strength between 0.2 and 1.0.")
                }
                exifFrame.isEnabled = true
                exifFrame.blurIntensity = num

            case "--exif-text":
                let val = try nextValue(for: arg)
                guard let mode = ExifFrameTextAppearance.parse(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Use auto, light, or dark.")
                }
                exifFrame.isEnabled = true
                exifFrame.textAppearance = mode

            case "--exif-square-corners":
                exifFrame.isEnabled = true
                exifFrame.roundedCorners = false

            case "--exif-no-shadow":
                exifFrame.isEnabled = true
                exifFrame.dropShadow = false

            case "--copyright":
                copyrightOverride = try nextValue(for: arg)

            case "--allow-upscale":
                allowUpscaling = true

            case "--skip-existing":
                skipExisting = true

            case "--all-formats":
                includeAllFormats = true

            case "--keep-color-profile":
                convertToSRGB = false

            case "--dry-run":
                dryRun = true

            case "--quiet":
                quiet = true

            default:
                if arg.hasPrefix("-") {
                    throw CLIError.unknownFlag(arg)
                } else if folderPath == nil {
                    folderPath = arg
                } else {
                    throw CLIError.unknownFlag(arg)
                }
            }
            i += 1
        }

        guard let rawPath = folderPath else {
            throw CLIError.missingFolder
        }

        let expandedPath = NSString(string: rawPath).expandingTildeInPath
        let inputURL = URL(fileURLWithPath: expandedPath).standardizedFileURL

        var config = ExportConfig.from(preset: preset)
        if let customSubfolder { config.subfolderName = customSubfolder }
        config.borderColor = borderColor
        if let marginPercent { config.galleryMarginPercent = marginPercent }
        config.exifFrame = exifFrame
        if let outputFormat { config.outputFormat = outputFormat }
        if let qualityPercent { config.jpegQuality = qualityPercent }
        config.sharpening = sharpening
        config.metadataPolicy = metadataPolicy
        config.copyrightOverride = copyrightOverride
        config.allowUpscaling = allowUpscaling
        config.skipExisting = skipExisting
        config.includeAllImageFormats = includeAllFormats
        config.convertToSRGB = convertToSRGB

        return ParsedCommand(
            inputFolder: inputURL,
            preset: preset,
            config: config,
            dryRun: dryRun,
            quiet: quiet
        )
    }

    static func runExport(_ cmd: ParsedCommand) async throws {
        let batch = BatchProcessor()
        let outputFolder = batch.outputFolderURL(for: cmd.inputFolder, subfolderName: cmd.config.subfolderName)

        if !cmd.quiet {
            print("FrameFit · \(cmd.preset.name)")
            print("  Source : \(cmd.inputFolder.path)")
            print("  Output : \(outputFolder.path)")
            if cmd.config.exifFrame.isEnabled {
                let lensLabel = cmd.config.exifFrame.showLens ? "camera + lens + EXIF" : "camera + EXIF"
                print("  Frame  : Blurred EXIF Frame (\(lensLabel) · text: \(cmd.config.exifFrame.textAppearance.displayName))")
            } else {
                let marginLabel = cmd.config.galleryMarginPercent > 0
                    ? String(format: "%.1f%% gallery mat", cmd.config.galleryMarginPercent * 100)
                    : "none"
                print("  Border : \(cmd.config.borderColor.hexString) (margin: \(marginLabel))")
            }
            let formatLabel: String = switch cmd.config.outputFormat {
            case .jpegFullChroma: "JPEG 4:4:4 (Full Chroma)"
            case .jpegBalanced: "JPEG 4:2:0 (\(Int(round(cmd.config.jpegQuality * 100)))%)"
            case .pngLossless: "PNG (Lossless)"
            }
            print("  Engine : Linear-light Lanczos5 · \(cmd.config.convertToSRGB ? "sRGB ICC" : "Original Profile") · Sharpen: \(cmd.config.sharpening.displayName) · \(formatLabel)")
            print("")
        }

        if cmd.dryRun {
            let files = try batch.discoverImages(
                in: cmd.inputFolder,
                includeAllImageFormats: cmd.config.includeAllImageFormats
            )
            guard !files.isEmpty else {
                throw FrameFitError.noMatchingImagesFound(cmd.inputFolder)
            }

            print("Dry run (\(files.count) images):")
            for url in files {
                let meta = try batch.imageProcessor.inspectImage(at: url)
                let layout = try LayoutCalculator.calculate(
                    sourceWidth: meta.width,
                    sourceHeight: meta.height,
                    config: cmd.config
                )
                let borderNote = layout.hasBorders
                    ? " [bordered: photo \(layout.imageWidth)x\(layout.imageHeight)]"
                    : ""
                print("  \(url.lastPathComponent): \(meta.width)x\(meta.height) -> \(layout.canvasWidth)x\(layout.canvasHeight)\(borderNote)")
            }
            return
        }

        let summary = try await batch.processFolder(at: cmd.inputFolder, config: cmd.config) { progress in
            guard !cmd.quiet else { return }
            if let res = progress.latestResult {
                let status: String
                if res.skipped {
                    status = "skipped (exists)"
                } else {
                    let borderNote = res.layout.hasBorders ? " + border" : ""
                    let sizeKB = Double(res.outputFileSize) / 1024.0
                    status = String(
                        format: "%dx%d -> %dx%d%@ (%.0f KB)",
                        res.layout.sourceWidth,
                        res.layout.sourceHeight,
                        res.layout.canvasWidth,
                        res.layout.canvasHeight,
                        borderNote,
                        sizeKB
                    )
                }
                print("  [\(progress.completed)/\(progress.total)] \(progress.currentFileName) · \(status)")
            } else if let fail = progress.latestFailure {
                fputs("  [\(progress.completed)/\(progress.total)] FAILED \(fail.sourceURL.lastPathComponent): \(fail.errorDescription)\n", stderr)
            }
        }

        if !cmd.quiet {
            print("")
            print(String(
                format: "Done in %.2fs — %d exported (%d with borders), %d skipped, %d failed.",
                summary.totalDurationSeconds,
                summary.processedCount,
                summary.borderedCount,
                summary.skippedCount,
                summary.failedCount
            ))
            print("Saved to: \(summary.outputFolder.path)")
        }

        if summary.failedCount > 0 {
            exit(1)
        }
    }

    static func printPresets() {
        print("Built-in Platform Presets:\n")
        for category in PlatformCategory.allCases {
            print("  \(category.rawValue)")
            for preset in PlatformPreset.builtIn where preset.category == category {
                let idPadded = preset.id.padding(toLength: 18, withPad: " ", startingAt: 0)
                print("    \(idPadded) \(preset.dimensionsSummary)  (subfolder: \(preset.defaultSubfolder)/)")
                print("    \(String(repeating: " ", count: 18)) \(preset.subtitle)")
            }
            print("")
        }
    }

    static func printHelp() {
        print("""
        FrameFit — Photographer-grade batch image resizer & border framing for social platforms

        USAGE:
          framefit <folder> [options]
          framefit presets

        OPTIONS:
          -p, --preset <id>          Platform preset (default: instagram-smart [1440px])
                                     Shortcuts: ig, 4x5 (1440x1800), 3x4 (1440x1920), 1x1,
                                     1080, 1080-4x5, tiktok, tiktok-hd, reddit, reddit-4k
          -o, --subfolder <name>     Output subfolder name inside <folder> (default: per preset)
          -b, --border <color>       Border color: white, cream, black, charcoal, or #RRGGBB (default: white)
          -m, --margin <percent>     Optional gallery mat margin 0–25% (default: 0)
              --exif-frame           Enable Blurred EXIF Frame style (camera, lens & shot EXIF overlay)
              --exif-no-lens         Hide lens line in Blurred EXIF Frame
              --exif-blur <0.2-1.0>  Blurred backdrop intensity (default: 0.72)
              --exif-text <mode>     EXIF text contrast: auto (default), light, or dark
              --exif-square-corners  Use sharp corners instead of rounded photo card corners
              --exif-no-shadow       Disable drop shadow behind foreground photo card
          -f, --format <fmt>         Output format: jpeg-444 (default, full chroma), jpeg, or png
          -q, --quality <50-100>     Custom JPEG quality (switches to 4:2:0 if < 100)
          -s, --sharpen <level>      Output sharpening: off, low, standard (default), high, or float
              --metadata <policy>    keep-copyright (default), strip-all, or preserve-all
              --copyright <text>     Optional copyright notice to embed in TIFF/IPTC
              --allow-upscale        Allow upscaling images smaller than target dimensions
              --skip-existing        Skip images already present in the output subfolder
              --all-formats          Include PNG, TIFF, and HEIC in addition to JPEG
              --keep-color-profile   Keep original ICC profile instead of converting to sRGB
              --dry-run              Preview computed dimensions without writing files
              --quiet                Suppress per-file progress output
          -h, --help                 Show this help text

        EXAMPLES:
          framefit ~/Photos/Kyoto
          framefit ~/Photos/Kyoto -p instagram-4x5 -b white -m 4
          framefit ~/Photos/Kyoto -p instagram-4x5 -f png -s high
          framefit ~/Photos/Kyoto -p stories-tiktok -b black -s standard
          framefit ~/Photos/Kyoto -p reddit-4096 --metadata preserve-all
        """)
    }
}
