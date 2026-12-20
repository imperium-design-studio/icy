//
//  OverlayPanel.swift
//  Icy
//

import AppKit
import IcyCore

/// A click-through panel over one screen's menu bar that draws the tint,
/// border, shadow and shape (AP-01 to AP-06). The real menu bar is never
/// changed.
@MainActor
final class OverlayPanel: NSPanel {
    let displayID: CGDirectDisplayID
    private let overlayView = OverlayView()

    /// Extra height below the menu bar for the shadow.
    static let shadowAllowance: CGFloat = 8

    init(screen: NSScreen) {
        displayID = screen.displayID
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenNone, .ignoresCycle, .stationary]
        contentView = overlayView
        setAccessibilityElement(false)
    }

    /// Updates the frame and drawing parameters.
    func update(screen: NSScreen, model: OverlayView.Model) {
        let menuBar = screen.menuBarFrame
        let frame = CGRect(
            x: menuBar.minX,
            y: menuBar.minY - Self.shadowAllowance,
            width: menuBar.width,
            height: menuBar.height + Self.shadowAllowance
        )
        if self.frame != frame {
            setFrame(frame, display: false)
        }
        overlayView.model = model
    }
}

/// Draws the appearance.
final class OverlayView: NSView {
    struct Model: Equatable {
        var configuration: AppearanceConfiguration
        var style: AppearanceStyle
        /// App menus, in view coordinates, for the split shape.
        var applicationMenuFrame: CGRect?
        /// Leftmost to rightmost visible item, in view coordinates.
        var itemsFrame: CGRect?
        var hasNotch: Bool
    }

    var model: Model? {
        didSet { if model != oldValue { needsDisplay = true } }
    }

    override var isFlipped: Bool { false }

    /// The menu bar area within the view (above the shadow allowance).
    private var barRect: CGRect {
        CGRect(x: 0, y: OverlayPanel.shadowAllowance, width: bounds.width, height: bounds.height - OverlayPanel.shadowAllowance)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let model, model.configuration.drawsAnything else { return }
        let style = model.style
        let path = shapePath(model)

        NSGraphicsContext.saveGraphicsState()
        if style.hasShadow {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
            shadow.shadowOffset = CGSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 5
            shadow.set()
            // The shadow needs an opaque-enough fill to cast from; clip it
            // to outside the shape so it doesn't darken the bar itself.
            let outside = NSBezierPath(rect: bounds)
            outside.append(path.reversed)
            outside.addClip()
            NSColor.black.withAlphaComponent(0.01).setFill()
            path.fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        switch style.tintKind {
        case .none:
            break
        case .solid:
            style.tintColor.nsColor.setFill()
            path.fill()
        case .gradient:
            style.tintGradient.nsGradient?.draw(in: path, angle: 0)
        }

        if style.hasBorder {
            NSGraphicsContext.saveGraphicsState()
            style.borderColor.nsColor.setStroke()
            if model.configuration.shapeKind == .none {
                // Without a shape, the border is a line along the bottom.
                let line = NSBezierPath()
                let y = barRect.minY + style.borderWidth / 2
                line.move(to: CGPoint(x: barRect.minX, y: y))
                line.line(to: CGPoint(x: barRect.maxX, y: y))
                line.lineWidth = style.borderWidth
                line.stroke()
            } else {
                path.addClip()
                path.lineWidth = style.borderWidth * 2 // half is clipped away: an inside stroke
                path.stroke()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func shapePath(_ model: Model) -> NSBezierPath {
        let bar = barRect
        let configuration = model.configuration
        let inset = configuration.isInset && model.hasNotch
        let vertical: CGFloat = inset ? 2 : 0
        let horizontal: CGFloat = inset ? 6 : 0

        switch configuration.shapeKind {
        case .none:
            return NSBezierPath(rect: bar)
        case .full:
            let minX = (model.applicationMenuFrame?.minX ?? bar.minX) - 6
            let maxX = (model.itemsFrame?.maxX ?? bar.maxX) + 6
            let rect = CGRect(x: max(bar.minX + horizontal, minX), y: bar.minY + vertical,
                              width: 0, height: bar.height - vertical * 2)
                .with(maxX: min(bar.maxX - horizontal, maxX))
            return capsule(rect, caps: configuration.fullShape)
        case .split:
            let path = NSBezierPath()
            if let menus = model.applicationMenuFrame {
                let rect = CGRect(x: max(bar.minX + horizontal, menus.minX - 8), y: bar.minY + vertical,
                                  width: 0, height: bar.height - vertical * 2)
                    .with(maxX: menus.maxX + 8)
                path.append(capsule(rect, caps: configuration.splitLeading))
            }
            if let items = model.itemsFrame {
                let rect = CGRect(x: items.minX - 6, y: bar.minY + vertical, width: 0, height: bar.height - vertical * 2)
                    .with(maxX: min(bar.maxX - horizontal, items.maxX + 6))
                path.append(capsule(rect, caps: configuration.splitTrailing))
            }
            return path
        }
    }

    /// A bar with square or round ends.
    private func capsule(_ rect: CGRect, caps: EndCaps) -> NSBezierPath {
        guard rect.width > 0, rect.height > 0 else { return NSBezierPath() }
        let radius = rect.height / 2
        let path = NSBezierPath()
        let leadingRound = caps.leading == .round
        let trailingRound = caps.trailing == .round

        path.move(to: CGPoint(x: rect.minX + (leadingRound ? radius : 0), y: rect.minY))
        if trailingRound {
            path.line(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
            path.appendArc(withCenter: CGPoint(x: rect.maxX - radius, y: rect.midY), radius: radius, startAngle: 270, endAngle: 90)
        } else {
            path.line(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.line(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
        if leadingRound {
            path.line(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
            path.appendArc(withCenter: CGPoint(x: rect.minX + radius, y: rect.midY), radius: radius, startAngle: 90, endAngle: 270)
        } else {
            path.line(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.line(to: CGPoint(x: rect.minX, y: rect.minY))
        }
        path.close()
        return path
    }
}

private extension CGRect {
    /// The same rect with its right edge moved to `maxX`.
    func with(maxX: CGFloat) -> CGRect {
        CGRect(x: minX, y: minY, width: Swift.max(0, maxX - minX), height: height)
    }
}
