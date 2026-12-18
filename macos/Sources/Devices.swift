import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct DeviceList: View {
    @Bindable var m:Session
    var body:some View {
        ScrollView {
            VStack(spacing:14) {
                HStack {
                    Label(bsText("Наушники"),systemImage:"headphones").font(.system(size:16,weight:.semibold))
                    Spacer()
                    Menu {
                        if m.status == .demo {
                            ForEach(Headset.allCases) { h in
                                Button(h.title) { m.select(h.id) }
                            }
                        } else {
                            Button(bsText("Автовыбор")) { m.select("") }
                            Button(bsText("Текущий выход Mac","Current Mac output")) { m.select(Session.outputChoice) }
                            ForEach(Array(m.candidates.enumerated()),id:\.element.id) { index,c in
                                Button("\(index+1). \(c.model.rawValue) · \(c.connected ? bsText("на связи"):bsText("отключены"))") { m.select(c.id) }
                            }
                            Divider()
                            Button(bsText("Подключить в macOS")) { Session.bluetooth() }
                            Menu(bsText("Демо моделей")) {
                                ForEach(Headset.allCases) { h in
                                    Button(h.title) { m.demo(h) }
                                }
                            }.disabled(m.studio.pending || m.studio.active)
                        }
                    } label: { Text(m.status == .demo ? bsText("Демо · \(m.title)","Demo · \(m.title)") : m.pinned.isEmpty ? bsText("Авто · \(m.title)","Auto · \(m.title)") : m.title).lineLimit(1) }
                        .frame(width:215).disabled(m.busy || m.connecting || m.studio.pending)
                }.padding(18).panel()
                if m.status != .demo {
                    HStack(spacing:12) {
                        if let fw = m.state.firmware { Text(bsText("Версия ") + fw) }
                        if m.ready && m.headset.isSony { Text("MDR " + m.state.family.rawValue) }
                        Spacer()
                        if m.status == .connected {
                            Button(bsText("Обновить")){m.primary()}.disabled(m.busy)
                        }
                        Button(bsText("Настройки Bluetooth")){Session.bluetooth()}
                    }.font(.system(size:12)).foregroundStyle(Color.muted).padding(.horizontal,8)
                }
                if !m.headset.isSony {
                    OutputDetails(m:m)
                } else {
                    VStack(alignment:.leading,spacing:12) {
                        HStack {
                            Text(bsText("Источники звука")).font(.system(size:17,weight:.semibold))
                            Spacer()
                            if let on = m.state.features[.multi] {
                                Toggle(bsText("Два устройства"),isOn:Binding(get:{on},set:{ value in
                                    if m.status == .demo { m.apply(.flag(.multi,value)) } else { m.confirmMulti = true }
                                })).toggleStyle(.switch).disabled(m.busy)
                            }
                        }
                        if m.connectedSources.isEmpty {
                            Text(m.state.features[.multi] == false ? bsText("Включите «Два устройства» и подключите второй источник.") : bsText("Наушники пока не передали список подключённых устройств."))
                                .foregroundStyle(Color.muted).font(.system(size:13))
                        } else {
                            ForEach(m.connectedSources) { source in
                                HStack(spacing:10) {
                                    Image(systemName:source.id == m.currentMac ? "laptopcomputer":"iphone").foregroundStyle(Color.porcelainAccent)
                                    Text(source.name).lineLimit(1)
                                    if source.id == m.currentMac { Text(bsText("Этот Mac")).foregroundStyle(Color.muted).font(.system(size:11)) }
                                    Spacer()
                                    if source.playing { Label(bsText("Активен"),systemImage:"waveform").foregroundStyle(Color(rgb:0x007767)) }
                                    else if m.state.canSwitch && m.connectedSources.count > 1 {
                                        Button(bsText("Слушать здесь")) { m.use(source) }.buttonStyle(KeyStyle(small:true)).disabled(m.busy)
                                    } else { Text(bsText("На связи")).foregroundStyle(Color.muted) }
                                }.frame(minHeight:30)
                            }
                            if m.state.canSwitch, m.connectedSources.count > 1 {
                                Divider()
                                HStack {
                                    Toggle(bsText("Приоритет Mac"),isOn:Binding(get:{m.priority},set:{m.setPriority($0)})).toggleStyle(.switch)
                                        .disabled(!m.connectedSources.contains(where:{$0.id == m.currentMac}))
                                    Spacer()
                                    Menu(bsText("Выбрать этот Mac")) {
                                        ForEach(m.connectedSources) { s in Button(s.name) { m.selectMac(s) } }
                                    }.fixedSize()
                                }
                                Text(bsText("Переключаться на этот Mac, когда он начинает воспроизводить звук.")).foregroundStyle(Color.muted).font(.system(size:12))
                            }
                        }
                    }.padding(19).panel()
                    VStack(alignment:.leading,spacing:0) {
                        let available = Feature.allCases.filter{ $0 != .multi && (!m.ready || m.state.features[$0] != nil) }
                        if available.isEmpty { Text(bsText("Дополнительные настройки недоступны на этой модели.")).foregroundStyle(Color.muted) }
                        ForEach(available,id:\.self) { f in
                            HStack(spacing:14) {
                                Image(systemName:f.icon).frame(width:27).font(.system(size:18)).foregroundStyle(Color.porcelainAccent)
                                VStack(alignment:.leading,spacing:3) {
                                    Text(f == .dsee ? (m.headset == .xx ? "DSEE Ultimate" : ([.first,.xm2,.xm3].contains(m.headset) ? "DSEE HX" : bsText(f.rawValue))) : bsText(f.rawValue)).font(.system(size:14,weight:.semibold))
                                    Text(f.detail).font(.system(size:12)).foregroundStyle(Color.muted)
                                }
                                Spacer()
                                if let on = m.state.features[f] {
                                    Toggle(bsText(f.rawValue),isOn:Binding(get:{on},set:{m.apply(.flag(f,$0))}))
                                        .toggleStyle(.switch).labelsHidden().disabled(m.busy)
                                } else { Text("—").foregroundStyle(Color.muted) }
                            }.frame(height:61)
                            if f != available.last { Divider().padding(.leading,40) }
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,19).padding(.vertical,9).panel()
                }
            }.padding(.trailing,3)
        }.frame(height:520)
    }
}
extension Session {
    func exportProfile(_ profile:Preset) {
        let picker = NSSavePanel(); picker.nameFieldStringValue = profile.name+".json"; picker.allowedContentTypes = [.json]
        guard picker.runModal() == .OK,let url = picker.url else { return }
        do { try JSONEncoder().encode(profile).write(to:url,options:.atomic); error = "" }
        catch { self.error = bsText("Не удалось записать профиль.") }
    }
    func importProfile() {
        let picker = NSOpenPanel(); picker.allowedContentTypes = [.json]
        guard picker.runModal() == .OK,let url = picker.url else { return }
        guard let n = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,n <= 65536,
              let data = try? Data(contentsOf:url),let value = try? JSONDecoder().decode(Preset.self,from:data),
              Curve(values:value.values).valid,value.values.count == zero.count,!value.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
            error = bsText("Этот профиль не подходит выбранной модели. Для звука Mac используйте «Студию»."); return
        }
        proposedName = value.name; snapshot = value.values; save(); error = ""
    }
}
