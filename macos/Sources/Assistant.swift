import Foundation
struct SoundSuggestion {
    let mix:Mix
    let notes:[String]
    static func suggest(_ request:String,base:Mix)->Self?{
        var m=base,changes=[String]()
        let line=request.lowercased().replacingOccurrences(of:"ё",with:"е")
        func contains(_ words:String...)->Bool {words.contains(where:{line.contains($0)})}
        if let match=SoundMode.catalog.sorted(by:{$0.name.count>$1.name.count}).first(where:{line.contains($0.name.lowercased())}) {
            m=match.mix;changes.append(match.name)
        }
        if contains("ровный","ровнее","нейтрал","без эффект","flat","neutral"){m = .flat;changes.append(bsText("Ровный баланс"))}
        if contains("бас","низк","низов","bass","саб","бочк","low end") {
            if contains("меньше бас","без бас","убрать бас","убав","потише бас","лишн","гуд","бубн","less bass","снизить бас","reduce bass","no bass","lower bass"){
                m.controls[1]=0;m.pro.sub=0;m.eq[1] = -2;m.eq[2] = -2
                changes.append(bsText("Меньше баса"))
            }else{
                m.controls[1]=max(59,m.controls[1]);m.pro.sub=max(44,m.pro.sub);m[.low]=23
                changes.append(bsText("Глубокий бас"))
            }
        }
        if contains("ближ","вокал","реч","голос","диалог","vocal","voice","dialogue","speech"){
            let down=contains("дальше","отдал","убрать вокал","тише голос","меньше вокал","без вокал","вокал назад","less vocal","distant vocal","less voice")
            m[.voice]=down ? -52:40
            if !down{m.controls[3]=max(m.controls[3],34)}
            changes.append(down ? bsText("Центр дальше"):bsText("Голос ближе"))
        }
        if contains("шир","простран","сцен","объем","wide","spatial","soundstage","narrow"){
            let narrow=contains("уже","суз","без простран","без расшир","не шир","меньше простран","narrow","less wide")
            m.controls[2]=narrow ? 95:121;m[.space]=narrow ? 0:32
            changes.append(narrow ? bsText("Узкая сцена"):bsText("Широкая сцена"))
        }
        if contains("тепл","мяг","винил","аналог","warm","vinyl"){m[.warmth]=44;changes.append(bsText("Мягкое тепло"))}
        if contains("воздух","детал","ясн","ярк","четк","чист","прозрач","air","detail","clarity"){
            m[.exciter]=24;m.eq[9]=max(1,m.eq[9]);m.controls[3]=max(36,m.controls[3])
            changes.append(bsText("Больше деталей"))
        }
        if contains("режет","режут","резал","резк","свист","сибил","шип","тарел","верх","смяг","песок","не ярк","меньше ярк","softer highs","cymbal","harsh","sibilan","less treble"){
            m.pro.ess=54;m.eq[8]=min(-1,m.eq[8]);m[.treble]=33;m[.exciter]=0
            changes.append(bsText("Мягкий верх"))
        }
        if contains("удар","атака","панч","ритм","драйв","punch","attack"){m.pro.punch=42;changes.append(bsText("Чёткая атака"))}
        if contains("ноч","потише","вечер","скачк","выровн","тихо","спать","night","quiet","evening"){
            m[.smart]=68;m[.middle]=28;m.controls[7]=3;changes.append(bsText("Тише пики"))
        }
        if line.split(whereSeparator:{!$0.isLetter}).contains(where:{$0.hasPrefix("зал")}) || contains("клуб","студи","концерт","эхо","hall","club","concert","studio","echo"){
            m[.size]=contains("студи","studio") ? 0:(contains("клуб","club") ? 1:2)
            m[.room]=contains("без эхо","no echo") ? 0:24;changes.append(m[.room]==0 ? bsText("Без отражений"):bsText("Отражения"))
        }
        return !changes.isEmpty && m.valid ? Self(mix:m,notes:changes):nil
    }
}
