import SwiftUI

struct StudioKnob:View {
    let name:String
    let range:ClosedRange<Int>
    let value:Int
    let label:String
    var help:String=""
    var action:(Int)->Void
    var body:some View {
        VStack(spacing:5) {
            HStack{
                Text(name).font(.system(size:13,weight:.medium))
                Spacer()
                Text(label).monospacedDigit().font(.system(size:13,weight:.semibold)).foregroundStyle(Color.porcelainAccent)
            }
            PorcelainSlider(name:name,range:range,value:value,change:action).frame(height:23)
        }.help(help.isEmpty ? name:help)
    }
}
struct DynamicsPanel:View {
    @Bindable var s:Studio
    var p:ProMix{s.mix.pro}
    @State var comp=false
    var body:some View {
        VStack(spacing:15){
            HStack{
                Picker(bsText("Раздел"),selection:$comp){
                    Text(bsText("Динамика")).tag(false);Text(bsText("Компрессор")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width:254)
                Spacer()
                Text("True Peak  ·  4×").font(.system(size:12,weight:.medium)).foregroundStyle(Color.porcelainAccent)
                    .padding(.horizontal,10).frame(height:25).background(Color.porcelainAccent.opacity(0.07),in:Capsule())
            }
            if comp{CompressionPanel(s:s)}else{
            LazyVGrid(columns:[GridItem(.flexible(),spacing:28),GridItem(.flexible())],spacing:14){
                StudioKnob(name:bsText("Саббас"),range:0...100,value:p.sub,label:"\(p.sub)%",help:bsText("Плавный подъём на 41 Гц до +6 дБ.")){v in s.editPro{$0.sub=v}}
                StudioKnob(name:bsText("Атака"),range:-100...100,value:p.punch,label:String(format:"%+d%%",p.punch),help:bsText("Смягчает или подчёркивает начало ударов. Ноль оставляет атаку без изменений.")){v in s.editPro{$0.punch=v}}
                StudioKnob(name:bsText("Деэссер"),range:0...100,value:p.ess,label:"\(p.ess)%",help:bsText("Временно приглушает выделяющиеся шипящие согласные.")){v in s.editPro{$0.ess=v}}
                StudioKnob(name:bsText("Частота деэссера"),range:45...100,value:p.hz/100,label:bsText("\(p.hz) Гц","\(p.hz) Hz")){v in s.editPro{$0.hz=v*100}}
                StudioKnob(name:bsText("Порог лимитера"),range:1...6,value:s.mix.controls[7],label:bsText("−\(s.mix.controls[7]) дБTP","−\(s.mix.controls[7]) dBTP"),help:bsText("Максимальный расчётный пик. Между отсчётами проверяются ещё три точки.")){v in s.adjust(.ceiling,v)}
                StudioKnob(name:bsText("Динамический EQ"),range:0...100,value:s.mix.controls[4],label:"\(s.mix.controls[4])%",help:Effect.dynamic.help){v in s.adjust(.dynamic,v)}
            }
            Divider()
            HStack{
                TimelineView(.periodic(from:Date(),by:0.14)){ _ in
                    Text(bsText("Деэссер  ") + (s.active && !s.original ? String(format:bsText("−%.1f дБ"),s.attenuation.0):"—"))
                        .font(.system(size:12)).monospacedDigit().foregroundStyle(Color.muted)
                }
                Spacer()
                Button(bsText("Сбросить динамику")){
                    var m=s.mix;m.pro=ProMix(filters:m.pro.filters);m.controls[4]=0;m.controls[7]=1;s.load(m)
                }.buttonStyle(KeyStyle(small:true))
            }
            }
        }.padding(.horizontal,20).frame(height:320).panel()
    }
}
struct LinkPanel:View {
    @Bindable var s:Studio
    let model:Headset
    var status:String {
        guard s.followSony else {return bsText("Усиление Mac и Sony складывается.")}
        guard let c=s.reportedCurve else{return bsText("Ждём данные эквалайзера Sony.")}
        if c.id==0{return bsText("Эквалайзер Sony выключен.")}
        if !c.valid{return bsText("Наушники не передали уровни полос.")}
        return c.title+" · "+String(c.values.count)+bsText(" полос. Коррекция применяется только на Mac.")
    }
    var body:some View {
        VStack(spacing:10){
            HStack {
                Text(bsText("Учитывать эквалайзер Sony")).font(.system(size:16,weight:.semibold))
                Spacer()
                TimelineView(.periodic(from:Date(),by:0.25)){_ in
                    if s.followSony && s.active && !s.original {
                        Text(String(format:bsText("до −%.1f дБ"),s.attenuation.1)).font(.system(size:12)).monospacedDigit().foregroundStyle(Color.muted)
                    }
                }
                Toggle(bsText("Учитывать эквалайзер Sony"),isOn:Binding(get:{s.followSony},set:s.setFollow)).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }.help(bsText("При совпадении подъёмов на Mac и в наушниках движок уменьшает повторное усиление до 5 дБ на полосу."))
            Text(status).font(.system(size:12)).foregroundStyle(Color.muted).frame(maxWidth:.infinity,alignment:.leading)
            Divider()
            HStack{
                Text(bsText("Профили окружения")).font(.system(size:15,weight:.semibold))
                Spacer()
                Text(model.rawValue).font(.system(size:12)).foregroundStyle(Color.muted)
            }
            ForEach(Listening.allCases,id:\.self){ mode in
                let route=s.routes[s.key(mode,model)]
                HStack(spacing:8){
                    Image(systemName:mode.icon).frame(width:22).foregroundStyle(mode == s.reportedMode ? Color.porcelainAccent:Color.muted)
                    Text(bsText(mode.rawValue)).font(.system(size:13,weight:.medium)).frame(width:138,alignment:.leading)
                    Text(route.map{m in SoundMode.catalog.first{$0.mix==m}?.name ?? s.library.first{$0.mix==m}?.name ?? bsText("Свои настройки")} ?? bsText("Без привязки"))
                        .foregroundStyle(Color.muted).lineLimit(1)
                    Spacer()
                    if route == nil || route != s.mix {
                        Button(route==nil ? bsText("Привязать"):bsText("Заменить")){s.bind(mode,model,enabled:true)}
                            .buttonStyle(KeyStyle(small:true)).help(bsText("Сохранить текущий звук для этого режима"))
                    }
                    if route != nil {
                        Button{ s.bind(mode,model,enabled:false) }label:{Image(systemName:"xmark.circle").frame(width:30,height:30)}
                            .buttonStyle(.plain).help(bsText("Снять привязку")).accessibilityLabel(bsText("Снять привязку ")+bsText(mode.rawValue))
                    }
                }.frame(height:35)
            }
            Text(bsText("Привяжите текущий звук к режиму. При следующем переключении наушников Студия загрузит его автоматически."))
                .lineLimit(2).font(.system(size:12)).foregroundStyle(Color.muted).frame(maxWidth:.infinity,alignment:.leading)
        }.padding(.horizontal,20).frame(height:320).panel()
    }
}
struct IdentityPanel:View {
    @Bindable var s:Studio
    var body:some View {
        VStack(spacing:14){
            if let t=s.test {
                if t.done {
                    Image(systemName:"checkmark.circle").font(.system(size:34)).foregroundStyle(Color.porcelainAccent)
                    Text(bsText("Ваш звук готов")).font(.title2.bold())
                    Text(bsText("Сейчас играет итоговый вариант. При сохранении он появится в «Моих режимах» и станет текущим.")).frame(width:390).multilineTextAlignment(.center).foregroundStyle(Color.muted)
                    HStack { Button(bsText("Отмена")){s.cancelTest()}.buttonStyle(KeyStyle())
                        Button(bsText("Сохранить Sound ID")){s.useTest()}.buttonStyle(KeyStyle(accent:true)) }
                } else {
                    let question=ListeningTest.questions[t.step]
                    HStack{Text("Sound ID").font(.system(size:16,weight:.semibold));Spacer()
                        Text(bsText("\(t.step+1) из 8","\(t.step+1) of 8")).foregroundStyle(Color.muted)
                        Button(bsText("Отмена")){s.cancelTest()}.buttonStyle(.plain).padding(.leading,12)}
                    HStack(spacing:6){ForEach(0..<8,id:\.self){i in Capsule().fill(i<=t.step ? Color.porcelainAccent:Color.softFill).frame(height:4)}}
                    Text(question.0).font(.system(size:20,weight:.semibold)).padding(.top,3)
                    Text(question.1).foregroundStyle(Color.muted)
                    HStack(spacing:14){
                        ForEach(0..<2,id:\.self){i in
                            let on=t.hearing==i
                            Button{s.hear(i)}label:{
                                HStack{Image(systemName:on ? "waveform":"play.fill");Text(i==0 ? bsText("Вариант A"):bsText("Вариант B"))}
                                    .font(.system(size:15,weight:.medium)).frame(width:180,height:52)
                                    .foregroundStyle(on ? Color.porcelainAccent:Color.ink)
                                    .background(on ? Color.porcelainAccent.opacity(0.09):Color.softFill,in:RoundedRectangle(cornerRadius:13))
                                    .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(on ? Color.porcelainAccent:.clear))
                            }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
                        }
                    }
                    HStack(spacing:18){
                        Button(bsText("Без разницы")){s.advance(nil)}.buttonStyle(.plain)
                        Button(t.hearing.map{$0==0 ? bsText("Выбрать A"):bsText("Выбрать B")} ?? bsText("Выбрать")){s.advance(t.hearing)}
                            .buttonStyle(KeyStyle(accent:true)).disabled(t.hearing==nil)
                    }
                }
            } else {
                Image(systemName:"waveform.badge.magnifyingglass").font(.system(size:35)).foregroundStyle(Color.porcelainAccent)
                Text("Sound ID").font(.system(size:24,weight:.semibold))
                Text(bsText("Включите знакомую песню и сравните 8 пар настроек. Выбирайте то, что приятнее слушать. Можно пропустить любой шаг."))
                    .multilineTextAlignment(.center).lineSpacing(3).frame(width:395).foregroundStyle(Color.muted)
                Button(bsText("Начать сравнение")){s.beginTest()}.buttonStyle(KeyStyle(accent:true)).disabled(!s.active || s.pending)
                Text(s.active ? bsText("За основу возьмём текущие настройки."):bsText("Сначала включите обработку звука вверху.")).font(.system(size:12)).foregroundStyle(Color.muted)
            }
        }.padding(.horizontal,20).frame(maxWidth:.infinity).frame(height:320).panel()
    }
}
