import AudioToolbox
import SwiftUI
import AppKit
import CryptoKit
import UniformTypeIdentifiers
import Observation

// All engine start/stop calls are serialized on the audio queue.
extension SystemAudioTapEngine: @unchecked Sendable {}
final class DSP: AudioProcessor, @unchecked Sendable {
    private let core = bs_new()!
    deinit { bs_free(core) }
    func prepare(sampleRate: Double) { bs_prepare(core,sampleRate) }
    func process(_ samples: UnsafeMutablePointer<Float>,frameCount: Int,channelCount: Int) {
        if channelCount == 2 { bs_process(core,samples,Int32(frameCount)) }
    }
    func select(_ model:Headset) { bs_model(core, model.correctionID) }
    func directEQ(_ enabled:Bool) { bs_direct_eq(core,enabled ? 1:0) }
    func sony(_ values:[Int], enabled:Bool) {
        for i in 0..<10 {bs_sony(core,Int32(i),Int32(values.count),i<values.count ? Float(values[i]):0)}
        bs_control(core,14,enabled ? 1:0)
    }
    var attenuation:(Float,Float) { (bs_deess(core),bs_compensation(core)) }
    func ears(_ values:[Int]){
        for i in 0..<6 {bs_control(core,Int32(28+i),Float(values[i]))}
    }
    func reference(_ values:[Float]){
        for i in 0..<10 {bs_reference(core,Int32(i),i<values.count ? values[i]:-90)}
    }
    func impulse(_ pcm:[Float])->Bool {
        pcm.withUnsafeBufferPointer{bs_ir(core,$0.baseAddress,Int32($0.count/2))==1}
    }
    func before(_ i:Int)->Double {Double(bs_before(core,Int32(i)))}
    func stat(_ i:Int)->Double {Double(bs_stat(core,Int32(i)))}
    func set(_ mix: Mix) {
        for (i,v) in mix.signature.enumerated(){bs_control(core,Int32(15+i),Float(v))}
        let p=mix.pro
        for (i,v) in [p.sub,p.punch,p.ess,p.hz].enumerated(){bs_control(core,Int32(10+i),Float(v))}
        for i in 0..<20 {
            if i<p.filters.count, p.filters[i].enabled {
                let b=p.filters[i]
                bs_band(core,Int32(i),Int32(b.kind),Int32(b.scope),Int32(b.hz),Float(b.gain)/10,Float(b.q)/100)
            } else {bs_band(core,Int32(i),0,0,0,0,1)}
        }
        for (i,g) in mix.eq.enumerated() { bs_set(core,Int32(i),Float(g)) }
        for (i,v) in mix.controls.enumerated() { bs_control(core,Int32(i),Float(v)) }
    }
    func volume(_ value:Float) { bs_control(core,9,value) }
    func original(_ on:Bool) { bs_control(core,8,on ? 1:0) }
    func level(_ i:Int)->Double { Double(bs_level(core,Int32(i))) }
    var meters:(Float,Float,Float) { (bs_peak(core),bs_reduction(core),bs_dynamic(core)) }
}
@MainActor @Observable final class Studio {
    static let labels = ["31","63","125","250","500","1k","2k","4k","8k","16k"]
    static let flat = Mix.flat.eq
    let processor = DSP()
    private let queue = DispatchQueue(label:"local.blankworld.BlankSound.Audio")
    @ObservationIgnored private lazy var engine = SystemAudioTapEngine(processor:processor)
    private(set) var memory = [SoundMode.catalog[0].mix, Mix.flat]
    private(set) var bank = 0
    private(set) var library:[UserMix] = []
    private(set) var original = false
    private(set) var runningModel:Headset?
    private(set) var output = ""
    var active = false
    var pending = false
    var info = ""
    var disabledForTesting = false {didSet{sources.testing=disabledForTesting}}
    var page = 0
    var lab = false
    var labPage = 10
    var group = 0
    var search = ""
    var request=""
    var preview:Mix?
    func listen(_ m:Mix){
        guard active && !pending && m.valid else{return}
        if original{toggleOriginal()}
        preview=m;processor.set(m)
    }
    func endPreview(){preview=nil;processor.set(mix)}
    var ears = [Int](repeating:0,count:6)
    var earEnabled = false
    func earsChanged(){
        processor.ears(earEnabled ? ears:[Int](repeating:0,count:6))
        if !disabledForTesting {
            prefs.set(ears,forKey:"engine5.ears")
            prefs.set(earEnabled,forKey:"engine5.useEars")
        }
    }
    var player=LocalPlayer()
    var media=MediaProfile()
    var sources=SourceMixer()
    func metric(_ index:Int)->Double{active ? processor.stat(index):0}
    func before(_ index:Int)->Double{active ? processor.before(index):0}
    func signature(_ fx:SignatureFX,_ n:Int){var m=mix;m[fx]=n;load(m)}
    var proPage = 5
    var proMode = false
    var bandSelection=0
    var test:ListeningTest?
    private(set) var followSony = false
    private(set) var directEQ = true
    func setDirectEQ(_ enabled:Bool) {
        directEQ = enabled
        processor.directEQ(enabled)
        if !disabledForTesting { prefs.set(enabled,forKey:"engine5.directEQ") }
    }
    private(set) var reportedCurve:Curve?
    private(set) var reportedMode:Listening?
    private(set) var deviceModel:Headset?
    private(set) var routes:[String:Mix]=[:]
    private(set) var routeKey:String?
    var attenuation:(Float,Float){active && !original ? processor.attenuation:(0,0)}
    var rateForGraph:Double {rate>0 ? rate:44100}
    var newName = ""
    var saving = false
    var removeCandidate:UserMix?
    var mix:Mix { routeKey.flatMap{routes[$0]} ?? memory[bank] }
    var gains:[Int] { mix.eq }
    var title:String {
        if let m = SoundMode.catalog.first(where: {$0.mix == mix}) { return m.name }
        if let m = library.first(where: {$0.mix == mix}) { return m.name }
        return mix == .flat ? bsText("Без эффектов") : bsText("Свои настройки")
    }
    var meters:(Float,Float,Float) { active ? processor.meters : (-120,0,0) }
    var hasVolume = false
    private var uid = ""
    private var rate:Double = 0
    @ObservationIgnored private var watcher:Task<Void,Never>?
    private let prefs: UserDefaults
    init(prefs: UserDefaults = .standard) {
        self.prefs = prefs
        func data(_ suffix:String)->Data?{prefs.data(forKey:"engine5."+suffix) ?? prefs.data(forKey:"engine4."+suffix)}
        if let stored=prefs.array(forKey:"engine5.ears") as? [Int],stored.count==6,stored.allSatisfy({(-6...6).contains($0)}) {
            ears=stored;earEnabled=prefs.bool(forKey:"engine5.useEars")
            if earEnabled {processor.ears(ears)}
        }
        processor.reference([])
        if let data=data("banks") ?? prefs.data(forKey:"engine3.banks"),let m=try? JSONDecoder().decode([Mix].self,from:data),
           m.count==2,m.allSatisfy(\.valid) {
            memory=m
            let source=["engine5.","engine4.","engine3."].first{prefs.data(forKey:$0+"banks") != nil} ?? "engine5."
            bank=prefs.integer(forKey:source+"bank")==1 ? 1:0
            // Migrate only exact factory presets. All manual adjustments remain untouched.
            if source=="engine3." {
                for i in memory.indices {
                    if let preset=SoundMode.catalog.first(where:{$0.mix.eq==m[i].eq && $0.mix.controls==m[i].controls}) {memory[i]=preset.mix}
                }
            }
        } else if let a=prefs.array(forKey:"studio.gains") as? [[Int]],a.count==2,a.allSatisfy(Self.valid),a.contains(where:{$0 != Self.flat}) {
            memory=a.map{Mix(eq:$0,controls:Mix.flat.controls)}
        }
        if let data=data("library") ?? prefs.data(forKey:"engine3.library"),let saved=try? JSONDecoder().decode([UserMix].self,from:data) {
            library=saved.filter{$0.mix.valid}
        }
        directEQ = prefs.object(forKey:"engine5.directEQ") as? Bool ?? true
        processor.directEQ(directEQ)
        // Only the Sony switch writes these keys. A preset never owns this setting.
        followSony = prefs.object(forKey:"engine5.follow") as? Bool
            ?? prefs.object(forKey:"engine4.follow") as? Bool ?? false
        if let d=data("routes"),let v=try? JSONDecoder().decode([String:Mix].self,from:d) {
            routes=v.filter{$0.value.valid}
        }
    }
    // Retain the original Sony banks. Other outputs keep independent A/B
    // mixes, keyed by a local digest so Bluetooth addresses are not stored.
    private var profileKey = "engine5."
    private var sonyBanks:([Mix],Int)?
    func selectOutput(_ uid:String?) {
        let next = uid.map { "engine5.output." + SHA256.hash(data:Data($0.utf8)).map { String(format:"%02x",$0) }.joined() + "." } ?? "engine5."
        guard next != profileKey else { return }
        if profileKey == "engine5." { sonyBanks = (memory,bank) }
        profileKey = next
        routeKey = nil
        if uid == nil, let saved = sonyBanks {
            (memory,bank) = saved
        } else if let data = prefs.data(forKey:next+"banks"),
                  let mixes = try? JSONDecoder().decode([Mix].self,from:data),
                  mixes.count == 2, mixes.allSatisfy(\.valid) {
            memory = mixes
            bank = prefs.integer(forKey:next+"bank") == 1 ? 1:0
        } else {
            memory = [SoundMode.catalog[0].mix, Mix.flat]
            bank = 0
        }
        if page == 4 { page = 0 }
        bandSelection = 0
        update(save:false)
    }
    static func valid(_ g:[Int])->Bool { g.count == 10 && g.allSatisfy{ (-12...12).contains($0) } }
    func level(_ index:Int)->Double { active ? processor.level(index):0 }
    func change(_ index:Int,_ value:Int) {
        guard gains.indices.contains(index) else { return }
        var m=mix; m.eq[index]=max(-12,min(12,value));load(m)
    }
    func adjust(_ which: Effect,_ n:Int) {
        var m=mix;m.controls[which.rawValue]=max(which.span.lowerBound,min(which.span.upperBound,n));load(m)
    }
    func load(_ mix:Mix) {
        guard mix.valid else {return}
        if let key=routeKey {routes[key]=mix;storeRoutes()} else {memory[bank]=mix}
        update()
    }
    func copyBank() { memory[1-bank]=mix;update() }
    func clearGraph() {var m=mix;m.eq=Self.flat;load(m)}
    func toggleOriginal(){
        guard active && !pending else{return}
        original.toggle(); processor.original(original)
    }
    private func update(save:Bool = true) {
        test=nil;preview=nil
        if original { original = false; processor.original(false) }
        processor.set(mix)
        info = ""
        guard save, !disabledForTesting else {return}
        prefs.set(try? JSONEncoder().encode(memory),forKey:profileKey+"banks")
        prefs.set(bank,forKey:profileKey+"bank")
    }
    func choose(_ index:Int) { guard memory.indices.contains(index) else {return};routeKey=nil;bank=index;update() }
    func save() {
        let n=String(newName.trimmingCharacters(in:.whitespacesAndNewlines).prefix(40))
        guard !n.isEmpty else {return}
        library.insert(UserMix(id:UUID(),name:n,mix:mix),at:0)
        saving=false;newName="";storeLibrary()
    }
    func remove(_ id:UUID) { library.removeAll{$0.id==id};storeLibrary() }
    private func storeLibrary(){
        guard !disabledForTesting else {return}
        prefs.set(try? JSONEncoder().encode(library),forKey:"engine5.library")
    }
    func editPro(_ edit:(inout ProMix)->Void) {
        var m=mix;edit(&m.pro); load(m)
    }
    func setFollow(_ enabled:Bool) {
        followSony=enabled;syncHardware()
        if !disabledForTesting{prefs.set(enabled,forKey:"engine5.follow")}
    }
    private func syncHardware() {
        let available = reportedCurve?.valid == true && reportedCurve?.id != 0 && (runningModel == nil || runningModel == deviceModel)
        processor.sony(available ? reportedCurve!.values:[],enabled:followSony && available)
    }
    func key(_ mode:Listening, _ model:Headset)->String {model.rawValue+"."+mode.storageName}
    private func storeRoutes(){
        if !disabledForTesting{prefs.set(try? JSONEncoder().encode(routes),forKey:"engine5.routes")}
    }
    func bind(_ mode:Listening,_ model:Headset, enabled:Bool) {
        let id=key(mode,model)
        if enabled {routes[id]=mix} else {routes[id]=nil}
        if mode==reportedMode && model==deviceModel {
            routeKey=enabled ? id:nil
            update()
        }
        storeRoutes()
    }
    func receive(_ model:Headset?,_ mode:Listening?,_ curve:Curve?) {
        let moved = model != deviceModel || mode != reportedMode
        if moved || reportedCurve != curve {
            deviceModel=model;reportedMode=mode;reportedCurve=curve;syncHardware()
        }
        if moved {
            let previous=routeKey
            routeKey=nil
            if let mode,let model,runningModel==nil || runningModel==model {
                let id=key(mode,model)
                if routes[id] != nil {routeKey=id}
            }
            if previous != routeKey {cancelTest();processor.set(mix);original=false;processor.original(false)}
        }
    }
    func beginTest() {
        guard active && !pending else{return}
        original=false;processor.original(false);test=ListeningTest(result:mix)
    }
    func hear(_ option:Int) {
        guard var t=test,!t.done else{return}
        t.hearing=option;test=t;processor.set(t.variant(option))
    }
    func advance(_ choice:Int?) {
        guard var t=test,!t.done else{return}
        t.next(choice);test=t;processor.set(t.result)
    }
    func cancelTest() {test=nil;endPreview()}
    func useTest() {
        guard let t=test,t.done else{return}
        let n=library.filter{$0.name.hasPrefix("Sound ID")}.count+1
        newName="Sound ID \(n)"
        load(t.result);save()
        proMode=false;page=0
    }
    private func volume(_ device:AudioOutputDevice) {
        var address = AudioObjectPropertyAddress(mSelector:kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
           mScope:kAudioDevicePropertyScopeOutput,mElement:kAudioObjectPropertyElementMain)
        var v:Float=0, size=UInt32(MemoryLayout<Float>.size)
        let available=AudioObjectGetPropertyData(device.id,&address,0,nil,&size,&v)==noErr && (0...1).contains(v)
        if hasVolume != available {hasVolume=available}
        processor.volume(available ? v:-1)
    }
    func start(for headset:Headset, endpoint:String? = nil) {
        guard !active,!pending,!disabledForTesting else { return }
        guard let out = try? AudioDevices.defaultOutput(),
              (headset.isSony ? Headset.parse(out.name) == headset : out.uid == endpoint) else {
            info = bsText("В настройках звука Mac выберите выход «\(headset.rawValue)».","In Mac Sound settings, select “\(headset.rawValue)” as the output."); return
        }
        guard out.sampleRate >= 40000 else { info = bsText("Для студии нужен стереовыход. Закройте приложение, использующее микрофон наушников."); return }
        output = out.name + "  ·  " + String(format:"%g",out.sampleRate/1000).replacingOccurrences(of:".",with:",") + bsText(" кГц")
        uid = out.uid; rate = out.sampleRate
        if let impulse=media.impulse{_=processor.impulse(impulse.converted(to:rate))}
        runningModel=headset;processor.select(headset);syncHardware();volume(out)
        pending = true; info = ""; update()
        let audio = engine
        audio.routes=sources.prepare()
        queue.async {
            do {
                try audio.start(outputUID:out.uid)
                DispatchQueue.main.async {
                    self.pending = false; self.active = true; self.watch()
                }
            } catch {
                DispatchQueue.main.async {
                    self.pending = false
                    self.runningModel = nil
                    self.info = audio.routes.isEmpty ? bsText("Не удалось открыть выход. Проверьте доступ к записи системного аудио.") : bsText("Не удалось открыть микшер. Уберите каналы приложений и включите Студию снова.")
                }
            }
        }
    }
    private func watch() {
        watcher?.cancel()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.active else { return }
                guard let out = try? AudioDevices.defaultOutput(),out.uid == self.uid,abs(out.sampleRate-self.rate)<1 else {
                    self.stop(); self.info = bsText("Аудиовыход изменился. Студия выключена."); return
                }
                self.volume(out)
                try? await Task.sleep(for:.milliseconds(550))
            }
        }
    }
    func stop() {
        guard active && !pending else { return }
        cancelTest();watcher?.cancel(); pending = true; active = false; runningModel=nil; original=false;processor.original(false)
        let audio = engine
        queue.async { audio.stop(); DispatchQueue.main.async { self.pending = false } }
    }
    func shutdown() {
        player.close()
        watcher?.cancel()
        if active || pending { let audio = engine; queue.sync { audio.stop() } }
    }
    func sendFile() {
        let picker = NSSavePanel(); picker.allowedContentTypes = [.json]; picker.nameFieldStringValue = "BlankSound-\(title).json"
        guard picker.runModal() == .OK,let url = picker.url else { return }
        do { try mix.data().write(to:url,options:.atomic); info = bsText("Профиль сохранён.") }
        catch { info = bsText("Не удалось записать файл.") }
    }
    func readFile() {
        let picker = NSOpenPanel(); picker.allowedContentTypes = [.json]
        guard picker.runModal() == .OK,let url = picker.url else { return }
        guard let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size <= 65536,
              let data = try? Data(contentsOf:url),let saved=Mix.decode(data) else {
            info = bsText("Выберите профиль Engine 3–5 или JSON с 10 значениями от −12 до +12."); return
        }
        load(saved); info = bsText("Профиль загружен.")
    }
}
