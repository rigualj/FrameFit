import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct FrameFitApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    private let viewModel = AppViewModel()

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

                Divider()

                Button("Export All Photos") {
                    viewModel.startExport()
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(viewModel.photos.isEmpty || viewModel.isExporting)

                Button(viewModel.selectedExportCount > 0 ? "Export Selected Photos" : "Export Current Photo") {
                    viewModel.exportSelectedOrCurrent()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(viewModel.photos.isEmpty || viewModel.isExporting)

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
                .disabled(viewModel.outputFolderURL == nil)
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
