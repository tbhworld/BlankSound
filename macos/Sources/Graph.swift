import SwiftUI

struct Graph: View {
    let labels:[String]
    let values:[Int]
    let range:Int
    var editable = true
    var set:(Int,Int)->Void
    @State private var activeBand:Int?
    func path(_ size:CGSize) -> Path {
        let w = size.width/CGFloat(labels.count)
        let h = size.height
        var line = Path()
        var last = CGPoint.zero
        for (i,v) in values.enumerated() {
            let p = CGPoint(x:w*(CGFloat(i)+0.5),y:h/2-CGFloat(v)*(h/2-9)/CGFloat(range))
            if i == 0 { line.move(to:p) }
            else { line.addCurve(to:p,control1:.init(x:last.x+w*0.46,y:last.y),control2:.init(x:p.x-w*0.46,y:p.y)) }
            last = p
        }
        return line
    }
    var body:some View {
        VStack(spacing:5) {
            HStack(spacing:0) {
                ForEach(values.indices,id:\.self) { i in
                    Text(values[i] > 0 ? "+\(values[i])":"\(values[i])")
                        .font(.system(size:14,weight:.semibold,design:.rounded)).monospacedDigit()
                        .foregroundStyle(values[i] == 0 ? Color.muted : .porcelainAccent).frame(maxWidth:.infinity)
                }
            }
            GeometryReader { geo in
                let h = geo.size.height, w = geo.size.width/CGFloat(labels.count)
                Canvas { ctx,size in
                    for y in 0...4 {
                        var grid = Path()
                        let at = 9+CGFloat(y)*(h-18)/4
                        grid.move(to:.init(x:6,y:at)); grid.addLine(to:.init(x:size.width-6,y:at))
                        ctx.stroke(grid,with:.color(Color.ink.opacity(y == 2 ? 0.2:0.1)),style:.init(lineWidth:1,dash:y == 2 ? [] : [2,4]))
                    }
                    for i in labels.indices {
                        var grid = Path(); let x = w*(CGFloat(i)+0.5)
                        grid.move(to:.init(x:x,y:4)); grid.addLine(to:.init(x:x,y:h-4))
                        ctx.stroke(grid,with:.color(Color.ink.opacity(0.09)),lineWidth:1)
                    }
                    let trace = path(size)
                    var area = trace
                    area.addLine(to:.init(x:size.width-w/2,y:h)); area.addLine(to:.init(x:w/2,y:h)); area.closeSubpath()
                    ctx.fill(area,with:.linearGradient(.init(colors:[Color.porcelainAccent.opacity(0.2),Color.porcelainAccent.opacity(0.01)]),startPoint:.zero,endPoint:.init(x:0,y:h)))
                    ctx.stroke(trace,with:.linearGradient(.init(colors:[.ice,.porcelainAccent]),startPoint:.zero,endPoint:.init(x:size.width,y:0)),style:.init(lineWidth:2.5,lineCap:.round))
                }
                ForEach(labels.indices,id:\.self) { i in
                    Circle().fill(Color.tile).overlay(Circle().strokeBorder(i == 0 ? Color.ice : .porcelainAccent,lineWidth:3.4))
                        .frame(width:15,height:15).scaleEffect(activeBand == i ? 1.35:1)
                        .shadow(color:Color.porcelainAccent.opacity(0.16),radius:4)
                        .position(x:w*(CGFloat(i)+0.5),y:h/2-CGFloat(values[i])*(h/2-9)/CGFloat(range))
                        .accessibilityElement().accessibilityLabel(labels[i]).accessibilityValue("\(values[i])")
                        .accessibilityAdjustableAction { d in if editable { set(i,values[i]+(d == .increment ? 1:-1)) } }
                }
                HitSurface(count:labels.count,range:range,editable:editable,change:set)
                    .frame(width:geo.size.width,height:h)
            }
            HStack(spacing:0) {
                ForEach(labels,id:\.self) { label in
                    Text(label).font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted).frame(maxWidth:.infinity)
                }
            }
        }
    }
}

struct HitSurface:NSViewRepresentable {
    let count:Int
    let range:Int
    let editable:Bool
    let change:(Int,Int)->Void
    class Mouse:NSView {
        var owner:HitSurface?
        var index = 0
        override var mouseDownCanMoveWindow:Bool { false }
        override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
        override func mouseDown(with event:NSEvent) {
            guard let owner else { return }
            let p = convert(event.locationInWindow,from:nil)
            index = min(owner.count-1,max(0,Int(p.x/max(1,bounds.width)*CGFloat(owner.count))))
            if event.clickCount == 2, owner.editable { owner.change(index,0); return }
            mouseDragged(with:event)
        }
        override func mouseDragged(with event:NSEvent) {
            guard let owner,owner.editable else { return }
            let y = convert(event.locationInWindow,from:nil).y
            let n = Int(((y-bounds.height/2)*CGFloat(owner.range)/max(1,bounds.height/2-9)).rounded())
            owner.change(index,min(owner.range,max(-owner.range,n)))
        }
        override func resetCursorRects() { addCursorRect(bounds,cursor:.resizeUpDown) }
    }
    func makeNSView(context:Context) -> Mouse { let v = Mouse(); v.owner = self; return v }
    func updateNSView(_ v:Mouse,context:Context) { v.owner = self }
}
