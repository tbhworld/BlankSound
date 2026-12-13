import SwiftUI
import AppKit

// NSSlider retains the platform's keyboard and accessibility actions.
// Ambient changes are sent once on release. Band edits stay in the local draft.
struct PorcelainSlider: NSViewRepresentable {
    let name:String
    let range:ClosedRange<Int>
    let value:Int
    var resettable = false
    var change:(Int)->Void
    var commit:(()->Void)? = nil
    @Environment(\.isEnabled) var enabled

    final class Control: NSSlider {
        var spec:PorcelainSlider?
        var ink = NSColor.controlAccentColor
        private var trackingPointer = false
        override var mouseDownCanMoveWindow:Bool { false }
        override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
        override var intrinsicContentSize:NSSize { .init(width:NSView.noIntrinsicMetric,height:24) }
        override func draw(_ rect:NSRect) {
            let w = max(1,bounds.width-18), ratio = (doubleValue-minValue)/max(1,maxValue-minValue)
            let x = 9+w*ratio, y = bounds.midY
            let track = NSRect(x:8,y:y-2,width:w+2,height:4)
            let bar = NSBezierPath(roundedRect:track,xRadius:2,yRadius:2)
            NSColor(srgbRed:0.854,green:0.868,blue:0.9,alpha:1).setFill(); bar.fill()
            NSGraphicsContext.saveGraphicsState()
            bar.addClip()
            ink.withAlphaComponent(isEnabled ? 1:0.4).setFill()
            NSRect(x:8,y:y-2,width:max(0,x-8),height:4).fill()
            NSGraphicsContext.restoreGraphicsState()
            let knob = NSBezierPath(ovalIn:NSRect(x:x-8.5,y:y-8.5,width:17,height:17))
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowOffset = .init(width:0,height:-1)
            shadow.shadowBlurRadius = 3.2
            shadow.shadowColor = NSColor(srgbRed:0.1,green:0.15,blue:0.25,alpha:0.24)
            shadow.set()
            NSColor.white.setFill(); knob.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSColor.black.withAlphaComponent(0.08).setStroke(); knob.lineWidth=0.7; knob.stroke()
        }
        private func track(_ e:NSEvent) {
            let x = convert(e.locationInWindow,from:nil).x
            let n = (minValue + (maxValue-minValue) * min(1,max(0,(x-9)/max(1,bounds.width-18)))).rounded()
            guard n != doubleValue else { return }
            doubleValue = n; needsDisplay = true
            spec?.change(Int(n))
        }
        override func mouseDown(with event:NSEvent) {
            guard isEnabled else { return }
            if event.clickCount == 2,spec?.resettable == true {
                doubleValue = 0; needsDisplay = true; spec?.change(0); return
            }
            trackingPointer = true; track(event)
        }
        override func mouseDragged(with event:NSEvent) {
            if trackingPointer && isEnabled { track(event) }
        }
        override func mouseUp(with event:NSEvent) {
            guard trackingPointer else { return }
            trackingPointer = false
            if isEnabled { track(event); spec?.commit?() }
        }
        override func keyDown(with event:NSEvent) {
            guard isEnabled else { return }
            switch event.keyCode {
            case 123,125: doubleValue = max(minValue,doubleValue-1)
            case 124,126: doubleValue = min(maxValue,doubleValue+1)
            default: super.keyDown(with:event);return
            }
            adjusted()
        }
        @objc func adjusted() {
            guard isEnabled else { return }
            doubleValue = doubleValue.rounded(); needsDisplay = true
            spec?.change(Int(doubleValue)); spec?.commit?()
        }
        override func accessibilityPerformIncrement() -> Bool {
            guard isEnabled else { return false }
            doubleValue = min(maxValue,doubleValue+1);adjusted();return true
        }
        override func accessibilityPerformDecrement() -> Bool {
            guard isEnabled else { return false }
            doubleValue = max(minValue,doubleValue-1);adjusted();return true
        }
    }
    func makeNSView(context:Context)->Control {
        let v = Control(frame:.zero); v.target = v; v.action = #selector(Control.adjusted)
        v.setContentHuggingPriority(.defaultLow,for:.horizontal)
        v.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return v
    }
    func updateNSView(_ v:Control,context:Context) {
        v.spec = self; v.isEnabled = enabled
        v.minValue = Double(range.lowerBound); v.maxValue = Double(range.upperBound)
        v.doubleValue = Double(value); v.ink = NSColor(Color.porcelainAccent)
        v.setAccessibilityLabel(name); v.needsDisplay = true
    }
}
