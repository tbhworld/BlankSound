import Foundation
import CoreAudio
import AppKit
import Observation

struct AudioClient: Identifiable {
    let id:String
    let name:String
    var objects:[AudioObjectID]
    var live:Bool
    static func clients()->[AudioClient] {
        func address(_ selector:UInt32)->AudioObjectPropertyAddress{
            AudioObjectPropertyAddress(mSelector:selector,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        }
        let system=AudioObjectID(kAudioObjectSystemObject)
        var a=address(kAudioHardwarePropertyProcessObjectList)
        var bytes:UInt32=0
        guard AudioObjectGetPropertyDataSize(system,&a,0,nil,&bytes)==noErr,bytes>0 else{return []}
        var ids=[AudioObjectID](repeating:0,count:Int(bytes)/4)
        guard AudioObjectGetPropertyData(system,&a,0,nil,&bytes,&ids)==noErr else{return []}
        var result=[String:AudioClient]()
        for id in ids {
            var pid:pid_t=0, size:UInt32=4
            var p=address(kAudioProcessPropertyPID)
            guard AudioObjectGetPropertyData(id,&p,0,nil,&size,&pid)==noErr,pid>0,pid != getpid() else{continue}
            var isOn:UInt32=0
            p=address(kAudioProcessPropertyIsRunningOutput)
            _=AudioObjectGetPropertyData(id,&p,0,nil,&size,&isOn)
            let app=NSRunningApplication(processIdentifier:pid)
            var key:CFString="" as CFString
            p=address(kAudioProcessPropertyBundleID);size=UInt32(MemoryLayout<CFString>.size)
            _=withUnsafeMutablePointer(to:&key){AudioObjectGetPropertyData(id,&p,0,nil,&size,$0)}
            var label=app?.localizedName ?? ""
            var bundle=key as String
            if bundle.isEmpty {bundle=app?.bundleIdentifier ?? ""}
            // Nest helper processes under the parent application, when identifiable.
            if let path=app?.bundleURL?.path,let end=path.range(of:".app/"),
               let top=Bundle(path:String(path[..<end.lowerBound])+".app"),let ident=top.bundleIdentifier{
                bundle=ident;label=top.bundleURL.deletingPathExtension().lastPathComponent
            }
            guard !bundle.isEmpty,bundle != Bundle.main.bundleIdentifier,bundle != "com.apple.audio.coreaudiod" else{continue}
            if label.isEmpty {label=bundle.components(separatedBy:".").last ?? bundle}
            var client=result[bundle] ?? Self(id:bundle,name:label,objects:[],live:false)
            client.objects.append(id);client.live=client.live || isOn != 0
            result[bundle]=client
        }
        return result.values.sorted{$0.live == $1.live ? $0.name < $1.name:$0.live}
    }
}
final class StripDSP:@unchecked Sendable {
    let core=bs_strip()!
    deinit{bs_releaseStrip(core)}
    func set(_ values:[Int],_ trim:Int){
        for (i,v) in values.enumerated(){bs_stripSet(core,Int32(i),Float(v))}
        bs_stripSet(core,10,Float(trim))
    }
    var peak:Double {Double(bs_stripPeak(core))}
}
struct ChannelRule:Identifiable,Codable {
    let id:String
    let name:String
    var bands=Mix.flat.eq
    var trim=0
    var valid:Bool { !id.isEmpty && bands.count==10 && bands.allSatisfy{(-12...12).contains($0)} && (-60...0).contains(trim) }
}
struct RoutedInput:Sendable {
    let objects:[AudioObjectID]
    let strip:StripDSP
}
@MainActor @Observable final class SourceMixer {
    var channels=[ChannelRule]()
    var available=[AudioClient]()
    var connected=Set<String>()
    var strips=[String:StripDSP]()
    var index=0
    var testing=false
    init(){
        if let d=UserDefaults.standard.data(forKey:"engine5.channels"),let saved=try? JSONDecoder().decode([ChannelRule].self,from:d){
            for ch in saved where ch.valid && !channels.contains(where:{$0.id==ch.id}) && channels.count<4 {channels.append(ch)}
        }
    }
    func refresh(){available=AudioClient.clients()}
    func removeCurrent(){
        guard channels.indices.contains(index) else{return}
        let old=index
        index=max(0,old-1)
        let channel=channels.remove(at:old)
        strips[channel.id]=nil;connected.remove(channel.id)
        write()
    }
    func write(){
        if !testing{UserDefaults.standard.set(try? JSONEncoder().encode(channels),forKey:"engine5.channels")}
        for ch in channels{strips[ch.id]?.set(ch.bands,ch.trim)}
    }
    func prepare()->[RoutedInput]{
        strips=[:];connected=[]
        guard !channels.isEmpty else{return []}
        refresh()
        return channels.compactMap{ ch in
            guard let item=available.first(where:{$0.id==ch.id}),!item.objects.isEmpty else{return nil}
            let strip=StripDSP();strip.set(ch.bands,ch.trim)
            strips[ch.id]=strip;connected.insert(ch.id)
            return RoutedInput(objects:item.objects,strip:strip)
        }
    }
}
