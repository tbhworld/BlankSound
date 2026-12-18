import AppKit
import SwiftUI
import SceneKit

// The build produces the same six-material meshes for SceneKit and the desktop client.
struct HeadphoneMesh: Decodable {
    struct Finish: Decodable, Identifiable {
        let id, en, ru: String
        let colors: [String:Int]
        var name: String { bsText(ru, en) }
    }
    struct Part: Decodable {
        let material: String
        let vertices, indices: Data
        var geometry: SCNGeometry {
            // Interleaved XYZ and normals, 16-bit indices, little-endian.
            func source(_ semantic: SCNGeometrySource.Semantic, _ offset: Int) -> SCNGeometrySource {
                SCNGeometrySource(data:vertices, semantic:semantic, vectorCount:vertices.count/24,
                                  usesFloatComponents:true, componentsPerVector:3, bytesPerComponent:4,
                                  dataOffset:offset, dataStride:24)
            }
            let element = SCNGeometryElement(data:indices, primitiveType:.triangles,
                                             primitiveCount:indices.count/6, bytesPerIndex:2)
            return SCNGeometry(sources:[source(.vertex,0), source(.normal,12)], elements:[element])
        }
    }
    let finishes: [Finish]
    let parts: [Part]

    @MainActor private static var loaded = [Headset:HeadphoneMesh]()
    @MainActor static func load(_ model:Headset) -> HeadphoneMesh? {
        if let result = loaded[model] { return result }
        guard let url = Bundle.main.url(forResource:model.rawValue, withExtension:"json", subdirectory:"Models"),
              let data = try? Data(contentsOf:url),
              let mesh = try? JSONDecoder().decode(Self.self, from:data), !mesh.finishes.isEmpty else { return nil }
        loaded[model] = mesh
        return mesh
    }
    func finish(_ id:String) -> Finish { finishes.first { $0.id == id } ?? finishes[0] }
}

final class ProductView: SCNView {
    let rig = SCNNode()
    private var model: Headset?
    private var finishID: String?
    private var materials = [String:SCNMaterial]()
    private var start: CGPoint = .zero
    private var from: CGFloat = 0
    private var tilt: CGFloat = 0
    private var neutral: SCNVector3 { model?.isPods == true && model?.isMax != true ? SCNVector3(0.12,-0.23,-0.05) : SCNVector3(0.18,-0.795,0.115) }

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
        rig.eulerAngles = SCNVector3(max(-0.88,min(0.88,tilt+(p.y-start.y)/100)),from+(p.x-start.x)/77,neutral.z)
        needsDisplay = true
    }
    override var mouseDownCanMoveWindow: Bool { false }
    func resetPose() {
        rig.removeAllActions()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            rig.eulerAngles = neutral
        } else {
            let a = SCNAction.rotateTo(x:neutral.x,y:neutral.y,z:neutral.z,duration:0.38,usesShortestUnitArc:true)
            a.timingMode = .easeOut
            rig.runAction(a)
        }
        needsDisplay = true
    }

    private func setup() {
        scene = SCNScene()
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 45
        rendersContinuously = false
        let root = scene!.rootNode
        root.addChildNode(rig)
        let cam = SCNNode()
        cam.camera = SCNCamera()
        cam.camera?.usesOrthographicProjection = true
        cam.camera?.orthographicScale = 2.64
        cam.position = SCNVector3(0,0.07,9)
        root.addChildNode(cam)
        pointOfView = cam
        func light(_ kind:SCNLight.LightType,_ x:CGFloat,_ y:CGFloat,_ z:CGFloat,_ power:CGFloat,_ color:NSColor) {
            let node = SCNNode()
            let l = SCNLight()
            l.type = kind; l.intensity = power; l.color = color
            node.light = l; node.position = SCNVector3(x,y,z); node.look(at:SCNVector3Zero)
            root.addChildNode(node)
        }
        let cool = NSColor(srgbRed:0.82,green:0.88,blue:1,alpha:1)
        light(.ambient,0,1,1,455,.white)
        light(.directional,-3,6,3,945,.white)
        light(.directional,4,1,1,445,cool)
        light(.directional,-3,2,-6,1340,cool)
        light(.directional,1,-2,-2,455,.white)
    }
    func configure(_ device:Headset, finishID:String, animated:Bool) {
        guard model != device || self.finishID != finishID else { return }
        if scene == nil { setup() }
        guard let mesh = HeadphoneMesh.load(device) else { rig.isHidden = true; return }
        rig.isHidden = false
        if model != device {
            model = device
            rig.removeAllActions()
            rig.childNodes.forEach { $0.removeFromParentNode() }
            materials.removeAll()
            for part in mesh.parts {
                let mat = SCNMaterial()
                let metallic = ["metal","trim"].contains(part.material)
                mat.lightingModel = .blinn
                mat.specular.contents = NSColor(white:metallic ? 0.55 : part.material == "pad" ? 0.28 : 0.20, alpha:1)
                mat.shininess = metallic ? 0.48 : 0.19
                materials[part.material] = mat
                let geometry = part.geometry
                geometry.materials = [mat]
                rig.addChildNode(SCNNode(geometry:geometry))
            }
            rig.eulerAngles = neutral
            if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                rig.eulerAngles.y += 0.53
                resetPose()
            }
        }
        self.finishID = finishID
        let finish = mesh.finish(finishID)
        for (key, mat) in materials {
            let rgb = finish.colors[key] ?? 0
            let color = NSColor(srgbRed:CGFloat(rgb>>16)/255, green:CGFloat((rgb>>8)&255)/255,
                                blue:CGFloat(rgb&255)/255, alpha:1)
            mat.diffuse.contents = color
            mat.ambient.contents = color
        }
        setAccessibilityLabel(device.rawValue + " · " + finish.name)
        needsDisplay = true
    }
}

struct Product: NSViewRepresentable {
    let model:Headset
    let finishID:String
    var animate = false
    func makeNSView(context:Context) -> ProductView { ProductView(frame:.zero) }
    func updateNSView(_ v:ProductView,context:Context) { v.configure(model,finishID:finishID,animated:animate) }
}
