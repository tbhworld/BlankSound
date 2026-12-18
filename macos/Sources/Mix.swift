import Foundation
extension Headset {
    var correctionID:Int32 {
        switch self {
        case .first:1
        case .xm2:2
        case .xm3:3
        case .xm4:4
        case .xm5:5
        case .xm6:6
        case .pods1:7
        case .pods2:8
        case .pods3:9
        case .pods4:10
        case .pods4ANC:11
        case .pro1:12
        case .pro2:13
        case .max1:14
        case .xx, .universal, .pods, .pro3, .max2, .pods5:0
        }
    }
    var measurement:String? {
        switch correctionID {
        case 0: nil
        case 6: "Kuulokenurkka"
        case 8,9,10,13: "RTINGS"
        case 11: "RTINGS"
        case 12: "crinacle"
        default: "oratory1990"
        }
    }
}
enum Effect:Int,CaseIterable {
    case correction, bass, width, clarity, dynamic, crossfeed, loudness, ceiling
    var name:String { ["AutoEQ",bsText("Динамический бас"),bsText("Ширина сцены"),bsText("Чёткость"),bsText("Динамический EQ"),"Crossfeed",bsText("Тонкомпенсация"),bsText("Лимитер")][rawValue] }
    var span:ClosedRange<Int> {
        switch self {case .width:60...150;case .ceiling:1...6;default:0...100}
    }
    var help:String {
        switch self {
        case .correction: bsText("Коррекция по измерениям вашей модели. 100% применяет все десять фильтров AutoEq. Для сравнения сначала выключите эквалайзер Sony.")
        case .bass: bsText("Поднимает глубокий бас, ослабляя усиление на насыщенных басом фрагментах.")
        case .width: bsText("Меняет ширину стереопанорамы выше 165 Гц. Исходная ширина — 100%.")
        case .clarity: bsText("Смягчает нижнюю середину и подчёркивает разборчивость голоса и деталей.")
        case .dynamic: bsText("Снижает выраженные резонансы около 255 Гц, 3,35 и 7,25 кГц, пока они слышны.")
        case .crossfeed: bsText("Подмешивает часть звука противоположного канала с небольшой задержкой. Уменьшает резкое разделение каналов.")
        case .loudness: bsText("При тихом прослушивании слегка усиливает бас и верхние частоты. Учитывает уровень сигнала и доступную громкость Mac.")
        case .ceiling: bsText("Порог True Peak. Оценка пиков с четырёхкратной интерполяцией. Всегда активен в Студии, в том числе при сравнении с оригиналом.")
        }
    }
    func label(_ n:Int) -> String {
        if self == .ceiling { return bsText("−\(n) дБ","−\(n) dB") }
        return n == 0 ? bsText("Выкл.") : "\(n)%"
    }
}
struct Mix: Codable, Equatable {
    var eq:[Int]
    var controls:[Int]
    var pro=ProMix()
    var signature=Mix.clearSignature
    enum CodingKeys:String,CodingKey {case eq,controls,pro,signature}
    init(eq:[Int],controls:[Int],pro:ProMix=ProMix()){
        self.eq=eq;self.controls=controls;self.pro=pro
    }
    init(from decoder:Decoder) throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        eq=try c.decode([Int].self,forKey:.eq)
        controls=try c.decode([Int].self,forKey:.controls)
        signature=try c.decodeIfPresent([Int].self,forKey:.signature) ?? Self.clearSignature
        pro=try c.decodeIfPresent(ProMix.self,forKey:.pro) ?? ProMix()
    }
    static let flat = Mix(eq:Array(repeating:0,count:10),controls:[0,0,100,0,0,0,0,1])
    var valid:Bool {
        signature.count == SignatureFX.allCases.count && SignatureFX.allCases.allSatisfy{ $0.limits.contains(self[$0]) } &&
        pro.valid && eq.count == 10 && eq.allSatisfy{ (-12...12).contains($0) } &&
        controls.count == Effect.allCases.count && Effect.allCases.allSatisfy{ $0.span.contains(controls[$0.rawValue]) }
    }
    func data() throws -> Data {
        let coder=JSONEncoder(); coder.outputFormatting=[.prettyPrinted,.sortedKeys]
        return try coder.encode(self)
    }
    static func decode(_ data:Data) -> Mix? {
        guard data.count <= 65536 else { return nil }
        if let m = try? JSONDecoder().decode(Mix.self,from:data),m.valid {return m}
        if let eq = try? JSONDecoder().decode([Int].self,from:data) {
            var m = flat; m.eq=eq
            if m.valid {return m}
        }
        return nil
    }
}
struct SoundMode: Identifiable {
    let name:String, hint:String, icon:String
    var id:String { name }
    let mix:Mix
    init(_ name:String,_ hint:String,_ icon:String,_ effects:[Int],_ eq:[Int] = Mix.flat.eq) {
        self.name=name;self.hint=hint;self.icon=icon
        let colors:[String:ProMix]=[
            "Hi-Fi":ProMix(sub:16,punch:12,ess:22),
            "Deep Bass":ProMix(sub:52,punch:24,ess:18),
            "Concert":ProMix(sub:14,punch:20,ess:22),
            "Vocal":ProMix(ess:48,filters:[ParamBand(hz:1550,gain:10,q:85,scope:1)]),
            "Cinema":ProMix(sub:38,punch:16,ess:30,filters:[ParamBand(hz:2100,gain:13,q:76,scope:1)]),
            "Acoustic":ProMix(punch:10,ess:16),
            "Electronic":ProMix(sub:32,punch:40,ess:29),
            "Night":ProMix(punch:-34,ess:50)
        ]
        mix=Mix(eq:eq,controls:effects,pro:colors[name] ?? ProMix())
    }
    static let classics:[SoundMode] = [
        .init("Hi-Fi","Баланс и детали","waveform", [65,34,107,24,36,7,18,1]),
        .init("Deep Bass","Глубокий низ","speaker.wave.3", [37,88,103,23,48,0,17,1],[1,1,0,-1,0,0,0,0,0,0]),
        .init("Concert","Широкая сцена","music.mic", [47,41,131,32,28,5,12,1],[0,0,0,-1,0,1,0,0,1,0]),
        .init("Vocal","Близкий голос","mic", [56,12,92,68,56,12,0,1],[-1,-1,0,0,0,1,1,0,0,0]),
        .init("Cinema","Диалоги и эффекты","film", [48,69,137,45,43,10,24,2],[1,0,0,0,0,1,0,0,0,0]),
        .init("Reference","Коррекция модели","scope", [100,0,100,0,0,0,0,1]),
        .init("Acoustic","Естественный тембр","guitars", [77,17,104,16,24,24,6,1],[0,0,0,0,1,0,0,0,0,0]),
        .init("Electronic","Атака и ритм","bolt", [42,65,120,40,52,0,8,1],[0,1,1,-1,0,0,0,0,1,0]),
        .init("Night","Тихий вечер","moon", [50,16,96,12,72,32,80,3],[0,0,0,0,0,0,0,-1,-1,0])
    ]
}
struct UserMix:Identifiable,Codable {
    let id:UUID
    var name:String
    var mix:Mix
}
