import Foundation
import CoreAudio
extension Checks {
    @MainActor static func checkSonyPreference() {
        let suite = "BlankSound.Tests." + UUID().uuidString
        let prefs = UserDefaults(suiteName:suite)!
        defer { prefs.removePersistentDomain(forName:suite) }
        let studio = Studio(prefs:prefs)
        check(!studio.followSony && studio.directEQ)
        let curve = Curve(id:0x11,values:[0,0,4,0,0,0])
        studio.receive(.xm5,.cancel,curve)
        // Exercise the UI load path, both banks, and updates from the headphones.
        for value in [false,true,false] {
            if studio.followSony != value { studio.setFollow(value) }
            for (i,preset) in SoundMode.catalog.enumerated() {
                studio.choose(i % 2)
                studio.load(preset.mix)
                studio.change(5,6)
                studio.receive(.xm5,i % 2 == 0 ? .ambient:.cancel,curve)
                check(studio.followSony == value)
            }
            studio.receive(nil,nil,nil)
            studio.receive(.xm5,.cancel,curve)
            check(studio.followSony == value)
            check(Studio(prefs:prefs).followSony == value)
        }
        // Verify the actual DSP control with Direct EQ disabled and overlapping boosts.
        studio.load(.flat)
        studio.setDirectEQ(false)
        studio.processor.prepare(sampleRate:44100)
        for enabled in [false,true,false] {
            studio.setFollow(enabled)
            studio.change(5,6)
            var pcm = [Float](repeating:0,count:882)
            for _ in 0..<40 { studio.processor.process(&pcm,frameCount:441,channelCount:2) }
            let reduction=studio.processor.attenuation.1
            check(enabled ? reduction > 3.9 : reduction == 0)
        }
        check(!Studio(prefs:prefs).followSony)
        prefs.set(true,forKey:"engine4.follow")
        check(!Studio(prefs:prefs).followSony)
    }
    @MainActor static func studioChecks() throws {
        checkSonyPreference()
        // Drive the same edit path as Graph, using the XM5 sample rate and a
        // synthetic Sony boost. Measure the relative output without audio I/O.
        let eq=Studio()
        eq.disabledForTesting=true
        eq.choose(0);eq.load(.flat)
        eq.processor.ears([0,0,0,0,0,0])
        eq.processor.sony([0,0,4,0,0,0],enabled:true)
        eq.processor.prepare(sampleRate:44100)
        func measure(_ direct:Bool, _ gain:Int)->Double {
            eq.setDirectEQ(direct);eq.change(5,gain)
            var pcm=[Float](repeating:0,count:882)
            var a=0.0,b=0.0,c=0.0,d=0.0
            let k=2*Double.pi/44100
            for block in 0..<200 {
                for j in 0..<441 {
                    let t=Double(j+441*block)*k
                    pcm[2*j]=Float(0.025*(sin(1000*t)+sin(63*t)))
                    pcm[2*j+1]=pcm[2*j]
                }
                eq.processor.process(&pcm,frameCount:441,channelCount:2)
                if block<100 {continue}
                for j in 0..<441 {
                    let t=Double(j+441*block)*k,x=Double(pcm[2*j])
                    a+=x*sin(1000*t);b+=x*cos(1000*t);c+=x*sin(63*t);d+=x*cos(63*t)
                }
            }
            return 20*log10(hypot(a,b)/hypot(c,d))
        }
        let compensated=measure(false,6),direct=measure(true,6),cut=measure(true,-6)
        print("Studio.change 44.1 kHz, Sony +4, EQ +6, direct +6, direct -6",compensated,direct,cut)
        check(abs(compensated-2)<0.1 && abs(direct-6)<0.1 && abs(cut+6)<0.1)
        let session=Studio()
        session.disabledForTesting=true
        session.choose(0); session.load(.flat)
        let hifi=SoundMode.catalog[0].mix
        session.load(hifi); session.copyBank()
        session.choose(1); session.adjust(.crossfeed,28)
        check(session.gains==hifi.eq && session.mix.controls[5]==28)
        session.newName="  Мой звук  ";session.save()
        check(session.library.first?.name=="Мой звук")
        let bytes=try session.mix.data()
        check(Mix.decode(bytes)==session.mix)
        let id=session.library[0].id
        session.choose(0);check(session.mix==hifi && !session.original)
        session.remove(id);check(!session.library.contains{$0.id==id})
        let old=try JSONEncoder().encode([1,0,0,0,0,0,0,0,0,-12])
        check(Mix.decode(old)?.controls==Mix.flat.controls && Mix.decode(old)?.eq.last == -12)
        var invalid=hifi;invalid.controls[7]=0
        let bad=try invalid.data()
        check(Mix.decode(bad)==nil)
        invalid.controls=[];session.load(invalid);check(session.mix==hifi)
        session.adjust(.width,999); session.adjust(.bass,-24);session.adjust(.ceiling,0)
        check(session.mix.controls[2]==150 && session.mix.controls[1]==0 && session.mix.controls[7]==1)
        check(Headset.xx.correctionID==0 && Headset.xm5.correctionID==5 && Headset.xm6.correctionID==6)
        check(SoundMode.catalog.count==36 && SoundMode.catalog.allSatisfy{$0.mix.valid})
        let oldMix = Data(#"{"eq":[0,0,0,0,0,0,0,0,0,0],"controls":[0,0,100,0,0,0,0,1]}"#.utf8)
        check(Mix.decode(oldMix) == Mix.flat)
        session.load(hifi)
        for i in 0..<20 {
            session.editPro{$0.filters.append(ParamBand(hz:80+200*i,gain:10-i,scope:i%3))}
        }
        let loaded=try session.mix.data()
        check(Mix.decode(loaded)==session.mix && session.mix.pro.filters.count==20)
        session.editPro{$0.filters.append(ParamBand())}
        check(session.mix.pro.filters.count==20)
        session.editPro{$0.filters[0].q=1}
        check(session.mix.pro.filters[0].q==100)
        session.load(hifi)
        session.receive(.xm5,.cancel,Curve(id:0x11,values:[8,-1,1,0,3,5]))
        check(session.reportedMode == .cancel && session.reportedCurve?.values.first == 8)
        session.bind(.cancel,.xm5,enabled:true)
        session.adjust(.bass,31)
        let stored=session.mix
        check(session.routeKey != nil && session.memory[0]==hifi)
        session.receive(.xm5,.ambient,nil)
        check(session.mix==hifi && session.routeKey==nil)
        session.load(.flat);session.bind(.ambient,.xm5,enabled:true)
        session.receive(.xm5,.cancel,nil)
        check(session.mix==stored)
        session.receive(.xm5,.ambient,nil)
        check(session.mix == .flat && session.routeKey != nil)
        session.receive(.xm6,.cancel,nil)
        check(session.routeKey==nil)
        session.receive(.xm5,.cancel,nil); session.bind(.cancel,.xm5,enabled:false)
        check(session.mix == .flat && session.routeKey==nil)
        session.receive(nil,nil,nil)
        session.active=true;session.load(hifi);session.beginTest()
        session.hear(0);session.advance(0);session.cancelTest()
        check(session.mix==hifi && session.test==nil)
        session.beginTest()
        for i in 0..<8 {
            session.hear(0);check(session.test?.hearing==0)
            session.hear(1);check(session.test?.hearing==1)
            session.advance(i==4 ? nil:1)
            check(session.mix==hifi)
        }
        check(session.test?.done==true)
        session.useTest()
        check(session.mix.pro.ess==hifi.pro.ess && session.mix.pro.sub>hifi.pro.sub && session.mix.valid)
        check(session.library.first?.mix==session.mix && session.test==nil)
        session.active=false
        let proc=DSP()
        proc.select(.xm5);proc.volume(0.35);proc.prepare(sampleRate:44100)
        let tap=SystemAudioTapEngine(processor:proc)
        let frames=441
        let left=UnsafeMutablePointer<Float>.allocate(capacity:frames)
        let right=UnsafeMutablePointer<Float>.allocate(capacity:frames)
        let out=UnsafeMutablePointer<Float>.allocate(capacity:frames*2)
        let inputs=AudioBufferList.allocate(maximumBuffers:2)
        let outputs=AudioBufferList.allocate(maximumBuffers:1)
        defer {left.deallocate();right.deallocate();out.deallocate();free(inputs.unsafeMutablePointer);free(outputs.unsafeMutablePointer)}
        inputs[0]=AudioBuffer(mNumberChannels:1,mDataByteSize:UInt32(frames*4),mData:left)
        inputs[1]=AudioBuffer(mNumberChannels:1,mDataByteSize:UInt32(frames*4),mData:right)
        outputs[0]=AudioBuffer(mNumberChannels:2,mDataByteSize:UInt32(frames*8),mData:out)
        var results=Set<Int>()
        var renderTime:TimeInterval=0
        for mode in SoundMode.catalog {
            proc.set(mode.mix)
            var low=0.0,mid=0.0,peak:Float=0,stereo=0.0
            for k in 0..<120 {
                for i in 0..<frames {
                    let t=Double(frames*k+i)*2*Double.pi/44100.0
                    left[i]=Float(0.15*sin(t*60)+0.13*sin(t*2400)+0.13*sin(t*500))
                    right[i]=Float(0.15*sin(t*60)+0.08*sin(t*2400)+0.10*sin(t*7400))
                }
                let start=ProcessInfo.processInfo.systemUptime
                tap.handleUnifiedRender(inputData:UnsafePointer(inputs.unsafeMutablePointer),outputData:outputs.unsafeMutablePointer,tapStreamCount:2)
                renderTime+=ProcessInfo.processInfo.systemUptime-start
                if k<70{continue}
                for i in 0..<frames {
                    let a=Double(out[i*2]), b=Double(out[i*2+1])
                    if !a.isFinite || !b.isFinite {fatalError("Non-finite audio")}
                    peak=max(peak,abs(out[i*2]),abs(out[i*2+1]))
                    low+=a*a;mid+=b*b;stereo+=abs(a-b)
                }
            }
            check(peak>0.01 && peak<0.892 && stereo>1)
            check(proc.meters.0 > -60)
            results.insert(Int((low/mid*100000).rounded()))
        }
        check(results.count==36)
        print(String(format:"OK · 36 profiles / split stereo tap → DSP → interleaved output, %.2f ms per 10 ms block",1000*renderTime/4320))
    }
}
