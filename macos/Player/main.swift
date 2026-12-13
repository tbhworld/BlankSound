// Own process: BlankSound excludes its render callback from the system tap.
// This source must go through the same tap as any other playing application.
import AVFoundation
import Foundation
guard CommandLine.arguments.count==2 else{exit(1)}
func reply(_ line:String){
    try? FileHandle.standardOutput.write(contentsOf:Data((line+"\n").utf8))
}
do {
    let source=URL(fileURLWithPath:CommandLine.arguments[1])
    let player=try AVAudioPlayer(contentsOf:source)
    guard player.prepareToPlay(),player.duration>0 else {exit(2)}
    reply("duration \(player.duration)")
    var playing=false
    while let command=readLine(){
        switch command{
        case "play":
            playing=player.play()
            if !playing {reply("error")}
        case "pause":playing=false;player.pause()
        case "poll":
            if playing && !player.isPlaying{playing=false;reply("end")}
            else{reply("time \(player.currentTime)")}
        case "quit":player.stop();exit(0)
        default:
            if let t=Double(command),t.isFinite {player.currentTime=max(0,min(t,player.duration))}
        }
    }
    player.stop()
} catch {reply("error");exit(2)}
