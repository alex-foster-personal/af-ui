import AppKit
import SwiftUI

/// Photographs the app's own views, so a developer or a coding agent can look at what was built.
/// It draws the view itself, so it needs no Screen Recording permission and works with the window
/// in the background.
@MainActor
public enum Snapshot {
    public struct Failure: Error, CustomStringConvertible {
        public let description: String
    }

    /// PNG data for an AppKit view at its current size.
    public static func png(of view: NSView) throws -> Data {
        view.layoutSubtreeIfNeeded()
        guard view.bounds.width > 0, view.bounds.height > 0,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw Failure(description: "view has no drawable area (\(view.bounds))")
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw Failure(description: "could not encode PNG")
        }
        return data
    }

    /// A convenient screenshot size, in points.
    public static let standardSize = CGSize(width: 1280, height: 800)

    /// Writes a window to `url` as PNG, title bar and toolbar included.
    public static func write(window: NSWindow, to url: URL) throws {
        guard let content = window.contentView else { throw Failure(description: "window has no content view") }
        let view = content.superview ?? content
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png(of: view).write(to: url)
    }

    /// Renders a SwiftUI view off screen at `size` and returns PNG data. For static views;
    /// a view that loads data needs a live window and `write(window:to:)`.
    public static func png<V: View>(of view: V, size: CGSize) throws -> Data {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        return try png(of: host)
    }

    /// The colour at a point of PNG data, as 0xRRGGBB. `fx` and `fy` are fractions of the
    /// width and height (0 to 1), so a caller need not know the backing scale. For tests.
    public static func pixel(_ data: Data, fx: Double, fy: Double) -> UInt32? {
        guard let rep = NSBitmapImageRep(data: data) else { return nil }
        let x = min(rep.pixelsWide - 1, Int(Double(rep.pixelsWide) * fx))
        let y = min(rep.pixelsHigh - 1, Int(Double(rep.pixelsHigh) * fy))
        guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return nil }
        let r = UInt32((c.redComponent * 255).rounded()), g = UInt32((c.greenComponent * 255).rounded())
        let b = UInt32((c.blueComponent * 255).rounded())
        return r << 16 | g << 8 | b
    }
}
