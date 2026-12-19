import FrameFitCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var viewModel: AppViewModel

    private let colorSwatches: [(label: String, color: BorderColor)] = [
        ("White", .pureWhite),
        ("Gallery", .galleryWhite),
        ("Charcoal", .darkCharcoal),
        ("Black", .pureBlack)
    ]

    var body: some View {
        HSplitView {
            sidebarControls
                .frame(minWidth: 310, idealWidth: 335, maxWidth: 380)

            mainPreviewStage
                .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 880, minHeight: 620)
        .onDrop(of: [UTType.fileURL], isTargeted: $viewModel.isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .overlay {
            if viewModel.isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .background(Color.accentColor.opacity(0.08))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .photosPicker(
            isPresented: $viewModel.isPhotosPickerPresented,
            selection: $viewModel.pickedPhotosItems,
            matching: .images,
            preferredItemEncoding: .current
        )
        .onChange(of: viewModel.pickedPhotosItems) { _, newItems in
            if !newItems.isEmpty {
                viewModel.handlePickedPhotos(newItems)
            }
        }
    }

    // MARK: - Sidebar Controls

    private var sidebarControls: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    sourceFolderSection
                    Divider()
                    presetSection
                    Divider()
                    framingSection
                    Divider()
                    qualityAndMetadataSection
                }
                .padding(16)
            }

            Divider()
            exportFooter
                .padding(14)
                .background(.ultraThinMaterial)
        }
    }

    private var sourceFolderSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                "Photo Source",
                systemImage: viewModel.isPhotosLibrarySource ? "photo.on.rectangle.angled" : "folder"
            )
            .font(.headline)

            if viewModel.isLoadingFromPhotos {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Importing from Apple Photos (\(viewModel.photosImportCompleted)/\(max(1, viewModel.photosImportTotal)))…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            } else if viewModel.isPhotosLibrarySource {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label("Apple Photos", systemImage: "photo.on.rectangle.angled")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Spacer()
                        Text("\(viewModel.photos.count) photo\(viewModel.photos.count == 1 ? "" : "s")")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Text("Album → \"\(viewModel.effectivePhotosAlbumName)\"")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

                HStack(spacing: 6) {
                    Button("Add More…") {
                        viewModel.openPhotosPicker(append: true)
                    }
                    .controlSize(.small)

                    Button("Replace…") {
                        viewModel.openPhotosPicker(append: false)
                    }
                    .controlSize(.small)

                    Button("Folder…") {
                        viewModel.openFolderPicker()
                    }
                    .controlSize(.small)
                }
            } else if let folder = viewModel.inputFolder {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(folder.lastPathComponent)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text("\(viewModel.photos.count) photo\(viewModel.photos.count == 1 ? "" : "s")")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Text("Output → ./\(viewModel.subfolderName.isEmpty ? "instagram" : viewModel.subfolderName)/")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(10)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))

                HStack(spacing: 6) {
                    Button("Folder…") {
                        viewModel.openFolderPicker()
                    }
                    .controlSize(.small)

                    Button("Reload") {
                        viewModel.loadFolder(folder)
                    }
                    .controlSize(.small)

                    Button("From Photos…") {
                        viewModel.openPhotosPicker(append: false)
                    }
                    .controlSize(.small)
                }
            } else {
                VStack(spacing: 6) {
                    Button {
                        viewModel.openFolderPicker()
                    } label: {
                        HStack {
                            Image(systemName: "folder.badge.plus")
                            Text("Choose Photo Folder…")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)

                    Button {
                        viewModel.openPhotosPicker(append: false)
                    } label: {
                        HStack {
                            Image(systemName: "photo.on.rectangle.angled")
                            Text("Open from Apple Photos…")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.regular)
                }
            }
        }
    }

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Platform Preset", systemImage: "aspectratio")
                .font(.headline)

            Picker("Preset", selection: $viewModel.selectedPreset) {
                ForEach(PlatformCategory.allCases) { category in
                    Section(category.rawValue) {
                        ForEach(PlatformPreset.builtIn.filter { $0.category == category }) { preset in
                            Text(preset.name).tag(preset)
                        }
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)

            VStack(alignment: .leading, spacing: 3) {
                Text(viewModel.selectedPreset.dimensionsSummary)
                    .font(.caption.weight(.semibold))
                Text(viewModel.selectedPreset.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))

            if viewModel.isPhotosLibrarySource {
                HStack {
                    Text("Photos Album")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    TextField("FrameFit", text: $viewModel.photosAlbumName)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)
                    if viewModel.photosAlbumName != PhotosLibraryService.defaultAlbumName {
                        Button {
                            viewModel.resetPhotosAlbumToDefault()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .buttonStyle(.borderless)
                        .help("Reset to default \"FrameFit\" album")
                    }
                }
            } else {
                HStack {
                    Text("Subfolder")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    TextField("instagram", text: $viewModel.subfolderName)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline.monospaced())
                    if viewModel.subfolderName != viewModel.selectedPreset.defaultSubfolder {
                        Button {
                            viewModel.resetSubfolderToPresetDefault()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .buttonStyle(.borderless)
                        .help("Reset to preset default subfolder")
                    }
                }
            }

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Export simultaneously into extra platform subfolders:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 2)

                    ForEach(PlatformPreset.builtIn.filter { $0.id != viewModel.selectedPreset.id }) { preset in
                        let checked = viewModel.additionalPresetIDs.contains(preset.id)
                        Toggle(isOn: Binding(
                            get: { checked },
                            set: { _ in viewModel.toggleAdditionalPreset(preset) }
                        )) {
                            HStack(spacing: 4) {
                                Text(preset.name)
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(preset.defaultSubfolder)/")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                .padding(.top, 4)
            } label: {
                HStack(spacing: 6) {
                    Text("Multi-Target Export")
                        .font(.subheadline)
                    if !viewModel.additionalPresets.isEmpty {
                        Text("+\(viewModel.additionalPresets.count)")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.accentColor, in: Capsule())
                    }
                }
            }
        }
    }

    private var framingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Borders & Framing", systemImage: "rectangle.inset.filled")
                .font(.headline)

            // Seamless Carousel Split control (2x or 3x panoramic swipe slides)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Seamless Carousel Split")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    if viewModel.carouselSplitCount.isEnabled {
                        Text("\(viewModel.carouselSplitCount.rawValue) slides")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.cyan)
                    }
                }
                Picker("Carousel Split", selection: $viewModel.carouselSplitCount) {
                    ForEach(CarouselSplitCount.allCases) { count in
                        Text(count.displayName).tag(count)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)

                if viewModel.carouselSplitCount.isEnabled {
                    Picker("Split Fit", selection: $viewModel.carouselSplitFit) {
                        ForEach(CarouselSplitFit.allCases) { fit in
                            Text(fit.displayName).tag(fit)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)

                    if viewModel.activeSplitCropAxis != .none {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(viewModel.activeSplitCropAxis == .vertical
                                     ? "Reframe Crop (Up / Down)"
                                     : "Reframe Crop (Left / Right)")
                                    .font(.caption)
                                Spacer()
                                if !viewModel.currentCropPan.isCentered {
                                    Button("Center") {
                                        viewModel.resetCurrentCropPan()
                                    }
                                    .buttonStyle(.borderless)
                                    .font(.caption2)
                                } else {
                                    Text("Centered")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Slider(value: $viewModel.activeSplitOffsetValue, in: -1.0...1.0, step: 0.02) { editing in
                                if !editing {
                                    viewModel.schedulePreviewRefresh(immediate: true)
                                }
                            }
                        }
                        .padding(8)
                        .background(Color.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    }

                    Text("Slices wide shots seamlessly across \(viewModel.carouselSplitCount.rawValue) swipeable slides (_01, _02\(viewModel.carouselSplitCount == .threeSlides ? ", _03" : "")).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            // Toggle for Social / Editorial Composition Grid Overlay
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $viewModel.compositionGridEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Composition Grid Overlay")
                            .font(.subheadline.weight(.semibold))
                        Text("Bake 3×3 rule-of-thirds, Golden Ratio, or crosshair lines onto the photo")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                if viewModel.compositionGridEnabled {
                    compositionGridControls
                        .padding(.top, 4)
                }
            }
            .padding(10)
            .background(
                viewModel.compositionGridEnabled
                    ? Color.accentColor.opacity(0.10)
                    : Color.primary.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 8)
            )

            // Prominent toggle for the EXIF & Caption Frame (Blurred Photo OR Solid Gallery Mat)
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $viewModel.exifFrameEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("EXIF & Caption Frame")
                            .font(.subheadline.weight(.semibold))
                        Text("Blurred backdrop or solid gallery mat with camera, lens, EXIF & handle")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }
            .padding(10)
            .background(
                viewModel.exifFrameEnabled
                    ? Color.accentColor.opacity(0.10)
                    : Color.primary.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 8)
            )

            if viewModel.exifFrameEnabled {
                exifFrameControls
            } else {
                solidBorderControls
            }
        }
    }

    private var compositionGridControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Grid Style")
                    .font(.caption)
                Picker("Grid Style", selection: $viewModel.compositionGridPattern) {
                    ForEach(CompositionGridPattern.allCases) { pattern in
                        Text(pattern.displayName).tag(pattern)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Line Weight")
                        .font(.caption)
                    Picker("Line Weight", selection: $viewModel.compositionGridThickness) {
                        ForEach(CompositionGridThickness.allCases) { weight in
                            Text(weight.displayName).tag(weight)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Line Color")
                    .font(.caption)
                Picker("Line Color", selection: $viewModel.compositionGridColor) {
                    ForEach(CompositionGridColor.allCases) { color in
                        Text(color.displayName).tag(color)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Line Opacity")
                        .font(.caption)
                    Spacer()
                    Text("\(Int(round(viewModel.compositionGridOpacity * 100)))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $viewModel.compositionGridOpacity, in: 0.15...1.0, step: 0.05)
            }

            if viewModel.carouselSplitCount.isEnabled {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Carousel Slice Placement")
                        .font(.caption)
                    Picker("Slice Placement", selection: $viewModel.compositionGridSlicePlacement) {
                        Text("Each Slide").tag(CompositionGridSlicePlacement.perSlide)
                        Text("Full Panorama").tag(CompositionGridSlicePlacement.fullPanorama)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Toggle("Subtle Contrast Shadow (bright sky legibility)", isOn: $viewModel.compositionGridSubtleShadow)
                Toggle("Camera Viewfinder Brackets & Focus Ring", isOn: $viewModel.compositionGridViewfinderAccents)
            }
            .font(.caption)
        }
    }

    private var exifFrameControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Frame Backdrop")
                    .font(.caption)
                Picker("Backdrop", selection: $viewModel.exifBackdrop) {
                    ForEach(ExifFrameBackdrop.allCases) { backdrop in
                        Text(backdrop.displayName).tag(backdrop)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            if viewModel.exifBackdrop == .solidBorderColor {
                colorSwatchesPicker(title: "Gallery Mat Color")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Backdrop Blur")
                            .font(.caption)
                        Spacer()
                        Text("\(Int(round(viewModel.exifBlurIntensity * 100)))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $viewModel.exifBlurIntensity, in: 0.20...1.0, step: 0.05)
                }
            }

            if let meta = viewModel.previewSourceMeta {
                let info = meta.shotInfo
                VStack(alignment: .leading, spacing: 2) {
                    if info.hasAnyInfo {
                        let header = [info.brand, info.model].compactMap { $0 }.joined(separator: " | ")
                        if !header.isEmpty {
                            Text(header)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                        }
                        if let lens = info.lens {
                            Text(lens)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let exp = info.exposureLine {
                            Text(exp)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("No camera EXIF detected in selected photo")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Custom Handle / Caption (Optional)")
                    .font(.caption)
                TextField("e.g. @yourhandle · Austin, TX", text: $viewModel.exifCustomCaption)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Show Camera Model", isOn: $viewModel.exifShowCameraModel)
                Toggle("Show Lens", isOn: $viewModel.exifShowLens)
                Toggle("Show Shot Settings (mm, f/, shutter, ISO)", isOn: $viewModel.exifShowExposureSettings)
                Toggle("Rounded Photo Corners", isOn: $viewModel.exifRoundedCorners)
                Toggle("Photo Drop Shadow", isOn: $viewModel.exifDropShadow)
            }
            .font(.caption)

            VStack(alignment: .leading, spacing: 4) {
                Text("EXIF Text Contrast")
                    .font(.caption)
                Picker("Text Contrast", selection: $viewModel.exifTextAppearance) {
                    Text("Auto").tag(ExifFrameTextAppearance.auto)
                    Text("Light").tag(ExifFrameTextAppearance.light)
                    Text("Dark").tag(ExifFrameTextAppearance.dark)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Extra Frame Margin")
                        .font(.caption)
                    Spacer()
                    Text(viewModel.galleryMarginPercent == 0
                         ? "Default"
                         : String(format: "%.1f%%", viewModel.galleryMarginPercent))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $viewModel.galleryMarginPercent, in: 0...15, step: 0.5)
            }
        }
    }

    private var solidBorderControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            colorSwatchesPicker(title: "Border Color")

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Gallery Margin")
                        .font(.subheadline)
                    Spacer()
                    Text(viewModel.galleryMarginPercent == 0
                         ? "None"
                         : String(format: "%.1f%%", viewModel.galleryMarginPercent))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $viewModel.galleryMarginPercent, in: 0...15, step: 0.5)
                Text("Optional even gallery mat around every photo, even when aspect ratio matches.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func colorSwatchesPicker(title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(viewModel.borderColor.hexString)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                ForEach(colorSwatches, id: \.label) { swatch in
                    let selected = viewModel.borderColor == swatch.color
                    Button {
                        viewModel.borderColor = swatch.color
                    } label: {
                        VStack(spacing: 3) {
                            Circle()
                                .fill(Color(
                                    red: Double(swatch.color.red) / 255.0,
                                    green: Double(swatch.color.green) / 255.0,
                                    blue: Double(swatch.color.blue) / 255.0
                                ))
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            selected ? Color.accentColor : Color.primary.opacity(0.25),
                                            lineWidth: selected ? 2.5 : 1
                                        )
                                )
                            Text(swatch.label)
                                .font(.caption2)
                                .foregroundStyle(selected ? .primary : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                ColorPicker("", selection: $viewModel.swiftUIBorderColor, supportsOpacity: false)
                    .labelsHidden()
                    .help("Pick any custom border color")
            }
        }
    }

    private var qualityAndMetadataSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Image Quality & Metadata", systemImage: "camera.aperture")
                .font(.headline)

            VStack(alignment: .leading, spacing: 4) {
                Text("Output Sharpening (Screen Luminance)")
                    .font(.subheadline)
                Picker("Sharpening", selection: $viewModel.sharpening) {
                    Text("Off").tag(SharpeningLevel.off)
                    Text("Low").tag(SharpeningLevel.subtle)
                    Text("Standard").tag(SharpeningLevel.medium)
                    Text("High").tag(SharpeningLevel.crisp)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                Text("Dual-frequency luminance acutance with sky protection & halo suppression.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Output Format & Chroma")
                    .font(.subheadline)
                Picker("Output Format", selection: $viewModel.outputFormat) {
                    ForEach(OutputFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)

                if viewModel.outputFormat == .jpegFullChroma {
                    Text("Full 4:4:4 chroma avoids color edge softening (matches Lightroom 4:4:4 export).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if viewModel.outputFormat == .jpegBalanced {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("JPEG Quality (4:2:0)")
                                .font(.caption)
                            Spacer()
                            Text("\(Int(round(viewModel.jpegQuality * 100)))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $viewModel.jpegQuality, in: 0.75...0.99, step: 0.01)
                    }
                } else {
                    Text("Lossless sRGB PNG for zero extra generation loss before uploading.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle("Convert to sRGB ICC Profile", isOn: $viewModel.convertToSRGB)
                .font(.subheadline)

            VStack(alignment: .leading, spacing: 6) {
                Text("Metadata Policy")
                    .font(.subheadline)
                Picker("Metadata", selection: $viewModel.metadataPolicy) {
                    ForEach(MetadataPolicy.allCases) { policy in
                        Text(policy.displayName).tag(policy)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)

                if viewModel.metadataPolicy != .stripAll {
                    TextField("Optional copyright override (e.g. © 2026 Your Name)", text: $viewModel.copyrightOverride)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                }
            }

            DisclosureGroup("Advanced Options") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Skip already exported files", isOn: $viewModel.skipExisting)
                    Toggle("Allow upscaling small photos", isOn: $viewModel.allowUpscaling)
                    Toggle("Include PNG, TIFF, and HEIC files", isOn: $viewModel.includeAllImageFormats)

                    if !viewModel.isPhotosLibrarySource {
                        HStack {
                            Text("Photos Album")
                                .foregroundStyle(.secondary)
                            TextField("FrameFit", text: $viewModel.photosAlbumName)
                                .textFieldStyle(.roundedBorder)
                        }
                        .padding(.top, 2)
                    }
                }
                .font(.caption)
                .padding(.top, 6)
            }
            .font(.subheadline)
        }
    }

    private var exportFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            if viewModel.isExporting {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Exporting \(viewModel.exportCompleted)/\(viewModel.exportTotal)")
                            .font(.subheadline.weight(.medium).monospacedDigit())
                        Spacer()
                        Button("Cancel") {
                            viewModel.cancelExport()
                        }
                        .controlSize(.small)
                    }
                    ProgressView(
                        value: Double(viewModel.exportCompleted),
                        total: Double(max(1, viewModel.exportTotal))
                    )
                    Text(viewModel.activeTargetCount > 1
                         ? "\(viewModel.currentExportTargetName) · \(viewModel.currentExportFile)"
                         : viewModel.currentExportFile)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                VStack(spacing: 6) {
                    Button {
                        viewModel.startExport()
                    } label: {
                        HStack {
                            Image(systemName: viewModel.isPhotosLibrarySource ? "photo.on.rectangle.angled" : "square.and.arrow.down.on.square")
                            if viewModel.photos.isEmpty {
                                Text("Export All Photos")
                            } else if viewModel.isPhotosLibrarySource {
                                if viewModel.activeTargetCount > 1 {
                                    Text("Save All to Photos (\(viewModel.photos.count) × \(viewModel.activeTargetCount))")
                                } else {
                                    Text("Save All to Photos (\(viewModel.photos.count))")
                                }
                            } else if viewModel.activeTargetCount > 1 {
                                Text("Export All (\(viewModel.photos.count) × \(viewModel.activeTargetCount) Targets)")
                            } else {
                                Text("Export All (\(viewModel.photos.count) Photo\(viewModel.photos.count == 1 ? "" : "s"))")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(viewModel.photos.isEmpty || viewModel.isLoadingFromPhotos)

                    if !viewModel.photos.isEmpty {
                        HStack(spacing: 6) {
                            Button {
                                viewModel.exportSelectedOrCurrent()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: viewModel.selectedExportCount > 0 ? "checkmark.circle" : "photo")
                                    if viewModel.isPhotosLibrarySource {
                                        if viewModel.selectedExportCount > 0 {
                                            Text("Save Selected (\(viewModel.selectedExportCount))")
                                        } else {
                                            Text("Save Current")
                                        }
                                    } else {
                                        if viewModel.selectedExportCount > 0 {
                                            Text("Export Selected (\(viewModel.selectedExportCount))")
                                        } else {
                                            Text("Export Current")
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .tint(viewModel.selectedExportCount > 0 ? .accentColor : nil)
                            .help(
                                viewModel.isPhotosLibrarySource
                                    ? (viewModel.selectedExportCount > 0
                                        ? "Save \(viewModel.selectedExportCount) selected photo(s) to Apple Photos album \"\(viewModel.effectivePhotosAlbumName)\""
                                        : "Save currently previewed photo to Apple Photos album \"\(viewModel.effectivePhotosAlbumName)\"")
                                    : (viewModel.selectedExportCount > 0
                                        ? "Export \(viewModel.selectedExportCount) selected photo(s) to subfolder"
                                        : "Export the currently previewed photo to subfolder")
                            )

                            if viewModel.isPhotosLibrarySource {
                                Button {
                                    viewModel.exportSelectedOrCurrentToChosenFolder()
                                } label: {
                                    Image(systemName: "folder")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.regular)
                                .help(viewModel.selectedExportCount > 0
                                      ? "Export \(viewModel.selectedExportCount) selected photo(s) to a Finder folder…"
                                      : "Export current photo to a Finder folder…")
                            } else {
                                Button {
                                    viewModel.exportToApplePhotosSelectedOrCurrent()
                                } label: {
                                    Image(systemName: "photo.on.rectangle.angled")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.regular)
                                .help(viewModel.selectedExportCount > 0
                                      ? "Save \(viewModel.selectedExportCount) selected photo(s) to Apple Photos album \"\(viewModel.effectivePhotosAlbumName)\""
                                      : "Save current photo to Apple Photos album \"\(viewModel.effectivePhotosAlbumName)\"")
                            }

                            if viewModel.isAirDropAvailable {
                                Button {
                                    viewModel.exportAndAirDropSelectedOrCurrent()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "antenna.radiowaves.left.and.right")
                                        Text("AirDrop")
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.regular)
                                .help(viewModel.selectedExportCount > 0
                                      ? "Export \(viewModel.selectedExportCount) selected photo(s) and AirDrop"
                                      : "Export current photo and AirDrop to iPhone or Mac")
                            }
                        }
                    }
                }
            }

            if let photosResult = viewModel.lastPhotosSaveResult {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(String(
                            format: "Saved %d file%@ to Photos in %.2fs",
                            photosResult.savedCount,
                            photosResult.savedCount == 1 ? "" : "s",
                            viewModel.lastPhotosExportDuration
                        ))
                        .font(.caption.weight(.medium))
                        Text("Album: \(photosResult.albumName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if viewModel.isAirDropAvailable && !viewModel.lastPhotosExportFileURLs.isEmpty {
                        Button {
                            viewModel.airDropLastExport()
                        } label: {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                        }
                        .controlSize(.small)
                        .help("AirDrop exported files")
                    }
                    Button("Photos") {
                        viewModel.openPhotosApp()
                    }
                    .controlSize(.small)
                    .help("Open Apple Photos")
                }
                .padding(8)
                .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            } else if let multi = viewModel.lastMultiSummary {
                HStack(spacing: 6) {
                    Image(systemName: multi.totalFailedCount == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(multi.totalFailedCount == 0 ? .green : .orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(String(
                            format: "Exported %d file%@ in %.2fs",
                            multi.totalExportedFiles,
                            multi.totalExportedFiles == 1 ? "" : "s",
                            multi.totalDurationSeconds
                        ))
                        .font(.caption.weight(.medium))
                        let folderNames = multi.outputFolders.map { "\($0.lastPathComponent)/" }.joined(separator: ", ")
                        Text(folderNames)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    if !multi.allOutputFileURLs.isEmpty {
                        Button {
                            viewModel.saveLastFolderExportToApplePhotos()
                        } label: {
                            Image(systemName: "photo.on.rectangle.angled")
                        }
                        .controlSize(.small)
                        .help("Also save exported files to Apple Photos album \"\(viewModel.effectivePhotosAlbumName)\"")
                    }
                    if viewModel.isAirDropAvailable && !multi.allOutputFileURLs.isEmpty {
                        Button {
                            viewModel.airDropLastExport()
                        } label: {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                        }
                        .controlSize(.small)
                        .help("AirDrop exported files")
                    }
                    Button("Reveal") {
                        viewModel.revealOutputInFinder()
                    }
                    .controlSize(.small)
                }
                .padding(8)
                .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }

            if let error = viewModel.errorMessage {
                VStack(alignment: .leading, spacing: 4) {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(4)
                    if viewModel.photosPermissionDenied {
                        Button("Open Photos Privacy Settings…") {
                            viewModel.openPhotosPrivacySettings()
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: - Main Darkroom Stage

    private var mainPreviewStage: some View {
        VStack(spacing: 0) {
            if viewModel.photos.isEmpty {
                emptyDropStage
            } else {
                previewTopBar
                Divider()
                darkroomCanvas
                Divider()
                filmstripBar
            }
        }
        .background(Color(nsColor: NSColor(calibratedWhite: 0.11, alpha: 1.0)))
    }

    private var emptyDropStage: some View {
        VStack(spacing: 16) {
            if viewModel.isLoadingFromPhotos {
                ProgressView()
                    .controlSize(.large)
                Text("Importing from Apple Photos (\(viewModel.photosImportCompleted)/\(max(1, viewModel.photosImportTotal)))…")
                    .font(.headline)
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "photo.stack")
                    .font(.system(size: 52, weight: .light))
                    .foregroundStyle(.secondary)

                Text("Drop a Folder or Open from Apple Photos")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)

                Text("FrameFit resizes full-resolution photos in linear light with Lanczos5 resampling,\naccurate sRGB color management, EXIF framing, and seamless carousel splits.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)

                HStack(spacing: 12) {
                    Button {
                        viewModel.openFolderPicker()
                    } label: {
                        Label("Choose Photo Folder…", systemImage: "folder")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button {
                        viewModel.openPhotosPicker(append: false)
                    } label: {
                        Label("Open from Apple Photos…", systemImage: "photo.on.rectangle.angled")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    private var previewTopBar: some View {
        HStack(spacing: 12) {
            if let photo = viewModel.selectedPhoto {
                Text(photo.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }

            if let layout = viewModel.previewLayout {
                HStack(spacing: 6) {
                    Text("\(layout.sourceWidth)×\(layout.sourceHeight)")
                        .foregroundStyle(.secondary)
                    Image(systemName: "arrow.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(layout.canvasWidth)×\(layout.canvasHeight)")
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                }
                .font(.caption.monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.08), in: Capsule())

                if layout.slideCount > 1 {
                    Text("\(layout.slideCount) Seamless Slides · \(layout.slideWidth)×\(layout.canvasHeight) each")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.cyan.opacity(0.16), in: Capsule())

                    if viewModel.activeSplitCropAxis != .none {
                        Label(
                            viewModel.activeSplitCropAxis == .vertical
                                ? "Drag up/down to reframe"
                                : "Drag left/right to reframe",
                            systemImage: viewModel.activeSplitCropAxis == .vertical
                                ? "arrow.up.and.down"
                                : "arrow.left.and.right"
                        )
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.10), in: Capsule())

                        if !viewModel.currentCropPan.isCentered {
                            Button("Reset Crop") {
                                viewModel.resetCurrentCropPan()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                } else if viewModel.exifFrameEnabled {
                    let frameTitle = viewModel.exifBackdrop == .blurredPhoto ? "Blurred EXIF Frame" : "Gallery EXIF Mat"
                    Text("\(frameTitle) · Photo \(layout.imageWidth)×\(layout.imageHeight)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.purple)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.purple.opacity(0.16), in: Capsule())
                } else if layout.hasBorders {
                    Text("Bordered · Photo \(layout.imageWidth)×\(layout.imageHeight)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                } else {
                    Text("Native Fit")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.green.opacity(0.14), in: Capsule())
                }

                if viewModel.compositionGridEnabled {
                    Label(viewModel.compositionGridPattern.displayName, systemImage: "grid")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }
            }

            Spacer()

            if viewModel.isRenderingPreview {
                ProgressView()
                    .controlSize(.small)
            }

            Text("Linear Lanczos5 · \(viewModel.convertToSRGB ? "sRGB" : "Source ICC") · \(viewModel.outputFormat.shortLabel)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: NSColor(calibratedWhite: 0.14, alpha: 1.0)))
    }

    private var darkroomCanvas: some View {
        GeometryReader { geo in
            ZStack {
                Color(nsColor: NSColor(calibratedWhite: 0.11, alpha: 1.0))

                if let image = viewModel.previewImage {
                    let slideCount = viewModel.previewLayout?.slideCount ?? 1
                    let canDragCrop = viewModel.activeSplitCropAxis != .none
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .overlay {
                            GeometryReader { imgGeo in
                                ZStack(alignment: .topLeading) {
                                    if slideCount > 1 {
                                        ForEach(1..<slideCount, id: \.self) { cutIndex in
                                            let x = imgGeo.size.width * CGFloat(cutIndex) / CGFloat(slideCount)
                                            Path { path in
                                                path.move(to: CGPoint(x: x, y: 0))
                                                path.addLine(to: CGPoint(x: x, y: imgGeo.size.height))
                                            }
                                            .stroke(
                                                Color.white.opacity(0.85),
                                                style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])
                                            )
                                            .shadow(color: .black.opacity(0.7), radius: 2)
                                        }

                                        HStack(spacing: 0) {
                                            ForEach(1...slideCount, id: \.self) { slideIdx in
                                                Text("Slide \(slideIdx)")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.white)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 3)
                                                    .background(.black.opacity(0.55), in: Capsule())
                                                    .frame(maxWidth: .infinity)
                                            }
                                        }
                                        .padding(.top, 10)
                                    }

                                    if canDragCrop {
                                        Color.clear
                                            .contentShape(Rectangle())
                                            .gesture(
                                                DragGesture(minimumDistance: 2)
                                                    .onChanged { value in
                                                        viewModel.handleSplitCropDragChanged(
                                                            translation: value.translation,
                                                            imageDisplaySize: imgGeo.size
                                                        )
                                                    }
                                                    .onEnded { _ in
                                                        viewModel.handleSplitCropDragEnded()
                                                    }
                                            )
                                            .onHover { hovering in
                                                if hovering {
                                                    NSCursor.openHand.push()
                                                } else {
                                                    NSCursor.pop()
                                                }
                                            }
                                    }
                                }
                            }
                        }
                        .frame(
                            maxWidth: max(100, geo.size.width - 48),
                            maxHeight: max(100, geo.size.height - 48)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 18, x: 0, y: 8)
                } else {
                    ProgressView("Rendering preview…")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture {
                viewModel.resignTextFieldFocus()
            }
        }
    }

    private var filmstripBar: some View {
        VStack(spacing: 0) {
            // Compact selection & navigation bar above thumbnails
            HStack(spacing: 10) {
                if viewModel.selectedExportCount > 0 {
                    Text("\(viewModel.selectedExportCount) of \(viewModel.photos.count) selected")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.85), in: Capsule())

                    Button("Select All") {
                        viewModel.selectAllForExport()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.85))

                    Button("Clear") {
                        viewModel.clearExportSelection()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                } else {
                    Text("\(viewModel.photos.count) photos")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Button("Select All") {
                        viewModel.selectAllForExport()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Text("⌘-Click or check to multi-select · Right-click to export 1 photo · ←/→ browse")
                    .font(.caption2)
                    .foregroundStyle(.secondary.opacity(0.85))
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 2)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: true) {
                    LazyHStack(spacing: 10) {
                        ForEach(viewModel.photos) { photo in
                            let isPreviewed = (viewModel.selectedPhoto?.id == photo.id)
                            let isChecked = viewModel.selectedForExportIDs.contains(photo.url)

                            VStack(spacing: 4) {
                                ZStack(alignment: .topTrailing) {
                                    Button {
                                        viewModel.handleThumbnailClick(photo.url)
                                    } label: {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 6)
                                                .fill(Color.white.opacity(0.06))
                                                .frame(width: 72, height: 72)

                                            if let thumb = viewModel.thumbnails[photo.url] {
                                                Image(nsImage: thumb)
                                                    .resizable()
                                                    .aspectRatio(contentMode: .fill)
                                                    .frame(width: 68, height: 68)
                                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                            } else {
                                                Image(systemName: "photo")
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .strokeBorder(
                                                    isPreviewed
                                                        ? Color.accentColor
                                                        : (isChecked ? Color.accentColor.opacity(0.65) : Color.white.opacity(0.12)),
                                                    lineWidth: isPreviewed ? 2.5 : (isChecked ? 1.8 : 1)
                                                )
                                        )
                                    }
                                    .buttonStyle(.plain)

                                    // Direct click checkmark pill in top-right corner for effortless multi-select
                                    Button {
                                        viewModel.toggleExportSelection(photo.url)
                                    } label: {
                                        Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 15, weight: .semibold))
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(
                                                isChecked ? Color.white : Color.white.opacity(0.55),
                                                isChecked ? Color.accentColor : Color.black.opacity(0.45)
                                            )
                                            .shadow(color: .black.opacity(0.6), radius: 2)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(4)
                                    .help(isChecked ? "Remove from export selection" : "Add to export selection")
                                }
                                .contextMenu {
                                    if viewModel.isPhotosLibrarySource {
                                        Button {
                                            viewModel.exportSinglePhoto(photo.url)
                                        } label: {
                                            Label("Save This Photo to Apple Photos", systemImage: "photo.on.rectangle.angled")
                                        }

                                        Button {
                                            viewModel.exportToChosenFolder(onlyFiles: [photo.url])
                                        } label: {
                                            Label("Export to Folder…", systemImage: "folder")
                                        }
                                    } else {
                                        Button {
                                            viewModel.exportSinglePhoto(photo.url)
                                        } label: {
                                            Label("Export This Photo", systemImage: "square.and.arrow.down")
                                        }

                                        Button {
                                            viewModel.exportToApplePhotosSinglePhoto(photo.url)
                                        } label: {
                                            Label("Save to Apple Photos", systemImage: "photo.on.rectangle.angled")
                                        }
                                    }

                                    if viewModel.isAirDropAvailable {
                                        Button {
                                            viewModel.exportAndAirDropSinglePhoto(photo.url)
                                        } label: {
                                            Label("Export & AirDrop…", systemImage: "antenna.radiowaves.left.and.right")
                                        }
                                    }

                                    Divider()

                                    Button {
                                        viewModel.toggleExportSelection(photo.url)
                                    } label: {
                                        Label(
                                            isChecked ? "Remove from Selection" : "Add to Selection",
                                            systemImage: isChecked ? "minus.circle" : "checkmark.circle"
                                        )
                                    }

                                    Button {
                                        viewModel.selectOnlyForExport(photo.url)
                                    } label: {
                                        Label("Select Only This Photo", systemImage: "checkmark.circle.badge.xmark")
                                    }

                                    if !viewModel.isPhotosLibrarySource {
                                        Divider()

                                        Button {
                                            viewModel.revealOriginalInFinder(photo.url)
                                        } label: {
                                            Label("Reveal Original in Finder", systemImage: "folder")
                                        }
                                    }
                                }

                                Text(photo.name)
                                    .font(.caption2)
                                    .foregroundStyle(isPreviewed ? .white : .secondary)
                                    .lineLimit(1)
                                    .frame(width: 74)
                            }
                            .id(photo.id)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .onChange(of: viewModel.selectedPhotoID) { _, newID in
                    if let newID {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            proxy.scrollTo(newID, anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(height: 132)
        .background(Color(nsColor: NSColor(calibratedWhite: 0.14, alpha: 1.0)))
    }

    // MARK: - Drag and Drop Helper

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let nsURL = item as? URL {
                url = nsURL
            } else {
                url = nil
            }
            if let url {
                Task { @MainActor in
                    viewModel.handleDroppedURLs([url])
                }
            }
        }
        return true
    }
}
