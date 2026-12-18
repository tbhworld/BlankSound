import SwiftUI

struct StudioPane:View {
    @Bindable var m:Session
    @Bindable var studio:Studio
    var headset:Headset { studio.runningModel ?? m.headset }
    var showing:Int {studio.lab ? studio.labPage:(studio.proMode ? studio.proPage : studio.page)}
    var tabs:[(Int,String)] {
        if studio.lab{return [(10,bsText("Помощник")),(11,bsText("Микшер")),(12,bsText("Плеер")),(13,bsText("Файлы")),(14,bsText("Слух"))]}
        return studio.proMode ? [(5,bsText("Фильтры")),(6,bsText("Динамика")),(2,"EQ"),(8,bsText("Сцена")),(9,bsText("Анализ"))] : [(0,bsText("Режимы")),(1,bsText("Эффекты")),(7,bsText("Тембр")),(3,"Sound ID")] + (headset.isSony ? [(4,"Sony")]:[])
    }
    var body:some View {
        VStack(spacing:14) {
            rack
            HStack(spacing:10) {
                HStack(spacing:3) {
                    ForEach(tabs,id:\.0){ i,label in
                        Button(label){
                            if studio.lab {studio.labPage=i} else if studio.proMode {studio.proPage=i} else {studio.page=i}
                        }
                            .buttonStyle(Segment(selected:showing==i))
                            .accessibilityAddTraits(showing==i ? .isSelected:[])
                    }
                }.padding(3).background(Color.softFill,in:RoundedRectangle(cornerRadius:11))
                Spacer(minLength:0)
                HStack(spacing:2) {
                    ForEach(0..<2,id:\.self){i in
                        Button(i==0 ? "A":"B"){studio.choose(i)}
                            .buttonStyle(Segment(selected:studio.routeKey==nil && studio.bank==i)).help(bsText("Сравнить два набора настроек"))
                            .accessibilityAddTraits(studio.routeKey==nil && studio.bank==i ? .isSelected:[])
                    }
                }.padding(3).background(Color.softFill,in:RoundedRectangle(cornerRadius:11))
                Button{studio.newName=studio.title;studio.saving=true}label:{
                    Image(systemName:"bookmark").frame(width:32,height:34)
                }.buttonStyle(.plain).help(bsText("Сохранить свой режим")).accessibilityLabel(bsText("Сохранить свой режим"))
                libraryMenu
            }.frame(height:40).disabled(studio.test != nil)
            Group {
                switch showing {
                case 0: CollectionPanel(s:studio,model:headset)
                case 1: effects
                case 3: IdentityPanel(s:studio)
                case 4: LinkPanel(s:studio,model:headset)
                case 5: ParamPanel(s:studio)
                case 6: DynamicsPanel(s:studio)
                case 7: ColorPanel(s:studio)
                case 8: SpacePanel(s:studio)
                case 9: AnalysisPanel(s:studio)
                case 10: AssistantPanel(s:studio)
                case 11: MixerPanel(s:studio)
                case 12: PlayerPanel(player:studio.player,s:studio)
                case 13: FilesPanel(s:studio)
                case 14: EarPanel(s:studio)
                default: equalizer
                }
            }.frame(maxWidth:.infinity).frame(height:320)
        }.frame(height:525)
            .onDisappear {if studio.test != nil {studio.cancelTest()}}
            .sheet(isPresented:$studio.saving){ savePanel }
            .alert(bsText("Удалить сохранённый режим?"),isPresented:Binding(get:{studio.removeCandidate != nil},set:{if !$0 { studio.removeCandidate=nil }}),presenting:studio.removeCandidate){ entry in
                Button(bsText("Отмена"),role:.cancel){}
                Button(bsText("Удалить"),role:.destructive){studio.remove(entry.id)}
            }message:{entry in Text(entry.name)}
    }
    var rack:some View {
        VStack(spacing:11) {
            HStack(spacing:12){
                VStack(alignment:.leading,spacing:4){
                    HStack(spacing:8) {
                        Signature().foregroundStyle(Color.porcelainAccent)
                        Text("Audio Engine 5").font(.system(size:19,weight:.semibold)).tracking(-0.5)
                    }
                    Text((studio.preview != nil ? bsText("Прослушивание") : studio.test != nil ? "Sound ID" : (studio.routeKey == nil ? studio.title : (studio.reportedMode.map {bsText($0.rawValue)} ?? "Sony"))) + "   ·   " + (studio.active ? studio.output : m.title))
                        .font(.system(size:12)).foregroundStyle(Color.muted).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength:4)
                Button{studio.toggleOriginal()} label:{
                    Label(bsText("Оригинал"),systemImage:studio.original ? "checkmark":"arrow.left.arrow.right")
                }.buttonStyle(KeyStyle(accent:studio.original,small:true)).disabled(!studio.active || studio.pending || studio.test != nil || studio.preview != nil)
                    .help(bsText("Сравнить с исходным сигналом при близкой громкости"))
                if studio.pending {ProgressView().controlSize(.small)}
                Toggle(bsText("Обработка звука Mac"),isOn:Binding(get:{studio.active},set:{ on in
                    m.setProcessing(on)
                })).labelsHidden().toggleStyle(.switch).disabled(studio.pending || m.loadingProfile || m.status == .demo)
                    .help(studio.active ? bsText("Выключить обработку"):bsText("Включить обработку звука на Mac"))
            }
            EngineMeter(studio:studio)
        }.padding(.horizontal,19).frame(height:137).frame(maxWidth:.infinity).panel()
    }
    var libraryMenu:some View {
        Menu {
            if !studio.library.isEmpty {
                Section(bsText("Мои режимы")) {
                    ForEach(studio.library){p in Button(p.name){studio.load(p.mix)}}
                }
                Menu(bsText("Удалить режим")) {
                    ForEach(studio.library){p in Button(p.name){studio.removeCandidate=p}}
                }
                Divider()
            }
            Button(studio.bank==0 ? bsText("Копировать A в B"):bsText("Копировать B в A")){studio.copyBank()}
            Button(bsText("Без эффектов")){studio.load(.flat)}
            Button(bsText("В Студии · Микшер")){studio.lab=true;studio.labPage=11}
            Button(bsText("В Студии · Помощник")){studio.lab=true;studio.labPage=10}
            Divider()
            Button(bsText("Импорт профиля…")){studio.readFile()}
            Button(bsText("Экспорт профиля…")){studio.sendFile()}
        }label:{
            Image(systemName:"ellipsis.circle").font(.system(size:18)).frame(width:27,height:32)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(bsText("Мои режимы, копирование и файлы")).accessibilityLabel(bsText("Мои режимы и файлы"))
    }
    var effects:some View {
        VStack(spacing:10){
            LazyVGrid(columns:[GridItem(.flexible(),spacing:28),GridItem(.flexible())],spacing:14) {
                ForEach(Effect.allCases,id:\.rawValue){ which in
                    let v=studio.mix.controls[which.rawValue]
                    let available=which != .correction || headset.measurement != nil
                    VStack(spacing:5){
                        HStack {
                            Text(which.name).font(.system(size:13,weight:.medium))
                            Spacer()
                            Text(available ? which.label(v) : bsText("Нет профиля"))
                                .font(.system(size:13,weight:.semibold)).monospacedDigit().foregroundStyle(Color.porcelainAccent)
                        }
                        PorcelainSlider(name:which.name,range:which.span,value:available ? v:0,change:{studio.adjust(which,$0)})
                            .frame(height:23).disabled(!available)
                    }.opacity(available ? 1:0.6).help(which.help)
                }
            }
            Divider()
            HStack(spacing:6){
                Text(headset.measurement.map{"AutoEQ · "+$0} ?? bsText("AutoEQ недоступен"))
                    .font(.system(size:12)).lineLimit(1).foregroundStyle(Color.muted)
                Spacer()
                Button(bsText("Сбросить эффекты")){
                    var current=studio.mix; current.controls=Mix.flat.controls; studio.load(current)
                }.buttonStyle(KeyStyle(small:true))
            }
        }.padding(.horizontal,20).frame(height:320).panel()
    }
    var equalizer:some View {
        VStack(spacing:15){
            HStack {
                Text(bsText("Эквалайзер")).font(.system(size:17,weight:.semibold))
                Text(bsText("±12 дБ")).font(.system(size:12)).foregroundStyle(Color.muted)
                Spacer()
                if headset.isSony { Toggle(bsText("Прямой EQ"),isOn:Binding(get:{studio.directEQ},set:{studio.setDirectEQ($0)}))
                    .toggleStyle(.switch).controlSize(.small).fixedSize()
                    .help(bsText("Полосы графического EQ не ослабляются компенсацией Sony.")) }
                Button(bsText("Сбросить полосы")){studio.clearGraph()}.buttonStyle(KeyStyle(small:true))
            }
            Graph(labels:Studio.labels,values:studio.gains,range:12){studio.change($0,$1)}
            Text(headset.isSony && studio.directEQ ? bsText("Полосы графического EQ не ослабляются компенсацией Sony.") : bsText("Двойной щелчок по полосе возвращает её на 0 дБ.")).font(.system(size:12)).foregroundStyle(Color.muted)
        }.padding(20).frame(height:320).panel()
    }
    var savePanel:some View {
        VStack(alignment:.leading,spacing:16){
            Text(bsText("Сохранить режим")).font(.title2.bold())
            Text(bsText("Сохранятся эффекты, фильтры и эквалайзер.")).foregroundStyle(Color.muted)
            TextField(bsText("Название"),text:$studio.newName).textFieldStyle(.roundedBorder)
            HStack{Spacer()
                Button(bsText("Отмена")){studio.saving=false}.keyboardShortcut(.cancelAction)
                Button(bsText("Сохранить")){studio.save()}.keyboardShortcut(.defaultAction)
                    .disabled(studio.newName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width:430)
    }
}
struct Segment:ButtonStyle {
    let selected:Bool
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:13,weight:.medium))
            .padding(.horizontal,9).frame(height:32)
            .foregroundStyle(selected ? Color.porcelainAccent:Color.muted)
            .background(selected ? Color.tile:Color.clear,in:RoundedRectangle(cornerRadius:8))
            .shadow(color:Color.black.opacity(selected ? 0.045:0),radius:2,y:1)
            .opacity(configuration.isPressed ? 0.55:1).contentShape(Rectangle())
    }
}
private struct EngineMeter:View {
    let studio:Studio
    var body:some View {
        TimelineView(.animation(minimumInterval:1.0/25,paused:!studio.active)) { _ in
            let (peak,limit,dyn) = studio.meters
            VStack(spacing:8) {
                Canvas {ctx,size in
                    let w=size.width/30
                    for i in 0..<30 {
                        let h=3+(size.height-3)*studio.level(i)
                        let bar=Path(roundedRect:.init(x:CGFloat(i)*w+2,y:size.height-h,width:w-4,height:h),cornerRadius:4)
                        ctx.fill(bar,with:.linearGradient(.init(colors:[.ice,.porcelainAccent]),startPoint:.zero,endPoint:.init(x:0,y:size.height)))
                    }
                }.opacity(studio.active ? 1:0.32).frame(height:29)
                HStack {
                    Text(studio.active ? (studio.original ? bsText("Оригинал"):bsText("Включено")) : bsText("Выключено"))
                        .foregroundStyle(studio.active ? Color.porcelainAccent:Color.muted)
                    Spacer()
                    Text(bsText("Пик  ") + (peak < -90 ? "—":String(format:bsText("%.1f дБTP"),peak)))
                    Spacer()
                    Text(bsText("Лимитер  ") + (studio.active ? String(format:bsText("%.1f дБ"),limit):"—"))
                    Spacer()
                    Text(bsText("Дин. EQ  ") + (studio.active && !studio.original ? String(format:bsText("%.1f дБ"),dyn):"—"))
                }.font(.system(size:12)).foregroundStyle(Color.muted).monospacedDigit()
            }
        }
    }
}
