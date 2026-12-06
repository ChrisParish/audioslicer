import AppKit
import SwiftUI

struct WaveformView: NSViewRepresentable {
    @ObservedObject var model: SlicerModel

    func makeNSView(context: Context) -> WaveformNSView {
        let view = WaveformNSView()
        view.model = model
        return view
    }

    func updateNSView(_ view: WaveformNSView, context: Context) {
        view.needsDisplay = true
        view.window?.invalidateCursorRects(for: view)
    }
}

final class WaveformNSView: NSView {
    weak var model: SlicerModel?

    private let rulerHeight: CGFloat = 24
    private let tabSize = CGSize(width: 16, height: 16)
    private enum Drag { case none, playhead, marker(UUID) }
    private var drag: Drag = .none

    private let backgroundColor = NSColor(calibratedWhite: 0.11, alpha: 1)
    private let rulerColor = NSColor(calibratedWhite: 0.17, alpha: 1)
    private let waveColor = NSColor(srgbRed: 0.38, green: 0.66, blue: 1.0, alpha: 1)
    private let sectionColor = NSColor.systemGreen.withAlphaComponent(0.22)
    private let selectedSectionColor = NSColor.systemGreen.withAlphaComponent(0.38)
    private let playheadColor = NSColor.systemYellow

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        layerContentsRedrawPolicy = .duringViewResize
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Coordinates

    private var pixelsPerSecond: Double {
        guard let model, model.visibleDuration > 0 else { return 1 }
        return Double(bounds.width) / model.visibleDuration
    }

    private func x(for time: TimeInterval) -> CGFloat {
        CGFloat((time - (model?.visibleStart ?? 0)) * pixelsPerSecond)
    }

    private func time(at x: CGFloat) -> TimeInterval {
        (model?.visibleStart ?? 0) + Double(x) / pixelsPerSecond
    }

    private func marker(at point: NSPoint) -> Marker? {
        guard let model else { return nil }
        var best: (marker: Marker, distance: CGFloat)?
        for marker in model.markers {
            let mx = x(for: marker.time)
            var distance = abs(point.x - mx)
            if point.y <= rulerHeight {
                let onTab = marker.kind == .inPoint
                    ? (point.x >= mx && point.x <= mx + tabSize.width)
                    : (point.x <= mx && point.x >= mx - tabSize.width)
                if onTab { distance = 0 }
            }
            if distance <= 5, best == nil || distance < best!.distance {
                best = (marker, distance)
            }
        }
        return best?.marker
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(backgroundColor.cgColor)
        ctx.fill(bounds)
        guard let model, let waveform = model.waveform, model.visibleDuration > 0 else { return }

        let waveRect = CGRect(x: 0, y: rulerHeight, width: bounds.width, height: bounds.height - rulerHeight)
        ctx.setFillColor(rulerColor.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: bounds.width, height: rulerHeight))

