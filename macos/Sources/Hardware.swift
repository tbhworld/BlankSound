import Foundation

enum Headset: String, CaseIterable, Identifiable {
    case xm6 = "WH-1000XM6", xx = "WH-1000XX", xm5 = "WH-1000XM5", xm4 = "WH-1000XM4", xm3 = "WH-1000XM3", xm2 = "WH-1000XM2", first = "MDR-1000X"
    case pods1 = "AirPods 1", pods2 = "AirPods 2", pods3 = "AirPods 3", pods4 = "AirPods 4"
    case pods4ANC = "AirPods 4 ANC", pods5 = "AirPods 5", pro1 = "AirPods Pro", pro2 = "AirPods Pro 2", pro3 = "AirPods Pro 3"
    case max1 = "AirPods Max", max2 = "AirPods Max 2", pods = "AirPods", universal = "Universal"
    var id: String { rawValue }
    static let sonyModels: [Self] = [.xm6,.xx,.xm5,.xm4,.xm3,.xm2,.first]
    var isSony: Bool { Self.sonyModels.contains(self) }
    var isPods: Bool { !isSony && self != .universal }
    var isMax: Bool { self == .max1 || self == .max2 }
    var title: String { self == .universal ? bsText("Другие наушники","Other headphones") : rawValue }
    var ten:Bool { self == .xm6 || self == .xx }
    var family: ProtocolFamily { self == .xm5 || ten ? .v2 : .v1 }
    // Sony MDR recognition only. Other brands use the active audio endpoint.
    static func parse(_ name:String) -> Self? {
        let n = name.uppercased().replacingOccurrences(of:" ",with:"-")
        if n.contains("1000X-THE-COLLEXION") { return .xx }
        return sonyModels.first { model in
            n.range(of:"(?<![A-Z0-9])" + model.rawValue + "(?![A-Z0-9])",options:.regularExpression) != nil
        }
    }
}
struct Paired: Identifiable,Equatable {
    let id:String
    let model:Headset
    let connected:Bool
}
struct SourceDevice: Identifiable,Equatable {
    let id:String
    let name:String
    let status:UInt8
    var playing:Bool = false
    var connected:Bool { status > 0 }
    var isMac:Bool { name.localizedCaseInsensitiveContains("mac") }
    var switchBytes:[UInt8]? {
        guard connected, id.range(of:"^([A-Fa-f0-9]{2}[:-]){5}[A-Fa-f0-9]{2}$",options:.regularExpression) != nil else { return nil }
        return [0x3C,1] + Array(id.utf8)
    }
    static func parse(_ b:[UInt8]) -> [Self]? {
        guard b.count >= 3, [0x37,0x39].contains(b[0]),b[1]<=2,b[2]<=32 else { return nil }
        var result = [Self](), i = 3
        for _ in 0..<b[2] {
            guard i+18 <= b.count else { return nil }
            let address = String(decoding:b[i..<(i+17)],as:UTF8.self)
            let status = b[i+17]; i += b[1] == 2 ? 21 : 18
            guard i < b.count else { return nil }
            let length = Int(b[i]); i += 1
            guard i+length <= b.count, !result.contains(where:{$0.id == address}) else { return nil }
            let name = String(decoding:b[i..<(i+length)],as:UTF8.self)
            result.append(Self(id:address,name:name.isEmpty ? bsText("Устройство \(result.count+1)","Device \(result.count+1)") : name,status:status))
            i += length
        }
        if i < b.count, b[i] > 0 {
            let code = b[i]
            let matching = result.indices.filter{result[$0].status == code}
            if b[1] != 1 && matching.count == 1 { result[matching[0]].playing = true }
            else if Int(code) <= result.count, result[Int(code)-1].connected { result[Int(code)-1].playing = true }
        }
        return result
    }
}
extension XM5 {
    var legacy:Bool { family == .v1 }
    var eqSelector:UInt8 { legacy ? (functions.contains(0x51) ? 1 : 3) : (subtype ?? (functions.contains(0x57) && ten ? 4:0)) }
    var hasEQ:Bool { legacy ? !functions.isDisjoint(with:[0x51,0x53]) : !functions.isDisjoint(with:[0x50,0x57]) || curve != nil }
    var setup:[[UInt8]] {
        var list:[[UInt8]] = [[4,2]]
        for slot in UInt8(0xD1)...UInt8(0xD4) where functions.contains(slot) { list.append([0xD0,slot,1]) }
        if hasEQ { list.append([0x50,eqSelector,1]) }
        if legacy, let n = noiseSelector { list.append([0x60,n]) }
        return list
    }
    var oldReads:[[UInt8]] {
        var list:[[UInt8]] = []
        if let n = noiseSelector { list.append([0x66,n]) }
        if functions.contains(0x11) { list.append([0x10,0]) }
        if functions.contains(0x13) { list.append([0x18,0]) }
        if hasEQ { list += [[0x52,eqSelector],[0x56,eqSelector]] }
        if functions.contains(0xF5) { list.append([0xF6,5]) }
        if functions.contains(0xF3) { list.append([0xF6,3]) }
        if functions.contains(0xE2) { list.append([0xE6,2]) }
        for slot in slots.keys.sorted() { list.append([0xD6,slot]) }
        return list
    }
    mutating func receiveLegacy(_ b:[UInt8]) {
        guard b.count >= 3 else { return }
        let s = b[1],v = b[2]
        switch b[0] {
        case 7:
            if s == 0, b.count == 3+Int(v) { functions = Set(b.dropFirst(3)) }
        case 0x11,0x13:
            if s == 0,b.count >= 4,v <= 100 { battery = Int(v); charging = b[3] == 1 }
        case 0x19,0x1B:
            codec = [1:"SBC",2:"AAC",0x10:"LDAC",0x20:"aptX",0x21:"aptX HD"][Int(v)]
        case 0x61:
            guard s == 2,b.count >= 6,b.count >= 6+2*Int(b[5]) else { return }
            voiceSupported = false; maxLevel = 1
            for i in stride(from:6,to:6+2*Int(b[5]),by:2) {
                if b[i] == 1 { voiceSupported = true }
                if b[4] == 1 { maxLevel = min(20,max(maxLevel,Int(b[i+1]))) }
            }
        case 0x67,0x69:
            guard noiseSelector == s else { return }
            if s == 2,b.count == 8,b[4] <= 2,b[6] <= 1,b[7] <= 20 {
                var value = Noise(mode:v == 0 ? .off : (b[4] == 0 ? .ambient : .cancel),
                                  level:b[7] == 0 ? (noise?.level ?? maxLevel) : Int(b[7]),voice:b[6] == 1)
                value.variant = 2; value.extra = [b[3],b[5],b[4]]; noise = value
            } else if s == 1, b.count >= 4 {
                var value = Noise(mode:v == 0 ? .off : .cancel,level:1)
                value.variant = 1; value.extra = Array(b.dropFirst(3)); noise = value
            }
        case 0xD1:
            guard (0xD1...0xD3).contains(s), b.count >= 5 else { return }
            let end = 4+Int(b[3])
            guard end < b.count, end+1+Int(b[end]) < b.count,b[end+1+Int(b[end])] == 1 else { return }
            let key = String(decoding:b[4..<end],as:UTF8.self)
            if key == "TOUCH_PANEL_SETTING" { slots[s] = .touch }
            if key == "MULTIPOINT_SETTING" { slots[s] = .multi }
        case 0xD7,0xD9:
            if v == 1,b.count == 4,b[3] <= 1,let f = slots[s] { features[f] = b[3] == 1 }
        case 0xE7,0xE9:
            if s == 2,b.count == 4,b[3] <= 1 { features[.dsee] = b[3] == 1 }
        case 0xF7,0xF9:
            if [3,5].contains(s),b.count >= 4,b[3] <= 1 { features[s == 3 ? .pause : .chat] = b[3] == 1 }
        case 0x51,0x53,0x55,0x57,0x59:
            guard s == eqSelector,hasEQ else { return }
            var p = b; p[1] = 0; receiveV2(p)
        case 5: receiveV2(b)
        default: break
        }
    }
    func legacyCommands(_ change:Edit) -> (write:[UInt8],query:[UInt8])? {
        switch change {
        case .noise(let n):
            guard let old = noise,old.variant == n.variant,(1...maxLevel).contains(n.level) else { return nil }
            if old.variant == 1 {
                guard n.mode != .ambient else { return nil }
                return ([0x68,1,n.mode == .off ? 0 : 1]+old.extra,[0x66,1])
            }
            guard old.extra.count == 3,old.variant == 2 else { return nil }
            let enable:UInt8 = n.mode == .off ? 0 : (old.mode == .off ? 1 : 0x11)
            let reduction:UInt8 = n.mode == .off ? old.extra[2] : (n.mode == .ambient ? 0 : 2)
            return ([0x68,2,enable,old.extra[0],reduction,old.extra[1],n.voice && voiceSupported ? 1:0,reduction == 0 ? UInt8(n.level) : 0],[0x66,2])
        case .eq(let c):
            guard hasEQ,curve != nil,eqAvailable,c.id != 0xA0 || c.values.count == 6,let bytes = c.write,c.id == 0xA0 || presets.contains(c.id) else { return nil }
            var write = bytes; write[1] = eqSelector
            if c.id == 0xA0 { write[2] = 0xFF }
            return (write,[0x56,eqSelector])
        case .flag(let f,let enabled):
            guard features[f] != nil else { return nil }
            let v:UInt8 = enabled ? 1:0
            switch f {
            case .pause:return ([0xF8,3,0,v],[0xF6,3])
            case .dsee:return ([0xE8,2,0,v],[0xE6,2])
            case .chat:return ([0xF8,5,1,v],[0xF6,5])
            default:
                guard let slot = slots.first(where:{$0.value == f})?.key else { return nil }
                return ([0xD8,slot,1,v],[0xD6,slot])
            }
        }
    }
    static func demo(_ headset:Headset) -> Self {
        var x = Self.demo; x.family = headset.family
        if headset.ten {
            x.ten = true; x.functions = [0x6D,0x57,0xFC,0xE2,0xF1,0x12,0xD1,0xD2]
            x.noise?.variant = 0x19; x.noise?.extra = [0,0]
            x.presets = Curve.newer; x.firmware = nil
            x.curve = Curve(values:[3,2,1,-1,0,1,2,4,3,2])
        }
        if headset.family == .v1 {
            x.functions = [0x62,0x11,0x13,0x51,0xE2]
            x.noise?.variant = 2; x.noise?.extra = [2,1,0]
            x.firmware = nil
            if headset != .xm4 { x.features = [.dsee:true]; x.slots = [:] }
            if headset == .first { x.curve = nil; x.functions.remove(0x51); x.maxLevel = 1; x.noise?.level = 1; x.features = [:] }
        }
        if headset.family == .v2 || headset == .xm4 {
            x.features[.multi] = true
            x.sources = [SourceDevice(id:"00:00:00:00:00:01",name:"MacBook",status:1,playing:true),
                         SourceDevice(id:"00:00:00:00:00:02",name:"iPhone",status:2)]
            x.canSwitch = headset.family == .v2
        }
        return x
    }
}
