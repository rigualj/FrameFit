import AppKit
import CoreGraphics
import Foundation
import FrameFitCore
import ImageIO
import Observation
import PhotosUI
import SwiftUI

struct PhotoItem: Identifiable, Hashable {
    let url: URL
    let name: String

    var id: URL { url }
}

private struct PersistedPreferences: Codable {
    var selectedPresetID: String
    var additionalPresetIDs: [String]
    var borderColor: BorderColor
    var galleryMarginPercent: Double
    var exifFrameEnabled: Bool
    var exifBackdrop: ExifFrameBackdrop
    var exifShowCameraModel: Bool
    var exifShowLens: Bool
    var exifShowExposureSettings: Bool
    var exifCustomCaption: String
    var exifBlurIntensity: Double
    var exifRoundedCorners: Bool
    var exifDropShadow: Bool
    var exifTextAppearance: ExifFrameTextAppearance
    var carouselSplitCount: CarouselSplitCount
    var carouselSplitFit: CarouselSplitFit
    var outputFormat: OutputFormat
    var jpegQuality: Double
    var sharpening: SharpeningLevel
    var metadataPolicy: MetadataPolicy
    var copyrightOverride: String
    var convertToSRGB: Bool
    var allowUpscaling: Bool
    var skipExisting: Bool
    var includeAllImageFormats: Bool
    var photosAlbumName: String?
    var compositionGrid: CompositionGridStyle?
}

@MainActor
@Observable
final class AppViewModel {
    private static let prefsKey = "FrameFit.Preferences.v1"
    private var isRestoringPreferences = false
    @ObservationIgnored private var keyMonitor: Any?

    // Source & Selection
    var inputFolder: URL?
    var isPhotosLibrarySource: Bool = false
    var photosAlbumName: String = PhotosLibraryService.defaultAlbumName {
        didSet { savePreferences() }
    }
    var isPhotosPickerPresented: Bool = false
    var photosPickerAppendMode: Bool = false
    var pickedPhotosItems: [PhotosPickerItem] = []
    var isLoadingFromPhotos: Bool = false
    var photosImportCompleted: Int = 0
    var photosImportTotal: Int = 0

    var photos: [PhotoItem] = []
    var selectedPhotoID: URL?
    var selectedForExportIDs: Set<URL> = []
    private var lastSelectionAnchorID: URL?
    var thumbnails: [URL: NSImage] = [:]
    @ObservationIgnored private var photosSessionDirectory: URL?
    @ObservationIgnored private var temporaryExportDirectories: [URL] = []

