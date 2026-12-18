import AppKit
import SwiftUI

@main @MainActor
final class BlankSound: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = BlankSound()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
    let model = Session()
    let floating = Floating()
    let keys = Hotkeys()
    private var pendingMode:Listening?
    func setWidget(_ on:Bool) {
        floating.widget(on,model) { [weak self] in self?.show() }
    }
    func setHotkeys(_ on:Bool) -> Bool {
        let ok = keys.activate(on)
        if !ok { model.error = bsText("Сочетание занято. Горячие клавиши не включены.") }
        return ok
    }
    func openMode(_ mode:Listening) {
        pendingMode = mode
        Task {
            for _ in 0..<90 {
                guard pendingMode == mode else { return }
                if model.status == .connected {
                    if model.supports(mode) { model.mode(mode) }
                    else { model.error = bsText("Эта модель не передала параметры шумоподавления.") }
                    pendingMode = nil; return
                }
                try? await Task.sleep(for:.milliseconds(200))
            }
            if pendingMode == mode { pendingMode = nil; model.error = bsText("Для команды нужно подключение к наушникам.") }
        }
    }
    func application(_ application:NSApplication, open urls:[URL]) {
        guard let url = urls.first,url.scheme == "blanksound",let host = url.host,let i = ["anc","ambient","off"].firstIndex(of:host) else { return }
        openMode(Listening.allCases[i])
    }
    func refreshLanguage() {
        installMenus()
        menuNeedsUpdate(quick)
        if floating.widget != nil { setWidget(true) }
    }
    private func installMenus() {
        let top = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = top.addItem(withTitle:title,action:nil,keyEquivalent:"")
            let sub = NSMenu(title:title); item.submenu = sub; return sub
        }
        let app = menu("BlankSound")
        app.addItem(withTitle:bsText("О BlankSound"),action:#selector(about),keyEquivalent:"").target = self
        app.addItem(withTitle:bsText("Проверить обновления…","Check for Updates…"),action:#selector(checkForUpdates),keyEquivalent:"").target = self
        app.addItem(withTitle:bsText("Лицензии"),action:#selector(license),keyEquivalent:"").target = self
        app.addItem(.separator())
        app.addItem(withTitle:bsText("Скрыть BlankSound"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:bsText("Завершить BlankSound"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit = menu(bsText("Правка"))
        for (t,a,k) in [(bsText("Отменить"),"undo:","z"),(bsText("Вырезать"),"cut:","x"),(bsText("Скопировать"),"copy:","c"),(bsText("Вставить"),"paste:","v"),(bsText("Выбрать всё"),"selectAll:","a")] {
            edit.addItem(withTitle:t,action:Selector(a),keyEquivalent:k)
        }
        let device = menu(bsText("Наушники"))
        device.delegate = self
        let win = menu(bsText("Окно"))
        win.addItem(withTitle:bsText("Показать BlankSound"),action:#selector(show),keyEquivalent:"1").target = self
        win.addItem(withTitle:bsText("Свернуть"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        win.addItem(withTitle:bsText("Закрыть"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu = top
        menuNeedsUpdate(device)
    }
    var window: NSWindow!
    var item: NSStatusItem!
    var quick = NSMenu()
    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults:["connectCards":true,"modeCards":true,"batteryCards":true])
        keys.onKey = { [weak self] id in
            guard let self else { return }
            if id == 3 { self.show() }
            else if Listening.allCases.indices.contains(id) { self.model.mode(Listening.allCases[id]) }
        }
        model.signal = { [weak self] message in
            let key = message == bsText("Подключены") ? "connectCards" : (message.hasPrefix(bsText("Низкий заряд")) ? "batteryCards":"modeCards")
            guard let self,UserDefaults.standard.bool(forKey:key) else { return }
            self.floating.notify(self.model,message)
        }
        installMenus()
        quick.delegate = self
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName:"headphones",accessibilityDescription:"BlankSound")
        item.button?.toolTip = "BlankSound"
        item.menu = quick
        menuNeedsUpdate(quick)
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:WindowSize.w,height:WindowSize.h),styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.title = "BlankSound"
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        let titleTools = NSToolbar(identifier:"BlankSoundTitle")
        window.toolbar = titleTools
        window.toolbarStyle = .unifiedCompact
        window.appearance = NSAppearance(named:.aqua)
        window.backgroundColor = NSColor(Color.floor)
        let host = NSHostingView(rootView: Root(m:model).ignoresSafeArea())
        host.sizingOptions = []
        window.contentView = host
        window.center()
        show()
        #if QA
        model.start(test:true)
        if CommandLine.arguments.contains("--demo") || CommandLine.arguments.count == 1 { model.demo() }
        if let arg=CommandLine.arguments.first(where:{$0.hasPrefix("--test-play=")}) {
            Task{
                let player=model.studio.player
                player.urls=[URL(fileURLWithPath:String(arg.dropFirst(12)))]
                player.select(0,autoplay:false)
                for _ in 0..<50 where !player.ready {try? await Task.sleep(for:.milliseconds(50))}
                precondition(player.ready && !player.playing && player.duration>3)
                player.seek(1.0);player.toggle()
                try? await Task.sleep(for:.milliseconds(750))
                precondition(player.position>1.1 && player.playing)
                player.toggle();precondition(!player.playing)
                player.close();print("OK · local player, duration, seek, playback, position, pause, close")
                NSApp.terminate(nil)
            }
        }
        if CommandLine.arguments.contains("--preview-mixer"){
            model.tab=1;model.studio.lab=true;model.studio.labPage=11
            model.studio.sources.channels=[ChannelRule(id:"sample.one",name:bsText("Музыка")),ChannelRule(id:"sample.two",name:bsText("Плеер"))]
            model.studio.sources.index=1
        }
        if CommandLine.arguments.contains("--preview-id") {
            model.tab=1;model.studio.page=3
            model.studio.test=ListeningTest(result:model.studio.mix)
        }
        if CommandLine.arguments.contains("--check-menu") {
            precondition(model.status == .demo)
            quick.delegate?.menuNeedsUpdate?(quick)
            precondition(quick.item(withTitle: bsText("Прозрачность"))?.state == .on)
            let mode = quick.indexOfItem(withTitle: bsText("Шумоподавление"))
            precondition(mode >= 0)
            quick.performActionForItem(at: mode)
            precondition(model.state.noise?.mode == .cancel)
            keys.onKey?(1)
            precondition(model.state.noise?.mode == .ambient)
            model.signal?(bsText("Подключены"))
            precondition(floating.toast?.isVisible == true)
            setWidget(true)
            precondition(floating.widget?.isVisible == true)
            setWidget(false)
            quick.delegate?.menuNeedsUpdate?(quick)
            guard let sub = quick.item(withTitle:bsText("Профили эквалайзера"))?.submenu else { fatalError() }
            precondition(sub.items.count >= 3)
            sub.performActionForItem(at:1)
            precondition(model.state.curve?.values == Preset.builtIn[1].values)
            model.primary()
            quick.delegate?.menuNeedsUpdate?(quick)
            precondition(quick.item(withTitle:bsText("Подключить")) != nil && quick.item(withTitle:bsText("Прозрачность")) == nil)
            print("OK · menu actions, profile, offline")
            NSApp.terminate(nil)
            return
        }
        if CommandLine.arguments.contains("--capture") {
            Task {
                let six = CommandLine.arguments.contains("--xm6")
                let requested = CommandLine.arguments.first { $0.hasPrefix("--model=") }
                    .flatMap { Headset(rawValue:String($0.dropFirst(8))) }
                if CommandLine.arguments.contains("--inspect-output") {
                    await model.previewCurrentOutput()
                    print(model.headset.rawValue,model.output?.sampleRate ?? 0,model.podReport?.battery ?? -1,model.controls?.mode.name ?? "—")
                } else { model.demo(requested ?? (six ? .xm6:.xm5)) }
                if let finish = CommandLine.arguments.first(where: { $0.hasPrefix("--finish=") }) {
                    model.finishID = String(finish.dropFirst(9))
                }
                let page = CommandLine.arguments.first(where: { $0.hasPrefix("--studio=") }).flatMap{Int($0.dropFirst(9))}
                model.tab = CommandLine.arguments.contains("--settings") ? 4 : (page == nil ? 0 : 1)
                if CommandLine.arguments.contains("--devices") { model.tab = 3 }
                if CommandLine.arguments.contains("--switch-language") {
                    let before = bsText("Наушники")
                    UserDefaults.standard.set(BSLanguage.code == "en" ? "ru":"en",forKey:BSLanguage.key)
                    try? await Task.sleep(for:.milliseconds(350))
                    precondition(before != bsText("Наушники"))
                    precondition(NSApp.mainMenu?.items.contains(where:{$0.title == bsText("Наушники")}) == true)
                    print("Language switched to", BSLanguage.code)
                }
                model.studio.page = min(4,page ?? 0)
                if page==2 {model.studio.proMode=true;model.studio.proPage=2}
                if let page,page>=10 {model.studio.lab=true;model.studio.labPage=page}
                else if page==7 {model.studio.page=7}
                else if let page,page>=5 {
                    model.studio.proMode=true;model.studio.proPage=page
                    if page==5 {
                        model.studio.editPro{$0.filters=[ParamBand(hz:80,gain:23,q:70,kind:1),ParamBand(hz:310,gain:-21,q:110,scope:1),ParamBand(hz:3600,gain:17,q:130,scope:2)]}
                        model.studio.bandSelection=1
                    }
                }
                if CommandLine.arguments.contains("--preview-signature"){
                    model.studio.group=2; model.studio.load(SoundMode.colors[1].mix)
                    model.studio.request=bsText("Глубокий бас, широкий звук, вокал ближе, чтобы тарелки не резали слух")
                    let mixer=model.studio.sources
                    mixer.channels=[ChannelRule(id:"demo.music",name:bsText("Музыка"),bands:[2,1,0,-1,-1,0,1,2,1,0],trim:-3)]
                }
                try? await Task.sleep(for:.milliseconds(750))
                host.layoutSubtreeIfNeeded()
                @MainActor func findProduct(_ view:NSView) -> ProductView? {
                    if let p = view as? ProductView { return p }
                    for sub in view.subviews { if let p = findProduct(sub) { return p } }
                    return nil
                }
                if let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) {
                    if let product = findProduct(host) {
                        let r = product.convert(product.bounds,to:host)
                        let scene = product.snapshot()
                        product.isHidden = true
                        host.cacheDisplay(in:host.bounds,to:rep)
                        product.isHidden = false
                        NSGraphicsContext.saveGraphicsState()
                        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
                        let rect = NSRect(x:r.minX,y:host.isFlipped ? host.bounds.height-r.maxY:r.minY,width:r.width,height:r.height)
                        scene.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1)
                        NSGraphicsContext.restoreGraphicsState()
                    } else {
                        host.cacheDisplay(in:host.bounds,to:rep)
                    }
                    let file = page.map { "studio-\($0)" } ?? requested?.rawValue ?? (six ? "xm6" : "xm5")
                    let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(file + ".png")
                    try? rep.representation(using:.png,properties:[:])?.write(to:url)
                }
                NSApp.terminate(nil)
            }
        }
        #else
        if UserDefaults.standard.bool(forKey:"globalKeys") && !setHotkeys(true) { UserDefaults.standard.set(false,forKey:"globalKeys") }
        if UserDefaults.standard.bool(forKey:"desktopPanel") { setWidget(true) }
        model.start()
        AppUpdates.shared.schedule()
        #endif
    }
    @objc func show() {
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
    }
    @objc func license() { if let url = Bundle.main.url(forResource:"Notices",withExtension:"txt") { NSWorkspace.shared.open(url) } }
    @objc func checkForUpdates() { AppUpdates.shared.check(manual:true) }
    @objc func about() { NSApp.orderFrontStandardAboutPanel(options:[.credits:NSAttributedString(string:bsText("Студия звука для Sony, AirPods и других наушников","Audio studio for Sony, AirPods and other headphones"))]) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { show(); return true }
    func applicationWillTerminate(_ notification: Notification) { _ = keys.activate(false); model.stop() }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        func row(_ title: String,_ action: Selector?,_ symbol: String? = nil, enabled: Bool = true) -> NSMenuItem {
            let line = menu.addItem(withTitle:title,action:action,keyEquivalent:"")
            line.target = self; line.isEnabled = action != nil && enabled
            if let symbol { line.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil) }
            return line
        }
        let name = model.status == .demo ? bsText("Демо") : model.title
        _ = row("\(name)   ·   " + (model.ready ? model.batteryText : bsText(model.status.rawValue)),nil)
        menu.addItem(.separator())
        if model.ready && !model.headset.isSony {
            for mode in model.podModes {
                let item = row(mode.name,#selector(podAction(_:)),mode.symbol,enabled:model.controls?.writable == true)
                item.tag = Int(mode.rawValue); item.state = model.controls?.mode == mode ? .on : .off
            }
            _ = row(bsText("Студия"),#selector(showStudio),"waveform")
            if !model.error.isEmpty { _ = row(model.error,nil) }
        } else if model.ready {
            for (i,mode) in Listening.allCases.enumerated() {
                let item = row(bsText(mode.rawValue),#selector(selectMode(_:)),mode.icon,enabled:model.supports(mode))
                item.tag = i; item.state = model.state.noise?.mode == mode ? .on : .off
            }
            menu.addItem(.separator())
            let sub = NSMenu(); sub.autoenablesItems = false
            let profiles = model.stock + model.compatible
            for (i,p) in profiles.enumerated() {
                let line = sub.addItem(withTitle:model.stock.contains(where:{$0.id == p.id}) ? bsText(p.name) : p.name,action:#selector(playPreset(_:)),keyEquivalent:"")
                line.target = self; line.tag = i; line.isEnabled = model.canEQ && !model.busy && model.eqDraft == nil
            }
            let entry = row(bsText("Профили эквалайзера"),#selector(show),"slider.vertical.3")
            entry.submenu = sub
            if model.connectedSources.count > 1, model.state.canSwitch {
                for (i,a) in model.connectedSources.enumerated() {
                    let line = row(a.name,#selector(switchTo(_:)),"hifispeaker",enabled:!model.busy && !a.playing)
                    line.tag = i; line.state = a.playing ? .on : .off
                    line.representedObject = a.id
                }
            }
            if !model.error.isEmpty { _ = row(model.error,nil) }
        } else {
            _ = row(model.actionTitle,#selector(primary),"link",enabled:!model.connecting)
        }
        _ = row(bsText("Открыть BlankSound"),#selector(show),"macwindow")
        menu.addItem(.separator())
        _ = row(bsText("Завершить BlankSound"),#selector(quit))
    }
    @objc func switchTo(_ sender:NSMenuItem) {
        if let id = sender.representedObject as? String,let target = model.connectedSources.first(where:{$0.id == id}) { model.use(target) }
    }
    @objc func podAction(_ sender:NSMenuItem) {
        if let mode = PodMode(rawValue:UInt32(sender.tag)) { model.setPodMode(mode) }
    }
    @objc func showStudio() { model.tab = 1; show() }
    @objc func primary() { model.primary() }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func selectMode(_ sender: NSMenuItem) { model.mode(Listening.allCases[sender.tag]) }
    @objc func playPreset(_ sender: NSMenuItem) {
        let choices = model.stock + model.compatible
        if choices.indices.contains(sender.tag) { model.apply(.eq(Curve(values:choices[sender.tag].values))) }
    }
}
