import Foundation
import CoreAudio
import AVFoundation
extension Checks {
    @MainActor static func signatureChecks() throws {
        for p in SoundMode.catalog{
            let data=try p.mix.data()
            check(Mix.decode(data)==p.mix)
        }
        let base=SoundMode.catalog[0].mix
        let a=SoundSuggestion.suggest("Хочу глубокий бас, широкий звук, чтобы вокал был ближе, а тарелки не резали слух",base:base)
        check(a?.notes.count==4 && a!.mix[.voice]>0 && a!.mix[.space]>0 && a!.mix.pro.ess>base.pro.ess && a!.mix.pro.sub>base.pro.sub)
        check(SoundSuggestion.suggest("меньше баса",base:base)?.mix.pro.sub==0)
        check(SoundSuggestion.suggest("less bass",base:base)?.mix.pro.sub==0)
        check((SoundSuggestion.suggest("closer vocals",base:base)?.mix[.voice] ?? 0)>0)
        check(SoundSuggestion.suggest("??",base:base)==nil)
        let s=Studio();s.disabledForTesting=true;s.load(base);s.active=true
        s.listen(a!.mix);check(s.preview==a?.mix && s.mix==base)
        s.endPreview();check(s.preview==nil && s.mix==base)
        s.active=false
        var invalid=base;invalid.signature[7]=3;check(!invalid.valid)
        invalid.signature=[];check(!invalid.valid)
        let signal=(0..<4410).map{Float(sin(Double($0)*2*Double.pi*1000/44100)*0.3)}
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
        defer{try? FileManager.default.removeItem(at:file)}
        let format=AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!
        let buf=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:4410)!
        buf.frameLength=4410;buf.floatChannelData![0].update(from:signal,count:4410)
        try AVAudioFile(forWriting:file,settings:format.settings).write(from:buf)
        let clip=try AudioExcerpt.read(file,impulse:false)
        let curve=try clip.curve()
        check(curve[5] > -1 && curve[1]<(-20))
        let ir=try AudioExcerpt.read(file,impulse:true)
        check(ir.samples.count==8820 && ir.converted(to:48000).count==9600)
        let mixer=s.sources
        mixer.channels=[ChannelRule(id:"app.1",name:"Музыка"),ChannelRule(id:"app.2",name:"Плеер")]
        mixer.index=1;mixer.removeCurrent()
        check(mixer.channels.count==1 && mixer.index==0 && mixer.channels.first?.id=="app.1")
        mixer.removeCurrent();mixer.removeCurrent()
        check(mixer.channels.isEmpty && mixer.index==0)
        let tap=SystemAudioTapEngine{_,_,_ in }
        let one=StripDSP(),two=StripDSP()
        var g=Mix.flat.eq;g[5] = -12
        one.set(g,0);two.set(Mix.flat.eq,-60)
        bs_stripPrepare(one.core,44100);bs_stripPrepare(two.core,44100)
        tap.routes=[RoutedInput(objects:[111],strip:one),RoutedInput(objects:[112],strip:two)]
        let n=441
        let list=AudioBufferList.allocate(maximumBuffers:4)
        let out=AudioBufferList.allocate(maximumBuffers:1)
        func buffer()->AudioBuffer{
            AudioBuffer(mNumberChannels:2,mDataByteSize:UInt32(n*8),mData:calloc(n*2,4))
        }
        for i in 0..<4{list[i]=buffer()}
        out[0]=buffer()
        defer{for i in 0..<4{free(list[i].mData)};free(out[0].mData);free(list.unsafeMutablePointer);free(out.unsafeMutablePointer)}
        for i in 0..<n{
            list[0].mData!.assumingMemoryBound(to:Float.self)[2*i]=0.99 // hardware buffer must be ignored
            list[1].mData!.assumingMemoryBound(to:Float.self)[2*i]=0.11
            list[2].mData!.assumingMemoryBound(to:Float.self)[2*i+1]=signal[i]
            list[3].mData!.assumingMemoryBound(to:Float.self)[2*i]=0.33
        }
        func render(){
            for _ in 0..<30{
                tap.handleUnifiedRender(inputData:UnsafePointer(list.unsafeMutablePointer),outputData:out.unsafeMutablePointer,tapStreamCount:3)
            }
        }
        render()
        let p=out[0].mData!.assumingMemoryBound(to:Float.self)
        check(abs(p[0]-0.11)<1e-6 && abs(p[23]-0.07536)<0.001)
        one.set(Mix.flat.eq,0);two.set(Mix.flat.eq,0);render()
        check(abs(p[0]-0.44)<1e-6 && abs(p[23]-signal[11])<0.001)
        check(one.peak>0.25 && two.peak>0.25)
        print("OK · independent source EQ / mute / summing, WAV reference & IR, assistant & 36 preset roundtrips")
    }
}
