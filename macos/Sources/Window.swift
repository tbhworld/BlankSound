import SwiftUI
import AppKit

enum Theme:String,CaseIterable {
    case china = "Кобальт", iris = "Ирис", tide = "Лагуна", amber = "Янтарь", rose = "Роза"
    var color: Color {
        switch self {
        case .china: Color.dual(0x225CE7,0x83B1FF)
        case .iris: Color.dual(0x6544CB,0xB59AFD)
        case .tide: Color.dual(0x008076,0x58DBCF)
        case .amber: Color.dual(0xB85804,0xFFB572)
        case .rose: Color.dual(0xBA3767,0xFF92BC)
        }
    }
    static var current: Theme { Theme(rawValue:UserDefaults.standard.string(forKey:"porcelain.accent") ?? "") ?? .china }
}
extension Color {
    init(rgb:Int) {
        self.init(.sRGB,red:Double((rgb>>16)&255)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255)
    }
    static func dual(_ light:Int,_ dark:Int)->Color{
        Color(nsColor:NSColor(name:nil,dynamicProvider:{ a in
            let value = a.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? dark:light
            return NSColor(srgbRed:CGFloat((value>>16)&255)/255,green:CGFloat((value>>8)&255)/255,blue:CGFloat(value&255)/255,alpha:1)
        }))
    }
    static var porcelainAccent: Color { Theme.current.color }
    static let ink = dual(0x181B23,0xF5F6FA)
    static let muted = dual(0x606672,0xABB3C4)
    static let floor = dual(0xFCFCFE,0x17181C)
    static let tile = dual(0xFFFFFF,0x22242B)
    static let ice = dual(0x398FE2,0xAEDCFF)
    static let edge = Color.ink.opacity(0.115)
    static let softFill = dual(0xEFF1F5,0x30333C)
}
extension View {
    func panel(_ r:CGFloat = 18) -> some View {
        background(RoundedRectangle(cornerRadius:r,style:.continuous).fill(Color.tile))
            .overlay(RoundedRectangle(cornerRadius:r,style:.continuous).strokeBorder(Color.edge))
    }
}
struct KeyStyle: ButtonStyle {
    var accent = false
    var small = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.system(size:small ? 13 : 14,weight:.medium))
            .padding(.horizontal,small ? 13 : 18).frame(height:small ? 33 : 39)
            .foregroundStyle(accent ? Color.floor : Color.ink)
            .background(RoundedRectangle(cornerRadius:10,style:.continuous).fill(accent ? Color.porcelainAccent : Color.softFill))
            .opacity(enabled ? (configuration.isPressed ? 0.67 : 1) : 0.44)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}
struct Signature: View {
    var body: some View {
        HStack(spacing:2.2) {
            ForEach(Array([8,15,22,12,17,8].enumerated()),id:\.offset) { _, h in
                Capsule().fill(Color.porcelainAccent).frame(width:2.5,height:CGFloat(h))
            }
        }
    }
}
struct NavItem: View {
    let name:String
    let icon:String
    var active = false
    var wide = false
    let tap:()->Void
    @State private var hovered = false
    var body:some View {
        Button(action:tap) {
            HStack(spacing:wide ? 13:7) {
                Image(systemName:icon).font(.system(size:wide ? 16:14)).frame(width:20,height:22)
                Text(name).font(.system(size:wide ? 15:13,weight:.medium))
                if wide { Spacer() }
            }.foregroundStyle(active ? Color.porcelainAccent : (wide ? Color.ink:Color.muted))
                .padding(.horizontal,wide ? 14:10).frame(height:wide ? 42:35)
                .background(RoundedRectangle(cornerRadius:11,style:.continuous).fill(active ? Color.porcelainAccent.opacity(0.09) : hovered ? Color.ink.opacity(0.055) : .clear))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hovered = $0}.accessibilityAddTraits(active ? .isSelected:[])
    }
}
struct HeadphoneArt: View {
    @Bindable var m:Session
    @AppStorage("product.xm5Photo") private var photo = false
    @Environment(\.colorScheme) private var scheme
    private static let image = Bundle.main.url(forResource:"XM5",withExtension:"png").flatMap{NSImage(contentsOf:$0)}

