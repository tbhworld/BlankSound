import AppKit
import CoreBluetooth
import IOBluetooth
import Observation
import CoreAudio

enum Status: String {
    case waiting = "Ожидаем доступ"
    case denied = "Нет доступа"
    case radioOff = "Bluetooth выключен"
    case unpaired = "Требуется сопряжение"
    case offline = "Не подключены"
    case opening = "Подключаемся…"
    case syncing = "Читаем настройки…"
    case failed = "Управление недоступно"
    case connected = "Подключены"
    case basic = "Подключены для аудио"
    case demo = "Деморежим"
}
@MainActor @Observable final class Session: NSObject, CBCentralManagerDelegate {
    var status = Status.waiting
    var state = XM5()
    var headset = Headset.xm5
    private var finishes = [String:String]()
    var finishID:String {
        get { finishes[headset.rawValue] ?? "black" }
        set {
            finishes[headset.rawValue] = newValue
            prefs.set(finishes, forKey:"product.finishes")
        }
    }
    let studio = Studio()
    var candidates = [Paired]()
    var selectedID = ""
    var pinned = ""
    var priority = false
    var currentMac = ""
    private var runtime = BatteryRuntime()
    private(set) var connectedAt: Date?
    @ObservationIgnored var signal: ((String)->Void)?
    @ObservationIgnored var wasPlaying = false
    @ObservationIgnored var lastSourceRead = Date.distantPast
    @ObservationIgnored var answerMulti: Bool?
    var batteryEstimate: BatteryRuntime.Estimate { runtime.estimate(for:headset,state:state) }
    var connectedSources:[SourceDevice] { state.features[.multi] == false ? [] : state.sources.filter(\.connected) }
    var canAmbient:Bool { state.noise?.variant != 1 && state.noise != nil }
    func select(_ id:String) {
        guard !busy,!connecting else { return }
        if status == .demo,let choice = Headset(rawValue:id) { demo(choice); return }
        pinned = id
        reset(.offline); retry = .distantPast; scan(force:!id.isEmpty)
    }
    func setPriority(_ on:Bool) {
        priority = on; wasPlaying = false
        if status != .demo { prefs.set(on,forKey:"priority."+selectedID) }
    }
    func selectMac(_ device:SourceDevice) {
        currentMac = device.id
        if status != .demo { prefs.set(device.id,forKey:"mac."+selectedID) }
    }
    func use(_ source:SourceDevice) {
        guard ready, state.canSwitch, let bytes = source.switchBytes, !busy,
              connectedSources.contains(where:{$0.id == source.id}), !source.playing else { return }
        if status == .demo {
            for i in state.sources.indices { state.sources[i].playing = state.sources[i].id == source.id }
            return
        }
        guard let pipe = link,let selector = state.sourceSelector else { return }
        let token = epoch
        busy = true; error = ""
        active = Task {
            defer { if token == epoch { finishOperation() } }
            do {
                try await pipe.exclusive {
                    try await pipe.send(bytes,table:.dataMdrNo2)
                    for delay in [300,600,900] {
                        try await Task.sleep(for:.milliseconds(delay))
                        let reply = try await self.readSources(selector,pipe)
                        if SourceDevice.parse(reply)?.contains(where:{$0.id == source.id && $0.playing}) == true { return }
                    }
                    if token == self.epoch { self.error = bsText("Наушники не подтвердили смену источника.") }
                }
            } catch { if token == epoch { self.error = bsText("Не удалось переключить источник. Проверьте два подключения.") } }
        }
    }
    func readSources(_ selector:UInt8,_ pipe:MDRLink) async throws -> [UInt8] {
        try await pipe.request([0x36,selector],table:.dataMdrNo2,expect:.init(.dataMdrNo2,0x37,selector),timeout:1.6)
    }
    private func tickPlayback() {
        guard status == .connected,priority,state.canSwitch,connectedSources.count > 1, !busy,
              let source = connectedSources.first(where:{$0.id == currentMac}),
              let out = try? AudioDevices.defaultOutput(),Headset.parse(out.name) == headset else { return }
        var a = AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyDeviceIsRunningSomewhere,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var size:UInt32 = 4, playing:UInt32 = 0
        guard AudioObjectGetPropertyData(out.id,&a,0,nil,&size,&playing) == noErr else { return }
        if !wasPlaying,playing != 0,!source.playing { use(source) }
        wasPlaying = playing != 0
    }
    private func onMessage(_ frame:MDRFrame) {
        let p = frame.payload
        if frame.type == .dataMdrNo2 {
            if p.count >= 3, p[0] == 7, p[1] == 0, p.count == 3+Int(p[2])*2 {
                let caps = Set(stride(from:3,to:p.count,by:2).map{p[$0]})
                if !caps.isDisjoint(with:[0x32,0x33]) { state.sourceSelector = 2 }
                else if caps.contains(0x30) { state.sourceSelector = 0 }
                state.canSwitch = caps.contains(0x31)
            } else if p.count > 1, p[1] == state.sourceSelector,let list = SourceDevice.parse(p) {
                state.sources = list
                if currentMac.isEmpty, list.filter(\.isMac).count == 1 { currentMac = list.first(where:\.isMac)?.id ?? "" }
            }
            return
        }
        guard frame.type == .dataMdr else { return }
        if p.count >= 4, p[0] == 0x99, p[3] == 1, let requested = answerMulti,
           p[2] == (requested ? 6:7), let pipe = link {
            answerMulti = nil
            Task { try? await pipe.send([0x98,p[1],p[2],1]) }
            return
        }
        let before = state.noise?.mode, old = state.battery, charging = state.charging
        // A notification can precede application of the setting. Wait for the
        // independently requested state before marking this mode as selected.
        if sendingMode != nil, p.first == 0x69 { return }
        state.receive(p)
        if status == .connected && [0x67,0x69,0x57,0x59,0x53,0x55].contains(p.first ?? 0) {
            studio.receive(headset,state.noise?.mode,state.eqAvailable ? state.curve:nil)
        }
        if state.features[.multi] == false && !state.sources.isEmpty { state.sources = [] }
        if let mode = state.noise?.mode, let before, mode != before, status == .connected, pendingMode == nil { signal?(bsText(mode.rawValue)) }
        if let value = state.battery, old != value || charging != state.charging {
            runtime.record(value,charging:state.charging,at:Date())
            if value <= 20,let old,old > 20 { signal?(bsText("Низкий заряд · ") + batteryText) }
        }
    }
    var tab = 0
    var detail = ""
    var error = ""
    var busy = false
    var saved = [Preset]()
    var sixDraft:[Int]?
    var tenDraft:[Int]?
    var eqDraft:[Int]? {
        get { headset.ten ? tenDraft : sixDraft }
        set { if headset.ten { tenDraft = newValue } else { sixDraft = newValue } }
    }
    var stock:[Preset] { headset.ten ? Preset.tenBand : Preset.builtIn }
    var compatible:[Preset] { saved.filter{ $0.values.count == (headset.ten ? 10:6) } }
    var zero:[Int] { Array(repeating:0,count:headset.ten ? 10:6) }
    var proposedName = ""
    var snapshot: [Int]?
    func beginSave() { snapshot = gains; proposedName = ""; showSave = true }
    var showSave = false
    var confirmMulti = false
    var confirmDelete: Preset?
    var previewLevel: Int?
    var ready: Bool { status == .connected || status == .demo }
    var connecting: Bool { status == .opening || status == .syncing }
    var canEQ: Bool { ready && state.curve != nil && state.eqAvailable }
    var gains: [Int] {
        if let eqDraft { return eqDraft }
        if let c = state.curve, c.valid, c.values.count == zero.count { return c.values }
        return zero
    }
    var eqLabel: String {
        if eqDraft != nil { return bsText("Черновик") }
        if ready && !state.eqAvailable { return bsText("Недоступен") }
        return state.curve?.title ?? bsText("Вручную")
    }
    var batteryText: String { state.battery.map { "\($0)%" } ?? "—" }
    var actionTitle: String {
        switch status {
        case .connected: bsText("Обновить")
        case .demo: bsText("Выйти из демо")
        case .waiting, .denied: bsText("Доступ к Bluetooth")
        case .radioOff, .unpaired: bsText("Настройки Bluetooth")
        case .failed: bsText("Повторить")
        case .offline: bsText("Подключить")
        case .basic: bsText("Проверить сервис Sony")
        default: bsText("Подключение…")
        }
    }
    var hint: String {
        if !detail.isEmpty { return detail }
        switch status {
        case .offline: return bsText("Включите наушники и подключите их к Mac по Bluetooth.")
        case .unpaired: return bsText("Выберите наушники Sony в настройках Bluetooth на Mac.")
        case .radioOff: return bsText("Включите Bluetooth в настройках Mac.")
        case .denied,.waiting: return bsText("Разрешите BlankSound использовать Bluetooth в настройках Mac.")
        case .demo: return bsText("Данные для примера. Наушники не изменяются.")
        case .connected: return "Bluetooth"
        default: return bsText("Запрашиваем данные у наушников.")
        }
    }

