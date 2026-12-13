import AppKit
import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
@Observable @MainActor final class LocalPlayer {
    var urls=[URL]()
    var index=0; var playing=false; var ready=false
    var duration=0.0; var position=0.0
    var picture:NSImage?
    var name=""; var artist=""; var error=""
    @ObservationIgnored var child:Process?
    @ObservationIgnored var stdin:FileHandle?
    @ObservationIgnored var poll:Task<Void,Never>?
    @ObservationIgnored var token=UUID()
    func close(){
        token=UUID();poll?.cancel()
        if child?.isRunning==true {try? stdin?.write(contentsOf:Data("quit\n".utf8))}
        try? stdin?.close();stdin=nil;child=nil
        playing=false;ready=false;position=0;duration=0
    }
    func send(_ line:String){
        guard let child,child.isRunning,let stdin else{failed();return}
        do{try stdin.write(contentsOf:Data((line+"\n").utf8))}catch{failed()}
    }
    func failed(){close();error=bsText("Не удалось воспроизвести файл. Попробуйте WAV, FLAC или MP3.")}
    func open(){
        let panel=NSOpenPanel();panel.allowedContentTypes=[.audio];panel.allowsMultipleSelection=true
        guard panel.runModal() == .OK,!panel.urls.isEmpty else{return}
        urls=panel.urls;select(0,autoplay:false)
    }
    func select(_ i:Int,autoplay:Bool){
        guard urls.indices.contains(i) else{return}
        close()
        let current=token
        index=i
        let url=urls[i]
        name=url.deletingPathExtension().lastPathComponent;artist=url.pathExtension.uppercased();picture=nil;error=""
        let p=Process(),inPipe=Pipe(),outPipe=Pipe()
        p.executableURL=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/BlankPlayer")
        p.arguments=[url.path];p.standardInput=inPipe;p.standardOutput=outPipe
        do{try p.run()}catch{failed();return}
        child=p;stdin=inPipe.fileHandleForWriting
        let handle=outPipe.fileHandleForReading
        Task{[weak self] in
            do {
                for try await line in handle.bytes.lines {
                    guard let self,current==self.token else{return}
                    self.receive(line,autoplay:autoplay)
                }
            }catch{}
            if current==self?.token {self?.failed()}
        }
        Task{[weak self] in
            let asset=AVURLAsset(url:url)
            guard let meta=try? await asset.load(.commonMetadata) else{return}
            for item in meta{
                let key=item.commonKey
                if key == .commonKeyArtwork,let data=try? await item.load(.dataValue),data.count<15_000_000,let image=NSImage(data:data),current==self?.token{
                    self?.picture=image
                }else if key == .commonKeyArtist || key == .commonKeyTitle,let text=try? await item.load(.stringValue),!text.isEmpty,current==self?.token {
                    if key == .commonKeyArtist {self?.artist=text}else{self?.name=text}
                }
            }
        }
    }
    func receive(_ line:String,autoplay:Bool){
        let number=Double(line.split(separator:" ").last ?? "") ?? 0
        if line.hasPrefix("duration "),number>0,number.isFinite {
            ready=true;duration=number
            if autoplay{toggle()}
        }else if line.hasPrefix("time "),number.isFinite{position=number}
        else if line=="end" {
            if index+1<urls.count{select(index+1,autoplay:true)}
            else{playing=false;position=0;poll?.cancel();send("0")}
        }else if line=="error"{failed()}
    }
    func toggle(){
        guard ready else{return}
        poll?.cancel()
        playing.toggle()
        send(playing ? "play":"pause")
        if playing{
            poll=Task{[weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for:.milliseconds(220))
                    guard !Task.isCancelled,let self,self.playing else{return}
                    self.send("poll")
                }
            }
        }
    }
    func seek(_ t:Double){guard ready else{return};position=t;send(String(t))}
    func time(_ t:Double)->String{String(format:"%d:%02d",Int(t)/60,Int(t)%60)}
}
