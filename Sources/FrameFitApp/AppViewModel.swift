import AppKit
import CoreGraphics
import Foundation
import FrameFitCore
import ImageIO
import Observation
import SwiftUI

struct PhotoItem: Identifiable, Hashable {
    let url: URL
    let name: String

    var id: URL { url }
}

@MainActor
@Observable
final class AppViewModel {
    // Source & Selection
    var inputFolder: URL?
    var photos: [PhotoItem] = []
    var selectedPhotoID: URL?
    var thumbnails: [URL: NSImage] = [:]

    // Preset & Config Controls
    var selectedPreset: PlatformPreset = .instagramSmart {
        didSet {
            guard selectedPreset.id != oldValue.id else { return }
            if !hasCustomSubfolder {
                subfolderName = selectedPreset.defaultSubfolder
            }
            jpegQuality = selectedPreset.recommendedQuality
            schedulePreviewRefresh()
        }
    }

    var subfolderName: String = PlatformPreset.instagramSmart.defaultSubfolder {
        didSet {
            if subfolderName != selectedPreset.defaultSubfolder {
                hasCustomSubfolder = true
            }
        }
    }
    private var hasCustomSubfolder = false

    var borderColor: BorderColor = .pureWhite {
        didSet { schedulePreviewRefresh() }
    }

    var isDropTargeted: Bool = false

    var galleryMarginPercent: Double = 0.0 {
        didSet { schedulePreviewRefresh() }
    }

    var exifFrameEnabled: Bool = false {
        didSet { schedulePreviewRefresh() }
    }
    var exifBackdrop: ExifFrameBackdrop = .blurredPhoto {
        didSet {
            if exifBackdrop == .solidBorderColor && oldValue != .solidBorderColor {
                exifRoundedCorners = false
                exifDropShadow = false
            } else if exifBackdrop == .blurredPhoto && oldValue != .blurredPhoto {
                exifRoundedCorners = true
                exifDropShadow = true
            }
            schedulePreviewRefresh()
        }
    }
    var exifShowCameraModel: Bool = true {
        didSet { schedulePreviewRefresh() }
    }
    var exifShowLens: Bool = true {
        didSet { schedulePreviewRefresh() }
    }
    var exifShowExposureSettings: Bool = true {
        didSet { schedulePreviewRefresh() }
    }
    var exifCustomCaption: String = "" {
        didSet { schedulePreviewRefresh() }
    }
    var exifBlurIntensity: Double = 0.72 {
        didSet { schedulePreviewRefresh() }
    }
    var exifRoundedCorners: Bool = true {
        didSet { schedulePreviewRefresh() }
    }
    var exifDropShadow: Bool = true {
        didSet { schedulePreviewRefresh() }
    }
    var exifTextAppearance: ExifFrameTextAppearance = .auto {
        didSet { schedulePreviewRefresh() }
    }

    // Seamless Carousel Split
    var carouselSplitCount: CarouselSplitCount = .off {
        didSet { schedulePreviewRefresh() }
    }
    var carouselSplitFit: CarouselSplitFit = .fillEdgeToEdge {
        didSet { schedulePreviewRefresh() }
    }

    // Multi-Target Export (additional presets exported alongside `selectedPreset`)
    var additionalPresetIDs: Set<String> = []

    var outputFormat: OutputFormat = .jpegFullChroma
    var jpegQuality: Double = 0.93
    var sharpening: SharpeningLevel = .medium {
        didSet { schedulePreviewRefresh() }
    }

    var metadataPolicy: MetadataPolicy = .stripPrivateKeepCopyright
    var copyrightOverride: String = ""
    var convertToSRGB: Bool = true {
        didSet { schedulePreviewRefresh() }
    }
    var allowUpscaling: Bool = false {
        didSet { schedulePreviewRefresh() }
    }
    var skipExisting: Bool = false
    var includeAllImageFormats: Bool = false {
        didSet {
            if let folder = inputFolder {
                loadFolder(folder)
            }
        }
    }

    // Live Preview State
    var previewImage: NSImage?
    var previewLayout: LayoutPlan?
    var previewSourceMeta: ImageMetadataSummary?
    var isRenderingPreview: Bool = false

    // Batch Export State
    var isExporting: Bool = false
    var exportCompleted: Int = 0
    var exportTotal: Int = 0
    var currentExportTargetName: String = ""
    var currentExportFile: String = ""
    var lastMultiSummary: MultiBatchSummary?
    var errorMessage: String?

