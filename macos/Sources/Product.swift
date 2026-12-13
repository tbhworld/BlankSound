import AppKit
import SwiftUI
import SceneKit

// Parametric headphone silhouette. Local axes: Y up, X across the head.
final class ProductView: SCNView {
    let rig = SCNNode()
    var model: Headset?
    private var start:CGPoint = .zero
    private var from:CGFloat = 0
    private var tilt:CGFloat = 0
    private var neutral:CGFloat = -0.86
    override func mouseDown(with event:NSEvent) {
        if event.clickCount == 2 { resetPose(); return }
        start = event.locationInWindow
        let now = rig.presentation.eulerAngles
        rig.removeAllActions()
        from = now.y; tilt = now.x
        rig.eulerAngles = now
    }
    override func mouseDragged(with event:NSEvent) {
        let p = event.locationInWindow
        rig.eulerAngles = SCNVector3(max(-0.78,min(0.78,tilt+(p.y-start.y)/100)),from+(p.x-start.x)/77,0)
    }
    override var mouseDownCanMoveWindow: Bool { false }
    func resetPose() {
        let a = SCNAction.rotateTo(x:0.14,y:neutral,z:0,duration:0.5,usesShortestUnitArc:true)
        a.timingMode = .easeOut; rig.removeAllActions(); rig.runAction(a)
    }
    func configure(_ model:Headset, animated:Bool) {
        guard self.model != model else { return }
        self.model = model; self.scene = SCNScene()
        self.backgroundColor = .clear
        self.antialiasingMode = .multisampling4X
        self.preferredFramesPerSecond = 45
        self.isPlaying = false
        self.rendersContinuously = false
        self.autoenablesDefaultLighting = false
        let root = scene!.rootNode
        let cam = SCNNode()
        cam.camera = SCNCamera(); cam.camera?.usesOrthographicProjection = true
        cam.camera?.orthographicScale = 2.92; cam.position = SCNVector3(0,0.04,9)
        root.addChildNode(cam); pointOfView = cam
        func light(_ kind:SCNLight.LightType,_ x:CGFloat,_ y:CGFloat,_ z:CGFloat,_ power:CGFloat,_ color:NSColor) {
            let node = SCNNode(); let l = SCNLight(); l.type = kind; l.intensity = power; l.color = color
            node.light = l; node.position = SCNVector3(x,y,z); node.look(at:SCNVector3Zero)
            root.addChildNode(node)
        }
        light(.ambient,0,1,1,410,.white)
        light(.directional,-3,6,3,1110,.white)
        light(.directional,4,2,1,580,NSColor(srgbRed:0.78,green:0.84,blue:1,alpha:1))
        light(.directional,-3,2,-6,2050,NSColor(srgbRed:0.71,green:0.75,blue:1,alpha:1))
        light(.directional,1,-2,-2,730,NSColor(srgbRed:0.88,green:0.83,blue:1,alpha:1))
        func material(_ rgb:Int,_ shine:CGFloat = 0.21) -> SCNMaterial {
            let m = SCNMaterial()
            let c = NSColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
            m.lightingModel = .blinn; m.diffuse.contents = c; m.ambient.contents = c
            m.specular.contents = NSColor(white:shine,alpha:1)
            m.shininess = 0.34; m.isDoubleSided = true
            return m
        }
        let shell = material(model == .xx ? 0xaaa79f:0x41434c,0.09), leather = material(0x202129,0.15), steel = material(0x676875,0.35)
        let black = material(0x0b0c11,0.035), gold = material(0xb19469,0.38)
        let older = model.family == .v1
        rig.childNodes.forEach{$0.removeFromParentNode()}
        root.addChildNode(rig)
        @discardableResult func node(_ geometry:SCNGeometry,_ at:SCNVector3,_ mat:SCNMaterial,_ parent:SCNNode) -> SCNNode {
            geometry.materials = [mat]; let n = SCNNode(geometry:geometry); n.position = at; parent.addChildNode(n); return n
        }
        func bar(_ parent:SCNNode,_ p:SCNVector3,_ q:SCNVector3,_ r:CGFloat,_ mat:SCNMaterial,_ depth:CGFloat=1) {
            let dx = q.x-p.x, dy = q.y-p.y, dz = q.z-p.z
            let length = sqrt(dx*dx+dy*dy+dz*dz)
            let g = SCNCylinder(radius:r,height:length)
            g.radialSegmentCount = 40
            let a = node(g,SCNVector3((p.x+q.x)/2,(p.y+q.y)/2,(p.z+q.z)/2),mat,parent)
            a.eulerAngles.z = -atan2(dx,dy); a.scale.z = depth
        }
        // Continuous, oval-section over-ear band with normals along the cross section.
        let span:CGFloat = older ? 1.65:1.55
        let h:CGFloat = 1.79
        var vertices = [SCNVector3](), normals = [SCNVector3](), indices = [Int32]()
        let sides = 48
        for i in 0...108 {
            let angle = CGFloat.pi*CGFloat(i)/108
            let x = cos(angle), y = sin(angle)
            for k in 0..<sides {
                let b = CGFloat(k)*2*CGFloat.pi/CGFloat(sides)
                let c = cos(b), s = sin(b), d:CGFloat = older ? 0.34:0.214
                let t:CGFloat = older ? 0.131:0.149
                vertices.append(SCNVector3((span+t*c)*x,0.39+(h+t*c)*y,d*s))
                normals.append(SCNVector3(x*c,y*c,t*s/d))
                if i < 108 {
                    let a = Int32(i*sides+k), n = Int32(i*sides+(k+1)%sides), r = Int32(sides)
                    indices += [a,a+r,n,n,a+r,n+r]
                }
            }
        }
        let g = SCNGeometry(sources:[.init(vertices:vertices),.init(normals:normals)],elements:[.init(indices:indices,primitiveType:.triangles)])
        node(g,SCNVector3Zero,leather,rig)
        for side:CGFloat in [-1,1] {
            let x = side*span
            bar(rig,.init(x,0.34,0),.init(x,0.48,0),older ? 0.138:0.15,shell,older ? 2.44:1.43)
            bar(rig,.init(x,0.299,0),.init(x,0.34,0),0.127,black,older ? 2.52:1.5)
            bar(rig,.init(x,-0.175,0),.init(x,0.3,0),older ? 0.104:0.093,steel,older ? 2.5:1.25)
            if model.ten { bar(rig,.init(x,0.12,0),.init(x,0.235,0),0.128,model == .xx ? gold:steel,1.34) }
            let cup = SCNNode()
            cup.position = SCNVector3(side*1.347,-1.018,0); cup.eulerAngles.z = -side*0.225
            cup.eulerAngles.y = side*0.09; rig.addChildNode(cup)
            func oval(_ offset:CGFloat,_ width:CGFloat,_ height:CGFloat,_ depth:CGFloat,_ bevel:CGFloat,_ mat:SCNMaterial) {
                let cross = NSBezierPath(ovalIn:CGRect(x:-depth/2,y:-height/2,width:depth,height:height))
                cross.flatness = 0.003
                let part = SCNShape(path:cross,extrusionDepth:width)
                part.chamferRadius = bevel
                let n = node(part,SCNVector3(side*offset,0,0),mat,cup)
                n.eulerAngles.y = side*CGFloat.pi/2
            }
            oval(-0.08,0.31,1.94,1.58,0.125,shell)
            oval(-0.22,0.06,1.91,1.55,0.023,black)
            oval(-0.285,0.13,1.63,1.32,0.05,black)
            let pad = SCNTorus(ringRadius:0.65,pipeRadius:0.205)
            pad.ringSegmentCount = 96; pad.pipeSegmentCount = 48
            let ear = node(pad,.init(-0.427*side,0,0),leather,cup)
            ear.eulerAngles.z = .pi/2; ear.scale = .init(1.158,1.04,0.909)
            oval(0.055,0.08,1.965,1.61,0.03,black)
            oval(0.194,0.29,1.973,1.61,0.137,shell)
            oval(0.319,0.085,older ? 1.61:1.672,older ? 1.256:1.33,0.042,shell)
            let pivot = SCNNode()
            pivot.position = SCNVector3(side*0.095,0.71,0); cup.addChildNode(pivot)
            let joint = SCNBox(width:0.165,height:0.83,length:older ? 0.50:0.225,chamferRadius:0.08)
            joint.chamferSegmentCount = 12
            node(joint,.init(0,0,0),shell,pivot)
            let badge = SCNText(string:"SONY",extrusionDepth:0.001)
            badge.font = NSFont.systemFont(ofSize:1,weight:.heavy); badge.flatness = 0.01
            let mark = node(badge,.init(0,0.245,older ? 0.253:0.114),gold,pivot)
            mark.scale = .init(0.092,0.092,0.092); mark.eulerAngles.z = -.pi/2
            mark.position.x -= 0.041
            let mic = SCNBox(width:0.07,height:0.19,length:0.029,chamferRadius:0.012)
            node(mic,.init(0.184*side,0.07,0.803),black,cup)
            if older {
                oval(0.352,0.035,1.40,1.05,0.014,model == .first ? steel : shell)
                let line = SCNBox(width:0.02,height:0.18,length:0.048,chamferRadius:0.009)
                node(line,.init(0.374*side,0.43,0.05),gold,cup)
            }
        }
        rig.eulerAngles = SCNVector3(0.14,animated ? neutral+1.35:neutral,0)
        if animated { resetPose() }
        self.needsDisplay = true
    }
}
struct Product: NSViewRepresentable {
    let model:Headset
    var animate = false
    func makeNSView(context:Context) -> ProductView {
        let v = ProductView(frame:.zero)
        v.configure(model,animated:animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        return v
    }
    func updateNSView(_ v:ProductView,context:Context) { v.configure(model,animated:animate) }
}
