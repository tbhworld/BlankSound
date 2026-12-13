import SwiftUI

struct Profiles: View {
    @Bindable var m: Session
    var body: some View {
        VStack(spacing:16) {
            VStack(alignment:.leading,spacing:17) {
                Text(bsText("Готовые профили")).font(.system(size:18,weight:.semibold))
                HStack(spacing:11) {
                    ForEach(Array(m.stock.enumerated()),id:\.element.id) { i,p in
                        Button { m.load(p) } label: {
                            VStack(alignment:.leading,spacing:12) {
                                HStack {
                                    Image(systemName:["music.note","film","gamecontroller"][i]).font(.system(size:16))
                                        .frame(width:23,height:22).foregroundStyle(Color.porcelainAccent)
                                    Spacer()
                                    Image(systemName:"arrow.up.right").font(.system(size:11)).foregroundStyle(Color.muted)
                                }
                                Text(bsText(p.name)).font(.system(size:15,weight:.semibold))
                                MiniCurve(gains:p.values).frame(height:34)
                            }.padding(14).frame(maxWidth:.infinity).background(RoundedRectangle(cornerRadius:13).fill(Color.softFill))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).help(bsText("Открыть в эквалайзере")).disabled(m.busy)
                    }
                }
            }.padding(21).panel()
            VStack(spacing:14) {
                HStack {
                    Text(m.headset.ten ? bsText("Мои профили · 10 полос"):bsText("Мои профили · Clear Bass")).font(.system(size:18,weight:.semibold))
                    Spacer()
                    Button(bsText("Импорт")) { m.importProfile() }.buttonStyle(KeyStyle(small:true))
                    Button { m.tab = 0 } label: { Label(bsText("К эквалайзеру"),systemImage:"slider.vertical.3") }
                        .buttonStyle(KeyStyle(small:true))
                }
                if m.compatible.isEmpty {
                    Spacer()
                    Image(systemName:"slider.horizontal.3").font(.system(size:29,weight:.light)).foregroundStyle(Color.porcelainAccent)
                    Text(bsText("Здесь появятся ваши профили")).font(.system(size:15,weight:.medium))
                    Text(bsText("Настройте эквалайзер и нажмите «Сохранить профиль».")).font(.system(size:13)).foregroundStyle(Color.muted)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing:0) {
                            ForEach(m.compatible) { p in
                                HStack(spacing:18) {
                                    Button { m.load(p) } label: {
                                        HStack(spacing:15) {
                                            MiniCurve(gains:p.values).frame(width:65,height:26)
                                            Text(p.name).font(.system(size:14,weight:.medium)).lineLimit(1)
                                            Spacer()
                                            Text(bsText("Открыть")).font(.system(size:12,weight:.medium)).foregroundStyle(Color.porcelainAccent)
                                        }.contentShape(Rectangle())
                                    }.buttonStyle(.plain).disabled(m.busy)
                                    Button { m.exportProfile(p) } label: { Image(systemName:"square.and.arrow.up").foregroundStyle(Color.muted) }.buttonStyle(.plain).help(bsText("Экспорт профиля"))
                                    Button { m.confirmDelete = p } label: { Image(systemName:"trash").foregroundStyle(Color.muted) }
                                        .buttonStyle(.plain).help(bsText("Удалить профиль"))
                                }.frame(height:54)
                                Divider()
                            }
                        }
                    }
                }
            }.padding(21).frame(maxWidth:.infinity,maxHeight:.infinity).panel()
        }.frame(height:520)
        .alert(bsText("Удалить профиль?"),isPresented:Binding(get:{m.confirmDelete != nil},set:{ if !$0 { m.confirmDelete = nil } }),presenting:m.confirmDelete) { preset in
            Button(bsText("Отмена"),role:.cancel){}
            Button(bsText("Удалить"),role:.destructive) { m.remove(preset) }
        } message: { p in Text(bsText("«\(p.name)» будет удалён с этого Mac.","“\(p.name)” will be removed from this Mac.")) }
    }
}

struct MiniCurve: View {
    let gains:[Int]
    var body: some View {
        Canvas { ctx,size in
            guard gains.count == 6 || gains.count == 10 else { return }
            let w = size.width, h = size.height
            var line = Path()
            line.move(to:CGPoint(x:0,y:h/2))
            line.addLine(to:CGPoint(x:w,y:h/2))
            ctx.stroke(line,with:.color(Color.edge),style:StrokeStyle(lineWidth:1,dash:[3,3]))
            var curve = Path()
            for i in gains.indices {
                let p = CGPoint(x:3+(w-6)*CGFloat(i)/CGFloat(gains.count-1),y:h/2-CGFloat(gains[i])*(h-5)/20)
                if i == 0 { curve.move(to:p) } else { curve.addLine(to:p) }
                ctx.fill(Path(ellipseIn:CGRect(x:p.x-2,y:p.y-2,width:4,height:4)),with:.color(.porcelainAccent))
            }
            ctx.stroke(curve,with:.color(.porcelainAccent),style:StrokeStyle(lineWidth:1.6,lineJoin:.round))
        }
    }
}

struct SavePanel: View {
    @Bindable var m: Session
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            Text(bsText("Новый профиль")).font(.system(size:18,weight:.semibold))
            MiniCurve(gains:m.snapshot ?? m.gains).frame(height:55)
            TextField(bsText("Название профиля"),text:$m.proposedName).textFieldStyle(.roundedBorder).controlSize(.large)
                .onChange(of:m.proposedName){ _,new in if new.count > 32 { m.proposedName = String(new.prefix(32)) } }
            HStack {
                Spacer()
                Button(bsText("Отмена")) { m.showSave = false }.buttonStyle(KeyStyle()).keyboardShortcut(.cancelAction)
                Button(bsText("Сохранить")) { m.save() }.buttonStyle(KeyStyle(accent:true)).keyboardShortcut(.defaultAction)
                    .disabled(m.proposedName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width:380).background(Color.tile)
    }
}
