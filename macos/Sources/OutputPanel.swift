import SwiftUI

struct PodLevels:View {
    let report:PodReport?
    var body: some View {
        HStack(spacing:8) {
            level("airpod.left",bsText("Левый","Left"),report?.left)
            level("airpod.right",bsText("Правый","Right"),report?.right)
            level("airpods.chargingcase",bsText("Кейс","Case"),report?.cradle)
        }
    }
    func level(_ icon:String,_ label:String,_ percent:Int?) -> some View {
        VStack(spacing:4) {
            HStack(spacing:4) {
                Image(systemName:icon).font(.system(size:14))
                Text(percent.map { "\($0)%" } ?? "—").monospacedDigit().font(.system(size:13,weight:.semibold))
            }
            Text(label).font(.system(size:11)).foregroundStyle(Color.muted)
        }.frame(width:74,height:51).background(Color.tile.opacity(0.65),in:RoundedRectangle(cornerRadius:12))
            .help(percent == nil ? bsText("Нет данных") : label)
    }
}

struct OutputDetails: View {
    @Bindable var m:Session
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Label(m.output?.name ?? m.title,systemImage:m.headset.isPods ? "airpods":"headphones")
                .font(.system(size:17,weight:.semibold)).lineLimit(1)
            if let out = m.output {
                Text(String(format:"%g",out.sampleRate/1000) + bsText(" кГц") + (out.isBluetooth ? "  ·  Bluetooth":""))
            }
            Text(bsText("«Студия» запоминает эквалайзер и банки A/B для этого выхода. При смене выхода включите обработку заново.",
                        "Studio remembers EQ and banks A/B for this output. Turn processing back on after switching outputs."))
                .foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button(bsText("Студия")) { m.tab = 1 }.buttonStyle(KeyStyle(accent:true,small:true))
                if m.status != .demo {
                    Button(m.headset.isPods ? bsText("Настройки AirPods","AirPods settings") : bsText("Настройки звука","Sound settings")) {
                        m.openAudioSettings()
                    }.buttonStyle(KeyStyle(small:true))
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(20).panel()
    }
}

struct OutputPanel:View {
    @Bindable var m:Session
    var studio:Studio { m.studio }
    var body:some View {
        VStack(spacing:17) {
            if !m.podModes.isEmpty, m.controls?.writable == true {
                HStack(spacing:8) {
                    ForEach(m.podModes,id:\.self) { mode in
                        modeButton(mode)
                    }
                }
            } else {
                HStack {
                    Label(m.headset.isPods ? bsText("Управление AirPods","AirPods controls") : bsText("Выход Mac","Mac output"),
                          systemImage:m.headset.isPods ? "airpods":"speaker.wave.2")
                    Spacer()
                    Button { m.openAudioSettings() } label: { Label(bsText("Настройки"),systemImage:"arrow.up.right") }
                        .buttonStyle(KeyStyle(small:true)).disabled(m.status == .demo)
                }.padding(.horizontal,18).frame(height:78).panel()
            }
            VStack(spacing:14) {
                HStack {
                    Signature()
                    Text(bsText("Студия")).font(.system(size:19,weight:.semibold))
                    Text(m.headset.measurement.map { "AutoEQ · " + $0 } ?? bsText("Эквалайзер"))
                        .font(.system(size:12)).foregroundStyle(Color.muted)
                    Spacer()
                    if studio.pending { ProgressView().controlSize(.small) }
                    Toggle(bsText("Обработка звука Mac"),isOn:Binding(get:{studio.active},set:{m.setProcessing($0)}))
                        .toggleStyle(.switch).disabled(studio.pending || m.loadingProfile || m.status == .demo)
                }
                Divider()
                HStack {
                    Text(bsText("Эквалайзер")).font(.system(size:17,weight:.semibold))
                    Text("±12 dB").font(.system(size:12)).foregroundStyle(Color.muted)
                    Spacer()
                    Menu {
                        ForEach(SoundMode.catalog.indices,id:\.self) { i in
                            let preset = SoundMode.catalog[i]
                            Button(preset.name) { studio.load(preset.mix) }
                                .disabled(preset.name == "Reference" && m.headset.measurement == nil)
                        }
                        if !studio.library.isEmpty {
                            Divider()
                            ForEach(studio.library) { item in Button(item.name){studio.load(item.mix)} }
                        }
                    } label: { Text(studio.title) }.frame(width:165).disabled(studio.test != nil)
                }
                Graph(labels:Studio.labels,values:studio.gains,range:12) { studio.change($0,$1) }
                    .frame(height:198).disabled(studio.test != nil)
                HStack {
                    Button(bsText("Сбросить полосы")) { studio.clearGraph() }.buttonStyle(KeyStyle(small:true)).disabled(studio.test != nil)
                    Spacer()
                    Button {
                        studio.proMode = false; studio.lab = false; studio.page = 0; m.tab = 1
                    } label: { Label(bsText("Все пресеты","All presets"),systemImage:"square.grid.2x2") }
                        .buttonStyle(KeyStyle(accent:true,small:true)).disabled(studio.test != nil)
                }
            }.padding(20).panel()
        }
    }
    func modeButton(_ mode:PodMode) -> some View {
        let on = m.controls?.mode == mode
        return Button { m.setPodMode(mode) } label: {
            VStack(spacing:9) {
                if m.pendingPod == mode { ProgressView().controlSize(.small).frame(height:22) }
                else { Image(systemName:mode.symbol).font(.system(size:20)).frame(height:22) }
                Text(mode.name).lineLimit(1).minimumScaleFactor(0.82).font(.system(size:13,weight:.medium))
            }.frame(maxWidth:.infinity).frame(height:80)
                .foregroundStyle(on ? Color.porcelainAccent : Color.ink)
                .background(on ? Color.porcelainAccent.opacity(0.08):Color.tile,in:RoundedRectangle(cornerRadius:16))
                .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(on ? Color.porcelainAccent : Color.edge,lineWidth:on ? 1.5:1))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
    }
}
