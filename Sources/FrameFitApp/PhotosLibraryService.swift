import AppKit
import CoreTransferable
import Foundation
import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum PhotosLibraryError: LocalizedError {
    case permissionDenied
    case noFilesToSave
    case importFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Apple Photos access was denied. Enable FrameFit in System Settings → Privacy & Security → Photos."
        case .noFilesToSave:
            return "No exported image files were found to save to Apple Photos."
        case .importFailed(let reason):
            return "Could not import from Apple Photos: \(reason)"
        }
    }
}

struct PhotosSaveResult: Sendable {
    let savedCount: Int
    let albumName: String
}

/// Transfers an image picked from Apple Photos directly as a file on disk,
/// preserving full original resolution, color profile, and camera EXIF metadata.
struct StagedPhotoTransfer: Transferable, Sendable {
    let fileURL: URL
    let suggestedFilename: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let tempRoot = FileManager.default.temporaryDirectory
                .appendingPathComponent("FrameFit-PhotosTransfer", isDirectory: true)
            try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

            let ext = received.file.pathExtension.isEmpty ? "jpg" : received.file.pathExtension
            let dest = tempRoot.appendingPathComponent("\(UUID().uuidString).\(ext)", isDirectory: false)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return StagedPhotoTransfer(
                fileURL: dest,
                suggestedFilename: received.file.lastPathComponent
            )
        }
    }
}

enum PhotosLibraryService {
    static let defaultAlbumName = "FrameFit"

