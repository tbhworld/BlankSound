import Foundation
import AppKit
import AVFoundation
import UniformTypeIdentifiers
import Observation

struct AudioExcerpt:Sendable {
    let samples:[Float]
    let rate:Double
    enum Failure:Error {case empty}
    static func read(_ url:URL, impulse:Bool) throws->Self {
        let file=try AVAudioFile(forReading:url,commonFormat:.pcmFormatFloat32,interleaved:false)
        let f=file.processingFormat,rate=f.sampleRate
        guard file.length>0,rate>=8000,rate<=384000,(1...8).contains(f.channelCount) else{throw Failure.empty}
        let n=Int(min(file.length,Int64(impulse ? rate*1.5:rate*30)))
        if !impulse {file.framePosition=max(0,(file.length-Int64(n))/2)}
        guard let buf=AVAudioPCMBuffer(pcmFormat:f,frameCapacity:4096) else {throw Failure.empty}
        var stereo=[Float]();stereo.reserveCapacity(n*2)
        while stereo.count<2*n {
            try file.read(into:buf,frameCount:AVAudioFrameCount(min(4096,n-stereo.count/2)))
            guard buf.frameLength>0,let data=buf.floatChannelData else {break}
            let right=data[f.channelCount>1 ? 1:0],left=data[0]
            for i in 0..<Int(buf.frameLength){stereo.append(left[i]);stereo.append(right[i])}
        }
        guard !stereo.isEmpty else{throw Failure.empty}
        return Self(samples:stereo,rate:rate)
    }
    func curve() throws->[Float] {
        var bands=[Float](repeating:-100,count:10)
        bs_analyze(samples,Int32(samples.count/2),rate,&bands)
        guard bands.contains(where:{$0 > -60}) else{throw Failure.empty}
        return bands
    }
    func converted(to output:Double)->[Float]{
        let n=samples.count/2
        if output==rate{return Array(samples.prefix(131072))}
        let count=min(65536,Int((Double(n)*output/rate).rounded(.up)))
        var result=[Float]();result.reserveCapacity(count*2)
        for i in 0..<count{
            let x=Double(i)*rate/output
            let a=min(Int(x),n-1),b=min(a+1,n-1),f=Float(x-Double(a))
            for c in 0...1{result.append(samples[a*2+c]*(1-f)+samples[b*2+c]*f)}
        }
        return result
    }
}
@MainActor @Observable final class MediaProfile {
    var impulse:AudioExcerpt?
    var irName=""
    var refName=""
    var balance=[Float]()
    var busy=false
    func open(_ isIR:Bool,_ s:Studio){
        let panel=NSOpenPanel();panel.allowedContentTypes=[.audio]
        guard !busy,panel.runModal() == .OK,let url=panel.url else{return}
        busy=true
        Task {
            defer{busy=false}
            do{
                let (clip,curve)=try await Task.detached(priority:.userInitiated){
                    let item=try AudioExcerpt.read(url,impulse:isIR)
                    let bands=try isIR ? []:item.curve()
                    return (item,bands)
                }.value
                if isIR {
                    guard s.processor.impulse(clip.converted(to:s.rateForGraph)) else{throw AudioExcerpt.Failure.empty}
                    impulse=clip;irName=url.lastPathComponent
                    s.signature(.impulse,25)
                }else{
                    balance=curve;refName=url.lastPathComponent;s.processor.reference(curve)
                    s.signature(.match,40)
                }
                s.info=bsText("Файл обработан на этом Mac.")
            }catch{s.info=bsText("Не удалось прочитать звук. Выберите аудиофайл без защиты и без полной тишины.")}
        }
    }
    func clear(_ isIR:Bool,_ s:Studio){
        if isIR {impulse=nil;irName="";s.signature(.impulse,0);_=s.processor.impulse([])}
        else{refName="";balance=[];s.processor.reference([]);s.signature(.match,0)}
    }
}
