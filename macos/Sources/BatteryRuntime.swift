import Foundation

struct BatteryRuntime {
    private var start: (level:Int, date:Date)?
    private var last: Int?
    private(set) var measuredMinutes: Int?

    mutating func record(_ level:Int, charging:Bool, at date:Date) {
        guard !charging else { self = BatteryRuntime(); return }
        guard let start, let last, level <= last, date >= start.date else {
            start = (level,date); last = level; measuredMinutes = nil
            return
        }
        guard level < last else { return }
        self.last = level
        let elapsed = date.timeIntervalSince(start.date)
        let drop = start.level - level
        guard drop >= 3, elapsed >= 300 else { return }
        measuredMinutes = Int((Double(level) * elapsed / (60 * Double(drop))).rounded())
    }

    // Music playback limits from Sony's per-model tables (linked in README).
    static func playbackMinutes(model: Headset, codec: String?, mode: Listening?, level: Int,
                                dsee: Bool = false, chat: Bool = false) -> Int? {
        guard let mode, let codec, (0...100).contains(level) else { return nil }
        let hours: (cancel:Int, ambient:Int, off:Int)
        switch (model,codec) {
        case (.xm6,"AAC"), (.xm6,"SBC"), (.xm6,"LC3"), (.xm5,"AAC"): hours = (30,30,40)
        case (.xm5,"SBC"): hours = (28,28,38)
        case (.xm5,"LDAC"), (.xm6,"LDAC"): hours = (26,26,36)
        case (.xx,"AAC"), (.xx,"SBC"): hours = (24,24,32)
        case (.xx,"LC3"): hours = (22,22,32)
        case (.xx,"LDAC"): hours = (20,20,28)
        case (.xm4,"AAC"), (.xm4,"SBC"): hours = dsee ? (18,16,22) : (30,22,38)
        case (.xm4,"LDAC"): hours = dsee ? (16,14,20) : (24,18,30)
        case (.xm3,"AAC"), (.xm2,"AAC"), (.xm2,"SBC"): hours = dsee ? (24,18,30) : (30,22,38)
        case (.xm3,"SBC"): hours = dsee ? (22,16,28) : (28,20,36)
        case (.xm3,"LDAC"), (.xm3,"aptX"), (.xm3,"aptX HD"): hours = (24,18,30)
        case (.xm2,"LDAC"), (.xm2,"aptX"), (.xm2,"aptX HD"): hours = (28,20,34)
        case (.first,"AAC"), (.first,"SBC"), (.first,"aptX"), (.first,"LDAC"): hours = (20,20,22)
        default: return nil
        }
        let full = mode == .cancel ? hours.cancel : (mode == .ambient ? hours.ambient : hours.off)
        let factor = model == .xm4 && chat ? 0.7 : 1.0
        return Int((Double(full * 60 * level) / 100 * factor).rounded())
    }

    enum Estimate: Equatable {
        case unknown, charging, learning, maximum(Int), measured(Int)
        var text: String {
            switch self {
            case .unknown: return bsText("Нет данных")
            case .charging: return bsText("Зарядка")
            case .learning: return bsText("Идёт оценка")
            case .maximum(let minutes): return bsText("до ") + BatteryRuntime.duration(minutes)
            case .measured(let minutes): return "≈ " + BatteryRuntime.duration(minutes)
            }
        }
        var title: String {
            switch self {
            case .unknown: return text
            case .charging: return bsText("Идёт зарядка")
            case .learning: return bsText("Остаток времени уточняется")
            case .maximum, .measured: return bsText("Осталось ") + text
            }
        }
        var help: String {
            switch self {
            case .unknown: return bsText("Наушники не передали заряд.")
            case .charging: return bsText("Оценка появится после зарядки.")
            case .maximum: return bsText("Оценка по заряду и данным производителя. На время работы влияют громкость, режим и звонки.","Based on battery level and manufacturer ratings. Volume, listening mode and calls affect actual runtime.")
            case .learning: return bsText("Нужно снижение заряда как минимум на 3 процентных пункта и 5 минут наблюдения.")
            case .measured: return bsText("Примерное время по расходу заряда за текущее подключение.")
            }
        }
    }

    // Apple's playback figures, not including the charging case. Until
    // observed drain is available use the lower reported bud charge.
    func estimatePods(_ model:Headset, level:Int?, mode:PodMode?) -> Estimate {
        guard let level, (0...100).contains(level) else { return .unknown }
        let minutes:Int?
        switch model {
        case .pods1,.pods2,.pods4: minutes = 300
        case .pods3,.pro2: minutes = 360
        case .pods4ANC: minutes = mode == .off ? 300 : 240
        case .pro1: minutes = mode == .off ? 300 : 270
        case .pro3: minutes = 480
        case .max1: minutes = 1200
        default: minutes = nil
        }
        if let observed = measuredMinutes, observed <= (minutes ?? 3600) { return .measured(observed) }
        return minutes.map { .maximum($0 * level / 100) } ?? .learning
    }

    func estimate(for model: Headset, state: XM5) -> Estimate {
        guard let level = state.battery else { return .unknown }
        if state.charging { return .charging }
        let limit = Self.playbackMinutes(model:model,codec:state.codec,mode:state.noise?.mode,level:level,
                                         dsee:state.features[.dsee] == true,chat:state.features[.chat] == true)
        if let observed = measuredMinutes, observed <= (limit ?? 60 * 60) { return .measured(observed) }
        return limit.map(Estimate.maximum) ?? .learning
    }

    static func duration(_ minutes:Int) -> String {
        if minutes < 60 { return bsText("\(minutes) мин","\(minutes) min") }
        if minutes % 60 == 0 { return bsText("\(minutes / 60) ч","\(minutes / 60) h") }
        return bsText("\(minutes / 60) ч \(minutes % 60) мин","\(minutes / 60) h \(minutes % 60) min")
    }
    static func elapsed(_ interval:TimeInterval) -> String {
        let seconds = max(0,Int(interval))
        return String(format:"%02d:%02d:%02d",seconds / 3600,seconds / 60 % 60,seconds % 60)
    }
}
