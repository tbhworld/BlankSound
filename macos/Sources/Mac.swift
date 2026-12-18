import AppKit
import SwiftUI
import Carbon.HIToolbox
import ServiceManagement

@MainActor final class Hotkeys {
    private var refs = [EventHotKeyRef]()
    private var handler:EventHandlerRef?
    private var local:Any?
    private let codes = [kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_B]
    var onKey:((Int)->Void)?
    func activate(_ yes:Bool) -> Bool {
        refs.forEach{UnregisterEventHotKey($0)}
        refs.removeAll()
        if let local { NSEvent.removeMonitor(local); self.local = nil }
        if let handler { RemoveEventHandler(handler); self.handler = nil }
        guard yes else { return true }
        var type = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(),{_,event,ptr in
            guard let ptr, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&key)
            guard status == noErr,key.signature == 0x42534E44 else { return OSStatus(eventNotHandledErr) }
            let target = Unmanaged<Hotkeys>.fromOpaque(ptr).takeUnretainedValue()
            let id = Int(key.id)
            Task { @MainActor in target.onKey?(id) }
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
        guard status == noErr else { return false }
        for (i,key) in codes.enumerated() {
            var ref:EventHotKeyRef?
            let result = RegisterEventHotKey(UInt32(key),UInt32(optionKey | cmdKey),EventHotKeyID(signature:0x42534E44,id:UInt32(i)),GetApplicationEventTarget(),0,&ref)
            if let ref,result == noErr { refs.append(ref) }
            else { _ = activate(false); return false }
        }
        local = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, event.modifierFlags.intersection([.command,.option,.control,.shift]) == [.command,.option],
                let index = self.codes.firstIndex(of:Int(event.keyCode)) else { return event }
            if !event.isARepeat { self.onKey?(index) }
            return nil
        }
        return true
    }
}

