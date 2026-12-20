//
//  ScreenCapture.swift
//  Icy
//

import AppKit
import ScreenCaptureKit

/// Captures images of windows, preferring ScreenCaptureKit.
///
/// ScreenCaptureKit is tried first. Through macOS 26 it couldn't capture
/// status item windows that are off screen (items in a collapsed hidden
/// section), so the deprecated CGWindowList path stays as a fallback.
/// It is looked up at runtime because the SDK marks it unavailable.
enum ScreenCapture {
    /// Whether Screen Recording access has been granted. Never prompts.
    static var hasPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Shows the system prompt (once per install) and adds Icy to the
    /// Screen Recording list in System Settings.
    static func requestPermission() {
        _ = CGRequestScreenCaptureAccess()
    }

    // MARK: CGWindowList fallback

    private typealias CreateImageFromArray = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?

    private static let createImageFromArray: CreateImageFromArray? = {
        guard let handle = dlopen(nil, RTLD_NOW),
              let symbol = dlsym(handle, "CGWindowListCreateImageFromArray")
        else {
            return nil
        }
        return unsafeBitCast(symbol, to: CreateImageFromArray.self)
    }()

    /// Composites the given windows. Pass `.null` bounds for the minimum
    /// rectangle enclosing them.
    static func legacyCapture(
        windows: [CGWindowID],
        bounds: CGRect = .null,
        option: CGWindowImageOption = [.boundsIgnoreFraming, .bestResolution]
    ) -> CGImage? {
        guard let createImageFromArray, let array = WindowInfo.windowArray(windows) else {
            return nil
        }
        guard let image = createImageFromArray(bounds, array, option.rawValue)?.takeRetainedValue(),
              image.width > 1, image.height > 1
        else {
            return nil
        }
        return image
    }

    // MARK: ScreenCaptureKit

    /// Captures one window with ScreenCaptureKit.
    static func capture(window windowID: CGWindowID, scale: CGFloat) async -> CGImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let window = content.windows.first(where: { $0.windowID == windowID }) else {
                return nil
            }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let configuration = SCStreamConfiguration()
            configuration.width = max(1, Int(window.frame.width * scale))
            configuration.height = max(1, Int(window.frame.height * scale))
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            configuration.capturesAudio = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            return image.isMostlyTransparent ? nil : image
        } catch {
            return nil
        }
    }

    /// Captures several windows, fetching the shareable content once and
    /// falling back to CGWindowList per window.
    static func captureAll(windows windowIDs: [CGWindowID], scale: CGFloat) async -> [CGWindowID: CGImage] {
        var result = [CGWindowID: CGImage]()
        let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let byID = Dictionary(
            (content?.windows ?? []).map { ($0.windowID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for windowID in windowIDs {
            if let window = byID[windowID] {
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let configuration = SCStreamConfiguration()
                configuration.width = max(1, Int(window.frame.width * scale))
                configuration.height = max(1, Int(window.frame.height * scale))
                configuration.showsCursor = false
                configuration.ignoreShadowsSingleWindow = true
                if let image = try? await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: configuration
                ), !image.isMostlyTransparent {
                    result[windowID] = image
                    continue
                }
            }
            if let image = legacyCapture(windows: [windowID]) {
                result[windowID] = image
            }
        }
        return result
    }

    /// Captures one window, falling back to CGWindowList.
    static func bestCapture(window windowID: CGWindowID, scale: CGFloat) async -> CGImage? {
        if let image = await capture(window: windowID, scale: scale) {
            return image
        }
        return legacyCapture(windows: [windowID])
    }
}

extension CGImage {
    /// Whether nearly every pixel is transparent, which is what capturing
    /// an off-screen window returns when it fails quietly.
    var isMostlyTransparent: Bool {
        guard let averageAlpha = averageColor()?.alpha else { return true }
        return averageAlpha < 0.01
    }

    /// The average color of the image, computed by drawing it into a
    /// single pixel.
    func averageColor(ignoringAlpha: Bool = false) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat)? {
        var pixel = [UInt8](repeating: 0, count: 4)
        let alphaInfo: CGImageAlphaInfo = ignoringAlpha ? .noneSkipLast : .premultipliedLast
        guard let context = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: alphaInfo.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .medium
        context.draw(self, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let alpha = ignoringAlpha ? 255 : CGFloat(pixel[3])
        guard alpha > 0 else { return (0, 0, 0, 0) }
        // Un-premultiply.
        let scale = ignoringAlpha ? 1 : 255 / alpha
        return (
            CGFloat(pixel[0]) * scale / 255,
            CGFloat(pixel[1]) * scale / 255,
            CGFloat(pixel[2]) * scale / 255,
            alpha / 255
        )
    }
}
