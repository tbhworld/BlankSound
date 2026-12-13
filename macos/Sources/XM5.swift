import Foundation

enum Listening: String, CaseIterable, Codable {
    case cancel = "Шумоподавление"
    case ambient = "Прозрачность"
    case off = "Выкл."
    var icon: String {
        switch self {
        case .cancel: "waveform.badge.minus"
        case .ambient: "ear.and.waveform"
        case .off: "circle.slash"
        }
    }
}

struct Noise: Equatable {
    var mode: Listening
    var level: Int
    var voice: Bool
    var extra = [UInt8]()
    var variant: UInt8 = 0x17

    init(mode: Listening, level: Int = 10, voice: Bool = false) {
        self.mode = mode; self.level = level; self.voice = voice
    }
    init?(_ bytes: [UInt8]) {
        guard bytes.count >= 6, [0x67,0x69].contains(bytes[0]),
              let size = [0x17:7,0x19:9,0x15:8][Int(bytes[1])],
              bytes.count == size || bytes.count == size - 1 else { return nil }
        variant = bytes[1]
        let i = bytes.count == size ? 3 : 2
        let v = i + (variant == 0x15 ? 3 : 2)
        guard bytes[i] <= 1, bytes[i+1] <= 1, bytes[v] <= 1, bytes[v+1] <= 20 else { return nil }
        mode = bytes[i] == 0 ? .off : (bytes[i+1] == 1 ? .ambient : .cancel)
        level = Int(bytes[v+1]); voice = bytes[v] == 1
        if variant == 0x19 { extra = Array(bytes.suffix(2)) }
        if variant == 0x15 { extra = [bytes[i+2]] }
    }
    var write: [UInt8] {
        var b: [UInt8] = [0x68,variant,1,mode == .off ? 0 : 1,mode == .ambient ? 1 : 0]
        if variant == 0x15 { b += extra }
        b += [voice ? 1 : 0, UInt8(clamping:min(20,max(1,level)))]
        if variant == 0x19 { b += extra }
        return b
    }
}

struct Curve: Equatable, Codable {
    static var names:[String] { ["Clear Bass",bsText("400 Гц"),bsText("1 кГц"),bsText("2,5 кГц"),bsText("6,3 кГц"),bsText("16 кГц")] }
    static var presets:[UInt8:String] { [0:bsText("Выкл."), 0x10:bsText("Яркий"), 0x11:bsText("Энергичный"), 0x12:bsText("Мягкий"), 0x13:bsText("Спокойный"), 0x14:bsText("Вокал"), 0x15:bsText("Больше высоких"), 0x16:bsText("Больше баса"), 0x17:bsText("Речь"), 0x30:bsText("Мощный"),0x31:bsText("Чистый"),0x32:bsText("Жёсткий"),0x33:bsText("Мягкий"),0xA0:bsText("Вручную"),0xA1:bsText("Свой 1"),0xA2:bsText("Свой 2"),0xA3:bsText("Свой 3")] }
    static let newer:[UInt8] = [0,0x30,0x31,0x32,0x33]
    static let stock: [UInt8] = [0] + Array(0x10...0x17)
    var id: UInt8 = 0xA0
    var values: [Int] = [0,0,0,0,0,0]
    var title: String { Self.presets[id] ?? bsText("Пресет \(id)","Preset \(id)") }
    var valid: Bool { (values.count == 6 && values.allSatisfy{ (-10...10).contains($0) }) || (values.count == 10 && values.allSatisfy{ (-6...6).contains($0) }) }
    var write: [UInt8]? {
        if id != 0xA0 { return (Self.stock+Self.newer).contains(id) ? [0x58,0,id,0] : nil }
        guard valid else { return nil }
        let center = values.count == 10 ? 6:10
        return [0x58,0,0xA0,UInt8(values.count)] + values.map{ UInt8($0+center) }
    }
    static func parse(_ b: [UInt8]) -> Curve? {
        guard b.count >= 4, [0x57,0x59].contains(b[0]), [0,4].contains(b[1]), b.count == 4 + Int(b[3]),
            [0,6,10].contains(b[3]), b.dropFirst(4).allSatisfy({ $0 <= (b[3] == 10 ? 12:20) }) else { return nil }
        return Curve(id:b[2], values:b.dropFirst(4).map { Int($0) - (b[3] == 10 ? 6:10) })
    }
}