    var body:some View {
        let model = m.headset
        let mesh = HeadphoneMesh.load(model)
        let selected = mesh?.finish(m.finishID)
        let hasPhoto = model == .xm5 && selected?.id == "black" && Self.image != nil
        VStack(spacing:4) {
            ZStack {
                Circle().strokeBorder(.white.opacity(scheme == .dark ? 0.14 : 0.85),lineWidth:1)
                Circle().fill(LinearGradient(colors:[Color.white.opacity(scheme == .dark ? 0.32 : 0.6),
                                                    Color.white.opacity(scheme == .dark ? 0.10 : 0.08)],
                                             startPoint:.topLeading,endPoint:.bottomTrailing))
                    .overlay(Circle().strokeBorder(.white.opacity(scheme == .dark ? 0.18 : 0.5))).padding(9)
                Ellipse().fill(EllipticalGradient(colors:[.black.opacity(0.16),.clear],endRadiusFraction:0.5))
                    .frame(width:154,height:24).offset(y:94)
                    .allowsHitTesting(false)
                if hasPhoto, photo, let image = Self.image {
                    Image(nsImage:image).resizable().interpolation(.high).scaledToFit().frame(width:241,height:212)
                        .rotationEffect(.degrees(-13)).shadow(color:.black.opacity(0.22),radius:9,y:11)
                        .accessibilityHidden(true)
                } else if mesh != nil {
                    Product(model:model,finishID:m.finishID,animate:true).frame(width:236,height:236)
                        .help(bsText("Вращайте мышью. Двойной щелчок вернёт исходный ракурс."))
                } else {
                    Image(systemName:"headphones").font(.system(size:72)).foregroundStyle(Color.muted)
                }
            }.frame(width:234,height:234)
            .overlay(alignment:.bottomTrailing) {
                if hasPhoto {
                    Button { photo.toggle() } label: {
                        Image(systemName:photo ? "cube":"photo").font(.system(size:14,weight:.medium))
                            .frame(width:31,height:31).foregroundStyle(Color.muted).background(Circle().fill(Color.tile.opacity(0.74)))
                    }.buttonStyle(.plain).help(photo ? bsText("Вращать 3D-модель"):bsText("Показать фото"))
                        .accessibilityLabel(photo ? bsText("Вращать 3D-модель"):bsText("Показать фото")).padding(4)
                }
            }
            if let mesh, mesh.finishes.count > 1 {
                HStack(spacing:4) {
                    ForEach(mesh.finishes) { finish in
                        let active = selected?.id == finish.id
                        Button {
                            if model == .xm5 { photo = false }
                            m.finishID = finish.id
                        } label: {
                            Circle().fill(Color(rgb:finish.colors["body"] ?? 0))
                                .overlay(Circle().strokeBorder(Color.ink.opacity(0.17)))
                                .frame(width:17,height:17)
                                .frame(width:25,height:25)
                                .overlay(Circle().strokeBorder(active ? Color.porcelainAccent : Color.clear,lineWidth:2))
                                .frame(width:29,height:29).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(finish.name).accessibilityLabel(finish.name)
                            .accessibilityAddTraits(active ? .isSelected:[])
                    }
                }.accessibilityElement(children:.contain).accessibilityLabel(bsText("Цвет наушников","Headphone color"))
            }
        }
    }
}
extension Session {
    var chargeSymbol:String {
        if state.charging { return "battery.100percent.bolt" }
        guard let level = state.battery else { return "battery.0percent" }
        let step = level == 0 ? 0 : min(100,((level+24)/25)*25)
        return "battery.\(step)percent"
    }
}
struct DevicePanel:View {
    @Bindable var m:Session
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:8) {
                Signature()
                Text("BlankSound").font(.system(size:18,weight:.semibold)).tracking(-0.65)
                Spacer()
            }.padding(.leading,80).frame(height:54)
            Spacer()
            HeadphoneArt(m:m)
            let title = Text(m.title).font(.system(size:27,weight:.semibold)).tracking(-0.95).lineLimit(1).minimumScaleFactor(0.7)
            if m.status == .demo {
                Menu {
                    ForEach(Headset.allCases) { h in
                        Button { m.select(h.id) } label: {
                            if h == m.headset { Label(h.title,systemImage:"checkmark") }
                            else { Text(h.title) }
                        }
                    }
                } label: {
                    HStack(spacing:6) {
                        title
                        Image(systemName:"chevron.down").font(.system(size:13,weight:.semibold)).foregroundStyle(Color.muted)
                    }.fixedSize()
                }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).foregroundStyle(Color.ink).fixedSize()
                    .padding(.top,8).help(bsText("Демо моделей"))
            } else {
                title.padding(.top,8)
            }
            HStack(spacing:12) {
                HStack(spacing:7) {
                    if m.connecting { ProgressView().controlSize(.small) }
                    else { Circle().fill(m.ready ? Color.porcelainAccent:Color.muted).frame(width:7,height:7) }
                    Text(bsText(m.status.rawValue))
                }.foregroundStyle(m.status == .demo ? Color.porcelainAccent : .muted)
                if let codec = m.state.codec {
                    Text(codec).font(.system(size:11,weight:.medium)).tracking(0.4).foregroundStyle(Color.muted)
                        .padding(.horizontal,6).padding(.vertical,3).overlay(RoundedRectangle(cornerRadius:6).strokeBorder(Color.edge))
                }
                if m.state.battery != nil && (m.headset.isSony || m.headset.isMax) {
                    HStack(spacing:5) {
                        Image(systemName:m.chargeSymbol).font(.system(size:16))
                        Text(m.batteryText)
                    }.help(m.batteryEstimate.help)
                }
            }.font(.system(size:13)).lineLimit(1).padding(.top,11)
            if m.headset.isPods && !m.headset.isMax {
                PodLevels(report:m.podReport).padding(.top,10)
            }
            if m.ready, let start = m.connectedAt {
                VStack(spacing:6) {
                    if m.state.battery != nil {
                        HStack(spacing:5) {
                            Image(systemName:m.state.charging ? "bolt.fill" : "clock")
                            Text(m.batteryEstimate.title)
                        }.font(.system(size:13,weight:.medium)).help(m.batteryEstimate.help)
                    }
                    TimelineView(.periodic(from:start,by:1)) { context in
                        Text(bsText("На связи  \(BatteryRuntime.elapsed(context.date.timeIntervalSince(start)))","Connected  \(BatteryRuntime.elapsed(context.date.timeIntervalSince(start)))"))
                            .font(.system(size:12)).monospacedDigit().foregroundStyle(Color.muted)
                    }.help(bsText("С момента подключения к BlankSound. Счётчик обнуляется при переподключении или перезапуске приложения."))
                }.padding(.top,13)
            }
            if m.status == .demo {
                Button(bsText("Выйти из демо")){m.primary()}.buttonStyle(KeyStyle(small:true)).padding(.top,16)
            } else if !m.ready && !m.connecting {
                Text(m.hint).multilineTextAlignment(.center).lineSpacing(1).font(.system(size:12))
                    .foregroundStyle(Color.muted).padding(.top,11).padding(.horizontal,9).fixedSize(horizontal:false,vertical:true)
                HStack(spacing:10) {
                    Button(m.actionTitle){m.primary()}.buttonStyle(KeyStyle(accent:true,small:true))
                    Button(bsText("Демо")){m.demo()}.buttonStyle(.plain).disabled(m.studio.pending || m.studio.active)
                }.padding(.top,11)
            }
            Spacer()
            NavItem(name:bsText("Устройства"),icon:"laptopcomputer",active:m.tab == 3,wide:true){m.tab = m.tab == 3 ? 0 : 3}
            NavItem(name:bsText("Настройки"),icon:"slider.horizontal.3",active:m.tab == 4,wide:true){m.tab = m.tab == 4 ? 0 : 4}
            Spacer().frame(height:19)
        }.padding(.horizontal,20).frame(width:312,height:WindowSize.h)
            .background(LinearGradient(colors:[Color.dual(0xEDEEF1,0x24262E),Color.dual(0xE3E7ED,0x1C1D22)],startPoint:.topLeading,endPoint:.bottomTrailing))
            .overlay(alignment:.trailing){Rectangle().fill(Color.edge).frame(width:1)}
    }
}
enum WindowSize {
    static let w:CGFloat = 992
    static let h:CGFloat = 662
}
struct Root: View {
    @Bindable var m:Session
    @AppStorage("porcelain.accent") var accent = Theme.china.rawValue
    @AppStorage("graphite") var graphite=false
    var dark:Bool {graphite || CommandLine.arguments.contains("--graphite")}
    @AppStorage(BSLanguage.key) var language = BSLanguage.initial
    var pages:[String] { [bsText("Звук"),bsText("Студия"),bsText("Профили"),bsText("Устройства"),bsText("Настройки")] }
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        HStack(spacing:0) {
            DevicePanel(m:m)
            VStack(spacing:0) {
                HStack(spacing:4) {
                    if m.tab != 0 {
                        Button {m.tab = 0} label: {
                            Image(systemName:"chevron.left").font(.system(size:16,weight:.semibold))
                                .frame(width:31,height:31).background(Circle().fill(Color.softFill))
                        }.buttonStyle(.plain).accessibilityLabel(bsText("Звук")).help(bsText("Вернуться к звуку")).padding(.trailing,7)
                    }
                    Text(pages[m.tab]).font(.system(size:31,weight:.bold)).tracking(-1).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if m.tab == 1 {
                        HStack(spacing:2){
                            Button(bsText("Основной")){m.studio.lab=false;m.studio.proMode=false}.buttonStyle(Segment(selected:!m.studio.lab && !m.studio.proMode))
                            Button("Pro"){m.studio.lab=false;m.studio.proMode=true}.buttonStyle(Segment(selected:!m.studio.lab && m.studio.proMode))
                            Button(bsText("Инструменты")){m.studio.lab=true}.buttonStyle(Segment(selected:m.studio.lab))
                        }.padding(3).background(Color.softFill,in:RoundedRectangle(cornerRadius:11))
                            .disabled(m.studio.test != nil).padding(.trailing,8)
                    }
                    if m.tab != 1 { NavItem(name:bsText("Студия"),icon:"waveform"){m.tab = 1} }
                    if m.headset.isSony && m.tab != 2 { NavItem(name:bsText("Профили"),icon:"square.stack"){m.tab = 2} }
                }.frame(height:46).padding(.top,26).padding(.bottom,17)
                Group {
                    if m.tab == 0 && !m.headset.isSony { OutputPanel(m:m) }
                    else if m.tab == 0 { Sound(m:m) }
                    else if m.tab == 1 { StudioPane(m:m,studio:m.studio) }
                    else if m.tab == 2 { Profiles(m:m) }
                    else if m.tab == 3 { DeviceList(m:m) }
                    else { SettingsPane(m:m) }
                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
                HStack(spacing:8) {
                    if m.busy || m.connecting { ProgressView().controlSize(.small) }
                    if !m.error.isEmpty { Image(systemName:"exclamationmark.triangle") }
                    Text(m.error.isEmpty ? footnote : m.error).lineLimit(2)
                    Spacer()
                    if !m.error.isEmpty { Button { m.error = "" } label: { Image(systemName:"xmark") }.buttonStyle(.plain) }
                }.font(.system(size:12)).foregroundStyle(m.error.isEmpty ? Color.muted : Color(rgb:0xA83A0C)).frame(height:44)
            }.padding(.horizontal,36)
        }.frame(width:WindowSize.w,height:WindowSize.h).background(Color.floor)
        .foregroundStyle(Color.ink).tint(Theme(rawValue:accent)?.color ?? .porcelainAccent)
        .id(accent + language)
        .onChange(of:language) { _,_ in
            (NSApp.delegate as? BlankSound)?.refreshLanguage()
        }
        .environment(\.colorScheme,dark ? .dark:.light)
        .onChange(of:dark,initial:true){_,value in
            (NSApp.delegate as? BlankSound)?.window?.appearance=NSAppearance(named:value ? .darkAqua:.aqua)
        }.animation(reduce ? nil : .easeInOut(duration:0.16),value:m.tab)
        .sheet(isPresented:$m.showSave) { SavePanel(m:m) }
        .alert(bsText("Изменить подключение к двум устройствам?"),isPresented:$m.confirmMulti) {
            Button(bsText("Отмена"),role:.cancel){}
            Button(bsText("Изменить")) { if let value = m.state.features[.multi] { m.apply(.flag(.multi,!value)) } }
        } message: { Text(bsText("Наушники могут ненадолго отключиться. После подключения проверьте состояние переключателя.")) }
    }
    var footnote:String {
        if m.status == .demo { return m.hint }
        if let wanted = m.pendingMode { return bsText("Переключаем режим на «\(bsText(wanted.rawValue))»…","Switching to “\(bsText(wanted.rawValue))”…") }
        if !m.headset.isSony && m.tab == 0 {
            if !m.studio.info.isEmpty { return m.studio.info }
            if m.studio.pending { return bsText("Ожидаем ответ macOS. При первом запуске проверьте запрос доступа к системному аудио.") }
            return m.studio.active ? bsText("Настройки сохраняются для этого выхода. Звук обрабатывается на Mac.","Settings are saved for this output. Sound is processed on your Mac.") : bsText("Включите обработку звука Mac, чтобы услышать изменения.","Turn on Mac audio processing to hear your changes.")
        }
        if m.tab == 2 { return bsText("Профили хранятся на этом Mac. Откройте профиль, чтобы применить его.") }
        if m.tab == 1 {
            if m.studio.pending{return bsText("Ожидаем ответ macOS. При первом запуске проверьте запрос доступа к системному аудио.")}
            if !m.studio.info.isEmpty {return m.studio.info}
            if m.studio.original {return bsText("Оригинал с выравниванием громкости. Защита от перегрузки остаётся включённой.")}
            if m.studio.runningModel == nil && m.status == .demo {return bsText("Деморежим. Для обработки звука подключите наушники и выйдите из демо.")}
            if (m.studio.runningModel ?? m.headset).measurement == nil { return bsText("Для этой модели нет профиля AutoEQ. Остальные эффекты доступны.") }
            if m.studio.routeKey != nil {return bsText("Активна привязка Sony. Изменения сохраняются в ней. Кнопки A и B возвращают обычные настройки.")}
            if let c = m.state.curve, c.id != 0 {
                if m.studio.followSony && c.valid && m.state.eqAvailable {
                    return "Sony · " + c.title + bsText("   ·   Движок учитывает усиление наушников. Настройки на вкладке Sony.")
                }
                return bsText("Включён эквалайзер Sony. Обработка Mac применяется вместе с ним.")
            }
            return m.studio.active ? bsText("Обработка на этом Mac. Лимитер всегда включён. Аудио не сохраняется.") : bsText("При включении Студии macOS может запросить доступ к системному аудио.")
        }
        if m.tab == 4 { return  "BlankSound "+AppUpdates.version+"   ·   Signature Edition   ·   " + (dark ? bsText("Графит"):bsText("Фарфор")) }
        if !m.ready { return bsText("Подключите наушники для управления. Профили можно редактировать без них.") }
        if m.tab == 3 { return bsText("Набор функций зависит от модели и прошивки.") }
        if m.eqDraft == nil, let curve = m.state.curve, curve.id != 0, !curve.valid { return bsText("Наушники не передали уровни пресета. Для ручной настройки доступна нулевая кривая.") }
        return m.eqDraft == nil ? "" : bsText("Чтобы сохранить звук на наушниках, нажмите «Применить».")
    }
}
