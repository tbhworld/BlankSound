import SwiftUI
struct ParamPanel:View {
    @Bindable var s:Studio
    @State private var editingNumbers=false
    var bands:[ParamBand] {s.mix.pro.filters}
    var index:Int {min(s.bandSelection,max(0,bands.count-1))}
    func adjust(_ f:(inout ParamBand)->Void) {
        let i=index; guard bands.indices.contains(i) else{return}
        s.editPro{ f(&$0.filters[i]) }
    }
    func add() {
        guard bands.count<20 else{return}
        let frequencies=[1000,90,3600,250,8000,1600,48,14000,600,5000]
        let n=bands.count
        s.editPro{$0.filters.append(ParamBand(hz:frequencies[n%frequencies.count]))}
        s.bandSelection=n
    }
    var body:some View {
        VStack(spacing:10){
            HStack(spacing:10) {
                if !bands.isEmpty {
                    Menu {
                        ForEach(Array(bands.enumerated()),id:\.offset){ i,b in
                            Button("\(i+1)   ·   \(b.hz) \(bsText("Гц"))   ·   \(b.db) \(bsText("дБ"))   ·   \(ParamBand.scopes[b.scope])\(b.enabled ? "":bsText("   ·   Выкл."))"){s.bandSelection=i}
                        }
                    }label:{Text(bsText("Фильтр \(index+1) из \(bands.count)","Filter \(index+1) of \(bands.count)"))}.frame(width:144)
                    Toggle(bsText("Включён"),isOn:Binding(get:{bands.indices.contains(index) && bands[index].enabled},set:{v in adjust{$0.enabled=v}})).toggleStyle(.switch).labelsHidden().controlSize(.small)
                }else{ Text(bsText("Параметрический EQ")).font(.system(size:16,weight:.semibold)) }
                Spacer()
                HStack(spacing:5){Circle().fill(Color.porcelainAccent).frame(width:7,height:7);Text(bsText("Центр"))
                    Circle().fill(Color(rgb:0x008878)).frame(width:7,height:7);Text(bsText("Бока"))
                }.font(.system(size:11)).foregroundStyle(Color.muted)
                if !bands.isEmpty {
                    Button{editingNumbers=true}label:{Image(systemName:"keyboard").font(.system(size:16))}
                        .buttonStyle(.plain).help(bsText("Ввести точные значения")).accessibilityLabel(bsText("Точные значения"))
                        .popover(isPresented:$editingNumbers) {
                            NumericBand(b:bands.indices.contains(index) ? bands[index]:ParamBand()){ values in
                                adjust{$0.hz=values.hz;$0.gain=values.gain;$0.q=values.q}
                                editingNumbers=false
                            }
                        }
                    Button{
                        let i=index;guard bands.indices.contains(i) else{return};s.editPro{$0.filters.remove(at:i)};s.bandSelection=max(0,i-1)
                    }label:{Image(systemName:"minus.circle").font(.system(size:17))}
                    .buttonStyle(.plain).help(bsText("Удалить выбранный фильтр")).accessibilityLabel(bsText("Удалить фильтр"))
                }
                Button(action:add){Label(bsText("Фильтр"),systemImage:"plus")}
                    .buttonStyle(KeyStyle(accent:true,small:true)).disabled(bands.count>=20)
                    .accessibilityLabel(bsText("Добавить фильтр"))
            }.frame(height:34)
            ParamGraph(filters:bands,chosen:index,rate:s.rateForGraph,select:{s.bandSelection=$0},move:{hz,db in adjust{$0.hz=hz;$0.gain=db}})
                .frame(height:128)
            if let b=bands.indices.contains(index) ? bands[index]:nil {
                HStack(spacing:12) {
                    Picker(bsText("Форма"),selection:Binding(get:{b.kind},set:{v in adjust{$0.kind=v}})){
                        ForEach(0..<3,id:\.self){ Text(ParamBand.kinds[$0]).tag($0) }
                    }.frame(width:200)
                    Spacer()
                    Picker(bsText("Канал"),selection:Binding(get:{b.scope},set:{v in adjust{$0.scope=v}})){
                        ForEach(0..<3,id:\.self){Text(ParamBand.scopes[$0]).tag($0)}
                    }.labelsHidden().pickerStyle(.segmented).frame(width:284)
                        .help(bsText("Центр обрабатывает сумму каналов, бока — разность."))
                }.frame(height:30)
                HStack(spacing:20){
                    StudioKnob(name:bsText("Частота"),range:0...1000,value:Int((log10(Double(b.hz)/20)/3*1000).rounded()),label:bsText("\(b.hz) Гц","\(b.hz) Hz")){v in
                        adjust{$0.hz=Int((20*pow(1000,Double(v)/1000)).rounded())}
                    }
                    StudioKnob(name:bsText("Уровень"),range:-120...120,value:b.gain,label:b.db+bsText(" дБ")){v in adjust{$0.gain=v}}
                    StudioKnob(name:"Q",range:20...1000,value:b.q,label:b.quality,help:bsText("Чем выше добротность, тем уже полоса.")){v in adjust{$0.q=v}}
                }
            }else{
                VStack(spacing:8){
                    Text(bsText("До 20 фильтров на профиль")).font(.system(size:15,weight:.semibold))
                    Text(bsText("Добавьте фильтр и перетащите точку на графике.\nМожно настроить центр и бока стереосцены отдельно."))
                        .font(.system(size:13)).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                }.frame(height:86)
            }
        }.padding(.horizontal,18).frame(height:320).panel()
    }
}
private struct NumericBand:View {
    @State private var hz:String
    @State private var db:String
    @State private var q:String
    @Environment(\.dismiss) private var dismiss
    let apply:(ParamBand)->Void
    init(b:ParamBand,apply:@escaping(ParamBand)->Void){
        _hz=State(initialValue:String(b.hz))
        _db=State(initialValue:b.db)
        _q=State(initialValue:b.quality)
        self.apply=apply
    }
    var parsed:ParamBand? {
        guard let h=Int(hz),(20...20000).contains(h),
              let g=Double(db.replacingOccurrences(of:",",with:".")),(-12...12).contains(g),
              let width=Double(q.replacingOccurrences(of:",",with:".")),(0.2...10).contains(width) else{return nil}
        return ParamBand(hz:h,gain:Int((10*g).rounded()),q:Int((100*width).rounded()))
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(bsText("Точные значения")).font(.headline)
            Grid(alignment:.leading,verticalSpacing:9) {
                GridRow{Text(bsText("Частота"));TextField(bsText("Гц"),text:$hz);Text(bsText("20–20 000 Гц"))}
                GridRow{Text(bsText("Уровень"));TextField(bsText("дБ"),text:$db);Text(bsText("±12 дБ"))}
                GridRow{Text("Q");TextField("Q",text:$q);Text("0,20–10")}
            }.textFieldStyle(.roundedBorder)
            HStack{Spacer()
                Button(bsText("Отмена")){dismiss()}.keyboardShortcut(.cancelAction)
                Button(bsText("Применить")){if let parsed {apply(parsed)}}.keyboardShortcut(.defaultAction).disabled(parsed==nil)
            }
        }.frame(width:295).padding(18)
    }
}
private struct ParamGraph:View {
    let filters:[ParamBand],chosen:Int,rate:Double
    let select:(Int)->Void
    let move:(Int,Int)->Void
    @State private var dragged:Int?
    let tick=[20,50,100,200,500,1000,2000,5000,10000,20000]
    func unit(_ hz:Int)->Double {log10(Double(hz)/20)/3}
    func loc(_ b:ParamBand,_ size:CGSize)->CGPoint {
        CGPoint(x:26+unit(b.hz)*(size.width-39),y:8+(120-Double(b.gain))*(size.height-35)/240)
    }
    var body:some View {
        GeometryReader { geo in
            Canvas{ctx,size in
                let h=size.height-35,w=size.width-39
                for i in [-12,-6,0,6,12] {
                    let y=8+h*(12-Double(i))/24
                    var path=Path();path.move(to:.init(x:26,y:y));path.addLine(to:.init(x:26+w,y:y))
                    ctx.stroke(path,with:.color(Color.ink.opacity(i==0 ? 0.22:0.09)),lineWidth:1)
                    ctx.draw(Text(String(i)).font(.system(size:10)).foregroundColor(.muted),at:.init(x:10,y:y))
                }
                for hz in tick {
                    let x=26+unit(hz)*w
                    var path=Path();path.move(to:.init(x:x,y:8));path.addLine(to:.init(x:x,y:8+h))
                    ctx.stroke(path,with:.color(Color.ink.opacity(0.08)),lineWidth:1)
                    ctx.draw(Text(hz>=1000 ? "\(hz/1000)k":String(hz)).font(.system(size:10)).foregroundColor(.muted),at:.init(x:x,y:h+22))
                }
                for ch in [1,2] {
                    var path=Path()
                    for i in 0...260 {
                        let f=Double(i)/260,hz=20*pow(1000,f)
                        var db=0.0
                        for b in filters where b.enabled && (b.scope==0 || b.scope==ch) {
                            db+=Double(bs_response(Int32(b.kind),Double(b.hz),Double(b.gain)/10,Double(b.q)/100,hz,rate))
                        }
                        let point=CGPoint(x:26+w*f,y:8+h*(12-max(-12,min(12,db)))/24)
                        if i==0 {path.move(to:point)} else {path.addLine(to:point)}
                    }
                    ctx.stroke(path,with:.color(ch==1 ? Color.porcelainAccent:Color(rgb:0x008878)),style:StrokeStyle(lineWidth:ch==1 ? 2.4:1.75,dash:ch==1 ? []:[4,4]))
                }
                for i in filters.indices {
                    let p=loc(filters[i],size),radius:CGFloat=i==chosen ? 6.5:4.5
                    let ring=Path(ellipseIn:CGRect(x:p.x-radius,y:p.y-radius,width:2*radius,height:2*radius))
                    ctx.fill(ring,with:.color(i==chosen ? .porcelainAccent : .white))
                    ctx.stroke(ring,with:.color(filters[i].enabled ? .porcelainAccent:.muted),lineWidth:2)
                }
            }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged{value in
                if dragged==nil {
                    let q=value.startLocation
                    func distance(_ i:Int)->Double {let p=loc(filters[i],geo.size);return hypot(q.x-p.x,q.y-p.y)}
                    if let i=filters.indices.min(by:{distance($0)<distance($1)}),distance(i)<17 {
                        dragged=i;select(i)
                    }
                }
                guard dragged != nil,hypot(value.translation.width,value.translation.height)>1.5 else{return}
                let u=max(0,min(1,(value.location.x-26)/(geo.size.width-39)))
                let y=max(0,min(1,(value.location.y-8)/(geo.size.height-35)))
                move(Int((20*pow(1000,u)).rounded()),Int((120-240*y).rounded()))
            }.onEnded{_ in dragged=nil})
        }
    }
}