        drawSections(ctx, model: model)
        drawRuler(ctx, model: model, waveRect: waveRect)
        drawWaveform(ctx, waveform: waveform, model: model, in: waveRect)
        drawMarkers(ctx, model: model)
        drawPlayhead(ctx, model: model)
    }

    private func drawSections(_ ctx: CGContext, model: SlicerModel) {
        let labelAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 11),
            .foregroundColor: NSColor.white.withAlphaComponent(0.85),
        ]
        for section in model.sections {
            let x0 = x(for: section.start), x1 = x(for: section.end)
            guard x1 >= 0, x0 <= bounds.width else { continue }
            let selected = section.id == model.selectedSectionID
            ctx.setFillColor((selected ? selectedSectionColor : sectionColor).cgColor)
            ctx.fill(CGRect(x: x0, y: 0, width: x1 - x0, height: bounds.height))
            if x1 - x0 > 24 {
                var text = String(format: "%02d", section.index)
                if !section.name.isEmpty { text += "  " + section.name }
                let label = text as NSString
                let origin = NSPoint(x: max(x0, 0) + 5, y: rulerHeight + 4)
                label.draw(with: NSRect(origin: origin, size: CGSize(width: max(0, x1 - origin.x - 4), height: 16)),
                           options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: labelAttributes)
            }
        }
    }

    private func drawRuler(_ ctx: CGContext, model: SlicerModel, waveRect: CGRect) {
        let steps: [Double] = [0.001, 0.002, 0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30,
                               60, 120, 300, 600, 900, 1800, 3600]
        let step = steps.first { $0 * pixelsPerSecond >= 80 } ?? 3600
        let decimals = step >= 1 ? 0 : step >= 0.1 ? 1 : step >= 0.01 ? 2 : 3
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor(calibratedWhite: 0.7, alpha: 1),
        ]
        let first = Int((model.visibleStart / step).rounded(.down))
        let last = Int(((model.visibleStart + model.visibleDuration) / step).rounded(.up))
        ctx.setLineWidth(1)
        for i in first...max(first, last) {
            let t = Double(i) * step
            let tx = round(x(for: t)) + 0.5
            ctx.setStrokeColor(NSColor(calibratedWhite: 0.5, alpha: 1).cgColor)
            ctx.move(to: CGPoint(x: tx, y: rulerHeight - 6))
            ctx.addLine(to: CGPoint(x: tx, y: rulerHeight))
            ctx.strokePath()
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.05).cgColor)
            ctx.move(to: CGPoint(x: tx, y: waveRect.minY))
            ctx.addLine(to: CGPoint(x: tx, y: waveRect.maxY))
            ctx.strokePath()
            (formatTime(t, decimals: decimals) as NSString).draw(at: NSPoint(x: tx + 3, y: 4), withAttributes: attributes)
        }
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.12).cgColor)
        ctx.move(to: CGPoint(x: 0, y: waveRect.midY))
        ctx.addLine(to: CGPoint(x: bounds.width, y: waveRect.midY))
        ctx.strokePath()
    }

    private func drawWaveform(_ ctx: CGContext, waveform: Waveform, model: SlicerModel, in rect: CGRect) {
        let secondsPerPixel = 1 / pixelsPerSecond
        let level = waveform.level(forSecondsPerPixel: secondsPerPixel)
        let binsPerSecond = waveform.sampleRate / Double(level.samplesPerBin)
        let binCount = level.mins.count
        let mid = rect.midY
        let halfHeight = rect.height / 2 * 0.95
        let columns = Int(bounds.width.rounded(.up))
        let gain = Float(model.gainLinear)
        let normal = CGMutablePath(), clipped = CGMutablePath()

        for px in 0..<columns {
            let t0 = model.visibleStart + Double(px) * secondsPerPixel
            var b0 = Int(t0 * binsPerSecond)
            var b1 = Int((t0 + secondsPerPixel) * binsPerSecond)
            if b1 <= b0 { b1 = b0 + 1 }
            b0 = max(0, b0)
            b1 = min(binCount, b1)
            guard b0 < b1 else { continue }
            var lo = level.mins[b0], hi = level.maxs[b0]
            for b in (b0 + 1)..<b1 {
                lo = min(lo, level.mins[b])
                hi = max(hi, level.maxs[b])
            }
            lo *= gain
            hi *= gain
            let top = mid - CGFloat(min(hi, 1)) * halfHeight
            let bottom = mid - CGFloat(max(lo, -1)) * halfHeight
            let column = CGRect(x: CGFloat(px), y: top, width: 1, height: max(1, bottom - top))
            (hi > 1 || lo < -1 ? clipped : normal).addRect(column)
        }
        ctx.setFillColor(waveColor.cgColor)
        ctx.addPath(normal)
        ctx.fillPath()
        ctx.setFillColor(NSColor.systemRed.cgColor)
        ctx.addPath(clipped)
        ctx.fillPath()
    }

    private func drawMarkers(_ ctx: CGContext, model: SlicerModel) {
        let letterAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 10),
            .foregroundColor: NSColor.white,
        ]
        for marker in model.markers {
            let mx = round(x(for: marker.time)) + 0.5
            guard mx > -tabSize.width, mx < bounds.width + tabSize.width else { continue }
            let unpaired = model.unpairedMarkerIDs.contains(marker.id)
            let selected = model.selectedMarkerID == marker.id
            let base: NSColor = marker.kind == .inPoint ? .systemGreen : .systemRed
            let color = unpaired ? base.withAlphaComponent(0.5) : base

            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(selected ? 2.5 : 1.5)
            ctx.setLineDash(phase: 0, lengths: unpaired ? [4, 3] : [])
            ctx.move(to: CGPoint(x: mx, y: 0))
            ctx.addLine(to: CGPoint(x: mx, y: bounds.height))
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])

            let tab = CGRect(x: marker.kind == .inPoint ? mx : mx - tabSize.width, y: 3,
                             width: tabSize.width, height: tabSize.height)
            ctx.setFillColor(color.cgColor)
            ctx.fill(tab)
            if selected {
                ctx.setStrokeColor(NSColor.white.cgColor)
                ctx.setLineWidth(1.5)
                ctx.stroke(tab.insetBy(dx: 0.75, dy: 0.75))
            }
            let letter = (marker.kind == .inPoint ? "I" : "O") as NSString
            let size = letter.size(withAttributes: letterAttributes)
            letter.draw(at: NSPoint(x: tab.midX - size.width / 2, y: tab.midY - size.height / 2),
                        withAttributes: letterAttributes)
        }
    }

    private func drawPlayhead(_ ctx: CGContext, model: SlicerModel) {
        let px = round(x(for: model.currentTime)) + 0.5
        guard px >= -6, px <= bounds.width + 6 else { return }
        ctx.setStrokeColor(playheadColor.cgColor)
        ctx.setLineWidth(1.5)
        ctx.move(to: CGPoint(x: px, y: rulerHeight))
        ctx.addLine(to: CGPoint(x: px, y: bounds.height))
        ctx.strokePath()
        ctx.setFillColor(playheadColor.cgColor)
        ctx.move(to: CGPoint(x: px - 6, y: rulerHeight - 9))
        ctx.addLine(to: CGPoint(x: px + 6, y: rulerHeight - 9))
        ctx.addLine(to: CGPoint(x: px, y: rulerHeight))
        ctx.closePath()
        ctx.fillPath()
    }

    // MARK: - Cursor

    override func resetCursorRects() {
        guard let model else { return }
        for marker in model.markers {
            let mx = x(for: marker.time)
            guard mx >= -4, mx <= bounds.width + 4 else { continue }
            addCursorRect(NSRect(x: mx - 4, y: 0, width: 8, height: bounds.height), cursor: .resizeLeftRight)
        }
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        guard let model, model.hasAudio else { return }
        // End any clip-name editing so keyboard shortcuts work again.
        window?.makeFirstResponder(nil)
        if event.modifierFlags.contains(.control), let menu = menu(for: event) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        if let hit = marker(at: point) {
            if event.modifierFlags.contains(.option) {
                model.removeMarker(hit.id)
                return
            }
            model.selectedMarkerID = hit.id
            model.beginMarkerDrag()
            drag = .marker(hit.id)
            return
        }
        model.selectedMarkerID = nil
        drag = .playhead
        let t = time(at: point.x)
        model.deselectSection(unlessContaining: t)
        model.scrub(to: t)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let model else { return }
        let point = convert(event.locationInWindow, from: nil)
        if point.x < 0 {
            model.pan(by: -model.visibleDuration * 0.02)
        } else if point.x > bounds.width {
            model.pan(by: model.visibleDuration * 0.02)
        }
        let t = time(at: min(max(point.x, 0), bounds.width))
        switch drag {
        case .playhead: model.scrub(to: t, audition: true)
        case .marker(let id): model.moveMarker(id, to: t)
        case .none: break
        }
    }

    override func mouseUp(with event: NSEvent) {
        if case .marker = drag { model?.endMarkerDrag() }
        drag = .none
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let model, model.hasAudio else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        let menu = NSMenu()
        if let hit = marker(at: point) {
            let title = hit.kind == .inPoint ? "Remove In Point" : "Remove Out Point"
            menu.addItem(ActionMenuItem(title: title) { model.removeMarker(hit.id) })
            return menu
        }
        let t = time(at: point.x)
        menu.addItem(ActionMenuItem(title: "Set In Point Here") { model.addMarker(.inPoint, at: t) })
        menu.addItem(ActionMenuItem(title: "Set Out Point Here") { model.addMarker(.outPoint, at: t) })
        if let section = model.sections.first(where: { t >= $0.start && t <= $0.end }) {
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem(title: "Play Section \(section.index)") { model.playSection(section) })
            menu.addItem(ActionMenuItem(title: "Remove Section \(section.index)") { model.removeSection(section) })
        }
        return menu
    }

    // MARK: - Scroll / zoom

    override func scrollWheel(with event: NSEvent) {
        guard let model, model.hasAudio else { return }
        let point = convert(event.locationInWindow, from: nil)
        let precise = event.hasPreciseScrollingDeltas
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        // Vertical scroll zooms around the pointer; horizontal scroll (or ⇧-wheel) pans.
        if abs(dy) > abs(dx) {
            let factor = exp(Double(dy) * (precise ? 0.01 : 0.1))
            model.zoom(by: factor, around: time(at: point.x))
        } else {
            let points = Double(precise ? dx : dx * 10)
            model.pan(by: -points / pixelsPerSecond)
        }
    }

    override func magnify(with event: NSEvent) {
        guard let model, model.hasAudio else { return }
        let point = convert(event.locationInWindow, from: nil)
        model.zoom(by: 1 + Double(event.magnification), around: time(at: point.x))
    }
}

private final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func fire() { handler() }
}