enum Feature: String, CaseIterable, Hashable {
    case chat = "Speak-to-Chat"
    case dsee = "DSEE Extreme"
    case pause = "Пауза при снятии"
    case touch = "Сенсорная панель"
    case multi = "Два устройства"
    var icon: String {
        switch self {
        case .chat: "quote.bubble"
        case .dsee: "waveform.path.ecg"
        case .pause: "pause.circle"
        case .touch: "hand.tap"
        case .multi: "laptopcomputer.and.iphone"
        }
    }
    var detail: String {
        switch self {
        case .chat: bsText("Приглушать музыку, когда вы говорите")
        case .dsee: bsText("Восстанавливать детали сжатого звука")
        case .pause: bsText("Останавливать музыку, если снять наушники")
        case .touch: bsText("Управлять музыкой касаниями правой чашки")
        case .multi: bsText("Подключать два источника одновременно")
        }
    }
    func query(_ slots: [UInt8:Feature]) -> [UInt8]? {
        switch self {
        case .chat: return [0xF6,0x0C]
        case .dsee: return [0xE6,1]
        case .pause: return [0xF6,1]
        default: guard let slot = slots.first(where: { $0.value == self })?.key else { return nil }
            return [0xD6,slot]
        }
    }
    func write(_ value: Bool, slots: [UInt8:Feature]) -> [UInt8]? {
        let v: UInt8 = value ? 0 : 1
        switch self {
        case .chat: return [0xF8,0x0C,v,1]
        case .pause: return [0xF8,1,v]
        case .dsee: return [0xE8,1,1-v]
        default: guard let q = query(slots) else { return nil }
            return [0xD8,q[1],0,v]
        }
    }
}

enum Edit {
    case noise(Noise), eq(Curve), flag(Feature,Bool)
}

struct XM5 {
    var family:ProtocolFamily = .v2
    var ten = false
    var subtype:UInt8?
    var maxLevel = 20
    var voiceSupported = true
    var sources:[SourceDevice] = []
    var canSwitch = false
    var sourceSelector:UInt8?

