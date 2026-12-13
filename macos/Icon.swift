import AppKit
import Foundation

func drawMark(_ width:Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:width,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let context = NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let ctx = context.cgContext
    ctx.scaleBy(x:CGFloat(width)/1024,y:CGFloat(width)/1024)
    let square = NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:192,yRadius:192)
    ctx.saveGState()
    ctx.setShadow(offset:CGSize(width:0,height:-12),blur:30,color:NSColor.black.withAlphaComponent(0.38).cgColor)
    NSColor.black.setFill(); square.fill()
    ctx.restoreGState()
    let top = NSColor(srgbRed:1,green:1,blue:1,alpha:1)
    let bottom = NSColor(srgbRed:0.83,green:0.87,blue:0.95,alpha:1)
    NSGradient(starting:top,ending:bottom)!.draw(in:square,angle:-75)
    NSColor.white.withAlphaComponent(0.13).setStroke(); square.lineWidth=5; square.stroke()
    let glow = NSColor(srgbRed:0.1,green:0.30,blue:0.9,alpha:0.18)
    for (i,h) in [144,302,466,245,368,162].enumerated() {
        let x = 512.0+(CGFloat(i)-2.5)*95
        let r = NSRect(x:x-32,y:512-CGFloat(h)*0.5,width:64,height:CGFloat(h))
        let bar = NSBezierPath(roundedRect:r,xRadius:32,yRadius:32)
        ctx.saveGState(); ctx.setShadow(offset:.zero,blur:36,color:glow.cgColor)
        NSColor.systemBlue.setFill(); bar.fill(); ctx.restoreGState()
        let high = NSColor(srgbRed:0.22,green:0.52,blue:1,alpha:1)
        let low = NSColor(srgbRed:0.065,green:0.255,blue:0.83,alpha:1)
        NSGradient(starting:high,ending:low)!.draw(in:bar,angle:-95)
    }
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using:.png,properties:[:])!
}
let directory = URL(fileURLWithPath:CommandLine.arguments[1])
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let name = "icon_\(size)x\(size)"+(scale == 2 ? "@2x" : "")+".png"
        try drawMark(size*scale).write(to:directory.appendingPathComponent(name))
    }
}