    // Preset & Config Controls
    var selectedPreset: PlatformPreset = .instagramSmart {
        didSet {
            guard selectedPreset.id != oldValue.id else { return }
            if !hasCustomSubfolder {
                subfolderName = selectedPreset.defaultSubfolder
            }
            jpegQuality = selectedPreset.recommendedQuality
            savePreferences()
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
        didSet { savePreferences(); schedulePreviewRefresh() }
    }

    var isDropTargeted: Bool = false

    var galleryMarginPercent: Double = 0.0 {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }

    var exifFrameEnabled: Bool = false {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var exifBackdrop: ExifFrameBackdrop = .blurredPhoto {
        didSet {
            if !isRestoringPreferences {
                if exifBackdrop == .solidBorderColor && oldValue != .solidBorderColor {
                    exifRoundedCorners = false
                    exifDropShadow = false
                } else if exifBackdrop == .blurredPhoto && oldValue != .blurredPhoto {
                    exifRoundedCorners = true
                    exifDropShadow = true
                }
            }
            savePreferences()
            schedulePreviewRefresh()
        }
    }
    var exifShowCameraModel: Bool = true {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var exifShowLens: Bool = true {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var exifShowExposureSettings: Bool = true {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var exifCustomCaption: String = "" {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var exifBlurIntensity: Double = 0.72 {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var exifRoundedCorners: Bool = true {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var exifDropShadow: Bool = true {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var exifTextAppearance: ExifFrameTextAppearance = .auto {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }

    // Composition Grid Overlay
    var compositionGridEnabled: Bool = false {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var compositionGridPattern: CompositionGridPattern = .ruleOfThirds {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var compositionGridThickness: CompositionGridThickness = .fine {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var compositionGridColor: CompositionGridColor = .white {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var compositionGridOpacity: Double = 0.72 {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var compositionGridSubtleShadow: Bool = true {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var compositionGridViewfinderAccents: Bool = false {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var compositionGridSlicePlacement: CompositionGridSlicePlacement = .perSlide {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }

    // Seamless Carousel Split
    var carouselSplitCount: CarouselSplitCount = .off {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var carouselSplitFit: CarouselSplitFit = .fillEdgeToEdge {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    /// Per-photo custom crop pan offsets for Full-Bleed carousel splits (session memory).
    var perPhotoCropPan: [URL: CropPanOffset] = [:]
    var isDraggingCrop: Bool = false
    @ObservationIgnored private var dragStartCropPan: CropPanOffset?

    // Multi-Target Export (additional presets exported alongside `selectedPreset`)
    var additionalPresetIDs: Set<String> = [] {
        didSet { savePreferences() }
    }

    var outputFormat: OutputFormat = .jpegFullChroma {
        didSet { savePreferences() }
    }
    var jpegQuality: Double = 0.93 {
        didSet { savePreferences() }
    }
    var sharpening: SharpeningLevel = .medium {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }

    var metadataPolicy: MetadataPolicy = .stripPrivateKeepCopyright {
        didSet { savePreferences() }
    }
    var copyrightOverride: String = "" {
        didSet { savePreferences() }
    }
    var convertToSRGB: Bool = true {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var allowUpscaling: Bool = false {
        didSet { savePreferences(); schedulePreviewRefresh() }
    }
    var skipExisting: Bool = false {
        didSet { savePreferences() }
    }
    var includeAllImageFormats: Bool = false {
        didSet {
            savePreferences()
            if !isRestoringPreferences, let folder = inputFolder {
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
    var lastPhotosSaveResult: PhotosSaveResult?
    var lastPhotosExportDuration: Double = 0
    var lastPhotosExportFileURLs: [URL] = []
    var photosPermissionDenied: Bool = false
    var errorMessage: String?

    private let batchProcessor = BatchProcessor()
    private var previewTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?
    private var photosImportTask: Task<Void, Never>?

    init() {
        restorePreferences()
        installKeyboardMonitor()
    }

    // MARK: - Persistence

    private func restorePreferences() {
        guard let data = UserDefaults.standard.data(forKey: Self.prefsKey),
              let prefs = try? JSONDecoder().decode(PersistedPreferences.self, from: data) else {
            return
        }
        isRestoringPreferences = true
        defer { isRestoringPreferences = false }

        if let preset = PlatformPreset.find(id: prefs.selectedPresetID) {
            selectedPreset = preset
            subfolderName = preset.defaultSubfolder
            hasCustomSubfolder = false
        }
        additionalPresetIDs = Set(prefs.additionalPresetIDs)
        borderColor = prefs.borderColor
        galleryMarginPercent = prefs.galleryMarginPercent
        exifFrameEnabled = prefs.exifFrameEnabled
        exifBackdrop = prefs.exifBackdrop
        exifShowCameraModel = prefs.exifShowCameraModel
        exifShowLens = prefs.exifShowLens
        exifShowExposureSettings = prefs.exifShowExposureSettings
        exifCustomCaption = prefs.exifCustomCaption
        exifBlurIntensity = prefs.exifBlurIntensity
        exifRoundedCorners = prefs.exifRoundedCorners
        exifDropShadow = prefs.exifDropShadow
        exifTextAppearance = prefs.exifTextAppearance
        carouselSplitCount = prefs.carouselSplitCount
        carouselSplitFit = prefs.carouselSplitFit
        outputFormat = prefs.outputFormat
        jpegQuality = prefs.jpegQuality
        sharpening = prefs.sharpening
        metadataPolicy = prefs.metadataPolicy
        copyrightOverride = prefs.copyrightOverride
        convertToSRGB = prefs.convertToSRGB
        allowUpscaling = prefs.allowUpscaling
        skipExisting = prefs.skipExisting
        includeAllImageFormats = prefs.includeAllImageFormats
        if let savedAlbum = prefs.photosAlbumName {
            photosAlbumName = savedAlbum
        }
        if let savedGrid = prefs.compositionGrid {
            compositionGridEnabled = savedGrid.isEnabled
            compositionGridPattern = savedGrid.pattern
            compositionGridThickness = savedGrid.thickness
            compositionGridColor = savedGrid.color
            compositionGridOpacity = savedGrid.opacity
            compositionGridSubtleShadow = savedGrid.subtleShadow
            compositionGridViewfinderAccents = savedGrid.showViewfinderAccents
            compositionGridSlicePlacement = savedGrid.slicePlacement
        }
    }

    private func savePreferences() {
        guard !isRestoringPreferences else { return }
        let prefs = PersistedPreferences(
            selectedPresetID: selectedPreset.id,
            additionalPresetIDs: Array(additionalPresetIDs),
            borderColor: borderColor,
            galleryMarginPercent: galleryMarginPercent,
            exifFrameEnabled: exifFrameEnabled,
            exifBackdrop: exifBackdrop,
            exifShowCameraModel: exifShowCameraModel,
            exifShowLens: exifShowLens,
            exifShowExposureSettings: exifShowExposureSettings,
            exifCustomCaption: exifCustomCaption,
            exifBlurIntensity: exifBlurIntensity,
            exifRoundedCorners: exifRoundedCorners,
            exifDropShadow: exifDropShadow,
            exifTextAppearance: exifTextAppearance,
            carouselSplitCount: carouselSplitCount,
            carouselSplitFit: carouselSplitFit,
            outputFormat: outputFormat,
            jpegQuality: jpegQuality,
            sharpening: sharpening,
            metadataPolicy: metadataPolicy,
            copyrightOverride: copyrightOverride,
            convertToSRGB: convertToSRGB,
            allowUpscaling: allowUpscaling,
            skipExisting: skipExisting,
            includeAllImageFormats: includeAllImageFormats,
            photosAlbumName: photosAlbumName,
            compositionGrid: currentCompositionGridStyle
        )
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: Self.prefsKey)
        }
    }

    // MARK: - Keyboard Arrow Navigation

    func resignTextFieldFocus() {
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    private func installKeyboardMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }

            let isEditingText = (NSApp.keyWindow?.firstResponder is NSTextView)
            // Pressing Escape or Return exits any text field cleanly back to filmstrip navigation
            if isEditingText {
                if event.keyCode == 53 || event.keyCode == 36 || event.keyCode == 76 {
                    self.resignTextFieldFocus()
                    return nil
                }
                return event
            }

            let disallowed = event.modifierFlags.intersection([.command, .option, .control])
            guard disallowed.isEmpty else { return event }
            let extendSelection = event.modifierFlags.contains(.shift)

            switch event.keyCode {
            case 123: // Left Arrow
                self.selectPreviousPhoto(extendSelection: extendSelection, isKeyRepeat: event.isARepeat)
                return nil
            case 124: // Right Arrow
                self.selectNextPhoto(extendSelection: extendSelection, isKeyRepeat: event.isARepeat)
                return nil
            case 115: // Home (Fn + Left Arrow)
                if let first = self.photos.first {
                    self.selectPhoto(first.url)
                }
                return nil
            case 119: // End (Fn + Right Arrow)
                if let last = self.photos.last {
                    self.selectPhoto(last.url)
                }
                return nil
            default:
                return event
            }
        }
    }

    func selectPreviousPhoto(extendSelection: Bool = false, isKeyRepeat: Bool = false) {
        guard !photos.isEmpty else { return }
        guard let currentID = selectedPhoto?.id,
              let idx = photos.firstIndex(where: { $0.id == currentID }) else {
            if let first = photos.first { selectPhoto(first.url, immediate: !isKeyRepeat) }
            return
        }
        let prevIdx = max(0, idx - 1)
        if prevIdx != idx {
            let target = photos[prevIdx].url
            if extendSelection {
                selectedForExportIDs.insert(photos[idx].url)
                selectedForExportIDs.insert(target)
            }
            selectPhoto(target, immediate: !isKeyRepeat)
        }
    }

    func selectNextPhoto(extendSelection: Bool = false, isKeyRepeat: Bool = false) {
        guard !photos.isEmpty else { return }
        guard let currentID = selectedPhoto?.id,
              let idx = photos.firstIndex(where: { $0.id == currentID }) else {
            if let first = photos.first { selectPhoto(first.url, immediate: !isKeyRepeat) }
            return
        }
        let nextIdx = min(photos.count - 1, idx + 1)
        if nextIdx != idx {
            let target = photos[nextIdx].url
            if extendSelection {
                selectedForExportIDs.insert(photos[idx].url)
                selectedForExportIDs.insert(target)
            }
            selectPhoto(target, immediate: !isKeyRepeat)
        }
    }

    // MARK: - Derived Config & Selection Helpers

    var additionalPresets: [PlatformPreset] {
        PlatformPreset.builtIn.filter {
            $0.id != selectedPreset.id && additionalPresetIDs.contains($0.id)
        }
    }

    var activeTargetCount: Int {
        1 + additionalPresets.count
    }

    var selectedForExportURLs: [URL] {
        photos.map(\.url).filter { selectedForExportIDs.contains($0) }
    }

    var selectedExportCount: Int {
        selectedForExportURLs.count
    }

    func toggleAdditionalPreset(_ preset: PlatformPreset) {
        if additionalPresetIDs.contains(preset.id) {
            additionalPresetIDs.remove(preset.id)
        } else {
            additionalPresetIDs.insert(preset.id)
        }
    }

    var currentCropPan: CropPanOffset {
        guard let url = selectedPhoto?.url else { return .zero }
        return perPhotoCropPan[url] ?? .zero
    }

    var activeSplitCropAxis: SplitCropAxis {
        guard carouselSplitCount.isEnabled, carouselSplitFit == .fillEdgeToEdge else {
            return .none
        }
        return previewLayout?.fullBleedCropAxis ?? .none
    }

    var activeSplitOffsetValue: Double {
        get {
            switch activeSplitCropAxis {
            case .horizontal: return currentCropPan.x
            case .vertical: return currentCropPan.y
            case .none: return 0.0
            }
        }
        set {
            guard let url = selectedPhoto?.url else { return }
            var pan = perPhotoCropPan[url] ?? .zero
            switch activeSplitCropAxis {
            case .horizontal:
                pan.x = min(max(newValue, -1.0), 1.0)
            case .vertical:
                pan.y = min(max(newValue, -1.0), 1.0)
            case .none:
                return
            }
            perPhotoCropPan[url] = pan
            schedulePreviewRefresh(interactiveDrag: true)
        }
    }

    func handleSplitCropDragChanged(translation: CGSize, imageDisplaySize: CGSize) {
        guard let url = selectedPhoto?.url,
              let layout = previewLayout,
              activeSplitCropAxis != .none else { return }

        if dragStartCropPan == nil {
            dragStartCropPan = perPhotoCropPan[url] ?? .zero
            isDraggingCrop = true
        }
        guard let start = dragStartCropPan else { return }

        let slackRatio = max(0.06, layout.fullBleedSlackRatio)
        var updated = start

        switch activeSplitCropAxis {
        case .horizontal:
            let slackPts = max(24.0, Double(imageDisplaySize.width) * slackRatio)
            let delta = -(Double(translation.width) * 2.0) / slackPts
            updated.x = min(max(start.x + delta, -1.0), 1.0)
        case .vertical:
            let slackPts = max(24.0, Double(imageDisplaySize.height) * slackRatio)
            let delta = -(Double(translation.height) * 2.0) / slackPts
            updated.y = min(max(start.y + delta, -1.0), 1.0)
        case .none:
            return
        }

        perPhotoCropPan[url] = updated
        schedulePreviewRefresh(interactiveDrag: true)
    }

    func handleSplitCropDragEnded() {
        guard isDraggingCrop || dragStartCropPan != nil else { return }
        dragStartCropPan = nil
        isDraggingCrop = false
        schedulePreviewRefresh(immediate: true)
    }

    func resetCurrentCropPan() {
        guard let url = selectedPhoto?.url else { return }
        perPhotoCropPan.removeValue(forKey: url)
        schedulePreviewRefresh(immediate: true)
    }

    var currentCompositionGridStyle: CompositionGridStyle {
        CompositionGridStyle(
            isEnabled: compositionGridEnabled,
            pattern: compositionGridPattern,
            thickness: compositionGridThickness,
            color: compositionGridColor,
            opacity: compositionGridOpacity,
            subtleShadow: compositionGridSubtleShadow,
            showViewfinderAccents: compositionGridViewfinderAccents,
            slicePlacement: compositionGridSlicePlacement
        )
    }

    func config(for preset: PlatformPreset, subfolderOverride: String? = nil, cropPan: CropPanOffset = .zero) -> ExportConfig {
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
            compositionGrid: currentCompositionGridStyle,
            carouselSplit: CarouselSplitConfig(
                slideCount: carouselSplitCount,
                fit: carouselSplitFit,
                cropPan: cropPan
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
        config(for: selectedPreset, subfolderOverride: subfolderName, cropPan: currentCropPan)
    }

    var allTargetSpecs: [MultiTargetSpec] {
        var specs = [MultiTargetSpec(preset: selectedPreset, config: config(for: selectedPreset, subfolderOverride: subfolderName))]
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
                if urls.count > 1 {
                    selectedForExportIDs = Set(urls)
                }
            }
        }
    }

    func loadFolder(_ folderURL: URL) {
        photosImportTask?.cancel()
        isLoadingFromPhotos = false
        cleanupPhotosSessionDirectory()
        isPhotosLibrarySource = false
        errorMessage = nil
        photosPermissionDenied = false
        lastMultiSummary = nil
        lastPhotosSaveResult = nil
        lastPhotosExportFileURLs = []
        inputFolder = folderURL
        selectedForExportIDs.removeAll()
        perPhotoCropPan.removeAll()
        lastSelectionAnchorID = nil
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
                // Release focus from sidebar text fields so Left/Right arrow keys work immediately
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(50))
                    self?.resignTextFieldFocus()
                }
            }
        } catch {
            photos = []
            selectedPhotoID = nil
            previewImage = nil
            previewLayout = nil
            errorMessage = error.localizedDescription
        }
    }

    func selectPhoto(_ url: URL, immediate: Bool = true) {
        guard selectedPhotoID != url else { return }
        selectedPhotoID = url
        schedulePreviewRefresh(immediate: immediate)
    }

    /// Mac-native filmstrip click handling:
    /// - Cmd+Click toggles selection for export
    /// - Shift+Click selects a contiguous range
    /// - Plain click previews the photo while keeping any existing multi-selection intact
    func handleThumbnailClick(_ url: URL) {
        resignTextFieldFocus()
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            toggleExportSelection(url)
            selectPhoto(url)
        } else if flags.contains(.shift) {
            selectRangeTo(url)
            selectPhoto(url)
        } else {
            lastSelectionAnchorID = url
            selectPhoto(url)
        }
    }

    func toggleExportSelection(_ url: URL) {
        resignTextFieldFocus()
        if selectedForExportIDs.contains(url) {
            selectedForExportIDs.remove(url)
        } else {
            selectedForExportIDs.insert(url)
        }
        lastSelectionAnchorID = url
    }

    func selectOnlyForExport(_ url: URL) {
        selectedForExportIDs = [url]
        lastSelectionAnchorID = url
        selectPhoto(url)
    }

    func selectAllForExport() {
        selectedForExportIDs = Set(photos.map(\.url))
    }

    func clearExportSelection() {
        selectedForExportIDs.removeAll()
    }

    private func selectRangeTo(_ targetURL: URL) {
        let anchor = lastSelectionAnchorID ?? selectedPhotoID ?? targetURL
        guard let startIdx = photos.firstIndex(where: { $0.url == anchor }),
              let endIdx = photos.firstIndex(where: { $0.url == targetURL }) else {
            selectedForExportIDs.insert(targetURL)
            lastSelectionAnchorID = targetURL
            return
        }
        let low = min(startIdx, endIdx)
        let high = max(startIdx, endIdx)
        for idx in low...high {
            selectedForExportIDs.insert(photos[idx].url)
        }
    }

    func resetSubfolderToPresetDefault() {
        hasCustomSubfolder = false
        subfolderName = selectedPreset.defaultSubfolder
    }

    func resetPhotosAlbumToDefault() {
        photosAlbumName = PhotosLibraryService.defaultAlbumName
    }

    // MARK: - Apple Photos Import

    func openPhotosPicker(append: Bool = false) {
        photosPickerAppendMode = append
        isPhotosPickerPresented = true
    }

    func handlePickedPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        pickedPhotosItems = []

        let appendMode = photosPickerAppendMode && isPhotosLibrarySource && photosSessionDirectory != nil
        photosImportTask?.cancel()

        errorMessage = nil
        photosPermissionDenied = false
        lastMultiSummary = nil
        lastPhotosSaveResult = nil
        lastPhotosExportFileURLs = []

        let sessionDir: URL
        if appendMode, let existingDir = photosSessionDirectory {
            sessionDir = existingDir
        } else {
            cleanupPhotosSessionDirectory()
            do {
                sessionDir = try PhotosLibraryService.createSessionDirectory()
            } catch {
                errorMessage = "Could not create temporary staging directory: \(error.localizedDescription)"
                return
            }
            photosSessionDirectory = sessionDir
            inputFolder = nil
            isPhotosLibrarySource = true
            photos = []
            selectedPhotoID = nil
            selectedForExportIDs.removeAll()
            perPhotoCropPan.removeAll()
            lastSelectionAnchorID = nil
            thumbnails.removeAll()
            previewImage = nil
            previewLayout = nil
            previewSourceMeta = nil
        }

        isLoadingFromPhotos = true
        photosImportCompleted = 0
        photosImportTotal = items.count

        let initialUsedNames = Set(photos.map { $0.name.lowercased() })
        let startSequence = photos.count + 1

        photosImportTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var usedNames = initialUsedNames
            var newlyStaged: [PhotoItem] = []
            var failedCount = 0

            for (idx, item) in items.enumerated() {
                if Task.isCancelled { break }
                do {
                    if let stagedURL = try await PhotosLibraryService.stagePickedItem(
                        item,
                        into: sessionDir,
                        sequenceNumber: startSequence + idx,
                        usedNames: &usedNames
                    ) {
                        newlyStaged.append(PhotoItem(url: stagedURL, name: stagedURL.lastPathComponent))
                    } else {
                        failedCount += 1
                    }
                } catch {
                    failedCount += 1
                }
                self.photosImportCompleted = idx + 1
            }

            guard !Task.isCancelled else { return }
            self.isLoadingFromPhotos = false

            if !newlyStaged.isEmpty {
                self.photos.append(contentsOf: newlyStaged)
                if !appendMode || self.selectedPhotoID == nil {
                    self.selectedPhotoID = newlyStaged.first?.id
                } else if let firstNew = newlyStaged.first {
                    self.selectedPhotoID = firstNew.id
                }
                self.schedulePreviewRefresh(immediate: true)
                self.loadThumbnails(for: self.photos.map(\.url))
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(50))
                    self?.resignTextFieldFocus()
                }
            }

            if newlyStaged.isEmpty {
                self.errorMessage = "Could not load the selected photo(s) from Apple Photos."
            } else if failedCount > 0 {
                self.errorMessage = "Imported \(newlyStaged.count) photo(s) from Apple Photos (\(failedCount) could not be loaded)."
            }
        }
    }

    private func cleanupPhotosSessionDirectory() {
        if let dir = photosSessionDirectory {
            try? FileManager.default.removeItem(at: dir)
            photosSessionDirectory = nil
        }
    }

    func cleanupTemporaryDirectories() {
        cleanupPhotosSessionDirectory()
        for dir in temporaryExportDirectories {
            try? FileManager.default.removeItem(at: dir)
        }
        temporaryExportDirectories.removeAll()
    }

    // MARK: - Live Preview

    func schedulePreviewRefresh(immediate: Bool = false, interactiveDrag: Bool = false) {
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
        let maxDim = interactiveDrag ? 960 : 1920
        let delayMs = interactiveDrag ? 40 : 90

        previewTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.isRenderingPreview = true }

            let result: Result<(CGImage, LayoutPlan, ImageMetadataSummary), Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let meta = try processor.inspectImage(at: photoURL)
                    let rendered = try processor.renderPreview(
                        from: photoURL,
                        config: config,
                        maxCanvasDimension: maxDim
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

    // MARK: - Batch, Selective, Single-Photo, Apple Photos & AirDrop Export

    var isAirDropAvailable: Bool {
        NSSharingService(named: .sendViaAirDrop) != nil
    }

    var effectivePhotosAlbumName: String {
        PhotosLibraryService.sanitizedAlbumName(photosAlbumName)
    }

    func startExport() {
        if isPhotosLibrarySource {
            runExportToApplePhotos(onlyFiles: nil)
        } else {
            runFolderExport(destinationRoot: nil, onlyFiles: nil, airDropAfter: false)
        }
    }

    func exportSelectedOrCurrent() {
        let targetFiles = resolvedSelectedOrCurrentFiles()
        guard !targetFiles.isEmpty else { return }
        if isPhotosLibrarySource {
            runExportToApplePhotos(onlyFiles: targetFiles)
        } else {
            runFolderExport(destinationRoot: nil, onlyFiles: targetFiles, airDropAfter: false)
        }
    }

    func exportSinglePhoto(_ url: URL) {
        if isPhotosLibrarySource {
            runExportToApplePhotos(onlyFiles: [url])
        } else {
            runFolderExport(destinationRoot: nil, onlyFiles: [url], airDropAfter: false)
        }
    }

    func exportToApplePhotosAll() {
        runExportToApplePhotos(onlyFiles: nil)
    }

    func exportToApplePhotosSelectedOrCurrent() {
        let targetFiles = resolvedSelectedOrCurrentFiles()
        guard !targetFiles.isEmpty else { return }
        runExportToApplePhotos(onlyFiles: targetFiles)
    }

    func exportToApplePhotosSinglePhoto(_ url: URL) {
        runExportToApplePhotos(onlyFiles: [url])
    }

    func exportToChosenFolder(onlyFiles: [URL]? = nil) {
        guard !photos.isEmpty, !isExporting else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose Export Folder"
        panel.message = "FrameFit will create ./\(subfolderName.isEmpty ? selectedPreset.defaultSubfolder : subfolderName)/ inside this folder."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true

        if panel.runModal() == .OK, let destRoot = panel.url {
            let files = onlyFiles ?? photos.map(\.url)
            runFolderExport(destinationRoot: destRoot, onlyFiles: files, airDropAfter: false)
        }
    }

    func exportSelectedOrCurrentToChosenFolder() {
        let targetFiles = resolvedSelectedOrCurrentFiles()
        guard !targetFiles.isEmpty else { return }
        exportToChosenFolder(onlyFiles: targetFiles)
    }

    func exportAndAirDropSelectedOrCurrent() {
        let targetFiles = resolvedSelectedOrCurrentFiles()
        guard !targetFiles.isEmpty else { return }
        if isPhotosLibrarySource {
            runTemporaryAirDropExport(onlyFiles: targetFiles)
        } else {
            runFolderExport(destinationRoot: nil, onlyFiles: targetFiles, airDropAfter: true)
        }
    }

    func exportAndAirDropSinglePhoto(_ url: URL) {
        if isPhotosLibrarySource {
            runTemporaryAirDropExport(onlyFiles: [url])
        } else {
            runFolderExport(destinationRoot: nil, onlyFiles: [url], airDropAfter: true)
        }
    }

    func saveLastFolderExportToApplePhotos() {
        guard let urls = lastMultiSummary?.allOutputFileURLs, !urls.isEmpty, !isExporting else { return }
        let albumName = effectivePhotosAlbumName
        errorMessage = nil
        photosPermissionDenied = false
        isExporting = true
        exportCompleted = 0
        exportTotal = urls.count
        currentExportTargetName = "Apple Photos"
        currentExportFile = "Saving to \"\(albumName)\"…"
        let startTime = CFAbsoluteTimeGetCurrent()

        exportTask = Task { @MainActor [weak self] in
            guard let viewModel = self else { return }
            do {
                let saveResult = try await PhotosLibraryService.saveImages(urls, toAlbum: albumName)
                viewModel.isExporting = false
                viewModel.lastPhotosSaveResult = saveResult
                viewModel.lastPhotosExportDuration = CFAbsoluteTimeGetCurrent() - startTime
                viewModel.lastPhotosExportFileURLs = urls
            } catch let photosError as PhotosLibraryError {
                viewModel.isExporting = false
                if case .permissionDenied = photosError {
                    viewModel.photosPermissionDenied = true
                }
                viewModel.errorMessage = photosError.localizedDescription
            } catch {
                viewModel.isExporting = false
                viewModel.errorMessage = error.localizedDescription
            }
        }
    }

    func airDropLastExport() {
        if let summary = lastMultiSummary, !summary.allOutputFileURLs.isEmpty {
            airDropFiles(summary.allOutputFileURLs)
        } else if !lastPhotosExportFileURLs.isEmpty {
            airDropFiles(lastPhotosExportFileURLs)
        }
    }

    func openPhotosApp() {
        PhotosLibraryService.openPhotosApp()
    }

    func openPhotosPrivacySettings() {
        PhotosLibraryService.openPhotosPrivacySettings()
    }

    func airDropFiles(_ urls: [URL]) {
        let existing = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else {
            errorMessage = "No exported files found to AirDrop."
            return
        }
        guard let service = NSSharingService(named: .sendViaAirDrop) else {
            errorMessage = "AirDrop is not available on this Mac."
            return
        }
        let items: [Any] = existing.map { $0 as NSURL }
        guard service.canPerform(withItems: items) else {
            errorMessage = "AirDrop is currently unavailable. Check that Wi-Fi and Bluetooth are turned on."
            return
        }
        errorMessage = nil
        service.perform(withItems: items)
    }

    private func resolvedSelectedOrCurrentFiles() -> [URL] {
        let chosen = selectedForExportURLs
        if !chosen.isEmpty {
            return chosen
        }
        if let current = selectedPhoto?.url {
            return [current]
        }
        return []
    }

    private func makeTemporaryExportRoot() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameFit-Export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        temporaryExportDirectories.append(dir)
        return dir
    }

    private func runFolderExport(destinationRoot: URL?, onlyFiles: [URL]?, airDropAfter: Bool) {
        guard let targetRoot = destinationRoot ?? inputFolder, !photos.isEmpty, !isExporting else { return }

        let targets = allTargetSpecs
        let fileCount = onlyFiles?.count ?? photos.count
        guard fileCount > 0 else { return }

        errorMessage = nil
        photosPermissionDenied = false
        lastMultiSummary = nil
        lastPhotosSaveResult = nil
        lastPhotosExportFileURLs = []
        isExporting = true
        exportCompleted = 0
        exportTotal = fileCount * targets.count
        currentExportTargetName = targets.first?.preset.name ?? ""
        currentExportFile = ""

        let processor = batchProcessor
        let cropOverrides = perPhotoCropPan

        exportTask = Task { @MainActor [weak self] in
            guard let viewModel = self else { return }
            do {
                let summary = try await processor.processFolderMultiTarget(
                    at: targetRoot,
                    targets: targets,
                    onlyFiles: onlyFiles,
                    perFileCropPan: cropOverrides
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
                if airDropAfter {
                    let filesToSend = summary.allOutputFileURLs
                    if !filesToSend.isEmpty {
                        viewModel.airDropFiles(filesToSend)
                    }
                }
            } catch is CancellationError {
                viewModel.isExporting = false
            } catch {
                viewModel.isExporting = false
                viewModel.errorMessage = error.localizedDescription
            }
        }
    }

    private func runExportToApplePhotos(onlyFiles: [URL]?) {
        guard !photos.isEmpty, !isExporting else { return }

        let filesToExport = onlyFiles ?? photos.map(\.url)
        guard !filesToExport.isEmpty else { return }

        let targets = allTargetSpecs
        let albumName = effectivePhotosAlbumName

        let tempRoot: URL
        do {
            tempRoot = try makeTemporaryExportRoot()
        } catch {
            errorMessage = "Could not create temporary export folder: \(error.localizedDescription)"
            return
        }

        errorMessage = nil
        photosPermissionDenied = false
        lastMultiSummary = nil
        lastPhotosSaveResult = nil
        lastPhotosExportFileURLs = []
        isExporting = true
        exportCompleted = 0
        exportTotal = filesToExport.count * targets.count
        currentExportTargetName = targets.first?.preset.name ?? ""
        currentExportFile = ""

        let processor = batchProcessor
        let cropOverrides = perPhotoCropPan
        let startTime = CFAbsoluteTimeGetCurrent()

        exportTask = Task { @MainActor [weak self] in
            guard let viewModel = self else { return }
            do {
                let summary = try await processor.processFolderMultiTarget(
                    at: tempRoot,
                    targets: targets,
                    onlyFiles: filesToExport,
                    perFileCropPan: cropOverrides
                ) { [weak viewModel] progress in
                    Task { @MainActor in
                        viewModel?.exportCompleted = progress.completed
                        viewModel?.exportTotal = progress.total
                        viewModel?.currentExportTargetName = progress.currentTargetName
                        viewModel?.currentExportFile = progress.currentFileName
                    }
                }

                let outputURLs = summary.allOutputFileURLs
                guard !outputURLs.isEmpty else {
                    viewModel.isExporting = false
                    viewModel.errorMessage = "No image files were produced for Apple Photos."
                    return
                }

                viewModel.currentExportTargetName = "Apple Photos"
                viewModel.currentExportFile = "Saving \(outputURLs.count) file\(outputURLs.count == 1 ? "" : "s") to \"\(albumName)\"…"

                let saveResult = try await PhotosLibraryService.saveImages(outputURLs, toAlbum: albumName)
                viewModel.isExporting = false
                viewModel.lastPhotosSaveResult = saveResult
                viewModel.lastPhotosExportDuration = CFAbsoluteTimeGetCurrent() - startTime
                viewModel.lastPhotosExportFileURLs = outputURLs
            } catch is CancellationError {
                viewModel.isExporting = false
            } catch let photosError as PhotosLibraryError {
                viewModel.isExporting = false
                if case .permissionDenied = photosError {
                    viewModel.photosPermissionDenied = true
                }
                viewModel.errorMessage = photosError.localizedDescription
            } catch {
                viewModel.isExporting = false
                viewModel.errorMessage = error.localizedDescription
            }
        }
    }

    private func runTemporaryAirDropExport(onlyFiles: [URL]) {
        guard !photos.isEmpty, !onlyFiles.isEmpty, !isExporting else { return }

        let targets = allTargetSpecs
        let tempRoot: URL
        do {
            tempRoot = try makeTemporaryExportRoot()
        } catch {
            errorMessage = "Could not create temporary AirDrop folder: \(error.localizedDescription)"
            return
        }

        errorMessage = nil
        photosPermissionDenied = false
        lastMultiSummary = nil
        lastPhotosSaveResult = nil
        lastPhotosExportFileURLs = []
        isExporting = true
        exportCompleted = 0
        exportTotal = onlyFiles.count * targets.count
        currentExportTargetName = targets.first?.preset.name ?? ""
        currentExportFile = ""

        let processor = batchProcessor
        let cropOverrides = perPhotoCropPan

        exportTask = Task { @MainActor [weak self] in
            guard let viewModel = self else { return }
            do {
                let summary = try await processor.processFolderMultiTarget(
                    at: tempRoot,
                    targets: targets,
                    onlyFiles: onlyFiles,
                    perFileCropPan: cropOverrides
                ) { [weak viewModel] progress in
                    Task { @MainActor in
                        viewModel?.exportCompleted = progress.completed
                        viewModel?.exportTotal = progress.total
                        viewModel?.currentExportTargetName = progress.currentTargetName
                        viewModel?.currentExportFile = progress.currentFileName
                    }
                }
                viewModel.isExporting = false
                let filesToSend = summary.allOutputFileURLs
                viewModel.lastPhotosExportFileURLs = filesToSend
                if !filesToSend.isEmpty {
                    viewModel.airDropFiles(filesToSend)
                }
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

    func revealOriginalInFinder(_ url: URL) {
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