    private let batchProcessor = BatchProcessor()
    private var previewTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?

    var additionalPresets: [PlatformPreset] {
        PlatformPreset.builtIn.filter {
            $0.id != selectedPreset.id && additionalPresetIDs.contains($0.id)
        }
    }

    var activeTargetCount: Int {
        1 + additionalPresets.count
    }

    func toggleAdditionalPreset(_ preset: PlatformPreset) {
        if additionalPresetIDs.contains(preset.id) {
            additionalPresetIDs.remove(preset.id)
        } else {
            additionalPresetIDs.insert(preset.id)
        }
    }

    func config(for preset: PlatformPreset, subfolderOverride: String? = nil) -> ExportConfig {
        ExportConfig(
            fitMode: preset.fitMode,
            subfolderName: subfolderOverride ?? preset.defaultSubfolder,
            borderColor: borderColor,
            galleryMarginPercent: galleryMarginPercent / 100.0,
            exifFrame: ExifFrameStyle(
                isEnabled: exifFrameEnabled,
                backdrop: exifBackdrop,
                showCameraModel: exifShowCameraModel,
                showLens: exifShowLens,
                showExposureSettings: exifShowExposureSettings,
                customCaption: exifCustomCaption,
                blurIntensity: exifBlurIntensity,
                roundedCorners: exifRoundedCorners,
                dropShadow: exifDropShadow,
                textAppearance: exifTextAppearance
            ),
            carouselSplit: CarouselSplitConfig(
                slideCount: carouselSplitCount,
                fit: carouselSplitFit
            ),
            outputFormat: outputFormat,
            jpegQuality: jpegQuality,
            sharpening: sharpening,
            metadataPolicy: metadataPolicy,
            copyrightOverride: copyrightOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil
                : copyrightOverride,
            allowUpscaling: allowUpscaling,
            skipExisting: skipExisting,
            includeAllImageFormats: includeAllImageFormats,
            convertToSRGB: convertToSRGB
        )
    }

    var currentConfig: ExportConfig {
        config(for: selectedPreset, subfolderOverride: subfolderName)
    }

    var allTargetSpecs: [MultiTargetSpec] {
        var specs = [MultiTargetSpec(preset: selectedPreset, config: currentConfig)]
        for extra in additionalPresets {
            specs.append(MultiTargetSpec(preset: extra, config: config(for: extra)))
        }
        return specs
    }

    var outputFolderURL: URL? {
        guard let inputFolder else { return nil }
        return batchProcessor.outputFolderURL(for: inputFolder, subfolderName: subfolderName)
    }

    var selectedPhoto: PhotoItem? {
        guard let selectedPhotoID else { return photos.first }
        return photos.first(where: { $0.id == selectedPhotoID }) ?? photos.first
    }

    // MARK: - Folder Selection & Discovery

    func openFolderPicker() {
        let panel = NSOpenPanel()
        panel.title = "Choose Photo Folder"
        panel.message = "Select a folder containing full-size JPEGs to resize into a subfolder."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false

        if panel.runModal() == .OK, let url = panel.url {
            loadFolder(url)
        }
    }

