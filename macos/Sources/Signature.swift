import Foundation
enum SignatureFX:Int,CaseIterable {
    case adaptive,exciter,low,middle,treble,space,room,size,warmth,smart,voice,match,impulse
    var name:String {[bsText("Адаптивный EQ"),bsText("Эксайтер"),bsText("Низкие"),bsText("Средние"),bsText("Высокие"),bsText("Пространство"),bsText("Отражения"),bsText("Помещение"),bsText("Теплота"),bsText("Автогромкость"),bsText("Вокал"),bsText("Сходство с треком"),bsText("Свёртка")][rawValue]}
    var limits:ClosedRange<Int> {self == .size ? 0...2 : (self == .voice ? -100...100:0...100)}
    var tip:String {[
        bsText("Плавно корректирует баланс трёх диапазонов с учётом текущей музыки."),
        bsText("Добавляет верхние гармоники инструментам и голосу."),
        bsText("Сдерживает громкие ноты баса в нижней полосе."),
        bsText("Сжимает динамику средней полосы, включая голос."),
        bsText("Сглаживает громкие звуки верхней полосы."),
        bsText("Расширяет стереосцену с помощью задержек и частотной коррекции."),
        bsText("Добавляет затухающие отражения выбранного помещения."),
        bsText("Размер определяет задержки и время затухания."),
        bsText("Мягкое асимметричное насыщение и приглушение верха."),
        bsText("Плавно ослабляет громкие фрагменты без изменения системной громкости."),
        bsText("Приближает или отдаляет голос и другие инструменты в центре стереопанорамы."),
        bsText("Сближает баланс частот с выбранной записью. До ±4 дБ на полосу."),
        bsText("Подмешивает результат свёртки с загруженным импульсом.")
    ][rawValue]}
}
extension Mix {
    subscript(_ effect:SignatureFX)->Int {
        get {signature[effect.rawValue]}
        set {signature[effect.rawValue]=min(effect.limits.upperBound,max(effect.limits.lowerBound,newValue))}
    }
    static let clearSignature=Array(repeating:0,count:SignatureFX.allCases.count)
}
extension SoundMode {
    init(_ title:String,_ hint:String,_ symbol:String,_ base:String,_ settings:[Int],_ shape:[Int]=[]) {
        name=title;self.hint=hint;icon=symbol
        var sound=Self.classics.first{$0.name==base}!.mix
        sound.signature=settings+[0,0]
        if shape.count==10{sound.eq=shape}
        mix=sound
    }
    static var groups:[String] { [bsText("Все"),bsText("Классика"),bsText("Характер"),bsText("Клуб"),bsText("Сцена")] }
    static let catalog=classics + colors + beats + venues
    // Adaptive, exciter, 3-band compression, spatial, room, size, warmth, leveler, center.
    static let colors:[SoundMode]=[
        .init("Obsidian","Тёмный бас","moon.stars","Deep Bass",[24,0,31,9,16,14,0,0,36,0,6],[1,1,0,-1,0,0,0,0,-2,-1]),
        .init("Crystal","Светлые детали","diamond","Hi-Fi",[18,32,8,0,18,16,0,0,0,0,8],[0,0,0,-1,0,0,0,0,1,1]),
        .init("Velvet","Мягкая середина","cloud","Acoustic",[18,0,7,10,26,6,0,0,54,10,12],[0,1,1,0,0,0,0,-1,-1,0]),
        .init("Midnight","После полуночи","moon","Night",[22,6,18,29,30,18,13,1,21,48,9]),
        .init("Vinyl","Тёплый аналог","record.circle","Acoustic",[0,0,12,10,10,0,4,0,62,0,0],[0,0,1,1,0,0,0,0,-1,-2]),
        .init("Audiophile","Малая коррекция","waveform","Reference",[0,0,0,0,0,0,0,0,0,0,3],[0,0,0,0,0,0,0,0,0,1]),
        .init("Silk","Мягкий верх","wind","Hi-Fi",[19,0,8,6,44,0,0,0,28,5,0],[0,0,0,0,0,0,0,-1,-2,-1]),
        .init("Amber","Глубина и тепло","sun.horizon","Hi-Fi",[12,8,11,0,14,10,6,0,42,0,4],[0,0,1,1,0,0,0,0,-1,0]),
        .init("Focus","Для работы","headphones","Night",[35,0,18,15,28,0,0,0,16,62,-14])
    ]
    static let beats:[SoundMode]=[
        .init("Tokyo Drift","Фонк и скорость","bolt","Electronic",[20,21,33,12,24,15,0,0,21,16,0],[2,1,0,-1,0,0,1,0,0,1]),
        .init("Warehouse","Глубокое техно","building.2","Electronic",[13,7,22,10,12,25,24,1,20,0,-8],[1,2,0,-1,0,0,0,0,0,0]),
        .init("Submarine","Самый низ","water.waves","Deep Bass",[8,0,28,8,0,10,0,0,8,0,-5],[2,0,-1,0,0,0,0,0,0,0]),
        .init("Bounce","Хип-хоп и бочка","speaker.wave.3","Deep Bass",[34,14,42,14,15,10,0,0,19,8,22]),
        .init("Neon","Синтвейв","lightspectrum.horizontal","Electronic",[21,30,17,9,12,38,10,1,18,0,5]),
        .init("Pulse","Быстрая атака","waveform.path.ecg","Electronic",[18,14,17,7,16,0,0,0,0,0,0],[1,0,1,-1,0,0,1,1,0,0]),
        .init("Garage","Гитарный драйв","guitars","Concert",[24,10,20,12,20,12,7,0,41,12,9]),
        .init("Disco","Танцевальный грув","music.note","Hi-Fi",[28,18,27,15,14,20,8,0,23,10,8],[0,1,1,-1,0,1,0,0,1,0]),
        .init("Lo-Fi","Биты на фоне","cup.and.saucer","Night",[12,0,29,25,30,7,8,0,65,41,-5],[0,1,1,0,1,0,-1,-2,-2,-3])
    ]
    static let venues:[SoundMode]=[
        .init("Grand Hall","Большой зал","building.columns","Concert",[6,6,0,0,4,20,36,2,6,0,0]),
        .init("Unplugged","Живые струны","guitars","Acoustic",[13,9,0,0,5,8,9,0,9,0,7]),
        .init("Cinematic","Масштаб кино","film","Cinema",[21,8,20,12,10,48,19,2,8,26,24]),
        .init("Front Row","Первый ряд","music.mic","Vocal",[15,12,12,6,16,17,11,1,21,0,36]),
        .init("Jazz Club","Камерный джаз","pianokeys","Acoustic",[10,3,7,0,9,13,23,1,34,0,9]),
        .init("Chamber","Струнный квартет","music.quarternote.3","Reference",[0,8,0,0,0,16,16,1,9,0,0]),
        .init("Dialogue","Речь в фильмах","captions.bubble","Vocal",[33,8,37,35,25,0,0,0,0,64,46]),
        .init("Arena","Игры и панорама","gamecontroller","Cinema",[20,20,26,13,14,38,0,0,0,18,12],[-1,-1,0,0,0,0,1,1,0,0]),
        .init("Orchestra","Симфонический зал","music.note.list","Reference",[7,4,0,0,3,20,22,2,7,0,4],[0,1,0,0,0,0,0,0,0,0])
    ]
}
