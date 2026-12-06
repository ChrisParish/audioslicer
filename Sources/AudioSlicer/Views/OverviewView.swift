import AppKit
import SwiftUI

/// Whole-file overview showing the zoomed region; click or drag to move it.
struct OverviewView: NSViewRepresentable {
    @ObservedObject var model: SlicerModel

    func makeNSView(context: Context) -> OverviewNSView {
        let view = OverviewNSView()
        view.model = model
        return view
    }

    func updateNSView(_ view: OverviewNSView, context: Context) {
        view.needsDisplay = true
    }
}

final class OverviewNSView: NSView {
    weak var model: SlicerModel?
    private var grabOffset: TimeInterval = 0

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var secondsPerPoint: Double {
        guard let model, bounds.width > 0 else { return 1 }
        return model.duration / Double(bounds.width)
    }

    private func x(for time: TimeInterval) -> CGFloat { CGFloat(time / secondsPerPoint) }
    private func time(at x: CGFloat) -> TimeInterval { Double(x) * secondsPerPoint }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor(calibratedWhite: 0.08, alpha: 1).cgColor)
        ctx.fill(bounds)
        guard let model, let waveform = model.waveform, model.duration > 0 else { return }

        for section in model.sections {
            let alpha = section.id == model.selectedSectionID ? 0.45 : 0.28
            ctx.setFillColor(NSColor.systemGreen.withAlphaComponent(alpha).cgColor)
            ctx.fill(CGRect(x: x(for: section.start), y: 0,
                            width: max(1, x(for: section.end) - x(for: section.start)), height: bounds.height))
        }

        let level = waveform.level(forSecondsPerPixel: secondsPerPoint)
        let binsPerSecond = waveform.sampleRate / Double(level.samplesPerBin)
        let mid = bounds.midY, half = bounds.height / 2 * 0.9
        let gain = Float(model.gainLinear)
        ctx.setFillColor(NSColor(srgbRed: 0.38, green: 0.66, blue: 1.0, alpha: 0.75).cgColor)
        for px in 0..<Int(bounds.width.rounded(.up)) {
            let b0 = max(0, Int(time(at: CGFloat(px)) * binsPerSecond))
            let b1 = min(level.mins.count, max(b0 + 1, Int(time(at: CGFloat(px + 1)) * binsPerSecond)))
            guard b0 < b1 else { continue }
            let lo = level.mins[b0..<b1].min()! * gain, hi = level.maxs[b0..<b1].max()! * gain
            let top = mid - CGFloat(min(hi, 1)) * half
            let bottom = mid - CGFloat(max(lo, -1)) * half
            ctx.addRect(CGRect(x: CGFloat(px), y: top, width: 1, height: max(1, bottom - top)))
        }
        ctx.fillPath()

        if model.visibleDuration < model.duration {
            let view = CGRect(x: x(for: model.visibleStart), y: 0.5,
                              width: max(3, x(for: model.visibleDuration)), height: bounds.height - 1)
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.12).cgColor)
            ctx.fill(view)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.8).cgColor)
            ctx.setLineWidth(1)
            ctx.stroke(view.insetBy(dx: 0.5, dy: 0.5))
        }

        let px = round(x(for: model.currentTime)) + 0.5
        ctx.setStrokeColor(NSColor.systemYellow.cgColor)
        ctx.move(to: CGPoint(x: px, y: 0))
        ctx.addLine(to: CGPoint(x: px, y: bounds.height))
        ctx.strokePath()
    }

    override func mouseDown(with event: NSEvent) {
        guard let model, model.hasAudio else { return }
        let t = time(at: convert(event.locationInWindow, from: nil).x)
        let inside = t >= model.visibleStart && t <= model.visibleStart + model.visibleDuration
        grabOffset = inside ? t - model.visibleStart : model.visibleDuration / 2
        model.setVisibleStart(t - grabOffset)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let model else { return }
        model.setVisibleStart(time(at: convert(event.locationInWindow, from: nil).x) - grabOffset)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let model, model.hasAudio else { return }
        let factor = exp(Double(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1))
        model.zoom(by: factor)
    }
}
