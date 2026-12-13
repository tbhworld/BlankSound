import Foundation

struct ParamBand: Codable, Equatable {
    var hz=1000
    var gain=0         // tenths of a dB
    var q=100          // hundredths
    var kind=0         // bell / low shelf / high shelf
    var scope=0        // stereo / mid / side
    var enabled=true
    var valid:Bool {
        (20...20000).contains(hz) && (-120...120).contains(gain) &&
        (20...1000).contains(q) && (0...2).contains(kind) && (0...2).contains(scope)
    }
    static var kinds:[String] { [bsText("Колокол"),bsText("Низкая полка"),bsText("Высокая полка")] }
    static var scopes:[String] { [bsText("Стерео"),bsText("Центр"),bsText("Бока")] }
    var db:String { String(format:"%+.1f",Double(gain)/10) }
    var quality:String { String(format:"%.2f",Double(q)/100) }
}
struct ProMix: Codable, Equatable {
    var sub=0
    var punch=0
    var ess=0
    var hz=6900
    var filters:[ParamBand]=[]
    var valid:Bool {
        (0...100).contains(sub) && (-100...100).contains(punch) &&
        (0...100).contains(ess) && (4500...10000).contains(hz) &&
        filters.count<=20 && filters.allSatisfy(\.valid)
    }
}
struct ListeningTest {
    static var questions:[(String,String)] { [
        (bsText("Глубина баса"),bsText("Сравни протяжные ноты баса и самый низкий гул.")),
        (bsText("Удар"),bsText("Прислушайся к началу удара бочки и малого барабана.")),
        (bsText("Теплота"),bsText("Где голос и гитары звучат естественнее?")),
        (bsText("Разборчивость"),bsText("Сравни голос на фоне остальных инструментов.")),
        (bsText("Шипящие"),bsText("Проверь, как звучат «с», «ш» и тарелки.")),
        (bsText("Воздух"),bsText("Послушай тихие детали в верхнем диапазоне.")),
        (bsText("Ширина"),bsText("Сравни положение инструментов по краям сцены.")),
        (bsText("Панорама"),bsText("В каком варианте комфортнее разделение каналов?"))
    ] }
    var result:Mix
    var step=0
    var hearing:Int?=nil
    var done:Bool {step>=Self.questions.count}
    func variant(_ option:Int)->Mix {
        var m=result
        let sign=option==0 ? -1:1
        switch step {
        case 0: m.pro.sub=option==0 ? max(0,m.pro.sub-30):min(100,m.pro.sub+43)
        case 1: m.pro.punch=min(100,max(-100,m.pro.punch+sign*40))
        case 2: m.eq[3]=min(12,max(-12,m.eq[3]+sign*2))
        case 3: m.controls[3]=max(0,min(100,m.controls[3]+sign*32))
        case 4: m.pro.ess=option==0 ? max(0,m.pro.ess-35):min(100,m.pro.ess+55)
        case 5: m.eq[8]=min(12,max(-12,m.eq[8]+sign*2))
        case 6: m.controls[2]=min(150,max(60,m.controls[2]+sign*20))
        case 7: m.controls[5]=min(100,max(0,m.controls[5]+sign*38))
        default: break
        }
        return m
    }
    mutating func next(_ choice:Int?) {
        guard !done else {return}
        if let choice {result=variant(choice)}
        step+=1;hearing=nil
    }
}
extension Listening {
    var storageName:String {switch self{case .cancel:"anc";case .ambient:"ambient";case .off:"off"}}
}
