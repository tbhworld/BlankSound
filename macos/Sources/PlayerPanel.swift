import SwiftUI
struct PlayerPanel:View{
    @Bindable var player:LocalPlayer
    let s:Studio
    var body:some View {
        VStack(spacing:18){
            HStack{
                Label(bsText("Сейчас играет"),systemImage:"music.note.list").font(.system(size:17,weight:.semibold))
                Spacer()
                if !player.urls.isEmpty {
                    Menu(bsText("\(player.index+1) из \(player.urls.count)","\(player.index+1) of \(player.urls.count)")){
                        ForEach(Array(player.urls.enumerated()),id:\.offset){i,url in
                            Button(url.lastPathComponent){player.select(i,autoplay:player.playing)}
                        }
                    }.fixedSize()
                }
                Button(bsText("Открыть музыку…")){player.open()}.buttonStyle(KeyStyle(small:true))
            }
            HStack(spacing:22){
                Group{
                    if let image=player.picture{Image(nsImage:image).resizable().scaledToFill()}
                    else{ Artwork(index:SoundMode.catalog.firstIndex(where:{$0.mix==s.mix}) ?? 0)
                        .overlay{Image(systemName:"music.note").font(.system(size:49,weight:.semibold)).foregroundStyle(.white.opacity(0.94))} }
                }.frame(width:157,height:157).clipShape(RoundedRectangle(cornerRadius:15))
                VStack(alignment:.leading,spacing:9){
                    Text(player.name.isEmpty ? bsText("Музыка с Mac"):player.name).font(.system(size:21,weight:.semibold)).lineLimit(1)
                    Text(player.artist.isEmpty ? bsText("Выбери один или несколько треков"):player.artist).lineLimit(1).foregroundStyle(Color.muted)
                    Slider(value:Binding(get:{player.position},set:{player.seek($0)}),in:0...max(0.1,player.duration)).disabled(!player.ready)
                    HStack{
                        Text(player.time(player.position));Spacer();Text(player.time(player.duration))
                    }.font(.caption).foregroundStyle(Color.muted).monospacedDigit()
                    HStack(spacing:25){
                        Spacer()
                        Button{player.select(player.index-1,autoplay:player.playing)}label:{Image(systemName:"backward.fill")}.disabled(player.index==0).accessibilityLabel(bsText("Предыдущий"))
                        Button{player.toggle()}label:{Image(systemName:player.playing ? "pause.circle.fill":"play.circle.fill").font(.system(size:38)).foregroundStyle(Color.porcelainAccent)}.disabled(!player.ready).accessibilityLabel(player.playing ? bsText("Пауза"):bsText("Воспроизвести"))
                        Button{player.select(player.index+1,autoplay:player.playing)}label:{Image(systemName:"forward.fill")}.disabled(player.index+1>=player.urls.count).accessibilityLabel(bsText("Следующий"))
                        Spacer()
                    }.buttonStyle(.plain).font(.system(size:17))
                }
            }
            Divider()
            HStack{
                Text(player.error.isEmpty ? (s.active ? bsText("Обработка  ·  ")+(s.original ? bsText("Оригинал"):s.title):bsText("Системный выход  ·  Студия выключена")):player.error)
                    .foregroundStyle(Color.muted).font(.caption).lineLimit(2)
                Spacer()
                Button(bsText("Режимы")){s.lab=false;s.proMode=false;s.page=0}.buttonStyle(KeyStyle(small:true))
            }
        }.padding(.horizontal,21).frame(height:320).panel()
    }
}