    @ObservationIgnored private var manager: CBCentralManager?
    @ObservationIgnored private var link: MDRLink?
    @ObservationIgnored private var active: Task<Void,Never>?
    @ObservationIgnored private var polling: Task<Void,Never>?
    @ObservationIgnored private var epoch = UUID()
    @ObservationIgnored private var retry = Date.distantPast
    @ObservationIgnored private var nextRead = Date.distantPast
    @ObservationIgnored private var keepOffline = false
    @ObservationIgnored private var prefs: UserDefaults = .standard
    func start(test: Bool = false) {
        keepOffline = test; studio.disabledForTesting = test
        if test { prefs = UserDefaults(suiteName:"local.blankworld.BlankSound.Tests") ?? .standard }
        finishes = prefs.dictionary(forKey:"product.finishes") as? [String:String] ?? [:]
        if let data = prefs.data(forKey:"presets"), let items = try? JSONDecoder().decode([Preset].self,from:data) {
            saved = items.filter { Curve(values:$0.values).valid }
        }
        if test { status = .offline; return }
        manager = CBCentralManager(delegate:self, queue:.main, options:[CBCentralManagerOptionShowPowerAlertKey:false])
        if CBManager.authorization == .denied || CBManager.authorization == .restricted { status = .denied }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for:.seconds(4))
                self?.scan()
            }
        }
    }
    func save() {
        let name = String(proposedName.trimmingCharacters(in:.whitespacesAndNewlines).prefix(32))
        guard !name.isEmpty else { return }
        saved.insert(Preset(name,snapshot ?? gains),at:0)
        persist(); showSave = false; proposedName = ""; snapshot = nil
    }
    func remove(_ preset: Preset) { saved.removeAll{ $0.id == preset.id }; persist() }
    private func persist() { prefs.set(try? JSONEncoder().encode(saved),forKey:"presets") }
    func load(_ p: Preset) { guard p.values.count == zero.count else { return }; eqDraft = p.values; tab = 0 }
    func setGain(_ i: Int, _ value: Int) {
        let r = headset.ten ? 6:10; var g = gains; guard g.indices.contains(i) else { return }; g[i] = max(-r,min(r,value)); eqDraft = g
    }
    private var queuedMode: Listening?
    private var sendingMode: Listening?
    var pendingMode: Listening? { queuedMode ?? sendingMode }
    func supports(_ value: Listening) -> Bool {
        ready && state.noise != nil && (value != .ambient || canAmbient)
    }
    func finishOperation() {
        busy = false; answerMulti = nil; sendingMode = nil
        // Build the last request from the freshest level and voice settings.
        if let next = queuedMode {
            queuedMode = nil
            mode(next)
        }
    }
    func mode(_ value: Listening) {
        guard supports(value), var n = state.noise else { return }
        if busy { queuedMode = value; return }
        previewLevel = nil
        n.mode = value; n.level = max(1,n.level)
        apply(.noise(n))
    }
    func ambient(level: Int? = nil, voice: Bool? = nil) {
        guard var n = state.noise, n.mode == .ambient else { return }
        n.level = max(1,min(state.maxLevel,level ?? n.level))
        n.voice = voice ?? n.voice; previewLevel = nil
        apply(.noise(n))
    }
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor [weak self] in self?.scan() }
    }
    static func bluetooth(privacy: Bool = false) {
        let path = privacy ? "com.apple.preference.security?Privacy_Bluetooth" : "com.apple.BluetoothSettings"
        if let url = URL(string:"x-apple.systempreferences:" + path) { NSWorkspace.shared.open(url) }
    }
    func primary() {
        switch status {
        case .waiting,.denied: Self.bluetooth(privacy:true)
        case .unpaired,.radioOff: Self.bluetooth()
        case .demo:
            headset = previousModel; (sixDraft,tenDraft) = drafts
            reset(.offline); retry = .distantPast; scan()
        case .connected: refresh()
        case .offline,.failed,.basic: retry = .distantPast; scan(force:true)
        default: break
        }
    }
    @ObservationIgnored private var previousModel = Headset.xm5
    @ObservationIgnored private var drafts:([Int]?,[Int]?) = (nil,nil)
    func demo(_ choice:Headset = .xm5) {
        guard !connecting && !busy && !studio.pending else { return }
        if studio.active { studio.stop() }
        if status != .demo { previousModel = headset; drafts = (sixDraft,tenDraft); sixDraft = nil; tenDraft = nil }
        reset(.demo); headset = choice; state = .demo(choice); currentMac = state.sources.first?.id ?? ""; connectedAt = Date()
        studio.receive(headset,state.noise?.mode,state.curve)
    }
    func stop() { studio.shutdown(); polling?.cancel(); reset(.offline) }
    private func reset(_ new: Status, message: String = "") {
        studio.receive(nil,nil,nil)
        epoch = UUID()
        active?.cancel(); active = nil
        link?.close(); link = nil; state = XM5(); detail = message
        wasPlaying = false; currentMac = ""; priority = false; answerMulti = nil
        runtime = BatteryRuntime(); connectedAt = nil; lastSourceRead = .distantPast
        sendingMode = nil; queuedMode = nil
        busy = false; error = ""; previewLevel = nil; confirmMulti = false; status = new
    }
    private func fail(_ message: String) {
        let interrupted = busy
        reset(.failed,message:message)
        if interrupted { error = bsText("Связь прервалась. Проверьте настройку после подключения.") }
        retry = Date().addingTimeInterval(18)
    }
    private func scan(force: Bool = false) {
        guard !keepOffline, status != .demo, let manager else { return }
        switch manager.state {
        case .unauthorized: if status != .denied { reset(.denied) }; return
        case .poweredOn: break
        case .poweredOff,.unsupported,.resetting: if status != .radioOff { reset(.radioOff) }; return
        default: return
        }
        if connecting { return }
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let options = paired.compactMap { d -> Paired? in
            guard let name = d.name, !name.uppercased().hasPrefix("LE_"),let model = Headset.parse(name),let id = d.addressString else { return nil }
            return Paired(id:id,model:model,connected:d.isConnected())
        }
        if candidates != options { candidates = options }
        let choice = pinned.isEmpty ? (options.first(where:{$0.id == selectedID && $0.connected}) ?? options.first(where:\.connected) ?? options.first) : options.first(where:{$0.id == pinned})
        guard let choice, let device = paired.first(where:{$0.addressString == choice.id}) else {
            if status != .unpaired { reset(.unpaired) }
            return
        }
        if choice.id != selectedID || choice.model != headset { reset(.offline); selectedID = choice.id; headset = choice.model; retry = .distantPast }
        if headset == .first,device.isConnected(),RFCOMMTransport.resolveService(on:device) == nil,!force {
            if status != .basic { reset(.basic,message:bsText("Доступен звук Mac. Для эквалайзера откройте «Студию».")) }
            return
        }
        guard force || device.isConnected() else {
            if status != .offline && (status != .failed || Date() >= retry) { reset(.offline) }
            return
        }
        if status == .connected {
            tickPlayback()
            if Date() > nextRead && !busy { refresh(user:false) }
            else if !busy,let selector = state.sourceSelector,let pipe = link,Date().timeIntervalSince(lastSourceRead) >= 12 {
                lastSourceRead = Date()
                Task { _ = try? await pipe.exclusive { try await self.readSources(selector,pipe) } }
            }
            return
        }
        guard Date() >= retry else { return }
        reset(.opening)
        let token = epoch
        active = Task { [weak self] in
            guard let self else { return }
            do {
                let t = try await RFCOMMTransport.open(device:device,allowBasebandConnect:force)
                guard token == epoch else { t.close(); return }
                state.family = t.family; state.ten = headset.ten; state.presets = headset.ten ? Curve.newer : Curve.stock
                priority = prefs.bool(forKey:"priority."+selectedID)
                currentMac = prefs.string(forKey:"mac."+selectedID) ?? ""
                let pipe = MDRLink(transport:t); link = pipe
                pipe.onFrame = { [weak self] frame in
                    guard let self, self.epoch == token else { return }
                    self.onMessage(frame)
                }
                pipe.onClose = { [weak self] _ in
                    guard let self, self.epoch == token else { return }
                    self.fail(bsText("Канал управления закрыт. Подключитесь ещё раз."))
                }
                status = .syncing
                let version = try await read([0,0],pipe)
                guard token == epoch else { return }
                guard (state.legacy && version.count >= 4) || (version.count >= 8 && version[6] == 0) else { fail(bsText("Неизвестная версия протокола Sony.")); return }
                _ = try await read([6,0],pipe)
                guard token == epoch else { return }
                guard !state.functions.isEmpty else { fail(bsText("Не получен список функций наушников.")); return }
                try await fetch(state.setup,pipe)
                try await fetch(state.reads,pipe)
                if state.ten,state.hasEQ,state.curve == nil { try await fetch([[0x56,state.eqSelector == 4 ? 0:4]],pipe) }
                if state.legacy, state.functions.contains(0x38) { state.sourceSelector = 1 }
                else if !state.legacy,version.count >= 8,version[7] == 0 {
                    _ = try? await pipe.request([6,0],table:.dataMdrNo2,expect:.init(.dataMdrNo2,7,0),timeout:1.3)
                }
                if let selector = state.sourceSelector { _ = try? await readSources(selector,pipe); lastSourceRead = Date() }
                guard token == epoch else { return }
                guard state.noise != nil || state.curve != nil || !state.features.isEmpty || state.battery != nil else {
                    fail(bsText("Наушники не ответили на запрос настроек. Закройте Sound Connect и повторите.")); return
                }
                connectedAt = Date(); status = .connected; nextRead = Date().addingTimeInterval(40)
                studio.receive(headset,state.noise?.mode,state.eqAvailable ? state.curve:nil)
                signal?(bsText("Подключены"))
                if let value = state.battery, value <= 20 { signal?(bsText("Низкий заряд · ")+batteryText) }
            } catch {
                guard token == epoch else { return }
                fail(device.isConnected() ? bsText("Закройте Sound Connect на телефоне и повторите подключение.") : bsText("Проверьте питание наушников и подключение к Mac."))
            }
        }
    }
    private func read(_ q: [UInt8], _ pipe: MDRLink, timeout: Double = 3) async throws -> [UInt8] {
        try await pipe.request(q,expect:.init(.dataMdr,q[0]+1,q[1]),timeout:timeout)
    }
    private func fetch(_ queries: [[UInt8]],_ pipe: MDRLink) async throws {
        for q in queries {
            try Task.checkCancellation()
            do { _ = try await read(q,pipe,timeout:1.15) }
            catch MDRLink.LinkError.replyTimeout { continue }
        }
    }
    private func refresh(user: Bool = true) {
        guard let pipe = link, !busy, status == .connected else { return }
        let token = epoch
        busy = true
        if user { error = "" }
        active = Task {
            defer { if token == epoch { nextRead = Date().addingTimeInterval(40); finishOperation() } }
            do {
                try await pipe.exclusive {
                    if user { _ = try await self.read([6,0],pipe) }
                    try await self.fetch(self.state.reads,pipe)
                    if let s = self.state.sourceSelector { _ = try? await self.readSources(s,pipe) }
                }
            } catch {
                if token == epoch { fail(bsText("Не удалось обновить настройки. Повторите подключение.")) }
            }
        }
    }
    func apply(_ change: Edit) {
        guard ready, !busy, let commands = state.commands(for:change) else { return }
        error = ""
        if status == .demo {
            switch change {
            case .noise(let n): state.noise = n
            case .eq(let eq): state.curve = eq.id == 0xA0 ? eq : Curve(id:eq.id,values:[]); eqDraft = nil
            case .flag(let feature,let value):
                state.features[feature] = value
                if feature == .multi { state.sources = value ? XM5.demo(headset).sources : [] }
            }
            studio.receive(headset,state.noise?.mode,state.curve)
            return
        }
        guard let pipe = link else { return }
        let token = epoch
        let previous = state.noise?.mode
        if case .noise(let target) = change { sendingMode = target.mode }
        busy = true
        active = Task {
            defer { if token == epoch { finishOperation() } }
            do {
                let verified = try await pipe.exclusive {
                    if case .flag(.multi,let on) = change {
                        self.answerMulti = on
                        if self.state.legacy || self.state.functions.contains(0x90) {
                            try await pipe.send([0x94,self.state.legacy ? 1:0,0])
                        }
                    }
                    if case .eq(let eq) = change, self.state.legacy,eq.id == 0xA0,self.state.curve?.id != 0xA0 {
                        try await pipe.send([0x58,self.state.eqSelector,0xA0,0])
                        let current = try await self.read(commands.query,pipe)
                        guard current.count >= 4,current[2] == 0xA0 else { return false }
                    }
                    try await pipe.send(commands.write)
                    if case .noise = change {
                        try await Task.sleep(for:.milliseconds(200))
                        let first = try await self.read(commands.query,pipe)
                        if self.queuedMode != nil { return self.state.confirms(change,reply:first) }
                        try await Task.sleep(for:.milliseconds(450))
                        let last = try await self.read(commands.query,pipe)
                        return self.state.confirms(change,reply:last)
                    }
                    for delay in [220,480] {
                        try await Task.sleep(for:.milliseconds(delay))
                        let reply = try await self.read(commands.query,pipe)
                        if self.state.confirms(change,reply:reply) { return true }
                    }
                    return false
                }
                guard token == epoch else { return }
                if !verified { error = bsText("Наушники не подтвердили изменение. Обновите настройки.") }
                else if case .eq = change { eqDraft = nil }
                else if case .noise(let n) = change, queuedMode == nil, n.mode != previous {
                    signal?(bsText(n.mode.rawValue))
                }
            } catch {
                if token == epoch { self.error = bsText("Нет ответа от наушников. Проверьте настройку ещё раз.") }
            }
        }
    }
}
