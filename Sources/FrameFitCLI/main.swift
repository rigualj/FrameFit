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
            print("framefit 1.4.0")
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
        let onlyFiles: [URL]?
        let targets: [MultiTargetSpec]
        let dryRun: Bool
        let quiet: Bool
    }

    enum CLIError: Error, LocalizedError {
        case missingInput
        case unknownFlag(String)
        case missingValue(String)
        case invalidValue(String, String)

        var errorDescription: String? {
            switch self {
            case .missingInput:
                return "Please specify a folder path or one or more image file paths."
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
        var inputPaths: [String] = []
        var presets: [PlatformPreset] = []
        var customSubfolder: String?
        var borderColor = BorderColor.pureWhite
        var marginPercent: Double?
        var exifFrame = ExifFrameStyle.disabled
        var compositionGrid = CompositionGridStyle.disabled
        var carouselSplit = CarouselSplitConfig.off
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
            case "-p", "--preset", "--presets":
                let val = try nextValue(for: arg)
                let tokens = val.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                guard !tokens.isEmpty else {
                    throw CLIError.invalidValue(arg, "empty preset value")
                }
                for token in tokens {
                    guard let found = PlatformPreset.find(id: token) else {
                        throw CLIError.invalidValue(arg, "'\(token)'. Run `framefit presets` to see available presets.")
                    }
                    if !presets.contains(found) {
                        presets.append(found)
                    }
                }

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

            case "--exif-solid":
                exifFrame.isEnabled = true
                exifFrame.backdrop = .solidBorderColor
                exifFrame.roundedCorners = false
                exifFrame.dropShadow = false

            case "--exif-backdrop":
                let val = try nextValue(for: arg)
                guard let backdrop = ExifFrameBackdrop.parse(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Use blur or solid.")
                }
                exifFrame.isEnabled = true
                exifFrame.backdrop = backdrop

            case "--caption", "--handle":
                let val = try nextValue(for: arg)
                exifFrame.isEnabled = true
                exifFrame.customCaption = val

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

            case "--split":
                let val = try nextValue(for: arg)
                guard let count = CarouselSplitCount.parse(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Use off, 2, or 3.")
                }
                carouselSplit.slideCount = count

            case "--split-fit":
                let val = try nextValue(for: arg)
                guard let fit = CarouselSplitFit.parse(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Use fill or fit.")
                }
                carouselSplit.fit = fit
                if !carouselSplit.isEnabled {
                    carouselSplit.slideCount = .twoSlides
                }

            case "--split-offset":
                let val = try nextValue(for: arg)
                guard let num = Double(val), num >= -1.0, num <= 1.0 else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Expected offset between -1.0 (top/left) and 1.0 (bottom/right).")
                }
                carouselSplit.cropPan = CropPanOffset(x: num, y: num)
                if !carouselSplit.isEnabled {
                    carouselSplit.slideCount = .twoSlides
                }

            case "--grid":
                if i + 1 < args.count, !args[i + 1].hasPrefix("-"),
                   let parsedPattern = CompositionGridPattern.parse(args[i + 1]) {
                    i += 1
                    compositionGrid.isEnabled = true
                    compositionGrid.pattern = parsedPattern
                } else {
                    compositionGrid.isEnabled = true
                }

            case "--grid-pattern":
                let val = try nextValue(for: arg)
                guard let pattern = CompositionGridPattern.parse(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Use thirds (3x3), golden, center (2x2), or 4x4.")
                }
                compositionGrid.isEnabled = true
                compositionGrid.pattern = pattern

            case "--grid-weight", "--grid-thickness":
                let val = try nextValue(for: arg)
                guard let weight = CompositionGridThickness.parse(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Use hairline, fine, or medium.")
                }
                compositionGrid.isEnabled = true
                compositionGrid.thickness = weight

            case "--grid-color":
                let val = try nextValue(for: arg)
                guard let color = CompositionGridColor.parse(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Use white or black.")
                }
                compositionGrid.isEnabled = true
                compositionGrid.color = color

            case "--grid-opacity":
                let val = try nextValue(for: arg)
                guard let num = Double(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Expected 15–100 or 0.15–1.0.")
                }
                let normalized = num > 1.0 ? num / 100.0 : num
                guard normalized >= 0.15 && normalized <= 1.0 else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Expected 15–100 or 0.15–1.0.")
                }
                compositionGrid.isEnabled = true
                compositionGrid.opacity = normalized

            case "--grid-no-shadow":
                compositionGrid.isEnabled = true
                compositionGrid.subtleShadow = false

            case "--grid-viewfinder":
                compositionGrid.isEnabled = true
                compositionGrid.showViewfinderAccents = true

            case "--grid-placement":
                let val = try nextValue(for: arg)
                guard let placement = CompositionGridSlicePlacement.parse(val) else {
                    throw CLIError.invalidValue(arg, "'\(val)'. Use per-slide or panorama.")
                }
                compositionGrid.isEnabled = true
                compositionGrid.slicePlacement = placement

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
                } else {
                    inputPaths.append(arg)
                }
            }
            i += 1
        }

        guard !inputPaths.isEmpty else {
            throw CLIError.missingInput
        }

        if presets.isEmpty {
            presets = [.instagramSmart]
        }

        let resolvedURLs = inputPaths.map { raw in
            URL(fileURLWithPath: NSString(string: raw).expandingTildeInPath).standardizedFileURL
        }

        let inputURL: URL
        let onlyFiles: [URL]?
        if resolvedURLs.count == 1 {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: resolvedURLs[0].path, isDirectory: &isDir), isDir.boolValue {
                inputURL = resolvedURLs[0]
                onlyFiles = nil
            } else {
                inputURL = resolvedURLs[0].deletingLastPathComponent()
                onlyFiles = resolvedURLs
            }
        } else {
            inputURL = resolvedURLs[0].deletingLastPathComponent()
            onlyFiles = resolvedURLs
        }

        let targets: [MultiTargetSpec] = presets.map { preset in
            var config = ExportConfig.from(preset: preset)
            if presets.count == 1, let customSubfolder {
                config.subfolderName = customSubfolder
            }
            config.borderColor = borderColor
            if let marginPercent { config.galleryMarginPercent = marginPercent }
            config.exifFrame = exifFrame
            config.compositionGrid = compositionGrid
            config.carouselSplit = carouselSplit
            if let outputFormat { config.outputFormat = outputFormat }
            if let qualityPercent { config.jpegQuality = qualityPercent }
            config.sharpening = sharpening
            config.metadataPolicy = metadataPolicy
            config.copyrightOverride = copyrightOverride
            config.allowUpscaling = allowUpscaling
            config.skipExisting = skipExisting
            config.includeAllImageFormats = includeAllFormats
            config.convertToSRGB = convertToSRGB
            return MultiTargetSpec(preset: preset, config: config)
        }

        return ParsedCommand(
            inputFolder: inputURL,
            onlyFiles: onlyFiles,
            targets: targets,
            dryRun: dryRun,
            quiet: quiet
        )
    }

    static func runExport(_ cmd: ParsedCommand) async throws {
        let batch = BatchProcessor()
        var anyFailures = false

        for (index, target) in cmd.targets.enumerated() {
            let outputFolder = batch.outputFolderURL(for: cmd.inputFolder, subfolderName: target.config.subfolderName)

            if !cmd.quiet {
                if cmd.targets.count > 1 {
                    if index > 0 { print("") }
                    print("[\(index + 1)/\(cmd.targets.count)] FrameFit · \(target.preset.name)")
                } else {
                    print("FrameFit · \(target.preset.name)")
                }
                print("  Source : \(cmd.inputFolder.path)")
                print("  Output : \(outputFolder.path)")
                if target.config.carouselSplit.isEnabled {
                    print("  Split  : \(target.config.carouselSplit.slideCount.displayName) seamless (\(target.config.carouselSplit.fit.displayName))")
                }
                if target.config.compositionGrid.isEnabled {
                    let g = target.config.compositionGrid
                    let sliceNote = target.config.carouselSplit.isEnabled ? " · \(g.slicePlacement.displayName)" : ""
                    print("  Grid   : \(g.pattern.displayName) · \(g.color.displayName) \(g.thickness.displayName) (\(Int(round(g.opacity * 100)))%)\(sliceNote)")
                }
                if target.config.exifFrame.isEnabled {
                    let backdropName = target.config.exifFrame.backdrop == .blurredPhoto
                        ? "Blurred Photo"
                        : "Solid Mat (\(target.config.borderColor.hexString))"
                    let captionNote = target.config.exifFrame.customCaption.map { " · caption: \"\($0)\"" } ?? ""
                    print("  Frame  : EXIF Frame · \(backdropName) · text: \(target.config.exifFrame.textAppearance.displayName)\(captionNote)")
                } else {
                    let marginLabel = target.config.galleryMarginPercent > 0
                        ? String(format: "%.1f%% gallery mat", target.config.galleryMarginPercent * 100)
                        : "none"
                    print("  Border : \(target.config.borderColor.hexString) (margin: \(marginLabel))")
                }
                let formatLabel: String = switch target.config.outputFormat {
                case .jpegFullChroma: "JPEG 4:4:4 (Full Chroma)"
                case .jpegBalanced: "JPEG 4:2:0 (\(Int(round(target.config.jpegQuality * 100)))%)"
                case .pngLossless: "PNG (Lossless)"
                }
                print("  Engine : Linear-light Lanczos5 · \(target.config.convertToSRGB ? "sRGB ICC" : "Original Profile") · Sharpen: \(target.config.sharpening.displayName) · \(formatLabel)")
                print("")
            }

            if cmd.dryRun {
                let files: [URL]
                if let onlyFiles = cmd.onlyFiles {
                    files = onlyFiles
                } else {
                    files = try batch.discoverImages(
                        in: cmd.inputFolder,
                        includeAllImageFormats: target.config.includeAllImageFormats
                    )
                }
                guard !files.isEmpty else {
                    throw FrameFitError.noMatchingImagesFound(cmd.inputFolder)
                }

                print("Dry run (\(files.count) images):")
                for url in files {
                    let meta = try batch.imageProcessor.inspectImage(at: url)
                    let layout = try LayoutCalculator.calculate(
                        sourceWidth: meta.width,
                        sourceHeight: meta.height,
                        config: target.config
                    )
                    if layout.slideCount > 1 {
                        print("  \(url.lastPathComponent): \(meta.width)x\(meta.height) -> \(layout.slideCount) × \(layout.slideWidth)x\(layout.canvasHeight) seamless slides")
                    } else {
                        let borderNote = layout.hasBorders
                            ? " [bordered: photo \(layout.imageWidth)x\(layout.imageHeight)]"
                            : ""
                        print("  \(url.lastPathComponent): \(meta.width)x\(meta.height) -> \(layout.canvasWidth)x\(layout.canvasHeight)\(borderNote)")
                    }
                }
                continue
            }

            let summary = try await batch.processFolder(
                at: cmd.inputFolder,
                config: target.config,
                onlyFiles: cmd.onlyFiles
            ) { progress in
                guard !cmd.quiet else { return }
                if let res = progress.latestResult {
                    let status: String
                    if res.skipped {
                        status = "skipped (exists)"
                    } else if res.layout.slideCount > 1 {
                        let sizeKB = Double(res.outputFileSize) / 1024.0
                        status = String(
                            format: "%dx%d -> %d slides (%dx%d each, %.0f KB total)",
                            res.layout.sourceWidth,
                            res.layout.sourceHeight,
                            res.layout.slideCount,
                            res.layout.slideWidth,
                            res.layout.canvasHeight,
                            sizeKB
                        )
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
                let filesLabel = summary.exportedFileCount != summary.processedCount
                    ? "\(summary.processedCount) photos (\(summary.exportedFileCount) files)"
                    : "\(summary.processedCount) exported"
                print(String(
                    format: "Done in %.2fs — %@ (%d with borders), %d skipped, %d failed.",
                    summary.totalDurationSeconds,
                    filesLabel,
                    summary.borderedCount,
                    summary.skippedCount,
                    summary.failedCount
                ))
                print("Saved to: \(summary.outputFolder.path)")
            }

            if summary.failedCount > 0 {
                anyFailures = true
            }
        }

        if anyFailures {
            exit(1)
        }
    }

    static func printPresets() {
        print("Built-in Platform Presets:\n")
        for category in PlatformCategory.allCases {
            print("  \(category.rawValue)")
            for preset in PlatformPreset.builtIn where preset.category == category {
                let idPadded = preset.id.padding(toLength: 21, withPad: " ", startingAt: 0)
                print("    \(idPadded) \(preset.dimensionsSummary)  (subfolder: \(preset.defaultSubfolder)/)")
                print("    \(String(repeating: " ", count: 21)) \(preset.subtitle)")
            }
            print("")
        }
    }

    static func printHelp() {
        print("""
        FrameFit — Photographer-grade batch image resizer & framing for social platforms

        USAGE:
          framefit <folder|image...> [options]
          framefit presets

        OPTIONS:
          -p, --preset <id[,id...]>  One or more platform presets (default: instagram-smart [1440px])
                                     Repeat -p or comma-separate for multi-target export!
                                     Shortcuts: ig, 4x5 (1440x1800), 3x4 (1440x1920), 1x1,
                                     1080, 1080-4x5, tiktok, tiktok-hd, reddit, reddit-4k
          -o, --subfolder <name>     Custom subfolder name (single-target export)
          -b, --border <color>       Border / gallery mat color: white, cream, black, charcoal, #RRGGBB
          -m, --margin <percent>     Optional gallery mat margin 0–25% (default: 0)

        EXIF & CAPTION FRAME:
              --exif-frame           Enable EXIF Frame overlay (blurred backdrop by default)
              --exif-solid           Enable EXIF Frame on a crisp solid gallery mat (Leica/Polaroid look)
              --exif-backdrop <mode> Backdrop style: blur (default) or solid
              --caption <text>       Custom handle or caption line (e.g. "@yourhandle")
              --exif-no-lens         Hide lens line in EXIF Frame
              --exif-no-camera       Hide camera brand/model line
              --exif-no-exposure     Hide focal length / aperture / shutter / ISO line
              --exif-blur <0.2-1.0>  Blurred backdrop intensity (default: 0.72)
              --exif-text <mode>     EXIF text contrast: auto (default), light, or dark
              --exif-square-corners  Use sharp corners instead of rounded photo card corners
              --exif-no-shadow       Disable drop shadow behind foreground photo card

        SEAMLESS CAROUSEL SPLIT:
              --split <2|3>          Slice wide/panoramic photos across 2 or 3 seamless carousel slides
              --split-fit <fill|fit> Full-bleed edge-to-edge (fill, default) or uncropped (fit)
              --split-offset <val>   Reframe full-bleed crop from -1.0 (top/left) to 1.0 (bottom/right)

        COMPOSITION GRID OVERLAY:
              --grid [pattern]       Overlay composition grid: thirds (default 3x3), golden, center, 4x4
              --grid-weight <size>   Line weight: hairline, fine (default), or medium
              --grid-color <color>   Line color: white (default) or black
              --grid-opacity <val>   Opacity 15–100 (default: 72)
              --grid-no-shadow       Disable subtle contrast shadow behind grid lines
              --grid-viewfinder      Add subtle camera viewfinder corner brackets & focus ring
              --grid-placement <m>   With --split: per-slide (after slice) or panorama (before slice)

        OUTPUT & QUALITY:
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
          framefit ~/Photos/Kyoto -p instagram-4x5 --exif-frame --caption "@yourhandle"
          framefit ~/Photos/Kyoto -p instagram-4x5 --exif-solid -b cream
          framefit ~/Photos/Kyoto -p instagram-4x5,reddit-4096,stories-tiktok
          framefit ~/Photos/Pano   -p instagram-4x5 --split 2
        """)
    }
}