    var noise: Noise?
    var curve: Curve?
    var battery: Int?
    var charging = false
    var firmware: String?
    var codec: String?
    var features: [Feature:Bool] = [:]
    var slots: [UInt8:Feature] = [:]
    var functions = Set<UInt8>()
    var eqAvailable = true
    var presets = Curve.stock
    var noiseSelector: UInt8? {
        if legacy { return functions.contains(0x62) ? 2 : (functions.contains(0x61) ? 1 : nil) }
        if functions.contains(0x6D) { return 0x19 }
        if functions.contains(0x6B) { return 0x17 }
        if functions.contains(0x68) { return 0x15 }
        return nil
    }
    var reads: [[UInt8]] {
        if legacy { return oldReads }
        var items = [[UInt8]]()
        if let n = noiseSelector { items.append([0x66,n]) }
        items.append([0x22, functions.contains(0x28) && !functions.contains(0x20) ? 8 : 0])
        if !ten || hasEQ { items.append([0x56,eqSelector]) }
        if functions.contains(0x12) { items.append([0x12,2]) }
        if functions.contains(0xFC) { items.append([0xF6,0x0C]) }
        if functions.contains(0xE2) { items.append([0xE6,1]) }
        if functions.contains(0xF1) { items.append([0xF6,1]) }
        for slot in slots.keys.sorted() { items.append([0xD6,slot]) }
        if functions.contains(0x50) { items.append([0x52,eqSelector]) }
        return items
    }
    mutating func receive(_ p: [UInt8]) {
        if legacy { receiveLegacy(p) } else { receiveV2(p) }
    }
    mutating func receiveV2(_ p: [UInt8]) {
        guard p.count >= 3 else { return }
        let s = p[1], v = p[2]
        switch p[0] {
        case 0x07:
            guard s == 0, p.count == 3 + 2 * Int(v) else { return }
            functions = Set(stride(from:3,to:p.count,by:2).map { p[$0] })
        case 0x05 where s == 2:
            let bytes = Int(v) == p.count - 3 ? p.dropFirst(3) : p.dropFirst(2)
            let version = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in:.controlCharacters)
            if !version.isEmpty && version.count <= 18 { firmware = version }
        case 0x23,0x25:
            if [0,8].contains(s), p.count >= 4, v <= 100 { battery = Int(v); charging = p[3] == 1 }
        case 0x13,0x15:
            if s == 2 { codec = [1:"SBC",2:"AAC",0x10:"LDAC",0x20:"aptX",0x21:"aptX HD",0x30:"LC3"][Int(v)] }
        case 0x67,0x69:
            if s == noiseSelector, let value = Noise(p) { noise = value }
        case 0x57,0x59:
            if let parsed = Curve.parse(p), (!ten ? s == 0 : true), parsed.values.isEmpty || parsed.values.count == (ten ? 10 : 6) {
                if p[0] == 0x57 { subtype = s }
                curve = parsed
            }
        case 0x53,0x55:
            if s == 0 || (ten && s == 4) { eqAvailable = v == 0 }
        case 0x51:
            guard (s == 0 || (ten && s == 4)), p.count >= 5, v == (ten ? 10 : 6) else { return }
            var i = 5, ids = [UInt8]()
            for _ in 0..<p[4] {
                guard i+1 < p.count, i+2+Int(p[i+1]) <= p.count else { return }
                if (ten ? Curve.newer : Curve.stock).contains(p[i]) { ids.append(p[i]) }
                i += 2+Int(p[i+1])
            }
            if !ids.isEmpty { presets = (ten ? Curve.newer : Curve.stock).filter { ids.contains($0) } }
        case 0xF7,0xF9:
            guard v <= 1 else { return }
            if s == 1 { features[.pause] = v == 0 }
            if s == 0x0C { features[.chat] = v == 0 }
        case 0xE7,0xE9:
            if s == 1, v <= 1 { features[.dsee] = v == 1 }
        case 0xD1:
            guard (0xD1...0xD4).contains(s), v == 0, p.count >= 5, p.count >= 5+Int(p[4]) else { return }
            let key = String(decoding:p[5..<(5+Int(p[4]))],as:UTF8.self)
            if key == "TOUCH_PANEL_SETTING" { slots[s] = .touch }
            if key == "MULTIPOINT_SETTING" { slots[s] = .multi }
        case 0xD7,0xD9:
            if v == 0, p.count == 4, p[3] <= 1, let feature = slots[s] { features[feature] = p[3] == 0 }
        default: break
        }
    }
    func commands(for change: Edit) -> (write: [UInt8], query: [UInt8])? {
        if legacy { return legacyCommands(change) }
        switch change {
        case .noise(let target):
            guard target.variant == noise?.variant, target.extra == noise?.extra, (1...20).contains(target.level) else { return nil }
            return (target.write,[0x66,target.variant])
        case .eq(let eq):
            guard eqAvailable, curve != nil, eq.id == 0xA0 ? eq.values.count == (ten ? 10:6) : presets.contains(eq.id), var write = eq.write else { return nil }
            write[1] = eqSelector
            return (write,[0x56,eqSelector])
        case .flag(let f,let on):
            guard features[f] != nil, let write = f.write(on, slots:slots), let query = f.query(slots) else { return nil }
            return (write,query)
        }
    }
    func confirms(_ change: Edit, reply: [UInt8]) -> Bool {
        guard let q = commands(for:change)?.query, reply.count >= 3, reply[0] == q[0]+1, reply[1] == q[1] else { return false }
        var actual = XM5()
        actual.family = family; actual.ten = ten; actual.subtype = subtype; actual.slots = slots; actual.functions = functions; actual.receive(reply)
        switch change {
        case .noise(let n):
            guard let got = actual.noise, got.mode == n.mode else { return false }
            return n.mode != .ambient || (got.voice == n.voice && got.level == n.level)
        case .eq(let eq):
            return (actual.curve?.id == eq.id || (legacy && eq.id == 0xA0)) && (eq.id != 0xA0 || actual.curve?.values == eq.values)
        case .flag(let f,let on):
            return actual.features[f] == on
        }
    }
    static var demo: XM5 {
        var model = XM5()
        model.functions = [0x6B,0x50,0x12,0xFC,0xE2,0xF1,0xD1,0xD2]
        model.slots = [0xD1:.touch,0xD2:.multi]
        model.noise = Noise(mode:.ambient,level:12)
        model.curve = Curve(values:[3,1,-1,2,4,2])
        model.battery = 80; model.codec = "AAC"; model.firmware = "2.2.0"
        model.features = [.touch:true,.chat:false,.pause:true,.dsee:true,.multi:false]
        return model
    }
}

struct Preset: Identifiable, Codable {
    let id: UUID
    let name: String
    let values: [Int]
    init(_ name: String, _ values: [Int]) { id = UUID(); self.name = name; self.values = values }
    static let tenBand = [Preset("Музыка",[2,2,1,0,0,1,2,1,2,1]),Preset("Кино",[3,3,2,0,1,2,3,2,1,0]),Preset("Игры",[1,0,-1,-1,0,2,3,4,3,1])]
    static let builtIn = [Preset("Музыка",[2,0,1,2,2,1]),Preset("Кино",[4,1,2,3,1,0]),Preset("Игры",[1,-2,1,3,4,2])]
}
