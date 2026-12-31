#if DEBUG
import AppKit
import Foundation

/// Off-screen smoke test. Invoked before creating the hardware controller. No user settings are saved.
@MainActor
enum StudioSettingsPreview {
    static func capture(_ alert: NSAlert, name: String) -> Bool {
        guard let directory = ProcessInfo.processInfo.environment["LOGOSTUDIO_SETTINGS_PREVIEW"] else { return false }
        let root = URL(fileURLWithPath: directory, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            alert.layout()
            let window = alert.window
            guard let view = window.contentView else { fatalError("Missing content view: \(name)") }
            view.layoutSubtreeIfNeeded()
            let rect = view.bounds
            guard rect.width > 100, rect.height > 100,
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: rect) else { fatalError("Invalid settings layout: \(name)") }
            view.cacheDisplay(in: rect, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Cannot render \(name)") }
            try png.write(to: root.appendingPathComponent(name + ".png"))
            print("Rendered \(name): \(rect.width)x\(rect.height) pt")
        } catch { fatalError("Cannot render settings: \(error)") }
        return true
    }
}
#endif
