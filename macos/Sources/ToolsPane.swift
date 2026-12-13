import SwiftUI
struct AssistantPanel:View{
    @Bindable var s:Studio
    var suggestion:SoundSuggestion?{SoundSuggestion.suggest(s.request,base:s.mix)}
    var body:some View {
        VStack(alignment:.leading,spacing:13){
            HStack{
                Label("Sound Assistant",systemImage:"waveform.and.magnifyingglass").font(.system(size:18,weight:.semibold))
                Spacer()
                Text(bsText("Локально  ·  Словарь фраз")).font(.caption).foregroundStyle(Color.muted)
            }
            TextField(bsText("Например, глубокий бас, вокал ближе, мягкие верха"),text:$s.request,axis:.vertical)
                .textFieldStyle(.plain).lineLimit(2...3).padding(13).background(Color.softFill,in:RoundedRectangle(cornerRadius:12))
                .onChange(of:s.request){_,_ in if s.preview != nil {s.endPreview()} }
            HStack(spacing:7){
                ForEach([bsText("Глубокий бас"),bsText("Шире сцену"),bsText("Вокал ближе"),bsText("Мягкий верх")],id:\.self){str in
                    Button(str){s.request+=(s.request.isEmpty ? "":", ")+str}.buttonStyle(KeyStyle(small:true))
                }
            }
            Text(suggestion?.notes.joined(separator:"   ·   ") ?? (s.request.isEmpty ? bsText("Опиши желаемый звук или выбери подсказки."):bsText("Фраза не распознана. Попробуй короткое описание или название режима.")))
                .font(.system(size:13)).foregroundStyle(Color.muted).lineLimit(3).frame(height:50,alignment:.topLeading)
            Divider()
            HStack{
                Button(bsText("Очистить")){s.request="";s.endPreview()}.buttonStyle(.plain)
                Spacer()
                Button(s.preview != nil ? bsText("Вернуться"):bsText("Послушать")){
                    if s.preview != nil{s.endPreview()}else if let a=suggestion{s.listen(a.mix)}
                }.buttonStyle(KeyStyle(small:true)).disabled(!s.active || s.pending || suggestion==nil)
                Button(bsText("Применить")){if let a=suggestion{s.load(a.mix);s.info=bsText("Звук изменён. Чтобы сохранить режим, нажмите закладку.")}}
                    .buttonStyle(KeyStyle(accent:true,small:true)).disabled(suggestion==nil || suggestion?.mix==s.mix)
            }
        }.padding(.horizontal,21).frame(height:320).panel().onDisappear{if s.preview != nil{s.endPreview()}}
    }
}
struct EarPanel:View{
    @Bindable var s:Studio
    var body:some View{
        VStack(spacing:14){
            HStack{
                Label(bsText("Личный профиль"),systemImage:"ear").font(.system(size:17,weight:.semibold))
                Spacer()
                Toggle(bsText("Включено"),isOn:Binding(get:{s.earEnabled},set:{s.earEnabled=$0;s.earsChanged()})).toggleStyle(.switch).labelsHidden()
            }
            HStack(spacing:30){
                ForEach(0..<2,id:\.self){side in
                    VStack(alignment:.leading,spacing:10){
                        Text(side==0 ? bsText("Левый канал"):bsText("Правый канал")).font(.headline)
                        ForEach(0..<3,id:\.self){band in
                            let i=side*3+band
                            StudioKnob(name:[bsText("Низкие"),bsText("Средние"),bsText("Высокие")][band],range:-6...6,value:s.ears[i],label:String(format:bsText("%+d дБ"),s.ears[i])){
                                s.ears[i]=$0;s.earEnabled=true;s.earsChanged()
                            }
                        }
                    }
                }
            }
            Divider()
            HStack{
                Text(bsText("Применяется ко всем режимам Студии на этом Mac.")).font(.caption).foregroundStyle(Color.muted)
                Spacer()
                Button(bsText("Сбросить")){s.ears=Array(repeating:0,count:6);s.earEnabled=false;s.earsChanged()}.buttonStyle(KeyStyle(small:true))
            }
        }.padding(.horizontal,21).frame(height:320).panel()
    }
}
struct FilesPanel:View{
    let s:Studio
    var body:some View{
        VStack(spacing:12){
            row(false)
            Divider()
            row(true)
            Text(bsText("Файлы действуют до выхода из BlankSound. В профиль входят только уровни эффектов.")).font(.caption).foregroundStyle(Color.muted)
        }.padding(.horizontal,21).frame(height:320).panel()
    }
    func row(_ ir:Bool)->some View {
        let media=s.media,name=ir ? media.irName:media.refName
        return VStack(alignment:.leading,spacing:7){
            HStack{
                Label(ir ? bsText("Импульс помещения"):bsText("Эталонный трек"),systemImage:ir ? "waveform.path":"music.note").font(.system(size:16,weight:.semibold))
                Spacer()
                if !name.isEmpty{
                    Button(bsText("Убрать")){media.clear(ir,s)}.buttonStyle(.plain).disabled(media.busy)
                }
                Button(name.isEmpty ? bsText("Выбрать файл…"):bsText("Заменить…")){media.open(ir,s)}.buttonStyle(KeyStyle(small:true)).disabled(media.busy)
            }
            Text(name.isEmpty ? (ir ? bsText("WAV или AIFF · первые 65 536 отсчётов при частоте выхода"):bsText("Частотный баланс по фрагменту до 30 секунд из середины трека")):name)
                .lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted).font(.caption)
            FXControl(s,ir ? .impulse:.match).disabled(name.isEmpty || media.busy).opacity(name.isEmpty ? 0.55:1)
        }
    }
}
struct MixerPanel:View{
    @Bindable var s:Studio
    var x:SourceMixer{s.sources}
    var locked:Bool{s.active || s.pending}
    var body:some View{
        VStack(spacing:10){
            HStack{
                Text(bsText("Микшер")).font(.system(size:17,weight:.semibold))
                Spacer()
                if !x.channels.isEmpty{
                    Picker(bsText("Канал"),selection:Binding(get:{x.index},set:{if x.channels.indices.contains($0){x.index=$0}})){
                        ForEach(Array(x.channels.enumerated()),id:\.element.id){i,item in Text(item.name).tag(i)}
                    }.labelsHidden().frame(width:177)
                    Button{ x.removeCurrent() }label:{Image(systemName:"minus.circle")}.disabled(locked).help(bsText("Убрать канал"))
                }
                Button{x.refresh()}label:{Image(systemName:"arrow.clockwise")}.buttonStyle(.plain).help(bsText("Обновить список аудиоприложений"))
                Menu(bsText("Добавить")){
                    ForEach(x.available){ item in
                        Button((item.live ? "●  ":"")+item.name){
                            x.channels.append(ChannelRule(id:item.id,name:item.name));x.index=x.channels.count-1;x.write()
                        }.disabled(x.channels.contains(where:{$0.id==item.id}))
                    }
                    if x.available.isEmpty{Text(bsText("Запустите музыку и обновите список"))}
                }.fixedSize().disabled(locked || x.channels.count>=4)
            }.frame(height:30)
            if x.channels.indices.contains(x.index){
                let ch=x.channels[x.index]
                Graph(labels:Studio.labels,values:ch.bands,range:12){i,v in
                    if let selected=x.channels.firstIndex(where:{$0.id==ch.id}){x.channels[selected].bands[i]=v;x.write()}
                }.frame(height:144).id(ch.id)
                HStack(spacing:16){
                    StudioKnob(name:bsText("Уровень канала"),range:-60...0,value:ch.trim,label:ch.trim == -60 ? bsText("Без звука"):bsText("\(ch.trim) дБ","\(ch.trim) dB")){v in
                        if let selected=x.channels.firstIndex(where:{$0.id==ch.id}){x.channels[selected].trim=v;x.write()}
                    }
                    TimelineView(.periodic(from:Date(),by:0.1)){_ in
                        let level=x.strips[ch.id]?.peak ?? 0
                        Text(!s.active ? bsText("Пауза"):(!x.connected.contains(ch.id) ? bsText("Вне микшера"):(level<0.0000001 ? bsText("Тишина"):String(format:bsText("%.1f дБ"),20*log10(level)))))
                            .font(.caption).monospacedDigit().frame(width:78).foregroundStyle(Color.muted)
                    }
                    Button(bsText("Сбросить")){if let selected=x.channels.firstIndex(where:{$0.id==ch.id}){x.channels[selected]=ChannelRule(id:ch.id,name:ch.name);x.write()}}.buttonStyle(KeyStyle(small:true))
                }
            }else{
                Spacer()
                Image(systemName:"slider.vertical.3").font(.system(size:35)).foregroundStyle(Color.porcelainAccent)
                Text(bsText("Отдельный звук для каждого приложения")).font(.headline)
                Text(bsText("Запустите воспроизведение, обновите список и добавьте до четырёх каналов. У каждого будет свой EQ и уровень перед общей обработкой.")).multilineTextAlignment(.center).foregroundStyle(Color.muted).frame(width:420)
                Spacer()
            }
            Text(locked ? bsText("Для изменения состава каналов или после перезапуска плеера выключите и включите Студию."):bsText("Добавьте работающие приложения до включения Студии. Браузер может объединять вкладки."))
                .frame(maxWidth:.infinity,alignment:.leading).font(.caption).foregroundStyle(Color.muted).lineLimit(2)
        }.padding(.horizontal,20).padding(.vertical,14).frame(height:320).panel().onAppear{x.refresh()}
    }
}
