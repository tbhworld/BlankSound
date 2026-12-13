import SwiftUI

struct Sound: View {
    @Bindable var m:Session
    var ambient: Bool { m.state.noise?.mode == .ambient }
    var available: Bool { m.ready && m.state.noise != nil && !m.busy }
    var level:Int { m.previewLevel ?? m.state.noise?.level ?? 1 }
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                ForEach(Listening.allCases,id:\.self) { mode in
                    ModeButton(mode:mode,selected:m.state.noise?.mode == mode,pending:m.pendingMode == mode) {m.mode(mode)}
                        .disabled(!m.supports(mode))
                }
            }
            VStack(spacing:0) {
                HStack(spacing:12) {
                    Text(bsText("Уровень","Level")).frame(width:72,alignment:.leading)
                    PorcelainSlider(name:bsText("Уровень прозрачности"),range:1...max(2,m.state.maxLevel),value:level,
                        change:{m.previewLevel = $0},commit:{
                            if let edited = m.previewLevel { m.ambient(level:edited) }
                        }).frame(maxWidth:.infinity).disabled(m.state.maxLevel < 2)
                    Text(m.state.noise == nil ? "—":String(level)).monospacedDigit().foregroundStyle(Color.porcelainAccent)
                        .frame(width:28,alignment:.trailing)
                }.frame(height:40)
                HStack {
                    Text(bsText("Фокус на голосе"))
                    Spacer()
                    Toggle(bsText("Фокус на голосе"),isOn:Binding(get:{m.state.noise?.voice ?? false},set:{m.ambient(voice:$0)}))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(!m.state.voiceSupported)
                }.frame(height:37)
            }.font(.system(size:14,weight:.medium)).disabled(!ambient || !available)
                .opacity(ambient ? 1:0.53).padding(.top,16).padding(.bottom,18)
                .help(ambient ? bsText("Настройте, насколько хорошо слышно окружение") : bsText("Выберите режим «Прозрачность»"))
            Divider()
            Equalizer(m:m).padding(.top,18)
        }.frame(height:525)
    }
}
struct ModeButton: View {
    let mode:Listening
    let selected:Bool
    let pending:Bool
    let action:()->Void
    @State private var hovered = false
    @Environment(\.isEnabled) var enabled
    var body:some View {
        Button(action:action) {
            VStack(spacing:10) {
                if pending {
                    ProgressView().controlSize(.small).frame(height:24)
                } else {
                    Image(systemName:mode == .cancel ? "waveform" : mode == .ambient ? "ear" : mode.icon)
                        .font(.system(size:22,weight:.regular)).frame(height:24)
                }
                Text(bsText(mode.rawValue)).font(.system(size:14,weight:.medium))
            }.frame(maxWidth:.infinity).frame(height:88)
                .foregroundStyle(selected ? Color.porcelainAccent : Color.ink)
                .background(RoundedRectangle(cornerRadius:16,style:.continuous).fill(selected ? Color.porcelainAccent.opacity(0.073) : (hovered && enabled ? Color.softFill:.clear)))
                .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(selected ? Color.porcelainAccent:Color.edge,lineWidth:selected ? 1.15:1))
                .opacity(enabled || selected ? 1:0.48).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hovered = $0}.accessibilityAddTraits(selected ? .isSelected:[])
    }
}
struct Equalizer: View {
    @Bindable var m:Session
    @AppStorage("porcelain.curve") var graph = false
    var labels:[String] {m.headset.ten ? [bsText("31 Гц"),bsText("63 Гц"),bsText("125 Гц"),bsText("250 Гц"),bsText("500 Гц"),bsText("1 кГц"),bsText("2 кГц"),bsText("4 кГц"),bsText("8 кГц"),bsText("16 кГц")]:Curve.names}
    var limit:Int {m.headset.ten ? 6:10}
    var blocked:Bool {m.ready && !m.state.hasEQ}
    var canSave:Bool {!m.busy && !blocked && (m.eqDraft != nil || m.state.curve?.valid != false)}
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:11) {
                Text(bsText("Эквалайзер")).font(.system(size:20,weight:.semibold)).tracking(-0.4)
                Spacer()
                if !blocked {
                    Button {graph.toggle()} label:{
                        Image(systemName:graph ? "slider.horizontal.3":"chart.xyaxis.line").frame(width:31,height:32)
                    }.buttonStyle(.plain).font(.system(size:15)).foregroundStyle(Color.muted)
                        .help(graph ? bsText("Показать ползунки"):bsText("Показать график")).accessibilityLabel(graph ? bsText("Показать ползунки"):bsText("Показать график"))
                    Menu {
                        ForEach(m.state.presets,id:\.self) { id in
                            Button {m.apply(.eq(Curve(id:id)))} label:{
                                if m.state.curve?.id == id && m.eqDraft == nil { Label(Curve.presets[id]!,systemImage:"checkmark") }
                                else { Text(Curve.presets[id]!) }
                            }
                        }
                    } label: {
                        HStack(spacing:15) {
                            Text(m.eqLabel).lineLimit(1)
                            Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold))
                        }.font(.system(size:13,weight:.medium)).foregroundStyle(Color.ink).padding(.horizontal,13).frame(height:36)
                            .background(RoundedRectangle(cornerRadius:10,style:.continuous).fill(Color.softFill))
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(Color.ink)
                        .padding(.horizontal,10).frame(height:35)
                        .background(RoundedRectangle(cornerRadius:10,style:.continuous).fill(Color.softFill))
                        .disabled(!m.canEQ || m.busy)
                        .help(bsText("Выбрать готовый пресет Sony"))
                }
            }.frame(height:38)
            if blocked {
                Spacer()
                VStack(spacing:14) {
                    Image(systemName:"slider.vertical.3").font(.system(size:27)).foregroundStyle(Color.porcelainAccent)
                    Text(bsText("Наушники не сообщили о поддержке эквалайзера."))
                    Button(bsText("Открыть эквалайзер Mac")) {m.tab = 1}.buttonStyle(KeyStyle(accent:true))
                }
                Spacer()
            } else {
                if graph {
                    Graph(labels:m.headset.ten ? Studio.labels:Curve.names,values:m.gains,range:limit,editable:!m.busy){m.setGain($0,$1)}
                        .padding(.vertical,17)
                } else {
                    VStack(spacing:0) {
                        ForEach(Array(zip(labels,m.gains).enumerated()),id:\.offset) { i,item in
                            let v = item.1
                            HStack(spacing:12) {
                                Text(item.0).frame(width:72,alignment:.leading)
                                PorcelainSlider(name:item.0,range:(-limit)...limit,value:v,resettable:true,
                                    change:{m.setGain(i,$0)}).frame(maxWidth:.infinity).frame(height:m.headset.ten ? 22 : 24).disabled(m.busy)
                                Text(v > 0 ? "+\(v)" : String(v)).foregroundStyle(Color.porcelainAccent)
                                    .monospacedDigit().frame(width:28,alignment:.trailing)
                            }.font(.system(size:13,weight:.medium)).frame(maxHeight:.infinity)
                        }
                    }.padding(.top,8).padding(.bottom,6)
                }
                HStack(spacing:18) {
                    Button {m.eqDraft = m.zero} label: {Label(bsText("Сбросить"),systemImage:"arrow.counterclockwise")}
                        .disabled(m.busy).help(bsText("Обнулить полосы в редакторе"))
                    Button {m.beginSave()} label: {Label(bsText("Сохранить профиль"),systemImage:"plus")}.disabled(!canSave)
                    Spacer()
                    if m.eqDraft != nil {
                        Button(bsText("Отменить")){m.eqDraft = nil}.disabled(m.busy)
                        Button(bsText("Применить")){m.apply(.eq(Curve(values:m.gains)))}
                            .buttonStyle(KeyStyle(accent:true,small:true)).disabled(!m.canEQ || m.busy)
                    }
                }.buttonStyle(.plain).font(.system(size:12.5,weight:.medium)).foregroundStyle(Color.muted).frame(height:35)
            }
        }.frame(maxHeight:.infinity)
    }
}
