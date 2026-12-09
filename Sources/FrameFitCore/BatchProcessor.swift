import Foundation

public final class BatchProcessor: Sendable {
    public let imageProcessor: ImageProcessor

    public init(imageProcessor: ImageProcessor = ImageProcessor()) {
        self.imageProcessor = imageProcessor
    }

    public static let jpegExtensions: Set<String> = ["jpg", "jpeg"]
    public static let extendedImageExtensions: Set<String> = ["jpg", "jpeg", "png", "tif", "tiff", "heic"]

    /// Discovers top-level image files in `folderURL`, sorted naturally like Finder.
    public func discoverImages(in folderURL: URL, includeAllImageFormats: Bool = false) throws -> [URL] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folderURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw FrameFitError.inputFolderNotFound(folderURL)
        }

        let allowed = includeAllImageFormats ? Self.extendedImageExtensions : Self.jpegExtensions
        let entries = try FileManager.default.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        )

        return entries
            .filter { url in
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                guard values?.isRegularFile == true else { return false }
                return allowed.contains(url.pathExtension.lowercased())
            }
            .sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
    }

    /// Resolves a sanitized subfolder URL inside `inputFolder`.
    public func outputFolderURL(for inputFolder: URL, subfolderName: String) -> URL {
        let sanitized = subfolderName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let finalName = sanitized.isEmpty ? "instagram" : sanitized
        return inputFolder.appendingPathComponent(finalName, isDirectory: true)
    }

    /// Computes the output URL inside the target subfolder for a given source image and output format.
    public func outputFileURL(
        for sourceURL: URL,
        in outputFolder: URL,
        format: OutputFormat = .jpegFullChroma
    ) -> URL {
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        return outputFolder.appendingPathComponent("\(baseName).\(format.fileExtension)", isDirectory: false)
    }

    /// Processes all discovered images (or a specific `onlyFiles` subset) in `inputFolder`
    /// into `<inputFolder>/<subfolderName>/`.
    public func processFolder(
        at inputFolder: URL,
        config: ExportConfig,
        onlyFiles: [URL]? = nil,
        perFileCropPan: [URL: CropPanOffset] = [:],
        maxConcurrency: Int? = nil,
        onProgress: (@Sendable (BatchProgress) -> Void)? = nil
    ) async throws -> BatchSummary {
        let startTime = CFAbsoluteTimeGetCurrent()
        let files: [URL]
        if let onlyFiles {
            files = onlyFiles
        } else {
            files = try discoverImages(
                in: inputFolder,
                includeAllImageFormats: config.includeAllImageFormats
            )
        }
        guard !files.isEmpty else {
            throw FrameFitError.noMatchingImagesFound(inputFolder)
        }

        let outputFolder = outputFolderURL(for: inputFolder, subfolderName: config.subfolderName)
        try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)

        let workerLimit = max(1, min(maxConcurrency ?? ProcessInfo.processInfo.activeProcessorCount, 6))
        let total = files.count

        enum SingleOutcome: Sendable {
            case success(ImageProcessResult)
            case failure(ImageProcessFailure)
        }

        var results: [ImageProcessResult] = []
        var failures: [ImageProcessFailure] = []
        results.reserveCapacity(total)

        let processor = self.imageProcessor

        try await withThrowingTaskGroup(of: SingleOutcome.self) { group in
            var nextIndex = 0
            var completed = 0

            func enqueueNext() {
                guard nextIndex < total else { return }
                let sourceURL = files[nextIndex]
                let destURL = outputFileURL(for: sourceURL, in: outputFolder, format: config.outputFormat)
                var fileConfig = config
                if let customPan = perFileCropPan[sourceURL] {
                    fileConfig.carouselSplit.cropPan = customPan
                }
                let finalConfig = fileConfig
                nextIndex += 1

                group.addTask {
                    try Task.checkCancellation()
                    do {
                        let res = try processor.processFile(at: sourceURL, to: destURL, config: finalConfig)
                        return .success(res)
                    } catch {
                        return .failure(ImageProcessFailure(
                            sourceURL: sourceURL,
                            errorDescription: error.localizedDescription
                        ))
                    }
                }
            }

            for _ in 0..<min(workerLimit, total) {
                enqueueNext()
            }

            while let outcome = try await group.next() {
                completed += 1
                switch outcome {
                case .success(let res):
                    results.append(res)
                    onProgress?(BatchProgress(
                        completed: completed,
                        total: total,
                        currentFileName: res.sourceURL.lastPathComponent,
                        latestResult: res,
                        latestFailure: nil
                    ))
                case .failure(let fail):
                    failures.append(fail)
                    onProgress?(BatchProgress(
                        completed: completed,
                        total: total,
                        currentFileName: fail.sourceURL.lastPathComponent,
                        latestResult: nil,
                        latestFailure: fail
                    ))
                }
                enqueueNext()
            }
        }

        results.sort {
            $0.sourceURL.lastPathComponent.localizedStandardCompare($1.sourceURL.lastPathComponent) == .orderedAscending
        }

        return BatchSummary(
            inputFolder: inputFolder,
            outputFolder: outputFolder,
            results: results,
            failures: failures,
            totalDurationSeconds: CFAbsoluteTimeGetCurrent() - startTime
        )
    }

    /// Exports `inputFolder` (or a specific `onlyFiles` subset) across multiple platform targets,
    /// writing each target into its own subfolder and emitting unified progress.
    public func processFolderMultiTarget(
        at inputFolder: URL,
        targets: [MultiTargetSpec],
        onlyFiles: [URL]? = nil,
        perFileCropPan: [URL: CropPanOffset] = [:],
        maxConcurrency: Int? = nil,
        onProgress: (@Sendable (MultiBatchProgress) -> Void)? = nil
    ) async throws -> MultiBatchSummary {
        let startTime = CFAbsoluteTimeGetCurrent()
        guard let firstTarget = targets.first else {
            throw FrameFitError.inputFolderNotFound(inputFolder)
        }

        let files: [URL]
        if let onlyFiles {
            files = onlyFiles
        } else {
            files = try discoverImages(
                in: inputFolder,
                includeAllImageFormats: firstTarget.config.includeAllImageFormats
            )
        }
        guard !files.isEmpty else {
            throw FrameFitError.noMatchingImagesFound(inputFolder)
        }

        let totalSteps = files.count * targets.count
        var targetResults: [MultiBatchSummary.TargetResult] = []
        targetResults.reserveCapacity(targets.count)

        for (targetIndex, spec) in targets.enumerated() {
            try Task.checkCancellation()
            let baseCompleted = targetIndex * files.count
            let targetName = spec.preset.name

            let summary = try await processFolder(
                at: inputFolder,
                config: spec.config,
                onlyFiles: files,
                perFileCropPan: perFileCropPan,
                maxConcurrency: maxConcurrency
            ) { progress in
                onProgress?(MultiBatchProgress(
                    completed: baseCompleted + progress.completed,
                    total: totalSteps,
                    currentTargetName: targetName,
                    currentFileName: progress.currentFileName
                ))
            }
            targetResults.append(MultiBatchSummary.TargetResult(preset: spec.preset, summary: summary))
        }

        return MultiBatchSummary(
            inputFolder: inputFolder,
            targets: targetResults,
            totalDurationSeconds: CFAbsoluteTimeGetCurrent() - startTime
        )
    }
}
