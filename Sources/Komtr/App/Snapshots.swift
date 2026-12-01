import AppKit
import SwiftUI

enum Snapshots {
    static func run(window: NSWindow, into dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        L10n.set("en")
        NSApp.appearance = NSAppearance(named: .aqua)
        AppSettings.shared.sidebarVisible = true
        if let screen = window.screen ?? NSScreen.main {
            let f = NSRect(x: screen.visibleFrame.midX - 670, y: screen.visibleFrame.midY - 440, width: 1340, height: 880)
            window.setFrame(f, display: true)
        }
        let shots: [(Page, String, Bool)] = [
            (.overview, "overview", false), (.cpu, "cpu", false), (.memory, "memory", false),
            (.processes, "processes", false), (.apps, "apps", false), (.cleanup, "cleanup", false),
            (.storage, "storage-map", false), (.settings, "settings", false), (.overview, "overview-dark", true),
        ]
        Task { @MainActor in
            StorageModel.shared.scan()
            CleanupModel.shared.scan()
            AppsModel.shared.loadAll()
            try? await Task.sleep(for: .seconds(75))
            for (page, name, dark) in shots {
                NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                Router.shared.page = page
                if page == .storage {
                    var waited = 0
                    while StorageModel.shared.root == nil && waited < 240 {
                        try? await Task.sleep(for: .seconds(1)); waited += 1
                    }
                    try? await Task.sleep(for: .seconds(4))
                } else if page == .apps || page == .cleanup {
                    try? await Task.sleep(for: .seconds(4))
                } else {
                    try? await Task.sleep(for: .seconds(3))
                }
                capture(window, to: "\(dir)/\(name).png")
            }
            NSApp.terminate(nil)
        }
    }

    private static func capture(_ window: NSWindow, to path: String) {
        guard let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber),
                                               [.boundsIgnoreFraming, .bestResolution]) else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