    static func sanitizedAlbumName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultAlbumName : trimmed
    }

    /// Creates a clean temporary session folder for images staged from Apple Photos.
    static func createSessionDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameFit-PhotosSession-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Stages a single `PhotosPickerItem` into `sessionDirectory` with a clean, unique filename,
    /// preserving original EXIF and image data.
    static func stagePickedItem(
        _ item: PhotosPickerItem,
        into sessionDirectory: URL,
        sequenceNumber: Int,
        usedNames: inout Set<String>
    ) async throws -> URL? {
        // Prefer direct FileRepresentation to avoid extra memory copies & preserve filename/EXIF
        if let transferred = try? await item.loadTransferable(type: StagedPhotoTransfer.self) {
            let ext = resolvedExtension(
                fileExtension: transferred.fileURL.pathExtension,
                fallbackData: nil,
                fileURL: transferred.fileURL
            )
            let finalName = makeCleanFilename(
                suggested: transferred.suggestedFilename,
                ext: ext,
                sequenceNumber: sequenceNumber,
                usedNames: &usedNames
            )
            let destURL = sessionDirectory.appendingPathComponent(finalName, isDirectory: false)
            try? FileManager.default.removeItem(at: destURL)
            try FileManager.default.moveItem(at: transferred.fileURL, to: destURL)
            return destURL
        }

        // Fallback: load raw image Data (handles iCloud / Live Photo / virtual asset representations)
        if let data = try await item.loadTransferable(type: Data.self) {
            let ext = resolvedExtension(fileExtension: nil, fallbackData: data, fileURL: nil)
            let finalName = makeCleanFilename(
                suggested: nil,
                ext: ext,
                sequenceNumber: sequenceNumber,
                usedNames: &usedNames
            )
            let destURL = sessionDirectory.appendingPathComponent(finalName, isDirectory: false)
            try data.write(to: destURL, options: .atomic)
            return destURL
        }

        return nil
    }

    /// Saves exported image files into Apple Photos and groups them into `albumName`
    /// (creating the album if it doesn't exist yet), preserving exact slide/batch order.
    static func saveImages(
        _ fileURLs: [URL],
        toAlbum rawAlbumName: String
    ) async throws -> PhotosSaveResult {
        let existingURLs = fileURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existingURLs.isEmpty else {
            throw PhotosLibraryError.noFilesToSave
        }

        let currentStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let finalStatus: PHAuthorizationStatus
        if currentStatus == .notDetermined {
            finalStatus = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        } else {
            finalStatus = currentStatus
        }

        guard finalStatus == .authorized || finalStatus == .limited else {
            throw PhotosLibraryError.permissionDenied
        }

        let albumName = sanitizedAlbumName(rawAlbumName)
        let baseDate = Date()

        try await PHPhotoLibrary.shared().performChanges {
            var placeholders: [PHObjectPlaceholder] = []
            placeholders.reserveCapacity(existingURLs.count)

            for (index, url) in existingURLs.enumerated() {
                guard let assetRequest = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url) else {
                    continue
                }
                // Sequential timestamps keep 2/3-slide carousels (_01, _02, _03) in exact swipe order
                // across both Recents and the FrameFit album (including iCloud sync to iPhone).
                assetRequest.creationDate = baseDate.addingTimeInterval(TimeInterval(index))
                if let placeholder = assetRequest.placeholderForCreatedAsset {
                    placeholders.append(placeholder)
                }
            }

            guard !placeholders.isEmpty else { return }

            let fetchOptions = PHFetchOptions()
            fetchOptions.predicate = NSPredicate(format: "title = %@", albumName)
            let existingCollection = PHAssetCollection
                .fetchAssetCollections(with: .album, subtype: .albumRegular, options: fetchOptions)
                .firstObject

            if let existingCollection,
               let albumRequest = PHAssetCollectionChangeRequest(for: existingCollection) {
                albumRequest.addAssets(placeholders as NSArray)
            } else {
                let createAlbumRequest = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
                createAlbumRequest.addAssets(placeholders as NSArray)
            }
        }

        return PhotosSaveResult(savedCount: existingURLs.count, albumName: albumName)
    }

    @MainActor
    static func openPhotosApp() {
        let photosAppURL = URL(fileURLWithPath: "/System/Applications/Photos.app")
        if FileManager.default.fileExists(atPath: photosAppURL.path) {
            NSWorkspace.shared.openApplication(
                at: photosAppURL,
                configuration: NSWorkspace.OpenConfiguration()
            )
        } else if let fallbackURL = URL(string: "photos://") {
            NSWorkspace.shared.open(fallbackURL)
        }
    }

    @MainActor
    static func openPhotosPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Filename & Type Helpers

    private static func resolvedExtension(
        fileExtension: String?,
        fallbackData: Data?,
        fileURL: URL?
    ) -> String {
        if let ext = fileExtension?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !ext.isEmpty {
            return ext
        }

        let utiString: String?
        if let fileURL, let src = CGImageSourceCreateWithURL(fileURL as CFURL, nil) {
            utiString = CGImageSourceGetType(src) as String?
        } else if let fallbackData, let src = CGImageSourceCreateWithData(fallbackData as CFData, nil) {
            utiString = CGImageSourceGetType(src) as String?
        } else {
            utiString = nil
        }

        if let utiString, let utType = UTType(utiString), let preferred = utType.preferredFilenameExtension {
            return preferred.lowercased()
        }
        return "jpg"
    }

    private static func makeCleanFilename(
        suggested: String?,
        ext: String,
        sequenceNumber: Int,
        usedNames: inout Set<String>
    ) -> String {
        let baseStem: String
        if let suggested {
            let candidate = URL(fileURLWithPath: suggested)
                .deletingPathExtension()
                .lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // Replace raw UUID or Apple Photos derivative temp filenames (e.g. "<UUID>_1_105_c") with clean sequential names
            let startsWithUUID = candidate.count >= 36 && UUID(uuidString: String(candidate.prefix(36))) != nil
            if !candidate.isEmpty && !startsWithUUID {
                baseStem = candidate
                    .replacingOccurrences(of: "/", with: "-")
                    .replacingOccurrences(of: ":", with: "-")
            } else {
                baseStem = String(format: "Photo_%02d", sequenceNumber)
            }
        } else {
            baseStem = String(format: "Photo_%02d", sequenceNumber)
        }

        var candidateName = "\(baseStem).\(ext)"
        var suffix = 2
        while usedNames.contains(candidateName.lowercased()) {
            candidateName = "\(baseStem)_\(suffix).\(ext)"
            suffix += 1
        }
        usedNames.insert(candidateName.lowercased())
        return candidateName
    }
}
