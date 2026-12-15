import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (@MainActor () -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            onTerminate?()
        }
    }
}

@main
struct FrameFitApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    private let viewModel = AppViewModel()

    init() {
        let vm = viewModel
        appDelegate.onTerminate = {
            vm.cleanupTemporaryDirectories()
        }
    }

    var body: some Scene {
        WindowGroup("FrameFit") {
            ContentView(viewModel: viewModel)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Photo Folder…") {
                    viewModel.openFolderPicker()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Open from Apple Photos…") {
                    viewModel.openPhotosPicker(append: false)
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Divider()

                Button(viewModel.isPhotosLibrarySource ? "Save All to Apple Photos" : "Export All Photos") {
                    viewModel.startExport()
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(viewModel.photos.isEmpty || viewModel.isExporting)

                Button(
                    viewModel.isPhotosLibrarySource
                        ? (viewModel.selectedExportCount > 0 ? "Save Selected to Apple Photos" : "Save Current to Apple Photos")
                        : (viewModel.selectedExportCount > 0 ? "Export Selected Photos" : "Export Current Photo")
                ) {
                    viewModel.exportSelectedOrCurrent()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(viewModel.photos.isEmpty || viewModel.isExporting)

                if viewModel.isPhotosLibrarySource {
                    Button("Export to Folder…") {
                        viewModel.exportToChosenFolder()
                    }
                    .keyboardShortcut("e", modifiers: [.command, .control])
                    .disabled(viewModel.photos.isEmpty || viewModel.isExporting)
                } else {
                    Button(viewModel.selectedExportCount > 0 ? "Save Selected to Apple Photos" : "Save Current to Apple Photos") {
                        viewModel.exportToApplePhotosSelectedOrCurrent()
                    }
                    .keyboardShortcut("e", modifiers: [.command, .control])
                    .disabled(viewModel.photos.isEmpty || viewModel.isExporting)
                }

                if viewModel.isAirDropAvailable {
                    Button(viewModel.selectedExportCount > 0 ? "Export & AirDrop Selected…" : "Export & AirDrop Current…") {
                        viewModel.exportAndAirDropSelectedOrCurrent()
                    }
                    .keyboardShortcut("e", modifiers: [.command, .option])
                    .disabled(viewModel.photos.isEmpty || viewModel.isExporting)
                }

                Button("Reveal Output in Finder") {
                    viewModel.revealOutputInFinder()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(viewModel.outputFolderURL == nil && viewModel.lastMultiSummary == nil)
            }

            CommandMenu("Navigate") {
                Button("Previous Photo") {
                    viewModel.selectPreviousPhoto()
                }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(viewModel.photos.isEmpty)

                Button("Next Photo") {
                    viewModel.selectNextPhoto()
                }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(viewModel.photos.isEmpty)

                Divider()

                Button("Select All Photos") {
                    viewModel.selectAllForExport()
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(viewModel.photos.isEmpty)

                Button("Clear Selection") {
                    viewModel.clearExportSelection()
                }
                .disabled(viewModel.selectedExportCount == 0)
            }
        }
    }
}