struct FloatingCard:View {
    @Bindable var m:Session
    let label:String
    var compact:Bool = false
    var show:()->Void
    @AppStorage("graphite") var graphite=false
    @AppStorage("porcelain.accent") var accent = Theme.china.rawValue
    var body:some View {
        VStack(spacing:8) {
            HStack(spacing:10) {
                Product(model:m.headset,finishID:m.finishID,animate:true).frame(width:compact ? 82:108,height:compact ? 82:108)
                VStack(alignment:.leading,spacing:6) {
                    Text(label.isEmpty ? bsText(m.status.rawValue) : label).font(.system(size:12,weight:.medium)).foregroundStyle(Color.porcelainAccent)
                    Text(m.title).lineLimit(1).font(.system(size:18,weight:.semibold))
                    HStack(spacing:6) {
                        Image(systemName:m.chargeSymbol); Text(m.batteryText)
                        if m.ready, m.state.battery != nil { Text("·"); Text(m.batteryEstimate.text) }
                    }.font(.system(size:12)).foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.82)
                    if !compact,let mode = m.modeTitle { Text(mode).font(.system(size:12)) }
                }
                Spacer(minLength:0)
                if compact {
                    Button(action:show) { Image(systemName:"arrow.up.right").frame(width:22,height:32) }.buttonStyle(.plain)
                }
            }
            if compact {
                HStack(spacing:7) {
                    if !m.headset.isSony {
                        ForEach(m.podModes,id:\.self) { mode in
                            Button { m.setPodMode(mode) } label: { Image(systemName:mode.symbol).frame(width:30) }
                                .buttonStyle(KeyStyle(accent:m.controls?.mode == mode,small:true))
                                .disabled(m.controls?.writable != true).help(mode.name)
                        }
                        if m.podModes.isEmpty { Button(bsText("Студия")) { m.tab = 1; show() }.buttonStyle(KeyStyle(small:true)) }
                    } else {
                        ForEach(Listening.allCases,id:\.self) { mode in
                            Button { m.mode(mode) } label: { Image(systemName:mode.icon).frame(width:42).font(.system(size:15)) }
                                .buttonStyle(KeyStyle(accent:m.state.noise?.mode == mode,small:true))
                                .disabled(!m.supports(mode)).help(bsText(mode.rawValue))
                        }
                }
                }
            }
        }.padding(.horizontal,13).padding(.vertical,10)
        .frame(width:compact ? 298:340,height:compact ? 150:139)
        .background(LinearGradient(colors:[(Theme(rawValue:accent)?.color ?? .porcelainAccent).opacity(0.09),.clear],startPoint:.topLeading,endPoint:.bottomTrailing))
        .background(Color.floor.opacity(0.92)).background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius:25,style:.continuous)).panel(25).preferredColorScheme(graphite ? .dark:.light)
    }
}
@MainActor final class Floating {
    var widget:NSPanel?
    var toast:NSPanel?
    var dismissal:Task<Void,Never>?
    private func panel(_ model:Session,_ title:String,_ small:Bool,show:@escaping ()->Void) ->NSPanel {
        let w = NSPanel(contentRect:.init(x:0,y:0,width:small ? 298:340,height:small ? 150:139),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        w.title = small ? bsText("BlankSound · Виджет"):bsText("BlankSound · Событие")
        w.isFloatingPanel = !small; w.hidesOnDeactivate = false; w.isReleasedWhenClosed = false
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = true
        w.level = small ? NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))+1):.popUpMenu
        w.ignoresMouseEvents = !small
        w.isMovableByWindowBackground = small
        w.collectionBehavior = [.canJoinAllSpaces,.stationary,.ignoresCycle]
        let card = NSHostingView(rootView:FloatingCard(m:model,label:title,compact:small,show:show))
        w.contentView = card
        return w
    }
    func widget(_ enabled:Bool,_ model:Session,open:@escaping ()->Void) {
        widget?.orderOut(nil); widget = nil
        guard enabled,let frame = NSScreen.main?.visibleFrame else { return }
        let w = panel(model,"",true,show:open)
        w.setFrameTopLeftPoint(.init(x:frame.maxX-322,y:frame.maxY-20))
        _ = w.setFrameAutosaveName("BlankSoundDesk")
        widget = w; w.orderFrontRegardless()
    }
    func notify(_ model:Session,_ text:String) {
        guard let frame = NSScreen.main?.visibleFrame else { return }
        dismissal?.cancel()
        toast?.orderOut(nil)
        let w = panel(model,text,false) {}
        toast = w
        let pos = NSPoint(x:frame.midX-170,y:frame.maxY-153)
        w.setFrameOrigin(.init(x:pos.x,y:pos.y+24))
        w.alphaValue = 0; w.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0:0.36
            ctx.timingFunction = CAMediaTimingFunction(name:.easeOut)
            w.animator().setFrameOrigin(pos); w.animator().alphaValue = 1
        }
        dismissal = Task {
            try? await Task.sleep(for:.seconds(3.6))
            guard !Task.isCancelled else { return }
            NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.26; w.animator().alphaValue = 0 } completionHandler: { w.orderOut(nil) }
        }
    }
}
struct SettingsPane:View {
    @Bindable var m:Session
    @AppStorage("graphite") var graphite=false
    @AppStorage("porcelain.accent") var accent = Theme.china.rawValue
    @AppStorage(BSLanguage.key) var language = BSLanguage.initial
    @AppStorage("connectCards") var cards = true
    @AppStorage("modeCards") var modes = true
    @AppStorage("batteryCards") var battery = true
    @AppStorage("desktopPanel") var desktop = false
    @AppStorage("globalKeys") var keys = false
    @State var login = SMAppService.mainApp.status == .enabled
    private var app:BlankSound? { NSApp.delegate as? BlankSound }
    var body:some View {
        VStack(spacing:14) {
            HStack {
                Picker(bsText("Тема"),selection:$graphite){
                    Text(bsText("Фарфор")).tag(false); Text(bsText("Графит")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width:185)
                Spacer()
                Picker(bsText("Язык"),selection:$language){
                    Text("RU").tag("ru")
                    Text("EN").tag("en")
                }.pickerStyle(.segmented).labelsHidden().frame(width:98).help(bsText("Язык"))
                Spacer()
                ForEach(Theme.allCases,id:\.self) { theme in
                    Button { accent = theme.rawValue } label: {
                        Circle().fill(theme.color).frame(width:24,height:24).overlay {
                            if accent == theme.rawValue { Image(systemName:"checkmark").font(.system(size:11,weight:.bold)).foregroundStyle(Color.floor) }
                        }
                    }.buttonStyle(.plain).help(bsText(theme.rawValue)).accessibilityLabel(bsText(theme.rawValue))
                }
            }.padding(.horizontal,22).frame(height:65).panel()
            VStack(spacing:9) {
                HStack {
                    Label(bsText("Уведомления"),systemImage:"bell").font(.system(size:16,weight:.semibold))
                    Spacer()
                    Button(bsText("Показать пример")) { app?.floating.notify(m,bsText("Предпросмотр")) }.buttonStyle(KeyStyle(small:true))
                }
                row(bsText("Показывать окно при подключении"),$cards)
                row(bsText("Сообщать о смене режима наушников"),$modes)
                row(bsText("Предупреждать о заряде 20% и ниже"),$battery)
            }.padding(.horizontal,22).frame(height:161).panel()
            VStack(spacing:8) {
                row(bsText("Виджет рабочего стола"),Binding(get:{desktop},set:{ desktop = $0; app?.setWidget($0) }))
                row(bsText("Запускать при входе на Mac"),Binding(get:{login},set:{ on in
                    Task {
                        do {
                            if on { try SMAppService.mainApp.register() }
                            else { try await SMAppService.mainApp.unregister() }
                            login = SMAppService.mainApp.status == .enabled
                            if on && !login { m.error = bsText("Разрешите вход в «Основные» → «Объекты входа и расширения».") }
                        } catch { m.error = bsText("Автозапуск недоступен. Перенесите приложение в «Программы» и повторите.") }
                    }
                })).disabled(m.status == .demo)
                row(bsText("Глобальные сочетания клавиш"),Binding(get:{keys},set:{ yes in keys = app?.setHotkeys(yes) == true && yes }))
                HStack {
                    Text(bsText("⌥⌘1   Шумоподавление     ⌥⌘2   Прозрачность     ⌥⌘3   Выкл.     ⌥⌘B   Окно")).font(.system(size:12)).foregroundStyle(Color.muted)
                    Spacer()
                }
                Divider()
                HStack {
                    Text(bsText("Команды macOS")).font(.system(size:13,weight:.medium))
                    Spacer()
                    Menu(bsText("Скопировать URL")) {
                            ForEach(Listening.allCases.indices,id:\.self) { i in
                            Button(bsText(Listening.allCases[i].rawValue)) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("blanksound://"+["anc","ambient","off"][i],forType:.string)
                            }
                        }
                    }.fixedSize()
                }
                Divider()
                UpdateRow()
            }.padding(.horizontal,22).frame(height:266).panel()
        }.frame(height:520)
    }
    func row(_ title:String,_ toggle:Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.system(size:13.5,weight:.medium))
            Spacer()
            Toggle(title,isOn:toggle).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}