    func handleDroppedURLs(_ urls: [URL]) {
        guard let first = urls.first else { return }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir) {
            let folderURL = isDir.boolValue ? first : first.deletingLastPathComponent()
            loadFolder(folderURL)
            if !isDir.boolValue {
                selectPhoto(first)
            }
        }
    }

    func loadFolder(_ folderURL: URL) {
        errorMessage = nil
        lastMultiSummary = nil
        inputFolder = folderURL
        thumbnails.removeAll()

        do {
            let urls = try batchProcessor.discoverImages(
                in: folderURL,
                includeAllImageFormats: includeAllImageFormats
            )
            photos = urls.map { PhotoItem(url: $0, name: $0.lastPathComponent) }
            selectedPhotoID = photos.first?.id
            if photos.isEmpty {
                previewImage = nil
                previewLayout = nil
                previewSourceMeta = nil
                errorMessage = "No matching JPEG files found in \"\(folderURL.lastPathComponent)\"."
            } else {
                schedulePreviewRefresh(immediate: true)
                loadThumbnails(for: urls)
            }
        } catch {
            photos = []
            selectedPhotoID = nil
            previewImage = nil
            previewLayout = nil
            errorMessage = error.localizedDescription
        }
    }

    func selectPhoto(_ url: URL) {
        guard selectedPhotoID != url else { return }
        selectedPhotoID = url
        schedulePreviewRefresh(immediate: true)
    }

    func resetSubfolderToPresetDefault() {
        hasCustomSubfolder = false
        subfolderName = selectedPreset.defaultSubfolder
    }

    // MARK: - Live Preview

    func schedulePreviewRefresh(immediate: Bool = false) {
        previewTask?.cancel()
        guard let photo = selectedPhoto else {
            previewImage = nil
            previewLayout = nil
            previewSourceMeta = nil
            return
        }

        let config = currentConfig
        let processor = batchProcessor.imageProcessor
        let photoURL = photo.url

        previewTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(for: .milliseconds(90))
            }
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.isRenderingPreview = true }

            let result: Result<(CGImage, LayoutPlan, ImageMetadataSummary), Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let meta = try processor.inspectImage(at: photoURL)
                    let rendered = try processor.renderPreview(
                        from: photoURL,
                        config: config,
                        maxCanvasDimension: 1920
                    )
                    return .success((rendered.image, rendered.layout, meta))
                } catch {
                    return .failure(error)
                }
            }.value

            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                self.isRenderingPreview = false
                switch result {
                case let .success((cgImage, layout, meta)):
                    self.previewImage = NSImage(
                        cgImage: cgImage,
                        size: NSSize(width: cgImage.width, height: cgImage.height)
                    )
                    self.previewLayout = layout
                    self.previewSourceMeta = meta
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func loadThumbnails(for urls: [URL]) {
        thumbnailTask?.cancel()
        thumbnailTask = Task { [weak self] in
            for url in urls.prefix(200) {
                if Task.isCancelled { break }
                let cgThumb: CGImage? = await Task.detached(priority: .utility) {
                    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                    let opts: [CFString: Any] = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 160,
                        kCGImageSourceCreateThumbnailWithTransform: true
                    ]
                    return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
                }.value

                if Task.isCancelled { break }
                if let cgThumb {
                    let nsImg = NSImage(cgImage: cgThumb, size: NSSize(width: cgThumb.width, height: cgThumb.height))
                    await MainActor.run {
                        self?.thumbnails[url] = nsImg
                    }
                }
            }
        }
    }

    // MARK: - Batch Export

    func startExport() {
        guard let inputFolder, !photos.isEmpty, !isExporting else { return }

        let targets = allTargetSpecs
        errorMessage = nil
        lastMultiSummary = nil
        isExporting = true
        exportCompleted = 0
        exportTotal = photos.count * targets.count
        currentExportTargetName = targets.first?.preset.name ?? ""
        currentExportFile = ""

        let processor = batchProcessor

        exportTask = Task { @MainActor [weak self] in
            guard let viewModel = self else { return }
            do {
                let summary = try await processor.processFolderMultiTarget(
                    at: inputFolder,
                    targets: targets
                ) { [weak viewModel] progress in
                    Task { @MainActor in
                        viewModel?.exportCompleted = progress.completed
                        viewModel?.exportTotal = progress.total
                        viewModel?.currentExportTargetName = progress.currentTargetName
                        viewModel?.currentExportFile = progress.currentFileName
                    }
                }
                viewModel.isExporting = false
                viewModel.lastMultiSummary = summary
            } catch is CancellationError {
                viewModel.isExporting = false
            } catch {
                viewModel.isExporting = false
                viewModel.errorMessage = error.localizedDescription
            }
        }
    }

    func cancelExport() {
        exportTask?.cancel()
        isExporting = false
    }

    func revealOutputInFinder() {
        if let folders = lastMultiSummary?.outputFolders.filter({ FileManager.default.fileExists(atPath: $0.path) }),
           !folders.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(folders)
            return
        }
        guard let url = outputFolderURL else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    // MARK: - SwiftUI Color Bridge

    var swiftUIBorderColor: Color {
        get {
            Color(
                red: Double(borderColor.red) / 255.0,
                green: Double(borderColor.green) / 255.0,
                blue: Double(borderColor.blue) / 255.0
            )
        }
        set {
            let nsColor = NSColor(newValue).usingColorSpace(.sRGB) ?? NSColor.white
            let r = UInt8(min(max(Int((nsColor.redComponent * 255.0).rounded()), 0), 255))
            let g = UInt8(min(max(Int((nsColor.greenComponent * 255.0).rounded()), 0), 255))
            let b = UInt8(min(max(Int((nsColor.blueComponent * 255.0).rounded()), 0), 255))
            borderColor = BorderColor(red: r, green: g, blue: b)
        }
    }
}
